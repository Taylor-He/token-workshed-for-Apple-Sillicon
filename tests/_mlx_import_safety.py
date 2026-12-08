# SPDX-License-Identifier: Apache-2.0
"""Probe optional MLX imports out of process so native aborts cannot kill pytest."""

from __future__ import annotations

import os
import signal
import subprocess
import sys
import tempfile
from functools import lru_cache


@lru_cache(maxsize=8)
def probe_mlx_import(module: str = "mlx.core") -> tuple[bool, str]:
    """Return whether a module imports safely in a child with networking disabled."""
    child_code = f"""
try:
    import resource
except ImportError:
    pass
else:
    resource.setrlimit(resource.RLIMIT_CORE, (0, 0))
import {module}
"""
    environment = dict(os.environ)
    environment.update(
        {
            "HF_HUB_OFFLINE": "1",
            "HF_HUB_DISABLE_TELEMETRY": "1",
            "TRANSFORMERS_OFFLINE": "1",
            "PYTHONDONTWRITEBYTECODE": "1",
        }
    )
    with tempfile.TemporaryDirectory(prefix="workshed-mlx-probe-") as working_directory:
        try:
            result = subprocess.run(
                [sys.executable, "-c", child_code],
                cwd=working_directory,
                env=environment,
                stdout=subprocess.PIPE,
                stderr=subprocess.PIPE,
                text=True,
                timeout=30,
                check=False,
            )
        except subprocess.TimeoutExpired:
            return False, f"isolated import of {module} timed out after 30 seconds"

    if result.returncode == 0:
        return True, ""
    if result.returncode < 0:
        number = -result.returncode
        try:
            signal_name = signal.Signals(number).name
        except ValueError:
            signal_name = f"signal {number}"
        detail = f"isolated import of {module} terminated by {signal_name}"
    else:
        detail = f"isolated import of {module} exited {result.returncode}"
    stderr = (result.stderr or "").strip().splitlines()
    if stderr:
        detail += f": {stderr[-1][:240]}"
    return False, detail
