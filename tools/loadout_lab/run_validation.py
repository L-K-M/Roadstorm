#!/usr/bin/env python3
"""Run the J45 loadout lab in a disposable pinned-Godot stage.

No shared .godot cache, user profile, Git state or source file is modified.
Exit 0 = pass, 1 = check/mutation failure, 2 = setup/usage error.
"""
import argparse
import contextlib
import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import time

LAB = Path(__file__).resolve().parent
ROOT = LAB.parents[1]
SOURCE = "src/progression/loadout.gd"
LAB_REL = "tools/loadout_lab"
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:", "FATAL")
MUTATIONS = [
    ("engine-wrong-coefficient", SOURCE,
     "1.0 + Upgrade.ENGINE_ACCELERATION_COEFFICIENT * engine", "1.0 + 0.02 * engine"),
    ("level-two-underpriced", SOURCE,
     "const PRICE_BY_LEVEL := Upgrade.PRICE_BY_LEVEL",
     "const PRICE_BY_LEVEL := [0, 800, 800]"),
    ("partial-motor-application", SOURCE,
     "if not (effects.effects[\"unrepresentable_motor_fields\"] as Array).is_empty():",
     "if false:"),
    ("paint-charges-credits", SOURCE,
     "\tentry[\"paint_index\"] = paint_index\n\tcandidate[\"generation\"]",
     "\tentry[\"paint_index\"] = paint_index\n\tcandidate[\"credits\"] = int(candidate[\"credits\"]) - 100\n\tcandidate[\"generation\"]"),
    ("equip-stacks-level", SOURCE,
     "\tentry[\"equipped\"][category_name] = level",
     "\tentry[\"equipped\"][category_name] = level + int(entry[\"equipped\"][category_name])"),
]


class SetupError(Exception):
    pass


def pinned_version():
    for line in (ROOT / "tools/toolchain/pin/engine.txt").read_text().splitlines():
        if line.startswith("version_string="):
            return line.split("=", 1)[1].strip()
    raise SetupError("engine pin has no version_string")


@contextlib.contextmanager
def engine_lock(path, timeout):
    if path is None:
        yield
        return
    with open(path, "a") as handle:
        deadline = time.monotonic() + timeout
        while True:
            try:
                fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                break
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    raise SetupError(f"engine lock {path} not acquired within {timeout}s")
                time.sleep(0.5)
        try:
            yield
        finally:
            fcntl.flock(handle, fcntl.LOCK_UN)


def run_engine(command, env, timeout, log_path):
    process = subprocess.Popen(command, cwd=log_path.parent, env=env, text=True,
                               stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               start_new_session=True)
    try:
        output, _ = process.communicate(timeout=timeout)
        code = process.returncode
    except subprocess.TimeoutExpired:
        os.killpg(process.pid, signal.SIGKILL)
        output, _ = process.communicate()
        output += f"\nRUNNER: killed after {timeout}s timeout\n"
        code = 124
    log_path.write_text(output)
    return code, output


def has_error(output):
    return any(marker in output for marker in ERROR_MARKERS)


def checks_failed(output):
    found = re.findall(r"CHECKS_TOTAL=(\d+) CHECKS_FAILED=(\d+)", output)
    return (int(found[-1][0]), int(found[-1][1])) if found else (None, None)


def build_stage(run_dir, name, mutation=None, full_project=False):
    stage = run_dir / name
    (stage / LAB_REL).mkdir(parents=True)
    shutil.copy2(ROOT / ("project.godot" if full_project else "tools/loadout_lab/lab_project.godot"), stage / "project.godot")
    shutil.copytree(ROOT / "src", stage / "src")
    for directory in ("scenes", "assets", "content"):
        shutil.copytree(ROOT / directory, stage / directory)
    for script in ("validate_loadout.gd", "validate_garage.gd", "failure_probe.gd"):
        shutil.copy2(LAB / script, stage / LAB_REL / script)
    if mutation:
        _, relative, old, new = mutation
        path = stage / relative
        text = path.read_text()
        if text.count(old) != 1:
            raise SetupError(f"mutation {mutation[0]}: target occurs {text.count(old)} times")
        path.write_text(text.replace(old, new))
    return stage


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"))
    parser.add_argument("--timeout", type=int, default=120)
    parser.add_argument("--stage-root", type=Path)
    parser.add_argument("--lock", type=Path)
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.timeout <= 600:
        parser.error("--timeout must be in 1..600 seconds")
    if args.stage_root:
        args.stage_root.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix="loadout-lab-", dir=args.stage_root))
    try:
        return run(args, run_dir)
    except SetupError as error:
        print(f"LOADOUT_LAB_SETUP_ERROR {error}", file=sys.stderr)
        return 2
    finally:
        if args.keep_scratch:
            print(f"scratch={run_dir}")
        else:
            shutil.rmtree(run_dir, ignore_errors=True)


def run(args, run_dir):
    if not (ROOT / SOURCE).is_file():
        raise SetupError(f"missing {SOURCE}")
    env = dict(os.environ, GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    for key in ("HOME", "TMPDIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"):
        private = run_dir / "env" / key.lower()
        private.mkdir(parents=True)
        env[key] = str(private)
    engine = shutil.which(args.godot) or args.godot
    report = {"schema": "roadstorm.loadout_lab.run.v1", "source_sha256": hashlib.sha256((ROOT / SOURCE).read_bytes()).hexdigest(), "mutations": []}
    status = 0
    with engine_lock(args.lock, args.timeout):
        code, output = run_engine([engine, "--version"], env, args.timeout, run_dir / "version.log")
        version = output.strip().splitlines()[-1] if output.strip() else ""
        if code != 0 or version != pinned_version():
            raise SetupError(f"engine {version!r} is not pinned {pinned_version()!r}")
        report["engine_version"] = version
        stage = build_stage(run_dir, "stage")
        code, output = run_engine([engine, "--headless", "--editor", "--path", str(stage), "--import"], env, args.timeout, run_dir / "import.log")
        if code != 0 or has_error(output):
            print(output[-4000:])
            raise SetupError(f"import failed rc={code}")
        code, output = run_engine([engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script", f"res://{LAB_REL}/validate_loadout.gd"], env, args.timeout, run_dir / "validator.log")
        total, failed = checks_failed(output)
        ok = code == 0 and failed == 0 and '"pass":true' in output and not has_error(output) and "WARNING:" not in output
        report["validator"] = {"rc": code, "checks": total, "failed": failed, "pass": ok}
        print(f"validator rc={code} checks={total} failed={failed} pass={ok}")
        if not ok:
            print(output[-5000:])
            status = 1
        garage_stage = build_stage(run_dir, "garage-stage", full_project=True)
        import_code, import_output = run_engine([engine, "--headless", "--editor", "--path", str(garage_stage), "--import"], env, args.timeout, run_dir / "garage-import.log")
        if import_code != 0 or has_error(import_output):
            print(import_output[-8000:])
            raise SetupError(f"garage import failed rc={import_code}")
        audio_driver = "CoreAudio" if sys.platform == "darwin" else "Dummy"
        code, output = run_engine([engine, "--headless", "--audio-driver", audio_driver, "--fixed-fps", "60", "--path", str(garage_stage), "--script", f"res://{LAB_REL}/validate_garage.gd"], env, args.timeout, run_dir / "garage.log")
        total, failed = checks_failed(output)
        ok = code == 0 and failed == 0 and '"pass":true' in output and not has_error(output) and "WARNING:" not in output
        report["garage"] = {"rc": code, "checks": total, "failed": failed, "pass": ok}
        print(f"garage rc={code} checks={total} failed={failed} pass={ok}")
        if not ok:
            print(output[-8000:])
            status = 1
        code, output = run_engine([engine, "--headless", "--path", str(stage), "--script", f"res://{LAB_REL}/failure_probe.gd"], env, args.timeout, run_dir / "failure_probe.log")
        total, failed = checks_failed(output)
        ok = code == 3 and failed == 1 and '"pass":false' in output and not has_error(output)
        report["failure_probe"] = {"rc": code, "failed": failed, "pass": ok}
        print(f"failure_probe rc={code} failed={failed} pass={ok}")
        if not ok:
            print(output[-3000:])
            status = 1
        for mutation in MUTATIONS:
            name = mutation[0]
            mutant = build_stage(run_dir, "mutant-" + name, mutation)
            import_code, import_output = run_engine([engine, "--headless", "--editor", "--path", str(mutant), "--import"], env, args.timeout, run_dir / f"mutant-{name}-import.log")
            if import_code != 0 or has_error(import_output):
                print(import_output[-3000:])
                raise SetupError(f"mutant {name} import failed rc={import_code}")
            code, output = run_engine([engine, "--headless", "--fixed-fps", "60", "--path", str(mutant), "--script", f"res://{LAB_REL}/validate_loadout.gd"], env, args.timeout, run_dir / f"mutant-{name}.log")
            total, failed = checks_failed(output)
            caught = code == 1 and failed is not None and failed > 0 and not has_error(output)
            report["mutations"].append({"name": name, "rc": code, "failed": failed, "caught": caught})
            print(f"mutation {name}: rc={code} failed={failed} caught={caught}")
            if not caught:
                print(output[-3000:])
                status = 1
    report["pass"] = status == 0
    print(f"LOADOUT_LAB status={'pass' if status == 0 else 'fail'} mutations={len(MUTATIONS)}")
    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    return status


if __name__ == "__main__":
    raise SystemExit(main())
