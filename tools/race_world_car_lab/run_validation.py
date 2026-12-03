#!/usr/bin/env python3
"""Pinned-Godot twelve-car selection lab in an isolated source snapshot."""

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
    "content/cars/catalog.json", "assets/cars/starter/manifest.json",
    "src/data/car_catalog.gd", "src/data/car_recipe_mapper.gd",
    "src/data/handling_recipe_mapper.gd", "src/presentation/race_world.gd",
    "src/presentation/flow_scene.gd", "src/boot/main_menu.gd", "scenes/main_menu.tscn",
    "scenes/race.tscn", "tools/race_world_car_lab/run_validation.py",
    "tools/race_world_car_lab/validate_car_selection.gd",
    "tools/race_world_car_lab/check_drag_units.py", "schemas/handling_config_v1_1.schema.json",
    "content/courses/riviera_run.json", "src/simulation/arcade_motor.gd",
]
INPUTS += [str(path.relative_to(ROOT)) for path in sorted((ROOT / "content/cars").glob("*/*.json"))]
ERROR_RE = ("ERROR:", "SCRIPT ERROR:", "FATAL:", "USER ERROR:", "Failed to load script", "Parse Error")


def sha256(path: Path) -> str:
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=ROOT)
    parser.add_argument("--godot", type=Path)
    parser.add_argument("--output-dir", type=Path)
    parser.add_argument("--timeout", type=int, default=180)
    parser.add_argument("--lock", type=Path, default=ROOT / "work/agents/coordinator/godot-test.lock")
    parser.add_argument("--keep-scratch", action="store_true")
    parser.add_argument("--regression", choices=["race-entry", "race-world-course", "menu-save"],
                        help="also run an existing affected regression in the same isolated stage")
    args = parser.parse_args()
    project = args.project.resolve()
    if not (project / "project.godot").is_file():
        parser.error("not a project root")
    if not 1 <= args.timeout <= 300:
        parser.error("--timeout must be in 1..300")
    default_godot = project / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
    godot = args.godot or Path(os.environ.get("ROADSTORM_GODOT", default_godot))
    output = (args.output_dir or ROOT / "work/race_world_car_lab").resolve()
    output.mkdir(parents=True, exist_ok=True)
    # A summary left by an earlier run must never stand in for this one.
    for stale in ("summary.json", "drag-units.json"):
        (output / stale).unlink(missing_ok=True)
    stage =Path(tempfile.mkdtemp(prefix="race-world-car-selection.", dir=output))
    try:
        subprocess.run([
            "rsync", "-a", "--exclude=.git", "--exclude=.godot", "--exclude=work",
            "--exclude=__pycache__", "--exclude=*.pyc", str(project) + "/", str(stage) + "/",
        ], check=True)
        for directory in ("tmp", "cache", "config", "data"):
            (stage / directory).mkdir(exist_ok=True)
        # Godot on macOS ignores XDG for user://. Redirect only the staged
        # project's user data to an absolute private path; HOME stays intact.
        project_file = stage / "project.godot"
        settings = project_file.read_text()
        marker = "[application]\n"
        if marker not in settings:
            raise RuntimeError("project has no application section")
        # Godot on macOS ignores XDG and only accepts a simple custom name.
        # Point that unique name at the stage with a symlink, so all user://
        # writes are private without changing HOME. Remove the link below.
        custom_user_dir = "RoadstormCarLab-" + stage.name
        settings = settings.replace(marker, marker + 'config/use_custom_user_dir=true\nconfig/custom_user_dir_name="' + custom_user_dir + '"\n', 1)
        (stage / "data/user").mkdir(parents=True, exist_ok=True)
        user_link = Path.home() / "Library/Application Support" / custom_user_dir
        user_link.symlink_to(stage / "data/user", target_is_directory=True)
        project_file.write_text(settings)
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
            "TMPDIR": str(stage / "tmp"), "XDG_CACHE_HOME": str(stage / "cache"),
            "XDG_CONFIG_HOME": str(stage / "config"), "XDG_DATA_HOME": str(stage / "data"),
        })

        def run(label: str, command: list[str], timeout: int, allow_refusals: bool = False) -> int:
            log = output / f"{label}.log"
            prefix = ["/usr/bin/lockf", "-k", "-w", "-t", "600", str(args.lock), "timeout", "-k", "5", str(timeout)]
            with log.open("w") as stream:
                result = subprocess.run(prefix + command, cwd=stage, env=env, stdout=stream, stderr=subprocess.STDOUT)
            unexpected = [line for line in log.read_text(errors="replace").splitlines() if line.startswith(ERROR_RE)]
            if allow_refusals:
                unexpected = [line for line in unexpected if not line.startswith("ERROR: RaceWorld setup failed:")]
            if unexpected:
                print("\n".join(unexpected), file=sys.stderr)
                return 1
            return result.returncode

        # Static drag-unit and top-speed gate first. Godot still runs on a
        # refusal so the driven sanity evidence is recorded either way.
        with (output / "drag-units.log").open("w") as stream:
            drag_gate = subprocess.run([
                sys.executable, "-I", str(stage / "tools/race_world_car_lab/check_drag_units.py"),
                "--root", str(stage), "--self-test", "--summary-out", str(output / "drag-units.json"),
            ], cwd=stage, env=env, stdout=stream, stderr=subprocess.STDOUT, timeout=120).returncode
        with (output / "version.log").open("w") as stream:
            version_result = subprocess.run([str(godot), "--version"], stdout=stream, stderr=subprocess.STDOUT)
        version = (output / "version.log").read_text().strip().splitlines()[-1]
        if version_result.returncode != 0 or version != PINNED:
            print(f"not pinned engine: {version}", file=sys.stderr)
            return 2
        status = run("import", [str(godot), "--headless", "--path", str(stage), "--import"], 120)
        if status == 0:
            status = run("check", [str(godot), "--headless", "--path", str(stage), "--script",
                "res://tools/race_world_car_lab/validate_car_selection.gd", "--check-only"], 30)
        regression_scripts = {
            "race-entry": "res://tools/race_entry_lab/race_entry_lab.gd",
            "race-world-course": "res://tools/race_world_course_lab/validate_course_selection.gd",
            "menu-save": "res://tools/menu_save_lab/menu_profile_checks.gd",
        }
        if status == 0 and args.regression:
            extra = [f"--summary-out={output / 'regression-summary.json'}"] if args.regression == "race-world-course" else []
            status = run("regression-" + args.regression, [str(godot), "--headless", "--fixed-fps", "60",
                "--path", str(stage), "--script", regression_scripts[args.regression], "--"] + extra,
                args.timeout, allow_refusals=True)
        if status == 0:
            status = run("headless", [str(godot), "--headless", "--fixed-fps", "60", "--path", str(stage),
                "--script", "res://tools/race_world_car_lab/validate_car_selection.gd", "--",
                f"--summary-out={output / 'summary.json'}"], args.timeout, allow_refusals=True)
        summary = json.loads((output / "summary.json").read_text()) if (output / "summary.json").is_file() else {}
        if not summary.get("pass") or drag_gate != 0:
            status = 1
        print(json.dumps({
            "status": "pass" if status == 0 else "fail", "engine": version,
            "checks": summary.get("checks"), "cars": len(summary.get("cars", [])),
            "negative_controls": len(summary.get("negative_controls", [])),
            "drag_unit_gate": "pass" if drag_gate == 0 else "fail",
            "regression": args.regression,
            "artifacts": str(output), "scratch_removed": not args.keep_scratch,
        }))
        return status
    except (OSError, RuntimeError, subprocess.SubprocessError, json.JSONDecodeError) as error:
        print(f"car selection lab setup failed: {error}", file=sys.stderr)
        return 2
    finally:
        cleanup_link = Path.home() / "Library/Application Support" / ("RoadstormCarLab-" + stage.name)
        if cleanup_link.is_symlink():
            cleanup_link.unlink()
        if args.keep_scratch:
            print(f"scratch retained: {stage}")
        else:
            shutil.rmtree(stage, ignore_errors=True)


if __name__ == "__main__":
    raise SystemExit(main())
