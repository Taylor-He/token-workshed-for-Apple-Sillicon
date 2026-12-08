# SPDX-License-Identifier: Apache-2.0
"""Tests for the fail-closed Workshed Crew guest execution interface."""

from __future__ import annotations

import base64
import hashlib
import json
import shlex
import sqlite3
import sys
import textwrap
import threading
import time
from collections.abc import Callable
from pathlib import Path

import pytest
from fastapi.testclient import TestClient

from token_workshed_nextcore import css_svg_ui
from token_workshed_nextcore.agent import (
    mirage_execution_backend,
    mirage_instance_backend,
)
from token_workshed_nextcore.agent.crew_execution import (
    EXECUTION_CONTRACT_VERSION,
    MAX_LOG_BYTES,
    BackendAvailability,
    BackendJobSnapshot,
    BackendUnavailableError,
    CrewExecutionCoordinator,
    CrewExecutionRequest,
    ExecutionArtifact,
)
from token_workshed_nextcore.agent.crew_store import CrewStateStore
from token_workshed_nextcore.agent.mirage_execution_backend import (
    ENABLE_ENV,
    EXECUTABLE_ENV,
    LocalMirageExecutionBackend,
)
from token_workshed_nextcore.agent.mirage_instance_backend import (
    DisabledMirageInstanceBackend,
    LocalMirageInstanceBackend,
    MirageInstanceError,
    stable_mirage_bot_id,
)


class FakeCrewExecutionBackend:
    def __init__(
        self,
        snapshots: list[BackendJobSnapshot],
        *,
        on_get: Callable[[], None] | None = None,
        cancel_snapshot: BackendJobSnapshot | None = None,
    ) -> None:
        self._snapshots = list(snapshots)
        self._on_get = on_get
        self._cancel_snapshot = cancel_snapshot or BackendJobSnapshot(
            job_id="fake-job-1", state="cancelled"
        )
        self.submitted: list[CrewExecutionRequest] = []
        self.cancelled: list[str] = []

    @property
    def availability(self) -> BackendAvailability:
        return BackendAvailability(
            backend_id="fake-mirage",
            available=True,
            api_version=EXECUTION_CONTRACT_VERSION,
        )

    def submit(self, request: CrewExecutionRequest) -> str:
        self.submitted.append(request)
        return "fake-job-1"

    def get_job(self, job_id: str) -> BackendJobSnapshot:
        if self._on_get is not None:
            self._on_get()
        if not self._snapshots:
            return BackendJobSnapshot(job_id=job_id, state="running")
        if len(self._snapshots) == 1:
            return self._snapshots[0]
        return self._snapshots.pop(0)

    def cancel_job(self, job_id: str) -> BackendJobSnapshot:
        self.cancelled.append(job_id)
        return self._cancel_snapshot


def _request(**overrides: object) -> CrewExecutionRequest:
    values: dict[str, object] = {"task_id": "crew-task-1"}
    values.update(overrides)
    return CrewExecutionRequest(**values)  # type: ignore[arg-type]


def _bot_payload(**overrides: object) -> dict[str, object]:
    payload: dict[str, object] = {
        "name": "Research Bot",
        "description": "A private research role.",
        "instructions": "Answer carefully and cite sources.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
        "environment_profile": None,
    }
    payload.update(overrides)
    return payload


def test_production_default_is_disabled_and_rejects_guest_execution() -> None:
    coordinator = CrewExecutionCoordinator()

    assert coordinator.capability() == {
        "api_version": EXECUTION_CONTRACT_VERSION,
        "backend_id": "disabled",
        "available": False,
        "reason": "Guest execution is disabled. Connect and verify a compatible Mirage backend before running Crew jobs.",
    }
    with pytest.raises(BackendUnavailableError, match="execution is disabled"):
        coordinator.execute(_request())


def test_fake_backend_returns_bounded_success_and_artifact_metadata() -> None:
    artifact = ExecutionArtifact(
        artifact_id="artifact-1",
        name="smoke-result.txt",
        media_type="text/plain",
        size_bytes=2,
        sha256="a" * 64,
    )
    backend = FakeCrewExecutionBackend(
        [
            BackendJobSnapshot(
                job_id="fake-job-1",
                state="succeeded",
                exit_code=0,
                logs="guest ok",
                artifacts=(artifact,),
            )
        ]
    )

    result = CrewExecutionCoordinator(backend).execute(_request())

    assert result.state == "succeeded"
    assert result.backend_job_id == "fake-job-1"
    assert result.exit_code == 0
    assert result.logs == "guest ok"
    assert result.artifacts == (artifact,)
    assert backend.submitted[0].task_kind == "guest_smoke_test"
    with pytest.raises(ValueError, match="fixed, allowlisted"):
        _request(task_kind="shell_command")


def test_failed_backend_job_preserves_exit_code_and_error() -> None:
    backend = FakeCrewExecutionBackend(
        [
            BackendJobSnapshot(
                job_id="fake-job-1",
                state="failed",
                exit_code=7,
                logs="fixed smoke test failed",
                error="guest returned a non-zero status",
            )
        ]
    )

    result = CrewExecutionCoordinator(backend).execute(_request())

    assert result.state == "failed"
    assert result.exit_code == 7
    assert result.error == "guest returned a non-zero status"


def test_timeout_requests_and_confirms_guest_cancellation() -> None:
    backend = FakeCrewExecutionBackend(
        [BackendJobSnapshot(job_id="fake-job-1", state="running")]
    )

    result = CrewExecutionCoordinator(backend, poll_interval_seconds=0.001).execute(
        _request(timeout_seconds=0.01)
    )

    assert result.state == "timed_out"
    assert backend.cancelled == ["fake-job-1"]


def test_user_cancellation_requests_and_confirms_guest_stop() -> None:
    cancellation = threading.Event()
    backend = FakeCrewExecutionBackend(
        [BackendJobSnapshot(job_id="fake-job-1", state="running")],
        on_get=cancellation.set,
    )

    result = CrewExecutionCoordinator(backend, poll_interval_seconds=0.01).execute(
        _request(), cancellation_event=cancellation
    )

    assert result.state == "cancelled"
    assert backend.cancelled == ["fake-job-1"]


def test_cancellation_without_backend_confirmation_is_reported_as_failure() -> None:
    cancellation = threading.Event()
    backend = FakeCrewExecutionBackend(
        [BackendJobSnapshot(job_id="fake-job-1", state="running")],
        on_get=cancellation.set,
        cancel_snapshot=BackendJobSnapshot(job_id="fake-job-1", state="running"),
    )

    result = CrewExecutionCoordinator(backend, poll_interval_seconds=0.01).execute(
        _request(), cancellation_event=cancellation
    )

    assert result.state == "failed"
    assert "still reports 'running'" in result.error


def test_logs_are_limited_and_arbitrary_commands_are_not_part_of_the_request() -> None:
    snapshot = BackendJobSnapshot(
        job_id="fake-job-1",
        state="succeeded",
        exit_code=0,
        logs="x" * (MAX_LOG_BYTES * 2),
    )
    result = CrewExecutionCoordinator(FakeCrewExecutionBackend([snapshot])).execute(
        _request()
    )

    assert len(result.logs.encode("utf-8")) <= MAX_LOG_BYTES
    with pytest.raises(TypeError):
        CrewExecutionRequest(task_id="crew-task-2", command="echo unsafe")  # type: ignore[call-arg]


def test_app_dashboard_reports_guest_backend_disabled_without_changing_inference(
    tmp_path, monkeypatch
) -> None:
    monkeypatch.delenv(ENABLE_ENV, raising=False)
    monkeypatch.delenv(EXECUTABLE_ENV, raising=False)
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"

    with TestClient(app) as client:
        response = client.get(
            "/api/crew/dashboard",
            headers={"X-Token-Workshed-App-Session": "native-session-token"},
        )
        run = client.post(
            "/api/crew/execution/smoke",
            headers={"X-Token-Workshed-App-Session": "native-session-token"},
        )

    assert response.status_code == 200
    capability = response.json()["execution_capability"]
    assert capability["tools_enabled"] is False
    assert capability["guest_execution"]["available"] is False
    assert capability["guest_execution"]["backend_id"] == "disabled"
    bot_execution = capability["bot_execution"]
    assert {item["id"] for item in bot_execution["locations"]} == {
        "legacy_inference",
        "local_direct",
        "local_mirage",
        "remote_roboserver",
    }
    assert all(
        not item["available"]
        for item in bot_execution["locations"]
        if item["id"] != "legacy_inference"
    )
    mirage_profile = next(
        item
        for item in bot_execution["environment_profiles"]
        if item["id"] == "mirage.alpine-base"
    )
    assert mirage_profile["architecture"] == "aarch64"
    assert (
        "BusyBox shell (fixed task allowlist only)" in mirage_profile["available_tools"]
    )
    assert mirage_profile["resource_limits"] == {
        "cpu_cores": 8,
        "memory_mib": 16384,
        "storage_mib": 65536,
        "timeout_ms": None,
    }
    assert run.status_code == 503


def test_bot_chat_is_text_only_and_blocks_unavailable_execution_locations(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    seen: list[dict[str, object]] = []

    class _Manager:
        @staticmethod
        def running_models() -> list[dict[str, str]]:
            return [{"model": "test-model", "tool_call_parser": "hermes"}]

        @staticmethod
        def reasoning_parser_for_model(_model: str) -> str:
            return "qwen3"

    class _Agent:
        def __init__(self, **kwargs: object) -> None:
            seen.append(kwargs)
            self.kwargs = kwargs

        def run(self) -> dict[str, object]:
            callback = self.kwargs.get("on_event")
            if callable(callback):
                callback({"type": "answer_delta", "text": "Text answer."})
            return {"reply": "Text answer.", "model": "test-model", "metrics": {}}

    monkeypatch.setattr(css_svg_ui, "SGLangAgent", _Agent)
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = _Manager()
    legacy = app.state.crew_store.save_bot(_bot_payload())
    unavailable_bots = [
        app.state.crew_store.save_bot(
            _bot_payload(
                name=name,
                tool_scopes=["terminal"],
                execution_location=location,
                environment_profile={"id": profile_id, "version": 1},
            )
        )
        for name, location, profile_id in (
            ("Direct Mac Bot", "local_direct", "macos.local"),
            ("Mirage Bot", "local_mirage", "mirage.alpine-base"),
            ("RoboServer Bot", "remote_roboserver", "roboserver.server-mvm"),
        )
    ]
    message = "Please call the Token Workshed 0.3.0 terminal tool with read-only `pwd`."

    with TestClient(app) as client:
        legacy_response = client.post(
            "/api/chat/stream",
            headers={"X-Token-Workshed-App-Session": "native-session-token"},
            json={
                "model": "test-model",
                "message": message,
                "history": [],
                "crew_bot_id": legacy["id"],
            },
        )
        unavailable_responses = [
            client.post(
                "/api/chat/stream",
                headers={"X-Token-Workshed-App-Session": "native-session-token"},
                json={
                    "model": "test-model",
                    "message": message,
                    "history": [],
                    "crew_bot_id": bot["id"],
                },
            )
            for bot in unavailable_bots
        ]

    assert legacy_response.status_code == 200
    assert all(response.status_code == 200 for response in unavailable_responses)
    # A message in a Bot room is not an authorized Crew task, even when
    # the Bot is a legacy record and the configured model supports tools.
    assert len(seen) == 1 + len(unavailable_responses)
    assert seen[0]["tool_parser"] is None
    assert seen[0]["required_tool"] is None
    assert seen[0]["mcp_runtime"] is None
    assert "Text answer." in legacy_response.text
    for seen_agent, response in zip(seen[1:], unavailable_responses):
        assert seen_agent["tool_parser"] is None
        assert seen_agent["required_tool"] is None
        assert seen_agent["mcp_runtime"] is None
        events = [
            json.loads(line) for line in response.text.splitlines() if line.strip()
        ]
        assert any(
            event.get("type") == "tool_status"
            and "no fallback" in event.get("message", "")
            for event in events
        )


def test_omitted_new_bot_location_defaults_to_unavailable_mirage_profile(
    tmp_path: Path,
) -> None:
    store = CrewStateStore(tmp_path)
    omitted_settings = _bot_payload()
    omitted_settings.pop("execution_location")
    omitted_settings.pop("environment_profile")
    new_bot = store.save_bot(omitted_settings)

    assert new_bot["execution_location"] == "local_mirage"
    assert new_bot["environment_profile"]["id"] == "mirage.alpine-base"

    mirage = store.save_bot(
        _bot_payload(
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        ),
        new_bot["id"],
    )
    assert mirage["execution_location"] == "local_mirage"
    assert mirage["environment_profile"] == {
        "id": "mirage.alpine-base",
        "version": 1,
        "execution_location": "local_mirage",
        "label": "Mirage Alpine Base · v1",
        "operating_system": "Alpine Linux",
        "architecture": "aarch64",
        "available_tools": [
            "BusyBox shell (fixed task allowlist only)",
            "workspace-copy",
            "bounded artifact return",
        ],
        "resource_limits": {
            "cpu_cores": 8,
            "memory_mib": 16384,
            "storage_mib": 65536,
            "timeout_ms": None,
        },
        "available": False,
        "reason": mirage["environment_profile"]["reason"],
    }
    assert (
        store.bot_revisions(new_bot["id"])[0]["snapshot"]["environment_profile"]["id"]
        == "mirage.alpine-base"
    )

    # A client predating these fields can still edit the Bot without erasing them.
    old_editor_data = _bot_payload(name="Edited Bot")
    old_editor_data.pop("execution_location")
    old_editor_data.pop("environment_profile")
    updated = store.save_bot(old_editor_data, new_bot["id"])
    assert updated["execution_location"] == "local_mirage"
    assert updated["environment_profile"]["id"] == "mirage.alpine-base"


def test_crew_bot_execution_profile_requires_a_matching_versioned_location(
    tmp_path: Path,
) -> None:
    store = CrewStateStore(tmp_path)
    with pytest.raises(ValueError, match="Choose an environment profile"):
        store.save_bot(_bot_payload(execution_location="local_mirage"))
    with pytest.raises(ValueError, match="does not match"):
        store.save_bot(
            _bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "macos.local", "version": 1},
            )
        )
    with pytest.raises(ValueError, match="versioned environment profile"):
        store.save_bot(
            _bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": "current"},
            )
        )


def test_existing_crew_database_migrates_old_bots_to_legacy_inference(
    tmp_path: Path,
) -> None:
    root = tmp_path / "agent"
    root.mkdir()
    database = root / "crew-state.sqlite3"
    with sqlite3.connect(database) as db:
        db.execute(
            "CREATE TABLE crew_bots (id TEXT PRIMARY KEY, name TEXT NOT NULL, description TEXT NOT NULL DEFAULT '', instructions TEXT NOT NULL, starters_json TEXT NOT NULL DEFAULT '[]', knowledge_files_json TEXT NOT NULL DEFAULT '[]', tool_scopes_json TEXT NOT NULL DEFAULT '[]', members_json TEXT NOT NULL DEFAULT '[]', coordinator_agent_id TEXT NOT NULL, revision INTEGER NOT NULL DEFAULT 1, created_at REAL NOT NULL, updated_at REAL NOT NULL)"
        )
        db.execute(
            "INSERT INTO crew_bots(id,name,instructions,coordinator_agent_id,created_at,updated_at) VALUES(?,?,?,?,?,?)",
            (
                "old-bot",
                "Old Bot",
                "Existing instructions",
                "local:workshed-agent",
                1.0,
                1.0,
            ),
        )

    bot = CrewStateStore(tmp_path).get_bot("old-bot")

    assert bot["execution_location"] == "legacy_inference"
    assert bot["environment_profile"] is None
    assert bot["environment_settings"] is None
    assert bot["managed_instance"] == {
        "instance_id": None,
        "state": "not_created",
        "error": None,
        "operation_id": None,
    }


def test_bot_environment_settings_are_versioned_and_least_privilege_by_default(
    tmp_path: Path,
) -> None:
    store = CrewStateStore(tmp_path)
    bot = store.save_bot(
        _bot_payload(
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        )
    )

    assert bot["environment_settings"] == {
        "schema_version": "workshed.bot.environment.v1",
        "resources": {"cpu_count": 2, "memory_mib": 512, "disk_gib": 2},
        "permissions": {
            "network_mode": "none",
            "host_mounts": False,
            "host_credentials": False,
        },
    }


def test_bot_environment_settings_reject_unsupported_privilege_and_resource_values(
    tmp_path: Path,
) -> None:
    store = CrewStateStore(tmp_path)
    local_mirage = {
        "execution_location": "local_mirage",
        "environment_profile": {"id": "mirage.alpine-base", "version": 1},
    }
    with pytest.raises(ValueError, match="network permission"):
        store.save_bot(
            _bot_payload(
                **local_mirage,
                environment_settings={
                    "schema_version": "workshed.bot.environment.v1",
                    "resources": {"cpu_count": 2, "memory_mib": 512, "disk_gib": 2},
                    "permissions": {
                        "network_mode": "host",
                        "host_mounts": False,
                        "host_credentials": False,
                    },
                },
            )
        )
    with pytest.raises(ValueError, match="not supported by this profile"):
        store.save_bot(
            _bot_payload(
                **local_mirage,
                environment_settings={
                    "schema_version": "workshed.bot.environment.v1",
                    "resources": {"cpu_count": 2, "memory_mib": 512, "disk_gib": 2},
                    "permissions": {
                        "network_mode": "none",
                        "host_mounts": True,
                        "host_credentials": False,
                    },
                },
            )
        )
    with pytest.raises(ValueError, match="supported memory allocation"):
        store.save_bot(
            _bot_payload(
                **local_mirage,
                environment_settings={
                    "schema_version": "workshed.bot.environment.v1",
                    "resources": {"cpu_count": 2, "memory_mib": 777, "disk_gib": 2},
                    "permissions": {
                        "network_mode": "none",
                        "host_mounts": False,
                        "host_credentials": False,
                    },
                },
            )
        )


def test_bot_cannot_be_deleted_until_owned_managed_instance_is_deleted(
    tmp_path: Path,
) -> None:
    store = CrewStateStore(tmp_path)
    bot = store.save_bot(_bot_payload())
    store.set_managed_instance(
        bot["id"], instance_id="mvm-bot-1", state="ready"
    )

    with pytest.raises(ValueError, match="Delete and verify"):
        store.delete_bot(bot["id"])

    retained = store.get_bot(bot["id"])
    assert retained["managed_instance"]["instance_id"] == "mvm-bot-1"
    assert retained["managed_instance"]["state"] == "ready"

    store.set_managed_instance(
        bot["id"], instance_id="mvm-bot-1", state="deleted"
    )
    store.delete_bot(bot["id"])
    with pytest.raises(KeyError, match="Bot not found"):
        store.get_bot(bot["id"])


def test_older_bot_editor_request_preserves_new_execution_fields(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}
    configured = _bot_payload(
        execution_location="remote_roboserver",
        environment_profile={"id": "roboserver.server-mvm", "version": 1},
    )
    omitted_settings = _bot_payload(name="Created by older client")
    omitted_settings.pop("execution_location")
    omitted_settings.pop("environment_profile")

    with TestClient(app) as client:
        omitted = client.post("/api/crew/bots", headers=headers, json=omitted_settings)
        created = client.post("/api/crew/bots", headers=headers, json=configured)
        bot_id = created.json()["item"]["id"]
        old_editor_payload = _bot_payload(name="Edited by older client")
        old_editor_payload["id"] = bot_id
        old_editor_payload.pop("execution_location")
        old_editor_payload.pop("environment_profile")
        updated = client.post(
            "/api/crew/bots", headers=headers, json=old_editor_payload
        )

    assert omitted.status_code == 200
    assert omitted.json()["item"]["execution_location"] == "legacy_inference"
    assert omitted.json()["item"]["environment_profile"] is None
    assert created.status_code == 200
    assert updated.status_code == 200
    assert updated.json()["item"]["execution_location"] == "remote_roboserver"
    assert (
        updated.json()["item"]["environment_profile"]["id"] == "roboserver.server-mvm"
    )


def _write_mirage_execd_fixture(tmp_path: Path, mode: str) -> Path:
    script = tmp_path / f"mirage-execd-{mode}"
    python_script = tmp_path / f"mirage-execd-{mode}.py"
    source = f"""#!{sys.executable}
import json
import base64
import hashlib
import os
import signal
import sys
import time
from pathlib import Path

request = json.loads(sys.stdin.buffer.read())
mode = {mode!r}

def respond(status, exit_code=None, *, job_id=None, protocol=None, error=None):
    response = {{
        "protocol": protocol if protocol is not None else request.get("protocol"),
        "job_id": job_id if job_id is not None else request.get("job_id"),
        "status": status,
        "artifacts": [],
    }}
    if exit_code is not None:
        response["exit_code"] = exit_code
    if status == "succeeded":
        response["stdout"] = "fixture guest success timeout_ms=" + str(request.get("timeout_ms"))
        response["stderr"] = ""
        source = Path(request["workspace_path"]) / "input.txt"
        artifact = source.read_bytes() if source.is_file() else b"Mirage Alpine Base task\\n"
        response["guest"] = {{
            "os": "linux",
            "distribution": "Alpine Linux",
            "distribution_version": "3.24.4",
            "image_version": "alpine-3.24.4-aarch64-base",
            "architecture": "aarch64",
            "profile": "base",
            "capabilities": ["busybox-shell", "basic-device-nodes", "workspace-copy", "artifact-return-128k", "no-network-device"],
        }}
        if mode == "wrong_guest":
            response["guest"]["distribution_version"] = "3.25"
        response["artifacts"] = [{{
            "name": "output.txt",
            "size": len(artifact),
            "sha256": hashlib.sha256(artifact).hexdigest(),
            "data_base64": base64.b64encode(artifact).decode("ascii"),
        }}]
        if mode == "bad_artifact":
            response["artifacts"][0]["sha256"] = "0" * 64
    if error is not None:
        response["error"] = error
    sys.stdout.write(json.dumps(response) + "\\n")
    sys.stdout.flush()
    process_code = 0 if status == "succeeded" else 1
    if mode == "exit_mismatch":
        process_code = 7
    raise SystemExit(process_code)

def cancel(_signum, _frame):
    respond("cancelled", error={{"code": "job_cancelled", "message": "fixture cleanup confirmed"}})

signal.signal(signal.SIGINT, cancel)
signal.signal(signal.SIGTERM, cancel)
expected_keys = {{"protocol", "job_id", "argv", "timeout_ms", "workspace_path", "environment_profile"}}
if mode == "success":
    if set(request) != expected_keys or request.get("argv") != ["mirage-smoke"] or request.get("environment_profile") != "base" or not Path(request["workspace_path"]).is_absolute():
        respond("failed", error={{"code": "bad_request", "message": "request did not match fixed protocol"}})
    if "WORKSHED_TEST_SECRET" in os.environ:
        respond("failed", error={{"code": "env_leak", "message": "unexpected environment variable inherited"}})
    respond("succeeded", 0)
if mode in {{"wrong_guest", "bad_artifact"}}:
    respond("succeeded", 0)
if mode == "wrong_job":
    respond("succeeded", 0, job_id="unexpected-job")
if mode == "wrong_protocol":
    respond("succeeded", 0, protocol="mirage.execution.v0")
if mode == "exit_mismatch":
    respond("succeeded", 0)
if mode == "large_log":
    response = {{"protocol": request["protocol"], "job_id": request["job_id"], "status": "succeeded", "exit_code": 0, "stdout": "x" * (64 * 1024 + 1), "artifacts": []}}
    sys.stdout.write(json.dumps(response) + "\\n")
    sys.stdout.flush()
    raise SystemExit(0)
if mode == "timeout":
    time.sleep(0.03)
    respond("timed_out", error={{"code": "job_timeout", "message": "fixture guest cleanup confirmed"}})
if mode == "cancel":
    Path(os.environ["TMPDIR"], "fixture-ready").touch()
    while True:
        time.sleep(0.05)
"""
    python_script.write_text(textwrap.dedent(source), encoding="utf-8")
    script.write_text(
        "#!/bin/sh\n"
        f"exec {shlex.quote(sys.executable)} {shlex.quote(str(python_script))}\n",
        encoding="utf-8",
    )
    script.chmod(0o700)
    return script


def test_local_mirage_backend_is_opt_in_and_fixed_request_is_whitelisted(
    tmp_path, monkeypatch
) -> None:
    script = _write_mirage_execd_fixture(tmp_path, "success")
    for key in (
        "MIRAGE_VZ_HELPER",
        "MIRAGE_KERNEL_ARM64",
        "MIRAGE_INITRD_ARM64",
    ):
        monkeypatch.delenv(key, raising=False)
    monkeypatch.setenv(ENABLE_ENV, "1")
    monkeypatch.setenv(EXECUTABLE_ENV, str(script))
    monkeypatch.setenv("WORKSHED_TEST_SECRET", "must-not-reach-mirage")

    backend = LocalMirageExecutionBackend.from_environment(
        system="Darwin", machine="arm64"
    )
    assert backend.availability.available is True

    outcome = CrewExecutionCoordinator(backend).execute(_request(timeout_seconds=0.25))

    assert outcome.state == "succeeded"
    assert "timeout_ms=250" in outcome.logs
    assert "must-not-reach-mirage" not in outcome.logs
    assert outcome.guest is not None
    assert outcome.guest.distribution == "Alpine Linux"
    assert outcome.artifacts[0].data_base64


@pytest.mark.parametrize(
    ("mode", "expected_error"),
    [
        ("wrong_job", "job_id did not match"),
        ("wrong_protocol", "protocol version mismatch"),
        ("exit_mismatch", "exit status disagreed"),
        ("large_log", "per-stream limit"),
        ("wrong_guest", "does not match pinned Alpine Base profile"),
        ("bad_artifact", "did not match its declared size and SHA-256"),
    ],
)
def test_local_mirage_adapter_rejects_protocol_and_exit_code_mismatches(
    tmp_path, mode, expected_error
) -> None:
    backend = LocalMirageExecutionBackend(_write_mirage_execd_fixture(tmp_path, mode))

    result = CrewExecutionCoordinator(backend).execute(_request())

    assert result.state == "failed"
    assert expected_error in result.error


def test_local_mirage_timeout_requires_protocol_cleanup_response(tmp_path) -> None:
    backend = LocalMirageExecutionBackend(
        _write_mirage_execd_fixture(tmp_path, "timeout")
    )

    result = CrewExecutionCoordinator(backend).execute(_request(timeout_seconds=1.0))

    assert result.state == "timed_out"
    assert result.error == "job_timeout: fixture guest cleanup confirmed"


def test_local_mirage_cancel_requires_cleanup_response_and_removes_private_workspace(
    tmp_path, monkeypatch
) -> None:
    backend = LocalMirageExecutionBackend(
        _write_mirage_execd_fixture(tmp_path, "cancel"), cancel_grace_seconds=1.0
    )
    created_work_roots: list[Path] = []
    real_mkdtemp = mirage_execution_backend.tempfile.mkdtemp

    def capture_work_root(*args, **kwargs):
        result = real_mkdtemp(*args, **kwargs)
        created_work_roots.append(Path(result))
        return result

    monkeypatch.setattr(mirage_execution_backend.tempfile, "mkdtemp", capture_work_root)
    cancellation = threading.Event()

    def cancel_after_fixture_is_ready() -> None:
        deadline = time.monotonic() + 5.0
        while time.monotonic() < deadline:
            if (
                created_work_roots
                and (created_work_roots[0] / "fixture-ready").exists()
            ):
                cancellation.set()
                return
            time.sleep(0.01)

    cancel_thread = threading.Thread(target=cancel_after_fixture_is_ready, daemon=True)
    cancel_thread.start()
    try:
        result = CrewExecutionCoordinator(backend).execute(
            _request(timeout_seconds=5.0), cancellation_event=cancellation
        )
    finally:
        cancel_thread.join(timeout=1.0)

    assert result.state == "cancelled"
    assert result.error == "job_cancelled: fixture cleanup confirmed"
    assert created_work_roots
    assert all(not work_root.exists() for work_root in created_work_roots)


def test_authenticated_app_smoke_route_uses_crew_coordinator_and_fixed_task(
    tmp_path, monkeypatch
) -> None:
    monkeypatch.delenv(ENABLE_ENV, raising=False)
    monkeypatch.setattr(
        css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data"
    )
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    app.state.crew_guest_execution = CrewExecutionCoordinator(
        LocalMirageExecutionBackend(_write_mirage_execd_fixture(tmp_path, "success"))
    )

    with TestClient(app) as client:
        response = client.post(
            "/api/crew/execution/smoke",
            headers={"X-Token-Workshed-App-Session": "native-session-token"},
            json={"command": "ignored; the route accepts no task parameters"},
        )

    assert response.status_code == 200, response.text
    payload = response.json()
    assert response.status_code == 200
    assert payload["item"]["state"] == "succeeded"
    assert payload["item"]["api_version"] == "mirage.execution.v1"
    assert payload["item"]["task_id"].startswith("app-smoke-")


def test_legacy_local_bot_does_not_run_fixed_task_even_with_available_runner(
    tmp_path, monkeypatch
) -> None:
    monkeypatch.delenv(ENABLE_ENV, raising=False)
    monkeypatch.setattr(
        css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data"
    )
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    instance_executable, audit = _write_mirage_instance_fixture(tmp_path)
    app.state.crew_mirage_instances.close()
    app.state.crew_mirage_instances = LocalMirageInstanceBackend(instance_executable)
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}

    bot = app.state.crew_store.save_bot(
        _bot_payload(
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        )
    )

    with TestClient(app) as client:
        response = client.post(
            f"/api/crew/bots/{bot['id']}/execution/fixed-task", headers=headers
        )

    assert response.status_code == 410, response.text
    requests = [json.loads(line) for line in audit.read_text().splitlines()] if audit.exists() else []
    assert not {"prepare", "create", "retry", "task"}.intersection(
        item["operation"] for item in requests
    )


def test_selected_bot_fixed_task_rejects_wrong_profile_and_user_commands(
    tmp_path, monkeypatch
) -> None:
    monkeypatch.delenv(ENABLE_ENV, raising=False)
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}
    legacy_bot = app.state.crew_store.save_bot(_bot_payload())
    mirage_bot = app.state.crew_store.save_bot(
        _bot_payload(
            name="Selected Mirage Bot",
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        )
    )

    with TestClient(app) as client:
        wrong_profile = client.post(
            f"/api/crew/bots/{legacy_bot['id']}/execution/fixed-task", headers=headers
        )
        injected_command = client.post(
            f"/api/crew/bots/{mirage_bot['id']}/execution/fixed-task",
            headers=headers,
            json={"command": "touch /tmp/host-fallback"},
        )
        unavailable = client.post(
            f"/api/crew/bots/{mirage_bot['id']}/execution/fixed-task", headers=headers
        )

    assert wrong_profile.status_code == 409
    assert injected_command.status_code == 400
    assert unavailable.status_code == 410


def _write_mirage_instance_fixture(tmp_path: Path, mode: str = "success") -> tuple[Path, Path]:
    executable = tmp_path / f"mirage-instance-fixture-{mode}"
    script = tmp_path / f"mirage-instance-fixture-{mode}.py"
    audit = tmp_path / f"mirage-instance-fixture-{mode}.jsonl"
    source = f'''#!{sys.executable}
import json
import base64
import hashlib
import sys
import time
from pathlib import Path

mode = {mode!r}
audit = Path({str(audit)!r})
instance = None
destroy_calls = 0
guest = {{
    "os": "linux",
    "distribution": "Alpine Linux",
    "distribution_version": "3.24.4",
    "image_version": "alpine-3.24.4-aarch64-base",
    "architecture": "aarch64",
    "profile": "base",
    "capabilities": ["busybox-shell", "persistent-bot-disk", "journaled-ext4", "workspace-copy", "temporary-workspace-copy", "artifact-return-128k", "vsock-control", "no-network-device"],
}}

for line in sys.stdin:
    request = json.loads(line)
    with audit.open("a", encoding="utf-8") as log:
        log.write(json.dumps(request, sort_keys=True) + "\\n")
    operation = request["operation"]
    if mode == "slow_prepare" and operation == "prepare":
        time.sleep(0.2)
    if operation == "list":
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instances": []}}
    elif operation == "status" and mode == "status_not_found":
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "error": {{"code": "instance_not_found", "message": "not found"}}}}
    elif operation == "prepare":
        instance = {{"bot_id": request["bot_id"], "state": "prepared", "config": request["config"], "guest": guest}}
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance}}
    elif operation in ("create", "retry"):
        config = request.get("config") or (instance or {{}}).get("config")
        if mode == "wrong_resources":
            config = json.loads(json.dumps(config))
            config["resources"]["memory_mib"] += 512
        instance = {{"bot_id": request["bot_id"], "state": "ready", "config": config, "guest": guest}}
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance}}
    elif operation == "status":
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance}}
    elif operation == "task":
        task = request["task"]
        assert task["argv"] == ["/bin/sh", "-ec", "cat input.txt > output.txt"]
        assert task["environment_profile"] == "base"
        assert Path(task["workspace_path"]).is_absolute()
        input_bytes = (Path(task["workspace_path"]) / "input.txt").read_bytes()
        task_result = {{
            "protocol": task["protocol"],
            "job_id": task["job_id"],
            "status": "succeeded",
            "exit_code": 0,
            "artifacts": [{{
                "name": "output.txt",
                "size": len(input_bytes),
                "sha256": hashlib.sha256(input_bytes).hexdigest(),
                "data_base64": base64.b64encode(input_bytes).decode("ascii"),
            }}],
            "guest": guest,
        }}
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance, "task": task_result}}
    elif operation == "destroy":
        destroy_calls += 1
        if mode == "destroy_fail_once" and destroy_calls == 1:
            response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance, "error": {{"code": "instance_destroy_failed", "message": "fixture kept the Bot VM"}}}}
        else:
            instance = {{"bot_id": request["bot_id"], "state": "destroyed"}}
            response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "instance": instance}}
    else:
        response = {{"protocol": "mirage.instance.v1", "request_id": request["request_id"], "operation": operation, "error": {{"code": "unsupported_operation", "message": operation}}}}
    if mode == "wrong_protocol":
        response["protocol"] = "mirage.instance.v0"
    if mode == "wrong_request_id":
        response["request_id"] = "different-request"
    if mode == "wrong_owner" and isinstance(response.get("instance"), dict):
        response["instance"]["bot_id"] = "another-bot"
    sys.stdout.write(json.dumps(response, separators=(",", ":")) + "\\n")
    sys.stdout.flush()
'''
    script.write_text(textwrap.dedent(source), encoding="utf-8")
    executable.write_text(
        "#!/bin/sh\n" + f"exec {shlex.quote(sys.executable)} {shlex.quote(str(script))}\n",
        encoding="utf-8",
    )
    executable.chmod(0o700)
    return executable, audit


def test_mirage_instance_jsonl_client_validates_lifecycle_and_request_identity(
    tmp_path: Path,
) -> None:
    executable, audit = _write_mirage_instance_fixture(tmp_path)
    backend = LocalMirageInstanceBackend(executable)
    bot_id = stable_mirage_bot_id("crew- bot/unsafe")
    config = {
        "environment_profile": "base",
        "resources": {"cpu_count": 2, "memory_mib": 512, "disk_gib": 2},
        "permissions": {
            "network_mode": "none",
            "host_mounts": False,
            "host_credentials": False,
        },
    }
    try:
        assert backend.capability()["available"] is True
        prepared = backend.request("prepare", bot_id, config=config)
        created = backend.request("create", bot_id, config=config)
        status = backend.request("status", bot_id)
        destroyed = backend.request("destroy", bot_id)
    finally:
        backend.close()

    assert bot_id.startswith("tw-") and len(bot_id) == 64
    assert prepared["instance"]["state"] == "prepared"
    assert created["instance"]["state"] == "ready"
    assert status["instance"]["bot_id"] == bot_id
    assert destroyed["instance"]["state"] == "destroyed"
    requests = [json.loads(line) for line in audit.read_text().splitlines()]
    assert [item["operation"] for item in requests] == [
        "list",
        "prepare",
        "create",
        "status",
        "destroy",
    ]
    assert requests[1]["config"] == config
    assert all(item["request_id"] for item in requests)


@pytest.mark.parametrize(
    ("mode", "code"),
    [("wrong_protocol", "protocol_mismatch"), ("wrong_request_id", "manager_io_failed")],
)
def test_mirage_instance_protocol_mismatch_disables_the_manager(
    tmp_path: Path, mode: str, code: str
) -> None:
    executable, _ = _write_mirage_instance_fixture(tmp_path, mode)
    backend = LocalMirageInstanceBackend(executable)
    try:
        capability = backend.capability()
        assert capability["available"] is False
        with pytest.raises(MirageInstanceError) as raised:
            backend.request("list", "")
        assert raised.value.code in {code, "backend_unavailable"}
    finally:
        backend.close()


def test_bundled_instance_manager_uses_only_packaged_runtime_assets(
    tmp_path: Path,
) -> None:
    resources = tmp_path / "Resources"
    resources.mkdir()
    executable, _ = _write_mirage_instance_fixture(resources, "success")
    executable.rename(resources / "mirage-execd")
    helper = resources / "mirage-vz-instance"
    helper.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    helper.chmod(0o500)
    backend = LocalMirageInstanceBackend.from_environment(
        {
            "TOKEN_WORKSHED_APP_RESOURCES": str(resources),
            "WORKSHED_PRIVATE_TOKEN": "must-not-be-inherited",
        },
        system="Darwin",
        machine="arm64",
    )
    try:
        assert backend.capability()["available"] is True
        assert isinstance(backend, LocalMirageInstanceBackend)
        assert backend.child_environment["MIRAGE_VZ_INSTANCE_HELPER"] == str(helper)
        assert "WORKSHED_PRIVATE_TOKEN" not in backend.child_environment
    finally:
        backend.close()


def test_mirage_manager_gets_only_the_trusted_docker_desktop_path(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    bundle_bin = tmp_path / "Docker.app" / "Contents" / "Resources" / "bin"
    bundle_bin.mkdir(parents=True)
    docker = bundle_bin / "docker"
    docker.write_text("#!/bin/sh\nexit 0\n", encoding="utf-8")
    docker.chmod(0o700)
    monkeypatch.setattr(
        mirage_instance_backend,
        "_docker_cli_locations",
        lambda: ((docker,), (bundle_bin,)),
    )

    child = mirage_instance_backend._safe_child_environment(
        {"PATH": f"{tmp_path}/untrusted:/usr/bin", "WORKSHED_PRIVATE_TOKEN": "secret"}
    )

    assert child["PATH"].split(":") == [str(bundle_bin), "/usr/bin", "/bin"]
    assert child["HOME"] == str(Path.home())
    assert "WORKSHED_PRIVATE_TOKEN" not in child


def test_mirage_instance_and_shared_image_cache_are_scoped_to_workshed_data(
    tmp_path: Path,
) -> None:
    child = mirage_instance_backend._safe_child_environment(
        {
            "TOKEN_WORKSHED_AGENT_DATA_DIR": str(tmp_path / "workshed-data"),
            "MIRAGE_INSTANCE_ROOT": "/untrusted/instance-root",
            "MIRAGE_RUNTIME_CACHE": "/untrusted/runtime-cache",
        }
    )

    storage = str((tmp_path / "workshed-data" / "mirage").resolve())
    assert child["MIRAGE_INSTANCE_ROOT"] == f"{storage}/instances"
    assert child["MIRAGE_RUNTIME_CACHE"] == f"{storage}/runtime"
    assert "untrusted" not in child["MIRAGE_INSTANCE_ROOT"]
    assert "untrusted" not in child["MIRAGE_RUNTIME_CACHE"]


def test_bundled_mirage_source_context_supplies_disk_builder_and_helper(
    tmp_path: Path,
) -> None:
    resources = tmp_path / "Resources"
    source = resources / "mirage-source"
    required = (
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
    for relative in required:
        path = source / relative
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text("verified fixture asset\n", encoding="utf-8")
    helper = source / ".build" / "mirage-vz-instance"
    helper.chmod(0o700)

    child = mirage_instance_backend._safe_child_environment(
        {"TOKEN_WORKSHED_APP_RESOURCES": str(resources), "MIRAGE_REPO_ROOT": "/untrusted/source"}
    )

    assert child["MIRAGE_REPO_ROOT"] == str(source)
    assert child["MIRAGE_VZ_INSTANCE_HELPER"] == str(helper)
    assert "MIRAGE_REPO_ROOT" in child


def test_internal_mirage_provision_checks_ready_guest_for_legacy_cleanup(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data")
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    executable, audit = _write_mirage_instance_fixture(tmp_path)
    app.state.crew_mirage_instances.close()
    app.state.crew_mirage_instances = LocalMirageInstanceBackend(executable)
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}

    with TestClient(app) as client:
        bot = app.state.crew_store.save_bot(
            _bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            ),
        )
        started, _ = css_svg_ui._schedule_crew_bot_instance_provision(app, bot["id"], "create")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            snapshot = client.get(
                f"/api/crew/bots/{bot['id']}/instance", headers=headers
            ).json()["item"]
            if snapshot["managed_instance"]["state"] in {"ready", "failed"}:
                break
            time.sleep(0.02)
        deleted = client.delete(f"/api/crew/bots/{bot['id']}", headers=headers)

    assert started is True
    assert snapshot["managed_instance"]["instance_id"] == stable_mirage_bot_id(bot["id"])
    assert snapshot["managed_instance"]["state"] == "ready"
    assert deleted.status_code == 200
    requests = [json.loads(line) for line in audit.read_text().splitlines()]
    # Readiness polling may trigger capability discovery; assert the lifecycle order.
    assert [item["operation"] for item in requests if item["operation"] != "list"] == [
        "prepare",
        "create",
        "status",
        "destroy",
    ]


def test_bot_delete_retains_profile_when_vm_cleanup_fails_then_retries(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data")
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    executable, _ = _write_mirage_instance_fixture(tmp_path, "destroy_fail_once")
    app.state.crew_mirage_instances.close()
    app.state.crew_mirage_instances = LocalMirageInstanceBackend(executable)
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}

    with TestClient(app) as client:
        bot = app.state.crew_store.save_bot(
            _bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            )
        )
        started, _ = css_svg_ui._schedule_crew_bot_instance_provision(app, bot["id"], "create")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            snapshot = client.get(
                f"/api/crew/bots/{bot['id']}/instance", headers=headers
            ).json()["item"]
            if snapshot["managed_instance"]["state"] in {"ready", "failed"}:
                break
            time.sleep(0.02)
        first_delete = client.delete(f"/api/crew/bots/{bot['id']}", headers=headers)
        retained = app.state.crew_store.get_bot(bot["id"])
        cleanup_retry = client.post(
            f"/api/crew/bots/{bot['id']}/instance/cancel", headers=headers
        )
        second_delete = client.delete(f"/api/crew/bots/{bot['id']}", headers=headers)

    assert started is True
    assert snapshot["managed_instance"]["state"] == "ready"
    assert first_delete.status_code == 502
    assert retained["managed_instance"]["state"] == "delete_failed"
    assert cleanup_retry.status_code == 200
    assert second_delete.status_code == 200


def test_public_api_rejects_new_local_mirage_bots_but_keeps_legacy_rows_readable(
    tmp_path, monkeypatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data")
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    token = "native-session-token"
    app.state.agent_ui_token = token
    legacy = app.state.crew_store.save_bot(_bot_payload())
    old_mirage = app.state.crew_store.save_bot(
        _bot_payload(
            name="Existing Local Mirage Bot",
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        )
    )
    headers = {"X-Token-Workshed-App-Session": token}

    with TestClient(app) as client:
        create_local = client.post(
            "/api/crew/bots",
            headers=headers,
            json=_bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            ),
        )
        switch_local = client.post(
            "/api/crew/bots",
            headers=headers,
            json=_bot_payload(
                id=legacy["id"],
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            ),
        )
        padded_local = client.post(
            "/api/crew/bots",
            headers=headers,
            json=_bot_payload(
                execution_location=" local_mirage ",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            ),
        )
        create_vm = client.post(f"/api/crew/bots/{old_mirage['id']}/instance/create", headers=headers)
        retry_vm = client.post(f"/api/crew/bots/{old_mirage['id']}/instance/retry", headers=headers)
        fixed_task = client.post(f"/api/crew/bots/{old_mirage['id']}/execution/fixed-task", headers=headers)
        dashboard = client.get("/api/crew/dashboard", headers=headers)

    assert create_local.status_code == 410
    assert switch_local.status_code == padded_local.status_code == 410
    assert create_vm.status_code == retry_vm.status_code == fixed_task.status_code == 410
    assert dashboard.status_code == 200
    assert legacy["id"] in dashboard.text and old_mirage["id"] in dashboard.text
    assert app.state.crew_store.get_bot(old_mirage["id"])["execution_location"] == "local_mirage"


def test_unavailable_mirage_rejects_setup_without_falling_back_to_host(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    app.state.crew_mirage_instances.close()
    app.state.crew_mirage_instances = DisabledMirageInstanceBackend("fixture unavailable")
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}
    bot = app.state.crew_store.save_bot(
        _bot_payload(
            execution_location="local_mirage",
            environment_profile={"id": "mirage.alpine-base", "version": 1},
        )
    )

    with TestClient(app) as client:
        response = client.post(
            f"/api/crew/bots/{bot['id']}/instance/create", headers=headers
        )

    assert response.status_code == 410
    saved = app.state.crew_store.get_bot(bot["id"])
    assert saved["managed_instance"]["state"] == "not_created"
    assert saved["managed_instance"]["instance_id"] is None


def test_managed_vm_is_not_marked_ready_when_saved_resource_config_differs(
    tmp_path: Path, monkeypatch: pytest.MonkeyPatch
) -> None:
    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path / "app-data")
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "native-session-token"
    executable, _ = _write_mirage_instance_fixture(tmp_path, "wrong_resources")
    app.state.crew_mirage_instances.close()
    app.state.crew_mirage_instances = LocalMirageInstanceBackend(executable)
    headers = {"X-Token-Workshed-App-Session": "native-session-token"}

    with TestClient(app) as client:
        bot = app.state.crew_store.save_bot(
            _bot_payload(
                execution_location="local_mirage",
                environment_profile={"id": "mirage.alpine-base", "version": 1},
            )
        )
        started, _ = css_svg_ui._schedule_crew_bot_instance_provision(app, bot["id"], "create")
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            snapshot = client.get(
                f"/api/crew/bots/{bot['id']}/instance", headers=headers
            ).json()["item"]
            if snapshot["managed_instance"]["state"] in {"ready", "failed"}:
                break
            time.sleep(0.02)

    assert started is True
    assert snapshot["managed_instance"]["state"] == "failed"
    assert "resource allocation" in snapshot["managed_instance"]["error"]
