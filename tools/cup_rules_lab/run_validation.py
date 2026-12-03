#!/usr/bin/env python3
"""Run the cup-rules lab in a disposable private Godot stage.

Stages the cup catalog, standings and reward-rules scripts, their read-only
car/course catalog dependencies, the committed cup content and the lab scripts
from this checkout (ROOT is two levels above this file). Requires the
committed catalog to equal the GAME_DESIGN table, the validator to pass every
hard-coded case plus the oracle's refusal and seeded standings cases, the
deliberate failure probe to exit 3 with one failed check, and every source
mutation probe to make the validator fail. Exit 0 = pass, 1 = a check failed,
2 = setup/usage error. No live .godot cache, profile or Git state is touched.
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
import cup_oracle as oracle  # noqa: E402

CATALOG_GD = "src/progression/cup_catalog.gd"
STANDINGS_GD = "src/progression/cup_standings.gd"
CUPS_JSON = "content/progression/cups.json"
STAGED = [CATALOG_GD, STANDINGS_GD, "src/progression/reward_rules.gd",
          "src/data/car_catalog.gd", "src/course/course_catalog.gd", CUPS_JSON]
LAB_REL = "tools/cup_rules_lab"
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:", "FATAL")
FUZZ_CASES = 300
FUZZ_SEED = 20261203

# Each mutation must change a rule in a way the validator has to catch. The
# exact source text must occur once, so a stale probe fails loudly.
MUTATIONS = [
    ("tiebreak-earliest-first", STANDINGS_GD,
     "for index in range(a_places.size() - 1, -1, -1):", "for index in range(a_places.size()):"),
    ("dnf-sentinel-zero", STANDINGS_GD,
     "const DNF_SENTINEL_PLACE := 9", "const DNF_SENTINEL_PLACE := 0"),
    ("wins-ignored", STANDINGS_GD,
     'if a["wins"] != b["wins"]:', 'if a["wins"] != b["wins"] and false:'),
    ("podium-fourth", CATALOG_GD,
     "const PODIUM_MAX_PLACE := 3", "const PODIUM_MAX_PLACE := 4"),
    ("thunderbrick-on-podium", CATALOG_GD,
     "if cup_place == VICTORY_PLACE:", "if cup_place <= PODIUM_MAX_PLACE:"),
    ("awards-not-idempotent", CATALOG_GD,
     "\t\tif not owned.has(car_id):\n\t\t\towned[car_id] = true\n\t\t\tgranted.append(car_id)\n",
     "\t\towned[car_id] = true\n\t\tgranted.append(car_id)\n"),
    ("open-schema", CATALOG_GD,
     "\tif record.size() != keys.size():\n\t\treturn false\n",
     "\tif record.size() < keys.size():\n\t\treturn false\n"),
    ("career-gates-ignored", CATALOG_GD,
     "if not completed_cup_ids.has(required):", "if false and not completed_cup_ids.has(required):"),
]


class SetupError(Exception):
    pass


def pinned_version():
    pin = (ROOT / "tools/toolchain/pin/engine.txt").read_text()
    for line in pin.splitlines():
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


def build_stage(run_dir, name, mutation=None):
    stage = run_dir / name
    (stage / LAB_REL).mkdir(parents=True)
    shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
    for relative in STAGED:
        target = stage / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(ROOT / relative, target)
    for script in ("validate_cup_rules.gd", "failure_probe.gd"):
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
    run_dir = Path(tempfile.mkdtemp(prefix="cup-rules-lab-", dir=args.stage_root))
    try:
        return run(args, run_dir)
    except SetupError as error:
        print(f"CUP_RULES_LAB_SETUP_ERROR {error}", file=sys.stderr)
        return 2
    finally:
        if args.keep_scratch:
            print(f"scratch={run_dir}")
        else:
            shutil.rmtree(run_dir, ignore_errors=True)


def run(args, run_dir):
    missing = [relative for relative in STAGED if not (ROOT / relative).is_file()]
    if missing:
        raise SetupError("required source missing: " + ", ".join(missing))
    status = 0
    text = (ROOT / CUPS_JSON).read_text()
    problems = oracle.check_design(json.loads(text))
    for problem in problems:
        print(f"FAIL: committed catalog: {problem}")
        status = 1
    cases = {"catalog_cases": oracle.catalog_cases(text),
             "standings_cases": oracle.fuzz_cases(FUZZ_CASES, FUZZ_SEED)}
    cases_path = run_dir / "cases.json"
    cases_path.write_text(json.dumps(cases))
    env = dict(os.environ, GODOT_SILENCE_ROOT_WARNING="1", LC_ALL="C")
    for key in ("HOME", "TMPDIR", "XDG_CACHE_HOME", "XDG_CONFIG_HOME", "XDG_DATA_HOME"):
        private = run_dir / "env" / key.lower()
        private.mkdir(parents=True)
        env[key] = str(private)
    engine = shutil.which(args.godot) or args.godot
    report = {"schema": "roadstorm.cup_rules_lab.run.v1", "design_problems": problems,
              "catalog_refusal_cases": len(cases["catalog_cases"]),
              "standings_oracle_cases": len(cases["standings_cases"]), "fuzz_seed": FUZZ_SEED,
              "sources": {relative: _sha(ROOT / relative) for relative in STAGED}, "mutations": []}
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
        validator = [engine, "--headless", "--fixed-fps", "60", "--path", None, "--script",
                     f"res://{LAB_REL}/validate_cup_rules.gd", "--", f"--cases={cases_path}"]
        code, output = run_engine(_with(validator, stage, run_dir / "validator-result.json"),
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
            code, output = run_engine(_with(validator, mutant, run_dir / f"mutant-{name}.json"),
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
    print(f"CUP_RULES_LAB status={'pass' if status == 0 else 'fail'} "
          f"catalog_refusals={len(cases['catalog_cases'])} "
          f"standings_oracle={len(cases['standings_cases'])} mutations={len(MUTATIONS)}")
    if args.summary_out:
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(json.dumps(report, indent=2, sort_keys=True) + "\n")
    return status


def _with(command, stage, result_path):
    filled = [str(stage) if part is None else part for part in command]
    return filled + [f"--result={result_path}"]


def _sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


if __name__ == "__main__":
    raise SystemExit(main())
