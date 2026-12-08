# SPDX-License-Identifier: Apache-2.0
"""Strict parsing and safe block construction for local MLX quantization drafts."""

from __future__ import annotations

import json
import re
import uuid
from pathlib import Path
from typing import Any

_BITS = {2, 3, 4, 6, 8}
_GROUP_SIZES = {32, 64, 128, 256}
_MODES = {"affine", "mxfp4"}


def parse_quantization_plan(content: Any) -> dict[str, Any]:
    """Accept only the small, non-executable parameter object returned by SGLang."""

    if not isinstance(content, str) or len(content) > 4000:
        raise ValueError("The model returned an invalid quantization plan.")
    text = re.sub(r"<think>[\s\S]*?</think>", "", content, flags=re.IGNORECASE).strip()
    text = re.sub(r"^```(?:json)?\s*|\s*```$", "", text, flags=re.IGNORECASE).strip()
    start = text.find("{")
    if start < 0:
        raise ValueError("The model did not return a JSON quantization plan.")
    try:
        parsed, end = json.JSONDecoder().raw_decode(text[start:])
    except (json.JSONDecodeError, TypeError) as exc:
        raise ValueError("The model returned malformed quantization JSON.") from exc
    if text[start + end :].strip():
        raise ValueError("The model returned text outside the quantization plan.")
    if not isinstance(parsed, dict) or set(parsed) != {"bits", "group_size", "mode"}:
        raise ValueError("The model returned fields outside the quantization allowlist.")
    bits = parsed.get("bits")
    group_size = parsed.get("group_size")
    mode = parsed.get("mode")
    if isinstance(bits, bool) or not isinstance(bits, int) or bits not in _BITS:
        raise ValueError("The quantization bit width is not supported.")
    if isinstance(group_size, bool) or not isinstance(group_size, int) or group_size not in _GROUP_SIZES:
        raise ValueError("The quantization group size is not supported.")
    if not isinstance(mode, str) or mode not in _MODES:
        raise ValueError("The MLX quantization mode is not supported.")
    if mode == "mxfp4" and bits != 4:
        raise ValueError("MLX mxfp4 requires 4-bit quantization.")
    return {"bits": bits, "group_size": group_size, "mode": mode}


def _safe_slug(value: str, fallback: str) -> str:
    slug = re.sub(r"[^A-Za-z0-9._-]+", "-", value.strip()).strip(".-_")
    return (slug[:100] or fallback).lower()


def build_quantization_blocks(
    *,
    model_ref: str,
    model_id: str,
    bits: int,
    group_size: int,
    mode: str,
) -> tuple[list[dict[str, Any]], list[dict[str, Any]], str]:
    """Build the fixed load → quantize → load-and-smoke-test Work Order graph."""

    parsed = parse_quantization_plan(
        json.dumps({"bits": bits, "group_size": group_size, "mode": mode})
    )
    reference = str(model_ref or "").strip()
    if reference and (not Path(reference).is_absolute() or "://" in reference):
        raise ValueError("The quantization source must be a local model path.")

    source_id, quantize_id, verify_id = (
        f"load_model_{uuid.uuid4().hex[:12]}",
        f"quantize_mlx_{uuid.uuid4().hex[:12]}",
        f"mlx_smoke_test_{uuid.uuid4().hex[:12]}",
    )
    model_label = str(model_id or "local-model").strip() or "local-model"
    output_name = _safe_slug(f"{model_label}-mlx-{parsed['bits']}bit", "quantized-model")
    blocks = [
        {
            "id": source_id,
            "type_id": "load_model",
            "lane": "source",
            "order": 1,
            "definition_version": 4,
            "params": {
                "source_kind": "local",
                "ref": reference,
                "revision": "",
                "trust_remote_code": False,
                "dtype": "auto",
            },
            "param_origins": {"source_kind": {"kind": "user"}, "ref": {"kind": "user"}},
            "input_bindings": {},
        },
        {
            "id": quantize_id,
            "type_id": "quantize_mlx",
            "lane": "improve",
            "order": 2,
            "definition_version": 4,
            "params": {
                "preset_id": "custom",
                "bits": parsed["bits"],
                "group_size": parsed["group_size"],
                "mode": parsed["mode"],
                "output_name": output_name,
            },
            "param_origins": {key: {"kind": "user"} for key in ("bits", "group_size", "mode", "output_name")},
            "input_bindings": {},
        },
        {
            "id": verify_id,
            "type_id": "mlx_smoke_test",
            "lane": "verify",
            "order": 3,
            "definition_version": 4,
            "params": {
                "prompt": "Reply with one short sentence: Workshed quantization check passed.",
                "max_new_tokens": 24,
            },
            "param_origins": {},
            "input_bindings": {},
        },
    ]
    edges = [
        {
            "from": {"block_id": source_id, "port": "model", "type": "Model"},
            "to": {"block_id": quantize_id, "port": "model", "type": "Model"},
        },
        {
            "from": {"block_id": quantize_id, "port": "model", "type": "Model"},
            "to": {"block_id": verify_id, "port": "model", "type": "Model"},
        },
    ]
    title = f"Quantize {model_label} to {parsed['bits']}-bit MLX"
    return blocks, edges, title
