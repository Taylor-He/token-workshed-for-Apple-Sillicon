# SPDX-License-Identifier: Apache-2.0
"""Safe integrity reporting for incomplete local model snapshots."""

from __future__ import annotations

from types import SimpleNamespace

from token_workshed_nextcore.desktop_ui import LocalModelServerManager


def test_discovery_reports_integrity_without_deleting(monkeypatch) -> None:
    manager = LocalModelServerManager("python", "127.0.0.1", 8000)
    calls: list[tuple[bool, bool]] = []

    def fake_cleanup(*, force: bool = False, apply_delete: bool = False):
        calls.append((force, apply_delete))
        return {"checked": True, "removed": [], "pending": [], "errors": []}

    monkeypatch.setattr(manager, "_cleanup_incomplete_models_locked", fake_cleanup)
    monkeypatch.setattr(
        "huggingface_hub.scan_cache_dir",
        lambda: SimpleNamespace(repos=[]),
    )

    assert manager.discover_models() == []
    assert calls == [(False, False)]


def test_incomplete_snapshot_is_preserved_and_not_available(monkeypatch, tmp_path) -> None:
    cache = SimpleNamespace()
    cache.repos = [
        SimpleNamespace(
            repo_type="model",
            repo_id="owner/incomplete-model",
            revisions=[
                SimpleNamespace(
                    snapshot_path=str(tmp_path / "partial-snapshot"),
                    commit_hash="deadbeef",
                )
            ],
            repo_path=str(tmp_path / "owner--incomplete-model"),
        )
    ]

    def delete_revisions(*hashes: str):
        raise AssertionError("Model discovery must not delete cached revisions.")

    cache.delete_revisions = delete_revisions
    monkeypatch.setattr("huggingface_hub.scan_cache_dir", lambda: cache)

    manager = LocalModelServerManager("python", "127.0.0.1", 8000)
    assert manager.discover_models() == []
    assert len(cache.repos) == 1

    report = manager.model_integrity_report()
    assert report["removed"] == []
    assert report["pending"] == [
        {"repo_id": "owner/incomplete-model", "reason": "incomplete"}
    ]
    assert report["requires_confirmation"] is True
    assert report["apply_delete"] is False
