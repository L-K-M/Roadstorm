#!/usr/bin/env python3
"""Run pinned-Godot synthetic controller and affected regression checks privately.

Never mutates Git or overrides HOME. Scratch/cache/import/user data live in a
private stage; the shared checkout is only read and hashed.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[2]
PINNED = "4.7.2.stable.official.ed1daf0bf"
INPUTS = [
    "src/input/controller_map.gd",
    "src/presentation/race_world.gd",
    "tools/controller_input_lab/run_validation.py",
    "tools/controller_input_lab/validate_controller_input.gd",
    "tools/race_world_lab/validate_race_world_lab.gd",
    "tools/race_entry_lab/race_entry_lab.gd",
]
ERRORS = ("ERROR:", "SCRIPT ERROR:", "FATAL:", "USER ERROR:", "Failed to load script", "Parse Error")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=ROOT)
    parser.add_argument("--godot", default="godot")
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
    output = (args.output_dir or ROOT / "work/controller_input_lab").resolve()
    output.mkdir(parents=True, exist_ok=True)
    args.lock.parent.mkdir(parents=True, exist_ok=True)
    stage = Path(tempfile.mkdtemp(prefix="controller-input.", dir=output))
    user_link = None
    try:
        shutil.copytree(project, stage, dirs_exist_ok=True, ignore=shutil.ignore_patterns(
            ".git", ".godot", "work", "__pycache__", "*.pyc"))
        for directory in ("tmp", "cache", "config", "data"):
            (stage / directory).mkdir(exist_ok=True)
        # Godot on macOS ignores XDG for user://. Redirect a unique custom
        # user-data name into the private stage without changing HOME.
        custom_user_dir = "RoadstormControllerLab-" + stage.name
        project_file = stage / "project.godot"
        settings = project_file.read_text()
        marker = "[application]\n"
        if marker not in settings:
            raise RuntimeError("project has no application section")
        settings = settings.replace(marker, marker + 'config/use_custom_user_dir=true\nconfig/custom_user_dir_name="' + custom_user_dir + '"\n', 1)
        project_file.write_text(settings)
        (stage / "data/user").mkdir(parents=True, exist_ok=True)
        user_link = Path.home() / "Library/Application Support" / custom_user_dir
        user_link.symlink_to(stage / "data/user", target_is_directory=True)
        source_hashes = {name: sha256(project / name) for name in INPUTS}
        staged_hashes = {name: sha256(stage / name) for name in INPUTS}
        if source_hashes != staged_hashes:
            raise RuntimeError("staged hashes differ from candidate")
        (output / "input-sha256.json").write_text(json.dumps({
            "source": source_hashes, "staged": staged_hashes, "engine_pin": PINNED,
            "home_overridden": False, "stage": str(stage),
        }, indent=2) + "\n")
        env = os.environ.copy()
        env.update({
            "TMPDIR": str(stage / "tmp"), "XDG_CACHE_HOME": str(stage / "cache"),
            "XDG_CONFIG_HOME": str(stage / "config"), "XDG_DATA_HOME": str(stage / "data"),
        })
        commands: list[dict] = []

        def run(label: str, command: list[str], timeout: int, token: str = "") -> int:
            log = output / f"{label}.log"
            full = ["timeout", "-k", "5", str(timeout)] + command
            with args.lock.open("a") as lock, log.open("w") as stream:
                fcntl.flock(lock, fcntl.LOCK_EX)
                result = subprocess.run(full, cwd=stage, env=env, stdout=stream, stderr=subprocess.STDOUT)
                fcntl.flock(lock, fcntl.LOCK_UN)
            text = log.read_text(errors="replace")
            unexpected = [line for line in text.splitlines() if line.startswith(ERRORS)]
            token_ok = not token or token in text
            commands.append({"label": label, "argv": full, "cwd": str(stage),
                             "returncode": result.returncode, "unexpected_errors": unexpected,
                             "required_token_present": token_ok})
            if unexpected or not token_ok:
                return 1
            return result.returncode

        godot = shutil.which(args.godot) or args.godot
        version = subprocess.run([godot, "--version"], capture_output=True, text=True, timeout=30)
        (output / "version.log").write_text(version.stdout + version.stderr)
        if version.returncode != 0 or version.stdout.strip() != PINNED:
            print("not pinned engine", file=os.sys.stderr)
            return 2
        status = run("import", [godot, "--headless", "--path", str(stage), "--import"], 120)
        scripts = [
            "res://src/input/controller_map.gd",
            "res://src/presentation/race_world.gd",
            "res://tools/controller_input_lab/validate_controller_input.gd",
        ]
        for index, script in enumerate(scripts):
            if status:
                break
            status = run(f"check-{index}", [godot, "--headless", "--path", str(stage),
                        "--script", script, "--check-only"], 30)
        if status == 0:
            status = run("controller", [godot, "--headless", "--fixed-fps", "60", "--path", str(stage),
                        "--script", "res://tools/controller_input_lab/validate_controller_input.gd", "--",
                        f"--summary-out={output / 'summary.json'}"], args.timeout,
                        "CONTROLLER_INPUT_SUMMARY")
        if status == 0:
            status = run("race-world", [godot, "--headless", "--fixed-fps", "60", "--path", str(stage),
                        "--script", "res://tools/race_world_lab/validate_race_world_lab.gd", "--",
                        f"--summary-out={output / 'race-world-summary.json'}"], args.timeout,
                        "RACE_WORLD_LAB_SUMMARY")
        if status == 0:
            status = run("race-entry", [godot, "--headless", "--fixed-fps", "60", "--path", str(stage),
                        "--script", "res://tools/race_entry_lab/race_entry_lab.gd"], args.timeout,
                        "RACE_ENTRY_RESULT")
        for name in ("summary.json", "race-world-summary.json"):
            path = output / name
            if path.is_file() and not json.loads(path.read_text()).get("pass"):
                status = 1
        (output / "commands.json").write_text(json.dumps(commands, indent=2) + "\n")
        (output / "result.json").write_text(json.dumps({
            "status": "pass" if status == 0 else "fail", "engine": PINNED,
            "commands": len(commands), "synthetic_only": True, "physical_controller": False,
            "m5_acceptance": False,
        }, indent=2) + "\n")
        print(json.dumps({"status": "pass" if status == 0 else "fail", "artifacts": str(output)}))
        return status
    except (OSError, RuntimeError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        print(f"controller lab failed: {error}", file=os.sys.stderr)
        return 2
    finally:
        if user_link is not None and user_link.is_symlink():
            user_link.unlink()
        if args.keep_scratch:
            print(f"scratch retained: {stage}")
        else:
            shutil.rmtree(stage, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
