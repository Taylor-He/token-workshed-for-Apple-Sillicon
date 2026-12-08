# SPDX-License-Identifier: Apache-2.0
"""Fail-closed coordinator interface for isolated Workshed Crew guest jobs.

This interface is deliberately separate from Crew's text-only ``crew.v1``
inference worker. It does not execute shell commands or select a host.
"""

from __future__ import annotations

import math
import re
import time
from dataclasses import dataclass
from threading import Event
from typing import Literal, Protocol

EXECUTION_CONTRACT_VERSION = "mirage.execution.v1"
SMOKE_TEST_TASK_KIND = "guest_smoke_test"
ALPINE_BASE_TASK_KIND = "alpine_base_workspace_echo"
ALPINE_BASE_TASK_INPUT = b"Token Workshed Alpine Base fixed task v1\n"
ALPINE_BASE_TASK_OUTPUT_NAME = "output.txt"
ALPINE_BASE_REQUIRED_CAPABILITIES = frozenset(
    {
        "busybox-shell",
        "workspace-copy",
        "artifact-return-128k",
        "no-network-device",
    }
)
MAX_EXECUTION_TIMEOUT_SECONDS = 600.0
MAX_LOG_BYTES = 16 * 1024
MAX_ARTIFACTS = 16
MAX_ARTIFACT_BYTES = 128 * 1024
MAX_ARTIFACT_PAYLOAD_BYTES = 256 * 1024
_CANCELLED_LOG = "\n[log output truncated]"

BackendJobState = Literal[
    "queued", "running", "succeeded", "failed", "timed_out", "cancelled"
]
ExecutionState = Literal["succeeded", "failed", "cancelled", "timed_out"]


class CrewExecutionError(RuntimeError):
    """Base error for the isolated guest execution seam."""


class BackendUnavailableError(CrewExecutionError):
    """Raised when no explicitly enabled guest backend is available."""


class BackendContractError(CrewExecutionError):
    """Raised when an adapter violates the provisional backend contract."""


@dataclass(frozen=True, slots=True)
class BackendAvailability:
    backend_id: str
    available: bool
    reason: str = ""
    api_version: str = EXECUTION_CONTRACT_VERSION


@dataclass(frozen=True, slots=True)
class GuestEnvironment:
    """Verified, bounded guest identity returned by Mirage protocol v1."""

    os: str
    distribution: str
    distribution_version: str
    image_version: str
    architecture: str
    profile: str
    capabilities: tuple[str, ...] = ()

    def __post_init__(self) -> None:
        for field_name in (
            "os",
            "distribution",
            "distribution_version",
            "image_version",
            "architecture",
            "profile",
        ):
            value = str(getattr(self, field_name) or "").strip()
            if not value or len(value) > 128 or any(ord(char) < 32 for char in value):
                raise ValueError(f"Mirage guest {field_name} is invalid.")
            object.__setattr__(self, field_name, value)
        capabilities = tuple(str(item).strip() for item in self.capabilities or ())
        if len(capabilities) > 32 or any(
            not item or len(item) > 128 or any(ord(char) < 32 for char in item)
            for item in capabilities
        ):
            raise ValueError("Mirage guest capabilities are invalid.")
        object.__setattr__(self, "capabilities", capabilities)


@dataclass(frozen=True, slots=True)
class CrewExecutionRequest:
    """The first slice permits only named, fixed, harmless guest tasks.

    There are intentionally no command, workspace path, host, credentials,
    mount, or networking fields in this request.
    """

    task_id: str
    task_kind: Literal["guest_smoke_test", "alpine_base_workspace_echo"] = (
        SMOKE_TEST_TASK_KIND
    )
    timeout_seconds: float = 60.0
    api_version: str = EXECUTION_CONTRACT_VERSION

    def __post_init__(self) -> None:
        task_id = str(self.task_id or "").strip()
        if not task_id or len(task_id) > 128:
            raise ValueError("Crew execution task ID must be 1 to 128 characters.")
        object.__setattr__(self, "task_id", task_id)
        if self.api_version != EXECUTION_CONTRACT_VERSION:
            raise ValueError(
                f"Unsupported execution contract version: {self.api_version!r}."
            )
        if not isinstance(self.task_kind, str) or self.task_kind not in (
            SMOKE_TEST_TASK_KIND,
            ALPINE_BASE_TASK_KIND,
        ):
            raise ValueError(
                "Only fixed, allowlisted guest tasks are available in this interface."
            )
        timeout = float(self.timeout_seconds)
        if (
            not math.isfinite(timeout)
            or timeout <= 0
            or timeout > MAX_EXECUTION_TIMEOUT_SECONDS
        ):
            raise ValueError(
                f"Execution timeout must be greater than 0 and at most {MAX_EXECUTION_TIMEOUT_SECONDS:g} seconds."
            )
        object.__setattr__(self, "timeout_seconds", timeout)


@dataclass(frozen=True, slots=True)
class ExecutionArtifact:
    """Bounded artifact record; host paths never cross this API."""

    artifact_id: str
    name: str
    media_type: str = "application/octet-stream"
    size_bytes: int = 0
    sha256: str = ""
    data_base64: str = ""

    def __post_init__(self) -> None:
        artifact_id = str(self.artifact_id or "").strip()
        name = str(self.name or "").strip()
        if not artifact_id or len(artifact_id) > 128:
            raise ValueError("Artifact ID must be 1 to 128 characters.")
        if not name or len(name) > 160 or "/" in name or "\\" in name:
            raise ValueError("Artifact name must be a short filename without a path.")
        if (
            isinstance(self.size_bytes, bool)
            or not isinstance(self.size_bytes, int)
            or self.size_bytes < 0
        ):
            raise ValueError("Artifact size must be a non-negative integer.")
        digest = str(self.sha256 or "").strip().lower()
        if digest and not re.fullmatch(r"[0-9a-f]{64}", digest):
            raise ValueError(
                "Artifact SHA-256 must be 64 hexadecimal characters when provided."
            )
        object.__setattr__(self, "artifact_id", artifact_id)
        object.__setattr__(self, "name", name)
        object.__setattr__(self, "size_bytes", self.size_bytes)
        object.__setattr__(
            self, "media_type", str(self.media_type or "application/octet-stream")[:120]
        )
        object.__setattr__(self, "sha256", digest)
        payload = str(self.data_base64 or "")
        if len(payload) > (MAX_ARTIFACT_BYTES * 4 // 3) + 8:
            raise ValueError("Artifact payload exceeds the protocol v1 limit.")
        object.__setattr__(self, "data_base64", payload)


def _bounded_logs(value: str) -> str:
    raw = str(value or "").encode("utf-8", errors="replace")
    if len(raw) <= MAX_LOG_BYTES:
        return raw.decode("utf-8", errors="replace")
    marker = _CANCELLED_LOG.encode("utf-8")
    body = raw[: MAX_LOG_BYTES - len(marker)].decode("utf-8", errors="ignore")
    return body + _CANCELLED_LOG


@dataclass(frozen=True, slots=True)
class BackendJobSnapshot:
    job_id: str
    state: BackendJobState
    exit_code: int | None = None
    logs: str = ""
    artifacts: tuple[ExecutionArtifact, ...] = ()
    guest: GuestEnvironment | None = None
    error: str = ""

    def __post_init__(self) -> None:
        job_id = str(self.job_id or "").strip()
        if not job_id or len(job_id) > 128:
            raise ValueError("Backend job ID must be 1 to 128 characters.")
        if self.state not in {
            "queued",
            "running",
            "succeeded",
            "failed",
            "timed_out",
            "cancelled",
        }:
            raise ValueError(f"Unsupported backend job state: {self.state!r}.")
        if self.exit_code is not None and (
            isinstance(self.exit_code, bool) or not isinstance(self.exit_code, int)
        ):
            raise ValueError("Backend exit code must be an integer or null.")
        items = tuple(self.artifacts or ())[:MAX_ARTIFACTS]
        if any(not isinstance(item, ExecutionArtifact) for item in items):
            raise ValueError("Backend artifacts must contain bounded artifact records.")
        if self.guest is not None and not isinstance(self.guest, GuestEnvironment):
            raise ValueError("Backend guest metadata must be a verified guest record.")
        object.__setattr__(self, "job_id", job_id)
        object.__setattr__(self, "logs", _bounded_logs(self.logs))
        object.__setattr__(self, "artifacts", items)
        object.__setattr__(self, "error", str(self.error or "")[:1000])


@dataclass(frozen=True, slots=True)
class CrewExecutionOutcome:
    task_id: str
    backend_id: str
    backend_job_id: str | None
    state: ExecutionState
    exit_code: int | None = None
    logs: str = ""
    artifacts: tuple[ExecutionArtifact, ...] = ()
    guest: GuestEnvironment | None = None
    error: str = ""
    api_version: str = EXECUTION_CONTRACT_VERSION

    def __post_init__(self) -> None:
        object.__setattr__(self, "logs", _bounded_logs(self.logs))
        object.__setattr__(
            self, "artifacts", tuple(self.artifacts or ())[:MAX_ARTIFACTS]
        )
        if self.guest is not None and not isinstance(self.guest, GuestEnvironment):
            raise ValueError("Execution outcome guest metadata is invalid.")
        object.__setattr__(self, "error", str(self.error or "")[:1000])


class CrewExecutionBackend(Protocol):
    """Versioned job lifecycle expected from an eventual Mirage adapter.

    ``cancel_job`` must return a snapshot that confirms the guest stopped;
    merely accepting a cancellation request is not enough to report cleanup.
    """

    @property
    def availability(self) -> BackendAvailability: ...

    def submit(self, request: CrewExecutionRequest) -> str: ...

    def get_job(self, job_id: str) -> BackendJobSnapshot: ...

    def cancel_job(self, job_id: str) -> BackendJobSnapshot: ...


class DisabledCrewExecutionBackend:
    """Production default. No host or guest execution is configured."""

    _reason = "Guest execution is disabled. Connect and verify a compatible Mirage backend before running Crew jobs."

    def __init__(self, reason: str | None = None) -> None:
        self._disabled_reason = str(reason or self._reason)[:1000]

    @property
    def availability(self) -> BackendAvailability:
        return BackendAvailability(
            backend_id="disabled", available=False, reason=self._disabled_reason
        )

    def submit(self, _request: CrewExecutionRequest) -> str:
        raise BackendUnavailableError(self._disabled_reason)

    def get_job(self, _job_id: str) -> BackendJobSnapshot:
        raise BackendUnavailableError(self._disabled_reason)

    def cancel_job(self, _job_id: str) -> BackendJobSnapshot:
        raise BackendUnavailableError(self._disabled_reason)


class CrewExecutionCoordinator:
    """Orchestrates a backend job without providing a host execution fallback."""

    def __init__(
        self,
        backend: CrewExecutionBackend | None = None,
        *,
        poll_interval_seconds: float = 0.05,
    ) -> None:
        self.backend: CrewExecutionBackend = backend or DisabledCrewExecutionBackend()
        self.poll_interval_seconds = max(0.001, min(float(poll_interval_seconds), 1.0))

    def capability(self) -> dict[str, str | bool]:
        availability = self.backend.availability
        return {
            "api_version": EXECUTION_CONTRACT_VERSION,
            "backend_id": availability.backend_id,
            "available": availability.available,
            "reason": availability.reason,
        }

    def close(self) -> None:
        """Stop any backend-managed jobs when the application is closing."""
        close = getattr(self.backend, "close", None)
        if callable(close):
            close()

    def execute(
        self,
        request: CrewExecutionRequest,
        *,
        cancellation_event: Event | None = None,
    ) -> CrewExecutionOutcome:
        availability = self.backend.availability
        if not availability.available:
            raise BackendUnavailableError(
                availability.reason or "No Crew guest execution backend is available."
            )
        if availability.api_version != EXECUTION_CONTRACT_VERSION:
            raise BackendContractError(
                f"Backend contract {availability.api_version!r} does not match "
                f"{EXECUTION_CONTRACT_VERSION!r}."
            )
        if cancellation_event is not None and cancellation_event.is_set():
            return CrewExecutionOutcome(
                task_id=request.task_id,
                backend_id=availability.backend_id,
                backend_job_id=None,
                state="cancelled",
            )

        try:
            backend_job_id = str(self.backend.submit(request) or "").strip()
        except BackendUnavailableError:
            raise
        except Exception as exc:
            raise CrewExecutionError(
                f"Guest backend did not accept the Crew job: {type(exc).__name__}: {exc}"
            ) from exc
        if not backend_job_id or len(backend_job_id) > 128:
            raise BackendContractError("Guest backend returned an invalid job ID.")

        # A local Mirage process has its own guest timeout and then needs a
        # short window to return its cleanup-confirmed final response.
        timeout_grace = max(
            0.0, float(getattr(self.backend, "timeout_response_grace_seconds", 0.0))
        )
        deadline = time.monotonic() + request.timeout_seconds + timeout_grace
        while True:
            if cancellation_event is not None and cancellation_event.is_set():
                return self._cancel_job(
                    request, availability.backend_id, backend_job_id, "cancelled"
                )
            try:
                snapshot = self.backend.get_job(backend_job_id)
                self._validate_snapshot(snapshot, backend_job_id)
            except Exception as exc:
                cancellation = self._try_cancel(backend_job_id)
                detail = (
                    f"Guest backend status check failed: {type(exc).__name__}: {exc}"
                )
                if cancellation is None:
                    detail += "; cancellation could not be confirmed"
                else:
                    detail += "; guest stop was confirmed"
                return CrewExecutionOutcome(
                    task_id=request.task_id,
                    backend_id=availability.backend_id,
                    backend_job_id=backend_job_id,
                    state="failed",
                    logs=cancellation.logs if cancellation else "",
                    artifacts=cancellation.artifacts if cancellation else (),
                    guest=cancellation.guest if cancellation else None,
                    error=detail,
                )

            if snapshot.state in {"succeeded", "failed", "timed_out", "cancelled"}:
                return self._outcome(request, availability.backend_id, snapshot)

            remaining = deadline - time.monotonic()
            if remaining <= 0:
                return self._cancel_job(
                    request, availability.backend_id, backend_job_id, "timed_out"
                )
            wait_for = min(self.poll_interval_seconds, remaining)
            if cancellation_event is None:
                time.sleep(wait_for)
            elif cancellation_event.wait(wait_for):
                return self._cancel_job(
                    request, availability.backend_id, backend_job_id, "cancelled"
                )

    def _try_cancel(self, backend_job_id: str) -> BackendJobSnapshot | None:
        try:
            snapshot = self.backend.cancel_job(backend_job_id)
            self._validate_snapshot(snapshot, backend_job_id)
            return (
                snapshot
                if snapshot.state in {"succeeded", "failed", "timed_out", "cancelled"}
                else None
            )
        except Exception:
            return None

    def _cancel_job(
        self,
        request: CrewExecutionRequest,
        backend_id: str,
        backend_job_id: str,
        requested_state: Literal["cancelled", "timed_out"],
    ) -> CrewExecutionOutcome:
        try:
            snapshot = self.backend.cancel_job(backend_job_id)
            self._validate_snapshot(snapshot, backend_job_id)
        except Exception as exc:
            return CrewExecutionOutcome(
                task_id=request.task_id,
                backend_id=backend_id,
                backend_job_id=backend_job_id,
                state="failed",
                error=f"Cancellation could not be confirmed: {type(exc).__name__}: {exc}",
            )
        if snapshot.state == "cancelled":
            return self._outcome(
                request, backend_id, snapshot, state_override=requested_state
            )
        if snapshot.state in {"succeeded", "failed", "timed_out"}:
            return self._outcome(request, backend_id, snapshot)
        return CrewExecutionOutcome(
            task_id=request.task_id,
            backend_id=backend_id,
            backend_job_id=backend_job_id,
            state="failed",
            logs=snapshot.logs,
            artifacts=snapshot.artifacts,
            error=f"Cancellation was requested but the backend still reports {snapshot.state!r}.",
        )

    @staticmethod
    def _validate_snapshot(snapshot: BackendJobSnapshot, expected_job_id: str) -> None:
        if not isinstance(snapshot, BackendJobSnapshot):
            raise BackendContractError(
                "Guest backend returned an invalid job snapshot."
            )
        if snapshot.job_id != expected_job_id:
            raise BackendContractError(
                "Guest backend returned a snapshot for a different job ID."
            )

    @staticmethod
    def _outcome(
        request: CrewExecutionRequest,
        backend_id: str,
        snapshot: BackendJobSnapshot,
        *,
        state_override: ExecutionState | None = None,
    ) -> CrewExecutionOutcome:
        state: ExecutionState = state_override or snapshot.state  # type: ignore[assignment]
        error = snapshot.error
        if snapshot.state == "succeeded" and snapshot.exit_code not in {None, 0}:
            state = "failed"
            error = error or "Backend reported success with a non-zero exit code."
        return CrewExecutionOutcome(
            task_id=request.task_id,
            backend_id=backend_id,
            backend_job_id=snapshot.job_id,
            state=state,
            exit_code=snapshot.exit_code,
            logs=snapshot.logs,
            artifacts=snapshot.artifacts,
            guest=snapshot.guest,
            error=error,
        )
