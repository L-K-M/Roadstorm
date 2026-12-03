#!/usr/bin/env python3
"""Pinned-Godot six-course integration lab in a disposable private stage."""

from __future__ import annotations

import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PINNED = "4.7.2.stable.official.ed1daf0bf"
INPUTS = [
    "content/courses/catalog.json",
    "content/courses/riviera_run.json",
    "content/courses/alpine_switchback.json",
    "content/courses/emerald_rally.json",
    "content/courses/canyon_voltage.json",
    "content/courses/metro_sunset.json",
    "content/courses/stormpeak_finale.json",
    "src/course/course_catalog.gd",
    "src/presentation/flow_scene.gd",
    "src/presentation/race_world.gd",
    "src/boot/main_menu.gd",
    "scenes/main_menu.tscn",
    "scenes/race.tscn",
    "tools/race_world_course_lab/run_validation.py",
    "tools/race_world_course_lab/validate_course_selection.gd",
]
ERROR_RE = ("ERROR:", "SCRIPT ERROR:", "FATAL:", "USER ERROR:", "Failed to load script", "Parse Error")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=ROOT)
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--lock", type=Path, default=ROOT / "work/agents/coordinator/godot-test.lock")
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    project = args.project.resolve()
    if not (project / "project.godot").is_file():
        parser.error("not a project root")
    if not 1 <= args.timeout <= 300:
        parser.error("--timeout must be in 1..300")
    default_godot = project / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
    godot = args.godot or Path(os.environ.get("ROADSTORM_GODOT", default_godot))
    output = (args.output_dir or ROOT / "work/race_world_course_lab").resolve()
    output.mkdir(parents=True, exist_ok=True)
    stage_root = ROOT / "work/tmp"
    stage_root.mkdir(parents=True, exist_ok=True)
    args.lock.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix="race-world-course-selection.", dir=stage_root))
    try:
        if shutil.which("rsync"):
            subprocess.run([
                "rsync", "-a", "--exclude=.git", "--exclude=.godot", "--exclude=work",
                "--exclude=__pycache__", "--exclude=*.pyc", str(project) + "/", str(stage) + "/",
            ], check=True)
        else:
            shutil.copytree(project, stage, dirs_exist_ok=True, ignore=shutil.ignore_patterns(
                ".git", ".godot", "work", "__pycache__", "*.pyc"))
        for directory in ("tmp", "cache", "config", "data"):
            (stage / directory).mkdir(exist_ok=True)
        source_hashes = {name: sha256(project / name) for name in INPUTS}
        staged_hashes = {name: sha256(stage / name) for name in INPUTS}
        if source_hashes != staged_hashes:
            raise RuntimeError("staged input hashes differ from candidate")
        (output / "input-sha256.json").write_text(json.dumps({
            "source": source_hashes, "staged": staged_hashes,
            "engine_pin": PINNED, "stage_isolated": True,
        }, indent=2) + "\n")
        env = os.environ.copy()
        env.update({
            "TMPDIR": str(stage / "tmp"),
            "XDG_CACHE_HOME": str(stage / "cache"), "XDG_CONFIG_HOME": str(stage / "config"),
            "XDG_DATA_HOME": str(stage / "data"),
        })

        def run(label: str, command: list[str], timeout: int, allow_setup_refusals: bool = False) -> int:
            log = output / f"{label}.log"
            prefix = ["/usr/bin/lockf", "-k", "-w", "-t", "600", str(args.lock), "timeout", "-k", "5", str(timeout)]
            with log.open("w") as stream:
                result = subprocess.run(prefix + command, cwd=stage, env=env, stdout=stream, stderr=subprocess.STDOUT)
            text = log.read_text(errors="replace")
            unexpected = [line for line in text.splitlines() if line.startswith(ERROR_RE)]
            if allow_setup_refusals:
                unexpected = [line for line in unexpected if not line.startswith("ERROR: RaceWorld setup failed:")]
            if unexpected:
                stream_text = "\n".join(unexpected)
                print(stream_text, file=sys.stderr)
                return 1
            return result.returncode

        version_log = output / "version.log"
        with version_log.open("w") as stream:
            version_result = subprocess.run([str(godot), "--version"], stdout=stream, stderr=subprocess.STDOUT)
        version = version_log.read_text().strip().splitlines()[-1]
        if version_result.returncode != 0 or PINNED not in version:
            print(f"not pinned engine: {version}", file=sys.stderr)
            return 2
        status = run("import", [str(godot), "--headless", "--path", str(stage), "--import"], 120)
        if status == 0:
            status = run("check", [str(godot), "--headless", "--path", str(stage), "--script",
                "res://tools/race_world_course_lab/validate_course_selection.gd", "--check-only"], 30)
        if status == 0:
            status = run("headless", [str(godot), "--headless", "--fixed-fps", "60", "--path", str(stage),
                "--script", "res://tools/race_world_course_lab/validate_course_selection.gd", "--",
                f"--summary-out={output / 'summary.json'}"], args.timeout, allow_setup_refusals=True)
        summary = None
        if (output / "summary.json").is_file():
            summary = json.loads((output / "summary.json").read_text())
            if not summary.get("pass"):
                status = 1
        print(json.dumps({
            "status": "pass" if status == 0 else "fail", "engine": version,
            "checks": summary.get("checks") if summary else None,
            "courses": len(summary.get("courses", [])) if summary else 0,
            "negative_controls": len(summary.get("negative_controls", [])) if summary else 0,
            "artifacts": str(output), "scratch_removed": not args.keep_scratch,
        }))
        return status
    except (OSError, RuntimeError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        print(f"course selection lab setup failed: {error}", file=sys.stderr)
        return 2
    finally:
        if args.keep_scratch:
            print(f"scratch retained: {stage}")
        else:
            shutil.rmtree(stage, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
