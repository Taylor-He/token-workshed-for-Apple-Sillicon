"""Hardware-independent safety tests for the isolated MLX worker contract."""

from __future__ import annotations

import json
import sys
import types
from pathlib import Path

import pytest

from token_workshed_nextcore.workshed_execution import mlx_smoke_test, quantize_mlx


def _source_model(path: Path) -> Path:
    path.mkdir(parents=True)
    (path / "config.json").write_text(json.dumps({"model_type": "qwen3"}), encoding="utf-8")
    (path / "model.safetensors").write_bytes(b"original weights" * 128)
    return path


def test_quantizer_writes_separate_local_artifact_and_reports_size_comparison(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    source = _source_model(tmp_path / "source")
    original = (source / "model.safetensors").read_bytes()
    work = tmp_path / "staging" / "run-1"
    work.mkdir(parents=True)
    config_path = work / "quantize-config.json"
    config_path.write_text("{}", encoding="utf-8")
    output = work / "qwen-4bit"
    monkeypatch.setenv("HF_HUB_OFFLINE", "0")
    monkeypatch.setenv("TRANSFORMERS_OFFLINE", "0")
    monkeypatch.setenv("HF_HUB_DISABLE_TELEMETRY", "0")

    def fake_convert(**kwargs: object) -> None:
        destination = Path(str(kwargs["mlx_path"]))
        destination.mkdir()
        (destination / "config.json").write_text(
            json.dumps({"model_type": "qwen3", "quantization": {"bits": 4, "group_size": 64}}),
            encoding="utf-8",
        )
        (destination / "model.safetensors").write_bytes(b"4-bit")

    mlx_lm = types.ModuleType("mlx_lm")
    mlx_lm.__path__ = []  # type: ignore[attr-defined]
    convert_module = types.ModuleType("mlx_lm.convert")
    convert_module.convert = fake_convert  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "mlx_lm", mlx_lm)
    monkeypatch.setitem(sys.modules, "mlx_lm.convert", convert_module)

    result = quantize_mlx(
        {
            "source_model_path": str(source),
            "output_path": str(output),
            "bits": 4,
            "group_size": 64,
            "mode": "affine",
        },
        config_path,
    )

    assert result["path"] == str(output)
    assert result["smaller"] is True
    assert result["source_bytes"] > result["output_bytes"]
    assert result["reduction_percent"] > 0
    assert (source / "model.safetensors").read_bytes() == original
    assert json.loads((output / "config.json").read_text(encoding="utf-8"))["quantization"]["bits"] == 4
    assert __import__("os").environ["HF_HUB_OFFLINE"] == "1"


def test_quantizer_rejects_existing_or_out_of_workspace_output_before_conversion(tmp_path: Path) -> None:
    source = _source_model(tmp_path / "source")
    work = tmp_path / "run"
    work.mkdir()
    config_path = work / "config.json"
    config_path.write_text("{}", encoding="utf-8")
    with pytest.raises(ValueError, match="private workspace"):
        quantize_mlx(
            {
                "source_model_path": str(source),
                "output_path": str(tmp_path / "outside"),
                "bits": 4,
                "group_size": 64,
                "mode": "affine",
            },
            config_path,
        )


def test_quantizer_never_accepts_remote_or_prequantized_source(tmp_path: Path) -> None:
    work = tmp_path / "run"
    work.mkdir()
    config_path = work / "config.json"
    config_path.write_text("{}", encoding="utf-8")
    with pytest.raises(ValueError, match="local model folder"):
        quantize_mlx(
            {"source_model_path": "org/model", "output_path": str(work / "output"), "bits": 4, "group_size": 64, "mode": "affine"},
            config_path,
        )

    source = _source_model(tmp_path / "quantized-source")
    (source / "config.json").write_text(
        json.dumps({"model_type": "qwen3", "quantization": {"bits": 4}}),
        encoding="utf-8",
    )
    with pytest.raises(ValueError, match="unquantized"):
        quantize_mlx(
            {"source_model_path": str(source), "output_path": str(work / "output"), "bits": 4, "group_size": 64, "mode": "affine"},
            config_path,
        )


def test_mlx_smoke_test_loads_the_local_artifact_and_returns_one_response(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    artifact = _source_model(tmp_path / "artifact")
    calls: dict[str, object] = {}

    class Tokenizer:
        chat_template = None

    def fake_load(path: str, *, lazy: bool = False) -> tuple[str, Tokenizer]:
        calls.update(path=path, lazy=lazy)
        return "loaded-model", Tokenizer()

    def fake_generate(model: str, tokenizer: Tokenizer, **kwargs: object) -> str:
        calls.update(model=model, generate_kwargs=kwargs)
        return "Workshed quantization check passed."

    mlx_lm = types.ModuleType("mlx_lm")
    mlx_lm.load = fake_load  # type: ignore[attr-defined]
    mlx_lm.generate = fake_generate  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "mlx_lm", mlx_lm)
    result = mlx_smoke_test(
        {"model_path": str(artifact), "prompt": "Say hello.", "max_new_tokens": 16}
    )

    assert calls["path"] == str(artifact.resolve())
    assert calls["lazy"] is False
    assert calls["generate_kwargs"] == {
        "prompt": "Say hello.",
        "max_tokens": 16,
        "verbose": False,
    }
    assert result["loaded"] is True
    assert result["engine"] == "MLX"
    assert result["output"] == "Workshed quantization check passed."


def test_qwen3_smoke_test_disables_thinking_in_chat_template(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    artifact = _source_model(tmp_path / "artifacts" / "content-addressed-model")
    (artifact / "config.json").write_text(
        json.dumps({"model_type": "qwen3", "architectures": ["Qwen3ForCausalLM"]}),
        encoding="utf-8",
    )
    calls: dict[str, object] = {}

    class Tokenizer:
        chat_template = "qwen3-template"

        def apply_chat_template(self, messages: object, **kwargs: object) -> str:
            calls.update(messages=messages, template_kwargs=kwargs)
            return "rendered Qwen3 prompt"

    mlx_lm = types.ModuleType("mlx_lm")
    mlx_lm.load = lambda path, *, lazy=False: ("loaded-model", Tokenizer())  # type: ignore[attr-defined]

    def fake_generate(model: str, tokenizer: Tokenizer, **kwargs: object) -> str:
        calls["generate_kwargs"] = kwargs
        return "OK"

    mlx_lm.generate = fake_generate  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "mlx_lm", mlx_lm)

    result = mlx_smoke_test(
        {"model_path": str(artifact), "prompt": "Reply with only OK.", "max_new_tokens": 8}
    )

    assert calls["template_kwargs"] == {
        "tokenize": False,
        "add_generation_prompt": True,
        "enable_thinking": False,
    }
    assert calls["generate_kwargs"]["prompt"] == "rendered Qwen3 prompt"  # type: ignore[index]
    assert result["output"] == "OK"


def test_mlx_smoke_test_never_returns_tagged_reasoning(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    artifact = _source_model(tmp_path / "artifact")

    class Tokenizer:
        chat_template = None

    mlx_lm = types.ModuleType("mlx_lm")
    mlx_lm.load = lambda path, *, lazy=False: ("loaded-model", Tokenizer())  # type: ignore[attr-defined]
    mlx_lm.generate = lambda *args, **kwargs: "<think>private reasoning</think>Visible answer."  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "mlx_lm", mlx_lm)

    result = mlx_smoke_test(
        {"model_path": str(artifact), "prompt": "Say hello.", "max_new_tokens": 16}
    )

    assert result["output"] == "Visible answer."
    assert "private reasoning" not in result["output"]


def test_mlx_smoke_test_rejects_unclosed_reasoning_only_output(
    tmp_path: Path,
    monkeypatch: pytest.MonkeyPatch,
) -> None:
    artifact = _source_model(tmp_path / "artifact")

    class Tokenizer:
        chat_template = None

    mlx_lm = types.ModuleType("mlx_lm")
    mlx_lm.load = lambda path, *, lazy=False: ("loaded-model", Tokenizer())  # type: ignore[attr-defined]
    mlx_lm.generate = lambda *args, **kwargs: "<think>private reasoning with no close"  # type: ignore[attr-defined]
    monkeypatch.setitem(sys.modules, "mlx_lm", mlx_lm)

    with pytest.raises(RuntimeError, match="no user-facing answer"):
        mlx_smoke_test(
            {"model_path": str(artifact), "prompt": "Say hello.", "max_new_tokens": 16}
        )
