#!/usr/bin/env bash
set -e

# ============================================================================
# cleanmac.sh — Clean your macOS with a script, not an expensive app
# ============================================================================

# Colors and formatting
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
CYAN='\033[0;36m'
BOLD='\033[1m'
DIM='\033[2m'
NC='\033[0m' # No Color

# Default configuration
DRY_RUN=false
AUTO_YES=false
ANALYZE=false
RUN_ALL=false
AUTOMATIC=false
OPEN_TUI=false

# Parse command line arguments
while [[ "$#" -gt 0 ]]; do
    case $1 in
        -h|--help)
            echo "Usage: $(basename "$0") [OPTIONS] [DAYS]"
            echo "Clean up unnecessary macOS files."
            echo ""
            echo "Options:"
            echo "    -h, --help      Show this help message"
            echo "    -d, --dry-run   Show what would be deleted without deleting"
            echo "    -y, --yes       Skip interactive confirmations and run all cleanup modules"
            echo "    -a, --analyze   Analyze disk usage without deleting anything"
            echo "    --all           Run all cleanup modules and auto-confirm all prompts"
            echo "    --automatic     Run weekly safe cleanup (no sudo, no project/volume deletion)"
            echo "    --tui           Open the interactive terminal cleanup UI"
            echo ""
            echo "Arguments:"
            echo "    DAYS            Number of days of cache to keep (default: 7)"
            exit 0
            ;;
        -d|--dry-run)
            DRY_RUN=true
            shift
            ;;
        -y|--yes)
            AUTO_YES=true
            shift
            ;;
        -a|--analyze)
            ANALYZE=true
            shift
            ;;
        --all)
            RUN_ALL=true
            AUTO_YES=true
            shift
            ;;
        --automatic)
            AUTOMATIC=true
            shift
            ;;
        --tui)
            OPEN_TUI=true
            shift
            ;;
        *)
            DAYS_TO_KEEP=$1
            shift
            ;;
    esac
done

# Default to 7 days if no argument provided
DAYS_TO_KEEP=${DAYS_TO_KEEP:-7}

SCRIPT_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"

if [ "$OPEN_TUI" = true ]; then
    exec /usr/bin/env python3 "$SCRIPT_DIR/cleanmac_tui.py"
fi

if [ "$AUTOMATIC" = true ]; then
    exec "$SCRIPT_DIR/cleanmac-weekly.sh" --force
fi

# Check that the number of days to keep is a positive integer
if ! [[ $DAYS_TO_KEEP =~ ^(0|[1-9][0-9]*)$ ]]; then
    echo "Error: DAYS must be a positive integer."
    exit 1
fi

# ============================================================================
# Helper Functions
# ============================================================================

# Print a section header
section_header() {
    echo ""
    echo -e "${BOLD}${BLUE}━━━ $1 ━━━${NC}"
}

# Print a subsection
subsection() {
    echo -e "  ${CYAN}▸${NC} $1"
}

# Print success message
success() {
    echo -e "  ${GREEN}✓${NC} $1"
}

# Print skip message
skip() {
    echo -e "  ${YELLOW}⊘${NC} $1"
}

# Print warning message
warn() {
    echo -e "  ${YELLOW}⚠${NC} $1"
}

# Print error message
error() {
    echo -e "  ${RED}✗${NC} $1"
}

# Get directory size in human-readable format, returns "0B" if not found
dir_size() {
    local path="$1"
    if [ -e "$path" ]; then
        du -sh "$path" 2>/dev/null | cut -f1 | xargs
    else
        echo "0B"
    fi
}

# Get directory size in kilobytes for calculations
dir_size_kb() {
    local path="$1"
    if [ -e "$path" ]; then
        local size
        size=$(du -sk "$path" 2>/dev/null | cut -f1)
        echo "${size:-0}"
    else
        echo "0"
    fi
}

# Clean files older than DAYS_TO_KEEP in a directory
clean_old_files() {
    local path="$1"
    local use_sudo="${2:-false}"

    if [ ! -d "$path" ]; then
        return
    fi

    if [ "$use_sudo" = true ]; then
        sudo find "$path" -type f -mtime +${DAYS_TO_KEEP} -exec rm -f {} \; -print 2>/dev/null || true
    else
        find "$path" -type f -mtime +${DAYS_TO_KEEP} -exec rm -f {} \; -print 2>/dev/null || true
    fi
}

# Remove all contents of a directory
clean_all_files() {
    local path="$1"
    local use_sudo="${2:-false}"

    if [ ! -d "$path" ]; then
        return
    fi

    if [ "$use_sudo" = true ]; then
        sudo rm -rf "$path"/* 2>/dev/null || true
    else
        rm -rf "$path"/* 2>/dev/null || true
    fi
}

# Function to ask for confirmation
ask_confirmation() {
    local message="$1"

    if [ "$AUTO_YES" = true ]; then
        echo -e "  ${GREEN}✓${NC} $message ${DIM}(auto-confirmed)${NC}"
        return 0
    fi

    echo -ne "  ${CYAN}?${NC} $message. Proceed? [Y/n]: "
    read -r response
    case "$response" in
        [nN][oO]|[nN])
            return 1
            ;;
        *)
            return 0
            ;;
    esac
}

# ============================================================================
# Analyze Mode
# ============================================================================

if [ "$ANALYZE" = true ]; then
    echo ""
    echo -e "${BOLD}📊 Disk Usage Analysis${NC}"
    echo -e "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    echo ""

    declare -a sizes=()
    declare -a labels=()

    # Helper to add analysis entry
    add_entry() {
        local label="$1"
        local size_kb="$2"
        sizes+=("$size_kb")
        labels+=("$label")
    }

    echo -e "${DIM}Scanning... this may take a moment.${NC}"
    echo ""

    # Xcode
    subsection "Scanning Xcode data..."
    xcode_kb=0
    for p in ~/Library/Developer/Xcode/DerivedData ~/Library/Developer/Xcode/Archives ~/Library/Developer/CoreSimulator; do
        xcode_kb=$((xcode_kb + $(dir_size_kb "$p")))
    done
    add_entry "Xcode (DerivedData, Archives, Simulators)" "$xcode_kb"

    # Time Machine local snapshots
    subsection "Scanning Time Machine snapshots..."
    tm_kb=0
    if command -v tmutil >/dev/null 2>&1; then
        snapshot_count=$(tmutil listlocalsnapshots / 2>/dev/null | wc -l | xargs)
        if [ "$snapshot_count" -gt 0 ]; then
            # Estimate: each snapshot can range widely, report count
            tm_info=$(tmutil listlocalsnapshots / 2>/dev/null)
            tm_kb=$((snapshot_count * 1048576)) # rough estimate 1GB per snapshot
        fi
    fi
    add_entry "Time Machine local snapshots (~${snapshot_count:-0} snapshots)" "$tm_kb"

    # Homebrew cache
    subsection "Scanning Homebrew cache..."
    brew_kb=0
    if command -v brew >/dev/null 2>&1; then
        brew_cache=$(brew --cache 2>/dev/null)
        brew_kb=$(dir_size_kb "$brew_cache")
    fi
    add_entry "Homebrew cache" "$brew_kb"

    # System & User caches
    subsection "Scanning system caches..."
    sys_cache_kb=$(dir_size_kb "/Library/Caches")
    user_cache_kb=$(dir_size_kb ~/Library/Caches)
    add_entry "System caches (/Library/Caches)" "$sys_cache_kb"
    add_entry "User caches (~/Library/Caches)" "$user_cache_kb"

    # System & User logs
    subsection "Scanning logs..."
    sys_log_kb=$(dir_size_kb "/Library/Logs")
    user_log_kb=$(dir_size_kb ~/Library/Logs)
    add_entry "System logs" "$sys_log_kb"
    add_entry "User logs" "$user_log_kb"

    # Diagnostic reports
    subsection "Scanning diagnostic reports..."
    diag_kb=0
    for p in /Library/Logs/DiagnosticReports ~/Library/Logs/DiagnosticReports; do
        diag_kb=$((diag_kb + $(dir_size_kb "$p")))
    done
    add_entry "Diagnostic reports" "$diag_kb"

    # Docker
    subsection "Scanning Docker..."
    docker_kb=0
    if command -v docker >/dev/null 2>&1; then
        docker_kb=$(dir_size_kb ~/Library/Containers/com.docker.docker)
    fi
    add_entry "Docker data" "$docker_kb"

    # pip cache
    subsection "Scanning Python caches..."
    pip_kb=0
    if command -v pip3 >/dev/null 2>&1; then
        pip_cache=$(pip3 cache dir 2>/dev/null)
        pip_kb=$(dir_size_kb "$pip_cache")
    fi
    conda_kb=0
    if command -v conda >/dev/null 2>&1; then
        conda_kb=$(dir_size_kb ~/miniconda3/pkgs 2>/dev/null)
        conda_kb=$((conda_kb + $(dir_size_kb ~/anaconda3/pkgs 2>/dev/null)))
    fi
    add_entry "Python (pip + conda cache)" "$((pip_kb + conda_kb))"

    # Go module cache
    go_kb=0
    if command -v go >/dev/null 2>&1; then
        go_cache=$(go env GOMODCACHE 2>/dev/null)
        go_kb=$(dir_size_kb "$go_cache")
        go_build_kb=$(dir_size_kb "$(go env GOCACHE 2>/dev/null)")
        go_kb=$((go_kb + go_build_kb))
    fi
    add_entry "Go (module + build cache)" "$go_kb"

    # Rust/Cargo cache
    cargo_kb=0
    cargo_kb=$(($(dir_size_kb ~/.cargo/registry) + $(dir_size_kb ~/.cargo/git)))
    add_entry "Rust/Cargo cache" "$cargo_kb"

    # Gradle/Maven cache
    jvm_kb=0
    jvm_kb=$(($(dir_size_kb ~/.gradle/caches) + $(dir_size_kb ~/.m2/repository)))
    add_entry "Gradle + Maven cache" "$jvm_kb"

    # Ruby gems
    gem_kb=$(dir_size_kb ~/.gem)
    add_entry "Ruby gems cache" "$gem_kb"

    # Composer cache
    composer_kb=0
    if command -v composer >/dev/null 2>&1; then
        composer_cache=$(composer config --global cache-dir 2>/dev/null)
        composer_kb=$(dir_size_kb "$composer_cache")
    fi
    add_entry "Composer (PHP) cache" "$composer_kb"

    # Application caches (VS Code, Chrome, Slack, etc.)
    subsection "Scanning application caches..."
    app_kb=0
    for p in \
        ~/Library/Application\ Support/Code/Cache \
        ~/Library/Application\ Support/Code/CachedData \
        ~/Library/Application\ Support/Code/CachedExtensions \
        ~/Library/Application\ Support/Code/CachedExtensionVSIXs \
        ~/Library/Application\ Support/Cursor/Cache \
        ~/Library/Application\ Support/Cursor/CachedData \
        ~/Library/Application\ Support/Cursor/CachedExtensions \
        ~/Library/Application\ Support/Google/Chrome/Default/Service\ Worker/CacheStorage \
        ~/Library/Application\ Support/Slack/Cache \
        ~/Library/Application\ Support/Slack/Service\ Worker/CacheStorage \
        ~/Library/Application\ Support/discord/Cache \
        ~/Library/Application\ Support/Spotify/PersistentCache; do
        app_kb=$((app_kb + $(dir_size_kb "$p")))
    done
    add_entry "Application caches (Code/Cursor/Chrome/Slack/etc.)" "$app_kb"

    # npm/yarn cache
    npm_kb=0
    if command -v npm >/dev/null 2>&1; then
        npm_cache=$(npm config get cache 2>/dev/null)
        npm_kb=$(dir_size_kb "$npm_cache")
    fi
    yarn_kb=0
    if command -v yarn >/dev/null 2>&1; then
        yarn_cache=$(yarn cache dir 2>/dev/null)
        yarn_kb=$(dir_size_kb "$yarn_cache")
    fi
    add_entry "npm + yarn cache" "$((npm_kb + yarn_kb))"

    # Trash
    trash_kb=$(dir_size_kb ~/.Trash)
    add_entry "Trash" "$trash_kb"

    # Safari
    safari_kb=0
    safari_kb=$(($(dir_size_kb ~/Library/Safari/LocalStorage) + $(dir_size_kb ~/Library/Safari/WebKit/MediaCache)))
    add_entry "Safari cache" "$safari_kb"

    # Temp files
    tmp_kb=0
    tmp_kb=$(($(dir_size_kb /private/var/tmp) + $(dir_size_kb /tmp)))
    add_entry "Temporary files (/tmp + /var/tmp)" "$tmp_kb"

    # macOS software update cache
    swupdate_kb=$(dir_size_kb /Library/Updates)
    add_entry "macOS Software Update cache" "$swupdate_kb"

    echo ""

    # Sort and display results
    total_kb=0
    # Create sortable output
    declare -a output_lines=()
    for i in "${!sizes[@]}"; do
        kb="${sizes[$i]:-0}"
        label="${labels[$i]}"
        total_kb=$((total_kb + ${kb:-0}))

        if [ "$kb" -ge $((1024 * 1024)) ]; then
            human=$(echo "scale=1; $kb / 1024 / 1024" | bc)
            unit="Gi"
        elif [ "$kb" -ge 1024 ]; then
            human=$(echo "scale=1; $kb / 1024" | bc)
            unit="Mi"
        else
            human="$kb"
            unit="Ki"
        fi
        # Store with zero-padded KB for sorting
        output_lines+=("$(printf '%012d|%6s %-2s  %s' "$kb" "$human" "$unit" "$label")")
    done

    # Sort descending and display
    IFS=$'\n' sorted=($(sort -rn <<<"${output_lines[*]}")); unset IFS
    for line in "${sorted[@]}"; do
        display="${line#*|}"
        kb_val="${line%%|*}"
        # Remove leading zeros for comparison
        kb_val=$((10#$kb_val))
        if [ "$kb_val" -ge $((1024 * 1024)) ]; then
            echo -e "  ${RED}${display}${NC}"
        elif [ "$kb_val" -ge $((100 * 1024)) ]; then
            echo -e "  ${YELLOW}${display}${NC}"
        elif [ "$kb_val" -gt 0 ]; then
            echo -e "  ${DIM}${display}${NC}"
        fi
    done

    echo ""
    echo -e "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
    if [ "$total_kb" -ge $((1024 * 1024)) ]; then
        total_human=$(echo "scale=1; $total_kb / 1024 / 1024" | bc)
        echo -e "  ${BOLD}Total reclaimable: ~${total_human} Gi${NC}"
    elif [ "$total_kb" -ge 1024 ]; then
        total_human=$(echo "scale=1; $total_kb / 1024" | bc)
        echo -e "  ${BOLD}Total reclaimable: ~${total_human} Mi${NC}"
    else
        echo -e "  ${BOLD}Total reclaimable: ~${total_kb} Ki${NC}"
    fi
    echo ""
    echo -e "${DIM}Note: Actual reclaimable space may vary. Time Machine snapshot sizes are estimated.${NC}"
    exit 0
fi

# ============================================================================
# Dry Run Mode
# ============================================================================

if [ "$DRY_RUN" = true ]; then
    echo -e "${BOLD}[DRY RUN]${NC} Would clean the following locations (files older than ${DAYS_TO_KEEP} days):"
    echo ""

    section_header "System Cleanup"
    echo "  - System cache files in /Library/Caches/"
    echo "  - User cache files in ~/Library/Caches/"
    echo "  - System logs in /Library/Logs/"
    echo "  - User logs in ~/Library/Logs/"
    echo "  - Diagnostic reports in /Library/Logs/DiagnosticReports/ and ~/Library/Logs/DiagnosticReports/"
    echo "  - Temporary files in /private/var/tmp/ and /tmp/"
    echo "  - macOS Software Update cache in /Library/Updates/"
    echo "  - QuickLook thumbnail cache"
    echo "  - Files in ~/.Trash/"
    echo "  - Time Machine local snapshots"
    echo "  - System memory cache"

    section_header "Application Cleanup"
    echo "  - Safari cache older than ${DAYS_TO_KEEP} days"
    echo "  - Spotify cache older than ${DAYS_TO_KEEP} days"
    echo "  - VS Code / Cursor cached data"
    echo "  - Chrome/Slack/Discord cache"

    section_header "Developer Tools Cleanup"
    echo "  - Xcode derived data, archives, and unavailable simulators"
    echo "  - npm + yarn cache"
    echo "  - Homebrew cache + autoremove"
    echo "  - pip / conda cache (if installed)"
    echo "  - Go module + build cache (if installed)"
    echo "  - Rust/Cargo registry cache (if present)"
    echo "  - Gradle + Maven cache (if present)"
    echo "  - Ruby gems cleanup (if installed)"
    echo "  - Composer cache (if installed)"
    echo "  - Docker unused images, containers, and build cache (local Unix context only)"

    if command -v brew >/dev/null 2>&1; then
        section_header "Homebrew Dry Run Details"
        echo "Running: brew cleanup --dry-run --prune=${DAYS_TO_KEEP}"
        brew cleanup --dry-run --prune=${DAYS_TO_KEEP}

        echo ""
        echo "Running: brew autoremove --dry-run"
        brew autoremove --dry-run
    fi

    echo ""
    echo -e "${DIM}Tip: Run with --analyze for a detailed size breakdown.${NC}"
    exit 0
fi

# ============================================================================
# Main Cleanup
# ============================================================================

# Get initial disk space
free_storage=$(df -k / | awk 'NR==2 {print $4}')
total_storage=$(df -k / | awk 'NR==2 {print $2}')
free_storage_gb=$(echo "scale=2; $free_storage / 1024 / 1024" | bc)
total_storage_gb=$(echo "scale=2; $total_storage / 1024 / 1024" | bc)

echo ""
echo -e "${BOLD}cleanmac${NC} — macOS cleanup utility"
echo -e "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "Free storage: ${BOLD}$free_storage_gb Gi${NC} / Total: $total_storage_gb Gi"
echo -e "Keeping files newer than ${BOLD}${DAYS_TO_KEEP} days${NC}"
echo ""

echo "Requesting sudo permissions..."
sudo -v

# Keep sudo alive in background
while true; do sudo -n true; sleep 60; kill -0 "$$" || exit; done 2>/dev/null &

# ────────────────────────────────────────────────────────────────────────────
section_header "System Cleanup"
# ────────────────────────────────────────────────────────────────────────────

# System cache cleanup
if ask_confirmation "Clear system cache files"; then
    subsection "Clearing system cache files older than ${DAYS_TO_KEEP} days..."
    sudo find /Library/Caches/* -type f -mtime +${DAYS_TO_KEEP} \( ! -path "/Library/Caches/com.apple.amsengagementd.classicdatavault" \
                                                   ! -path "/Library/Caches/com.apple.aned" \
                                                   ! -path "/Library/Caches/com.apple.aneuserd" \
                                                   ! -path "/Library/Caches/com.apple.iconservices.store" \) \
        -exec rm {} \; -print 2>/dev/null || warn "Skipped restricted files in system cache."
    success "System cache cleaned."
else
    skip "Skipped system cache cleanup."
fi

# User cache cleanup
if ask_confirmation "Clear user cache files"; then
    subsection "Clearing user cache files older than ${DAYS_TO_KEEP} days..."
    find ~/Library/Caches/* -type f -mtime +${DAYS_TO_KEEP} -exec rm -f {} \; -print 2>/dev/null || warn "Error clearing user cache."
    success "User cache cleaned."
else
    skip "Skipped user cache cleanup."
fi

# System logs cleanup
if ask_confirmation "Clear system logs"; then
    subsection "Removing system logs older than ${DAYS_TO_KEEP} days..."
    sudo find /Library/Logs -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || warn "Skipped restricted files in system logs."
    success "System logs cleaned."
else
    skip "Skipped system logs cleanup."
fi

# User logs cleanup
if ask_confirmation "Clear user logs"; then
    subsection "Removing user logs older than ${DAYS_TO_KEEP} days..."
    find ~/Library/Logs -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || warn "Error clearing user logs."
    success "User logs cleaned."
else
    skip "Skipped user logs cleanup."
fi

# Diagnostic reports
if ask_confirmation "Clear diagnostic reports"; then
    subsection "Removing diagnostic reports..."
    sudo rm -rf /Library/Logs/DiagnosticReports/* 2>/dev/null || true
    rm -rf ~/Library/Logs/DiagnosticReports/* 2>/dev/null || true
    success "Diagnostic reports cleaned."
else
    skip "Skipped diagnostic reports cleanup."
fi

# Temporary files cleanup
if ask_confirmation "Clear temporary files"; then
    subsection "Clearing temporary files older than ${DAYS_TO_KEEP} days..."
    sudo find /private/var/tmp/* -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || warn "Skipped restricted files in system tmp."
    find /tmp/* -type f -mtime +${DAYS_TO_KEEP} ! -path "/tmp/tmp-mount-*" -exec rm {} \; -print 2>/dev/null || warn "Skipped restricted tmp files."
    success "Temporary files cleaned."
else
    skip "Skipped temporary files cleanup."
fi

# QuickLook cache
if ask_confirmation "Reset QuickLook thumbnail cache"; then
    subsection "Resetting QuickLook cache..."
    qlmanage -r cache 2>/dev/null || warn "Error resetting QuickLook cache."
    success "QuickLook cache reset."
else
    skip "Skipped QuickLook cache cleanup."
fi

# macOS Software Update cache
if [ -d "/Library/Updates" ]; then
    update_size=$(dir_size /Library/Updates)
    if ask_confirmation "Clear macOS Software Update cache ($update_size)"; then
        subsection "Clearing Software Update cache..."
        sudo rm -rf /Library/Updates/* 2>/dev/null || warn "Error clearing Software Update cache."
        success "Software Update cache cleaned."
    else
        skip "Skipped Software Update cache cleanup."
    fi
fi

# Trash cleanup
if ask_confirmation "Empty Trash"; then
    subsection "Emptying Trash (files older than ${DAYS_TO_KEEP} days)..."
    find ~/.Trash -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || warn "Error cleaning Trash."
    find ~/.Trash -type d -empty -delete 2>/dev/null || true
    success "Trash cleaned."
else
    skip "Skipped Trash cleanup."
fi

# Time Machine local snapshots
if command -v tmutil >/dev/null 2>&1; then
    snapshots=$(tmutil listlocalsnapshots / 2>/dev/null)
    snapshot_count=$(echo "$snapshots" | grep -c "com.apple.TimeMachine" 2>/dev/null || echo "0")
    if [ "$snapshot_count" -gt 0 ]; then
        if ask_confirmation "Delete $snapshot_count Time Machine local snapshot(s)"; then
            subsection "Deleting Time Machine local snapshots..."
            while IFS= read -r snapshot; do
                snap_date="${snapshot#com.apple.TimeMachine.}"
                if [ -n "$snap_date" ]; then
                    sudo tmutil deletelocalsnapshots "$snap_date" 2>/dev/null || warn "Failed to delete snapshot: $snap_date"
                fi
            done <<< "$snapshots"
            success "Time Machine snapshots deleted."
        else
            skip "Skipped Time Machine snapshot cleanup."
        fi
    fi
fi

# System memory cleanup
if ask_confirmation "Purge system memory cache"; then
    subsection "Purging system memory cache..."
    sudo purge || warn "Error purging system memory."
    success "Memory cache purged."
else
    skip "Skipped system memory cleanup."
fi

# ────────────────────────────────────────────────────────────────────────────
section_header "Application Cleanup"
# ────────────────────────────────────────────────────────────────────────────

# Safari cache cleanup
if ask_confirmation "Clear Safari caches"; then
    subsection "Cleaning Safari caches..."
    find ~/Library/Safari/LocalStorage -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || true
    find ~/Library/Safari/WebKit/MediaCache -type f -exec rm {} \; -print 2>/dev/null || true
    success "Safari cache cleaned."
else
    skip "Skipped Safari cache cleanup."
fi

# Spotify cache cleanup
if [ -d ~/Library/Application\ Support/Spotify/PersistentCache ]; then
    if ask_confirmation "Clear Spotify cache"; then
        subsection "Cleaning Spotify cache..."
        find ~/Library/Application\ Support/Spotify/PersistentCache/Storage -type f -mtime +${DAYS_TO_KEEP} -exec rm {} \; -print 2>/dev/null || true
        success "Spotify cache cleaned."
    else
        skip "Skipped Spotify cache cleanup."
    fi
fi

# VS Code / Cursor cache
for app_name in "Code" "Cursor"; do
    app_support=~/Library/Application\ Support/${app_name}
    if [ -d "$app_support" ]; then
        cache_size_kb=0
        for cache_dir in Cache CachedData CachedExtensions CachedExtensionVSIXs; do
            cache_size_kb=$((cache_size_kb + $(dir_size_kb "$app_support/$cache_dir")))
        done
        if [ "$cache_size_kb" -gt 0 ]; then
            cache_human=$(echo "scale=1; $cache_size_kb / 1024" | bc)
            if ask_confirmation "Clear ${app_name} cached data (~${cache_human} Mi)"; then
                subsection "Cleaning ${app_name} cache..."
                for cache_dir in Cache CachedData CachedExtensions CachedExtensionVSIXs; do
                    clean_all_files "$app_support/$cache_dir"
                done
                success "${app_name} cache cleaned."
            else
                skip "Skipped ${app_name} cache cleanup."
            fi
        fi
    fi
done

# Chrome / Brave / Edge / Arc cache
declare -A browser_paths=(
    ["Google Chrome"]="$HOME/Library/Application Support/Google/Chrome"
    ["Brave"]="$HOME/Library/Application Support/BraveSoftware/Brave-Browser"
    ["Microsoft Edge"]="$HOME/Library/Application Support/Microsoft Edge"
    ["Arc"]="$HOME/Library/Application Support/Arc"
)
for browser in "${!browser_paths[@]}"; do
    browser_path="${browser_paths[$browser]}"
    if [ -d "$browser_path" ]; then
        browser_cache_kb=0
        for cache_dir in "$browser_path"/*/Service\ Worker/CacheStorage "$browser_path"/*/GPUCache "$browser_path"/GrShaderCache; do
            browser_cache_kb=$((browser_cache_kb + $(dir_size_kb "$cache_dir")))
        done
        if [ "$browser_cache_kb" -gt 1024 ]; then
            browser_human=$(echo "scale=1; $browser_cache_kb / 1024" | bc)
            if ask_confirmation "Clear ${browser} cache (~${browser_human} Mi)"; then
                subsection "Cleaning ${browser} cache..."
                for cache_dir in "$browser_path"/*/Service\ Worker/CacheStorage "$browser_path"/*/GPUCache "$browser_path"/GrShaderCache; do
                    clean_all_files "$cache_dir"
                done
                success "${browser} cache cleaned."
            else
                skip "Skipped ${browser} cache cleanup."
            fi
        fi
    fi
done

# Slack cache
if [ -d ~/Library/Application\ Support/Slack ]; then
    slack_cache_kb=$(($(dir_size_kb ~/Library/Application\ Support/Slack/Cache) + $(dir_size_kb ~/Library/Application\ Support/Slack/Service\ Worker/CacheStorage)))
    if [ "$slack_cache_kb" -gt 1024 ]; then
        slack_human=$(echo "scale=1; $slack_cache_kb / 1024" | bc)
        if ask_confirmation "Clear Slack cache (~${slack_human} Mi)"; then
            subsection "Cleaning Slack cache..."
            clean_all_files ~/Library/Application\ Support/Slack/Cache
            clean_all_files ~/Library/Application\ Support/Slack/Service\ Worker/CacheStorage
            success "Slack cache cleaned."
        else
            skip "Skipped Slack cache cleanup."
        fi
    fi
fi

# Discord cache
if [ -d ~/Library/Application\ Support/discord ]; then
    discord_kb=$(dir_size_kb ~/Library/Application\ Support/discord/Cache)
    if [ "$discord_kb" -gt 1024 ]; then
        discord_human=$(echo "scale=1; $discord_kb / 1024" | bc)
        if ask_confirmation "Clear Discord cache (~${discord_human} Mi)"; then
            subsection "Cleaning Discord cache..."
            clean_all_files ~/Library/Application\ Support/discord/Cache
            success "Discord cache cleaned."
        else
            skip "Skipped Discord cache cleanup."
        fi
    fi
fi

# ────────────────────────────────────────────────────────────────────────────
section_header "Developer Tools Cleanup"
# ────────────────────────────────────────────────────────────────────────────

# Xcode cleanup
if ask_confirmation "Clear Xcode derived data, archives, and simulators"; then
    subsection "Cleaning Xcode derived data..."
    rm -rf ~/Library/Developer/Xcode/DerivedData/* 2>/dev/null || true
    rm -rf ~/Library/Developer/Xcode/Archives/* 2>/dev/null || true

    if command -v xcrun >/dev/null 2>&1; then
        subsection "Removing unavailable Xcode simulators..."
        xcrun simctl delete unavailable 2>/dev/null || true

        subsection "Cleaning CoreSimulator caches..."
        rm -rf ~/Library/Developer/CoreSimulator/Caches/* 2>/dev/null || true
    fi
    success "Xcode data cleaned."
else
    skip "Skipped Xcode cleanup."
fi

# Homebrew cleanup
if command -v brew >/dev/null 2>&1; then
    if ask_confirmation "Run Homebrew cleanup (full cache purge)"; then
        subsection "Running Homebrew cleanup..."
        brew cleanup --prune=${DAYS_TO_KEEP} || warn "Homebrew cleanup encountered an error."
        brew autoremove || warn "Homebrew autoremove encountered an error."

        subsection "Purging Homebrew download cache..."
        rm -rf "$(brew --cache)"/* 2>/dev/null || warn "Error clearing Homebrew cache."
        success "Homebrew cleaned."
    else
        skip "Skipped Homebrew cleanup."
    fi
fi

# npm cache
if command -v npm >/dev/null 2>&1; then
    npm_cache_size=$(dir_size "$(npm config get cache 2>/dev/null)")
    if ask_confirmation "Clean npm cache ($npm_cache_size)"; then
        subsection "Cleaning npm cache..."
        npm cache clean --force 2>/dev/null || warn "Error cleaning npm cache."
        success "npm cache cleaned."
    else
        skip "Skipped npm cache cleanup."
    fi
fi

# yarn cache
if command -v yarn >/dev/null 2>&1; then
    yarn_cache_size=$(dir_size "$(yarn cache dir 2>/dev/null)")
    if ask_confirmation "Clean yarn cache ($yarn_cache_size)"; then
        subsection "Cleaning yarn cache..."
        yarn cache clean 2>/dev/null || warn "Error cleaning yarn cache."
        success "yarn cache cleaned."
    else
        skip "Skipped yarn cache cleanup."
    fi
fi

# pnpm cache
if command -v pnpm >/dev/null 2>&1; then
    if ask_confirmation "Clean pnpm store"; then
        subsection "Cleaning pnpm store..."
        pnpm store prune 2>/dev/null || warn "Error cleaning pnpm store."
        success "pnpm store cleaned."
    else
        skip "Skipped pnpm store cleanup."
    fi
fi

# pip cache
if command -v pip3 >/dev/null 2>&1; then
    pip_cache_size=$(dir_size "$(pip3 cache dir 2>/dev/null)")
    if ask_confirmation "Clear pip cache ($pip_cache_size)"; then
        subsection "Cleaning pip cache..."
        pip3 cache purge 2>/dev/null || warn "Error cleaning pip cache."
        success "pip cache cleaned."
    else
        skip "Skipped pip cache cleanup."
    fi
fi

# conda cache
if command -v conda >/dev/null 2>&1; then
    if ask_confirmation "Clear conda cache"; then
        subsection "Cleaning conda cache..."
        conda clean --all -y 2>/dev/null || warn "Error cleaning conda cache."
        success "conda cache cleaned."
    else
        skip "Skipped conda cache cleanup."
    fi
fi

# Go cache
if command -v go >/dev/null 2>&1; then
    go_mod_size=$(dir_size "$(go env GOMODCACHE 2>/dev/null)")
    go_build_size=$(dir_size "$(go env GOCACHE 2>/dev/null)")
    if ask_confirmation "Clear Go module cache ($go_mod_size) + build cache ($go_build_size)"; then
        subsection "Cleaning Go caches..."
        go clean -modcache 2>/dev/null || warn "Error cleaning Go module cache."
        go clean -cache 2>/dev/null || warn "Error cleaning Go build cache."
        success "Go caches cleaned."
    else
        skip "Skipped Go cache cleanup."
    fi
fi

# Rust/Cargo cache
if [ -d ~/.cargo/registry ]; then
    cargo_size=$(dir_size ~/.cargo/registry)
    if ask_confirmation "Clear Cargo registry cache ($cargo_size)"; then
        subsection "Cleaning Cargo registry cache..."
        rm -rf ~/.cargo/registry/cache/* 2>/dev/null || true
        rm -rf ~/.cargo/registry/src/* 2>/dev/null || true
        rm -rf ~/.cargo/git/checkouts/* 2>/dev/null || true
        success "Cargo cache cleaned."
    else
        skip "Skipped Cargo cache cleanup."
    fi
fi

# Gradle cache
if [ -d ~/.gradle/caches ]; then
    gradle_size=$(dir_size ~/.gradle/caches)
    if ask_confirmation "Clear Gradle cache ($gradle_size)"; then
        subsection "Cleaning Gradle cache..."
        clean_old_files ~/.gradle/caches
        success "Gradle cache cleaned."
    else
        skip "Skipped Gradle cache cleanup."
    fi
fi

# Maven cache
if [ -d ~/.m2/repository ]; then
    maven_size=$(dir_size ~/.m2/repository)
    if ask_confirmation "Clear Maven local repository ($maven_size)"; then
        subsection "Cleaning Maven repository..."
        clean_old_files ~/.m2/repository
        success "Maven cache cleaned."
    else
        skip "Skipped Maven cache cleanup."
    fi
fi

# Ruby gems
if command -v gem >/dev/null 2>&1; then
    if ask_confirmation "Cleanup old Ruby gem versions"; then
        subsection "Cleaning old gem versions..."
        gem cleanup 2>/dev/null || warn "Error cleaning gems."
        success "Ruby gems cleaned."
    else
        skip "Skipped Ruby gems cleanup."
    fi
fi

# Composer cache
if command -v composer >/dev/null 2>&1; then
    composer_cache_size=$(dir_size "$(composer config --global cache-dir 2>/dev/null)")
    if ask_confirmation "Clear Composer cache ($composer_cache_size)"; then
        subsection "Cleaning Composer cache..."
        composer clear-cache 2>/dev/null || warn "Error cleaning Composer cache."
        success "Composer cache cleaned."
    else
        skip "Skipped Composer cache cleanup."
    fi
fi

# Docker cleanup
if command -v docker >/dev/null 2>&1; then
    if ask_confirmation "Clean Docker unused data"; then
        subsection "Checking Docker context..."
        if ! current_context=$(docker context show 2>/dev/null); then
            warn "Unable to determine Docker context; skipping cleanup."
        else
            if endpoint=$(docker context inspect "$current_context" --format '{{.Endpoints.docker.Host}}' 2>/dev/null); then
                if [[ "$endpoint" == unix://* ]]; then
                    subsection "Cleaning unused Docker data..."
                    docker system prune -f 2>/dev/null || warn "Error cleaning Docker system."
                    subsection "Pruning Docker build cache..."
                    docker builder prune -f 2>/dev/null || warn "Error cleaning Docker build cache."
                    success "Docker cleaned."
                else
                    warn "Docker is using a remote context ($endpoint), skipping cleanup."
                fi
            else
                warn "Unable to inspect Docker context; skipping cleanup to avoid potential remote connection."
            fi
        fi
    else
        skip "Skipped Docker cleanup."
    fi
fi

# ============================================================================
# Summary
# ============================================================================

echo ""
echo -e "${DIM}━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━${NC}"
echo -e "${BOLD}After cleanup:${NC}"

# Get disk space
free_storage_final=$(df -k / | awk 'NR==2 {print $4}')
total_storage_final=$(df -k / | awk 'NR==2 {print $2}')
free_storage_final_gb=$(echo "scale=2; $free_storage_final / 1024 / 1024" | bc)
total_storage_final_gb=$(echo "scale=2; $total_storage_final / 1024 / 1024" | bc)

echo -e "Free storage: ${BOLD}$free_storage_final_gb Gi${NC} / Total: $total_storage_final_gb Gi"

# Calculate the difference in kilobytes
free_storage_diff_kb=$((free_storage_final - free_storage))

# If the difference is negative, set it to 0
if [ "$free_storage_diff_kb" -lt 0 ]; then
    free_storage_diff_kb=0
fi

# Determine appropriate unit for the difference
if [ "$free_storage_diff_kb" -ge $((1024 * 1024)) ]; then
    free_storage_diff_gb=$(echo "scale=2; $free_storage_diff_kb / 1024 / 1024" | bc)
    echo -e "${GREEN}Space freed: $free_storage_diff_gb Gi${NC}"
elif [ "$free_storage_diff_kb" -ge 1024 ]; then
    free_storage_diff_mb=$(echo "scale=2; $free_storage_diff_kb / 1024" | bc)
    echo -e "${GREEN}Space freed: $free_storage_diff_mb Mi${NC}"
else
    echo -e "${GREEN}Space freed: $free_storage_diff_kb Ki${NC}"
fi

echo ""
echo -e "${GREEN}✓ Cleanup complete!${NC}"
echo ""
