#!/usr/bin/env python3
"""Single launch orchestrator for the preregistered M4B iteration 3 (plan v2).

Subcommands (see ITERATION3.md for the exact procedure):

- ``dry-run`` (alias ``--dry-run``): real no-optimization end-to-end check;
  writes a ledger marked ``check_only``. Its decisions are consumption.
- ``launch``: probe -> section 3.7 projection -> seed 1811 -> seed 1812 when
  section 9 permits -> selection receipt, with one persistent ledger and
  absolute deadlines.
- ``resume``: record an operator decision to start seed 1812 after seed 1811
  did not pass, then run 1812 and selection.
- ``select``: write the I3 selection receipt from a ledger's seed records.

Every process runs from one frozen snapshot: the exact ``git archive`` tar of
``--source-commit`` (read read-only from ``--source-repo``, which may be dirty),
kept in the run directory, extracted and verified by bytes before every child
process and resume. Outputs go to ``work/m4b-iteration3/`` by default.

Exit codes (``Exit``): 0 success; 2 usage; 60 source refused; 61 ledger or
run directory refused; 62 probe gate failed; 63 probe incomplete (deadline or
infrastructure); 64 section 3.7 projection exceeds a cap; 65 seed 1811 did
not pass and seed 1812 requires an operator decision; 66 no eligible seed for
selection; 67 iteration cap reached (decisions, hours or evaluation budget);
68 dry run failed; 69 shared Godot lock unavailable.
"""
from __future__ import annotations

import argparse
from datetime import datetime, timezone
from enum import IntEnum, unique
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
if str(HERE) not in sys.path:
    sys.path.insert(0, str(HERE))

from training_callbacks import (PREREGISTERED_SEEDS, SEED_PASSED_STATUS, VALIDATION_MANIFEST_SHA256,  # noqa: E402
                                atomic_json, is_commit, is_sha256, select_checkpoint)
from frozen_source import ARCHIVE_KIND, SourceRefused, bind as bind_archive, git_readonly, verify as verify_archive  # noqa: E402

LEDGER_SCHEMA = "roadstorm.m4b3.iteration_ledger.v1"
RECEIPT_SCHEMA = "roadstorm.m4b3.selection_receipt.v1"
EXPERIMENT_MANIFEST = "tools/learning_pilot/m4b_experiment_v2.json"
PPO_PILOT = "tools/learning_pilot/ppo_pilot.py"
SHARED_LOCK = "work/agents/coordinator/godot-test.lock"
PROBE_DECISIONS = 512
SEED_DECISIONS = 8192
# Historical evaluation rate: 243 rows in 515 s on the v1 raw path
# (docs/evidence/learning-tactics-metrics-20261202.md), and the v1 training
# throughput range 44.12-46.50 decisions/s (plan section 14).
HISTORICAL_EVALUATION_SECONDS = 515.0
HISTORICAL_EVALUATION_ROWS = 243
HISTORICAL_V1_TRAINING_DECISIONS_PER_SECOND = (44.12, 46.50)
# Actual rows the code runs (interface I2): no Classic at midpoint, one final
# Classic matrix, and the holdout's 81 rows plus the plan 13.7 in-process repeat.
MIDPOINT_ROWS_PER_SEED = 54
FINAL_LEARNED_ROWS_PER_SEED = 162
CLASSIC_FINAL_ROWS = 81
HOLDOUT_ROWS_PROJECTED = 162
# The child's own deadline leaves time to write its summary before the
# orchestrator's SIGTERM at the phase deadline and SIGKILL after the grace.
CHILD_SUMMARY_MARGIN_SECONDS = 15.0
KILL_GRACE_SECONDS = 15.0
DRY_RUN_MINUTES = 20.0
DRY_RUN_EVALUATION_SECONDS = 600.0
LOCK_WAIT_SECONDS = 600.0


@unique
class Exit(IntEnum):
    OK = 0
    USAGE = 2
    SOURCE_REFUSED = 60
    LEDGER_REFUSED = 61
    PROBE_GATE_FAILED = 62
    PROBE_INCOMPLETE = 63
    PROJECTION_EXCEEDS_CAPS = 64
    SEED_1812_REQUIRES_OPERATOR_DECISION = 65
    NO_ELIGIBLE_SEED = 66
    ITERATION_CAP_REACHED = 67
    DRY_RUN_FAILED = 68
    GODOT_LOCK_UNAVAILABLE = 69


class LedgerRefused(RuntimeError):
    pass


def utc(timestamp: float | None = None) -> str:
    moment = datetime.now(timezone.utc) if timestamp is None else datetime.fromtimestamp(timestamp, timezone.utc)
    return moment.strftime("%Y-%m-%dT%H:%M:%S.%fZ")


def sha256_file(path: Path) -> str:
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def _git(root: Path, *arguments: str) -> str:
    return git_readonly(root, *arguments)


def source_identity(root: Path, source_commit: str | None, *, allow_unfrozen: bool = False) -> dict:
    """Refuse a non-git, dirty or wrong-commit source and return its identity.

    ``allow_unfrozen`` permits only uncommitted/untracked paths (recorded) for
    development dry runs; HEAD must still equal the bound commit.
    """
    if not is_commit(source_commit):
        raise SourceRefused("--source-commit must be the exact 40-hex commit SHA")
    root = Path(root).resolve()
    toplevel = Path(_git(root, "rev-parse", "--show-toplevel").strip()).resolve()
    if toplevel != root:
        raise SourceRefused(f"source root {root} is not its own git toplevel ({toplevel})")
    head = _git(root, "rev-parse", "--verify", "HEAD^{commit}").strip()
    tree = _git(root, "rev-parse", "--verify", "HEAD^{tree}").strip()
    dirty = [line[3:] for line in _git(root, "status", "--porcelain=v1", "--untracked-files=all").splitlines()
             if line.strip()]
    if head != source_commit:
        raise SourceRefused(f"source HEAD {head} is not the bound commit {source_commit}")
    if dirty and not allow_unfrozen:
        raise SourceRefused(f"source has {len(dirty)} uncommitted or untracked paths: {dirty[:20]}")
    return {"source_commit": head, "tree": tree, "root": str(root), "frozen": not dirty,
            "dirty_path_count": len(dirty), "dirty_paths": dirty[:200], "allow_unfrozen": bool(allow_unfrozen)}


def bind_snapshot(source_repo: Path, commit: str, run_dir: Path, *, allow_unfrozen: bool) -> dict:
    """Bind every later process to one frozen snapshot of ``commit``.

    The frozen path archives the exact commit read-only from ``source_repo``
    (its HEAD and working tree do not matter), keeps the tar beside the run,
    extracts it and verifies the bytes; see ``frozen_source``. ``allow_unfrozen``
    (dry run only) runs in place at the bound commit and is never frozen or
    launch evidence, whatever the state of that tree.
    """
    run_dir = Path(run_dir)
    if allow_unfrozen:
        source = source_identity(source_repo, commit, allow_unfrozen=True)
        return {**source, "frozen": False, "snapshot": source["root"],
                "snapshot_kind": "in_place_unfrozen_check_only"}
    return bind_archive(source_repo, commit, run_dir)


def verify_snapshot(source: dict) -> None:
    """Before a child process or resume: refuse a frozen snapshot that changed."""
    if source.get("snapshot_kind") == ARCHIVE_KIND:
        verify_archive(source)


def child_source_arguments(source: dict) -> list[str]:
    """Arguments that bind a child to the orchestrator's verified source."""
    if source.get("snapshot_kind") == ARCHIVE_KIND:
        return ["--frozen-archive", source["archive_path"], "--frozen-archive-sha256", source["archive_sha256"]]
    if source.get("snapshot_kind") == "in_place_unfrozen_check_only":
        return ["--allow-unfrozen-source"]
    raise SourceRefused(f"unknown snapshot kind: {source.get('snapshot_kind')}")


def experiment_contract(snapshot: Path) -> dict:
    """Read caps and the classification from the snapshot's preregistered manifest."""
    path = Path(snapshot) / EXPERIMENT_MANIFEST
    document = json.loads(path.read_text())
    unsigned = {key: value for key, value in document.items() if key != "manifest_sha256"}
    digest = hashlib.sha256(json.dumps(unsigned, sort_keys=True, separators=(",", ":"),
                                       allow_nan=False).encode()).hexdigest()
    if digest != document.get("manifest_sha256") or document.get("iteration") != 3:
        raise SourceRefused("experiment manifest self-hash or iteration mismatch")
    caps = document["caps"]
    expected = {"iteration_decisions": 500000, "iteration_local_machine_hours": 8,
                "per_training_seed_decisions": SEED_DECISIONS, "per_training_seed_minutes": 20,
                "all_evaluation_minutes": 30, "probe_minutes": 2}
    if any(caps.get(name) != value for name, value in expected.items()):
        raise SourceRefused(f"experiment caps differ from the preregistered values: {caps}")
    if document["training"]["seed_order"] != list(PREREGISTERED_SEEDS):
        raise SourceRefused("experiment seed order differs from 1811, 1812")
    return {"path": EXPERIMENT_MANIFEST, "sha256": sha256_file(path), "manifest_sha256": digest,
            "iteration": document["iteration"], "classification": document["classification"],
            "prior_optimized_decisions": document["ledger"]["prior_optimized_decisions"],
            "caps": {name: caps[name] for name in expected}}


class GodotLock:
    """Hold the shared coordinator Godot lock for the whole launch (bounded wait)."""

    def __init__(self, path: Path, wait_seconds: float) -> None:
        self.path = Path(path)
        self.path.parent.mkdir(parents=True, exist_ok=True)
        self.handle = self.path.open("a")
        deadline = time.monotonic() + wait_seconds
        while True:
            try:
                fcntl.flock(self.handle, fcntl.LOCK_EX | fcntl.LOCK_NB)
                return
            except BlockingIOError:
                if time.monotonic() >= deadline:
                    self.handle.close()
                    raise TimeoutError(f"shared Godot lock busy for {wait_seconds}s: {self.path}")
                time.sleep(1.0)

    def close(self) -> None:
        fcntl.flock(self.handle, fcntl.LOCK_UN)
        self.handle.close()


class Ledger:
    """Persistent iteration ledger, rewritten atomically after every event."""

    def __init__(self, path: Path, data: dict) -> None:
        self.path = Path(path)
        self.data = data

    @classmethod
    def create(cls, path: Path, data: dict) -> "Ledger":
        if Path(path).exists():
            raise LedgerRefused(f"ledger already exists: {path}")
        ledger = cls(path, data)
        ledger.save()
        return ledger

    @classmethod
    def load(cls, path: Path) -> "Ledger":
        data = json.loads(Path(path).read_text())
        if data.get("schema") != LEDGER_SCHEMA:
            raise LedgerRefused(f"not an iteration ledger: {path}")
        return cls(path, data)

    def save(self) -> str:
        self.data["updated_utc"] = utc()
        return atomic_json(self.path, self.data)

    def phase(self, record: dict) -> None:
        self.data["phases"].append(record)
        consumption = self.data["consumption"]
        consumption["consumed_decisions"] += int(record.get("consumed_decisions") or 0)
        consumption["optimized_decisions"] += int(record.get("optimized_decisions") or 0)
        consumption["check_only_decisions"] += int(record.get("check_only_decisions") or 0)
        consumption["evaluation_seconds"] += float(record.get("evaluation_seconds") or 0.0)
        consumption["evaluation_outer_seconds"] += float(record.get("evaluation_outer_seconds") or 0.0)
        consumption["check_only_evaluation_seconds"] += float(record.get("check_only_evaluation_seconds") or 0.0)
        consumption["process_wall_seconds"] += float(record.get("wall_seconds") or 0.0)
        self.save()

    def finish(self, status: str, code: int, cause: str = "") -> int:
        self.data["outcome"] = {"status": status, "exit_code": int(code), "cause": cause, "recorded_utc": utc()}
        self.save()
        return int(code)


def new_consumption() -> dict:
    return {"consumed_decisions": 0, "optimized_decisions": 0, "check_only_decisions": 0,
            "evaluation_seconds": 0.0, "evaluation_outer_seconds": 0.0,
            "check_only_evaluation_seconds": 0.0, "process_wall_seconds": 0.0}


def run_phase(command: list[str], *, cwd: Path, deadline_unix: float, log_path: Path) -> dict:
    """Run one child in its own process group; SIGTERM at the deadline, then SIGKILL."""
    started = time.time()
    log_path.parent.mkdir(parents=True, exist_ok=True)
    environment = dict(os.environ, PYTHONDONTWRITEBYTECODE="1", GIT_OPTIONAL_LOCKS="0")
    with log_path.open("w") as log:
        process = subprocess.Popen(command, cwd=cwd, stdout=log, stderr=subprocess.STDOUT,
                                   start_new_session=True, env=environment)
        signalled = ""
        try:
            while process.poll() is None:
                now = time.time()
                if now >= deadline_unix + KILL_GRACE_SECONDS and signalled != "SIGKILL":
                    os.killpg(process.pid, signal.SIGKILL)
                    signalled = "SIGKILL"
                elif now >= deadline_unix and not signalled:
                    os.killpg(process.pid, signal.SIGTERM)
                    signalled = "SIGTERM"
                time.sleep(0.5)
        except BaseException:
            try:
                os.killpg(process.pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            process.wait()
            raise
    return {"command": command, "returncode": process.returncode, "orchestrator_signal": signalled or None,
            "started_utc": utc(started), "ended_utc": utc(), "wall_seconds": time.time() - started,
            "deadline_utc": utc(deadline_unix), "log": str(log_path), "log_sha256": sha256_file(log_path)}


def _read_json(path: Path) -> tuple[dict | None, str | None]:
    if not Path(path).is_file():
        return None, None
    return json.loads(Path(path).read_text()), sha256_file(path)


def launch_projection(probe: dict, *, prior_evaluation_seconds: float, consumed_decisions: int,
                      caps: dict, elapsed_iteration_seconds: float, iteration_seconds: float) -> dict:
    """Plan section 3.7 projection from the measured probe throughput.

    The probe measures short-run v2 decisions/s on the training path. Seeds are
    projected as setup + 8,192 / rate + their own matrix rows. Evaluation rows
    use the historical 515 s / 243-row rate scaled by the v2/v1 training-path
    slowdown (never below 1.0, so a faster probe cannot shrink the estimate),
    applied to the rows the code actually runs.
    """
    timing = probe.get("timing") or {}
    rate = timing.get("decisions_per_second")
    setup = timing.get("setup_seconds_before_probe")
    failures = []
    if type(rate) not in (int, float) or not math.isfinite(rate) or rate <= 0:
        return {"pass": False, "failures": ["probe_throughput_unavailable"], "inputs": timing}
    setup = float(setup) if type(setup) in (int, float) and math.isfinite(setup) and setup >= 0 else 0.0
    training_seconds = SEED_DECISIONS / rate
    slowdown = max(1.0, HISTORICAL_V1_TRAINING_DECISIONS_PER_SECOND[1] / rate)
    seconds_per_row = HISTORICAL_EVALUATION_SECONDS / HISTORICAL_EVALUATION_ROWS * slowdown
    seed_rows = {"1811": MIDPOINT_ROWS_PER_SEED + FINAL_LEARNED_ROWS_PER_SEED + CLASSIC_FINAL_ROWS,
                 "1812": MIDPOINT_ROWS_PER_SEED + FINAL_LEARNED_ROWS_PER_SEED}
    seed_seconds = {seed: setup + training_seconds + rows * seconds_per_row for seed, rows in seed_rows.items()}
    evaluation_rows = sum(seed_rows.values()) + HOLDOUT_ROWS_PROJECTED
    evaluation_seconds = prior_evaluation_seconds + evaluation_rows * seconds_per_row
    decisions = consumed_decisions + 2 * SEED_DECISIONS
    wall = elapsed_iteration_seconds + sum(seed_seconds.values()) + HOLDOUT_ROWS_PROJECTED * seconds_per_row
    seed_cap = caps["per_training_seed_minutes"] * 60.0
    if training_seconds > seed_cap:
        failures.append("training_projection_over_20_minutes")
    failures.extend(f"seed_{seed}_wall_projection_over_20_minutes" for seed, value in seed_seconds.items()
                    if value > seed_cap)
    if evaluation_seconds > caps["all_evaluation_minutes"] * 60.0:
        failures.append("evaluation_projection_over_30_minutes")
    if decisions > caps["iteration_decisions"]:
        failures.append("iteration_decision_projection_over_cap")
    if wall > iteration_seconds:
        failures.append("iteration_wall_projection_over_cap")
    return {"pass": not failures, "failures": failures,
            "inputs": {"probe_decisions_per_second": rate, "probe_setup_seconds": setup,
                       "historical_evaluation_seconds": HISTORICAL_EVALUATION_SECONDS,
                       "historical_evaluation_rows": HISTORICAL_EVALUATION_ROWS,
                       "historical_v1_training_decisions_per_second": list(HISTORICAL_V1_TRAINING_DECISIONS_PER_SECOND),
                       "prior_evaluation_seconds": prior_evaluation_seconds},
            "v2_slowdown_factor": slowdown, "seconds_per_evaluation_row": seconds_per_row,
            "training_seconds_per_seed": training_seconds, "seed_wall_seconds": seed_seconds,
            "evaluation_rows": {"midpoint": 2 * MIDPOINT_ROWS_PER_SEED, "final_learned": 2 * FINAL_LEARNED_ROWS_PER_SEED,
                                "final_classic": CLASSIC_FINAL_ROWS, "holdout_including_repeat": HOLDOUT_ROWS_PROJECTED,
                                "total": evaluation_rows},
            "evaluation_seconds_including_prior": evaluation_seconds, "decisions": decisions,
            "iteration_wall_seconds": wall,
            "residual_uncertainty": [
                "The probe runs 64-decision episodes; it does not sample full-episode length or terminal cleanup.",
                "Historical full episodes averaged about 111 (Classic), 125 (Surge) and 228 (Switch) decisions per row "
                "(docs/evidence/learning-styles-20261202.md); a slower learned style lengthens every matrix.",
                "Evaluation rows run in-process without the Python round trip; scaling the historical evaluation "
                "rate by the training-path slowdown is an estimate, enforced at runtime by the shared budget.",
                "Optimizer time is not measured by a no-optimization probe."]}


def _phase_record(name: str, run: dict, document: dict | None, document_path: Path, document_sha: str | None,
                  **fields) -> dict:
    return {"name": name, **run, "document_path": str(document_path), "document_sha256": document_sha,
            "status": (document or {}).get("status", "no_record"),
            "stop_reason": (document or {}).get("stop_reason"),
            "child_exit_code": (document or {}).get("exit_code"), **fields}


def _python_command(args, snapshot: Path) -> list[str]:
    return [args.python, str(Path(snapshot) / PPO_PILOT)]


def _evaluation_remaining(ledger: Ledger) -> float:
    data = ledger.data
    cap = data["experiment"]["caps"]["all_evaluation_minutes"] * 60.0
    return cap - data["prior_consumption"]["prior_evaluation_seconds"] - data["consumption"]["evaluation_seconds"]


def _iteration_check(ledger: Ledger, planned_decisions: int) -> str:
    data = ledger.data
    caps = data["experiment"]["caps"]
    total = (data["consumption"]["consumed_decisions"] + data["prior_consumption"]["check_only_decisions"]
             + planned_decisions)
    if total > caps["iteration_decisions"]:
        return "iteration_decision_cap"
    if time.time() >= data["deadlines"]["iteration_unix"]:
        return "iteration_hour_cap"
    return ""


def run_probe(args, ledger: Ledger) -> int:
    data = ledger.data
    cause = _iteration_check(ledger, PROBE_DECISIONS)
    if cause:
        return ledger.finish("iteration_cap_reached", Exit.ITERATION_CAP_REACHED, cause)
    verify_snapshot(data["source"])
    run_dir = Path(data["run_dir"])
    deadline = min(time.time() + data["experiment"]["caps"]["probe_minutes"] * 60.0, data["deadlines"]["iteration_unix"])
    output = run_dir / "probe"
    command = _python_command(args, data["source"]["snapshot"]) + [
        "--mode", "probe", "--seed", "1811", "--steps", str(PROBE_DECISIONS),
        "--source-commit", data["source"]["source_commit"], *child_source_arguments(data["source"]),
        "--deadline-unix", repr(deadline - CHILD_SUMMARY_MARGIN_SECONDS),
        "--output", str(output), "--godot", args.godot]
    run = run_phase(command, cwd=Path(data["source"]["snapshot"]), deadline_unix=deadline, log_path=run_dir / "probe.log")
    document, digest = _read_json(output / "initialization_probe.json")
    consumed = int((document or {}).get("consumed_decisions", PROBE_DECISIONS if document is None else 0))
    record = _phase_record("probe", run, document, output / "initialization_probe.json", digest,
                           consumed_decisions=consumed, optimized_decisions=0,
                           conservative_charge=document is None)
    ledger.phase(record)
    data["probe"] = {"record_path": str(output / "initialization_probe.json"), "record_sha256": digest,
                     "status": record["status"], "timing": (document or {}).get("timing")}
    ledger.save()
    if run["returncode"] == 0 and record["status"] == "probe_passed" and digest:
        return Exit.OK
    if record["status"] == "probe_gate_failed":
        return ledger.finish("probe_gate_failed", Exit.PROBE_GATE_FAILED, "plan 3.5: stop before training")
    return ledger.finish("probe_incomplete", Exit.PROBE_INCOMPLETE, f"{record['status']}/{record['stop_reason']}")


def run_projection(ledger: Ledger) -> int:
    data = ledger.data
    document, digest = _read_json(Path(data["probe"]["record_path"]))
    if digest != data["probe"]["record_sha256"]:
        return ledger.finish("ledger_refused", Exit.LEDGER_REFUSED, "probe record changed after the probe phase")
    projection = launch_projection(
        document, prior_evaluation_seconds=data["prior_consumption"]["prior_evaluation_seconds"],
        consumed_decisions=data["consumption"]["consumed_decisions"] + data["prior_consumption"]["check_only_decisions"],
        caps=data["experiment"]["caps"], elapsed_iteration_seconds=time.time() - data["deadlines"]["launch_unix"]
        + data["prior_consumption"]["prior_wall_seconds"],
        iteration_seconds=data["experiment"]["caps"]["iteration_local_machine_hours"] * 3600.0)
    data["projection"] = projection
    ledger.save()
    if not projection["pass"]:
        return ledger.finish("projection_exceeds_caps", Exit.PROJECTION_EXCEEDS_CAPS, ",".join(projection["failures"]))
    return Exit.OK


def run_seed(args, ledger: Ledger, seed: int) -> dict:
    """Run one curriculum seed under its absolute 20-minute deadline."""
    data = ledger.data
    verify_snapshot(data["source"])
    run_dir = Path(data["run_dir"])
    seed_cap = data["experiment"]["caps"]["per_training_seed_minutes"] * 60.0
    deadline = min(time.time() + seed_cap, data["deadlines"]["iteration_unix"])
    data["deadlines"]["seeds"][str(seed)] = {"deadline_unix": deadline, "deadline_utc": utc(deadline)}
    budget = _evaluation_remaining(ledger)
    output = run_dir / f"seed-{seed}"
    classic = data.get("classic_reference")
    if classic:
        if sha256_file(Path(classic["path"])) != classic["sha256"]:
            raise LedgerRefused("recorded Classic reference changed on disk")
        classic_args = ["--classic-reference", classic["path"], "--classic-reference-sha256", classic["sha256"]]
    else:
        classic_args = ["--classic-out", str(run_dir / f"classic-final-81-from-seed-{seed}.json")]
    command = _python_command(args, data["source"]["snapshot"]) + [
        "--mode", "curriculum", "--seed", str(seed), "--steps", str(SEED_DECISIONS),
        "--source-commit", data["source"]["source_commit"], *child_source_arguments(data["source"]),
        "--deadline-unix", repr(deadline - CHILD_SUMMARY_MARGIN_SECONDS),
        "--evaluation-budget-seconds", repr(max(budget, 0.0)),
        "--probe-record", data["probe"]["record_path"], "--probe-record-sha256", data["probe"]["record_sha256"],
        "--output", str(output), "--godot", args.godot, *classic_args]
    ledger.save()
    run = run_phase(command, cwd=Path(data["source"]["snapshot"]), deadline_unix=deadline,
                    log_path=run_dir / f"seed-{seed}.log")
    summary, digest = _read_json(output / "summary.json")
    if summary is None:
        # No record survived: charge the maxima rather than assume zero.
        consumed, optimized = SEED_DECISIONS, 0
        evaluation, outer = run["wall_seconds"], run["wall_seconds"]
    else:
        consumed = int(summary.get("consumed_decisions") or 0)
        optimized = int(summary.get("optimized_decision_steps") or 0)
        evaluation_record = summary.get("evaluation") or {}
        evaluation = float(evaluation_record.get("i1_wall_seconds_charged") or 0.0)
        outer = float(evaluation_record.get("outer_wall_seconds") or 0.0)
        for call in evaluation_record.get("calls", []):
            produced = call.get("classic") or {}
            if produced.get("mode") == "out" and is_sha256(produced.get("sha256")) and not data.get("classic_reference"):
                if sha256_file(Path(produced["path"])) == produced["sha256"]:
                    data["classic_reference"] = {"path": produced["path"], "sha256": produced["sha256"],
                                                 "produced_by_seed": seed}
    record = _phase_record(f"seed-{seed}", run, summary, output / "summary.json", digest,
                           seed=seed, consumed_decisions=consumed, optimized_decisions=optimized,
                           evaluation_seconds=evaluation, evaluation_outer_seconds=outer,
                           evaluation_budget_at_start=budget, conservative_charge=summary is None,
                           validated_actor=(summary or {}).get("validated_actor"))
    data["seeds"][str(seed)] = {"summary_path": str(output / "summary.json"), "summary_sha256": digest,
                                "status": record["status"], "stop_reason": record["stop_reason"],
                                "exit_code": run["returncode"]}
    ledger.phase(record)
    return record


def seed_1812_decision(record_1811: dict) -> dict:
    """Plan 9.2: do not automatically start 1812 on the same confirmed defect.

    Seed 1812 starts automatically only after a passing seed 1811. Any other
    outcome (gate failure, online stop, immediate abort, deadline, evaluation
    budget or infrastructure failure) requires a recorded operator decision.
    """
    if record_1811.get("status") == SEED_PASSED_STATUS and record_1811.get("returncode") == 0:
        return {"permitted": True, "automatic": True,
                "basis": "seed 1811 passed midpoint and final validation"}
    return {"permitted": False, "automatic": False, "requires_operator_decision": True,
            "basis": f"seed 1811 ended {record_1811.get('status')}/{record_1811.get('stop_reason')}; "
                     "plan 9.2 forbids starting seed 1812 automatically on a confirmed defect"}


def _seed_result(seed: int, entry: dict, source_commit: str) -> tuple[dict, dict]:
    """Rebuild one seed's selection input from the on-disk evidence bytes."""
    path = Path(entry["summary_path"])
    if not is_sha256(entry.get("summary_sha256")) or sha256_file(path) != entry["summary_sha256"]:
        raise LedgerRefused(f"seed {seed} summary changed after it was recorded")
    summary = json.loads(path.read_text())
    preserved = {"status": summary.get("status"), "stop_reason": summary.get("stop_reason"),
                 "exit_code": summary.get("exit_code"), "summary_path": str(path),
                 "summary_sha256": entry["summary_sha256"],
                 "decision_steps_completed": summary.get("decision_steps_completed"),
                 "optimized_decision_steps": summary.get("optimized_decision_steps"),
                 "validation_passed": (summary.get("validation") or {}).get("passed"),
                 "validation_failures": (summary.get("validation") or {}).get("failures"),
                 "validated_actor": summary.get("validated_actor")}
    result = {"seed": seed, "status": summary.get("status"), "source_commit": summary.get("source", {}).get("source_commit")}
    actor = summary.get("validated_actor")
    document = (summary.get("validation") or {}).get("document")
    if summary.get("status") != SEED_PASSED_STATUS or not isinstance(actor, dict) or not isinstance(document, dict):
        return result, preserved
    for key, file_key in (("sha256", "path"), ("checkpoint_sha256", "checkpoint_path"),
                          ("final_matrix_sha256", "final_matrix_path")):
        if not Path(actor[file_key]).is_file() or sha256_file(Path(actor[file_key])) != actor[key]:
            raise LedgerRefused(f"seed {seed} validated artifact changed on disk: {actor[file_key]}")
    validation = {"manifest_sha256": document.get("manifest_sha256"), "source_commit": source_commit}
    for matrix in ("midpoint", "final"):
        recorded = document[matrix]
        matrix_path = Path(recorded["matrix_path"])
        if sha256_file(matrix_path) != recorded["matrix_sha256"]:
            raise LedgerRefused(f"seed {seed} {matrix} matrix changed on disk")
        if sha256_file(Path(recorded["checkpoint_path"])) != recorded["checkpoint_sha256"]:
            raise LedgerRefused(f"seed {seed} {matrix} checkpoint changed on disk")
        # Selection recomputes every gate from the producer's own bytes.
        produced = json.loads(matrix_path.read_text())
        produced.update({"checkpoint_sha256": recorded["checkpoint_sha256"], "matrix_sha256": recorded["matrix_sha256"],
                         "matrix_path": str(matrix_path)})
        validation[matrix] = produced
    result.update({"actor_sha256": actor["sha256"], "checkpoint_sha256": actor["checkpoint_sha256"],
                   "final_matrix_sha256": actor["final_matrix_sha256"], "validation": validation,
                   "actor_path": actor["path"], "final_matrix_path": actor["final_matrix_path"]})
    return result, preserved


def build_selection_receipt(ledger: Ledger) -> tuple[dict | None, dict]:
    """Return (I3 receipt or None, selection record) without writing anything."""
    data = ledger.data
    source_commit = data["source"]["source_commit"]
    results = []
    seeds = {}
    by_seed = {}
    for seed in PREREGISTERED_SEEDS:
        entry = data["seeds"].get(str(seed))
        if not entry:
            decision = data.get("seed_1812_decision") or {}
            seeds[str(seed)] = {"status": "not_started", "stop_reason": decision.get("basis", "not_started")}
            continue
        result, preserved = _seed_result(seed, entry, source_commit)
        seeds[str(seed)] = preserved
        results.append(result)
        by_seed[seed] = result
    if not results:
        return None, {"error": "no seed ran", "seeds": seeds}
    try:
        selected = select_checkpoint(results)
    except ValueError as error:
        return None, {"error": str(error), "seeds": seeds}
    for seed, failures in selected["hard_gates"].items():
        seeds[seed]["hard_gate_failures"] = failures
        seeds[seed]["ranking_metrics"] = selected["ranking_metrics"].get(seed)
    winner = by_seed[selected["selected_seed"]]
    receipt = {"schema": RECEIPT_SCHEMA, "selected_seed": selected["selected_seed"],
               "selected_actor_path": str(Path(winner["actor_path"]).resolve()),
               "selected_actor_sha256": selected["selected_actor_sha256"],
               "selected_checkpoint_sha256": selected["selected_checkpoint_sha256"],
               "final_matrix_path": str(Path(winner["final_matrix_path"]).resolve()),
               "final_matrix_sha256": selected["selected_final_matrix_sha256"],
               "validation_manifest_sha256": VALIDATION_MANIFEST_SHA256,
               "source_commit": source_commit, "seeds": seeds, "created_utc": utc()}
    return receipt, {"validation_sha256": selected["validation_sha256"], "ranking": selected["ranking"]}


def run_selection(ledger: Ledger) -> int:
    data = ledger.data
    path = Path(data["run_dir"]) / "selection_receipt.json"
    if path.exists():
        return ledger.finish("ledger_refused", Exit.LEDGER_REFUSED, "selection receipt already exists")
    try:
        receipt, record = build_selection_receipt(ledger)
    except LedgerRefused as error:
        return ledger.finish("ledger_refused", Exit.LEDGER_REFUSED, str(error))
    if receipt is None:
        data["selection"] = record
        return ledger.finish("no_eligible_seed", Exit.NO_ELIGIBLE_SEED, record.get("error", ""))
    digest = atomic_json(path, receipt)
    data["selection"] = {**record, "receipt_path": str(path), "receipt_sha256": digest,
                         "selected_seed": receipt["selected_seed"],
                         "selected_actor_sha256": receipt["selected_actor_sha256"],
                         "evaluation_seconds_remaining_for_holdout": _evaluation_remaining(ledger)}
    print(json.dumps({"selection_receipt": str(path), "selection_receipt_sha256": digest,
                      "selected_seed": receipt["selected_seed"]}, sort_keys=True))
    return ledger.finish("selected", Exit.OK)


def _continue_after_1811(args, ledger: Ledger) -> int:
    decision = seed_1812_decision(ledger.data["phases"][-1])
    ledger.data["seed_1812_decision"] = decision
    ledger.save()
    if not decision["permitted"]:
        return ledger.finish("awaiting_seed_1812_decision", Exit.SEED_1812_REQUIRES_OPERATOR_DECISION,
                             decision["basis"])
    return _run_1812_and_select(args, ledger)


def _run_1812_and_select(args, ledger: Ledger) -> int:
    cause = _iteration_check(ledger, SEED_DECISIONS)
    if cause:
        return ledger.finish("iteration_cap_reached", Exit.ITERATION_CAP_REACHED, cause)
    if _evaluation_remaining(ledger) <= 0:
        return ledger.finish("iteration_cap_reached", Exit.ITERATION_CAP_REACHED, "evaluation_budget")
    run_seed(args, ledger, 1812)
    return run_selection(ledger)


def _lock_path(args) -> Path:
    """The coordinator lock serializes Godot across agents sharing one machine.

    ``--godot-lock`` lets a launch from a dedicated clean clone still take the
    shared checkout's lock instead of an unshared lock inside that clone.
    """
    return Path(args.godot_lock or Path(args.source_repo).resolve() / SHARED_LOCK).resolve()


def _prepare_run_dir(path: Path) -> Path:
    path = Path(path).resolve()
    if path.exists() and any(path.iterdir()):
        raise LedgerRefused(f"run directory is not empty: {path}")
    path.mkdir(parents=True, exist_ok=True)
    return path


def _import_check_only(paths: list[Path]) -> tuple[list[dict], dict]:
    imported = []
    totals = {"decisions": 0, "evaluation_seconds": 0.0, "wall_seconds": 0.0}
    for path in paths:
        ledger = Ledger.load(path)
        if ledger.data.get("kind") != "check_only":
            raise LedgerRefused(f"not a check-only ledger: {path}")
        consumption = ledger.data["consumption"]
        imported.append({"path": str(Path(path).resolve()), "sha256": sha256_file(path),
                         "source_commit": ledger.data["source"]["source_commit"],
                         "outcome": ledger.data.get("outcome"),
                         "check_only_decisions": consumption["check_only_decisions"],
                         "check_only_evaluation_seconds": consumption["check_only_evaluation_seconds"],
                         "process_wall_seconds": consumption["process_wall_seconds"]})
        totals["decisions"] += int(consumption["check_only_decisions"])
        totals["evaluation_seconds"] += float(consumption["check_only_evaluation_seconds"])
        totals["wall_seconds"] += float(consumption["process_wall_seconds"])
    return imported, totals


def cmd_launch(args) -> int:
    if not args.authorization.strip():
        raise SystemExit("--authorization must name the explicit training authorization")
    if not math.isfinite(args.prior_evaluation_seconds) or args.prior_evaluation_seconds < 0:
        raise SystemExit("--prior-evaluation-seconds must be finite and nonnegative")
    if args.historical_check_only_decisions < 0:
        raise SystemExit("--historical-check-only-decisions must be nonnegative")
    run_dir = _prepare_run_dir(args.run_dir or ROOT / "work/m4b-iteration3" / f"launch-{args.source_commit[:12]}")
    imported, totals = _import_check_only(args.check_only_ledger)
    source = bind_snapshot(args.source_repo, args.source_commit, run_dir, allow_unfrozen=False)
    experiment = experiment_contract(Path(source["snapshot"]))
    lock = GodotLock(_lock_path(args), args.lock_wait_seconds)
    try:
        launch = time.time()
        prior_wall = totals["wall_seconds"] + args.prior_evaluation_seconds
        iteration_unix = launch + experiment["caps"]["iteration_local_machine_hours"] * 3600.0 - prior_wall
        ledger = Ledger.create(run_dir / "ledger.json", {
            "schema": LEDGER_SCHEMA, "kind": "launch", "created_utc": utc(launch), "run_dir": str(run_dir),
            "authorization": args.authorization, "godot_lock": str(lock.path), "classification": {
                "iteration": experiment["iteration"], "classification": experiment["classification"],
                "rule": "plan 2.1: repeats, check-only processes and repairs are consumption inside iteration 3"},
            "source": source, "experiment": experiment,
            "deadlines": {"launch_unix": launch, "iteration_unix": iteration_unix, "iteration_utc": utc(iteration_unix),
                          "seeds": {}},
            "prior_consumption": {"prior_iterations_optimized_decisions": experiment["prior_optimized_decisions"],
                                  "historical_check_only_decisions": args.historical_check_only_decisions,
                                  "historical_check_only_source": args.historical_check_only_source,
                                  "imported_check_only_ledgers": imported,
                                  "check_only_decisions": totals["decisions"],
                                  "check_only_evaluation_seconds_not_charged_to_30_minute_cap": totals["evaluation_seconds"],
                                  "prior_evaluation_seconds": args.prior_evaluation_seconds,
                                  "prior_evaluation_note": args.prior_evaluation_note,
                                  "prior_wall_seconds": prior_wall},
            "consumption": new_consumption(), "phases": [], "seeds": {}, "outcome": None})
        code = run_probe(args, ledger)
        if code != Exit.OK:
            return code
        code = run_projection(ledger)
        if code != Exit.OK:
            return code
        cause = _iteration_check(ledger, SEED_DECISIONS)
        if cause:
            return ledger.finish("iteration_cap_reached", Exit.ITERATION_CAP_REACHED, cause)
        run_seed(args, ledger, 1811)
        return _continue_after_1811(args, ledger)
    finally:
        lock.close()


def cmd_resume(args) -> int:
    ledger = Ledger.load(args.ledger)
    data = ledger.data
    if data.get("kind") != "launch" or (data.get("outcome") or {}).get("status") != "awaiting_seed_1812_decision":
        raise LedgerRefused("resume requires a launch ledger awaiting the seed 1812 decision")
    if not args.authorize_seed_1812.strip():
        raise SystemExit("--authorize-seed-1812 must record the operator decision")
    verify_snapshot(data["source"])
    lock = GodotLock(_lock_path(args), args.lock_wait_seconds)
    try:
        data["seed_1812_decision"] = {**data["seed_1812_decision"], "permitted": True, "automatic": False,
                                      "operator_authorization": args.authorize_seed_1812, "authorized_utc": utc()}
        data["outcome"] = None
        ledger.save()
        return _run_1812_and_select(args, ledger)
    finally:
        lock.close()


def cmd_select(args) -> int:
    ledger = Ledger.load(args.ledger)
    if ledger.data.get("kind") != "launch":
        raise LedgerRefused("selection requires a launch ledger")
    return run_selection(ledger)


def cmd_dry_run(args) -> int:
    run_dir = _prepare_run_dir(args.run_dir or ROOT / "work/m4b-iteration3" / f"dry-run-{time.strftime('%Y%m%dT%H%M%SZ', time.gmtime())}")
    source = bind_snapshot(args.source_repo, args.source_commit, run_dir, allow_unfrozen=args.allow_unfrozen_source)
    experiment = experiment_contract(Path(source["snapshot"]))
    # In place, the child's own PreparedProject takes the shared lock; holding
    # it here as well would deadlock. A frozen run holds the shared lock beside
    # --source-repo (or --godot-lock) for the whole run; the snapshot's own
    # lock file is private to it, so the child cannot deadlock against it.
    lock = None if args.allow_unfrozen_source else GodotLock(_lock_path(args),
                                                             args.lock_wait_seconds)
    try:
        started = time.time()
        deadline = started + DRY_RUN_MINUTES * 60.0
        ledger = Ledger.create(run_dir / "ledger.json", {
            "schema": LEDGER_SCHEMA, "kind": "check_only", "created_utc": utc(started), "run_dir": str(run_dir),
            "check_only": True, "launch_evidence": bool(source["frozen"]),
            "classification": {"iteration": experiment["iteration"],
                               "rule": "plan 2.1: check-only decisions are iteration 3 consumption"},
            "source": source, "experiment": experiment,
            "deadlines": {"launch_unix": started, "dry_run_unix": deadline}, "consumption": new_consumption(),
            "phases": [], "outcome": None})
        output = run_dir / "dry-run"
        command = _python_command(args, source["snapshot"]) + [
            "--mode", "dry-run", "--seed", "1811", "--source-commit", source["source_commit"],
            "--deadline-unix", repr(deadline - CHILD_SUMMARY_MARGIN_SECONDS),
            "--evaluation-budget-seconds", repr(DRY_RUN_EVALUATION_SECONDS),
            "--dry-run-decisions", str(args.decisions_per_style), "--output", str(output), "--godot", args.godot,
            *child_source_arguments(source)]
        run = run_phase(command, cwd=Path(source["snapshot"]), deadline_unix=deadline, log_path=run_dir / "dry-run.log")
        document, digest = _read_json(output / "dry_run.json")
        evaluation = (document or {}).get("evaluation") or {}
        record = _phase_record("dry-run", run, document, output / "dry_run.json", digest,
                               check_only_decisions=int((document or {}).get("consumed_decisions") or 0),
                               check_only_evaluation_seconds=float(evaluation.get("i1_wall_seconds_charged") or 0.0),
                               conservative_charge=document is None)
        ledger.phase(record)
        if document is not None and document.get("decisions_per_second"):
            ledger.data["indicative_projection_not_authoritative"] = launch_projection(
                {"timing": {"decisions_per_second": document["decisions_per_second"], "setup_seconds_before_probe": 0.0}},
                prior_evaluation_seconds=0.0, consumed_decisions=0, caps=experiment["caps"],
                elapsed_iteration_seconds=0.0, iteration_seconds=experiment["caps"]["iteration_local_machine_hours"] * 3600.0)
            ledger.save()
        if run["returncode"] == 0 and (document or {}).get("pass") is True:
            print(json.dumps({"dry_run": "pass", "ledger": str(ledger.path), "launch_evidence": bool(source["frozen"])}))
            return ledger.finish("dry_run_passed", Exit.OK)
        print(json.dumps({"dry_run": "fail", "ledger": str(ledger.path), "failures": (document or {}).get("failures"),
                          "error": (document or {}).get("error")}))
        return ledger.finish("dry_run_failed", Exit.DRY_RUN_FAILED, f"{record['status']}/{record['stop_reason']}")
    finally:
        if lock is not None:
            lock.close()


def build_parser() -> argparse.ArgumentParser:
    parser = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    sub = parser.add_subparsers(dest="command", required=True)

    def common(command: argparse.ArgumentParser) -> None:
        command.add_argument("--source-repo", type=Path, default=ROOT)
        command.add_argument("--godot", default="godot")
        command.add_argument("--python", default=sys.executable)
        command.add_argument("--lock-wait-seconds", type=float, default=LOCK_WAIT_SECONDS)
        command.add_argument("--godot-lock", type=Path, default=None,
                             help=f"shared Godot lock file (default: <source-repo>/{SHARED_LOCK})")

    dry = sub.add_parser("dry-run", help="real no-optimization end-to-end check (check-only ledger)")
    common(dry)
    dry.add_argument("--source-commit", required=True)
    dry.add_argument("--run-dir", type=Path, default=None)
    dry.add_argument("--decisions-per-style", type=int, default=4)
    dry.add_argument("--allow-unfrozen-source", action="store_true",
                     help="development only: run in place on a dirty tree at the bound commit; never launch evidence")
    launch = sub.add_parser("launch", help="probe, projection, seed 1811, conditional seed 1812, selection")
    common(launch)
    launch.add_argument("--source-commit", required=True)
    launch.add_argument("--run-dir", type=Path, default=None)
    launch.add_argument("--authorization", required=True, help="reference to the explicit training authorization")
    launch.add_argument("--prior-evaluation-seconds", type=float, required=True,
                        help="evaluation seconds already spent in iteration 3 (the 162-row re-baseline)")
    launch.add_argument("--prior-evaluation-note", required=True)
    launch.add_argument("--historical-check-only-decisions", type=int, required=True,
                        help="pre-iteration check-only decisions copied from logs (plan 2.1)")
    launch.add_argument("--historical-check-only-source", required=True)
    launch.add_argument("--check-only-ledger", type=Path, action="append", default=[],
                        help="iteration 3 dry-run ledgers whose decisions are consumption")
    resume = sub.add_parser("resume", help="record the seed 1812 operator decision and continue")
    common(resume)
    resume.add_argument("--ledger", type=Path, required=True)
    resume.add_argument("--authorize-seed-1812", required=True)
    select = sub.add_parser("select", help="write the I3 selection receipt from a launch ledger")
    select.add_argument("--ledger", type=Path, required=True)
    return parser


def main(argv: list[str] | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] == "--dry-run":
        argv[0] = "dry-run"
    args = build_parser().parse_args(argv)
    if getattr(args, "decisions_per_style", 1) < 1 or getattr(args, "decisions_per_style", 1) > 64:
        raise SystemExit("--decisions-per-style must be in [1,64]")
    handlers = {"dry-run": cmd_dry_run, "launch": cmd_launch, "resume": cmd_resume, "select": cmd_select}
    try:
        return int(handlers[args.command](args))
    except SourceRefused as error:
        print(f"ITERATION3_SOURCE_REFUSED: {error}", file=sys.stderr)
        return Exit.SOURCE_REFUSED
    except LedgerRefused as error:
        print(f"ITERATION3_LEDGER_REFUSED: {error}", file=sys.stderr)
        return Exit.LEDGER_REFUSED
    except TimeoutError as error:
        print(f"ITERATION3_LOCK_UNAVAILABLE: {error}", file=sys.stderr)
        return Exit.GODOT_LOCK_UNAVAILABLE


if __name__ == "__main__":
    raise SystemExit(main())
