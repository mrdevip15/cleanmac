# cleanmac
Clean your macOS with a script, not an expensive app

## Overview
`cleanmac.sh` is a shell script designed to help you clean up unnecessary files on your macOS system. It removes cache files, logs, temporary files, and more, freeing up valuable disk space and improving system performance. Especially useful for developers with limited SSD space.

## Features

### System Cleanup
- Removes system and user cache files
- Cleans application and system logs
- Clears temporary files
- Empties Trash
- Cleans Safari caches
- Removes QuickLook thumbnail cache
- Clears macOS Software Update cache
- Deletes Time Machine local snapshots
- Purges system memory cache
- Removes diagnostic/crash reports

### Developer Tools Cleanup
- **node_modules** — Never scans for or removes `node_modules` directories
- **Xcode** — Cleans derived data, archives, and removes unavailable simulators
- **Homebrew** — Full cache purge, autoremove, and cleanup
- **npm / yarn / pnpm** — Clears package manager caches
- **pip / conda** — Clears Python package caches
- **Go** — Clears module and build caches
- **Rust/Cargo** — Clears registry and git checkout caches
- **Gradle / Maven** — Clears JVM build caches
- **Ruby gems** — Removes old gem versions
- **Composer** — Clears PHP dependency cache
- **Docker** — Prunes unused images, containers, and build cache (with remote context safety check; only a confirmed local Unix context is cleaned)

### Application Cleanup
- **VS Code / Cursor** — Clears cached data and extensions
- **Chrome / Brave / Edge / Arc** — Clears browser service worker and GPU caches
- **Slack** — Clears cache and service worker storage
- **Discord** — Clears cache
- **Spotify** — Clears persistent cache

### Disk Usage Analysis
Run `--analyze` to see a detailed breakdown of reclaimable space across all categories, sorted by size — without deleting anything.

## Options
```shell
Usage: cleanmac.sh [OPTIONS] [DAYS]

Clean up unnecessary macOS files.

Options:
    -h, --help      Show this help message
    -d, --dry-run   Show what would be deleted without deleting
    -y, --yes       Skip interactive confirmations and run all cleanup modules
    -a, --analyze   Analyze disk usage without deleting anything
    --all           Run all cleanup modules and auto-confirm all prompts

Arguments:
    DAYS            Number of days of cache to keep (default: 7)
```

## Installation
1. Clone the repository:
   ```shell
   git clone https://github.com/hkdobrev/cleanmac.git
   ```
2. Navigate to the script directory:
   ```shell
   cd cleanmac
   ```

## Usage
- **Analyze disk usage** (recommended first step):
  ```shell
  ./cleanmac.sh --analyze
  ```
- Run the script with default settings (7 days):
  ```shell
  ./cleanmac.sh
  ```
- Run the script and keep cache files for the last 30 days:
  ```shell
  ./cleanmac.sh 30
  ```
- Perform a dry run to see what would be deleted:
  ```shell
  ./cleanmac.sh --dry-run
  ```
- `node_modules` directories are never scanned, listed, or deleted by this script.
- Run all cleanup modules without interactive confirmations:
  ```shell
  ./cleanmac.sh --yes
  ```
- Run all cleanup modules non-interactively:
  ```shell
  ./cleanmac.sh --all
  ```
  Docker cleanup includes unused Docker data and the build cache, but only after context inspection confirms a local Unix context; otherwise it is skipped safely.

## Contributing
Contributions are welcome! Please open an issue or submit a pull request on GitHub.

## License
This project is licensed under the MIT License. See the [LICENSE](LICENSE) file for details.

## Menu bar + weekly mode

Install the native menu-bar helper and weekly safe cleanup policy:

```shell
./install.sh
```

The installer creates `CleanMac Menu.app` in `~/Applications` and two
per-user LaunchAgents. The menu-bar item starts at login. The weekly agent also
runs at login, but a state file prevents it from running more than once every
seven days. It cleans repeatable user/package-manager caches, Homebrew cache,
and Docker unused images/containers/build data. It never deletes Docker
volumes, source code, uploads, or backups.

Click the 🧹 menu-bar item and choose **Open Cleanup TUI** to inspect large
directories and cleanup candidates. `node_modules`, `.git`, virtualenvs, and
backups are displayed as `INFO` only and are not selected by the safe cleanup
shortcut.

Every manual or weekly cleanup writes a Markdown report under
`~/Library/Application Support/CleanMac/reports/`. The report records free
space before/after, filesystem-measured storage recovered, each action, its
candidate size, and failures. **View Last Report** is available from the menu
bar.

```shell
./cleanmac.sh --tui          # open the TUI directly
./cleanmac.sh --automatic    # run the safe weekly policy immediately
./install.sh --uninstall     # remove the menu-bar app and LaunchAgents
```
