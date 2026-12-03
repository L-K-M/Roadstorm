#!/usr/bin/env python3
"""Run the focused lab in a disposable source tree with a private Godot cache.

No Git command, live .godot cache, final art, export or release manifest is used.
The explicit copy allowlist keeps concurrent checkout work out of this check.
"""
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
LAB = Path(__file__).resolve().parent
COURSES = json.loads((LAB / "courses.json").read_text())["courses"]


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get(
        "ROADSTORM_GODOT", str(ROOT / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot")))
    parser.add_argument("--work-root", type=Path, default=ROOT / "work/course_content_lab")
    parser.add_argument("--timeout", type=int, default=120)
    args = parser.parse_args()
    if args.timeout <= 0 or args.timeout > 120:
        parser.error("--timeout must be in 1..120 seconds")
    args.work_root.mkdir(parents=True, exist_ok=True)
    run = Path(tempfile.mkdtemp(prefix="run-", dir=args.work_root))
    stage = run / "source"
    stage.mkdir()
    shutil.copy2(ROOT / "project.godot", stage / "project.godot")
    shutil.copytree(ROOT / "src", stage / "src")
    shutil.copytree(ROOT / "scenes", stage / "scenes")
    shutil.copytree(ROOT / "tools/course_content_lab", stage / "tools/course_content_lab")
    for course_id in COURSES:
        target = stage / "content/courses" / f"{course_id}.json"
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / "content/courses" / target.name, target)
    shutil.copytree(ROOT / "content/cars/starter", stage / "content/cars/starter")
    env = dict(os.environ, TMPDIR=str(run / "tmp"),
               XDG_CACHE_HOME=str(run / "cache"), XDG_CONFIG_HOME=str(run / "config"),
               XDG_DATA_HOME=str(run / "data"), LC_ALL="C")
    for name in ("tmp", "cache", "config", "data"):
        (run / name).mkdir()
    source_gate = subprocess.run([sys.executable, str(LAB / "validate_source.py")],
                                 cwd=ROOT, text=True, capture_output=True, timeout=30)
    (run / "source_gate.log").write_text(source_gate.stdout + source_gate.stderr)
    result = {"schema": "roadstorm.course_content_lab.run.v1", "source_gate_rc": source_gate.returncode,
              "godot_rc": None, "artifacts": {}, "limitations": [
                  "source-content evidence only; no M2.7/M7 acceptance",
                  "no final art, visual review, physics drive or export package"]}
    rc = 1
    if source_gate.returncode == 0:
        engine = str(Path(args.godot).resolve()) if Path(args.godot).exists() else args.godot
        version = subprocess.run([engine, "--version"], env=env, text=True,
                                 capture_output=True, timeout=30)
        result["godot_version"] = version.stdout.strip()
        pinned = (ROOT / "tools/toolchain/pin/engine.txt").read_text()
        expected = next((line.split("=", 1)[1] for line in pinned.splitlines()
                         if line.startswith("version_string=")), "")
        if version.returncode or expected not in version.stdout:
            result["engine_error"] = version.stderr or "pinned engine version mismatch"
        else:
            commands = [[engine, "--headless", "--path", str(stage), "--import"]]
            for course_id in COURSES:
                commands.append([engine, "--headless", "--fixed-fps", "60", "--path", str(stage),
                                 "--script", "res://tools/course_content_lab/validate_course_content_lab.gd",
                                 "--", "--course=" + course_id])
            result["godot_rc"] = 0
            for i, command in enumerate(commands):
                try:
                    completed = subprocess.run(command, cwd=ROOT, env=env, text=True,
                                               capture_output=True, timeout=args.timeout)
                    output, code = completed.stdout + completed.stderr, completed.returncode
                except subprocess.TimeoutExpired as error:
                    output = (error.stdout or b"").decode() if isinstance(error.stdout, bytes) else (error.stdout or "")
                    output += (error.stderr or b"").decode() if isinstance(error.stderr, bytes) else (error.stderr or "")
                    output += "\nRUNNER_TIMEOUT\n"
                    code = 1
                (run / f"godot_{i}.log").write_text(output)
                engine_error = any(marker in output for marker in
                                   ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:"))
                result["godot_rc"] = 1 if engine_error else code
                if result["godot_rc"]:
                    break
            if result["godot_rc"] == 0:
                rc = 0
    for path in sorted(run.glob("*.log")):
        result["artifacts"][path.name] = {"sha256": sha(path), "path": str(path)}
    for path in [ROOT / "tools/course_content_lab/validate_source.py",
                 ROOT / "tools/course_content_lab/validate_course_content_lab.gd",
                 ROOT / "tools/course_content_lab/courses.json",
                 ROOT / "tools/course_content_lab/run_validation.py"] + [ROOT / "content/courses" / f"{c}.json" for c in COURSES]:
        result["artifacts"][str(path.relative_to(ROOT))] = {"sha256": sha(path)}
    result["pass"] = rc == 0
    result["run_dir"] = str(run)
    (run / "summary.json").write_text(json.dumps(result, indent=2, sort_keys=True) + "\n")
    print(json.dumps(result, indent=2, sort_keys=True))
    return rc


if __name__ == "__main__":
    sys.exit(main())
