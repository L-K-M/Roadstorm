#!/usr/bin/env python3
"""Bounded headless launch of an exported binary and its adjacent PCK.

Default: boot the package headless to the main menu and exit.

--journey then runs three more bounded headless processes of the same binary
with `-- --roadstorm-journey <phase>`, sharing one sandboxed user-data
directory: a one-lap scripted race that saves a profile, a fresh process that
reads the profile back, and the offline Licenses screen. Official export
templates refuse --script, so the phases are the packed self-test in
src/boot/native_journey.gd; its header says what this proves and what it does
not. The journey keeps its profile under user://native-journey/. A canary
player profile and backup planted at the game's real profile path before the
first phase must be byte-identical, with no new sibling file, after the last.

--archive takes a release archive written by tools/release_package/assemble.py
instead of --binary: it is extracted under --logs and its single game binary
(the file next to the .pck of the same stem, or the .app executable) is used.
"""

import argparse
import hashlib
import json
import os
import platform
import re
import stat
import subprocess
import sys
import zipfile
from pathlib import Path, PurePosixPath

BOOT_MARKER = "[boot] Roadstorm Racer!"
MENU_MARKER = "[menu] main menu ready"
ENGINE_ERROR = re.compile(
    r"^\s*(?:SCRIPT ERROR|ERROR:|FATAL|Parse Error|Failed to load script)",
    re.IGNORECASE | re.MULTILINE,
)
JOURNEY_FLAG = "--roadstorm-journey"
JOURNEY_PREFIX = "JOURNEY_RESULT "
JOURNEY_SCHEMA = "roadstorm.native_journey.v1"
# (phase, timeout seconds, checks the driver makes when every one passes).
# An exact count means a driver that silently skips a check fails here.
JOURNEY_PHASES = (("race-save", 600, 10), ("readback", 120, 5), ("licenses", 120, 4))
STAMPED_LICENSE_CHECKS = 1
# The game's own profile path (src/boot/main_menu.gd PROFILE_PATH; backups,
# locks and recovery markers are siblings that share this prefix). The journey
# keeps its profile under user://native-journey/ and must never touch these.
PLAYER_PROFILE = "roadstorm-profile.json"
# A valid sealed profile pair for "Canary Player": primary generation 1 and a
# newer generation 2 backup. One ProfileSession.load() on this pair promotes
# the backup and leaves .recovery-* copies (observed with the 4.7.2 editor on
# 2026-12-07), so a journey that so much as loads the player's profile fails
# the byte-identity check, as does one that creates, locks or writes it.
CANARY_DIR = Path(__file__).resolve().parent / "canary"
CANARY_PROFILE = {name: (CANARY_DIR / name).read_bytes() for name in (PLAYER_PROFILE, PLAYER_PROFILE + ".bak")}


def has_menu_boot(log: str) -> bool:
    lines = log.splitlines()
    try:
        boot = lines.index(BOOT_MARKER)
        return lines.index(MENU_MARKER, boot + 1) > boot
    except ValueError:
        return False


def adjacent_pack(binary: Path) -> Path:
    """The PCK Godot loads for this binary: the sidecar, or the .app resource."""
    if binary.parent.name == "MacOS" and binary.parent.parent.name == "Contents":
        return binary.parent.parent / "Resources" / (binary.name + ".pck")
    return binary.with_suffix(".pck")


def extract_archive(archive: Path, target: Path) -> Path:
    """Extract a release zip and return its game binary. Raises ValueError."""
    with zipfile.ZipFile(archive) as bundle:
        members = bundle.infolist()
        tops = {PurePosixPath(m.filename).parts[0] for m in members if m.filename}
        if len(tops) != 1:
            raise ValueError("expected one top directory in %s, found %d" % (archive.name, len(tops)))
        for member in members:
            name = PurePosixPath(member.filename)
            if name.is_absolute() or ".." in name.parts or "\\" in member.filename:
                raise ValueError("unsafe archive member %r" % member.filename)
            bundle.extract(member, target)
            mode = (member.external_attr >> 16) & 0o777
            if mode and os.name != "nt" and not member.is_dir():
                os.chmod(target / name, mode)
    top = target / tops.pop()
    packs = [p for p in top.glob("*.pck")] + [p for p in top.glob("*.app/Contents/Resources/*.pck")]
    if len(packs) != 1:
        raise ValueError("expected one .pck in %s, found %d" % (archive.name, len(packs)))
    pack = packs[0]
    if pack.parent == top:
        candidates = [p for p in top.iterdir() if p.is_file() and p.stem == pack.stem and p != pack]
    else:
        candidates = [pack.parent.parent / "MacOS" / pack.stem]
    if len(candidates) != 1:
        raise ValueError("expected one game binary next to %s" % pack.name)
    return candidates[0]


def sandbox_environment(logs: Path) -> dict:
    environment = os.environ.copy()
    for name in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                 "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        directory = logs / "user-data" / name.lower()
        directory.mkdir(parents=True)
        environment[name] = str(directory)
    return environment


def journey_result(text: str) -> dict | None:
    lines = [line for line in text.splitlines() if line.startswith(JOURNEY_PREFIX)]
    if len(lines) != 1:
        return None
    try:
        result = json.loads(lines[0][len(JOURNEY_PREFIX):])
    except json.JSONDecodeError:
        return None
    return result if isinstance(result, dict) else None


def game_user_dir(logs: Path) -> Path | None:
    """The game's user:// directory inside the sandbox (app_userdata/<name>)."""
    found = [path for path in (logs / "user-data").rglob("*")
             if path.is_dir() and path.parent.name == "app_userdata"]
    return found[0] if len(found) == 1 else None


def player_profile_files(user_dir: Path) -> dict[str, bytes]:
    """Every file or directory at the player's profile path or a sibling of it."""
    files = {}
    for path in sorted(user_dir.iterdir()):
        if path.name.startswith(PLAYER_PROFILE):
            files[path.name] = path.read_bytes() if path.is_file() else b"<not a regular file>"
    return files


def run_phase(binary: Path, logs: Path, environment: dict, phase: str, timeout: int,
              arguments: list[str]) -> tuple[int | None, dict | None, str | None]:
    """One bounded journey process: (exit code, JOURNEY_RESULT, failure)."""
    engine_log = logs / ("journey-%s-engine.log" % phase)
    console_log = logs / ("journey-%s.log" % phase)
    command = [str(binary), "--headless", "--log-file", str(engine_log), "--", JOURNEY_FLAG, phase, *arguments]
    try:
        with console_log.open("wb") as console:
            completed = subprocess.run(
                command, cwd=binary.parent, env=environment, stdin=subprocess.DEVNULL,
                stdout=console, stderr=subprocess.STDOUT, timeout=timeout, check=False,
            )
    except subprocess.TimeoutExpired:
        return None, None, "exceeded %d seconds" % timeout
    except OSError as error:
        return None, None, "failed to start. %s" % error
    console_text = console_log.read_text(encoding="utf-8", errors="replace")
    engine_text = engine_log.read_text(encoding="utf-8", errors="replace") if engine_log.is_file() else ""
    # A Windows GUI-subsystem build may not write to the redirected console;
    # Godot's own --log-file copy of the output is the fallback.
    result = journey_result(console_text) if JOURNEY_PREFIX in console_text else journey_result(engine_text)
    if completed.returncode != 0:
        return completed.returncode, result, "exited with %d; see %s" % (completed.returncode, console_log.name)
    if ENGINE_ERROR.search(engine_text) or ENGINE_ERROR.search(console_text):
        return completed.returncode, result, "reported engine errors; see %s" % console_log.name
    if result is None or result.get("schema") != JOURNEY_SCHEMA or result.get("phase") != phase:
        return completed.returncode, result, "printed no single %s line for this phase" % JOURNEY_PREFIX.strip()
    return completed.returncode, result, None


def run_journey(binary: Path, logs: Path, environment: dict, expect_stamped: bool) -> int:
    """Run the scripted race/save, read-back and Licenses phases in order.

    Before the first phase a canary player profile and backup are planted at
    the game's real profile path; after the last they must be byte-identical
    with no new sibling (lock, temp, recovery marker, quarantined copy), so a
    journey that opens, recovers or writes the player's profile fails.
    """
    summary = {"schema": "roadstorm.native_journey_summary.v2", "host": platform.platform(),
               "binary": binary.name, "phases": [], "player_profile_canary": None, "passed": False}
    summary_path = logs / "journey-summary.json"

    def finish(code: int) -> int:
        summary["passed"] = code == 0
        summary_path.write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8")
        return code

    user_dir = game_user_dir(logs)
    if user_dir is None:
        print("Could not find the game's user data directory (app_userdata/<name>) after the boot run",
              file=sys.stderr)
        return finish(1)
    if player_profile_files(user_dir):
        print("The boot run already created files at the player profile path in %s" % user_dir, file=sys.stderr)
        return finish(1)
    for name, data in CANARY_PROFILE.items():
        with (user_dir / name).open("xb") as stream:
            stream.write(data)

    def canary_untouched() -> bool:
        after = player_profile_files(user_dir)
        untouched = after == CANARY_PROFILE
        summary["player_profile_canary"] = {
            "directory": str(user_dir), "planted": sorted(CANARY_PROFILE),
            "after": {name: hashlib.sha256(data).hexdigest() for name, data in after.items()},
            "untouched": untouched}
        if not untouched:
            print("The journey touched the player's profile files: planted %s, found %s" % (
                sorted(CANARY_PROFILE), sorted(after)), file=sys.stderr)
        return untouched

    saved: dict = {}
    for phase, timeout, expected_checks in JOURNEY_PHASES:
        arguments: list[str] = []
        if phase == "readback":
            arguments += ["--expect-races", str(saved.get("races_completed", -1)),
                          "--expect-best-lap-ms", str(saved.get("best_lap_ms", -1))]
        if phase == "licenses" and expect_stamped:
            arguments.append("--expect-stamped")
            expected_checks += STAMPED_LICENSE_CHECKS
        exit_code, result, failure = run_phase(binary, logs, environment, phase, timeout, arguments)
        summary["phases"].append({"phase": phase, "exit_code": exit_code, "result": result})
        if failure is None and (result.get("failed") != 0 or result.get("checks") != expected_checks):
            failure = "passed %s of %d expected checks" % (
                int(result.get("checks", 0)) - int(result.get("failed", 0)), expected_checks)
        if failure:
            print("Journey phase %s %s" % (phase, failure), file=sys.stderr)
            canary_untouched()
            return finish(1)
        print("Journey phase %s passed %d checks" % (phase, expected_checks))
        if phase == "race-save":
            saved = result.get("saved") or {}
    if not canary_untouched():
        return finish(1)
    print("Player profile canary untouched in %s" % user_dir)
    print("Exported package raced one scripted lap, saved, read the save back after a restart "
          "and opened the Licenses screen offline (headless; no rendering, input or audio tested)")
    return finish(0)


def launch(binary: Path, logs: Path, journey: bool = False, expect_stamped: bool = False,
           logs_created: bool = False) -> int:
    pack = adjacent_pack(binary)
    if not binary.is_file() or binary.stat().st_size == 0:
        print(f"Missing or empty native binary {binary}", file=sys.stderr)
        return 2
    if not pack.is_file() or pack.stat().st_size == 0:
        print(f"Missing or empty adjacent PCK {pack}", file=sys.stderr)
        return 2

    if not logs_created:
        logs.mkdir(parents=True)
    environment = sandbox_environment(logs)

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
    if not journey:
        return 0
    return run_journey(binary, logs, environment, expect_stamped)


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    source = parser.add_mutually_exclusive_group(required=True)
    source.add_argument("--binary", type=Path)
    source.add_argument("--archive", type=Path, help="release .zip from tools/release_package/assemble.py")
    parser.add_argument("--logs", required=True, type=Path)
    parser.add_argument("--journey", action="store_true",
                        help="also run the scripted race, save read-back and Licenses phases")
    parser.add_argument("--expect-stamped", action="store_true",
                        help="the Licenses phase requires a build stamp naming a commit")
    args = parser.parse_args()
    logs = args.logs.resolve()
    if args.archive is None:
        return launch(args.binary.resolve(), logs, args.journey, args.expect_stamped)
    archive = args.archive.resolve()
    if not archive.is_file():
        print(f"Missing release archive {archive}", file=sys.stderr)
        return 2
    logs.mkdir(parents=True)
    try:
        binary = extract_archive(archive, logs / "package")
    except (ValueError, zipfile.BadZipFile, OSError) as error:
        print(f"Release archive refused. {error}", file=sys.stderr)
        return 2
    return launch(binary.resolve(), logs, args.journey, args.expect_stamped, logs_created=True)


if __name__ == "__main__":
    sys.exit(main())
