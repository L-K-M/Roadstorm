#!/usr/bin/env python3
"""Run the focused Arcade Rush timer lab in a disposable private stage.

Exit 0 = validator and deliberate-failure proof passed; 1 = check failed;
2 = setup/usage error. No live .godot cache, profile or Git state is touched.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

LAB = Path(__file__).resolve().parent
ROOT = LAB.parents[1]
SOURCE = "src/modes/arcade_rush_timer.gd"
SCRIPTS = ("fixture.gd", "validate_arcade_rush_timer.gd", "failure_probe.gd")
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:", "FATAL", "WARNING:")


class SetupError(Exception):
    pass


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def pinned_version():
    pin = ROOT / "tools/ci/pin/engine.txt"
    for line in pin.read_text().splitlines():
        if line.startswith("version_string="):
            return line.split("=", 1)[1].strip()
    raise SetupError("engine pin has no version_string")


def run_engine(command, env, timeout, log_path):
    started = time.monotonic()
    process = subprocess.run(command, cwd=log_path.parent, env=env, text=True,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=timeout)
    elapsed = time.monotonic() - started
    log_path.write_text(process.stdout)
    if any(marker in process.stdout for marker in ERROR_MARKERS):
        raise SetupError(f"engine emitted errors/warnings; see {log_path}")
    return process.returncode, process.stdout, elapsed


def counts(output):
    found = re.findall(r"CHECKS_TOTAL=(\d+) CHECKS_FAILED=(\d+)", output)
    return tuple(map(int, found[-1])) if found else (None, None)


def build_stage(run_dir):
    stage = run_dir / "stage"
    stage.mkdir()
    shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
    for relative in (SOURCE, *(f"tools/arcade_rush_lab/{name}" for name in SCRIPTS)):
        target = stage / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / relative, target)
    return stage


def run(args, run_dir):
    expected = pinned_version()
    engine = shutil.which(args.godot) or args.godot
    source_hash = sha(ROOT / SOURCE)
    env = dict(os.environ, GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    for key in ("HOME", "TMPDIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"):
        private = run_dir / "env" / key.lower()
        private.mkdir(parents=True)
        env[key] = str(private)
    report = {
        "schema": "roadstorm.arcade_rush_lab.run.v1",
        "source_sha256": source_hash,
        "engine_pin": expected,
        "fixture_provenance": "synthetic integer arithmetic only; not measured production data",
    }
    code, output, elapsed = run_engine([engine, "--version"], env, args.timeout, run_dir / "version.log")
    version = output.strip().splitlines()[-1] if output.strip() else ""
    if code != 0 or version != expected:
        raise SetupError(f"engine {version!r} is not pinned {expected!r}")
    report["engine_version"] = version
    report["engine_sha256"] = sha(Path(engine).resolve())
    stage = build_stage(run_dir)
    report["staged_source_sha256"] = sha(stage / SOURCE)
    code, output, elapsed = run_engine(
        [engine, "--headless", "--editor", "--path", str(stage), "--import"],
        env, args.timeout, run_dir / "import.log")
    if code != 0:
        raise SetupError(f"import failed rc={code}")
    report["import_seconds"] = elapsed
    code, output, elapsed = run_engine(
        [engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
         "res://tools/arcade_rush_lab/validate_arcade_rush_timer.gd"],
        env, args.timeout, run_dir / "validator.log")
    total, failed = counts(output)
    validator_ok = code == 0 and failed == 0 and '"pass":true' in output
    report["validator"] = {"rc": code, "checks": total, "failed": failed,
                           "pass": validator_ok, "seconds": elapsed}
    print(f"validator rc={code} checks={total} failed={failed}")
    code, output, elapsed = run_engine(
        [engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
         "res://tools/arcade_rush_lab/failure_probe.gd"],
        env, args.timeout, run_dir / "failure-probe.log")
    total, failed = counts(output)
    probe_ok = code == 3 and failed == 1 and total == 1
    report["failure_probe"] = {"rc": code, "checks": total, "failed": failed,
                               "pass": probe_ok, "seconds": elapsed}
    print(f"failure probe rc={code} checks={total} failed={failed}")
    if sha(ROOT / SOURCE) != source_hash or sha(stage / SOURCE) != source_hash:
        raise SetupError("source changed during the isolated check")
    report["pass"] = validator_ok and probe_ok
    report["hashes"] = {path: sha(ROOT / path) for path in
                        (SOURCE, *(f"tools/arcade_rush_lab/{name}" for name in SCRIPTS),
                         "tools/arcade_rush_lab/lab_project.godot", "tools/arcade_rush_lab/run_validation.py",
                         "tools/arcade_rush_lab/README.md")}
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"))
    parser.add_argument("--timeout", type=int, default=60)
    parser.add_argument("--stage-root", type=Path)
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.timeout <= 120:
        parser.error("--timeout must be in 1..120")
    if args.stage_root:
        args.stage_root.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix="arcade-rush-lab-", dir=args.stage_root))
    try:
        report = run(args, run_dir)
        text = json.dumps(report, indent=2, sort_keys=True) + "\n"
        if args.summary_out:
            args.summary_out.write_text(text)
        print(text, end="")
        return 0 if report["pass"] else 1
    except (SetupError, subprocess.TimeoutExpired) as error:
        print(f"ARCADE_RUSH_LAB_SETUP_ERROR {error}", file=sys.stderr)
        return 2
    finally:
        if args.keep_scratch:
            print(f"scratch={run_dir}")
        else:
            shutil.rmtree(run_dir, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())
