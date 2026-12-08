#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/uname -s)" != "Darwin" ]]; then
  echo "This setup is only for macOS." >&2
  exit 2
fi

SUDOERS_FILE="/etc/sudoers.d/token-workshed-030-gpu"
LEGACY_SUDOERS_FILE="/etc/sudoers.d/token-workshed-0.3.0-gpu"
SYSTEM_SUDOERS="/private/etc/sudoers"
AMPHETAMINE_SUDOERS="/private/etc/sudoers.d/amphetamine_PowerProtect"
POWERMETRICS_ARGS=(/usr/bin/powermetrics -n -1 -i 500 -s gpu_power -b 1)
REPAIR_SYSTEM_MODES=0

if [[ "${1:-}" == "--repair-and-install-for-user" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "The administrator authorization did not start as root." >&2
    exit 1
  fi
  USERNAME="${2:-}"
  REPAIR_SYSTEM_MODES=1
elif [[ "${1:-}" == "--install-for-user" ]]; then
  if [[ "$EUID" -ne 0 ]]; then
    echo "The administrator authorization did not start as root." >&2
    exit 1
  fi
  USERNAME="${2:-}"
elif [[ "$EUID" -eq 0 ]]; then
  USERNAME="${SUDO_USER:-}"
  if [[ -z "$USERNAME" ]]; then
    echo "Pass the signed-in account with --install-for-user when running as root." >&2
    exit 1
  fi
else
  USERNAME="$(/usr/bin/id -un)"
  if /usr/bin/sudo -n -l "${POWERMETRICS_ARGS[@]}" >/dev/null 2>&1; then
    echo "GPU telemetry is already authorized; no password is needed."
    exit 0
  fi
  echo "macOS will ask for administrator approval once to enable live GPU telemetry."
  exec /usr/bin/sudo /bin/bash "$0" --install-for-user "$USERNAME"
fi

if [[ ! "$USERNAME" =~ ^[A-Za-z0-9._-]+$ || "$USERNAME" == "root" ]] || ! /usr/bin/id "$USERNAME" >/dev/null 2>&1; then
  echo "Could not safely identify the signed-in user." >&2
  exit 1
fi

SUDOERS_TMP="$(/usr/bin/mktemp /private/tmp/token-workshed-gpu-sudoers.XXXXXX)"
PREVIOUS_RULE_TMP="$(/usr/bin/mktemp /private/tmp/token-workshed-gpu-sudoers-old.XXXXXX)"
LEGACY_RULE_TMP="$(/usr/bin/mktemp /private/tmp/token-workshed-gpu-sudoers-legacy.XXXXXX)"
RULE_STATE="missing"
LEGACY_RULE_STATE="missing"
RULE_CREATED=0
RULE_REPLACED=0
LEGACY_RULE_REMOVED=0
SYSTEM_SUDOERS_OLD_MODE=""
AMPHETAMINE_SUDOERS_OLD_MODE=""
SYSTEM_SUDOERS_MODE_CHANGED=0
AMPHETAMINE_SUDOERS_MODE_CHANGED=0

rollback() {
  if [[ "$RULE_CREATED" == "1" ]]; then
    /bin/rm -f "$SUDOERS_FILE"
  elif [[ "$RULE_REPLACED" == "1" ]]; then
    /usr/bin/install -o root -g wheel -m 0440 "$PREVIOUS_RULE_TMP" "$SUDOERS_FILE"
  fi
  if [[ "$LEGACY_RULE_REMOVED" == "1" ]]; then
    /usr/bin/install -o root -g wheel -m 0440 "$LEGACY_RULE_TMP" "$LEGACY_SUDOERS_FILE"
  fi
  if [[ "$SYSTEM_SUDOERS_MODE_CHANGED" == "1" ]]; then
    /bin/chmod "$SYSTEM_SUDOERS_OLD_MODE" "$SYSTEM_SUDOERS"
  fi
  if [[ "$AMPHETAMINE_SUDOERS_MODE_CHANGED" == "1" ]]; then
    /bin/chmod "$AMPHETAMINE_SUDOERS_OLD_MODE" "$AMPHETAMINE_SUDOERS"
  fi
}

cleanup() {
  local exit_code="$?"
  if [[ "$exit_code" -ne 0 ]]; then
    rollback || true
  fi
  /bin/rm -f "$SUDOERS_TMP" "$PREVIOUS_RULE_TMP" "$LEGACY_RULE_TMP"
}
trap cleanup EXIT

printf '%s ALL=(root) NOPASSWD: /usr/bin/powermetrics -n -1 -i 500 -s gpu_power -b 1\n' "$USERNAME" >"$SUDOERS_TMP"
/usr/sbin/visudo -cf "$SUDOERS_TMP"

if [[ -e "$SUDOERS_FILE" ]]; then
  if /usr/bin/cmp -s "$SUDOERS_TMP" "$SUDOERS_FILE"; then
    RULE_STATE="current"
  else
    printf '%s ALL=(root) NOPASSWD: /usr/bin/powermetrics -n -1 -i 2000 -s gpu_power -b 1\n' "$USERNAME" >"$PREVIOUS_RULE_TMP"
    if /usr/bin/cmp -s "$PREVIOUS_RULE_TMP" "$SUDOERS_FILE"; then
      RULE_STATE="old-workshed"
    else
      echo "An existing $SUDOERS_FILE differs from the known Workshed rule; leaving it unchanged." >&2
      exit 1
    fi
  fi
fi

if [[ -e "$LEGACY_SUDOERS_FILE" ]]; then
  if /usr/bin/cmp -s "$SUDOERS_TMP" "$LEGACY_SUDOERS_FILE"; then
    LEGACY_RULE_STATE="current"
  else
    printf '%s ALL=(root) NOPASSWD: /usr/bin/powermetrics -n -1 -i 2000 -s gpu_power -b 1\n' "$USERNAME" >"$PREVIOUS_RULE_TMP"
    if /usr/bin/cmp -s "$PREVIOUS_RULE_TMP" "$LEGACY_SUDOERS_FILE"; then
      LEGACY_RULE_STATE="old-workshed"
    else
      echo "The dotted legacy file $LEGACY_SUDOERS_FILE does not match a known Workshed rule; leaving it unchanged." >&2
      exit 1
    fi
  fi
  /bin/cp -p "$LEGACY_SUDOERS_FILE" "$LEGACY_RULE_TMP"
fi

if [[ "$REPAIR_SYSTEM_MODES" == "1" ]]; then
  SYSTEM_SUDOERS_OWNER="$(/usr/bin/stat -f '%Su:%Sg' "$SYSTEM_SUDOERS")"
  SYSTEM_SUDOERS_OLD_MODE="$(/usr/bin/stat -f '%Lp' "$SYSTEM_SUDOERS")"
  if [[ "$SYSTEM_SUDOERS_OWNER" != "root:wheel" ]]; then
    echo "$SYSTEM_SUDOERS has unexpected ownership ($SYSTEM_SUDOERS_OWNER); leaving it unchanged." >&2
    exit 1
  fi
  if [[ "$SYSTEM_SUDOERS_OLD_MODE" != "440" ]]; then
    if [[ "$SYSTEM_SUDOERS_OLD_MODE" != "640" ]]; then
      echo "$SYSTEM_SUDOERS has an unexpected mode ($SYSTEM_SUDOERS_OLD_MODE); leaving it unchanged." >&2
      exit 1
    fi
    /bin/chmod 0440 "$SYSTEM_SUDOERS"
    SYSTEM_SUDOERS_MODE_CHANGED=1
  fi

  if [[ -e "$AMPHETAMINE_SUDOERS" ]]; then
    AMPHETAMINE_SUDOERS_OWNER="$(/usr/bin/stat -f '%Su:%Sg' "$AMPHETAMINE_SUDOERS")"
    AMPHETAMINE_SUDOERS_OLD_MODE="$(/usr/bin/stat -f '%Lp' "$AMPHETAMINE_SUDOERS")"
    if [[ "$AMPHETAMINE_SUDOERS_OWNER" != "root:wheel" ]]; then
      echo "$AMPHETAMINE_SUDOERS has unexpected ownership ($AMPHETAMINE_SUDOERS_OWNER); leaving it unchanged." >&2
      exit 1
    fi
    if [[ "$AMPHETAMINE_SUDOERS_OLD_MODE" != "440" ]]; then
      if [[ "$AMPHETAMINE_SUDOERS_OLD_MODE" != "644" ]]; then
        echo "$AMPHETAMINE_SUDOERS has an unexpected mode ($AMPHETAMINE_SUDOERS_OLD_MODE); leaving it unchanged." >&2
        exit 1
      fi
      /bin/chmod 0440 "$AMPHETAMINE_SUDOERS"
      AMPHETAMINE_SUDOERS_MODE_CHANGED=1
    fi
  fi
fi

if ! /usr/sbin/visudo -c; then
  echo "The existing macOS sudoers configuration is still invalid; no Workshed rule was kept." >&2
  exit 1
fi

if [[ "$RULE_STATE" == "current" ]]; then
  echo "The exact GPU telemetry permission is already installed."
elif [[ "$RULE_STATE" == "old-workshed" ]]; then
  /usr/bin/install -o root -g wheel -m 0440 "$SUDOERS_TMP" "$SUDOERS_FILE"
  RULE_REPLACED=1
else
  /usr/bin/install -o root -g wheel -m 0440 "$SUDOERS_TMP" "$SUDOERS_FILE"
  RULE_CREATED=1
fi

if ! /usr/sbin/visudo -c; then
  echo "The final sudoers configuration did not validate; restoring the previous state." >&2
  exit 1
fi

if [[ "$LEGACY_RULE_STATE" != "missing" ]]; then
  /bin/rm -f "$LEGACY_SUDOERS_FILE"
  LEGACY_RULE_REMOVED=1
  if ! /usr/sbin/visudo -c; then
    echo "The migrated sudoers configuration did not validate; restoring the previous state." >&2
    exit 1
  fi
fi

if ! /usr/bin/sudo -U "$USERNAME" -l "${POWERMETRICS_ARGS[@]}" >/dev/null; then
  echo "sudo did not recognize the Workshed GPU permission for $USERNAME; restoring the previous state." >&2
  exit 1
fi

RULE_CREATED=0
RULE_REPLACED=0
LEGACY_RULE_REMOVED=0
SYSTEM_SUDOERS_MODE_CHANGED=0
AMPHETAMINE_SUDOERS_MODE_CHANGED=0
echo "GPU telemetry is enabled; Workshed will not ask for your password again."
echo "Only the Workshed GPU sampler can run through this permission."
