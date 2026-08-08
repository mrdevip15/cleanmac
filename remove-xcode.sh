#!/bin/bash
# Remove Xcode-owned files and CoreSimulator device data.
# This script intentionally does not search for, or remove, arbitrary files.

set -e

SCRIPT_NAME="$(basename "$0")"
DELETE=0
YES=0
REMOVE_XCODE=0
PURGE_SIMULATORS=0

usage() {
    cat <<EOF
Usage: $SCRIPT_NAME [--delete] [--yes] [--remove-xcode] [--purge-simulators]

By default this is a dry run: it only lists exact, Xcode-owned targets.

  --delete             Delete the listed targets after typing DELETE.
  --yes                Skip the typed confirmation (only valid with --delete).
  --remove-xcode      Also remove /Applications/Xcode.app and Xcode-only
                       user support, preferences, caches, and saved state.
                       WARNING: ~/Library/Developer/Xcode may contain user
                       projects; --delete --remove-xcode permanently deletes
                       its contents. Inspect the dry-run target first.
  --purge-simulators  Remove all CoreSimulator device data under the Devices
                       directory, including device directories that are not
                       UUID-shaped. Without this
                       option, only UUID-shaped orphan device directories are
                       eligible.
  -h, --help           Show this help.

Examples:
  $SCRIPT_NAME                         # preview orphan simulator data
  $SCRIPT_NAME --delete                # confirm and delete orphan data
  $SCRIPT_NAME --delete --remove-xcode --purge-simulators --yes
                                      # delete Xcode and all simulator data

Safety: this script never searches your home directory and never targets
Photos, Documents, project directories, or arbitrary image extensions.
Simulator "images" here means simulator-device data, not personal photos.
Review the dry-run output carefully before using --delete.
EOF
}

if [ "$(uname -s)" != "Darwin" ]; then
    printf '%s\n' "Error: $SCRIPT_NAME runs on macOS only." >&2
    exit 1
fi

while [ "$#" -gt 0 ]; do
    case "$1" in
        --delete) DELETE=1 ;;
        --yes) YES=1 ;;
        --remove-xcode) REMOVE_XCODE=1 ;;
        --purge-simulators) PURGE_SIMULATORS=1 ;;
        -h|--help) usage; exit 0 ;;
        *) printf 'Error: unknown option: %s\n\n' "$1" >&2; usage >&2; exit 2 ;;
    esac
    shift
done

if [ "$YES" -eq 1 ] && [ "$DELETE" -eq 0 ]; then
    printf '%s\n' 'Error: --yes requires --delete.' >&2
    exit 2
fi

HOME_DIR="${HOME:?HOME is not set}"
DEVICE_ROOT="$HOME_DIR/Library/Developer/CoreSimulator/Devices"

TARGET_PATHS=()
TARGET_LABELS=()
TARGET_PRIVILEGED=()
CAN_CLASSIFY_ORPHANS=0

add_target() {
    local path="$1"
    local label="$2"
    local privileged="${3:-0}"
    if [ -e "$path" ] || [ -L "$path" ]; then
        TARGET_PATHS[${#TARGET_PATHS[@]}]="$path"
        TARGET_LABELS[${#TARGET_LABELS[@]}]="$label"
        TARGET_PRIVILEGED[${#TARGET_PRIVILEGED[@]}]="$privileged"
    fi
}

path_size() {
    local path="$1"
    local result
    result="$(du -sh "$path" 2>/dev/null)" || result="size unavailable"
    printf '%s' "${result%%$'\t'*}"
}

# Return newline-separated UDIDs known to simctl. A missing/broken simulator
# service means that no directory can be safely called an orphan.
KNOWN_UDIDS=""
if command -v xcrun >/dev/null 2>&1 && command -v python3 >/dev/null 2>&1; then
    SIMCTL_JSON=""
    if SIMCTL_JSON="$(xcrun simctl list devices -j 2>/dev/null)"; then
        if ! KNOWN_UDIDS="$(printf '%s' "$SIMCTL_JSON" | python3 -c '
import json, re, sys

try:
    value = json.load(sys.stdin)
except Exception:
    sys.exit(1)

seen = set()
def visit(node):
    if isinstance(node, dict):
        udid = node.get("udid")
        if isinstance(udid, str) and re.match(r"^[0-9A-Fa-f]{8}(-[0-9A-Fa-f]{4}){3}-[0-9A-Fa-f]{12}$", udid):
            seen.add(udid.lower())
        for child in node.values():
            visit(child)
    elif isinstance(node, list):
        for child in node:
            visit(child)

visit(value)
for udid in sorted(seen):
    print(udid)
' 2>/dev/null)"; then
            CAN_CLASSIFY_ORPHANS=1
        else
            printf '%s\n' 'Warning: could not parse simctl JSON; no simulator directories will be classified as orphaned.' >&2
            KNOWN_UDIDS=""
        fi
    else
        printf '%s\n' 'Warning: simctl is unavailable; no simulator directories will be classified as orphaned.' >&2
    fi
else
    printf '%s\n' 'Warning: xcrun and/or python3 is unavailable; orphan simulator detection is disabled.' >&2
fi

if [ "$PURGE_SIMULATORS" -eq 1 ]; then
    # In explicit purge mode the Devices directory itself is the allowlisted
    # target. This deliberately includes every device directory beneath it.
    add_target "$DEVICE_ROOT" 'all CoreSimulator device data (--purge-simulators)'
else
    if [ "$CAN_CLASSIFY_ORPHANS" -eq 1 ] && [ -d "$DEVICE_ROOT" ]; then
        for device_path in "$DEVICE_ROOT"/*; do
            [ -d "$device_path" ] || continue
            device_id="${device_path##*/}"
            if [[ "$device_id" =~ ^[0-9A-Fa-f]{8}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{4}-[0-9A-Fa-f]{12}$ ]]; then
                is_known=0
                while IFS= read -r known_id; do
                    known_id_lower="$(printf '%s' "$known_id" | tr '[:upper:]' '[:lower:]')"
                    device_id_lower="$(printf '%s' "$device_id" | tr '[:upper:]' '[:lower:]')"
                    [ -n "$known_id" ] && [ "$known_id_lower" = "$device_id_lower" ] && is_known=1
                done <<EOF
$KNOWN_UDIDS
EOF
                if [ "$is_known" -eq 0 ]; then
                    add_target "$device_path" 'orphan CoreSimulator device data'
                fi
            fi
        done
    elif [ "$CAN_CLASSIFY_ORPHANS" -eq 0 ]; then
        printf '%s\n' 'No eligible orphan simulator directories: simulator inventory could not be safely classified.' >&2
    fi
fi

if [ "$REMOVE_XCODE" -eq 1 ]; then
    if [ -d "$HOME_DIR/Library/Developer/Xcode" ]; then
        printf '%s\n' 'WARNING: ~/Library/Developer/Xcode may contain user projects. With --delete --remove-xcode, its entire contents are permanently deleted.' >&2
        printf '%s\n' 'Inspect the dry-run target carefully before proceeding.' >&2
    fi
    add_target "/Applications/Xcode.app" 'Xcode application'
    add_target "$HOME_DIR/Library/Developer/Xcode" 'Xcode user support (DerivedData, Archives, device support)'
    add_target "$HOME_DIR/Library/Application Support/Xcode" 'Xcode application support'
    add_target "$HOME_DIR/Library/Application Scripts/com.apple.iphonesimulator.ShareExtension" 'Xcode simulator share-extension scripts'
    add_target "$HOME_DIR/Library/HTTPStorages/com.apple.dt.Xcode" 'Xcode HTTP storage'
    add_target "$HOME_DIR/Library/HTTPStorages/com.apple.dt.Xcode.binarycookies" 'Xcode HTTP binary cookies'
    add_target "$HOME_DIR/Library/HTTPStorages/com.apple.dt.Xcode.sourcecontrol.Git" 'Xcode source-control HTTP storage'
    add_target "$HOME_DIR/Library/Application Support/com.apple.sharedfilelist/com.apple.LSSharedFileList.ApplicationRecentDocuments/com.apple.dt.Xcode.sfl3" 'Xcode recent-items shared list'
    add_target "$HOME_DIR/Library/Containers/com.apple.iphonesimulator.ShareExtension" 'Xcode simulator share-extension container'
    add_target "$HOME_DIR/Library/Caches/com.apple.dt.Xcode" 'Xcode cache'
    add_target "$HOME_DIR/Library/Preferences/com.apple.dt.Xcode.plist" 'Xcode preferences'
    add_target "$HOME_DIR/Library/Preferences/com.apple.dt.XcodeBuild.plist" 'Xcode build preferences'
    add_target "$HOME_DIR/Library/Preferences/com.apple.FileMerge.plist" 'FileMerge preferences'
    add_target "$HOME_DIR/Library/Preferences/com.apple.SKAgent.plist" 'SKAgent preferences'
    add_target "$HOME_DIR/Library/Preferences/com.apple.xcodebuild.plist" 'xcodebuild preferences'
    add_target "$HOME_DIR/Library/Saved Application State/com.apple.dt.Xcode.savedState" 'Xcode saved application state'
    add_target "/Library/Preferences/com.apple.dt.Xcode.plist" 'system Xcode preferences (requires sudo)' 1
    for crash_dir in \
        "$HOME_DIR/Library/Preferences/CrashReporter" \
        "$HOME_DIR/Library/Application Support/CrashReporter" \
        "$HOME_DIR/Library/Logs/DiagnosticReports" \
        "/Library/Preferences/CrashReporter"; do
        [ -d "$crash_dir" ] || continue
        for crash_path in "$crash_dir"/Xcode_*.plist; do
            [ -f "$crash_path" ] || continue
            add_target "$crash_path" 'Xcode CrashReporter file'
        done
    done
fi

printf '%s\n' 'Reviewable targets:'
if [ "${#TARGET_PATHS[@]}" -eq 0 ]; then
    printf '%s\n' '  (none found)'
else
    i=0
    while [ "$i" -lt "${#TARGET_PATHS[@]}" ]; do
        printf '  [%s] %s — %s\n' "$(path_size "${TARGET_PATHS[$i]}")" "${TARGET_PATHS[$i]}" "${TARGET_LABELS[$i]}"
        i=$((i + 1))
    done
fi

if [ "$DELETE" -eq 0 ]; then
    printf '%s\n' 'Dry run only. No files were changed. Use --delete to perform this selection.'
    exit 0
fi

if [ "$YES" -eq 0 ]; then
    printf '%s\n' 'WARNING: this will permanently delete the exact targets listed above.' >&2
    printf '%s' 'Type DELETE to continue: '
    read -r confirmation
    if [ "$confirmation" != 'DELETE' ]; then
        printf '%s\n' 'Confirmation did not match. Nothing was deleted.' >&2
        exit 1
    fi
fi

# Clean up simulator records first when the service is available. Failure is
# nonfatal because the exact filesystem targets below are still independently
# reviewed and allowlisted.
if command -v xcrun >/dev/null 2>&1 && [ "$PURGE_SIMULATORS" -eq 1 -o "$DELETE" -eq 1 ]; then
    if xcrun simctl delete unavailable >/dev/null 2>&1; then
        printf '%s\n' 'Removed unavailable simulator records.'
    else
        printf '%s\n' 'Note: could not remove unavailable simulator records (continuing).' >&2
    fi
fi

i=0
while [ "$i" -lt "${#TARGET_PATHS[@]}" ]; do
    target="${TARGET_PATHS[$i]}"
    if [ "${TARGET_PRIVILEGED[$i]}" -eq 1 ]; then
        if sudo rm -rf "$target"; then
            printf 'Deleted: %s\n' "$target"
        else
            printf 'Failed to delete: %s\n' "$target" >&2
        fi
    elif rm -rf "$target"; then
        printf 'Deleted: %s\n' "$target"
    else
        printf 'Failed to delete: %s\n' "$target" >&2
    fi
    i=$((i + 1))
done

printf '%s\n' 'Deletion complete.'
