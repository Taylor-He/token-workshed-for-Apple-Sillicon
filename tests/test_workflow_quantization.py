"""Tests for the strict, fixed-shape local MLX quantization generator."""

from __future__ import annotations

import pytest

from token_workshed_nextcore.workflow_quantization import (
    build_quantization_blocks,
    parse_quantization_plan,
)


def test_parse_quantization_plan_accepts_small_allowlisted_schema() -> None:
    parsed = parse_quantization_plan(
        '<think>choose defaults</think>```json\n{"bits":4,"group_size":64,"mode":"affine"}\n```'
    )
    assert parsed == {"bits": 4, "group_size": 64, "mode": "affine"}


@pytest.mark.parametrize(
    "content",
    [
        '{"bits":4,"group_size":64,"mode":"affine","command":"echo unsafe"}',
        '{"bits":true,"group_size":64,"mode":"affine"}',
        '{"bits":8,"group_size":64,"mode":"mxfp4"}',
        '{"bits":4,"group_size":16,"mode":"affine"}',
        '{"bits":4,"group_size":64,"mode":"shell"}',
        '{"bits":4,"group_size":64,"mode":"affine"} extra',
    ],
)
def test_parse_quantization_plan_rejects_untrusted_or_invalid_values(content: str) -> None:
    with pytest.raises(ValueError):
        parse_quantization_plan(content)


def test_builder_creates_editable_load_quantize_and_smoke_test_steps() -> None:
    blocks, edges, title = build_quantization_blocks(
        model_ref="/models/Qwen3-1.7B",
        model_id="Qwen/Qwen3-1.7B",
        bits=4,
        group_size=64,
        mode="affine",
    )
    assert [block["type_id"] for block in blocks] == [
        "load_model",
        "quantize_mlx",
        "mlx_smoke_test",
    ]
    assert [block["lane"] for block in blocks] == ["source", "improve", "verify"]
    assert blocks[0]["params"]["ref"] == "/models/Qwen3-1.7B"
    assert blocks[1]["params"]["bits"] == 4
    assert blocks[1]["params"]["group_size"] == 64
    assert blocks[1]["params"]["mode"] == "affine"
    assert blocks[1]["params"]["output_name"] == "qwen-qwen3-1.7b-mlx-4bit"
    assert len(edges) == 2
    assert "Quantize" in title


def test_builder_keeps_missing_model_as_an_editable_empty_source() -> None:
    blocks, _, _ = build_quantization_blocks(
        model_ref="",
        model_id="",
        bits=4,
        group_size=64,
        mode="affine",
    )
    assert blocks[0]["params"]["ref"] == ""
    assert blocks[0]["params"]["source_kind"] == "local"


def test_builder_rejects_remote_or_relative_model_references() -> None:
    for reference in ("org/model", "https://example.com/model", "../model"):
        with pytest.raises(ValueError):
            build_quantization_blocks(
                model_ref=reference,
                model_id="org/model",
                bits=4,
                group_size=64,
                mode="affine",
            )
