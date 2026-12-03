#!/usr/bin/env python3
"""Run the reward-rules lab in a disposable private Godot stage.

Stages only the rules script and lab scripts from this checkout (ROOT is two
levels above this file), runs the pinned engine's validator against the
independent Python oracle grid, requires the deliberate failure probe to exit
3 with one failed check, and requires each source mutation probe to make the
validator fail. Exit 0 = pass, 1 = a check failed, 2 = setup/usage error.
No live .godot cache, profile or Git state is touched.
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
sys.path.insert(0, str(LAB))
import reward_oracle as oracle  # noqa: E402

RULES = "src/progression/reward_rules.gd"
LAB_REL = "tools/reward_rules_lab"
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:", "FATAL")
DESIGN_FULL_UPGRADE = 7200

# Each mutation must change the rules in a way the validator has to catch.
# The exact source text must occur once, so a stale probe fails loudly.
MUTATIONS = [
    ("floor-instead-of-half-up", RULES,
     "return (2 * numerator + denominator) / (2 * denominator)",
     "return numerator / denominator"),
    ("style-cap-200", RULES,
     "const STYLE_CREDIT_CAP := 100", "const STYLE_CREDIT_CAP := 200"),
    ("dnf-pays", RULES,
     "if outcome != Outcome.FINISHED:", "if outcome == Outcome.ABANDONED:"),
    ("local-cup-pays", RULES,
     "return mode == Mode.QUICK_RACE_SOLO or mode == Mode.CAREER_SOLO",
     "return mode == Mode.QUICK_RACE_SOLO or mode == Mode.CAREER_SOLO or mode == Mode.LOCAL_CUP"),
    ("laps-ignored", RULES,
     "var credits := round_half_up_ratio(unscaled * laps, STANDARD_LAPS)",
     "var credits := round_half_up_ratio(unscaled * STANDARD_LAPS, STANDARD_LAPS)"),
]


class SetupError(Exception):
    pass


def pinned_version():
    pin = (ROOT / "tools/toolchain/pin/engine.txt").read_text()
    for line in pin.splitlines():
        if line.startswith("version_string="):
            return line.split("=", 1)[1].strip()
    raise SetupError("engine pin has no version_string")


def upgrade_prices():
    """Read the committed UpgradeDefinition price contract without running it."""
    text = (ROOT / "src/data/upgrade_definition.gd").read_text()
    match = re.search(r"^const PRICE_BY_LEVEL := \[(\d+), (\d+), (\d+)\]$", text, re.M)
    if not match:
        raise SetupError("PRICE_BY_LEVEL not found in src/data/upgrade_definition.gd")
    prices = [int(value) for value in match.groups()]
    return prices[1], 3 * (prices[1] + prices[2])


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


def build_stage(run_dir, name, mutation=None):
    stage = run_dir / name
    (stage / LAB_REL).mkdir(parents=True)
    shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
    target = stage / RULES
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(ROOT / RULES, target)
    for script in ("validate_reward_rules.gd", "failure_probe.gd"):
        shutil.copy2(LAB / script, stage / LAB_REL / script)
    if mutation:
        _, relative, old, new = mutation
        path = stage / relative
        text = path.read_text()
        if text.count(old) != 1:
            raise SetupError(f"mutation {mutation[0]}: target text occurs {text.count(old)} times")
        path.write_text(text.replace(old, new))
    return stage


def checks_failed(output):
    found = re.findall(r"CHECKS_TOTAL=(\d+) CHECKS_FAILED=(\d+)", output)
    return (int(found[-1][0]), int(found[-1][1])) if found else (None, None)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"))
    parser.add_argument("--timeout", type=int, default=120, help="seconds per engine stage (1..600)")
    parser.add_argument("--stage-root", type=Path, help="parent for the private stage directory")
    parser.add_argument("--lock", type=Path, help="optional shared engine lock file")
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.timeout <= 600:
        parser.error("--timeout must be in 1..600 seconds")
    if args.stage_root:
        args.stage_root.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix="reward-rules-lab-", dir=args.stage_root))
    try:
        return run(args, run_dir)
    except SetupError as error:
        print(f"REWARD_RULES_LAB_SETUP_ERROR {error}", file=sys.stderr)
        return 2
    finally:
        if args.keep_scratch:
            print(f"scratch={run_dir}")
        else:
            shutil.rmtree(run_dir, ignore_errors=True)


def run(args, run_dir):
    if not (ROOT / RULES).is_file():
        raise SetupError(f"required source missing: {RULES}")
    oracle.self_check()
    level_one, full_upgrade = upgrade_prices()
    if full_upgrade != DESIGN_FULL_UPGRADE:
        print(f"FAIL: full upgrade cost {full_upgrade} != design {DESIGN_FULL_UPGRADE}")
        return 1
    cases = oracle.enumerate_cases()
    for case in cases:
        points = case["style_points"]
        case["style_points"] = "nan" if points != points else ("inf" if points == float("inf") else repr(points))
    cases_path = run_dir / "cases.json"
    cases_path.write_text(json.dumps({"cases": cases}))
    env = dict(os.environ, GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    for key in ("HOME", "TMPDIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"):
        private = run_dir / "env" / key.lower()
        private.mkdir(parents=True)
        env[key] = str(private)
    engine = shutil.which(args.godot) or args.godot
    status = 0
    report = {"schema": "roadstorm.reward_rules_lab.run.v1", "oracle_cases": len(cases),
              "rules_sha256": _sha(ROOT / RULES), "mutations": []}
    with engine_lock(args.lock, args.timeout):
        code, output = run_engine([engine, "--version"], env, args.timeout, run_dir / "version.log")
        version = output.strip().splitlines()[-1] if output.strip() else ""
        if code != 0 or version != pinned_version():
            raise SetupError(f"engine {version!r} is not the pinned {pinned_version()!r}")
        report["engine_version"] = version
        stage = build_stage(run_dir, "stage")
        code, output = run_engine([engine, "--headless", "--editor", "--path", str(stage), "--import"],
                                  env, args.timeout, run_dir / "import.log")
        if code != 0 or has_error(output):
            print(output[-4000:])
            raise SetupError(f"import failed rc={code}")
        result_path = run_dir / "validator-result.json"
        code, output = run_engine(
            [engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
             f"res://{LAB_REL}/validate_reward_rules.gd", "--", f"--cases={cases_path}",
             f"--result={result_path}", f"--upgrade-level-one={level_one}",
             f"--upgrade-full={full_upgrade}"],
            env, args.timeout, run_dir / "validator.log")
        total, failed = checks_failed(output)
        validator_ok = (code == 0 and failed == 0 and '"pass":true' in output
                        and not has_error(output) and "WARNING:" not in output)
        report["validator"] = {"rc": code, "checks": total, "failed": failed, "pass": validator_ok}
        print(f"validator rc={code} checks={total} failed={failed}")
        if not validator_ok:
            print(output[-4000:])
            status = 1
        code, output = run_engine(
            [engine, "--headless", "--path", str(stage), "--script", f"res://{LAB_REL}/failure_probe.gd"],
            env, args.timeout, run_dir / "failure_probe.log")
        total, failed = checks_failed(output)
        probe_ok = code == 3 and failed == 1 and '"pass":false' in output and not has_error(output)
        report["failure_probe"] = {"rc": code, "failed": failed, "pass": probe_ok}
        print(f"failure_probe rc={code} (expected 3) failed={failed}")
        if not probe_ok:
            print(output[-2000:])
            status = 1
        for mutation in MUTATIONS:
            name = mutation[0]
            mutant = build_stage(run_dir, "mutant-" + name, mutation)
            code, output = run_engine(
                [engine, "--headless", "--fixed-fps", "60", "--path", str(mutant), "--script",
                 f"res://{LAB_REL}/validate_reward_rules.gd", "--", f"--cases={cases_path}",
                 f"--result={run_dir / ('mutant-' + name + '.json')}",
                 f"--upgrade-level-one={level_one}", f"--upgrade-full={full_upgrade}"],
                env, args.timeout, run_dir / f"mutant-{name}.log")
            total, failed = checks_failed(output)
            # A mutant must be caught by checks, not by a parse/load error.
            caught = code == 1 and failed is not None and failed > 0 and not has_error(output)
            report["mutations"].append({"name": name, "rc": code, "failed": failed, "caught": caught})
            print(f"mutation {name}: rc={code} failed_checks={failed} caught={caught}")
            if not caught:
                print(output[-2000:])
                status = 1
    report["pass"] = status == 0
    print(f"REWARD_RULES_LAB status={'pass' if status == 0 else 'fail'} oracle_cases={len(cases)} "
          f"mutations={len(MUTATIONS)}")
    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    return status


def _sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


if __name__ == "__main__":
    raise SystemExit(main())
