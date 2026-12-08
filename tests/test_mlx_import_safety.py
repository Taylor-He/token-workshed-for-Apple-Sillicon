# SPDX-License-Identifier: Apache-2.0
from __future__ import annotations

import subprocess

from tests._mlx_import_safety import probe_mlx_import


def test_mlx_probe_contains_child_abort_and_disables_network(monkeypatch) -> None:
    captured: dict[str, object] = {}

    def fake_run(command, **kwargs):
        captured["command"] = command
        captured["environment"] = kwargs["env"]
        return subprocess.CompletedProcess(command, -6, stdout="", stderr="Metal init failed")

    probe_mlx_import.cache_clear()
    monkeypatch.setattr(subprocess, "run", fake_run)

    available, reason = probe_mlx_import("mlx.fixture")

    assert available is False
    assert "SIGABRT" in reason
    assert "Metal init failed" in reason
    assert captured["environment"]["HF_HUB_OFFLINE"] == "1"
    assert captured["environment"]["TRANSFORMERS_OFFLINE"] == "1"
    assert "mlx.fixture" in captured["command"][-1]
