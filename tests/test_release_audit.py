# SPDX-License-Identifier: Apache-2.0
"""Focused regressions found during the 0.3.0 release audit."""

from __future__ import annotations

import threading
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
from types import SimpleNamespace
import tomllib

import pytest
from fastapi.testclient import TestClient

from token_workshed_nextcore import css_svg_ui, desktop_ui
from token_workshed_nextcore.desktop_ui import LocalModelServerManager


def test_pkg_builder_requires_sha256_for_custom_python_bootstrap() -> None:
    script = Path(__file__).resolve().parents[1] / "scripts" / "build_pkg_installer.sh"
    result = subprocess.run(
        ["bash", str(script), "0.3.0", "", "3.12.9"],
        check=False,
        capture_output=True,
        text=True,
    )
    assert result.returncode == 2
    assert "verified 64-character Python bootstrap SHA-256 is required" in result.stderr


def test_pkg_builder_defaults_to_verified_python_31210_bootstrap() -> None:
    script = Path(__file__).resolve().parents[1] / "scripts" / "build_pkg_installer.sh"
    source = script.read_text(encoding="utf-8")
    assert 'PYTHON_BOOTSTRAP_VERSION="${3:-3.12.10}"' in source
    assert 'PYTHON_BOOTSTRAP_SHA256="8373e58da4ea146b3eb1c1f9834f19a319440b6b679b06050b1f9ee3237aa8e4"' in source
    assert 'validate_product_payload "$UPDATE_OUT_PKG"' in source


def test_runtime_install_constrains_pillow_to_security_fixed_release() -> None:
    root = Path(__file__).resolve().parents[1]
    project = tomllib.loads((root / "pyproject.toml").read_text(encoding="utf-8"))
    script = (root / "scripts" / "build_pkg_installer.sh").read_text(encoding="utf-8")
    dependencies = [str(item).lower() for item in project["project"]["dependencies"]]

    assert any(item.startswith("pillow>=13.0.0") for item in dependencies)
    assert 'PIP_CONSTRAINT_FILE="\\$RUNTIME_DIR/token-workshed-runtime-constraints.txt"' in script
    assert "Pillow>=13.0.0" in script
    assert script.count('PIP_CONSTRAINT="\\$PIP_CONSTRAINT_FILE"') == 2


def test_pkg_builder_filters_and_cleans_generated_appledouble_sidecars() -> None:
    script = Path(__file__).resolve().parents[1] / "scripts" / "build_pkg_installer.sh"
    source = script.read_text(encoding="utf-8")

    assert 'COPYFILE_DISABLE=1 rsync -a' in source
    assert '--exclude "._*"' in source
    assert "strip_staging_metadata()" in source
    assert '/usr/bin/xattr -d com.apple.provenance "$path"' in source
    assert '/usr/bin/xattr -l "$path"' in source
    assert 'strip_staging_metadata "$SOURCE_STAGE_DIR"' in source
    assert 'strip_staging_metadata "$ROOTS_DIR/ui"' in source
    assert 'ROOTS_DIR="${TOKEN_WORKSHED_PKG_ROOTS_DIR:-$BUILD_DIR/pkgroots}"' in source
    assert 'Package payload roots directory must be a dedicated child of' in source
    assert 'Package build and payload roots directories must not overlap:' in source
    assert 'rm -rf "$ROOTS_DIR"' in source
    assert 'PACKAGE_STAGE_FS="${TOKEN_WORKSHED_PKG_STAGE_FS:-fat}"' in source
    assert 'TOKEN_WORKSHED_PKG_STAGE_FS must be apfs or fat.' in source
    assert 'hdiutil create -quiet -size 8g -type SPARSE -fs "MS-DOS FAT32"' in source
    assert 'ROOTS_FS_TYPE="$(filesystem_type "$ROOTS_DIR")"' in source
    assert 'if [[ "$ROOTS_FS_TYPE" != "msdos" ]]' in source
    assert 'if [[ "$ROOTS_FS_TYPE" == "msdos" ]]' in source
    assert '/usr/bin/codesign --verify --deep --strict "$ROOTS_DIR/ui/Applications/$APP_NAME"' in source
    assert 'find "$root" -type f -name \'._*\' -delete' in source
    assert '/usr/bin/codesign --verify --deep --strict "$APP_PATH"' in source
    assert '/bin/cp -R -p "$APP_PATH"' in source
    assert 'com.apple.cs.CodeDirectory|com.apple.cs.CodeRequirements|com.apple.cs.CodeSignature)' in source
    assert 'pkgutil --payload-files "$package"' in source
    assert '--root "$SOURCE_STAGE_DIR"' in source
    assert '--install-location "/Library/Application Support/token-workshed-0.3.0/source"' in source
    assert 'Error: product contains $actual_sidecars AppleDouble payload entries.' in source
    assert r'(\.DS_Store|__MACOSX)' in source


def test_app_bundle_uses_bundled_manager_and_native_macho_runners() -> None:
    root = Path(__file__).resolve().parents[1]
    builder = (root / "scripts" / "build_macos_app_bundle.sh").read_text(encoding="utf-8")
    runner = (root / "native-ui" / "src" / "macos_backend_runner.swift").read_text(encoding="utf-8")
    launcher = (root / "native-ui" / "src" / "macos_app_launcher.swift").read_text(encoding="utf-8")

    assert 'APP_SOURCE_DIR="$RESOURCES_DIR/source"' in builder
    assert '"$BACKEND_RUNNER_SRC" -o "$MACOS_DIR/workshed-runner"' in builder
    assert 'TokenWorkshedBuildKind' in builder
    assert 'changeCurrentDirectoryPath(selection.source.path)' in runner
    assert 'environment.removeValue(forKey: "TOKEN_WORKSHED_PYTHON_BIN")' in runner
    assert runner.count('environment["PYTHONDONTWRITEBYTECODE"] = "1"') == 2
    assert '--exclude "**/__pycache__/***"' in builder
    assert '--exclude "**/*.py[co]"' in builder
    assert '--exclude "/.DS_Store"' in builder
    assert 'process.executableURL = runner' in launcher
    assert 'URL(fileURLWithPath: "/bin/bash")' not in launcher


def test_sglang_worker_sigquit_is_classified_as_non_retryable() -> None:
    assert desktop_ui._sglang_reported_worker_child_failure(
        "Received SIGQUIT from a child process. It usually means the child failed."
    )
    assert not desktop_ui._sglang_reported_worker_child_failure(
        "Model server is warming up."
    )


def test_worker_child_failure_rolls_back_without_retry_or_runtime_reset(
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    manager = LocalModelServerManager("python", "127.0.0.1", 8010)
    previous_model = "Example/previous-model"
    target_model = "Example/new-model"
    manager._proc = SimpleNamespace(poll=lambda: None)
    manager._current_model = previous_model
    manager._active_model = previous_model
    manager._runtime_config = {"max_num_seqs": 3}
    calls: list[str] = []

    def fake_start(model: str) -> tuple[bool, str]:
        calls.append(model)
        if model == target_model:
            return False, "SGLang startup stopped after a worker child failure."
        manager._proc = SimpleNamespace(poll=lambda: None)
        manager._current_model = model
        manager._active_model = model
        return True, "Previous model ready."

    monkeypatch.setattr(manager, "_start_locked", fake_start)
    monkeypatch.setattr(desktop_ui, "_terminate_process", lambda _process: None)

    ok, message = manager.switch_model(target_model)

    assert ok is False
    assert calls == [target_model, previous_model]
    assert "Previous model 'Example/previous-model' was restored." in message
    assert manager._runtime_config == {"max_num_seqs": 3}


def test_crew_room_messages_are_excluded_from_workshed_agent_search_index(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def running_models() -> list[dict[str, str]]:
            return [{"model": "test-model", "tool_call_parser": "hermes"}]

        @staticmethod
        def reasoning_parser_for_model(_model: str) -> str:
            return "qwen3"

    class Agent:
        def __init__(self, **kwargs):
            self.kwargs = kwargs

        def run(self):
            callback = self.kwargs.get("on_event")
            if callable(callback):
                callback({"type": "answer_delta", "text": "Private Bot answer."})
            return {"reply": "Private Bot answer.", "model": "test-model", "metrics": {}}

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    monkeypatch.setattr(css_svg_ui, "SGLangAgent", Agent)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()

    indexed: list[list[dict[str, str]]] = []
    original_index = app.state.agent_store.index_conversation

    def record_index(conversation_id, messages, title=""):
        indexed.append([dict(message) for message in messages])
        return original_index(conversation_id, messages, title)

    app.state.agent_store.index_conversation = record_index
    bot = app.state.crew_store.save_bot({
        "name": "Private Bot",
        "instructions": "Answer privately and do not share room messages.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
    })

    headers = {"X-Token-Workshed-App-Session": "isolated-session-token"}
    private_marker = "crew-room-private-sentinel-7f21"
    with TestClient(app) as client:
        crew_response = client.post(
            "/api/chat/stream",
            headers=headers,
            json={
                "model": "test-model",
                "message": private_marker,
                "history": [],
                "conversation_id": "private-room-id",
                "crew_bot_id": bot["id"],
            },
        )
        ordinary_response = client.post(
            "/api/chat/stream",
            headers=headers,
            json={
                "model": "test-model",
                "message": "ordinary-searchable-message",
                "history": [],
                "conversation_id": "ordinary-chat-id",
            },
        )

    assert crew_response.status_code == 200
    assert ordinary_response.status_code == 200
    assert not any(
        private_marker in message.get("content", "")
        for conversation in indexed
        for message in conversation
    )
    assert any(
        "ordinary-searchable-message" in message.get("content", "")
        for conversation in indexed
        for message in conversation
    )


def test_ordinary_chat_is_text_only_but_explicit_search_keeps_agent_tools(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def running_models() -> list[dict[str, str]]:
            return [{"model": "test-model", "tool_call_parser": "hermes"}]

        @staticmethod
        def reasoning_parser_for_model(_model: str) -> str:
            return "qwen3"

    agent_runs: list[dict[str, object]] = []

    class Agent:
        def __init__(self, **kwargs):
            agent_runs.append(dict(kwargs))
            self.kwargs = kwargs

        def run(self):
            callback = self.kwargs.get("on_event")
            if callable(callback):
                callback({"type": "answer_delta", "text": "A concise answer."})
            return {
                "reply": "A concise answer.",
                "model": "test-model",
                "metrics": {"agent_tools_executed": 0},
            }

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    monkeypatch.setattr(css_svg_ui, "SGLangAgent", Agent)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()
    app.state.agent_mcp_runtime.tools = lambda: []
    headers = {"X-Token-Workshed-App-Session": "isolated-session-token"}

    with TestClient(app) as client:
        ordinary = client.post(
            "/api/chat/stream",
            headers=headers,
            json={"model": "test-model", "message": "What makes the sky blue?", "history": []},
        )
        explicit = client.post(
            "/api/chat/stream",
            headers=headers,
            json={"model": "test-model", "message": "Search the web for a weather report.", "history": []},
        )

    assert ordinary.status_code == explicit.status_code == 200
    ordinary_run = next(
        call for call in agent_runs
        if call["messages"][-1]["content"] == "What makes the sky blue?"
    )
    explicit_run = next(
        call for call in agent_runs
        if call["messages"][-1]["content"] == "Search the web for a weather report."
    )
    assert ordinary_run["tool_parser"] is None
    assert ordinary_run["required_tool"] is None
    assert ordinary_run["allowed_tools"] == set()
    assert ordinary_run["mcp_runtime"] is None
    import json

    ordinary_events = [json.loads(line) for line in ordinary.text.splitlines()]
    explicit_events = [json.loads(line) for line in explicit.text.splitlines()]
    assert next(event for event in ordinary_events if event["type"] == "start")["agent_tools_available"] is False
    assert explicit_run["tool_parser"] == "hermes"
    assert explicit_run["allowed_tools"] is None
    assert explicit_run["mcp_runtime"] is app.state.agent_mcp_runtime
    assert next(event for event in explicit_events if event["type"] == "start")["agent_tools_available"] is True


def test_explicit_crew_handoff_runs_one_configured_text_agent_and_returns_to_room(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def active_model() -> str:
            return "configured-model"

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()
    bot = app.state.crew_store.save_bot({
        "name": "Proofreader Bot",
        "description": "Checks short pieces of text.",
        "instructions": "Return one concise proofreading result.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
    })
    calls: list[tuple[str, list[dict[str, str]], int]] = []

    def text_only_completion(_app, agent_id, messages, *, max_tokens=3072):
        calls.append((agent_id, list(messages), max_tokens))
        return "The corrected sentence is clear."

    monkeypatch.setattr(css_svg_ui, "_crew_member_completion", text_only_completion)
    headers = {"X-Token-Workshed-App-Session": "isolated-session-token"}
    with TestClient(app) as client:
        handoff = client.post(
            "/api/crew/handoffs",
            headers=headers,
            json={
                "bot_id": bot["id"],
                "conversation_id": "bot-room-1",
                "agent_id": "local:workshed-agent",
                "prompt": "Proofread: This are a test.",
                "confirmed": True,
            },
        )
        item = handoff.json()["item"]
        assert handoff.status_code == 200
        assert item["execution_mode"] == "single_agent_handoff"
        assert item["conversation_id"] == "bot-room-1"
        assert item["state"] == "queued"

        result = client.post(
            f"/api/crew/tasks/{item['id']}/run",
            headers=headers,
        )
        returned = result.json()["item"]

        no_confirmation = client.post(
            "/api/crew/handoffs",
            headers=headers,
            json={
                "bot_id": bot["id"],
                "conversation_id": "bot-room-1",
                "agent_id": "local:workshed-agent",
                "prompt": "Do not run without confirmation.",
                "confirmed": False,
            },
        )
        unauthorized = client.post(
            "/api/crew/handoffs",
            headers=headers,
            json={
                "bot_id": bot["id"],
                "conversation_id": "bot-room-1",
                "agent_id": "remote:roboserver",
                "prompt": "Try a nonmember.",
                "confirmed": True,
            },
        )

    assert result.status_code == 200
    assert returned["state"] == "completed"
    assert returned["result"] == "The corrected sentence is clear."
    assert returned["conversation_id"] == "bot-room-1"
    assert len(calls) == 1
    assert calls[0][0] == "local:workshed-agent"
    assert calls[0][2] == 1536
    assert len(calls[0][1]) == 2
    assert calls[0][1][1] == {"role": "user", "content": "Proofread: This are a test."}
    assert "text-only" in calls[0][1][0]["content"]
    assert "run commands" in calls[0][1][0]["content"]
    assert no_confirmation.status_code == 400
    assert unauthorized.status_code == 403
    assert len(calls) == 1


def test_handoff_refuses_offline_agent_without_creating_or_redirecting_task(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def active_model() -> str:
            return ""

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()
    bot = app.state.crew_store.save_bot({
        "name": "Offline Bot",
        "instructions": "Answer carefully.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
    })
    before = app.state.crew_store.list_tasks()
    with TestClient(app) as client:
        response = client.post(
            "/api/crew/handoffs",
            headers={"X-Token-Workshed-App-Session": "isolated-session-token"},
            json={
                "bot_id": bot["id"],
                "conversation_id": "offline-room",
                "agent_id": "local:workshed-agent",
                "prompt": "Return one short sentence.",
                "confirmed": True,
            },
        )
    assert response.status_code == 409
    assert app.state.crew_store.list_tasks() == before


def test_handoff_cancel_waits_for_current_text_inference_and_returns_cancelled_state(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def active_model() -> str:
            return "configured-model"

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()
    bot = app.state.crew_store.save_bot({
        "name": "Cancelable Bot",
        "instructions": "Return one short text result.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
    })
    inference_entered = threading.Event()
    release_inference = threading.Event()

    def pending_text_completion(_app, _agent_id, _messages, *, max_tokens=3072):
        inference_entered.set()
        assert release_inference.wait(timeout=5)
        return "This response is discarded because the user cancelled."

    monkeypatch.setattr(css_svg_ui, "_crew_member_completion", pending_text_completion)
    headers = {"X-Token-Workshed-App-Session": "isolated-session-token"}
    with TestClient(app) as client:
        created = client.post(
            "/api/crew/handoffs",
            headers=headers,
            json={
                "bot_id": bot["id"],
                "conversation_id": "cancel-room",
                "agent_id": "local:workshed-agent",
                "prompt": "Make one harmless observation.",
                "confirmed": True,
            },
        )
        task_id = created.json()["item"]["id"]
        with ThreadPoolExecutor(max_workers=1) as executor:
            running = executor.submit(
                client.post,
                f"/api/crew/tasks/{task_id}/run",
                headers=headers,
            )
            assert inference_entered.wait(timeout=5)
            cancelled = client.post(
                f"/api/crew/tasks/{task_id}/cancel", headers=headers
            )
            assert cancelled.status_code == 200
            assert cancelled.json()["cancellation_requested"] is True
            release_inference.set()
            completed = running.result(timeout=5)

    assert completed.status_code == 200
    assert completed.json()["item"]["state"] == "cancelled"
    assert completed.json()["item"]["result"] == ""


def test_failed_handoff_is_terminal_and_does_not_retry_inference(
    tmp_path, monkeypatch: pytest.MonkeyPatch
) -> None:
    class Manager:
        @staticmethod
        def active_model() -> str:
            return "configured-model"

    monkeypatch.setattr(css_svg_ui, "_default_agent_data_dir", lambda: tmp_path)
    app = css_svg_ui.create_app("http://127.0.0.1:8000", 64, 0.2)
    app.state.agent_ui_token = "isolated-session-token"
    app.state.agent_app_data_dir = tmp_path
    app.state.model_manager = Manager()
    bot = app.state.crew_store.save_bot({
        "name": "Failing Bot",
        "instructions": "Return one text result.",
        "members": [{"agent_id": "local:workshed-agent", "required": True}],
        "coordinator_agent_id": "local:workshed-agent",
        "execution_location": "legacy_inference",
    })
    calls = 0

    def failed_completion(*_args, **_kwargs):
        nonlocal calls
        calls += 1
        raise RuntimeError("configured SGLang is offline")

    monkeypatch.setattr(css_svg_ui, "_crew_member_completion", failed_completion)
    headers = {"X-Token-Workshed-App-Session": "isolated-session-token"}
    with TestClient(app) as client:
        created = client.post(
            "/api/crew/handoffs",
            headers=headers,
            json={
                "bot_id": bot["id"],
                "conversation_id": "failed-room",
                "agent_id": "local:workshed-agent",
                "prompt": "Return one harmless sentence.",
                "confirmed": True,
            },
        )
        task_id = created.json()["item"]["id"]
        failed = client.post(
            f"/api/crew/tasks/{task_id}/run", headers=headers
        )
        retry = client.post(
            f"/api/crew/tasks/{task_id}/run", headers=headers
        )

    assert failed.status_code == 200
    assert failed.json()["item"]["state"] == "failed"
    assert "configured SGLang is offline" in failed.json()["item"]["error"]
    assert retry.status_code == 409
    assert calls == 1
