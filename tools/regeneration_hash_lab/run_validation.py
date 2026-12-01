#!/usr/bin/env python3
"""Frozen-source, two-independent-stage normalized regeneration verification.

Only read-only Git commands are used. Product code and the course recipe enter
through git archive; the owned laboratory alone may be overlaid from the working
checkout. All imports, caches and artifacts live in private scratch directories.
"""

from __future__ import annotations

import argparse
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tarfile
import tempfile

SCHEMA = "roadstorm.regeneration_hash_lab.summary.v1"
PIN = "4.7.2.stable.official.ed1daf0bf"
DECIMAL_PLACES = 6
CROSS_HOST_NOTE = (
    "Non-normative: float32 geometry can differ across CPU/OS/Godot hosts. "
    "This lab proves equality of normalized hashes for two independent stages "
    "on one host with the pinned engine. It does not prove bit-identical "
    "cross-host output or a cross-host tolerance policy. Cross-host semantic "
    "tolerances remain a separate M2.1 condition."
)
LIMITATIONS = [
    "Does not claim M2.1 or milestone acceptance.",
    "Same-host independent processes only; no cross-host comparison was run.",
    "Normalization rounds finite binary floats to 6 decimal places and maps -0.0 to 0.0; it is a lab normalization, not a ratified cross-host tolerance.",
    "Static Riviera bake/instantiation/clearance only; no rendering, gameplay, drivability, export or performance claim.",
    "Default input is the committed Riviera recipe, not a recipe from another agent.",
    "The remaining M2.1 spline/mesh/collision feature and semantic-tolerance conditions still require separate evidence and review.",
]


class Failure(Exception):
    pass


def sha256_file(path: Path) -> str:
    digest = hashlib.sha256()
    with path.open("rb") as stream:
        for block in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(block)
    return digest.hexdigest()


def canonical_bytes(value) -> bytes:
    def normalize(item):
        if isinstance(item, float):
            if not math.isfinite(item):
                raise Failure("nonfinite float cannot be normalized")
            rounded = round(item, DECIMAL_PLACES)
            return 0.0 if rounded == 0 else rounded
        if isinstance(item, dict):
            return {key: normalize(item[key]) for key in sorted(item)}
        if isinstance(item, list):
            return [normalize(entry) for entry in item]
        return item

    return json.dumps(
        normalize(value), sort_keys=True, separators=(",", ":"),
        ensure_ascii=False, allow_nan=False,
    ).encode("utf-8")


def normalized_hash(value) -> str:
    return hashlib.sha256(canonical_bytes(value)).hexdigest()


def run_bounded(command: list[str], env: dict, log: Path, timeout: int) -> None:
    log.parent.mkdir(parents=True, exist_ok=True)
    with log.open("wb") as output:
        process = subprocess.Popen(
            command, env=env, stdout=output, stderr=subprocess.STDOUT,
            start_new_session=True,
        )
        try:
            code = process.wait(timeout=timeout)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=3)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            raise Failure(f"command timed out after {timeout}s; see {log}")
    if code != 0:
        raise Failure(f"command exited {code}; see {log}")
    text = log.read_text(encoding="utf-8", errors="replace")
    errors = [
        line for line in text.splitlines()
        if line.startswith(("ERROR:", "SCRIPT ERROR:", "FATAL:", "USER ERROR:"))
        or line.startswith(("Failed to load script", "Parse Error"))
    ]
    if errors:
        raise Failure(f"engine errors in {log}: {errors[:3]}")


def private_environment(stage: Path) -> dict:
    env = os.environ.copy()
    home = stage / "private-home"
    for name, directory in (
        ("HOME", home), ("TMPDIR", stage / "tmp"),
        ("XDG_CACHE_HOME", stage / "cache"), ("XDG_CONFIG_HOME", stage / "config"),
        ("XDG_DATA_HOME", stage / "data"),
    ):
        directory.mkdir(parents=True, exist_ok=True)
        env[name] = str(directory)
    return env


def extract_archive(archive: Path, stage: Path) -> None:
    stage.mkdir(parents=True)
    with tarfile.open(archive, "r:") as source:
        for member in source.getmembers():
            target = (stage / member.name).resolve()
            if not target.is_relative_to(stage.resolve()):
                raise Failure(f"unsafe archive member: {member.name}")
            if member.issym() or member.islnk():
                raise Failure(f"archive links are not accepted: {member.name}")
        source.extractall(stage, filter="data")
    if not (stage / "project.godot").is_file():
        raise Failure("archive has no project.godot")
    if (stage / ".git").exists() or (stage / ".godot").exists():
        raise Failure("archive is not a plain source tree")


def collect_stage(
    stage: Path, godot: str, artifact: Path, log_root: Path, timeout: int,
) -> dict:
    env = private_environment(stage)
    base = [godot, "--headless", "--fixed-fps", "60", "--path", str(stage)]
    run_bounded(
        [godot, "--headless", "--path", str(stage), "--import"],
        env, log_root / "import.log", timeout,
    )
    run_bounded(
        base + ["--script", "res://tools/regeneration_hash_lab/collect.gd",
                "--", f"--out={artifact}"],
        env, log_root / "collect.log", timeout,
    )
    data = json.loads(artifact.read_text(encoding="utf-8"))
    if data.get("ok") is not True:
        raise Failure(f"collector refused stage {stage.name}: {data}")
    return data


def artifact_hashes(data: dict) -> dict[str, str]:
    hashes = {
        "route": normalized_hash(data["route"]),
        "scene_description": normalized_hash(data["scene_description"]),
        "built_tree": normalized_hash(data["built_tree"]),
        "strip_bake": normalized_hash(data["strip_chunks"]),
        "clearance_summary": normalized_hash(data["clearance"]),
    }
    for key in sorted(data["generator_elements"]):
        hashes[f"generator_element.{key}"] = normalized_hash(
            data["generator_elements"][key]
        )
    return hashes


def mutate_recipe(stage: Path) -> None:
    path = stage / "content/courses/riviera_run.json"
    recipe = json.loads(path.read_text(encoding="utf-8"))
    width = recipe["knots"][0]["width_m"]
    if width != 16.0:
        raise Failure(f"failure probe expected first width 16.0, got {width}")
    recipe["knots"][0]["width_m"] = 17.0
    path.write_text(json.dumps(recipe, indent=2) + "\n", encoding="utf-8")


def gate(checks: list[dict], name: str, condition: bool, detail="") -> None:
    checks.append({"name": name, "pass": bool(condition), "detail": detail})


def verify(project: Path, godot: str, lock: Path, source_sha: str | None,
           work_root: Path, timeout: int, keep: bool) -> dict:
    checks: list[dict] = []
    head = subprocess.check_output(
        ["git", "-C", str(project), "rev-parse", "--verify", "HEAD^{commit}"],
        text=True,
    ).strip()
    revision = subprocess.check_output(
        ["git", "-C", str(project), "rev-parse", "--verify", f"{source_sha or head}^{{commit}}"],
        text=True,
    ).strip()
    gate(checks, "source_revision_resolved", len(revision) == 40, revision)
    work_root.mkdir(parents=True, exist_ok=True)
    if not work_root.resolve().is_relative_to((project / "work").resolve()):
        raise Failure("--work-root must stay under the checkout's work/ tree")
    run_dir = Path(tempfile.mkdtemp(prefix="regeneration-hash.", dir=work_root))
    print(f"[regeneration-hash] private run: {run_dir}", flush=True)
    lock.parent.mkdir(parents=True, exist_ok=True)
    with lock.open("a+") as lock_stream:
        fcntl.flock(lock_stream, fcntl.LOCK_EX | fcntl.LOCK_NB)
        print(f"[regeneration-hash] shared lock: {lock}", flush=True)
        try:
            version = subprocess.check_output([godot, "--version"], text=True, timeout=timeout).strip()
            gate(checks, "pinned_engine", version == PIN, version)
            if version != PIN:
                raise Failure(f"engine is not pinned {PIN}: {version}")
            archive = run_dir / "source.tar"
            with archive.open("wb") as output:
                subprocess.run(
                    ["git", "-C", str(project), "archive", "--format=tar", revision],
                    stdout=output, check=True,
                )
            archive_sha = sha256_file(archive)
            gate(checks, "source_archive_nonempty", archive.stat().st_size > 0, str(archive.stat().st_size))
            overlay_root = project / "tools/regeneration_hash_lab"
            overlay_files = sorted(
                path for path in overlay_root.rglob("*")
                if path.is_file() and "__pycache__" not in path.parts
                and path.suffix != ".pyc"
            )
            gate(checks, "owned_overlay_present", bool(overlay_files))
            overlay_hashes = {
                str(path.relative_to(project)): sha256_file(path) for path in overlay_files
            }
            overlay_manifest = normalized_hash(overlay_hashes)
            stages = {}
            for name in ("stage_a", "stage_b"):
                stage = run_dir / name
                extract_archive(archive, stage)
                for relative in overlay_hashes:
                    destination = stage / relative
                    destination.parent.mkdir(parents=True, exist_ok=True)
                    shutil.copy2(project / relative, destination)
                    if sha256_file(destination) != overlay_hashes[relative]:
                        raise Failure(f"overlay verification failed: {relative}")
                stages[name] = collect_stage(
                    stage, godot, run_dir / f"{name}.json", run_dir / name / "logs", timeout,
                )
                gate(checks, f"{name}_private_home", (stage / "private-home").is_dir())
                gate(checks, f"{name}_no_live_cache_links", not (stage / ".godot").is_symlink())
            hashes_a = artifact_hashes(stages["stage_a"])
            hashes_b = artifact_hashes(stages["stage_b"])
            expected_keys = {
                "route", "scene_description", "built_tree", "strip_bake", "clearance_summary",
                "generator_element.shoulder", "generator_element.terrain",
                "generator_element.tunnel", "generator_element.barrier_wall",
                "generator_element.barrier_posts", "generator_element.bridge_deck",
                "generator_element.bridge_piers", "generator_element.tree",
                "generator_element.cliff", "generator_element.sign",
            }
            gate(checks, "artifact_inventory", set(hashes_a) == expected_keys,
                 json.dumps(sorted(hashes_a)))
            gate(checks, "artifact_inventory_independent", set(hashes_b) == expected_keys)
            for key in sorted(expected_keys):
                gate(checks, f"repeat.{key}", hashes_a.get(key) == hashes_b.get(key),
                     f"{hashes_a.get(key)} == {hashes_b.get(key)}")
            course = project / "content/courses/riviera_run.json"
            course_sha = sha256_file(course)
            staged_course = run_dir / "stage_a/content/courses/riviera_run.json"
            gate(checks, "course_matches_frozen_input", course_sha == sha256_file(staged_course), course_sha)

            mutated_stage = run_dir / "stage_mutated"
            extract_archive(archive, mutated_stage)
            for relative in overlay_hashes:
                destination = mutated_stage / relative
                destination.parent.mkdir(parents=True, exist_ok=True)
                shutil.copy2(project / relative, destination)
            mutate_recipe(mutated_stage)
            mutated_course_sha = sha256_file(mutated_stage / "content/courses/riviera_run.json")
            gate(checks, "probe.input_hash_changed", mutated_course_sha != course_sha)
            mutated = collect_stage(
                mutated_stage, godot, run_dir / "stage_mutated.json",
                run_dir / "stage_mutated" / "logs", timeout,
            )
            hashes_mutated = artifact_hashes(mutated)
            changed = sorted(key for key in expected_keys if hashes_a[key] != hashes_mutated[key])
            for key in ("route", "scene_description", "built_tree", "strip_bake"):
                gate(checks, f"probe.{key}_changed", key in changed)
            changed_elements = [key for key in changed if key.startswith("generator_element.")]
            gate(checks, "probe.generator_outputs_changed", len(changed_elements) >= 1,
                 json.dumps(changed_elements))
            clearance = stages["stage_a"]["clearance"]
            gate(checks, "baseline.clearance_passed", clearance.get("pass") is True,
                 str(clearance.get("failure_count")))
            gate(checks, "baseline.clearance_count", clearance.get("check_count") == 584,
                 str(clearance.get("check_count")))
            gate(checks, "baseline.instance_root_detached",
                 stages["stage_a"]["instance_summary"].get("root_detached") is True)
            summary = {
                "schema": SCHEMA,
                "pass": all(item["pass"] for item in checks),
                "checks": len(checks),
                "checks_failed": sum(not item["pass"] for item in checks),
                "inputs": {
                    "project_head_sha": head,
                    "source_revision": revision,
                    "source_archive_sha256": archive_sha,
                    "overlay_manifest_sha256": overlay_manifest,
                    "overlay_files": overlay_hashes,
                    "course_path": "content/courses/riviera_run.json",
                    "course_sha256": course_sha,
                    "mutated_course_sha256": mutated_course_sha,
                    "options": {
                        "arc_spacing_m": 2.0, "closed_frame_table": True,
                        "scene_bake": "all committed defaults",
                        "clearance": {"runoff_m": 2.0, "clearance_margin_m": 1.0},
                        "normalization": {
                            "decimal_places": DECIMAL_PLACES,
                            "json": "UTF-8, sorted keys, no whitespace, finite floats only",
                            "negative_zero": "normalized to 0.0",
                        },
                        "mutation": {"path": "knots[0].width_m", "from": 16.0, "to": 17.0},
                    },
                },
                "engine": {"version": version, "binary": godot},
                "host": {"system": sys.platform, "machine": os.uname().machine},
                "independent_stages": ["stage_a", "stage_b"],
                "normalized_sha256": {"stage_a": hashes_a, "stage_b": hashes_b},
                "failure_probe": {
                    "passed": all(checks_item["pass"] for checks_item in checks
                                  if checks_item["name"].startswith("probe.")),
                    "changed_artifacts": changed,
                    "stage_mutated": hashes_mutated,
                },
                "cross_host_semantic_tolerance": {"normative": False, "note": CROSS_HOST_NOTE},
                "remaining_limitations": LIMITATIONS,
                "checks_detail": checks,
                "scratch_removed": False,
            }
            return summary
        finally:
            if keep:
                print(f"[regeneration-hash] scratch kept: {run_dir}", flush=True)
            else:
                shutil.rmtree(run_dir)
                print("[regeneration-hash] scratch removed", flush=True)


def main() -> int:
    script = Path(__file__).resolve()
    project_default = script.parents[2]
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--project", type=Path, default=project_default)
    parser.add_argument("--godot", default=os.environ.get(
        "ROADSTORM_GODOT",
        str(project_default / "work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"),
    ))
    parser.add_argument("--lock", type=Path,
                        default=project_default / "work/agents/coordinator/godot-test.lock")
    parser.add_argument("--source-sha")
    parser.add_argument("--work-root", type=Path,
                        default=project_default / "work/regeneration_hash_lab")
    parser.add_argument("--timeout", type=int, default=300)
    parser.add_argument("--summary-out", type=Path, required=True)
    parser.add_argument("--keep-scratch", action="store_true")
    args = parser.parse_args()
    if args.timeout <= 0:
        parser.error("--timeout must be positive")
    project = args.project.resolve()
    try:
        summary = verify(
            project, args.godot, args.lock, args.source_sha,
            args.work_root.resolve(), args.timeout, args.keep_scratch,
        )
        summary["scratch_removed"] = not args.keep_scratch
        args.summary_out.parent.mkdir(parents=True, exist_ok=True)
        args.summary_out.write_text(json.dumps(summary, indent=2, sort_keys=True) + "\n", encoding="utf-8")
        print(json.dumps({
            "schema": SCHEMA, "pass": summary["pass"], "checks": summary["checks"],
            "checks_failed": summary["checks_failed"],
            "failure_probe": summary["failure_probe"]["passed"],
            "summary": str(args.summary_out),
        }, sort_keys=True))
        return 0 if summary["pass"] else 1
    except (Failure, OSError, subprocess.SubprocessError, ValueError) as error:
        print(f"regeneration_hash_lab: {error}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
