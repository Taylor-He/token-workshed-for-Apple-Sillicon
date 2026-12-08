# SPDX-License-Identifier: Apache-2.0
"""Private persistence for Workshed Crew Bots, versions, and isolated tasks."""

from __future__ import annotations

import json
import re
import sqlite3
import threading
import time
import uuid
from collections.abc import Iterator
from contextlib import contextmanager
from pathlib import Path
from typing import Any

from .crew_environments import (
    normalize_bot_environment_settings,
    normalize_bot_execution_config,
)
from .store import contains_secret

_LOCAL_AGENT_ID = "local:workshed-agent"
_MAX_TEXT = 32_000
_MAX_TASKS = 100
_ID_RE = re.compile(r"^[A-Za-z0-9][A-Za-z0-9:._-]{0,127}$")


def _json_list(value: Any, *, limit: int = 64) -> list[Any]:
    return value[:limit] if isinstance(value, list) else []


def _bot_from_row(row: sqlite3.Row) -> dict[str, Any]:
    keys = set(row.keys())
    instance_id = str(row["managed_instance_id"] or "") if "managed_instance_id" in keys else ""
    instance_state = str(row["managed_instance_state"] or "not_created") if "managed_instance_state" in keys else "not_created"
    instance_error = str(row["managed_instance_error"] or "") if "managed_instance_error" in keys else ""
    operation_id = str(row["managed_operation_id"] or "") if "managed_operation_id" in keys else ""
    return {
        "id": row["id"],
        "name": row["name"],
        "description": row["description"],
        "instructions": row["instructions"],
        "starters": json.loads(row["starters_json"]),
        "knowledge_files": json.loads(row["knowledge_files_json"]),
        "tool_scopes": json.loads(row["tool_scopes_json"]),
        "members": json.loads(row["members_json"]),
        "coordinator_agent_id": row["coordinator_agent_id"],
        "execution_location": row["execution_location"],
        "environment_profile": json.loads(row["environment_profile_json"]),
        "environment_settings": json.loads(row["environment_settings_json"])
        if "environment_settings_json" in keys
        else None,
        "managed_instance": {
            "instance_id": instance_id or None,
            "state": instance_state,
            "error": instance_error or None,
            "operation_id": operation_id or None,
        },
        "revision": row["revision"],
        "created_at": row["created_at"],
        "updated_at": row["updated_at"],
    }

class CrewStateStore:
    """SQLite state kept alongside the local Workshed-Agent data."""

    def __init__(self, app_data_dir: Path):
        self.root = Path(app_data_dir).expanduser() / "agent"
        self.root.mkdir(parents=True, exist_ok=True)
        try:
            self.root.chmod(0o700)
        except OSError:
            pass
        self.path = self.root / "crew-state.sqlite3"
        self._schema_lock = threading.Lock()
        self._ensure_schema()
        try:
            self.path.chmod(0o600)
        except OSError:
            pass

    @contextmanager
    def _connect(self) -> Iterator[sqlite3.Connection]:
        db = sqlite3.connect(self.path, timeout=8.0)
        db.row_factory = sqlite3.Row
        db.execute("PRAGMA busy_timeout=8000")
        db.execute("PRAGMA foreign_keys=ON")
        try:
            yield db
            db.commit()
        except Exception:
            db.rollback()
            raise
        finally:
            db.close()

    def _ensure_schema(self) -> None:
        with self._schema_lock, self._connect() as db:
            db.execute("PRAGMA journal_mode=WAL")
            db.executescript(
                """
                CREATE TABLE IF NOT EXISTS crew_bots (
                    id TEXT PRIMARY KEY,
                    name TEXT NOT NULL,
                    description TEXT NOT NULL DEFAULT '',
                    instructions TEXT NOT NULL,
                    starters_json TEXT NOT NULL DEFAULT '[]',
                    knowledge_files_json TEXT NOT NULL DEFAULT '[]',
                    tool_scopes_json TEXT NOT NULL DEFAULT '[]',
                    members_json TEXT NOT NULL DEFAULT '[]',
                    coordinator_agent_id TEXT NOT NULL,
                    execution_location TEXT NOT NULL DEFAULT 'legacy_inference',
                    environment_profile_json TEXT NOT NULL DEFAULT 'null',
                    environment_settings_json TEXT NOT NULL DEFAULT 'null',
                    managed_instance_id TEXT NOT NULL DEFAULT '',
                    managed_instance_state TEXT NOT NULL DEFAULT 'not_created',
                    managed_instance_error TEXT NOT NULL DEFAULT '',
                    managed_operation_id TEXT NOT NULL DEFAULT '',
                    revision INTEGER NOT NULL DEFAULT 1,
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL
                );
                CREATE TABLE IF NOT EXISTS crew_bot_revisions (
                    bot_id TEXT NOT NULL,
                    revision INTEGER NOT NULL,
                    snapshot_json TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    PRIMARY KEY(bot_id, revision),
                    FOREIGN KEY(bot_id) REFERENCES crew_bots(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS crew_tasks (
                    id TEXT PRIMARY KEY,
                    bot_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    prompt TEXT NOT NULL,
                    materials_json TEXT NOT NULL DEFAULT '[]',
                    state TEXT NOT NULL DEFAULT 'queued',
                    result TEXT NOT NULL DEFAULT '',
                    error TEXT NOT NULL DEFAULT '',
                    member_status_json TEXT NOT NULL DEFAULT '{}',
                    execution_mode TEXT NOT NULL DEFAULT 'team',
                    assigned_agent_id TEXT NOT NULL DEFAULT '',
                    conversation_id TEXT NOT NULL DEFAULT '',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    FOREIGN KEY(bot_id) REFERENCES crew_bots(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS crew_task_messages (
                    task_id TEXT NOT NULL,
                    message_index INTEGER NOT NULL,
                    role TEXT NOT NULL,
                    content TEXT NOT NULL,
                    created_at REAL NOT NULL,
                    PRIMARY KEY(task_id, message_index),
                    FOREIGN KEY(task_id) REFERENCES crew_tasks(id) ON DELETE CASCADE
                );
                CREATE TABLE IF NOT EXISTS crew_routines (
                    id TEXT PRIMARY KEY,
                    bot_id TEXT NOT NULL,
                    title TEXT NOT NULL,
                    schedule TEXT NOT NULL,
                    timezone TEXT NOT NULL DEFAULT 'UTC',
                    selected_knowledge_json TEXT NOT NULL DEFAULT '[]',
                    enabled INTEGER NOT NULL DEFAULT 0,
                    deployment_state TEXT NOT NULL DEFAULT 'not_deployed',
                    remote_manifest_id TEXT NOT NULL DEFAULT '',
                    created_at REAL NOT NULL,
                    updated_at REAL NOT NULL,
                    FOREIGN KEY(bot_id) REFERENCES crew_bots(id) ON DELETE CASCADE
                );
                """
            )
            columns = {row["name"] for row in db.execute("PRAGMA table_info(crew_bots)")}
            if "execution_location" not in columns:
                db.execute(
                    "ALTER TABLE crew_bots ADD COLUMN execution_location TEXT NOT NULL DEFAULT 'legacy_inference'"
                )
            if "environment_profile_json" not in columns:
                db.execute(
                    "ALTER TABLE crew_bots ADD COLUMN environment_profile_json TEXT NOT NULL DEFAULT 'null'"
                )
            if "environment_settings_json" not in columns:
                db.execute(
                    "ALTER TABLE crew_bots ADD COLUMN environment_settings_json TEXT NOT NULL DEFAULT 'null'"
                )
            for column, definition in (
                ("managed_instance_id", "TEXT NOT NULL DEFAULT ''"),
                ("managed_instance_state", "TEXT NOT NULL DEFAULT 'not_created'"),
                ("managed_instance_error", "TEXT NOT NULL DEFAULT ''"),
                ("managed_operation_id", "TEXT NOT NULL DEFAULT ''"),
            ):
                if column not in columns:
                    db.execute(f"ALTER TABLE crew_bots ADD COLUMN {column} {definition}")
            task_columns = {row["name"] for row in db.execute("PRAGMA table_info(crew_tasks)")}
            for column, definition in (
                ("execution_mode", "TEXT NOT NULL DEFAULT 'team'"),
                ("assigned_agent_id", "TEXT NOT NULL DEFAULT ''"),
                ("conversation_id", "TEXT NOT NULL DEFAULT ''"),
            ):
                if column not in task_columns:
                    db.execute(f"ALTER TABLE crew_tasks ADD COLUMN {column} {definition}")

    @staticmethod
    def local_agent() -> dict[str, Any]:
        return {
            "id": _LOCAL_AGENT_ID,
            "name": "Workshed-Agent",
            "kind": "local",
            "status": "ready",
            "capabilities": ["inference"],
        }

    @staticmethod
    def _normalize_profile(
        data: dict[str, Any], previous: dict[str, Any] | None = None
    ) -> dict[str, Any]:
        name = str(data.get("name") or "").strip()[:100]
        description = str(data.get("description") or "").strip()[:500]
        instructions = str(data.get("instructions") or "").strip()[:_MAX_TEXT]
        if not name:
            raise ValueError("A Bot needs a name.")
        if not instructions:
            raise ValueError("Add instructions before saving this Bot.")
        starters = [str(item).strip()[:300] for item in _json_list(data.get("starters"), limit=8)]
        starters = [item for item in starters if item]
        knowledge = [str(item).strip()[:2048] for item in _json_list(data.get("knowledge_files"), limit=32)]
        knowledge = [item for item in knowledge if item]
        tools = sorted({str(item).strip()[:80] for item in _json_list(data.get("tool_scopes"), limit=32) if str(item).strip()})
        members: list[dict[str, Any]] = []
        seen: set[str] = set()
        for item in _json_list(data.get("members"), limit=24):
            if not isinstance(item, dict):
                continue
            agent_id = str(item.get("agent_id") or "").strip()
            if not _ID_RE.fullmatch(agent_id) or agent_id in seen:
                continue
            seen.add(agent_id)
            members.append({"agent_id": agent_id, "required": bool(item.get("required", True))})
        if not members:
            members = [{"agent_id": _LOCAL_AGENT_ID, "required": True}]
        coordinator = str(data.get("coordinator_agent_id") or members[0]["agent_id"]).strip()
        if coordinator not in {item["agent_id"] for item in members}:
            raise ValueError("The coordinator must be one of this Bot's members.")
        execution_location, environment_profile = normalize_bot_execution_config(
            data, previous
        )
        environment_settings = normalize_bot_environment_settings(
            data.get("environment_settings"), previous, execution_location
        )
        if previous is not None:
            managed_instance = previous.get("managed_instance") or {}
            managed_id = managed_instance.get("instance_id")
            managed_state = managed_instance.get("state")
            if managed_id and managed_state not in {"deleted", "cancelled", "not_created"}:
                previous_settings = previous.get("environment_settings")
                if (
                    previous.get("execution_location") != execution_location
                    or previous.get("environment_profile") != environment_profile
                    or previous_settings != environment_settings
                ):
                    raise ValueError(
                        "Delete this Bot's managed VM before changing its execution location, profile, resources, or permissions."
                    )
        return {
            "name": name,
            "description": description,
            "instructions": instructions,
            "starters": starters,
            "knowledge_files": knowledge,
            "tool_scopes": tools,
            "members": members,
            "coordinator_agent_id": coordinator,
            "execution_location": execution_location,
            "environment_profile": environment_profile,
            "environment_settings": environment_settings,
        }

    def list_bots(self) -> list[dict[str, Any]]:
        with self._connect() as db:
            rows = db.execute("SELECT * FROM crew_bots ORDER BY updated_at DESC").fetchall()
        return [_bot_from_row(row) for row in rows]

    def get_bot(self, bot_id: str) -> dict[str, Any]:
        with self._connect() as db:
            row = db.execute("SELECT * FROM crew_bots WHERE id=?", (str(bot_id),)).fetchone()
        if row is None:
            raise KeyError("Bot not found.")
        return _bot_from_row(row)

    def save_bot(self, data: dict[str, Any], bot_id: str | None = None) -> dict[str, Any]:
        bot_id = str(bot_id or data.get("id") or uuid.uuid4().hex).strip()
        if not _ID_RE.fullmatch(bot_id):
            raise ValueError("Bot ID is invalid.")
        with self._connect() as db:
            previous_row = db.execute("SELECT * FROM crew_bots WHERE id=?", (bot_id,)).fetchone()
        previous = _bot_from_row(previous_row) if previous_row is not None else None
        profile = self._normalize_profile(data, previous)
        now = time.time()
        with self._connect() as db:
            previous = db.execute("SELECT revision,created_at FROM crew_bots WHERE id=?", (bot_id,)).fetchone()
            revision = int(previous["revision"]) + 1 if previous else 1
            created_at = float(previous["created_at"]) if previous else now
            db.execute(
                "INSERT INTO crew_bots(id,name,description,instructions,starters_json,knowledge_files_json,tool_scopes_json,members_json,coordinator_agent_id,execution_location,environment_profile_json,environment_settings_json,revision,created_at,updated_at) "
                "VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?) ON CONFLICT(id) DO UPDATE SET "
                "name=excluded.name,description=excluded.description,instructions=excluded.instructions,starters_json=excluded.starters_json,knowledge_files_json=excluded.knowledge_files_json,tool_scopes_json=excluded.tool_scopes_json,members_json=excluded.members_json,coordinator_agent_id=excluded.coordinator_agent_id,execution_location=excluded.execution_location,environment_profile_json=excluded.environment_profile_json,environment_settings_json=excluded.environment_settings_json,revision=excluded.revision,updated_at=excluded.updated_at",
                (
                    bot_id, profile["name"], profile["description"], profile["instructions"],
                    json.dumps(profile["starters"], ensure_ascii=False),
                    json.dumps(profile["knowledge_files"], ensure_ascii=False),
                    json.dumps(profile["tool_scopes"], ensure_ascii=False),
                    json.dumps(profile["members"], ensure_ascii=False),
                    profile["coordinator_agent_id"],
                    profile["execution_location"],
                    json.dumps(profile["environment_profile"], ensure_ascii=False),
                    json.dumps(profile["environment_settings"], ensure_ascii=False),
                    revision, created_at, now,
                ),
            )
            snapshot = {"id": bot_id, **profile, "revision": revision, "created_at": created_at, "updated_at": now}
            db.execute(
                "INSERT INTO crew_bot_revisions(bot_id,revision,snapshot_json,created_at) VALUES(?,?,?,?)",
                (bot_id, revision, json.dumps(snapshot, ensure_ascii=False), now),
            )
        return self.get_bot(bot_id)

    def set_managed_instance(
        self,
        bot_id: str,
        *,
        instance_id: str | None,
        state: str,
        error: str | None = None,
        operation_id: str | None = None,
    ) -> dict[str, Any]:
        allowed_states = {
            "not_created",
            "provisioning",
            "prepared",
            "creating",
            "ready",
            "failed",
            "unknown",
            "cancelling",
            "cancelled",
            "stopped",
            "crashed",
            "deleting",
            "delete_failed",
            "deleted",
        }
        if state not in allowed_states:
            raise ValueError("Managed instance state is invalid.")
        with self._connect() as db:
            result = db.execute(
                "UPDATE crew_bots SET managed_instance_id=?,managed_instance_state=?,managed_instance_error=?,managed_operation_id=?,updated_at=? WHERE id=?",
                (
                    str(instance_id or ""),
                    state,
                    str(error or "")[:1000],
                    str(operation_id or "")[:128],
                    time.time(),
                    str(bot_id),
                ),
            )
        if result.rowcount == 0:
            raise KeyError("Bot not found.")
        return self.get_bot(bot_id)

    def delete_bot(self, bot_id: str) -> None:
        with self._connect() as db:
            row = db.execute(
                "SELECT managed_instance_id,managed_instance_state FROM crew_bots WHERE id=?",
                (str(bot_id),),
            ).fetchone()
            if row is None:
                raise KeyError("Bot not found.")
            if row["managed_instance_id"] and row["managed_instance_state"] != "deleted":
                raise ValueError("Delete and verify this Bot's managed VM before deleting the Bot profile.")
            result = db.execute("DELETE FROM crew_bots WHERE id=?", (str(bot_id),))
        if result.rowcount == 0:
            raise KeyError("Bot not found.")

    def bot_revisions(self, bot_id: str) -> list[dict[str, Any]]:
        with self._connect() as db:
            rows = db.execute(
                "SELECT revision,snapshot_json,created_at FROM crew_bot_revisions WHERE bot_id=? ORDER BY revision DESC LIMIT 100",
                (str(bot_id),),
            ).fetchall()
        return [
            {"revision": row["revision"], "created_at": row["created_at"], "snapshot": json.loads(row["snapshot_json"])}
            for row in rows
        ]

    def bot_version_summaries(self, bot_id: str) -> list[dict[str, Any]]:
        with self._connect() as db:
            rows = db.execute(
                "SELECT revision,created_at FROM crew_bot_revisions WHERE bot_id=? ORDER BY revision DESC LIMIT 100",
                (str(bot_id),),
            ).fetchall()
        return [{"revision": row["revision"], "created_at": row["created_at"]} for row in rows]

    def create_task(
        self,
        bot_id: str,
        title: str,
        prompt: str,
        materials: list[dict[str, Any]],
        *,
        execution_mode: str = "team",
        assigned_agent_id: str = "",
        conversation_id: str = "",
    ) -> dict[str, Any]:
        bot = self.get_bot(bot_id)
        title = str(title or "").strip()[:160] or f"{bot['name']} task"
        prompt = str(prompt or "").strip()[:_MAX_TEXT]
        if not prompt:
            raise ValueError("Enter a task before starting a new Crew task.")
        execution_mode = str(execution_mode or "team").strip()
        if execution_mode not in {"team", "single_agent_handoff"}:
            raise ValueError("Unsupported Crew task execution mode.")
        assigned_agent_id = str(assigned_agent_id or "").strip()
        conversation_id = str(conversation_id or "").strip()[:128]
        if execution_mode == "single_agent_handoff":
            allowed_agent_ids = {item["agent_id"] for item in bot["members"]}
            if assigned_agent_id not in allowed_agent_ids:
                raise ValueError("The selected handoff Agent is not configured for this Bot.")
            if not conversation_id:
                raise ValueError("A handoff must be attached to its Bot conversation.")
        safe_materials: list[dict[str, str]] = []
        total = 0
        for item in materials[:32]:
            if not isinstance(item, dict):
                continue
            label = str(item.get("label") or "Selected material").strip()[:160]
            content = str(item.get("content") or "")[:_MAX_TEXT]
            total += len(content.encode("utf-8"))
            if total > 2 * 1024 * 1024:
                raise ValueError("Selected task materials exceed the 2 MiB limit.")
            if contains_secret(content):
                raise ValueError(f"Selected material '{label}' appears to contain a credential.")
            safe_materials.append({"label": label, "content": content})
        task_id = uuid.uuid4().hex
        now = time.time()
        members = {item["agent_id"]: ("ready" if item["agent_id"] == _LOCAL_AGENT_ID else "offline") for item in bot["members"]}
        with self._connect() as db:
            db.execute(
                "INSERT INTO crew_tasks(id,bot_id,title,prompt,materials_json,state,member_status_json,execution_mode,assigned_agent_id,conversation_id,created_at,updated_at) VALUES(?,?,?,?,?,'queued',?,?,?,?,?,?)",
                (task_id, bot_id, title, prompt, json.dumps(safe_materials, ensure_ascii=False), json.dumps(members), execution_mode, assigned_agent_id, conversation_id, now, now),
            )
            db.execute(
                "INSERT INTO crew_task_messages(task_id,message_index,role,content,created_at) VALUES(?,0,'user',?,?)",
                (task_id, prompt, now),
            )
        return self.get_task(task_id)

    def append_task_user_message(
        self, task_id: str, prompt: str, materials: list[dict[str, Any]]
    ) -> dict[str, Any]:
        prompt = str(prompt or "").strip()[:_MAX_TEXT]
        if not prompt:
            raise ValueError("Enter a message before continuing this Crew task.")
        task = self.get_task(task_id)
        if task["state"] == "running":
            raise ValueError("This Crew task is already running.")
        safe_materials: list[dict[str, str]] = []
        existing = list(task["materials"])
        total = sum(len(str(item.get("content") or "").encode("utf-8")) for item in existing)
        for item in materials[:32]:
            if not isinstance(item, dict):
                continue
            label = str(item.get("label") or "Selected material").strip()[:160]
            content = str(item.get("content") or "")[:_MAX_TEXT]
            total += len(content.encode("utf-8"))
            if total > 2 * 1024 * 1024:
                raise ValueError("Selected task materials exceed the 2 MiB limit.")
            if contains_secret(content):
                raise ValueError(f"Selected material '{label}' appears to contain a credential.")
            safe_materials.append({"label": label, "content": content})
        now = time.time()
        merged_materials = existing + safe_materials
        with self._connect() as db:
            updated = db.execute(
                "UPDATE crew_tasks SET state='queued',result='',error='',materials_json=?,updated_at=? WHERE id=? AND state!='running'",
                (json.dumps(merged_materials, ensure_ascii=False), now, str(task_id)),
            )
            if updated.rowcount != 1:
                raise ValueError("This Crew task is already running or no longer exists.")
            row = db.execute(
                "SELECT COALESCE(MAX(message_index),-1)+1 AS next_index FROM crew_task_messages WHERE task_id=?",
                (str(task_id),),
            ).fetchone()
            db.execute(
                "INSERT INTO crew_task_messages(task_id,message_index,role,content,created_at) VALUES(?,?, 'user', ?,?)",
                (str(task_id), int(row["next_index"]), prompt, now),
            )
        return self.get_task(task_id)

    def get_task(self, task_id: str) -> dict[str, Any]:
        with self._connect() as db:
            row = db.execute("SELECT * FROM crew_tasks WHERE id=?", (str(task_id),)).fetchone()
            if row is None:
                raise KeyError("Crew task not found.")
            messages = db.execute(
                "SELECT role,content,created_at FROM crew_task_messages WHERE task_id=? ORDER BY message_index",
                (str(task_id),),
            ).fetchall()
        return {
            "id": row["id"], "bot_id": row["bot_id"], "title": row["title"],
            "prompt": row["prompt"], "materials": json.loads(row["materials_json"]),
            "state": row["state"], "result": row["result"], "error": row["error"],
            "member_status": json.loads(row["member_status_json"]),
            "execution_mode": str(row["execution_mode"] or "team"),
            "assigned_agent_id": str(row["assigned_agent_id"] or "") or None,
            "conversation_id": str(row["conversation_id"] or "") or None,
            "messages": [dict(item) for item in messages],
            "created_at": row["created_at"], "updated_at": row["updated_at"],
        }

    def list_tasks(self, limit: int = _MAX_TASKS) -> list[dict[str, Any]]:
        with self._connect() as db:
            ids = db.execute("SELECT id FROM crew_tasks ORDER BY updated_at DESC LIMIT ?", (max(1, min(int(limit), _MAX_TASKS)),)).fetchall()
        return [self.get_task(row["id"]) for row in ids]

    def set_task_state(self, task_id: str, state: str, *, result: str = "", error: str = "", member_status: dict[str, str] | None = None) -> dict[str, Any]:
        if state not in {"queued", "running", "completed", "failed", "blocked", "cancelled"}:
            raise ValueError("Unsupported Crew task state.")
        now = time.time()
        with self._connect() as db:
            row = db.execute("SELECT id FROM crew_tasks WHERE id=?", (str(task_id),)).fetchone()
            if row is None:
                raise KeyError("Crew task not found.")
            db.execute(
                "UPDATE crew_tasks SET state=?,result=?,error=?,member_status_json=COALESCE(?,member_status_json),updated_at=? WHERE id=?",
                (state, str(result or "")[:_MAX_TEXT], str(error or "")[:2000], json.dumps(member_status) if member_status is not None else None, now, str(task_id)),
            )
            if state in {"completed", "failed", "blocked", "cancelled"}:
                content = str(result or error or state)[:_MAX_TEXT]
                index = db.execute("SELECT COALESCE(MAX(message_index),-1)+1 FROM crew_task_messages WHERE task_id=?", (str(task_id),)).fetchone()[0]
                db.execute(
                    "INSERT INTO crew_task_messages(task_id,message_index,role,content,created_at) VALUES(?,?,?,?,?)",
                    (str(task_id), index, "assistant", content, now),
                )
        return self.get_task(task_id)

    def begin_task(self, task_id: str, member_status: dict[str, str]) -> bool:
        with self._connect() as db:
            cursor = db.execute(
                "UPDATE crew_tasks SET state='running',member_status_json=?,updated_at=? WHERE id=? AND state='queued'",
                (json.dumps(member_status), time.time(), str(task_id)),
            )
        return cursor.rowcount == 1

    def dashboard(self) -> dict[str, Any]:
        with self._connect() as db:
            routines = db.execute("SELECT id,bot_id,title,schedule,timezone,enabled,deployment_state,updated_at FROM crew_routines ORDER BY updated_at DESC LIMIT 100").fetchall()
        bots = self.list_bots()
        return {
            "ok": True,
            "agents": [self.local_agent()],
            "bots": bots,
            "versions": {bot["id"]: self.bot_version_summaries(bot["id"]) for bot in bots},
            "tasks": self.list_tasks(),
            "routines": [dict(item) for item in routines],
            "routine_capability": {"available": False, "reason": "Routines run on a paired RoboServer Crew. No remote Crew peer is paired yet."},
            "execution_capability": {"mode": "local_inference_only", "tools_enabled": False, "note": "Crew profile tool scopes are stored for review; task execution remains inference-only until explicit per-action approvals are connected."},
        }
