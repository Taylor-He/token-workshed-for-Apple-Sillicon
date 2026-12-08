"""Contract coverage for schema-driven Workshed manager APIs."""

from __future__ import annotations

import json
import sys
import tempfile
import types
from pathlib import Path
from typing import Any

import pytest
from fastapi import FastAPI
from fastapi.testclient import TestClient

from token_workshed_nextcore import desktop_ui
from token_workshed_nextcore.desktop_ui import _register_workshed_contract_routes
from token_workshed_nextcore.workshed import WorkshedService


class _Manager:
    _snapshot_has_required_files = desktop_ui.LocalModelServerManager._snapshot_has_required_files

    def discover_models(self) -> list[str]:
        return ["org/local-model", "workshed/managed"]

    def search_community_models(self, query: str, limit: int) -> list[dict[str, Any]]:
        assert limit >= 1
        return [
            {"id": "org/local-model", "source": "local", "local": True},
            {
                "id": "org/hub-model",
                "source": "community",
                "developer": "Org",
                "size_label": "3B",
                "quantization_label": "BF16",
                "downloads": 120,
                "likes": 7,
                "pipeline_tag": "text-generation",
            },
        ]


class _DraftManager(_Manager):
    def __init__(self, model: str = "org/test", server_url: str = "http://127.0.0.1:8010") -> None:
        self.model = model
        self.server_url = server_url

    def active_model(self) -> str:
        return self.model

    def active_server_url(self) -> str:
        return self.server_url


class _Workshed:
    def __init__(self, model_path: Path | None = None) -> None:
        self.model_path = model_path
        self._test_root = tempfile.TemporaryDirectory(prefix="workshed-contract-")
        self.root = Path(self._test_root.name)

    def managed_model_ids(self) -> list[str]:
        return ["workshed/managed"]

    def resolve_model(self, model_id: str) -> str | None:
        if model_id == "workshed/managed" and self.model_path is not None:
            return str(self.model_path)
        return None

    def capabilities(self) -> dict[str, Any]:
        return {
            "ok": True,
            "runtime": {"local_only": True},
            "blocks": [],
        }

    def run_receipt(self, run_id: str) -> dict[str, Any]:
        if run_id == "missing":
            raise KeyError("Workshed run not found.")
        return {
            "schema_version": 2,
            "run_id": run_id,
            "status": "running",
            "finalized": False,
        }


class _DraftSideEffectGuard(_Workshed):
    def __init__(self) -> None:
        super().__init__()
        self.saved = 0
        self.runs = 0

    def create_work_order(self, *_args: Any, **_kwargs: Any) -> None:
        self.saved += 1

    def start(self, *_args: Any, **_kwargs: Any) -> None:
        self.runs += 1


def _client(
    *,
    manager: Any | None = None,
    workshed: Any | None = None,
) -> TestClient:
    app = FastAPI()
    _register_workshed_contract_routes(
        app,
        manager=manager or _Manager(),
        workshed_service=workshed or _Workshed(),
        manager_api_token="manager-token",
    )
    return TestClient(app)


def _headers() -> dict[str, str]:
    return {"x-token-workshed-manager-token": "manager-token"}


def test_workflow_draft_endpoint_uses_configured_model_and_returns_canonical_draft(monkeypatch) -> None:
    manager = _DraftManager()
    sent = {}

    class Response:
        ok = True

        @staticmethod
        def json() -> dict[str, Any]:
            return {"choices": [{"message": {"content": '{"version":1,"title":"Summary and translation","steps":[{"kind":"summarize","limit":3},{"kind":"translate","language":"en"}]}'}}]}

    def fake_post(url: str, **kwargs: Any) -> Response:
        sent.update(url=url, **kwargs)
        return Response()

    monkeypatch.setattr(desktop_ui.requests, "post", fake_post)
    with _client(manager=manager) as client:
        response = client.post(
            "/api/manager/workshed/workflow-draft",
            headers=_headers(),
            json={"description": "Summarize this text in three points, then translate it into English."},
        )

    assert response.status_code == 200, response.text
    assert response.json()["draft"]["steps"] == [
        {"kind": "summarize", "limit": 3},
        {"kind": "translate", "language": "en"},
    ]
    assert sent["url"] == "http://127.0.0.1:8010/v1/chat/completions"
    assert sent["json"]["model"] == "org/test"
    assert sent["json"]["stream"] is False


def test_workflow_draft_rejects_untrusted_model_schema_without_saving_or_running(monkeypatch) -> None:
    manager = _DraftManager()
    work = _DraftSideEffectGuard()

    class Response:
        ok = True

        @staticmethod
        def json() -> dict[str, Any]:
            return {"choices": [{"message": {"content": '{"version":1,"title":"bad","steps":[{"kind":"shell","command":"touch /tmp/no"}]}'}}]}

    monkeypatch.setattr(desktop_ui.requests, "post", lambda *_args, **_kwargs: Response())
    with _client(manager=manager, workshed=work) as client:
        response = client.post(
            "/api/manager/workshed/workflow-draft",
            headers=_headers(),
            json={"description": "Run a shell command"},
        )

    assert response.status_code == 502
    assert "Nothing was saved or run" in response.json()["detail"]
    assert work.saved == 0 and work.runs == 0


def test_workflow_draft_reports_model_offline(monkeypatch) -> None:
    manager = _DraftManager(model="", server_url="")
    with _client(manager=manager) as client:
        response = client.post(
            "/api/manager/workshed/workflow-draft",
            headers=_headers(),
            json={"description": "Summarize and translate."},
        )
    assert response.status_code == 503
    assert "Start a supported model" in response.json()["detail"]
    assert "No SGLang model is selected or running" in response.json()["detail"]


def test_quantization_draft_reports_refused_endpoint_without_fallback(monkeypatch) -> None:
    manager = _DraftManager(server_url="http://127.0.0.1:18010")

    def refused(*_args: Any, **_kwargs: Any) -> None:
        raise desktop_ui.requests.ConnectionError("connection refused")

    monkeypatch.setattr(desktop_ui.requests, "post", refused)
    with _client(manager=manager) as client:
        response = client.post(
            "/api/manager/workshed/quantization-workflow-draft",
            headers=_headers(),
            json={"description": "把这个模型量化到更小"},
        )

    assert response.status_code == 503
    detail = response.json()["detail"]
    assert "127.0.0.1:18010" in detail
    assert "connection was refused or the server was unreachable" in detail
    assert "No provider fallback was used" in detail


def test_workflow_draft_save_update_and_reopen_never_run_work_order(tmp_path: Path, monkeypatch) -> None:
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    monkeypatch.setattr(
        desktop_ui.requests,
        "post",
        lambda *_args, **_kwargs: pytest.fail("saving or reopening a draft must not call SGLang"),
    )
    first = {
        "version": 1,
        "title": "Summary and translation",
        "steps": [
            {"kind": "summarize", "limit": 3},
            {"kind": "translate", "language": "en"},
        ],
    }
    edited = {
        "version": 1,
        "title": "Key points in French",
        "steps": [
            {"kind": "extract_key_points", "limit": 5},
            {"kind": "translate", "language": "fr"},
        ],
    }

    with _client(workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts",
            headers=_headers(),
            json={"draft": first},
        )
        assert created.status_code == 200, created.text
        item = created.json()["item"]
        draft_id = item["id"]
        assert item["draft"] == first

        listing = client.get("/api/manager/workshed/workflow-drafts", headers=_headers())
        assert listing.status_code == 200
        assert [entry["id"] for entry in listing.json()["items"]] == [draft_id]

        updated = client.put(
            f"/api/manager/workshed/workflow-drafts/{draft_id}",
            headers=_headers(),
            json={"draft": edited},
        )
        assert updated.status_code == 200, updated.text
        reopened = client.get(
            f"/api/manager/workshed/workflow-drafts/{draft_id}", headers=_headers()
        )
        assert reopened.status_code == 200
        assert reopened.json()["item"]["draft"] == edited

    # A new route registration (as in a manager restart) reads the same file.
    with _client(workshed=work) as restarted_client:
        reopened_after_restart = restarted_client.get(
            f"/api/manager/workshed/workflow-drafts/{draft_id}", headers=_headers()
        )
        assert reopened_after_restart.status_code == 200
        assert reopened_after_restart.json()["item"]["draft"] == edited

    with _client(workshed=work) as client:
        rejected = client.post(
            "/api/manager/workshed/workflow-drafts",
            headers=_headers(),
            json={"draft": {"version": 1, "title": "unsafe", "steps": [{"kind": "shell", "command": "echo no"}]}},
        )
        assert rejected.status_code == 422
        assert client.get("/api/manager/workshed/workflow-drafts", headers=_headers()).json()["items"] == [updated.json()["item"]]

    assert work.saved == 0 and work.runs == 0
    store_path = tmp_path / "workflow-drafts.json"
    assert store_path.is_file()
    assert json.loads(store_path.read_text(encoding="utf-8"))["version"] == 1


def test_workflow_draft_runs_explicitly_in_order_and_passes_each_result_forward(
    tmp_path: Path, monkeypatch
) -> None:
    manager = _DraftManager()
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    draft = {
        "version": 1,
        "title": "Summarize, translate, extract",
        "steps": [
            {"kind": "summarize", "limit": 3},
            {"kind": "translate", "language": "en"},
            {"kind": "extract_key_points", "limit": 2},
        ],
    }
    sent: list[dict[str, Any]] = []
    outputs = iter(["short summary", "short summary in English", "final key points"])

    class Response:
        ok = True

        def __init__(self, content: str) -> None:
            self.content = content

        def json(self) -> dict[str, Any]:
            return {"choices": [{"message": {"content": self.content}}]}

    def fake_post(url: str, **kwargs: Any) -> Response:
        assert url == "http://127.0.0.1:8010/v1/chat/completions"
        sent.append(kwargs["json"])
        return Response(next(outputs))

    monkeypatch.setattr(desktop_ui.requests, "post", fake_post)
    with _client(manager=manager, workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts",
            headers=_headers(),
            json={"draft": draft},
        )
        assert created.status_code == 200, created.text
        draft_id = created.json()["item"]["id"]

        # Merely saving, listing, and reopening did not invoke inference.
        assert sent == []
        assert client.get("/api/manager/workshed/workflow-drafts", headers=_headers()).status_code == 200
        assert client.get(
            f"/api/manager/workshed/workflow-drafts/{draft_id}", headers=_headers()
        ).status_code == 200
        assert sent == []

        response = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": draft, "input_text": "original text"},
        )

    assert response.status_code == 200, response.text
    payload = response.json()
    assert payload["status"] == "succeeded"
    assert payload["model"] == "org/test"
    assert payload["final_output"] == "final key points"
    assert [item["output"] for item in payload["results"]] == [
        "short summary",
        "short summary in English",
        "final key points",
    ]
    assert [item["messages"][1]["content"] for item in sent] == [
        "original text",
        "short summary",
        "short summary in English",
    ]
    assert all(item["model"] == "org/test" and item["stream"] is False for item in sent)
    assert all("tools" not in item and "tool_choice" not in item for item in sent)
    assert work.saved == 0 and work.runs == 0


def test_quantization_generator_returns_order_steps_without_saving_or_running(monkeypatch, tmp_path: Path) -> None:
    manager = _DraftManager(model="org/local-model")
    work = _DraftSideEffectGuard()
    local_path = tmp_path / "snapshot"
    local_path.mkdir()
    sent: dict[str, Any] = {}

    class Response:
        ok = True

        @staticmethod
        def json() -> dict[str, Any]:
            return {"choices": [{"message": {"content": '{"bits":4,"group_size":64,"mode":"affine"}'}}]}

    def fake_post(url: str, **kwargs: Any) -> Response:
        sent.update(url=url, **kwargs)
        return Response()

    monkeypatch.setattr(desktop_ui.requests, "post", fake_post)
    monkeypatch.setattr(
        desktop_ui,
        "_resolve_workshed_options",
        lambda *_args, **_kwargs: {
            "items": [
                {"id": str(local_path), "metadata": {"hub_id": "org/local-model", "ref": str(local_path)}}
            ]
        },
    )
    with _client(manager=manager, workshed=work) as client:
        response = client.post(
            "/api/manager/workshed/quantization-workflow-draft",
            headers=_headers(),
            json={"description": "把这个模型量化到更小"},
        )

    assert response.status_code == 200, response.text
    workflow = response.json()["workflow"]
    assert workflow["model_missing"] is False
    assert workflow["target_model"] == "org/local-model"
    assert [block["type_id"] for block in workflow["blocks"]] == [
        "load_model", "quantize_mlx", "mlx_smoke_test"
    ]
    assert workflow["blocks"][0]["params"]["ref"] == str(local_path)
    assert workflow["blocks"][1]["params"] == {
        "preset_id": "custom",
        "bits": 4,
        "group_size": 64,
        "mode": "affine",
        "output_name": "org-local-model-mlx-4bit",
    }
    assert len(workflow["edges"]) == 2
    assert sent["url"] == "http://127.0.0.1:8010/v1/chat/completions"
    assert sent["json"]["model"] == "org/local-model"
    assert sent["json"]["chat_template_kwargs"] == {"enable_thinking": False}
    assert work.saved == 0 and work.runs == 0


def test_quantization_generator_keeps_missing_local_model_in_source_step(monkeypatch) -> None:
    manager = _DraftManager(model="org/model-not-cached")

    class Response:
        ok = True

        @staticmethod
        def json() -> dict[str, Any]:
            return {"choices": [{"message": {"content": '{"bits":4,"group_size":64,"mode":"affine"}'}}]}

    monkeypatch.setattr(desktop_ui.requests, "post", lambda *_args, **_kwargs: Response())
    monkeypatch.setattr(desktop_ui, "_resolve_workshed_options", lambda *_args, **_kwargs: {"items": []})
    with _client(manager=manager) as client:
        response = client.post(
            "/api/manager/workshed/quantization-workflow-draft",
            headers=_headers(),
            json={"description": "把这个模型量化到更小"},
        )
    assert response.status_code == 200, response.text
    workflow = response.json()["workflow"]
    assert workflow["model_missing"] is True
    assert workflow["blocks"][0]["params"]["ref"] == ""


def test_quantization_generator_rejects_untrusted_parameters_without_saving_or_running(monkeypatch) -> None:
    work = _DraftSideEffectGuard()

    class Response:
        ok = True

        @staticmethod
        def json() -> dict[str, Any]:
            return {"choices": [{"message": {"content": '{"bits":4,"group_size":64,"mode":"affine","command":"rm -rf /"}'}}]}

    monkeypatch.setattr(desktop_ui.requests, "post", lambda *_args, **_kwargs: Response())
    with _client(manager=_DraftManager(), workshed=work) as client:
        response = client.post(
            "/api/manager/workshed/quantization-workflow-draft",
            headers=_headers(),
            json={"description": "把这个模型量化到更小"},
        )
    assert response.status_code == 502
    assert "Nothing was added or run" in response.json()["detail"]
    assert work.saved == 0 and work.runs == 0


def test_quantization_generator_reports_offline_without_fallback_or_side_effects(monkeypatch) -> None:
    work = _DraftSideEffectGuard()
    manager = _DraftManager(model="", server_url="")
    monkeypatch.setattr(
        desktop_ui.requests,
        "post",
        lambda *_args, **_kwargs: pytest.fail("offline generation must not switch providers"),
    )
    with _client(manager=manager, workshed=work) as client:
        response = client.post(
            "/api/manager/workshed/quantization-workflow-draft",
            headers=_headers(),
            json={"description": "把这个模型量化到更小"},
        )
    assert response.status_code == 503
    assert work.saved == 0 and work.runs == 0


def test_workflow_draft_run_stops_after_first_failed_step(tmp_path: Path, monkeypatch) -> None:
    manager = _DraftManager()
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    draft = {
        "version": 1,
        "title": "Three steps",
        "steps": [
            {"kind": "summarize", "limit": 2},
            {"kind": "translate", "language": "en"},
            {"kind": "extract_key_points", "limit": 2},
        ],
    }
    calls: list[dict[str, Any]] = []

    class Response:
        def __init__(self, ok: bool, content: str = "") -> None:
            self.ok = ok
            self.content = content

        def json(self) -> dict[str, Any]:
            return {"choices": [{"message": {"content": self.content}}]}

    def fake_post(_url: str, **kwargs: Any) -> Response:
        calls.append(kwargs["json"])
        return Response(len(calls) == 1, "first output")

    monkeypatch.setattr(desktop_ui.requests, "post", fake_post)
    with _client(manager=manager, workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts", headers=_headers(), json={"draft": draft}
        )
        draft_id = created.json()["item"]["id"]
        response = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": draft, "input_text": "input"},
        )

    assert response.status_code == 502
    assert "step 2" in response.json()["detail"]
    assert "later steps were not run" in response.json()["detail"]
    assert len(calls) == 2
    assert work.saved == 0 and work.runs == 0


def test_workflow_draft_run_reports_offline_without_provider_fallback(
    tmp_path: Path, monkeypatch
) -> None:
    manager = _DraftManager(model="", server_url="")
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    draft = {
        "version": 1,
        "title": "Summary",
        "steps": [{"kind": "summarize", "limit": 3}],
    }
    monkeypatch.setattr(
        desktop_ui.requests,
        "post",
        lambda *_args, **_kwargs: pytest.fail("offline run must not select another provider"),
    )
    with _client(manager=manager, workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts", headers=_headers(), json={"draft": draft}
        )
        draft_id = created.json()["item"]["id"]
        response = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": draft, "input_text": "input"},
        )

    assert response.status_code == 503
    assert "No SGLang model is selected or running" in response.json()["detail"]
    assert "Start a supported model in Workshed" in response.json()["detail"]
    assert work.saved == 0 and work.runs == 0


def test_workflow_draft_run_reports_sglang_connection_loss_and_stops(
    tmp_path: Path, monkeypatch
) -> None:
    manager = _DraftManager()
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    draft = {
        "version": 1,
        "title": "Two steps",
        "steps": [
            {"kind": "summarize", "limit": 2},
            {"kind": "translate", "language": "en"},
        ],
    }
    calls = 0

    def unavailable(*_args: Any, **_kwargs: Any) -> Any:
        nonlocal calls
        calls += 1
        raise desktop_ui.requests.ConnectionError("local SGLang is offline")

    monkeypatch.setattr(desktop_ui.requests, "post", unavailable)
    with _client(manager=manager, workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts", headers=_headers(), json={"draft": draft}
        )
        draft_id = created.json()["item"]["id"]
        response = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": draft, "input_text": "input"},
        )

    assert response.status_code == 503
    assert "SGLang became unavailable during step 1" in response.json()["detail"]
    assert "later steps were not run" in response.json()["detail"]
    assert calls == 1
    assert work.saved == 0 and work.runs == 0


def test_workflow_draft_run_rejects_unsaved_edits_and_extra_actions(tmp_path: Path, monkeypatch) -> None:
    manager = _DraftManager()
    work = _DraftSideEffectGuard()
    work.root = tmp_path
    draft = {
        "version": 1,
        "title": "Saved summary",
        "steps": [{"kind": "summarize", "limit": 3}],
    }
    calls = 0

    def fake_post(*_args: Any, **_kwargs: Any) -> Any:
        nonlocal calls
        calls += 1
        pytest.fail("draft mismatch or extra action field must be rejected before inference")

    monkeypatch.setattr(desktop_ui.requests, "post", fake_post)
    with _client(manager=manager, workshed=work) as client:
        created = client.post(
            "/api/manager/workshed/workflow-drafts", headers=_headers(), json={"draft": draft}
        )
        draft_id = created.json()["item"]["id"]
        changed = {**draft, "steps": [{"kind": "summarize", "limit": 4}]}
        conflict = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": changed, "input_text": "input"},
        )
        action = client.post(
            f"/api/manager/workshed/workflow-drafts/{draft_id}/run",
            headers=_headers(),
            json={"draft": draft, "input_text": "input", "shell": "echo unsafe"},
        )

    assert conflict.status_code == 409
    assert action.status_code == 422
    assert calls == 0


def test_options_contract_exposes_only_sglang_workflow_providers() -> None:
    provider_schema = desktop_ui.WorkshedOptionsPayload.model_json_schema()["properties"][
        "provider"
    ]

    assert set(provider_schema["enum"]) == {
        "models.local",
        "models.managed",
        "models.hub",
        "datasets.hub",
        "lm_eval.tasks",
    }


def test_capability_catalog_only_references_registered_option_providers(
    tmp_path: Path,
) -> None:
    allowed = set(
        desktop_ui.WorkshedOptionsPayload.model_json_schema()["properties"]["provider"][
            "enum"
        ]
    )
    capabilities = WorkshedService(root=tmp_path).capabilities()
    referenced: set[str] = set()

    for block in capabilities["blocks"]:
        properties = block["param_schema"].get("properties", {})
        for field_schema in properties.values():
            x_ui = field_schema.get("x-ui", {})
            if x_ui.get("options_provider"):
                referenced.add(x_ui["options_provider"])
            provider_by = x_ui.get("options_provider_by", {})
            referenced.update(
                provider
                for key, provider in provider_by.items()
                if key != "field" and provider
            )

    assert referenced == allowed

    block_ids = {block["type_id"] for block in capabilities["blocks"]}
    assert "quantize_mlx" in block_ids
    assert "mlx_smoke_test" in block_ids
    assert "train_sft" not in block_ids


def test_options_require_manager_auth_and_strict_provider_allowlist() -> None:
    with _client() as client:
        unauthorized = client.post(
            "/api/manager/workshed/options",
            json={"provider": "models.local"},
        )
        assert unauthorized.status_code == 401

        unsupported = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={
                "provider": "packages.install",
                "context": {"url": "https://example.test"},
            },
        )
        assert unsupported.status_code == 422

        extra = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={"provider": "models.local", "package": "arbitrary"},
        )
        assert extra.status_code == 422


def test_local_and_managed_model_options_are_separate(monkeypatch, tmp_path: Path) -> None:
    snapshot = tmp_path / "snapshots" / ("a" * 40)
    snapshot.mkdir(parents=True)
    (snapshot / "config.json").write_text("{}", encoding="utf-8")
    (snapshot / "tokenizer.json").write_text("{}", encoding="utf-8")
    (snapshot / "model.safetensors").write_bytes(b"model")
    monkeypatch.setattr(
        "huggingface_hub.scan_cache_dir",
        lambda: types.SimpleNamespace(repos=[types.SimpleNamespace(
            repo_id="org/local-model", repo_type="model", revisions=[types.SimpleNamespace(
                snapshot_path=snapshot, commit_hash="a" * 40, refs=["main"], last_modified=1,
            )],
        )]),
    )
    with _client() as client:
        local = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={
                "provider": "models.local",
                "query": "local",
                "limit": 24,
                "context": {},
            },
        )
        assert local.status_code == 200
        assert local.json()["items"] == [
            {
                "id": str(snapshot),
                "label": "org/local-model",
                "description": "Local snapshot · aaaaaaaa",
                "metadata": {
                    "source": "local", "ref": str(snapshot), "hub_id": "org/local-model", "commit_hash": "a" * 40,
                },
            }
        ]
        assert local.json()["next_cursor"] == ""

        managed = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={"provider": "models.managed", "query": "managed"},
        )
        assert managed.status_code == 200
        assert {item["id"] for item in managed.json()["items"]} == {"workshed/managed"}


def test_hub_models_reuse_manager_search_without_returning_local_rows() -> None:
    with _client() as client:
        response = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={"provider": "models.hub", "query": "hub"},
        )
        assert response.status_code == 200
        payload = response.json()
        assert [item["id"] for item in payload["items"]] == ["org/hub-model"]
        assert payload["items"][0]["metadata"]["source"] == "hub"


def test_hub_offline_is_a_clear_empty_result_instead_of_500() -> None:
    manager = _Manager()

    def offline(_query: str, _limit: int) -> list[dict[str, Any]]:
        raise OSError("offline")

    manager.search_community_models = offline  # type: ignore[method-assign]
    with _client(manager=manager) as client:
        response = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={"provider": "models.hub"},
        )
        assert response.status_code == 200
        assert response.json()["items"] == []
        assert "offline" in response.json()["message"].lower()


def test_removed_training_and_quantization_option_providers_are_rejected() -> None:
    with _client() as client:
        for provider in ("quantization.presets", "model.target_modules"):
            response = client.post(
                "/api/manager/workshed/options",
                headers=_headers(),
                json={"provider": provider},
            )
            assert response.status_code == 422


def test_dataset_and_lm_eval_providers_keep_the_uniform_contract(
    monkeypatch: Any,
) -> None:
    monkeypatch.setattr(
        desktop_ui,
        "_workshed_hub_dataset_options",
        lambda query, limit: (
            [
                desktop_ui._workshed_option_item(
                    "org/dataset",
                    "org/dataset",
                    "Dataset",
                    {"source": "hub"},
                )
            ],
            "",
        ),
    )
    monkeypatch.setattr(
        desktop_ui,
        "_workshed_lm_eval_task_options",
        lambda query, limit: (
            [
                desktop_ui._workshed_option_item(
                    "mmlu",
                    "mmlu",
                    "lm-eval task",
                    {"source": "lm_eval"},
                )
            ],
            "",
        ),
    )

    with _client() as client:
        for provider, expected_id in (
            ("datasets.hub", "org/dataset"),
            ("lm_eval.tasks", "mmlu"),
        ):
            response = client.post(
                "/api/manager/workshed/options",
                headers=_headers(),
                json={"provider": provider, "query": ""},
            )
            assert response.status_code == 200
            payload = response.json()
            assert payload["provider"] == provider
            assert payload["items"][0]["id"] == expected_id
            assert payload["next_cursor"] == ""


def test_lm_eval_provider_filters_installed_tasks_through_release_allowlist(
    monkeypatch: Any,
) -> None:
    tasks_module = types.ModuleType("lm_eval.tasks")

    class TaskManager:
        all_tasks = ["gsm8k", "mmlu", "unreviewed_new_task"]

    tasks_module.TaskManager = TaskManager  # type: ignore[attr-defined]
    package = types.ModuleType("lm_eval")
    package.tasks = tasks_module  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "lm_eval", package)
    monkeypatch.setitem(sys.modules, "lm_eval.tasks", tasks_module)

    with _client() as client:
        response = client.post(
            "/api/manager/workshed/options",
            headers=_headers(),
            json={"provider": "lm_eval.tasks", "query": ""},
        )

    assert response.status_code == 200
    assert [item["id"] for item in response.json()["items"]] == ["gsm8k", "mmlu"]
    assert all(
        item["metadata"]["allowlist_version"] == "0.2.0"
        for item in response.json()["items"]
    )


def test_run_receipt_contract_supports_in_progress_runs_and_404() -> None:
    with _client() as client:
        response = client.get(
            "/api/manager/workshed/runs/run-1/receipt",
            headers=_headers(),
        )
        assert response.status_code == 200
        assert response.json() == {
            "ok": True,
            "receipt": {
                "schema_version": 2,
                "run_id": "run-1",
                "status": "running",
                "finalized": False,
            },
        }

        missing = client.get(
            "/api/manager/workshed/runs/missing/receipt",
            headers=_headers(),
        )
        assert missing.status_code == 404
        assert "not found" in missing.json()["detail"].lower()


def test_run_receipt_route_uses_the_real_workshed_service(tmp_path: Path) -> None:
    """Do not let a test double hide drift between the route and service API."""

    service = WorkshedService(root=tmp_path)
    with service._lock:
        service._runs["real-run"] = {
            "id": "real-run",
            "status": "running",
            "work_order_id": "work-order-1",
            "work_order_revision": 3,
            "work_order_hash": "work-order-hash",
            "plan_digest": "plan-digest",
            "catalog_digest": "catalog-digest",
            "capability_digest": "capability-digest",
            "created_at": "2026-08-22T00:00:00Z",
            "steps": [],
            "artifacts": [],
        }
    try:
        with _client(workshed=service) as client:
            active = client.get(
                "/api/manager/workshed/runs/real-run/receipt",
                headers=_headers(),
            )
            missing = client.get(
                "/api/manager/workshed/runs/not-a-run/receipt",
                headers=_headers(),
            )
        assert active.status_code == 200
        assert active.json()["receipt"] == {
            "schema_version": 2,
            "run_id": "real-run",
            "status": "running",
            "finalized": False,
            "work_order_id": "work-order-1",
            "work_order_revision": 3,
            "work_order_hash": "work-order-hash",
            "plan_digest": "plan-digest",
            "catalog_digest": "catalog-digest",
            "capability_digest": "capability-digest",
            "created_at": "2026-08-22T00:00:00Z",
            "finalized_at": "",
            "steps": [],
            "artifacts": [],
        }
        assert missing.status_code == 404
        assert "not found" in missing.json()["detail"].lower()
    finally:
        service.shutdown()


def test_real_workshed_capabilities_are_strictly_local(tmp_path: Path) -> None:
    capabilities = WorkshedService(root=tmp_path).capabilities()

    assert capabilities["runtime"]["local_only"] is True
    assert {runner["id"] for runner in capabilities["runners"]} == {"manager"}
    assert all(runner["kind"] == "local" for runner in capabilities["runners"])
    serialized = json.dumps(capabilities).lower()
    assert "vllm_cuda" not in serialized
    assert "worker_id" not in serialized
