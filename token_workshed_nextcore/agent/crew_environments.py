# SPDX-License-Identifier: Apache-2.0
"""Versioned Crew execution locations and environment profile records.

These records describe intended tool execution placement. They do not enable a
runner. Only the legacy inference route is currently available to Bot chats.
"""

from __future__ import annotations

from copy import deepcopy
from typing import Any

LEGACY_EXECUTION_LOCATION = "legacy_inference"

_LOCATION_CATALOG: tuple[dict[str, Any], ...] = (
    {
        "id": LEGACY_EXECUTION_LOCATION,
        "label": "Current inference behavior",
        "available": True,
        "reason": "Existing text inference and legacy Bot chat behavior.",
    },
    {
        "id": "local_direct",
        "label": "Directly on this Mac",
        "available": False,
        "reason": "An explicitly authorized, scoped local execution runner is not implemented.",
    },
    {
        "id": "local_mirage",
        "label": "Local Mirage Virtual Machine",
        "available": False,
        "reason": "A compatible local mirage-execd has not been configured.",
    },
    {
        "id": "remote_roboserver",
        "label": "Remote RoboServer (server MVM)",
        "available": False,
        "reason": "The server MVM migration and deployment are not implemented. Existing crew.v1 text inference remains compatible.",
    },
)

_PROFILE_CATALOG: tuple[dict[str, Any], ...] = (
    {
        "id": "macos.local",
        "version": 1,
        "execution_location": "local_direct",
        "label": "Local macOS · v1",
        "operating_system": "macOS",
        "architecture": "arm64",
        "available_tools": [],
        "resource_limits": {
            "cpu_cores": 8,
            "memory_mib": 16384,
            "storage_mib": 65536,
            "timeout_ms": None,
        },
        "available": False,
        "reason": "This native Mac profile is separate from Alpine; local execution is not explicitly authorized or implemented.",
    },
    {
        "id": "mirage.alpine-base",
        "version": 1,
        "execution_location": "local_mirage",
        "label": "Mirage Alpine Base · v1",
        "operating_system": "Alpine Linux",
        "architecture": "aarch64",
        "available_tools": [
            "BusyBox shell (fixed task allowlist only)",
            "workspace-copy",
            "bounded artifact return",
        ],
        "resource_limits": {
            "cpu_cores": 8,
            "memory_mib": 16384,
            "storage_mib": 65536,
            "timeout_ms": None,
        },
        "available": False,
        "reason": "Run the fixed workspace task from a selected Bot to verify the Alpine guest and artifact round trip.",
    },
    {
        "id": "roboserver.server-mvm",
        "version": 1,
        "execution_location": "remote_roboserver",
        "label": "RoboServer MVM · v1",
        "operating_system": "Server-managed Linux",
        "architecture": "server-defined",
        "available_tools": [],
        "resource_limits": {
            "cpu_cores": None,
            "memory_mib": None,
            "storage_mib": None,
            "timeout_ms": None,
        },
        "available": False,
        "reason": "The remote server MVM interface is a compatibility design only; deployment and execution are not part of this build.",
    },
)

_PROFILE_BY_KEY = {
    (str(item["id"]), int(item["version"])): item for item in _PROFILE_CATALOG
}

BOT_ENVIRONMENT_SETTINGS_VERSION = "workshed.bot.environment.v1"
_DEFAULT_BOT_ENVIRONMENT_SETTINGS: dict[str, Any] = {
    "schema_version": BOT_ENVIRONMENT_SETTINGS_VERSION,
    "resources": {"cpu_count": 2, "memory_mib": 512, "disk_gib": 2},
    "permissions": {
        "network_mode": "none",
        "host_mounts": False,
        "host_credentials": False,
    },
}


def default_bot_environment_settings() -> dict[str, Any]:
    """Recommended, least-privilege starting point for a new local MVM Bot."""
    return deepcopy(_DEFAULT_BOT_ENVIRONMENT_SETTINGS)


def normalize_bot_environment_settings(
    raw: Any,
    previous: dict[str, Any] | None,
    execution_location: str,
) -> dict[str, Any] | None:
    """Validate versioned MVM resources and permissions independently of placement."""
    if execution_location == LEGACY_EXECUTION_LOCATION:
        return None
    if raw is None:
        raw = (previous or {}).get("environment_settings")
    if raw is None:
        raw = default_bot_environment_settings()
    if not isinstance(raw, dict) or raw.get("schema_version") != BOT_ENVIRONMENT_SETTINGS_VERSION:
        raise ValueError(
            f"Choose environment settings using {BOT_ENVIRONMENT_SETTINGS_VERSION}."
        )
    resources = raw.get("resources")
    permissions = raw.get("permissions")
    if not isinstance(resources, dict) or not isinstance(permissions, dict):
        raise ValueError("Environment resources and permissions are required.")
    try:
        cpu_count = int(resources.get("cpu_count"))
        memory_mib = int(resources.get("memory_mib"))
        disk_gib = int(resources.get("disk_gib"))
    except (TypeError, ValueError) as exc:
        raise ValueError("CPU, memory, and disk allocations must be whole numbers.") from exc
    if not 1 <= cpu_count <= 8:
        raise ValueError("CPU allocation must be between 1 and 8 cores.")
    if memory_mib not in {512, 1024, 2048, 4096, 8192, 16384}:
        raise ValueError("Choose a supported memory allocation from 512 MiB to 16 GiB.")
    if disk_gib not in {1, 2, 4, 8, 16, 32, 64}:
        raise ValueError("Choose a supported disk allocation from 1 GiB to 64 GiB.")
    network_mode = str(permissions.get("network_mode") or "none").strip()
    if network_mode not in {"none", "outbound"}:
        raise ValueError("Choose a supported network permission.")
    host_mounts = permissions.get("host_mounts", False)
    host_credentials = permissions.get("host_credentials", False)
    if not isinstance(host_mounts, bool) or not isinstance(host_credentials, bool):
        raise ValueError("Host access permissions must be explicit true or false values.")
    if host_mounts or host_credentials:
        raise ValueError("Host folders and host credentials are not supported by this profile.")
    return {
        "schema_version": BOT_ENVIRONMENT_SETTINGS_VERSION,
        "resources": {
            "cpu_count": cpu_count,
            "memory_mib": memory_mib,
            "disk_gib": disk_gib,
        },
        "permissions": {
            "network_mode": network_mode,
            "host_mounts": False,
            "host_credentials": False,
        },
    }


def crew_bot_execution_catalog(
    *, local_mirage_configured: bool = False, alpine_base_verified: bool = False
) -> dict[str, Any]:
    """Return the capability catalog for the private Crew dashboard."""
    locations = deepcopy(list(_LOCATION_CATALOG))
    profiles = deepcopy(list(_PROFILE_CATALOG))
    local_mirage = next(item for item in locations if item["id"] == "local_mirage")
    local_mirage["available"] = bool(local_mirage_configured)
    local_mirage["reason"] = (
        "The bundled local Mirage manager responds to mirage.instance.v1; each Bot is checked before it is marked ready."
        if local_mirage_configured
        else "The managed Mirage runtime is not bundled or did not answer the local instance protocol check."
    )
    alpine_base = next(item for item in profiles if item["id"] == "mirage.alpine-base")
    alpine_base["available"] = bool(alpine_base_verified)
    alpine_base["reason"] = (
        "A managed Bot VM reported the expected Alpine 3.24.4 Base guest and aarch64 architecture."
        if alpine_base_verified
        else "Create a Bot VM to verify Alpine Base before relying on this environment profile."
    )
    return {
        "locations": locations,
        "environment_profiles": profiles,
        "note": (
            "Execution location and environment profile are saved independently. "
            "Bot text chats and crew.v1 text inference keep their existing route. "
            "Unavailable execution targets never fall back to another host or profile."
        ),
    }


def normalize_bot_execution_config(
    data: dict[str, Any], previous: dict[str, Any] | None = None
) -> tuple[str, dict[str, Any] | None]:
    """Validate a Bot's placement/profile pair and return canonical profile data."""
    previous = previous or {}
    if "execution_location" in data:
        raw_location = data.get("execution_location")
    elif previous:
        raw_location = previous.get("execution_location", LEGACY_EXECUTION_LOCATION)
    else:
        # A new Bot must not inherit the legacy host-tool route by omission.
        raw_location = "local_mirage"
    location = str(raw_location or "").strip()
    known_locations = {str(item["id"]) for item in _LOCATION_CATALOG}
    if location not in known_locations:
        raise ValueError("Choose a supported Crew execution location.")

    if "environment_profile" in data:
        raw_profile = data.get("environment_profile")
    elif previous:
        raw_profile = previous.get("environment_profile")
    elif location == "local_mirage":
        raw_profile = {"id": "mirage.alpine-base", "version": 1}
    else:
        raw_profile = None
    if location == LEGACY_EXECUTION_LOCATION:
        if raw_profile is not None:
            raise ValueError(
                "The current inference behavior does not use an execution environment profile."
            )
        return location, None
    if not isinstance(raw_profile, dict):
        raise ValueError("Choose an environment profile for this execution location.")
    profile_id = str(raw_profile.get("id") or "").strip()
    try:
        version = int(raw_profile.get("version"))
    except (TypeError, ValueError) as exc:
        raise ValueError("Choose a versioned environment profile.") from exc
    profile = _PROFILE_BY_KEY.get((profile_id, version))
    if profile is None or profile["execution_location"] != location:
        raise ValueError(
            "The selected environment profile does not match the execution location."
        )
    return location, deepcopy(profile)


def profile_reference(profile: dict[str, Any] | None) -> dict[str, Any] | None:
    """Return the compact profile reference accepted from clients."""
    if profile is None:
        return None
    return {"id": profile["id"], "version": profile["version"]}
