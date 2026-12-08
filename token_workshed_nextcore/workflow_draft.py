# SPDX-License-Identifier: Apache-2.0
"""Pure validation for an ordered, text-only model workflow draft."""

import json

SCHEMA_VERSION = 1
MAX_STEPS = 6
_LANGUAGES = frozenset({"en", "zh-Hans", "zh-Hant", "fr", "de", "ja", "es", "ko"})


def validate_draft(value: object) -> dict:
    """Return canonical data only; no execution, I/O or user state changes."""
    if not isinstance(value, dict) or set(value) != {"version", "title", "steps"}:
        raise ValueError("Expected only version, title, and steps.")
    if type(value["version"]) is not int or value["version"] != SCHEMA_VERSION:
        raise ValueError("Unsupported workflow draft version.")
    title = value["title"]
    if not isinstance(title, str) or not 1 <= len(title.strip()) <= 80:
        raise ValueError("Workflow title must be between 1 and 80 characters.")
    raw_steps = value["steps"]
    if not isinstance(raw_steps, list) or not 1 <= len(raw_steps) <= MAX_STEPS:
        raise ValueError("A workflow draft needs between 1 and 6 steps.")
    steps = []
    for position, step in enumerate(raw_steps, start=1):
        if not isinstance(step, dict):
            raise ValueError(f"Step {position} must be an object.")
        kind = step.get("kind")
        if kind in ("summarize", "extract_key_points"):
            limit = step.get("limit")
            if set(step) != {"kind", "limit"} or type(limit) is not int or not 1 <= limit <= 8:
                raise ValueError(f"Step {position} needs a limit from 1 to 8.")
            steps.append({"kind": kind, "limit": limit})
        elif kind == "translate":
            language = step.get("language")
            if set(step) != {"kind", "language"} or not isinstance(language, str) or language not in _LANGUAGES:
                raise ValueError(f"Step {position} needs a supported language code.")
            steps.append({"kind": kind, "language": language})
        else:
            raise ValueError(f"Step {position} is not a supported text operation.")
    return {"version": SCHEMA_VERSION, "title": title.strip(), "steps": steps}


def _unique_object(pairs: list[tuple[str, object]]) -> dict:
    out = {}
    for key, value in pairs:
        if key in out:
            raise ValueError("Duplicate field in workflow draft.")
        out[key] = value
    return out


def parse_model_draft(text: str) -> dict:
    """Parse a bounded JSON object from a model, accepting one JSON code fence."""
    if not isinstance(text, str) or len(text) > 8192:
        raise ValueError("Workflow draft is too large.")
    value = text.strip()
    if value.startswith("```json\n") and value.endswith("\n```"):
        value = value[len("```json\n"):-len("\n```")]
    try:
        parsed = json.loads(value, object_pairs_hook=_unique_object)
    except (json.JSONDecodeError, RecursionError) as exc:
        raise ValueError("Model did not return a valid workflow draft.") from exc
    return validate_draft(parsed)
