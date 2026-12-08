# SPDX-License-Identifier: Apache-2.0
"""Versioned local Mirage managed-instance client for Workshed Crew."""

from __future__ import annotations

import json
import os
import platform
import queue
import subprocess
import sys
import threading
import uuid
from collections.abc import Mapping
from contextlib import suppress
from pathlib import Path
from typing import Any

from .mirage_execution_backend import _trusted_executable

INSTANCE_PROTOCOL = "mirage.instance.v1"
EXECUTABLE_ENV = "TOKEN_WORKSHED_MIRAGE_INSTANCE_EXECD"
RESOURCES_ENV = "TOKEN_WORKSHED_APP_RESOURCES"
MAX_REQUEST_BYTES = 1 << 20
MAX_RESPONSE_BYTES = 1 << 20
MAX_STDERR_BYTES = 64 << 10


class MirageInstanceError(RuntimeError):
    def __init__(self, code: str, message: str, response: dict[str, Any] | None = None):
        super().__init__(message)
        self.code = code
        self.response = response or {}


class DisabledMirageInstanceBackend:
    backend_id = "disabled"

    def __init__(self, reason: str):
        self.reason = reason

    def capability(self) -> dict[str, Any]:
        return {
            "api_version": INSTANCE_PROTOCOL,
            "backend_id": self.backend_id,
            "available": False,
            "reason": self.reason,
        }

    def request(self, operation: str, bot_id: str, **kwargs: Any) -> dict[str, Any]:
        raise MirageInstanceError("backend_unavailable", self.reason)

    def close(self) -> None:
        return None


class LocalMirageInstanceBackend:
    """A persistent, request-correlated JSONL connection to trusted mirage-execd."""

    backend_id = "local-mirage-instance-manager"

    def __init__(
        self,
        executable_path: str | Path,
        *,
        arguments: tuple[str, ...] = ("--serve",),
        child_environment: Mapping[str, str] | None = None,
    ) -> None:
        self.executable_path = _trusted_executable(executable_path)
        self.arguments = arguments
        self.child_environment = _safe_child_environment(child_environment or {})
        self._process: subprocess.Popen[bytes] | None = None
        self._process_lock = threading.RLock()
        self._write_lock = threading.Lock()
        self._pending_lock = threading.Lock()
        self._pending: dict[str, queue.Queue[dict[str, Any] | BaseException]] = {}
        self._stderr_lock = threading.Lock()
        self._stderr = bytearray()
        self._closed = False
        self._failure: str | None = None
        self._probed = False

    @classmethod
    def from_environment(
        cls,
        environ: Mapping[str, str] | None = None,
        *,
        system: str | None = None,
        machine: str | None = None,
    ) -> LocalMirageInstanceBackend | DisabledMirageInstanceBackend:
        env = os.environ if environ is None else environ
        host_system = (system or platform.system()).casefold()
        host_machine = (machine or platform.machine()).casefold()
        if host_system != "darwin" or host_machine not in {"arm64", "aarch64"}:
            return DisabledMirageInstanceBackend(
                "Managed local Mirage Bots currently require Apple Silicon macOS."
            )

        explicit = str(env.get(EXECUTABLE_ENV) or "").strip()
        resources = str(env.get(RESOURCES_ENV) or "").strip()
        candidates: list[tuple[Path, str | None]] = (
            [(Path(explicit), resources or None)] if explicit else []
        )
        if resources and not explicit:
            candidates.append((Path(resources) / "mirage-execd", resources))
        frozen_root = getattr(sys, "_MEIPASS", None)
        if frozen_root and not explicit and not resources:
            candidates.append((Path(frozen_root) / "mirage-execd", str(frozen_root)))
        for candidate, resource_root in candidates:
            if not candidate.is_absolute():
                continue
            try:
                child_environment = dict(env)
                if resource_root:
                    child_environment[RESOURCES_ENV] = resource_root
                else:
                    child_environment[RESOURCES_ENV] = str(candidate.parent)
                return cls(candidate, child_environment=child_environment)
            except (OSError, ValueError):
                continue
        return DisabledMirageInstanceBackend(
            "The managed Mirage runtime is not included in this app build yet."
        )

    def capability(self) -> dict[str, Any]:
        if not self._probed and self._failure is None and not self._closed:
            try:
                self.request("list", "", timeout_seconds=3.0)
            except MirageInstanceError as exc:
                self._fail(f"The local Mirage manager did not pass its protocol check: {exc}")
            self._probed = True
        failure = self._failure
        if self._closed:
            failure = failure or "The local Mirage manager has been closed."
        return {
            "api_version": INSTANCE_PROTOCOL,
            "backend_id": self.backend_id,
            "available": failure is None,
            "reason": failure,
        }

    def request(
        self,
        operation: str,
        bot_id: str,
        *,
        config: dict[str, Any] | None = None,
        task: dict[str, Any] | None = None,
        timeout_seconds: float = 300.0,
    ) -> dict[str, Any]:
        if operation not in {
            "prepare",
            "create",
            "retry",
            "status",
            "list",
            "task",
            "cancel",
            "stop",
            "destroy",
        }:
            raise MirageInstanceError("invalid_operation", "Unsupported Mirage instance operation.")
        request_id = uuid.uuid4().hex
        message: dict[str, Any] = {
            "protocol": INSTANCE_PROTOCOL,
            "request_id": request_id,
            "operation": operation,
        }
        if operation != "list":
            message["bot_id"] = bot_id
        if config is not None:
            message["config"] = config
        if task is not None:
            message["task"] = task
        payload = json.dumps(message, separators=(",", ":")).encode("utf-8") + b"\n"
        if len(payload) > MAX_REQUEST_BYTES:
            raise MirageInstanceError("request_too_large", "Mirage instance request exceeds 1 MiB.")

        response_queue: queue.Queue[dict[str, Any] | BaseException] = queue.Queue(maxsize=1)
        with self._pending_lock:
            if self._closed:
                raise MirageInstanceError("backend_closed", "The local Mirage manager is closed.")
            if self._failure:
                raise MirageInstanceError("backend_unavailable", self._failure)
            self._pending[request_id] = response_queue

        try:
            process = self._ensure_process()
            if process.stdin is None:
                raise MirageInstanceError("manager_io_failed", "The Mirage manager has no input stream.")
            with self._write_lock:
                process.stdin.write(payload)
                process.stdin.flush()
            try:
                response_or_error = response_queue.get(timeout=max(0.2, timeout_seconds))
            except queue.Empty as exc:
                raise MirageInstanceError(
                    "manager_timeout",
                    "The Mirage manager did not finish this request before the timeout. Its state can be inspected or retried.",
                ) from exc
            if isinstance(response_or_error, BaseException):
                raise MirageInstanceError("manager_io_failed", str(response_or_error))
            response = response_or_error
            try:
                self._validate_response(response, request_id, operation, bot_id)
            except MirageInstanceError as exc:
                if exc.code in {
                    "protocol_mismatch",
                    "response_mismatch",
                    "instance_owner_mismatch",
                    "invalid_response",
                }:
                    self._fail(str(exc))
                raise
            error = response.get("error")
            if isinstance(error, dict):
                code = str(error.get("code") or "mirage_request_failed")
                detail = str(error.get("message") or "The Mirage manager rejected the request.")
                raise MirageInstanceError(code, detail, response)
            return response
        except (BrokenPipeError, OSError) as exc:
            self._fail(f"The local Mirage manager stopped unexpectedly: {exc}")
            raise MirageInstanceError("manager_io_failed", self._failure or str(exc)) from exc
        finally:
            with self._pending_lock:
                self._pending.pop(request_id, None)

    def close(self, timeout_seconds: float = 35.0) -> None:
        with self._process_lock:
            self._closed = True
            process = self._process
            self._process = None
        if process is None:
            return
        if process.stdin is not None:
            with suppress(OSError):
                process.stdin.close()
        try:
            process.wait(timeout=max(0.2, timeout_seconds))
        except subprocess.TimeoutExpired:
            process.terminate()
            try:
                process.wait(timeout=5.0)
            except subprocess.TimeoutExpired:
                process.kill()
                process.wait(timeout=5.0)

    def _ensure_process(self) -> subprocess.Popen[bytes]:
        with self._process_lock:
            if self._closed:
                raise MirageInstanceError("backend_closed", "The local Mirage manager is closed.")
            if self._failure:
                raise MirageInstanceError("backend_unavailable", self._failure)
            if self._process is not None and self._process.poll() is None:
                return self._process
            try:
                process = subprocess.Popen(
                    [str(self.executable_path), *self.arguments],
                    stdin=subprocess.PIPE,
                    stdout=subprocess.PIPE,
                    stderr=subprocess.PIPE,
                    env=dict(self.child_environment),
                    bufsize=0,
                )
            except OSError as exc:
                self._failure = f"Could not start the bundled Mirage manager: {exc}"
                raise MirageInstanceError("manager_start_failed", self._failure) from exc
            self._process = process
            threading.Thread(
                target=self._read_stdout,
                args=(process,),
                name="workshed-mirage-manager-stdout",
                daemon=True,
            ).start()
            threading.Thread(
                target=self._read_stderr,
                args=(process,),
                name="workshed-mirage-manager-stderr",
                daemon=True,
            ).start()
            threading.Thread(
                target=self._watch_process,
                args=(process,),
                name="workshed-mirage-manager-watch",
                daemon=True,
            ).start()
            return process

    def _read_stdout(self, process: subprocess.Popen[bytes]) -> None:
        stream = process.stdout
        if stream is None:
            self._fail("The Mirage manager stdout stream is unavailable.")
            return
        while True:
            try:
                line = stream.readline(MAX_RESPONSE_BYTES + 1)
            except OSError as exc:
                self._fail(f"Could not read from the Mirage manager: {exc}")
                return
            if not line:
                return
            if len(line) > MAX_RESPONSE_BYTES or not line.endswith(b"\n"):
                self._fail("The Mirage manager response exceeded the 1 MiB protocol limit.")
                return
            try:
                response = json.loads(line)
            except (UnicodeDecodeError, json.JSONDecodeError) as exc:
                self._fail(f"The Mirage manager returned invalid JSON: {exc}")
                return
            if not isinstance(response, dict):
                self._fail("The Mirage manager returned a non-object response.")
                return
            request_id = str(response.get("request_id") or "")
            with self._pending_lock:
                pending = self._pending.get(request_id)
            if pending is None:
                self._fail("The Mirage manager returned an unknown request ID.")
                return
            try:
                pending.put_nowait(response)
            except queue.Full:
                self._fail("The Mirage manager returned more than one response for a request.")
                return

    def _read_stderr(self, process: subprocess.Popen[bytes]) -> None:
        stream = process.stderr
        if stream is None:
            return
        while True:
            try:
                chunk = stream.read(4096)
            except OSError:
                return
            if not chunk:
                return
            with self._stderr_lock:
                remaining = MAX_STDERR_BYTES - len(self._stderr)
                if remaining > 0:
                    self._stderr.extend(chunk[:remaining])

    def _watch_process(self, process: subprocess.Popen[bytes]) -> None:
        code = process.wait()
        with self._process_lock:
            if self._process is not process or self._closed:
                return
        with self._stderr_lock:
            detail = self._stderr.decode("utf-8", errors="replace").strip()
        message = f"The local Mirage manager exited with code {code}."
        if detail:
            message += f" {detail[:1000]}"
        self._fail(message)

    def _fail(self, message: str) -> None:
        with self._pending_lock:
            if self._failure is None:
                self._failure = message[:1200]
            pending = list(self._pending.values())
        error = RuntimeError(self._failure)
        for response_queue in pending:
            with suppress(queue.Full):
                response_queue.put_nowait(error)

    @staticmethod
    def _validate_response(
        response: dict[str, Any], request_id: str, operation: str, bot_id: str
    ) -> None:
        if response.get("protocol") != INSTANCE_PROTOCOL:
            raise MirageInstanceError(
                "protocol_mismatch", "The Mirage manager protocol version did not match.", response
            )
        if response.get("request_id") != request_id or response.get("operation") != operation:
            raise MirageInstanceError(
                "response_mismatch", "The Mirage manager response did not match the request.", response
            )
        if operation == "list":
            instances = response.get("instances", [])
            if not isinstance(instances, list) or any(
                not isinstance(item, dict) or not _safe_bot_id(item.get("bot_id"))
                for item in instances
            ):
                raise MirageInstanceError(
                    "invalid_response", "The Mirage manager returned an invalid instance list.", response
                )
            return
        instance = response.get("instance")
        if instance is not None and (
            not isinstance(instance, dict) or instance.get("bot_id") != bot_id
        ):
            raise MirageInstanceError(
                "instance_owner_mismatch", "The Mirage manager returned data for a different Bot.", response
            )


def configure_mirage_instances(
    environ: Mapping[str, str] | None = None,
) -> LocalMirageInstanceBackend | DisabledMirageInstanceBackend:
    return LocalMirageInstanceBackend.from_environment(environ)


def stable_mirage_bot_id(bot_id: str) -> str:
    """Map Workshed IDs to Mirage's strict 64-character owner-ID contract."""
    import hashlib

    digest = hashlib.sha256(("token-workshed.bot:" + str(bot_id)).encode("utf-8")).hexdigest()
    return "tw-" + digest[:61]


def mirage_instance_config(settings: dict[str, Any] | None) -> dict[str, Any]:
    if not isinstance(settings, dict):
        raise ValueError("This Bot has no versioned local Mirage resource configuration.")
    if settings.get("schema_version") != "workshed.bot.environment.v1":
        raise ValueError("This Bot's environment configuration version is unsupported.")
    resources = settings.get("resources")
    permissions = settings.get("permissions")
    if not isinstance(resources, dict) or not isinstance(permissions, dict):
        raise ValueError("This Bot's Mirage resources and permissions are incomplete.")
    return {
        "environment_profile": "base",
        "resources": {
            "cpu_count": int(resources["cpu_count"]),
            "memory_mib": int(resources["memory_mib"]),
            "disk_gib": int(resources["disk_gib"]),
        },
        "permissions": {
            "network_mode": str(permissions["network_mode"]),
            "host_mounts": False,
            "host_credentials": False,
        },
    }


def _safe_child_environment(environ: Mapping[str, str]) -> dict[str, str]:
    path_entries = ["/usr/bin", "/bin"]
    docker_cli_directory = _trusted_docker_cli_directory()
    if docker_cli_directory:
        path_entries.insert(0, docker_cli_directory)
    child = {"PATH": os.pathsep.join(path_entries), "HOME": str(Path.home())}
    agent_data_dir = _agent_data_directory(environ)
    mirage_storage = agent_data_dir / "mirage"
    child["MIRAGE_INSTANCE_ROOT"] = str(mirage_storage / "instances")
    child["MIRAGE_RUNTIME_CACHE"] = str(mirage_storage / "runtime")
    resources = str(environ.get(RESOURCES_ENV) or "").strip()
    bundled_source_root: Path | None = None
    if resources:
        candidate = Path(resources).expanduser().resolve(strict=True)
        if not candidate.is_dir():
            raise ValueError("Workshed app resources path is not a directory.")
        child[RESOURCES_ENV] = str(candidate)
        bundled_source_root = _bundled_mirage_source_root(candidate)
        if bundled_source_root is not None:
            child["MIRAGE_REPO_ROOT"] = str(bundled_source_root)
    # These are trusted app assets, not user-provided task paths or credentials.
    for key, bundled_name in (
        ("MIRAGE_VZ_INSTANCE_HELPER", "mirage-vz-instance"),
        ("MIRAGE_VZ_HELPER", "mirage-vz-helper"),
        ("MIRAGE_KERNEL_ARM64", "linux-arm64.Image"),
        ("MIRAGE_INITRD_ARM64", "alpine-base.initrd"),
    ):
        value = str(environ.get(key) or "").strip()
        if not value and key == "MIRAGE_VZ_INSTANCE_HELPER" and bundled_source_root is not None:
            candidate = bundled_source_root / ".build" / bundled_name
            if candidate.is_file():
                value = str(candidate)
        if not value and resources:
            candidate = Path(resources) / bundled_name
            if candidate.is_file():
                value = str(candidate)
        if value:
            resolved = Path(value).expanduser().resolve(strict=True)
            if not resolved.is_file():
                raise ValueError(f"Bundled Mirage asset {key} is not a regular file.")
            child[key] = str(resolved)
    return child


def _agent_data_directory(environ: Mapping[str, str]) -> Path:
    configured = str(environ.get("TOKEN_WORKSHED_AGENT_DATA_DIR") or "").strip()
    if configured:
        return Path(configured).expanduser().resolve(strict=False)
    if sys.platform == "darwin":
        return (
            Path.home()
            / "Library"
            / "Application Support"
            / "token-workshed-0.3.0"
        )
    if os.name == "nt":
        appdata = str(environ.get("APPDATA") or "").strip()
        base = Path(appdata) if appdata else Path.home() / "AppData" / "Roaming"
        return base / "token-workshed-0.3.0"
    xdg_data = str(environ.get("XDG_DATA_HOME") or "").strip()
    base = Path(xdg_data) if xdg_data else Path.home() / ".local" / "share"
    return base / "token-workshed-0.3.0"


def _bundled_mirage_source_root(resources: Path) -> Path | None:
    """Find the minimal packaged source context used to format Bot disks."""
    candidate = resources / "mirage-source"
    try:
        resolved_resources = resources.resolve(strict=True)
        source_root = candidate.resolve(strict=True)
    except OSError:
        return None
    if source_root.parent != resolved_resources or not source_root.is_dir():
        return None
    required_files = (
        "go.mod",
        "tools/macos-vz-instance/main.swift",
        "kernel/build-arm64.sh",
        "kernel/Containerfile",
        ".build/mirage-vz-instance",
        ".build/kernel-arm64/Image",
        ".build/kernel-arm64/kernel.version",
        ".build/kernel-arm64/kernel.config.sha256",
        ".build/mirage-alpine-3.24.4-aarch64-instance.cpio.gz",
        ".build/mirage-alpine-3.24.4-aarch64-instance.manifest",
    )
    for relative_path in required_files:
        path = source_root / relative_path
        try:
            info = path.lstat()
        except OSError:
            return None
        if info.st_mode & 0o170000 != 0o100000 or info.st_mode & 0o444 == 0:
            return None
    helper = source_root / ".build" / "mirage-vz-instance"
    if helper.stat().st_mode & 0o111 == 0:
        return None
    return source_root


def _docker_cli_locations() -> tuple[tuple[Path, ...], tuple[Path, ...]]:
    """Return standard Docker Desktop CLI paths without trusting caller PATH."""
    bundle_roots = (
        Path("/Applications/Docker.app/Contents/Resources/bin"),
        Path.home() / "Applications" / "Docker.app" / "Contents" / "Resources" / "bin",
    )
    candidates = (
        *(root / "docker" for root in bundle_roots),
        Path("/usr/local/bin/docker"),
        Path("/opt/homebrew/bin/docker"),
    )
    return candidates, bundle_roots


def _trusted_docker_cli_directory() -> str | None:
    """Expose only Docker Desktop's own CLI directory to the local manager."""
    candidates, bundle_roots = _docker_cli_locations()
    trusted_roots = tuple(root.resolve(strict=False) for root in bundle_roots)
    for candidate in candidates:
        try:
            resolved = candidate.resolve(strict=True)
            if not resolved.is_file() or not os.access(resolved, os.X_OK):
                continue
            if any(resolved.is_relative_to(root) for root in trusted_roots):
                return str(resolved.parent)
        except OSError:
            continue
    return None


def _safe_bot_id(value: Any) -> bool:
    text = str(value or "")
    return (
        1 <= len(text) <= 64
        and text[0].isascii()
        and text[0].isalnum()
        and all(character.isascii() and (character.isalnum() or character in "-_.") for character in text)
        and text not in {".", ".."}
    )
