from __future__ import annotations

from fastapi.testclient import TestClient

from token_workshed_nextcore import css_svg_ui


def test_manager_app_starts_and_closes_mirage_backend_on_current_fastapi(monkeypatch, tmp_path) -> None:
    class CloseProbe:
        closed = 0

        def close(self) -> None:
            self.closed += 1

    mirage = CloseProbe()
    monkeypatch.setenv("TOKEN_WORKSHED_AGENT_DATA_DIR", str(tmp_path / "agent"))
    monkeypatch.setattr(css_svg_ui, "configure_mirage_instances", lambda: mirage)

    app = css_svg_ui.create_app("http://127.0.0.1:8010", 128, 0.2)
    with TestClient(app) as client:
        response = client.get("/")
        assert response.status_code == 200
        assert response.json()["ok"] is True

    assert mirage.closed == 1
