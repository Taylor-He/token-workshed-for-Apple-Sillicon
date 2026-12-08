import pytest

from token_workshed_nextcore.workflow_draft import parse_model_draft, validate_draft


def draft(steps):
    return {"version": 1, "title": "  Summary and translation  ", "steps": steps}


def test_text_operations_preserve_order_and_use_canonical_fields():
    assert parse_model_draft('{"version":1,"title":" Summary ","steps":[{"kind":"summarize","limit":3},{"kind":"translate","language":"en"}]}') == {
        "version": 1, "title": "Summary",
        "steps": [{"kind": "summarize", "limit": 3}, {"kind": "translate", "language": "en"}],
    }


@pytest.mark.parametrize("step", [
    {"kind": "shell", "command": "ignored"},
    {"kind": "summarize", "limit": True},
    {"kind": "summarize", "limit": 9},
    {"kind": "translate", "language": ["en"]},
    {"kind": "translate", "language": "en", "input_step": 1},
    {"kind": "extract_key_points", "limit": 1, "url": "https://example.com"},
])
def test_rejects_invalid_or_action_capable_steps(step):
    with pytest.raises(ValueError):
        validate_draft(draft([step]))


def test_rejects_extra_fields_or_unbounded_work():
    with pytest.raises(ValueError):
        validate_draft({**draft([{"kind": "translate", "language": "en"}]), "run": True})
    with pytest.raises(ValueError):
        validate_draft(draft([{"kind": "translate", "language": "en"}] * 7))


def test_rejects_duplicate_fields():
    with pytest.raises(ValueError):
        parse_model_draft('{"version":1,"version":1,"title":"Test","steps":[]}')
