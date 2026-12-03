#!/usr/bin/env python3
"""Course scenery source lab: schema suite plus the engine loader lab, staged privately.

Stage: committed HEAD of --project (only src/course, content/courses and
docs/GAME_DESIGN.md) overlaid with this job's owned paths from the working
tree, plus a minimal lab project file. A --project directory that is not a Git
work tree is copied as-is (use this for frozen snapshots). No Git state is
mutated and no shared .godot cache is used.

Steps: the standard-library schema suite, the pinned-engine version check,
import, the validator twice in separate processes (hashes must match each
other and the independent Python canonical hashes), and the deliberate-failure
probe, which must exit 3 with exactly its one deliberate failure.

Exit 0 on PASS, 1 on any failed check, 2 when an input or the engine is missing.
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

LAB = Path(__file__).resolve().parent
DEFAULT_PROJECT = LAB.parents[1]
LAB_REL = "tools/course_scenery_source_lab"
ARCHIVE_PATHS = ["src/course", "content/courses", "docs/GAME_DESIGN.md"]
OWNED_PATHS = ["src/course/course_scenery_source.gd", "content/courses/scenery", "schemas/course", LAB_REL]
REQUIRED_INPUTS = [
    "src/course/course_scenery_source.gd", "content/courses/scenery/riviera_run.json",
    "schemas/course/course_scenery.schema.json", "schemas/course/validate_course_scenery.py",
    LAB_REL + "/validate_course_scenery_source_lab.gd", LAB_REL + "/failure_probe.gd",
]
SLUGS = ["riviera_run", "alpine_switchback", "emerald_rally", "canyon_voltage", "metro_sunset", "stormpeak_finale"]
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script")
PROBE_FAILURE = "deliberate failure: a failed assertion must fail the lab"


class LabError(Exception):
    def __init__(self, message, code=1):
        super().__init__(message)
        self.code = code


def sha256(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def is_git_tree(project):
    """True only when the project is the top level of a Git work tree. A
    snapshot directory nested inside another checkout's ignored work/ tree is
    copied as a plain directory instead."""
    completed = subprocess.run(["git", "-C", str(project), "rev-parse", "--show-toplevel"],
                               stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, text=True)
    return completed.returncode == 0 and Path(completed.stdout.strip()).resolve() == project.resolve()


def copy_path(source, target):
    if target.exists():
        shutil.rmtree(target) if target.is_dir() else target.unlink()
    target.parent.mkdir(parents=True, exist_ok=True)
    if source.is_dir():
        shutil.copytree(source, target, ignore=shutil.ignore_patterns("__pycache__", ".godot"))
    else:
        shutil.copy2(source, target)


def build_stage(project, stage, run_dir):
    stage.mkdir(parents=True)
    source_note = {}
    if is_git_tree(project):
        archive = run_dir / "source.tar"
        with archive.open("wb") as handle:
            subprocess.run(["git", "-C", str(project), "archive", "--format=tar", "HEAD"] + ARCHIVE_PATHS,
                           stdout=handle, check=True)
        subprocess.run(["tar", "-xf", str(archive), "-C", str(stage)], check=True)
        head = subprocess.run(["git", "-C", str(project), "rev-parse", "HEAD"], stdout=subprocess.PIPE,
                              text=True, check=True).stdout.strip()
        source_note = {"mode": "git-archive-HEAD+owned-overlay", "head": head}
    else:
        for relative in ARCHIVE_PATHS:
            copy_path(project / relative, stage / relative)
        source_note = {"mode": "plain-directory-copy"}
    for relative in OWNED_PATHS:
        copy_path(project / relative, stage / relative)
    shutil.copy2(LAB / "lab_project.godot", stage / "project.godot")
    if (stage / ".godot").exists() or (stage / ".git").exists():
        raise LabError("stage unexpectedly contains .godot or .git")
    return source_note


def pinned_version(project):
    pin = project / "tools/toolchain/pin/engine.txt"
    for line in pin.read_text(encoding="utf-8").splitlines():
        if line.startswith("version_string="):
            return line.split("=", 1)[1].strip()
    raise LabError("engine pin has no version_string", 2)


LOCK_WAIT_S = 600


def run(command, env, timeout, log_path, lock):
    """Engine call bounded by `timeout` inside the optional shared lock. The
    lock wait has its own budget so a busy lock never eats the engine budget."""
    command = [shutil.which("timeout") or "timeout", "-k", "5", str(timeout)] + command
    budget = timeout + 30
    if lock:
        command = ["/usr/bin/lockf", "-k", "-w", "-t", str(LOCK_WAIT_S), str(lock)] + command
        budget += LOCK_WAIT_S
    completed = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                               text=True, timeout=budget)
    Path(log_path).write_text(completed.stdout, encoding="utf-8")
    return completed.returncode, completed.stdout


def engine_errors(output):
    found = [marker for marker in ERROR_MARKERS if marker in output]
    found += [line for line in output.splitlines() if line.startswith(("ERROR:", "FATAL"))]
    return found


def marker_json(output, marker):
    for line in output.splitlines():
        if line.startswith(marker + " "):
            return json.loads(line[len(marker) + 1:])
    raise LabError("missing marker " + marker)


def main():
    parser = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    parser.add_argument("--project", type=Path, default=DEFAULT_PROJECT)
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"))
    parser.add_argument("--work-root", type=Path)
    parser.add_argument("--timeout", type=int, default=300, help="seconds per engine call (1..600)")
    parser.add_argument("--lock", type=Path, default=os.environ.get("ROADSTORM_GODOT_LOCK"))
    parser.add_argument("--no-lock", action="store_true")
    parser.add_argument("--summary-out", type=Path)
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    if not 1 <= args.timeout <= 600:
        parser.error("--timeout must be in 1..600 seconds")
    project = args.project.resolve()
    missing = [relative for relative in REQUIRED_INPUTS if not (project / relative).exists()]
    if missing:
        raise LabError("required inputs are absent: " + ", ".join(missing), 2)
    engine = shutil.which(args.godot) or args.godot
    if not Path(engine).exists():
        raise LabError("Godot engine not found: " + args.godot, 2)
    lock = None
    if not args.no_lock:
        lock = args.lock or project / "work/agents/coordinator/godot-test.lock"
        if not Path(lock).exists() or not Path("/usr/bin/lockf").exists():
            lock = None

    work_root = (args.work_root or project / "work/course_scenery_source_lab").resolve()
    work_root.mkdir(parents=True, exist_ok=True)
    run_dir = Path(tempfile.mkdtemp(prefix="run-", dir=work_root))
    try:
        return run_lab(args, project, engine, lock, run_dir)
    finally:
        if not args.keep_scratch:
            shutil.rmtree(run_dir, ignore_errors=True)
        else:
            print("[course-scenery-source] scratch=%s" % run_dir)


def run_lab(args, project, engine, lock, run_dir):
    stage = run_dir / "stage"
    source_note = build_stage(project, stage, run_dir)
    # Hash the staged owned files before any tool can add generated artifacts.
    owned_files = {}
    for relative in OWNED_PATHS:
        target = stage / relative
        files = [target] if target.is_file() else sorted(path for path in target.rglob("*") if path.is_file())
        for path in files:
            owned_files[str(path.relative_to(stage))] = sha256(path)
    private = {name: run_dir / name for name in ("home", "tmp", "cache", "config", "data")}
    for path in private.values():
        path.mkdir()
    env = dict(os.environ, HOME=str(private["home"]), TMPDIR=str(private["tmp"]),
               XDG_CACHE_HOME=str(private["cache"]), XDG_CONFIG_HOME=str(private["config"]),
               XDG_DATA_HOME=str(private["data"]), LC_ALL="C", PYTHONDONTWRITEBYTECODE="1")

    # Standard-library schema suite on the staged recipes.
    checker = subprocess.run([sys.executable, "-I", "-B", str(stage / "schemas/course/validate_course_scenery.py"),
                              "--root", str(stage), "--json"], env=env, stdout=subprocess.PIPE,
                             stderr=subprocess.STDOUT, text=True, timeout=120)
    (run_dir / "schema-check.log").write_text(checker.stdout, encoding="utf-8")
    if checker.returncode != 0:
        raise LabError("schema checker failed rc=%d\n%s" % (checker.returncode, checker.stdout))
    python_hashes = {Path(result["recipe"]).stem: result["canonical_sha256"]
                     for result in json.loads(checker.stdout)["results"]}
    suite = subprocess.run([sys.executable, "-I", "-B", str(stage / "schemas/course/tests/test_course_scenery.py")],
                           env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, timeout=120)
    (run_dir / "schema-tests.log").write_text(suite.stdout, encoding="utf-8")
    if suite.returncode != 0:
        raise LabError("schema test suite failed\n" + suite.stdout[-3000:])
    test_count = next((line.split()[1] for line in suite.stdout.splitlines() if line.startswith("Ran ")), "?")

    expected_version = pinned_version(project)
    rc, version_output = run([engine, "--version"], env, 60, run_dir / "version.log", lock)
    version = version_output.strip().splitlines()[-1] if version_output.strip() else ""
    if rc != 0 or version != expected_version:
        raise LabError("pinned engine mismatch: %r != %r" % (version, expected_version), 2)
    rc, import_output = run([engine, "--headless", "--path", str(stage), "--import"], env, args.timeout,
                            run_dir / "import.log", lock)
    if rc != 0 or engine_errors(import_output):
        raise LabError("import failed rc=%d %s\n%s" % (rc, engine_errors(import_output), import_output[-3000:]))

    summaries = []
    validator_logs = []
    for attempt in (1, 2):
        summary_path = run_dir / ("summary-%d.json" % attempt)
        log_path = run_dir / ("validator-%d.log" % attempt)
        rc, output = run([engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
                          "res://%s/validate_course_scenery_source_lab.gd" % LAB_REL, "--",
                          "--summary-out=" + str(summary_path)], env, args.timeout, log_path, lock)
        for line in output.splitlines():
            if line.startswith("COURSE_SCENERY_SOURCE_LAB_CASE ") and attempt == 1:
                print(line)
        if rc != 0 or engine_errors(output):
            raise LabError("validator run %d failed rc=%d %s\n%s" % (attempt, rc, engine_errors(output), output[-4000:]))
        summary = json.loads(summary_path.read_text(encoding="utf-8"))
        if not summary["pass"] or marker_json(output, "COURSE_SCENERY_SOURCE_LAB_SUMMARY")["checks_failed"] != 0:
            raise LabError("validator run %d reported failures" % attempt)
        summaries.append(summary)
        validator_logs.append(log_path)
    if summaries[0]["hashes"] != summaries[1]["hashes"]:
        raise LabError("hashes differ between runs: %s vs %s" % (summaries[0]["hashes"], summaries[1]["hashes"]))
    for slug in SLUGS:
        engine_hash = summaries[0]["hashes"][slug]["recipe_sha256"]
        if python_hashes.get(slug) != engine_hash:
            raise LabError("%s recipe hash differs: python %s engine %s" % (slug, python_hashes.get(slug), engine_hash))

    rc, probe_output = run([engine, "--headless", "--fixed-fps", "60", "--path", str(stage), "--script",
                            "res://%s/failure_probe.gd" % LAB_REL], env, args.timeout, run_dir / "probe.log", lock)
    probe = marker_json(probe_output, "COURSE_SCENERY_SOURCE_FAILURE_PROBE")
    if rc != 3 or engine_errors(probe_output) or probe["failures"] != [PROBE_FAILURE]:
        raise LabError("failure probe misbehaved rc=%d failures=%s" % (rc, probe["failures"]))

    negative = next(case for case in summaries[0]["cases"] if case["case"] == "negative_controls")
    output = {
        "pass": True,
        "scope": "scenery recipe contract and strict loader evidence only; not landmark art, spectacle runtime, M5.1 or M7.4 acceptance",
        "source": source_note,
        "engine_version": version,
        "python_tests": test_count,
        "python_hashes": python_hashes,
        "engine_checks": summaries[0]["checks"],
        "negative_controls": len(negative["measurements"]),
        "hashes": summaries[0]["hashes"],
        "probe_exit_code": rc,
        "owned_files": owned_files,
        "cases": summaries[0]["cases"],
    }
    if args.summary_out:
        args.summary_out.write_text(json.dumps(output, indent=2, sort_keys=True) + "\n", encoding="utf-8")
    print("COURSE_SCENERY_SOURCE_LAB_PASS python_tests=%s engine_checks=%d negative_controls=%d runs=2 probe_rc=%d engine=%s"
          % (test_count, summaries[0]["checks"], len(negative["measurements"]), rc, version))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except LabError as error:
        print("COURSE_SCENERY_SOURCE_LAB_FAIL " + str(error), file=sys.stderr)
        sys.exit(error.code)
    except (subprocess.TimeoutExpired, subprocess.CalledProcessError, OSError, ValueError, KeyError) as error:
        print("COURSE_SCENERY_SOURCE_LAB_FAIL " + str(error), file=sys.stderr)
        sys.exit(1)
