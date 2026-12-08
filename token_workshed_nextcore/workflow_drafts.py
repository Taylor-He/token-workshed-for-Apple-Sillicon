# SPDX-License-Identifier: Apache-2.0
"""Atomic local persistence for validated, text-only workflow drafts."""

from __future__ import annotations

import json
import os
import re
import tempfile
import threading
import uuid
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

from .workflow_draft import validate_draft


_STORE_VERSION = 1
_DRAFT_ID = re.compile(r"^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$")


class WorkflowDraftStore:
    """Store only canonical workflow draft records; this class never executes them."""

    def __init__(self, path: str | Path) -> None:
        self.path = Path(path).expanduser().resolve()
        self._lock = threading.RLock()

    def list(self) -> list[dict[str, Any]]:
        with self._lock:
            items = self._read_items()
        return sorted(items, key=lambda item: (item["updated_at"], item["id"]), reverse=True)

    def get(self, draft_id: str) -> dict[str, Any]:
        self._validate_id(draft_id)
        with self._lock:
            for item in self._read_items():
                if item["id"] == draft_id:
                    return item
        raise KeyError("Workflow draft not found.")

    def save(self, draft: object, draft_id: str | None = None) -> dict[str, Any]:
        canonical = validate_draft(draft)
        if draft_id is not None:
            self._validate_id(draft_id)
        now = datetime.now(timezone.utc).isoformat(timespec="seconds")
        with self._lock:
            items = self._read_items()
            if draft_id is None:
                if len(items) >= 200:
                    raise ValueError("The local workflow draft limit (200) has been reached.")
                item = {
                    "id": str(uuid.uuid4()),
                    "created_at": now,
                    "updated_at": now,
                    "draft": canonical,
                }
                items.append(item)
            else:
                position = next((i for i, item in enumerate(items) if item["id"] == draft_id), None)
                if position is None:
                    raise KeyError("Workflow draft not found.")
                item = dict(items[position])
                item["updated_at"] = now
                item["draft"] = canonical
                items[position] = item
            self._write_items(items)
        return dict(item)

    @staticmethod
    def _validate_id(draft_id: str) -> None:
        if not isinstance(draft_id, str) or not _DRAFT_ID.fullmatch(draft_id):
            raise KeyError("Workflow draft not found.")

    def _read_items(self) -> list[dict[str, Any]]:
        try:
            payload = json.loads(self.path.read_text(encoding="utf-8"))
        except FileNotFoundError:
            return []
        except (OSError, UnicodeError, json.JSONDecodeError) as exc:
            raise ValueError("The saved workflow draft file could not be read.") from exc
        if (
            not isinstance(payload, dict)
            or set(payload) != {"version", "items"}
            or payload.get("version") != _STORE_VERSION
            or not isinstance(payload.get("items"), list)
        ):
            raise ValueError("The saved workflow draft file has an unsupported format.")
        items: list[dict[str, Any]] = []
        seen: set[str] = set()
        for item in payload["items"]:
            if not isinstance(item, dict) or set(item) != {"id", "created_at", "updated_at", "draft"}:
                raise ValueError("The saved workflow draft file contains an invalid record.")
            draft_id = item["id"]
            self._validate_id(draft_id)
            if draft_id in seen:
                raise ValueError("The saved workflow draft file contains duplicate IDs.")
            seen.add(draft_id)
            if not isinstance(item["created_at"], str) or not isinstance(item["updated_at"], str):
                raise ValueError("The saved workflow draft file contains invalid timestamps.")
            items.append({
                "id": draft_id,
                "created_at": item["created_at"],
                "updated_at": item["updated_at"],
                "draft": validate_draft(item["draft"]),
            })
        if len(items) > 200:
            raise ValueError("The saved workflow draft file exceeds the supported limit.")
        return items

    def _write_items(self, items: list[dict[str, Any]]) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        descriptor, temporary_path = tempfile.mkstemp(
            prefix=f".{self.path.name}.", suffix=".tmp", dir=self.path.parent
        )
        try:
            with os.fdopen(descriptor, "w", encoding="utf-8") as stream:
                json.dump(
                    {"version": _STORE_VERSION, "items": items},
                    stream,
                    ensure_ascii=False,
                    separators=(",", ":"),
                )
                stream.flush()
                os.fsync(stream.fileno())
            os.chmod(temporary_path, 0o600)
            os.replace(temporary_path, self.path)
        except Exception:
            try:
                os.unlink(temporary_path)
            except OSError:
                pass
            raise
