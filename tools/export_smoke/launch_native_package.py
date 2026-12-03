#!/usr/bin/env python3
"""Bounded headless launch of an exported binary and its adjacent PCK."""

import argparse
import hashlib
import os
import platform
import re
import subprocess
import sys
from pathlib import Path

BOOT_MARKER = "[boot] Roadstorm Racer!"
MENU_MARKER = "[menu] main menu ready"
ENGINE_ERROR = re.compile(
    r"^\s*(?:SCRIPT ERROR|ERROR:|FATAL|Parse Error|Failed to load script)",
    re.IGNORECASE | re.MULTILINE,
)


def has_menu_boot(log: str) -> bool:
    lines = log.splitlines()
    try:
        boot = lines.index(BOOT_MARKER)
        return lines.index(MENU_MARKER, boot + 1) > boot
    except ValueError:
        return False


def launch(binary: Path, logs: Path) -> int:
    pack = binary.with_suffix(".pck")
    if not binary.is_file() or binary.stat().st_size == 0:
        print(f"Missing or empty native binary {binary}", file=sys.stderr)
        return 2
    if not pack.is_file() or pack.stat().st_size == 0:
        print(f"Missing or empty adjacent PCK {pack}", file=sys.stderr)
        return 2

    logs.mkdir(parents=True)
    environment = os.environ.copy()
    for name in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                 "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        directory = logs / "user-data" / name.lower()
        directory.mkdir(parents=True)
        environment[name] = str(directory)

    engine_log = logs / "engine.log"
    console_log = logs / "console.log"
    command = [str(binary), "--headless", "--log-file", str(engine_log),
               "--quit-after", "40"]
    print(f"Host {platform.platform()}")
    for artifact in (binary, pack):
        with artifact.open("rb") as stream:
            digest = hashlib.file_digest(stream, "sha256").hexdigest()
        print(f"SHA-256 {digest} {artifact.name}")
    try:
        with console_log.open("wb") as console:
            completed = subprocess.run(
                command, cwd=binary.parent, env=environment, stdin=subprocess.DEVNULL,
                stdout=console, stderr=subprocess.STDOUT, timeout=90, check=False,
            )
    except subprocess.TimeoutExpired:
        print("Headless launch exceeded 90 seconds", file=sys.stderr)
        return 1
    except OSError as error:
        print(f"Native launch failed to start. {error}", file=sys.stderr)
        return 1

    console_text = console_log.read_text(encoding="utf-8", errors="replace")
    engine_text = (
        engine_log.read_text(encoding="utf-8", errors="replace")
        if engine_log.is_file() else ""
    )
    if completed.returncode != 0:
        print(f"Headless launch exited with {completed.returncode}", file=sys.stderr)
        return 1
    if ENGINE_ERROR.search(engine_text) or ENGINE_ERROR.search(console_text):
        print("Engine errors were reported during boot", file=sys.stderr)
        return 1
    if not has_menu_boot(engine_text) and not has_menu_boot(console_text):
        print("Expected boot and menu-ready markers were missing", file=sys.stderr)
        return 1
    print("Exported package reached the menu and exited cleanly")
    return 0


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--binary", required=True, type=Path)
    parser.add_argument("--logs", required=True, type=Path)
    args = parser.parse_args()
    return launch(args.binary.resolve(), args.logs.resolve())


if __name__ == "__main__":
    sys.exit(main())
