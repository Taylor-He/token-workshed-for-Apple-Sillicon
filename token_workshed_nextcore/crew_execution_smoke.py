# SPDX-License-Identifier: Apache-2.0
"""Opt-in CLI for the single fixed Workshed Crew → local Mirage smoke test."""

from __future__ import annotations

import argparse
import base64
import hashlib
import json
import os
import signal
import sys
import threading
import uuid
from collections.abc import Sequence
from dataclasses import asdict
from pathlib import Path

from .agent.crew_execution import (
    ALPINE_BASE_REQUIRED_CAPABILITIES,
    ALPINE_BASE_TASK_INPUT,
    ALPINE_BASE_TASK_KIND,
    ALPINE_BASE_TASK_OUTPUT_NAME,
    CrewExecutionRequest,
)
from .agent.crew_store import CrewStateStore
from .agent.mirage_execution_backend import configure_crew_execution


def main(argv: Sequence[str] | None = None) -> int:
    parser = argparse.ArgumentParser(
        prog="python -m token_workshed_nextcore.crew_execution_smoke",
        description="Run one explicitly opted-in guest_smoke_test through the Workshed Crew coordinator.",
    )
    modes = parser.add_mutually_exclusive_group(required=True)
    modes.add_argument(
        "--run-fixed-smoke",
        action="store_true",
        help="Required confirmation to start the fixed mirage-smoke guest task.",
    )
    modes.add_argument(
        "--run-bot-fixed-task",
        metavar="BOT_ID",
        help="Run the fixed Alpine workspace task only for a saved Bot explicitly set to local Mirage + Alpine Base.",
    )
    args = parser.parse_args(argv)

    bot = None
    if args.run_bot_fixed_task:
        data_dir = Path(
            os.environ.get(
                "TOKEN_WORKSHED_AGENT_DATA_DIR",
                Path.home()
                / "Library"
                / "Application Support"
                / "token-workshed-0.3.0",
            )
        ).expanduser()
        try:
            bot = CrewStateStore(data_dir).get_bot(args.run_bot_fixed_task)
        except (KeyError, OSError) as exc:
            parser.error(f"could not load the selected saved Bot: {exc}")
        profile = bot.get("environment_profile")
        if (
            bot.get("execution_location") != "local_mirage"
            or not isinstance(profile, dict)
            or profile.get("id") != "mirage.alpine-base"
            or profile.get("version") != 1
        ):
            parser.error(
                "the selected Bot must explicitly use local_mirage and mirage.alpine-base v1"
            )

    coordinator = configure_crew_execution()
    capability = coordinator.capability()
    if not capability.get("available"):
        print(
            json.dumps({"ok": False, "capability": capability}, ensure_ascii=False),
            file=sys.stderr,
        )
        coordinator.close()
        return 2

    cancellation = threading.Event()
    previous_handlers: dict[int, object] = {}

    def request_cancel(_signum: int, _frame: object) -> None:
        cancellation.set()

    for sig in (signal.SIGINT, signal.SIGTERM):
        previous_handlers[sig] = signal.signal(sig, request_cancel)
    try:
        request = CrewExecutionRequest(
            task_id=f"cli-smoke-{uuid.uuid4().hex}",
            task_kind=ALPINE_BASE_TASK_KIND if bot is not None else "guest_smoke_test",
            timeout_seconds=45.0,
        )
        outcome = coordinator.execute(request, cancellation_event=cancellation)
    finally:
        for sig, handler in previous_handlers.items():
            signal.signal(sig, handler)
        coordinator.close()

    accepted = outcome.state == "succeeded"
    if accepted and bot is not None:
        expected = ALPINE_BASE_TASK_INPUT
        artifact = next(
            (
                item
                for item in outcome.artifacts
                if item.name == ALPINE_BASE_TASK_OUTPUT_NAME
            ),
            None,
        )
        accepted = bool(
            outcome.guest is not None
            and outcome.guest.os == "linux"
            and outcome.guest.distribution == "Alpine Linux"
            and outcome.guest.distribution_version == "3.24.4"
            and outcome.guest.image_version == "alpine-3.24.4-aarch64-base"
            and outcome.guest.architecture == "aarch64"
            and outcome.guest.profile == "base"
            and ALPINE_BASE_REQUIRED_CAPABILITIES.issubset(outcome.guest.capabilities)
            and artifact is not None
            and artifact.size_bytes == len(expected)
            and artifact.sha256 == hashlib.sha256(expected).hexdigest()
            and artifact.data_base64 == base64.b64encode(expected).decode("ascii")
        )
        if not accepted:
            outcome = type(outcome)(
                task_id=outcome.task_id,
                backend_id=outcome.backend_id,
                backend_job_id=outcome.backend_job_id,
                state="failed",
                exit_code=outcome.exit_code,
                logs=outcome.logs,
                artifacts=outcome.artifacts,
                guest=outcome.guest,
                error="Alpine Bot acceptance did not match the pinned guest and fixed output artifact.",
            )
    print(
        json.dumps(
            {
                "ok": accepted,
                "bot_id": bot["id"] if bot else None,
                "item": asdict(outcome),
            },
            ensure_ascii=False,
        )
    )
    if accepted:
        return 0
    if outcome.state == "timed_out":
        return 124
    if outcome.state == "cancelled":
        return 130
    return 1


if __name__ == "__main__":
    raise SystemExit(main())
