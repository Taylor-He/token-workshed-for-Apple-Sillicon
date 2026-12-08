"""Offline regressions for Community download progress reporting."""

from __future__ import annotations

import sys
import types
from types import SimpleNamespace

import pytest

from token_workshed_nextcore.desktop_ui import LocalModelServerManager


@pytest.mark.parametrize(
    ("unit", "total", "increment", "expected_percent", "expected_bytes"),
    [
        ("B", 100, 40, 40.0, 40),
        ("it", 4, 2, 50.0, 0),
    ],
)
def test_community_download_exposes_live_progress_without_terminal_tqdm(
    monkeypatch: pytest.MonkeyPatch,
    unit: str,
    total: int,
    increment: int,
    expected_percent: float,
    expected_bytes: int,
) -> None:
    manager = LocalModelServerManager("python", "127.0.0.1", 8010)
    observed: dict[str, object] = {}

    class FakeTqdm:
        def __init__(self, *args: object, **kwargs: object) -> None:
            self.total = kwargs.get("total")
            self.n = int(kwargs.get("initial", 0) or 0)

        def update(self, amount: int = 1) -> None:
            self.n += amount

    def snapshot_download(
        *,
        repo_id: str,
        token: str | None = None,
        dry_run: bool = False,
        tqdm_class: type | None = None,
        max_workers: int | None = None,
    ) -> object:
        if dry_run:
            return [SimpleNamespace(file_size=100, will_download=True)]
        assert tqdm_class is not None
        progress = tqdm_class(total=total, unit=unit)
        progress.update(increment)
        observed["progress"] = manager.community_job_status()
        return "/private/tmp/community-progress-fixture"

    hub = types.ModuleType("huggingface_hub")
    hub.__path__ = []  # type: ignore[attr-defined]
    hub.snapshot_download = snapshot_download  # type: ignore[attr-defined]
    hub_utils = types.ModuleType("huggingface_hub.utils")
    hub_utils.tqdm = FakeTqdm  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "huggingface_hub", hub)
    monkeypatch.setitem(sys.modules, "huggingface_hub.utils", hub_utils)
    monkeypatch.setattr(
        "token_workshed_nextcore.desktop_ui._load_hf_binding_state",
        lambda: {},
    )
    monkeypatch.setattr(
        "token_workshed_nextcore.desktop_ui.invalidate_local_snapshot_cache",
        lambda: None,
    )

    manager._run_hf_model_download_job("job-progress", "Example/Small-Model")

    live = observed["progress"]
    assert isinstance(live, dict)
    assert live["status"] == "downloading"
    assert live["progress_percent"] == expected_percent
    assert live["progress_downloaded_bytes"] == expected_bytes
    assert live["progress_total_bytes"] == 100
    assert manager.community_job_status()["status"] == "completed"
