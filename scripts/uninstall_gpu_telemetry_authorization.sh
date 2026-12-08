#!/bin/bash
set -euo pipefail

if [[ "$(/usr/bin/uname -s)" != "Darwin" ]]; then
  echo "This setup is only for macOS." >&2
  exit 2
fi

SUDOERS_FILES=(
  "/etc/sudoers.d/token-workshed-030-gpu"
  "/etc/sudoers.d/token-workshed-0.3.0-gpu"
)
USERNAME="$(/usr/bin/id -un)"
CURRENT_RULE_TMP="$(/usr/bin/mktemp /private/tmp/token-workshed-gpu-uninstall-current.XXXXXX)"
LEGACY_RULE_TMP="$(/usr/bin/mktemp /private/tmp/token-workshed-gpu-uninstall-legacy.XXXXXX)"
cleanup() { /bin/rm -f "$CURRENT_RULE_TMP" "$LEGACY_RULE_TMP"; }
trap cleanup EXIT
printf '%s ALL=(root) NOPASSWD: /usr/bin/powermetrics -n -1 -i 500 -s gpu_power -b 1\n' "$USERNAME" >"$CURRENT_RULE_TMP"
printf '%s ALL=(root) NOPASSWD: /usr/bin/powermetrics -n -1 -i 2000 -s gpu_power -b 1\n' "$USERNAME" >"$LEGACY_RULE_TMP"
FOUND_RULE=0
for SUDOERS_FILE in "${SUDOERS_FILES[@]}"; do
  [[ -e "$SUDOERS_FILE" ]] && FOUND_RULE=1
done
if [[ "$FOUND_RULE" == "0" ]]; then
  echo "The Workshed GPU telemetry permission is not installed."
  exit 0
fi

echo "macOS will request administrator approval to remove only the Workshed GPU telemetry rule."
/usr/bin/sudo -v
for SUDOERS_FILE in "${SUDOERS_FILES[@]}"; do
  if [[ -e "$SUDOERS_FILE" ]]; then
    if ! /usr/bin/sudo /usr/bin/cmp -s "$CURRENT_RULE_TMP" "$SUDOERS_FILE" \
      && ! /usr/bin/sudo /usr/bin/cmp -s "$LEGACY_RULE_TMP" "$SUDOERS_FILE"; then
      echo "Refusing to remove an unexpected file: $SUDOERS_FILE" >&2
      exit 1
    fi
    /usr/bin/sudo /bin/rm -f "$SUDOERS_FILE"
  fi
done
/usr/bin/sudo /usr/sbin/visudo -c
echo "Removed the Workshed GPU telemetry permission."
