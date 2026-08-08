#!/usr/bin/env python3
"""CleanMac's interactive terminal UI and safe weekly cleanup engine."""

from __future__ import annotations

import argparse
import curses
import os
import shutil
import subprocess
import time
from dataclasses import dataclass
from typing import Optional
from pathlib import Path


HOME = Path.home()
CODE_ROOT = HOME / "code"


@dataclass
class Entry:
    label: str
    path: Optional[Path]
    size: int
    action: str
    safe: bool = True
    selected: bool = False


@dataclass
class ActionResult:
    label: str
    estimated_size: int
    reclaimed: int
    ok: bool
    detail: str


def du_bytes(path: Path) -> int:
    if not path.exists() and not path.is_symlink():
        return 0
    try:
        result = subprocess.run(["du", "-sk", str(path)], capture_output=True, text=True, timeout=180)
        if result.returncode == 0 and result.stdout.strip():
            return int(result.stdout.split()[0]) * 1024
    except (OSError, ValueError, subprocess.TimeoutExpired):
        pass
    return 0


def human(size: int) -> str:
    value = float(size)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if value < 1024 or unit == "TB":
            return f"{value:.1f} {unit}" if unit != "B" else f"{int(value)} B"
        value /= 1024
    return "0 B"


def human_precise(size: int) -> str:
    value = float(size)
    for unit in ("B", "KB", "MB", "GB", "TB"):
        if value < 1024 or unit == "TB":
            digits = 0 if unit == "B" else 2
            return f"{value:.{digits}f} {unit}"
        value /= 1024
    return "0 B"


def setup_colors() -> None:
    if not curses.has_colors():
        return
    curses.start_color()
    try:
        curses.use_default_colors()
    except curses.error:
        pass
    colors = [
        (1, curses.COLOR_CYAN, -1),
        (2, curses.COLOR_MAGENTA, -1),
        (3, curses.COLOR_GREEN, -1),
        (4, curses.COLOR_YELLOW, -1),
        (5, curses.COLOR_RED, -1),
        (6, curses.COLOR_BLUE, -1),
    ]
    for pair, foreground, background in colors:
        try:
            curses.init_pair(pair, foreground, background)
        except curses.error:
            pass


def run(command: list[str], timeout: int = 120) -> tuple[bool, str]:
    try:
        result = subprocess.run(command, text=True, capture_output=True, timeout=timeout)
        output = (result.stdout + result.stderr).strip()
        return result.returncode == 0, output
    except (OSError, subprocess.TimeoutExpired) as exc:
        return False, str(exc)


def clear_contents(path: Path) -> tuple[bool, str]:
    if not path.exists() or not path.is_dir():
        return False, "path not found"
    errors = []
    for child in path.iterdir():
        try:
            if child.is_dir() and not child.is_symlink():
                shutil.rmtree(child)
            else:
                child.unlink()
        except OSError as exc:
            errors.append(f"{child.name}: {exc}")
    return not errors, "; ".join(errors[:3])


def remove_tree(path: Path) -> tuple[bool, str]:
    try:
        if path.is_dir() and not path.is_symlink():
            shutil.rmtree(path)
        elif path.exists() or path.is_symlink():
            path.unlink()
        return True, "removed"
    except OSError as exc:
        return False, str(exc)


def free_bytes() -> int:
    return shutil.disk_usage("/").free


def report_dir() -> Path:
    path = HOME / "Library/Application Support/CleanMac/reports"
    path.mkdir(parents=True, exist_ok=True)
    return path


def write_report(mode: str, started: float, before: int, after: int, results: list[ActionResult]) -> Path:
    timestamp = time.strftime("%Y-%m-%d %H:%M:%S")
    stamp = time.strftime("%Y%m%d-%H%M%S")
    reclaimed = max(0, after - before)
    report = report_dir() / f"cleanup-{stamp}.md"
    lines = [
        "# CleanMac Cleanup Report",
        "",
        f"- Date: `{timestamp}`",
        f"- Mode: `{mode}`",
        f"- Free before: **{human_precise(before)}**",
        f"- Free after: **{human_precise(after)}**",
        f"- Storage recovered: **{human_precise(reclaimed)}**",
        "",
        "## Actions",
        "",
        "| Status | Action | Candidate size | Recovered during action | Detail |",
        "|---|---|---:|---:|---|",
    ]
    if not results:
        lines.append("| — | No cleanup action was needed | 0 B | 0 B | — |")
    for result in results:
        status = "OK" if result.ok else "FAILED"
        detail = result.detail.replace("|", "\\|").replace("\n", " ")[:180]
        lines.append(
            f"| {status} | {result.label} | {human_precise(result.estimated_size)} | "
            f"{human_precise(result.reclaimed)} | {detail or '—'} |"
        )
    lines.extend(["", "> The recovered amount is measured from filesystem free space. APFS, open files, and delayed cleanup can make it differ from the sum of individual candidates.", ""])
    report.write_text("\n".join(lines), encoding="utf-8")
    (report_dir() / "last-report.md").write_text("\n".join(lines), encoding="utf-8")
    old_reports = sorted(report_dir().glob("cleanup-*.md"), reverse=True)[20:]
    for old_report in old_reports:
        try:
            old_report.unlink()
        except OSError:
            pass
    return report


def project_generated_entries(include_info: bool = True) -> list[Entry]:
    entries: list[Entry] = []
    if not CODE_ROOT.is_dir():
        return entries
    try:
        roots = list(CODE_ROOT.iterdir())
    except OSError:
        return entries
    generated_names = {".next", "dist", ".turbo", ".vite", "coverage", "__pycache__"}
    informational_names = {"node_modules", ".git", ".venv", "venv", "backups_local", ".deploy-backups"}
    for current, dirs, _ in os.walk(CODE_ROOT):
        current_path = Path(current)
        dirs[:] = [name for name in dirs if name not in {".pnpm", "Library"}]
        for name in list(dirs):
            target = current_path / name
            if name in generated_names:
                size = du_bytes(target)
                if size:
                    entries.append(Entry(str(target.relative_to(CODE_ROOT)), target, size, "remove_tree"))
                dirs.remove(name)
            elif include_info and name in informational_names:
                size = du_bytes(target)
                if size:
                    entries.append(Entry(str(target.relative_to(CODE_ROOT)), target, size, "info", safe=False))
                dirs.remove(name)
    return entries


def scan(include_info: bool = True) -> list[Entry]:
    entries: list[Entry] = []

    # Contents are regenerated by their owning application.
    cache_paths = [("macOS user caches", HOME / "Library/Caches")]
    chrome = HOME / "Library/Application Support/Google/Chrome"
    for profile in chrome.glob("*"):
        if profile.is_dir():
            cache_paths.extend([
                (f"Chrome {profile.name} service cache", profile / "Service Worker/CacheStorage"),
                (f"Chrome {profile.name} GPU cache", profile / "GPUCache"),
            ])
    cache_paths.extend(
        [
            ("Chrome on-device AI model", chrome / "OptGuideOnDeviceModel"),
            ("Chrome classifier model", chrome / "OptGuideOnDeviceClassifierModel"),
            ("Chrome screen AI model", chrome / "screen_ai"),
            ("Chrome optimization model", chrome / "optimization_guide_model_store"),
        ]
    )
    edge = HOME / "Library/Application Support/Microsoft Edge"
    for profile in edge.glob("*"):
        if profile.is_dir():
            cache_paths.extend([
                (f"Edge {profile.name} service cache", profile / "Service Worker/CacheStorage"),
                (f"Edge {profile.name} GPU cache", profile / "GPUCache"),
            ])
    cache_paths.extend(
        [
            ("Edge component cache", edge / "component_crx_cache"),
            ("Edge provenance cache", edge / "ProvenanceData"),
            ("Claude cache", HOME / "Library/Application Support/Claude/Cache"),
            ("Claude code cache", HOME / "Library/Application Support/Claude/Code Cache"),
            ("Telegram media cache", HOME / "Library/Application Support/Telegram Desktop/tdata/user_data/media_cache"),
            ("Spotify cache", HOME / "Library/Application Support/Spotify/PersistentCache"),
            ("Wallpaper aerial cache", HOME / "Library/Application Support/com.apple.wallpaper/aerials"),
        ]
    )
    for label, path in cache_paths:
        size = du_bytes(path)
        if size:
            entries.append(Entry(label, path, size, "clear_contents"))

    command_caches = [
        ("pnpm global store (prune)", "pnpm"),
        ("npm cache", "npm"),
        ("uv cache", "uv"),
        ("Homebrew cache", "brew"),
        ("Docker unused data", "docker"),
    ]
    for label, command in command_caches:
        if shutil.which(command):
            entries.append(Entry(label, None, 0, f"command:{command}"))

    entries.extend(project_generated_entries(include_info=include_info))
    entries.sort(key=lambda item: item.size, reverse=True)
    return entries


def perform(entry: Entry) -> tuple[bool, str]:
    if entry.action == "clear_contents" and entry.path:
        return clear_contents(entry.path)
    if entry.action == "remove_tree" and entry.path:
        return remove_tree(entry.path)
    if entry.action == "command:pnpm":
        return run(["pnpm", "store", "prune"])
    if entry.action == "command:npm":
        return run(["npm", "cache", "clean", "--force"])
    if entry.action == "command:uv":
        return run(["uv", "cache", "clean"])
    if entry.action == "command:brew":
        return run(["brew", "cleanup", "--prune=7"], timeout=300)
    if entry.action == "command:docker":
        ok1, out1 = run(["docker", "system", "prune", "-f"], timeout=300)
        ok2, out2 = run(["docker", "builder", "prune", "-f"], timeout=300)
        return ok1 and ok2, "\n".join(part for part in (out1, out2) if part)
    return False, "unsupported action"


def safe_cleanup() -> int:
    """Run only repeatable, non-volume cleanup suitable for a launch agent."""
    entries = scan(include_info=False)
    safe_actions = {"clear_contents", "command:pnpm", "command:npm", "command:uv", "command:brew", "command:docker"}
    failures = 0
    results: list[ActionResult] = []
    started = time.time()
    before = free_bytes()
    for entry in entries:
        if entry.action not in safe_actions:
            continue
        entry_before = free_bytes()
        ok, _ = perform(entry)
        entry_after = free_bytes()
        results.append(ActionResult(entry.label, entry.size, max(0, entry_after - entry_before), ok, "completed" if ok else "command failed"))
        if not ok:
            failures += 1
    write_report("weekly-safe", started, before, free_bytes(), results)
    return 1 if failures else 0


def draw(stdscr: "curses._CursesWindow", entries: list[Entry], cursor: int, message: str) -> None:
    stdscr.erase()
    height, width = stdscr.getmaxyx()
    free = shutil.disk_usage("/").free
    title_attr = curses.color_pair(1) | curses.A_BOLD
    cat_attr = curses.color_pair(2) | curses.A_BOLD
    stdscr.addnstr(0, 0, f"CleanMac TUI  ::  free {human(free)}", width - 1, title_attr)
    stdscr.addnstr(1, 0, "[space] select  [a] all safe  [c] clean  [r] rescan  [q] quit", width - 1, curses.color_pair(6) | curses.A_BOLD)
    if message:
        stdscr.addnstr(2, 0, message, width - 1, curses.color_pair(3) | curses.A_BOLD)
    mood = "purrfect" if free >= 20 * 1024**3 else "the cat sees a tight disk"
    cat_x = max(0, width - 16)
    for row, art in enumerate((" /\\_/\\", "( o.o )", " > ^ <")):
        if row < height:
            stdscr.addnstr(row, cat_x, art, max(0, width - cat_x - 1), cat_attr)
    start = 4
    visible = max(1, height - start - 1)
    offset = max(0, min(cursor - visible + 1, max(0, len(entries) - visible)))
    for row, index in enumerate(range(offset, min(offset + visible, len(entries)))):
        entry = entries[index]
        marker = "✓" if entry.selected else " "
        size = human(entry.size) if entry.size else "action"
        suffix = "SAFE" if entry.safe else "INFO"
        line = f"[{marker}] {size:>10}  {entry.label}  ({suffix})"
        if index == cursor:
            attr = curses.A_REVERSE | curses.color_pair(6)
        elif entry.safe:
            attr = curses.color_pair(3)
        else:
            attr = curses.color_pair(4)
        stdscr.addnstr(start + row, 0, line, width - 1, attr)
    if len(entries) > visible:
        footer = f"Showing {offset + 1}-{min(offset + visible, len(entries))}/{len(entries)}  •  {mood}"
        stdscr.addnstr(height - 1, 0, footer, width - 1, curses.color_pair(2) | curses.A_DIM)
    elif height > 0:
        stdscr.addnstr(height - 1, 0, f"{len(entries)} candidates  •  {mood}", width - 1, curses.color_pair(2) | curses.A_DIM)
    stdscr.refresh()


def tui() -> int:
    state = {"entries": scan(), "cursor": 0, "message": ""}

    def loop(stdscr: "curses._CursesWindow") -> int:
        curses.curs_set(0)
        stdscr.keypad(True)
        setup_colors()
        while True:
            entries = state["entries"]
            draw(stdscr, entries, state["cursor"], state["message"])
            key = stdscr.getch()
            if key in (ord("q"), ord("Q")):
                return 0
            if key in (ord("r"), ord("R")):
                state["entries"] = scan()
                state["message"] = "Rescanned."
                continue
            if key in (curses.KEY_UP, ord("k")):
                state["cursor"] = max(0, state["cursor"] - 1)
                continue
            if key in (curses.KEY_DOWN, ord("j")):
                state["cursor"] = min(max(0, len(entries) - 1), state["cursor"] + 1)
                continue
            if key == ord(" ") and entries:
                if entries[state["cursor"]].safe:
                    entries[state["cursor"]].selected = not entries[state["cursor"]].selected
                continue
            if key in (ord("a"), ord("A")):
                for entry in entries:
                    entry.selected = entry.safe and entry.action.startswith(("clear_contents", "command:"))
                state["message"] = "Selected safe cleanup actions."
                continue
            if key in (ord("c"), ord("C")):
                selected = [entry for entry in entries if entry.selected]
                if not selected:
                    state["message"] = "Nothing selected."
                    continue
                failures = 0
                results: list[ActionResult] = []
                started = time.time()
                before = free_bytes()
                for entry in selected:
                    entry_before = free_bytes()
                    ok, detail = perform(entry)
                    entry_after = free_bytes()
                    results.append(ActionResult(entry.label, entry.size, max(0, entry_after - entry_before), ok, detail or "completed"))
                    failures += 0 if ok else 1
                    entry.selected = False
                report = write_report("tui-manual", started, before, free_bytes(), results)
                state["entries"] = scan()
                state["message"] = ("Cleanup complete; report: " + str(report)) if not failures else f"Cleanup finished with {failures} failure(s); report saved."
        return 0

    return curses.wrapper(loop)


def main() -> int:
    parser = argparse.ArgumentParser(description="CleanMac interactive TUI")
    parser.add_argument("--safe-cleanup", action="store_true", help="run repeatable cleanup without opening TUI")
    parser.add_argument("--quiet", action="store_true", help="suppress normal output")
    args = parser.parse_args()
    if args.safe_cleanup:
        return safe_cleanup()
    return tui()


if __name__ == "__main__":
    raise SystemExit(main())
