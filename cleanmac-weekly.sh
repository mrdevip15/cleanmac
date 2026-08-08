#!/usr/bin/env bash
set -u

# Weekly safe cleanup entrypoint for macOS LaunchAgent.
# It never deletes Docker volumes, project source, uploads, or backups.

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
# LaunchAgents receive a minimal PATH; include common user-installed tools.
export PATH="/opt/homebrew/bin:/usr/local/bin:${HOME}/.local/bin:${HOME}/.bun/bin:${HOME}/.cargo/bin:${PATH}"
STATE_DIR="${HOME}/Library/Application Support/CleanMac"
STAMP_FILE="${STATE_DIR}/last-safe-cleanup"
LOG_FILE="${STATE_DIR}/weekly.log"
FORCE=0

while [ "$#" -gt 0 ]; do
  case "$1" in
    --force) FORCE=1 ;;
    --help|-h)
      printf '%s\n' 'Usage: cleanmac-weekly.sh [--force]'
      exit 0
      ;;
  esac
  shift
done

mkdir -p "$STATE_DIR"
now="$(date +%s)"
last=0
if [ -f "$STAMP_FILE" ]; then
  last="$(cat "$STAMP_FILE" 2>/dev/null || printf 0)"
fi

if [ "$FORCE" -ne 1 ] && [[ "$last" =~ ^[0-9]+$ ]] && [ $((now - last)) -lt 604800 ]; then
  exit 0
fi

{
  printf '[%s] CleanMac weekly safe cleanup started\n' "$(date '+%Y-%m-%d %H:%M:%S')"
  /usr/bin/env python3 "$SCRIPT_DIR/cleanmac_tui.py" --safe-cleanup --quiet
  status=$?
  printf '%s\n' "$now" > "$STAMP_FILE"
  printf '[%s] CleanMac weekly safe cleanup finished (status=%s)\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$status"
  exit "$status"
} >> "$LOG_FILE" 2>&1
