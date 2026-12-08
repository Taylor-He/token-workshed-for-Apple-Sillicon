# SPDX-License-Identifier: Apache-2.0
"""Opt-in local process adapter for Mirage execution protocol v1."""

from __future__ import annotations

import base64
import binascii
import hashlib
import json
import os
import platform
import shutil
import signal
import stat
import subprocess
import tempfile
import threading
import uuid
from collections.abc import Mapping
from contextlib import suppress
from dataclasses import dataclass, field
from pathlib import Path
from typing import BinaryIO

from .crew_execution import (
    ALPINE_BASE_REQUIRED_CAPABILITIES,
    ALPINE_BASE_TASK_INPUT,
    ALPINE_BASE_TASK_KIND,
    EXECUTION_CONTRACT_VERSION,
    MAX_ARTIFACT_BYTES,
    MAX_ARTIFACT_PAYLOAD_BYTES,
    MAX_ARTIFACTS,
    MAX_EXECUTION_TIMEOUT_SECONDS,
    SMOKE_TEST_TASK_KIND,
    BackendAvailability,
    BackendJobSnapshot,
    BackendUnavailableError,
    CrewExecutionBackend,
    CrewExecutionCoordinator,
    CrewExecutionError,
    CrewExecutionRequest,
    DisabledCrewExecutionBackend,
    ExecutionArtifact,
    GuestEnvironment,
)

ENABLE_ENV = "TOKEN_WORKSHED_MIRAGE_EXECUTION"
EXECUTABLE_ENV = "TOKEN_WORKSHED_MIRAGE_EXECD"
_ALLOWED_MIRAGE_ENV = (
    "MIRAGE_VZ_HELPER",
    "MIRAGE_KERNEL_ARM64",
    "MIRAGE_INITRD_ARM64",
)
_MAX_REQUEST_BYTES = 1 << 20
_MAX_RESPONSE_BYTES = 256 << 10
_MAX_HOST_STDERR_BYTES = 64 << 10
_MAX_JOBS = 16


class _BoundedCapture:
    def __init__(self, limit: int) -> None:
        self.limit = limit
        self._chunks: list[bytes] = []
        self._size = 0
        self.overflow = False

    def drain(self, stream: BinaryIO) -> None:
        while True:
            chunk = stream.read(8192)
            if not chunk:
                return
            remaining = self.limit - self._size
            if remaining > 0:
                kept = chunk[:remaining]
                self._chunks.append(kept)
                self._size += len(kept)
            if len(chunk) > remaining:
                self.overflow = True

    def bytes(self) -> bytes:
        return b"".join(self._chunks)


@dataclass(slots=True)
class _MirageProcessJob:
    job_id: str
    process: subprocess.Popen[bytes]
    work_root: Path
    stdout: _BoundedCapture
    stderr: _BoundedCapture
    done: threading.Event = field(default_factory=threading.Event)
    cancel_lock: threading.Lock = field(default_factory=threading.Lock)
    snapshot: BackendJobSnapshot | None = None
    reader_threads: tuple[threading.Thread, threading.Thread] = field(
        default_factory=tuple
    )
    watcher: threading.Thread | None = None


class LocalMirageExecutionBackend:
    """Runs exactly one fixed Mirage guest task through a trusted local binary.

    The executable is configured by the app operator and never comes from a
    Crew request. Each job is one process, one stdin request, and one stdout
    response. There is no shell or host fallback.
    """

    backend_id = "local-mirage-execd"

    def __init__(
        self,
        executable_path: str | Path,
        *,
        mirage_environment: Mapping[str, str] | None = None,
        cancel_grace_seconds: float = 8.0,
    ) -> None:
        self.executable_path = _trusted_executable(executable_path)
        self._mirage_environment = _build_child_environment(mirage_environment or {})
        self.cancel_grace_seconds = max(0.2, min(float(cancel_grace_seconds), 30.0))
        self.timeout_response_grace_seconds = self.cancel_grace_seconds + 2.0
        self._jobs: dict[str, _MirageProcessJob] = {}
        self._lock = threading.RLock()

    @classmethod
    def from_environment(
        cls,
        environ: Mapping[str, str] | None = None,
        *,
        system: str | None = None,
        machine: str | None = None,
    ) -> CrewExecutionBackend:
        env = os.environ if environ is None else environ
        if env.get(ENABLE_ENV) != "1":
            return DisabledCrewExecutionBackend()
        host_system = (system or platform.system()).casefold()
        host_machine = (machine or platform.machine()).casefold()
        if host_system != "darwin" or host_machine not in {"arm64", "aarch64"}:
            return DisabledCrewExecutionBackend(
                "The local Mirage backend is currently enabled only on Apple Silicon macOS."
            )
        executable = str(env.get(EXECUTABLE_ENV) or "").strip()
        if not executable:
            return DisabledCrewExecutionBackend(
                f"Set {EXECUTABLE_ENV} to an absolute trusted local mirage-execd path."
            )
        mirage_environment = {
            key: str(env[key])
            for key in _ALLOWED_MIRAGE_ENV
            if str(env.get(key) or "").strip()
        }
        try:
            return cls(executable, mirage_environment=mirage_environment)
        except (OSError, ValueError) as exc:
            return DisabledCrewExecutionBackend(
                f"The configured local Mirage backend is unavailable: {exc}"
            )

    @property
    def availability(self) -> BackendAvailability:
        return BackendAvailability(self.backend_id, True)

    def submit(self, request: CrewExecutionRequest) -> str:
        if request.api_version != EXECUTION_CONTRACT_VERSION:
            raise CrewExecutionError(
                "Workshed and Mirage execution protocol versions do not match."
            )
        if not isinstance(request.task_kind, str) or request.task_kind not in (
            SMOKE_TEST_TASK_KIND,
            ALPINE_BASE_TASK_KIND,
        ):
            raise CrewExecutionError(
                "The local Mirage adapter accepts only fixed, allowlisted tasks."
            )
        timeout_ms = int(round(request.timeout_seconds * 1000))
        if timeout_ms <= 0 or timeout_ms > MAX_EXECUTION_TIMEOUT_SECONDS * 1000:
            raise CrewExecutionError(
                "The Mirage timeout is outside the supported range."
            )

        job_id = uuid.uuid4().hex
        with self._lock:
            self._prune_jobs_locked()
            if any(not job.done.is_set() for job in self._jobs.values()):
                raise BackendUnavailableError(
                    "A local Mirage guest smoke test is already running."
                )

        try:
            work_root = Path(tempfile.mkdtemp(prefix="token-workshed-mirage-"))
            work_root.chmod(0o700)
            workspace = work_root / "workspace"
            workspace.mkdir(mode=0o700)
            if request.task_kind == ALPINE_BASE_TASK_KIND:
                source_file = workspace / "input.txt"
                source_file.write_bytes(ALPINE_BASE_TASK_INPUT)
                source_file.chmod(0o600)
        except OSError as exc:
            if "work_root" in locals():
                shutil.rmtree(work_root, ignore_errors=True)
            raise CrewExecutionError(
                f"Could not create a private Mirage task workspace: {exc}"
            ) from exc
        payload = (
            json.dumps(
                {
                    "protocol": EXECUTION_CONTRACT_VERSION,
                    "job_id": job_id,
                    "argv": ["mirage-smoke"],
                    "timeout_ms": timeout_ms,
                    "workspace_path": str(workspace.resolve()),
                    "environment_profile": "base",
                },
                ensure_ascii=False,
                separators=(",", ":"),
            ).encode("utf-8")
            + b"\n"
        )
        if len(payload) > _MAX_REQUEST_BYTES:
            shutil.rmtree(work_root, ignore_errors=True)
            raise CrewExecutionError(
                "Mirage request exceeded the 1 MiB protocol limit."
            )
        child_environment = {"TMPDIR": str(work_root), **self._mirage_environment}
        try:
            process = subprocess.Popen(
                [str(self.executable_path)],
                stdin=subprocess.PIPE,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                cwd=str(work_root),
                env=child_environment,
                close_fds=True,
                start_new_session=True,
                bufsize=0,
            )
        except OSError as exc:
            shutil.rmtree(work_root, ignore_errors=True)
            raise CrewExecutionError(
                f"Could not start the configured mirage-execd: {type(exc).__name__}: {exc}"
            ) from exc

        assert process.stdin is not None
        assert process.stdout is not None
        assert process.stderr is not None
        job = _MirageProcessJob(
            job_id=job_id,
            process=process,
            work_root=work_root,
            stdout=_BoundedCapture(_MAX_RESPONSE_BYTES),
            stderr=_BoundedCapture(_MAX_HOST_STDERR_BYTES),
        )
        job.reader_threads = (
            threading.Thread(
                target=job.stdout.drain,
                args=(process.stdout,),
                name=f"mirage-stdout-{job_id[:8]}",
                daemon=True,
            ),
            threading.Thread(
                target=job.stderr.drain,
                args=(process.stderr,),
                name=f"mirage-stderr-{job_id[:8]}",
                daemon=True,
            ),
        )
        with self._lock:
            self._jobs[job_id] = job
        for reader in job.reader_threads:
            reader.start()
        try:
            process.stdin.write(payload)
            process.stdin.flush()
            process.stdin.close()
        except OSError as exc:
            self._signal_group(process, signal.SIGKILL)
            with suppress(subprocess.TimeoutExpired):
                process.wait(timeout=3.0)
            for reader in job.reader_threads:
                reader.join(timeout=1.0)
            with self._lock:
                self._jobs.pop(job_id, None)
            shutil.rmtree(work_root, ignore_errors=True)
            raise CrewExecutionError(
                f"Could not send the Mirage request: {exc}"
            ) from exc

        job.watcher = threading.Thread(
            target=self._watch_job,
            args=(job,),
            name=f"mirage-watch-{job_id[:8]}",
            daemon=True,
        )
        job.watcher.start()
        return job_id

    def get_job(self, job_id: str) -> BackendJobSnapshot:
        job = self._get_job(job_id)
        if job.done.is_set() and job.snapshot is not None:
            return job.snapshot
        return BackendJobSnapshot(job_id=job_id, state="running")

    def cancel_job(self, job_id: str) -> BackendJobSnapshot:
        job = self._get_job(job_id)
        with job.cancel_lock:
            if job.done.is_set() and job.snapshot is not None:
                return job.snapshot
            self._signal_group(job.process, signal.SIGINT)
            if not job.done.wait(self.cancel_grace_seconds):
                # Prevent an orphaned guest process, but never call this a
                # successful cancellation without Mirage's cleanup response.
                self._signal_group(job.process, signal.SIGKILL)
                job.done.wait(3.0)
            if job.snapshot is not None:
                return job.snapshot
            return BackendJobSnapshot(
                job_id=job_id,
                state="running",
                error="Mirage did not confirm guest and subprocess cleanup.",
            )

    def close(self) -> None:
        with self._lock:
            active_ids = [
                job_id for job_id, job in self._jobs.items() if not job.done.is_set()
            ]
        for job_id in active_ids:
            try:
                self.cancel_job(job_id)
            except (BackendUnavailableError, CrewExecutionError):
                continue

    def _get_job(self, job_id: str) -> _MirageProcessJob:
        with self._lock:
            job = self._jobs.get(str(job_id))
        if job is None:
            raise BackendUnavailableError(
                "The local Mirage job ID is unknown or expired."
            )
        return job

    def _prune_jobs_locked(self) -> None:
        completed = [job_id for job_id, job in self._jobs.items() if job.done.is_set()]
        while len(self._jobs) >= _MAX_JOBS and completed:
            self._jobs.pop(completed.pop(0), None)
        if len(self._jobs) >= _MAX_JOBS:
            raise BackendUnavailableError("The local Mirage job registry is full.")

    def _watch_job(self, job: _MirageProcessJob) -> None:
        try:
            return_code = job.process.wait()
            for reader in job.reader_threads:
                reader.join(timeout=2.0)
            if any(reader.is_alive() for reader in job.reader_threads):
                snapshot = BackendJobSnapshot(
                    job_id=job.job_id,
                    state="failed",
                    error="Mirage output pipes did not close after the subprocess exited.",
                )
            elif job.stdout.overflow:
                snapshot = BackendJobSnapshot(
                    job_id=job.job_id,
                    state="failed",
                    error="Mirage response exceeded the 256 KiB output limit.",
                )
            else:
                snapshot = self._decode_response(
                    job.job_id,
                    return_code,
                    job.stdout.bytes(),
                    job.stderr.bytes(),
                    host_stderr_overflow=job.stderr.overflow,
                )
        except Exception as exc:
            snapshot = BackendJobSnapshot(
                job_id=job.job_id,
                state="failed",
                error=f"Mirage process handling failed: {type(exc).__name__}: {exc}",
            )
        try:
            shutil.rmtree(job.work_root)
        except FileNotFoundError:
            pass
        except OSError as exc:
            snapshot = BackendJobSnapshot(
                job_id=job.job_id,
                state="failed",
                exit_code=snapshot.exit_code,
                logs=snapshot.logs,
                artifacts=snapshot.artifacts,
                error=f"Workshed temporary Mirage files could not be removed: {exc}",
            )
        finally:
            with self._lock:
                job.snapshot = snapshot
                job.done.set()

    @staticmethod
    def _decode_response(
        expected_job_id: str,
        return_code: int,
        raw_stdout: bytes,
        raw_stderr: bytes,
        *,
        host_stderr_overflow: bool,
    ) -> BackendJobSnapshot:
        host_stderr = raw_stderr.decode("utf-8", errors="replace").strip()
        if host_stderr_overflow:
            host_stderr += "\n[mirage-execd stderr truncated]"
        try:
            text = raw_stdout.decode("utf-8", errors="strict").strip()
            response = json.loads(text)
        except (UnicodeDecodeError, json.JSONDecodeError) as exc:
            detail = f"Mirage did not return one UTF-8 JSON response: {exc}"
            if host_stderr:
                detail += f"; mirage-execd stderr: {host_stderr[:1000]}"
            return BackendJobSnapshot(expected_job_id, "failed", error=detail)
        if not isinstance(response, dict):
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage response must be a JSON object.",
            )

        allowed_fields = {
            "protocol",
            "job_id",
            "status",
            "exit_code",
            "stdout",
            "stderr",
            "artifacts",
            "guest",
            "error",
        }
        required_fields = {"protocol", "job_id", "status", "artifacts"}
        if set(response) - allowed_fields or not required_fields.issubset(response):
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage response fields do not match protocol v1.",
            )
        if response["protocol"] != EXECUTION_CONTRACT_VERSION:
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage response protocol version mismatch.",
            )
        if (
            not isinstance(response["job_id"], str)
            or response["job_id"] != expected_job_id
        ):
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage response job_id did not match the submitted job.",
            )

        status = response["status"]
        if status not in {"succeeded", "failed", "timed_out", "cancelled"}:
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error=f"Mirage returned unsupported status {status!r}.",
            )
        expected_return_code = 0 if status == "succeeded" else 1
        if return_code != expected_return_code:
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage subprocess exit status disagreed with its response.",
            )

        exit_code = response.get("exit_code")
        if status == "succeeded":
            if (
                isinstance(exit_code, bool)
                or not isinstance(exit_code, int)
                or exit_code != 0
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="A succeeded Mirage job must report guest exit_code 0.",
                )
            if response.get("error") is not None:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="A succeeded Mirage response cannot include an error.",
                )
        elif status == "failed":
            if exit_code is not None and (
                isinstance(exit_code, bool)
                or not isinstance(exit_code, int)
                or exit_code == 0
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="A failed Mirage job must omit exit_code or report a non-zero integer.",
                )
        elif exit_code is not None:
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error=f"A {status} Mirage response must not include guest exit_code.",
            )

        stdout = response.get("stdout", "")
        stderr = response.get("stderr", "")
        if not isinstance(stdout, str) or not isinstance(stderr, str):
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage stdout and stderr must be strings.",
            )
        if (
            len(stdout.encode("utf-8")) > 64 * 1024
            or len(stderr.encode("utf-8")) > 64 * 1024
        ):
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage guest logs exceeded the protocol v1 per-stream limit.",
            )

        guest: GuestEnvironment | None = None
        raw_guest = response.get("guest")
        if raw_guest is not None:
            if not isinstance(raw_guest, dict) or set(raw_guest) != {
                "os",
                "distribution",
                "distribution_version",
                "image_version",
                "architecture",
                "profile",
                "capabilities",
            }:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage guest metadata does not match protocol v1.",
                )
            string_fields = (
                "os",
                "distribution",
                "distribution_version",
                "image_version",
                "architecture",
                "profile",
            )
            if any(not isinstance(raw_guest.get(key), str) for key in string_fields):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage guest metadata fields must be strings.",
                )
            raw_capabilities = raw_guest.get("capabilities")
            if not isinstance(raw_capabilities, list) or any(
                not isinstance(item, str) for item in raw_capabilities
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage guest capabilities must be a string list.",
                )
            try:
                guest = GuestEnvironment(
                    **{key: raw_guest[key] for key in string_fields},
                    capabilities=tuple(raw_capabilities),
                )
            except ValueError as exc:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error=f"Mirage guest metadata rejected: {exc}",
                )
        if status == "succeeded":
            if guest is None:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="A successful Mirage response must identify its guest environment.",
                )
            if (
                guest.os != "linux"
                or guest.distribution != "Alpine Linux"
                or guest.distribution_version != "3.24.4"
                or guest.image_version != "alpine-3.24.4-aarch64-base"
                or guest.architecture != "aarch64"
                or guest.profile != "base"
                or not ALPINE_BASE_REQUIRED_CAPABILITIES.issubset(guest.capabilities)
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage succeeded in a guest that does not match pinned Alpine Base profile v1.",
                )

        raw_artifacts = response["artifacts"]
        if not isinstance(raw_artifacts, list) or len(raw_artifacts) > MAX_ARTIFACTS:
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="Mirage artifacts exceeded the protocol v1 limit.",
            )
        artifacts: list[ExecutionArtifact] = []
        artifact_total = 0
        artifact_names: set[str] = set()
        for index, item in enumerate(raw_artifacts):
            if (
                not isinstance(item, dict)
                or set(item) - {"name", "size", "sha256", "data_base64"}
                or not {"name", "size", "sha256"}.issubset(item)
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage returned invalid artifact metadata.",
                )
            name, size, sha256 = item["name"], item["size"], item["sha256"]
            if not isinstance(name, str) or not isinstance(sha256, str):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage returned invalid artifact field types.",
                )
            if isinstance(size, bool) or not isinstance(size, int):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage artifact size must be an integer.",
                )
            if size < 0 or size > MAX_ARTIFACT_BYTES:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage artifact exceeded the 128 KiB per-file limit.",
                )
            if name in artifact_names:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage returned duplicate artifact names.",
                )
            artifact_names.add(name)
            artifact_total += size
            if artifact_total > MAX_ARTIFACT_PAYLOAD_BYTES:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage artifacts exceeded the 256 KiB aggregate limit.",
                )
            encoded_payload = item.get("data_base64", "")
            if not isinstance(encoded_payload, str):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage artifact data_base64 must be a string.",
                )
            try:
                decoded_payload = base64.b64decode(encoded_payload, validate=True)
            except (ValueError, binascii.Error):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage returned invalid base64 artifact data.",
                )
            if (
                len(decoded_payload) != size
                or hashlib.sha256(decoded_payload).hexdigest() != sha256
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage artifact payload did not match its declared size and SHA-256.",
                )
            try:
                artifacts.append(
                    ExecutionArtifact(
                        artifact_id=f"{expected_job_id}:{index}",
                        name=name,
                        size_bytes=size,
                        sha256=sha256,
                        data_base64=encoded_payload,
                    )
                )
            except ValueError as exc:
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error=f"Mirage artifact metadata rejected: {exc}",
                )

        raw_error = response.get("error")
        error_text = ""
        if raw_error is not None:
            if (
                not isinstance(raw_error, dict)
                or set(raw_error) != {"code", "message"}
                or not isinstance(raw_error["code"], str)
                or not isinstance(raw_error["message"], str)
                or not raw_error["code"]
                or not raw_error["message"]
                or len(raw_error["code"]) > 128
                or len(raw_error["message"]) > 2000
            ):
                return BackendJobSnapshot(
                    expected_job_id,
                    "failed",
                    error="Mirage returned invalid error metadata.",
                )
            error_text = f"{raw_error['code']}: {raw_error['message']}"
        elif status != "succeeded":
            return BackendJobSnapshot(
                expected_job_id,
                "failed",
                error="A non-success Mirage response must include an error.",
            )

        log_parts = []
        if stdout:
            log_parts.append(f"[guest stdout]\n{stdout}")
        if stderr:
            log_parts.append(f"[guest stderr]\n{stderr}")
        if host_stderr:
            log_parts.append(f"[mirage-execd stderr]\n{host_stderr}")
        if host_stderr_overflow:
            log_parts.append("[mirage-execd stderr truncated]")
        logs = "\n".join(log_parts)
        if status == "failed" and exit_code not in {None, 0}:
            error_text = error_text or f"Guest exited with status {exit_code}."
        if status == "succeeded" and return_code != 0:
            # The process/response consistency check above already rejects it.
            error_text = "Mirage subprocess returned a non-zero exit status."
        return BackendJobSnapshot(
            job_id=expected_job_id,
            state=status,
            exit_code=exit_code,
            logs=logs,
            artifacts=tuple(artifacts),
            guest=guest,
            error=error_text,
        )

    @staticmethod
    def _signal_group(process: subprocess.Popen[bytes], signum: int) -> None:
        if process.poll() is not None:
            return
        with suppress(ProcessLookupError):
            os.killpg(process.pid, signum)


def configure_crew_execution(
    environ: Mapping[str, str] | None = None,
) -> CrewExecutionCoordinator:
    """Build the app coordinator, disabled unless explicit local opt-in is set."""
    return CrewExecutionCoordinator(
        LocalMirageExecutionBackend.from_environment(environ)
    )


def _trusted_executable(value: str | Path) -> Path:
    raw = Path(value)
    if not raw.is_absolute():
        raise ValueError("mirage-execd must be configured with an absolute path.")
    resolved = raw.resolve(strict=True)
    metadata = resolved.stat()
    if not stat.S_ISREG(metadata.st_mode):
        raise ValueError("mirage-execd must be a regular file.")
    current_uid = os.getuid() if hasattr(os, "getuid") else metadata.st_uid
    if metadata.st_uid not in {0, current_uid}:
        raise ValueError("mirage-execd must be owned by root or the current user.")
    if metadata.st_mode & (stat.S_IWGRP | stat.S_IWOTH | stat.S_ISUID | stat.S_ISGID):
        raise ValueError("mirage-execd cannot be group/world writable or set-ID.")
    if not os.access(resolved, os.X_OK):
        raise ValueError("mirage-execd is not executable.")
    return resolved


def _build_child_environment(values: Mapping[str, str]) -> dict[str, str]:
    unknown = set(values) - set(_ALLOWED_MIRAGE_ENV)
    if unknown:
        raise ValueError(
            "Only the documented MIRAGE_VZ_HELPER/kernel/initrd settings may be passed to mirage-execd."
        )
    child_environment: dict[str, str] = {}
    for key in _ALLOWED_MIRAGE_ENV:
        value = str(values.get(key) or "").strip()
        if not value:
            continue
        path = Path(value)
        if not path.is_absolute():
            raise ValueError(f"{key} must be an absolute path.")
        if key == "MIRAGE_VZ_HELPER":
            child_environment[key] = str(_trusted_executable(path))
        else:
            resolved = path.resolve(strict=True)
            if not resolved.is_file():
                raise ValueError(f"{key} must point to a regular file.")
            child_environment[key] = str(resolved)
    return child_environment
