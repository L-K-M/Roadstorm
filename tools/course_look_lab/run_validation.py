#!/usr/bin/env python3
"""Course look laboratory runner (standard library only).

Builds two frozen plain-source stages from `git archive` with private
HOME/TMPDIR/XDG and `.godot` caches under the checkout's ignored `work/` tree:

* candidate: `--source-sha` (default HEAD) plus the J04-owned overlay from the
  working checkout (course_look.gd, course_scene_instance.gd, palettes, this
  lab). `--no-overlay` tests the committed source alone.
* control: `--control-sha`, a pre-look commit (default 3e3061f), plus only this
  lab directory. It must not contain src/course/course_look.gd.

Expectations, all required for exit 0:

1. candidate headless contract checks pass (rc 0, no failed check);
2. candidate deliberate failure probe exits 3 with a failed check;
3. candidate real-renderer capture `--mode=look` passes the gate (rc 0);
4. candidate `--mode=unmaterialed` (in-tree negative control) fails (rc 1);
5. control `--mode=look` falls back to unmaterialed and fails (rc 1);
6. every capture summary is re-evaluated here from its raw metrics and the
   palette documents, and must agree with the engine's verdicts.

Exit 0 = all expectations met; 1 = a validation expectation failed; 2 =
input, engine, archive, lock or timeout failure. Git is only read.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import math
import os
import pathlib
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile
import time

ROOT = pathlib.Path(__file__).resolve().parents[2]
PINNED_ENGINE = "4.7.2.stable.official.ed1daf0bf"
DEFAULT_CONTROL_SHA = "3e3061f"
LOOK_SOURCE = "src/course/course_look.gd"
OWNED_FILES = ["src/course/course_look.gd", "src/course/course_scene_instance.gd"]
OWNED_DIRS = ["content/courses/palettes", "tools/course_look_lab"]
LAB_DIR = "tools/course_look_lab"
ERROR_MARKERS = ("SCRIPT ERROR", "Parse Error", "Failed to load script", "ERROR:", "USER ERROR:", "FATAL")
COURSE_IDS = [
    "course.riviera_run", "course.alpine_switchback", "course.emerald_rally",
    "course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale",
]
SIGNATURE_SURFACES = [
    ("road", "asphalt"), ("shoulder", "verge"), ("shoulder", "kerb_a"), ("terrain", "terrain"),
    ("tree", "tree_canopy"), ("barrier_wall", "barrier_top"), ("barrier_wall", "barrier_outer"),
    ("cliff", "cliff_face"),
]
SIGNATURE_ENVIRONMENT = ["sky_top", "sky_horizon", "fog_color", "sun_color"]
UNMATERIALED_REQUIRED_FAILURES = {"no_default_material", "pairwise_palette_distance", "road_luma_in_authored_band"}


class SetupError(Exception):
    pass


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("--project", default=str(ROOT))
    parser.add_argument("--godot", default=os.environ.get("ROADSTORM_GODOT", "godot"))
    parser.add_argument("--source-sha", default="HEAD")
    parser.add_argument("--control-sha", default=DEFAULT_CONTROL_SHA)
    parser.add_argument("--no-overlay", action="store_true", help="test the committed source without the working-tree overlay")
    parser.add_argument("--lock", default=None, help="lock file (default work/agents/coordinator/godot-test.lock)")
    parser.add_argument("--lock-wait", type=int, default=600)
    parser.add_argument("--timeout", type=int, default=600, help="seconds per engine invocation")
    parser.add_argument("--work-root", default=None, help="scratch root under the checkout's work/")
    parser.add_argument("--artifact-dir", default=None, help="copy captures and summaries here")
    parser.add_argument("--summary-out", default=None)
    parser.add_argument("--keep-scratch", action="store_true")
    return parser.parse_args()


def git(project: pathlib.Path, *args: str) -> str:
    return subprocess.run(["git", "-C", str(project), *args], check=True, capture_output=True, text=True).stdout.strip()


def sha256_file(path: pathlib.Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as handle:
        for block in iter(lambda: handle.read(1 << 20), b""):
            digest.update(block)
    return digest.hexdigest()


def extract(project: pathlib.Path, sha: str, stage: pathlib.Path, scratch: pathlib.Path) -> str:
    archive = scratch / f"{sha[:12]}.tar"
    with archive.open("wb") as handle:
        subprocess.run(["git", "-C", str(project), "archive", "--format=tar", sha], check=True, stdout=handle)
    stage.mkdir(parents=True)
    with tarfile.open(archive) as tar:
        for member in tar.getmembers():
            target = (stage / member.name).resolve()
            if not str(target).startswith(str(stage.resolve())):
                raise SetupError(f"archive member escapes stage: {member.name}")
        tar.extractall(stage)
    if not (stage / "project.godot").is_file() or (stage / ".git").exists() or (stage / ".godot").exists():
        raise SetupError("invalid plain stage")
    return sha256_file(archive)


def overlay(project: pathlib.Path, stage: pathlib.Path, files: list[str], dirs: list[str]) -> list[dict]:
    """Mirrors owned paths from the working checkout, including deletions."""
    manifest = []
    for rel in files:
        source, target = project / rel, stage / rel
        if source.is_file():
            target.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(source, target)
            manifest.append({"path": rel, "sha256": sha256_file(source)})
        elif target.exists():
            target.unlink()
            manifest.append({"path": rel, "deleted": True})
    for rel in dirs:
        source, target = project / rel, stage / rel
        if target.exists():
            shutil.rmtree(target)
        if not source.is_dir():
            manifest.append({"path": rel, "deleted": True})
            continue
        for path in sorted(source.rglob("*")):
            if not path.is_file() or "__pycache__" in path.parts:
                continue
            relative = path.relative_to(project).as_posix()
            destination = stage / relative
            destination.parent.mkdir(parents=True, exist_ok=True)
            shutil.copy2(path, destination)
            manifest.append({"path": relative, "sha256": sha256_file(path)})
    return manifest


class Engine:
    def __init__(self, godot: str, run_dir: pathlib.Path, timeout: int):
        self.godot = godot
        self.timeout = timeout
        self.env = dict(os.environ)
        for name in ("home", "tmp", "cache", "config", "data"):
            (run_dir / name).mkdir(parents=True, exist_ok=True)
        self.env.update({
            "HOME": str(run_dir / "home"), "TMPDIR": str(run_dir / "tmp"),
            "XDG_CACHE_HOME": str(run_dir / "cache"), "XDG_CONFIG_HOME": str(run_dir / "config"),
            "XDG_DATA_HOME": str(run_dir / "data"), "LC_ALL": "C",
        })

    def run(self, args: list[str], log: pathlib.Path) -> int:
        with log.open("w") as handle:
            process = subprocess.Popen([self.godot, *args], stdout=handle, stderr=subprocess.STDOUT,
                                       env=self.env, start_new_session=True)
            try:
                return process.wait(timeout=self.timeout)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGTERM)
                try:
                    process.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    os.killpg(process.pid, signal.SIGKILL)
                    process.wait()
                raise SetupError(f"engine timed out after {self.timeout}s: {' '.join(args[:6])}")


def clean_log(path: pathlib.Path) -> list[str]:
    return [line.rstrip() for line in path.read_text(errors="replace").splitlines()
            if any(line.startswith(marker) or marker in line[:40] for marker in ERROR_MARKERS)]


def srgb_to_linear(value: float) -> float:
    return value / 12.92 if value <= 0.04045 else ((value + 0.055) / 1.055) ** 2.4


def oklab(hex_color: str) -> tuple[float, float, float]:
    r, g, b = (srgb_to_linear(int(hex_color[i:i + 2], 16) / 255.0) for i in (1, 3, 5))
    l = (0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b) ** (1 / 3)
    m = (0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b) ** (1 / 3)
    s = (0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b) ** (1 / 3)
    return (0.2104542553 * l + 0.7936177850 * m - 0.0040720468 * s,
            1.9779984951 * l - 2.4285922050 * m + 0.4505937099 * s,
            0.0259040371 * l + 0.7827717662 * m - 0.8086757660 * s)


def palette_signatures(stage: pathlib.Path) -> dict[str, dict[str, str]]:
    """Independent signature extraction from the staged palette documents."""
    palettes = stage / "content/courses/palettes"
    base = json.loads((palettes / "base_palette.json").read_text())["colors"]
    out = {}
    for course_id in COURSE_IDS:
        document = json.loads((palettes / (course_id.split(".", 1)[1] + ".json")).read_text())
        signature = {f"{group}.{key}": base[document["surfaces"][group][key]].lower() for group, key in SIGNATURE_SURFACES}
        for key in SIGNATURE_ENVIRONMENT:
            signature["environment." + key] = document["environment"][key].lower()
        out[course_id] = signature
    return out


def palette_distance(a: dict[str, str], b: dict[str, str]) -> float:
    distances = [math.dist(oklab(a[role]), oklab(b[role])) for role in a if role in b]
    return sum(distances) / len(distances)


def reevaluate(summary: dict, stage: pathlib.Path, expect_palettes: bool) -> list[str]:
    """Recomputes every capture assertion from raw metrics; returns disagreements."""
    problems = []
    t = summary["thresholds"]
    expected = {}
    signatures = palette_signatures(stage) if expect_palettes else {}
    for course in summary["courses"]:
        cid = course["course_id"]
        audit = course.get("material_audit", {})
        expected[("no_default_material", cid, "")] = audit.get("visible_meshes", 0) > 0 and audit.get("default_material_meshes", -1) == 0
        band = course.get("road_luminance_band")
        if expect_palettes:
            staged = json.loads((stage / "content/courses/palettes" / (cid.split(".", 1)[1] + ".json")).read_text())
            if band is None or any(abs(x - y) > 1e-6 for x, y in zip(band, staged["road_luminance_band"])):
                problems.append(f"{cid}: road band differs from the staged document")
            if course.get("palette_signature") != signatures[cid]:
                problems.append(f"{cid}: palette signature differs from the staged documents")
        for station in course["stations"]:
            m = station.get("metrics")
            label = station["station"]
            if not m:
                expected[("capture_present", cid, label)] = False
                continue
            if m["pixel_count"] != summary["capture_size"][0] * summary["capture_size"][1]:
                problems.append(f"{cid}/{label}: pixel count does not match the capture size")
            road_ok = m["road_pixels"] >= t["min_road_pixels"]
            expected[("bright_fraction_below_limit", cid, label)] = m["bright_fraction"] < t["max_bright_fraction"]
            expected[("road_luma_below_ceiling", cid, label)] = road_ok and m["road_mean_luma"] < t["road_luma_ceiling"]
            expected[("road_luma_in_authored_band", cid, label)] = bool(
                band is not None and road_ok and band[0] <= m["road_mean_luma"] <= band[1])
            y_road, y_shoulder = m["road_mean_y_deuteranopia"], m["shoulder_mean_y_deuteranopia"]
            ratio = (max(y_road, y_shoulder) + 0.05) / (min(y_road, y_shoulder) + 0.05) if min(y_road, y_shoulder) >= 0 else -1.0
            if abs(ratio - m["contrast_ratio_deuteranopia"]) > 1e-6:
                problems.append(f"{cid}/{label}: contrast ratio does not recompute")
            expected[("road_shoulder_deuteranopia_contrast", cid, label)] = (
                m["shoulder_pixels"] >= t["min_shoulder_pixels"] and ratio >= t["min_deuteranopia_contrast"])
    for pair in summary["pairs"]:
        key = ("pairwise_palette_distance", f"{pair['a']}|{pair['b']}", "")
        if expect_palettes:
            distance = palette_distance(signatures[pair["a"]], signatures[pair["b"]])
            if abs(distance - pair["palette_distance"]) > 1e-4:
                problems.append(f"{key[1]}: palette distance {pair['palette_distance']} recomputes as {distance}")
            expected[key] = distance >= t["min_palette_distance"]
        else:
            expected[key] = False
    reported = {(a["name"], a["subject"], a["station"]): a["pass"] for a in summary["assertions"]}
    if set(reported) != set(expected):
        problems.append(f"assertion sets differ: engine {len(reported)} vs runner {len(expected)}")
    for key, value in expected.items():
        if reported.get(key) != value:
            problems.append(f"verdict differs for {key}: engine {reported.get(key)} runner {value}")
    overall = all(expected.values()) and not any(f.startswith(("setup:", "renderer:")) for f in summary["failed_assertions"])
    if overall != summary["pass"]:
        problems.append(f"overall verdict differs: engine {summary['pass']} runner {overall}")
    return problems


def acquire_lock(path: pathlib.Path, wait: int):
    path.parent.mkdir(parents=True, exist_ok=True)
    handle = path.open("a+")
    deadline = time.monotonic() + wait
    while True:
        try:
            fcntl.flock(handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return handle
        except BlockingIOError:
            if time.monotonic() >= deadline:
                handle.close()
                raise SetupError(f"lock not acquired within {wait}s: {path}")
            time.sleep(2)


def main() -> int:
    args = parse_args()
    project = pathlib.Path(args.project).resolve()
    if not (project / "project.godot").is_file() or not (project / ".git").exists():
        print("project must be a Roadstorm git checkout", file=sys.stderr)
        return 2
    work_root = pathlib.Path(args.work_root or project / "work/course_look_lab").resolve()
    if not str(work_root).startswith(str((project / "work").resolve())):
        print("work root must be under the checkout's ignored work/", file=sys.stderr)
        return 2
    work_root.mkdir(parents=True, exist_ok=True)
    run_dir = pathlib.Path(tempfile.mkdtemp(prefix="course-look.", dir=work_root))
    logs = run_dir / "logs"
    logs.mkdir()
    report: dict = {"schema": "roadstorm.course_look_lab.runner.v1", "expectations": {}, "problems": []}
    status = 0
    lock_handle = None
    try:
        source_sha = git(project, "rev-parse", "--verify", f"{args.source_sha}^{{commit}}")
        control_sha = git(project, "rev-parse", "--verify", f"{args.control_sha}^{{commit}}")
        report.update({"project_head": git(project, "rev-parse", "HEAD"), "source_sha": source_sha,
                       "control_sha": control_sha, "overlay_applied": not args.no_overlay})
        candidate, control = run_dir / "candidate", run_dir / "control"
        report["source_archive_sha256"] = extract(project, source_sha, candidate, run_dir)
        report["control_archive_sha256"] = extract(project, control_sha, control, run_dir)
        report["overlay"] = [] if args.no_overlay else overlay(project, candidate, OWNED_FILES, OWNED_DIRS)
        report["control_overlay"] = overlay(project, control, [], [LAB_DIR])
        if (control / LOOK_SOURCE).exists():
            raise SetupError(f"control {control_sha} already contains {LOOK_SOURCE}; choose a pre-look commit")
        if not (candidate / LOOK_SOURCE).exists():
            raise SetupError(f"candidate lacks {LOOK_SOURCE}")
        lock_path = pathlib.Path(args.lock or project / "work/agents/coordinator/godot-test.lock")
        lock_handle = acquire_lock(lock_path, args.lock_wait)
        report["lock"] = str(lock_path)
        engine = Engine(args.godot, run_dir, args.timeout)
        engine.run(["--version"], logs / "version.log")
        version = (logs / "version.log").read_text().strip().splitlines()[-1]
        report["engine_version"] = version
        if PINNED_ENGINE not in version:
            raise SetupError(f"engine mismatch: {version}")
        for name, stage in (("candidate", candidate), ("control", control)):
            if engine.run(["--headless", "--path", str(stage), "--import"], logs / f"{name}-import.log") != 0:
                raise SetupError(f"{name} import failed")
        out = run_dir / "artifacts"

        def expect(name: str, ok: bool, detail: object) -> None:
            nonlocal status
            report["expectations"][name] = {"pass": ok, "detail": detail}
            if not ok:
                status = 1

        out.mkdir(parents=True, exist_ok=True)
        rc = engine.run(["--headless", "--path", str(candidate), "--script",
                         f"res://{LAB_DIR}/validate_course_look_lab.gd", "--",
                         f"--summary-out={out / 'headless_summary.json'}"], logs / "headless.log")
        headless = json.loads((out / "headless_summary.json").read_text()) if (out / "headless_summary.json").is_file() else {}
        expect("headless_contract_checks", rc == 0 and headless.get("pass") is True and headless.get("checks", 0) > 0
               and not clean_log(logs / "headless.log"),
               {"rc": rc, "cases": headless.get("cases"), "checks": headless.get("checks"),
                "checks_failed": headless.get("checks_failed"), "log_errors": clean_log(logs / "headless.log")[:5]})

        rc = engine.run(["--headless", "--path", str(candidate), "--script", f"res://{LAB_DIR}/failure_probe.gd"],
                        logs / "failure-probe.log")
        probe_text = (logs / "failure-probe.log").read_text(errors="replace")
        expect("failure_probe_detected", rc == 3 and "CHECKS_FAILED=1" in probe_text, {"rc": rc})

        captures = {}
        for name, stage, mode, expected_rc in (
            ("candidate_look", candidate, "look", 0),
            ("candidate_unmaterialed_control", candidate, "unmaterialed", 1),
            ("pre_look_build_control", control, "look", 1),
        ):
            target = out / name
            rc = engine.run(["--path", str(stage), "--rendering-method", "gl_compatibility", "--resolution", "640x360",
                             "--script", f"res://{LAB_DIR}/capture_course_look.gd", "--",
                             f"--output-dir={target}", f"--mode={mode}"], logs / f"{name}.log")
            summary_path = target / "summary.json"
            summary = json.loads(summary_path.read_text()) if summary_path.is_file() else {}
            captures[name] = summary
            errors = clean_log(logs / f"{name}.log")
            problems = reevaluate(summary, stage, mode == "look" and stage == candidate) if summary else ["no summary"]
            detail = {"rc": rc, "mode": summary.get("mode"), "pass": summary.get("pass"),
                      "failed_kinds": summary.get("failed_kinds"), "notes": summary.get("notes"),
                      "assertions": summary.get("assertion_count"), "failed": len(summary.get("failed_assertions", [])),
                      "renderer": summary.get("renderer"), "reevaluation_problems": problems[:10], "log_errors": errors[:5]}
            ok = rc == expected_rc and not errors and not problems and bool(summary)
            if expected_rc == 0:
                ok = ok and summary.get("pass") is True and summary.get("mode") == "look"
            else:
                kinds = set((summary.get("failed_kinds") or {}).keys())
                ok = ok and summary.get("pass") is False and summary.get("mode") == "unmaterialed" \
                    and UNMATERIALED_REQUIRED_FAILURES <= kinds
                if name == "pre_look_build_control":
                    ok = ok and any("course_look_unavailable" in note for note in summary.get("notes", []))
            expect(name, ok, detail)
        report["captures"] = {name: {
            "mode": s.get("mode"), "pass": s.get("pass"), "failed_kinds": s.get("failed_kinds"),
            "stations": [{"course": c["course_id"], "station": st["station"],
                          **{k: st.get("metrics", {}).get(k) for k in (
                              "bright_fraction", "road_mean_luma", "shoulder_mean_luma", "contrast_ratio_deuteranopia",
                              "road_pixels", "shoulder_pixels")},
                          "draw_calls": st.get("draw_calls")}
                         for c in s.get("courses", []) for st in c.get("stations", [])],
            "pairs": s.get("pairs"),
        } for name, s in captures.items()}
        if args.artifact_dir:
            destination = pathlib.Path(args.artifact_dir)
            destination.mkdir(parents=True, exist_ok=True)
            shutil.copytree(out, destination, dirs_exist_ok=True)
            shutil.copytree(logs, destination / "logs", dirs_exist_ok=True)
    except (SetupError, subprocess.CalledProcessError, OSError, json.JSONDecodeError) as error:
        report["setup_error"] = str(error)
        status = 2
    finally:
        if lock_handle is not None:
            lock_handle.close()
    report["status"] = status
    report["pass"] = status == 0
    text = json.dumps(report, indent=2, sort_keys=True)
    if args.summary_out:
        pathlib.Path(args.summary_out).write_text(text + "\n")
    for name, item in report["expectations"].items():
        print(f"{'PASS' if item['pass'] else 'FAIL'} {name}")
    if not args.keep_scratch:
        shutil.rmtree(run_dir, ignore_errors=True)
        if run_dir.exists():
            print(f"cleanup failed: {run_dir}", file=sys.stderr)
            status = max(status, 1)
    if status == 0:
        print(f"PASS course_look_lab source={report.get('source_sha')} control={report.get('control_sha')}")
    else:
        print(f"FAIL course_look_lab status={status} {report.get('setup_error', '')}", file=sys.stderr)
    return status


if __name__ == "__main__":
    sys.exit(main())
