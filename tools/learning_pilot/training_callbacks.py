#!/usr/bin/env python3
"""M4B v2 stop rules, atomic checkpoint seams and validation-only selection.

This module does not train or evaluate. Validation records must be supplied by the
separately owned evaluator; absent results are refused, never synthesized.
"""
from __future__ import annotations

from collections import Counter
import hashlib
import json
import math
import os
from pathlib import Path
import tempfile
from typing import Callable, Iterable, Mapping, Sequence

from stable_baselines3.common.callbacks import BaseCallback

from curriculum import STAGE_STEPS, TRAINING_DECISIONS

CHECKPOINT_BOUNDARIES = (2048, 4096, 6144, 8192)
IMMEDIATE_ABORT_CATEGORIES = (
    "seed_leakage", "manifest_mismatch", "schema_revision_mismatch",
    "reward_revision_mismatch", "unknown_reward_component", "nonfinite_observation",
    "nonfinite_reward", "worker_failure", "export_parity_exceeded",
)
MIDPOINT_ROWS = 27
FINAL_ROWS = 81


def _fraction(numerator: int, denominator: int, name: str) -> float:
    if type(numerator) is not int or type(denominator) is not int or denominator <= 0:
        raise ValueError(f"{name} requires integer counts and a positive denominator")
    return numerator / denominator


def immediate_abort(flags: Mapping[str, bool], *, export_parity_error: float | None = None) -> list[str]:
    """Return every immediate abort category present (section 9.1)."""
    if export_parity_error is not None and not math.isfinite(export_parity_error):
        raise ValueError("export parity must be finite")
    found = [name for name in IMMEDIATE_ABORT_CATEGORIES if flags.get(name, False)]
    if export_parity_error is not None and export_parity_error > 1e-4:
        found.append("export_parity_exceeded")
    return found


def early_stop(episodes: Sequence[Mapping]) -> list[str]:
    """A/B: strictly >50% over 300 decisions, only after 20 episodes."""
    if len(episodes) < 20:
        return []
    over = sum(int(row["decisions"]) > 300 for row in episodes)
    return ["early_over_300_fraction"] if _fraction(over, len(episodes), "early") > 0.5 else []


def late_stop(episodes: Sequence[Mapping]) -> list[str]:
    """C/D: >10% over 300 OR <90% valid finishes after 10 late episodes."""
    if len(episodes) < 10:
        return []
    over = sum(int(row["decisions"]) > 300 for row in episodes)
    valid = sum(bool(row["valid_finish"]) for row in episodes)
    reasons = []
    if _fraction(over, len(episodes), "late") > 0.10:
        reasons.append("late_over_300_fraction")
    if _fraction(valid, len(episodes), "late finishes") < 0.90:
        reasons.append("late_valid_finish_fraction")
    return reasons


def recovery_stop(episodes: Sequence[Mapping], *, late: bool = False) -> list[str]:
    """Any episode >10; late mean >3.0 only with at least 10 late episodes."""
    recoveries = [_recoveries(row) for row in episodes]
    reasons = ["episode_recoveries_over_10"] if any(value > 10 for value in recoveries) else []
    if late and len(recoveries) >= 10:
        mean = sum(recoveries) / len(recoveries)
        if not math.isfinite(mean):
            raise ValueError("recoveries must be finite integers")
        if mean > 3.0:
            reasons.append("late_mean_recoveries_over_3")
    return reasons


def episode_stop(episode: Mapping, *, stage: str | None = None,
                 immediate_flags: Mapping[str, bool] | None = None,
                 export_parity_error: float | None = None) -> list[str]:
    """Immediate and per-episode rules; call early_stop/late_stop on the batch."""
    if stage not in (None, "A", "B", "C", "D"):
        raise ValueError("unknown stage")
    reasons = immediate_abort(immediate_flags or {}, export_parity_error=export_parity_error)
    reasons.extend(recovery_stop([episode]))
    return reasons


def training_stop(decision_steps: int, elapsed_seconds: float, *, wall_cap_seconds: float = 1200.0) -> str | None:
    """Return the v2 run cap; a wall-capped rollout is unoptimized."""
    if type(decision_steps) is not int or decision_steps < 0:
        raise ValueError("decision steps must be a nonnegative integer")
    if not math.isfinite(elapsed_seconds) or not math.isfinite(wall_cap_seconds) or min(elapsed_seconds, wall_cap_seconds) < 0:
        raise ValueError("wall times must be finite and nonnegative")
    if decision_steps >= TRAINING_DECISIONS:
        return "decision_step_cap"
    if elapsed_seconds >= wall_cap_seconds:
        return "wall_cap"
    return None


def _recoveries(row: Mapping) -> int:
    value = row["recoveries"]
    if type(value) is not int or value < 0:
        raise ValueError("recoveries must be nonnegative integers")
    return value


def recovery_clusters(events: Iterable[Mapping], *, difficulty: str | None = None) -> dict[tuple, int]:
    """Aggregate preserved recovery rows by course revision, difficulty and bin."""
    counts = Counter()
    for event in events:
        if difficulty is not None and event["difficulty"] != difficulty:
            continue
        key = (event["course_revision"], event["difficulty"], math.floor(event["station_m"] / 100))
        counts[key] += int(event["recovery_count"])
    return dict(sorted(counts.items()))


def midpoint_stop(results: Sequence[Mapping]) -> list[str]:
    """Per-style midpoint hard gates, including three events in one route bin."""
    reasons = []
    for result in results:
        style = result["style"]
        rows = result["rows"]
        if len(rows) != MIDPOINT_ROWS:
            raise ValueError(f"{style}: midpoint requires exactly 27 supplied rows")
        recoveries = [_recoveries(row) for row in rows]
        if sum(recoveries) / len(recoveries) > 1.0:
            reasons.append(f"{style}:mean_recoveries_over_1")
        if any(value > 3 for value in recoveries):
            reasons.append(f"{style}:episode_recoveries_over_3")
        events = [event for row in rows for event in row.get("recovery_events", [])]
        if any(count >= 3 for count in recovery_clusters(events).values()):
            reasons.append(f"{style}:reset_cluster")
        if any(row.get("safety_cap") for row in rows):
            reasons.append(f"{style}:safety_cap")
        gates = Counter()
        for row in rows:
            supplied_gates = row.get("recovery_gates", [])
            if len(supplied_gates) != _recoveries(row):
                raise ValueError(f"{style}: recovery_gates must match recoveries for every row")
            gates.update(str(gate) for gate in supplied_gates)
        if any(count >= 2 for count in gates.values()):
            reasons.append(f"{style}:repeated_recovery_gate")
    return reasons


def _count(document: Mapping, name: str) -> int:
    value = document[name]
    if type(value) is not int or value < 0:
        raise ValueError(f"{name} must be a nonnegative integer")
    return value


def validation_hard_gates(validation: Mapping) -> list[str]:
    """Final per-style gates and midpoint gates. Missing data is a hard refusal."""
    reasons = []
    midpoint = validation["midpoint"]
    if sorted(result["style"] for result in midpoint["styles"]) != ["surge", "switch"]:
        raise ValueError("midpoint validation requires exactly one surge and one switch result")
    if midpoint["decision_steps"] != 4096:
        raise ValueError("midpoint seam must be at 4096 decisions")
    reasons.extend(midpoint_stop(midpoint["styles"]))
    final = validation["final"]
    if final["decision_steps"] != 8192:
        raise ValueError("final seam must be at 8192 decisions")
    if sorted(result["style"] for result in final["styles"]) != ["surge", "switch"]:
        raise ValueError("final validation requires exactly one surge and one switch result")
    for result in final["styles"]:
        style = result["style"]
        rows = result["rows"]
        if len(rows) != FINAL_ROWS:
            raise ValueError(f"{style}: final requires exactly 81 supplied rows")
        valid = sum(bool(row["valid_finish"]) for row in rows)
        if valid != FINAL_ROWS:
            reasons.append(f"{style}:valid_finishes")
        for dimension in ("family", "difficulty"):
            counts = Counter(row[dimension] for row in rows if row["valid_finish"])
            groups = (("slower_lead", "faster_pursuer", "off_line_recovery") if dimension == "family"
                      else ("rookie", "racer", "expert"))
            if any(counts[name] != 27 for name in groups):
                reasons.append(f"{style}:{dimension}_finishes")
        if any(row.get(field) for row in rows for field in
               ("safety_cap", "refusal", "environment_error", "over_300")):
            reasons.append(f"{style}:invalid_termination")
        recoveries = [_recoveries(row) for row in rows]
        if sum(recoveries) / len(recoveries) > 1.0 or any(value > 3 for value in recoveries):
            reasons.append(f"{style}:recoveries")
        events = [event for row in rows for event in row.get("recovery_events", [])]
        if any(count >= 3 for count in recovery_clusters(events).values()):
            reasons.append(f"{style}:reset_cluster")
        if _count(result, "emergency_replacements") > 0:
            reasons.append(f"{style}:emergency_replacements")
        proposals = _count(result, "material_proposals")
        corrections = _count(result, "material_corrections")
        if corrections > proposals or (proposals > 0 and corrections / proposals >= 0.05):
            reasons.append(f"{style}:material_correction_rate")
        if proposals == 0:
            # No proposals cannot demonstrate a measured <5% rate.
            reasons.append(f"{style}:missing_material_denominator")
        ratios = result["matched_classic_finish_ratios"]
        if set(ratios) != {"slower_lead", "faster_pursuer", "off_line_recovery", "aggregate"}:
            raise ValueError(f"{style}: finish ratios require three families and aggregate")
        if any(not math.isfinite(float(value)) or not 0.90 <= float(value) <= 1.10 for value in ratios.values()):
            reasons.append(f"{style}:matched_classic_pace")
    return sorted(set(reasons))


def validation_provenance(results: Sequence[Mapping]) -> str:
    """Hash seeds and validation records only, never training telemetry."""
    payload = [{"seed": result["seed"], "validation": result["validation"]} for result in results]
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"), allow_nan=False)
    return hashlib.sha256(canonical.encode()).hexdigest()


def _selection_metrics(validation: Mapping) -> tuple[float, float, float]:
    rows = [row for result in validation["final"]["styles"] for row in result["rows"]]
    recoveries = sum(_recoveries(row) for row in rows) / len(rows)
    clean = sum(bool(row["valid_finish"]) and not row.get("safety_cap") and
                not row.get("refusal") and not row.get("environment_error") and
                not row.get("over_300") and _recoveries(row) == 0 for row in rows) / len(rows)
    material = []
    for result in validation["final"]["styles"]:
        proposals = _count(result, "material_proposals")
        corrections = _count(result, "material_corrections")
        if not proposals:
            raise ValueError("material proposals required for selection")
        material.append(corrections / proposals)
    return recoveries, clean, sum(material) / len(material)


def select_checkpoint(results: Sequence[Mapping]) -> dict:
    """Apply hard gates, then recoveries/clean/material/seed ordering.

    The input is copied into canonical seed order and preserved in the receipt.
    """
    ordered = sorted((json.loads(json.dumps(result, allow_nan=False)) for result in results),
                     key=lambda result: result["seed"])
    if not ordered:
        raise ValueError("no validation results supplied")
    seeds = [result["seed"] for result in ordered]
    if len(set(seeds)) != len(seeds):
        raise ValueError("duplicate training seed")
    candidates = []
    gates = {}
    for result in ordered:
        failures = validation_hard_gates(result["validation"])
        gates[str(result["seed"])] = failures
        if not failures:
            candidates.append(result)
    if not candidates:
        raise ValueError(f"no checkpoint passes hard gates: {gates}")
    def rank(result):
        recoveries, clean, material = _selection_metrics(result["validation"])
        return recoveries, -clean, material, result["seed"]

    ranked = sorted(candidates, key=rank)
    winner = ranked[0]
    return {"selected_seed": winner["seed"], "selected_validation": winner["validation"],
            "selection_basis": "validation_only", "validation_sha256": validation_provenance(ordered),
            "hard_gates": gates, "preserved_results": ordered}


def atomic_write(path: Path, data: bytes) -> str:
    """Write a same-directory temporary file, fsync, then atomically replace."""
    path = Path(path)
    path.parent.mkdir(parents=True, exist_ok=True)
    descriptor, temporary = tempfile.mkstemp(prefix=f".{path.name}.", suffix=".tmp", dir=path.parent)
    try:
        with os.fdopen(descriptor, "wb") as stream:
            stream.write(data)
            stream.flush()
            os.fsync(stream.fileno())
        os.replace(temporary, path)
    except BaseException:
        try:
            os.unlink(temporary)
        except FileNotFoundError:
            pass
        raise
    return hashlib.sha256(path.read_bytes()).hexdigest()


def atomic_torch_save(model, path: Path) -> str:
    """Serialize to bytes before creating the destination temporary file."""
    import io
    import torch
    stream = io.BytesIO()
    torch.save(model, stream)
    return atomic_write(path, stream.getvalue())


class CheckpointValidationCallback(BaseCallback):
    """Atomic checkpoints; validation seams are recorded only when supplied.

    Production uses the default v2 boundaries. An absent supplier defers the
    seam; select_checkpoint refuses a seed without complete validation.
    Custom positive boundaries remain available to small no-optimization tests.
    """

    def __init__(self, output_dir: Path, validate: Callable[[int, Path], Mapping] | None = None,
                 boundaries: Sequence[int] = CHECKPOINT_BOUNDARIES) -> None:
        super().__init__()
        self.output_dir = Path(output_dir)
        self.validate = validate
        self.boundaries = tuple(boundaries)
        if (not self.boundaries or any(type(value) is not int or value <= 0 for value in self.boundaries)
                or tuple(sorted(set(self.boundaries))) != self.boundaries):
            raise ValueError("checkpoint boundaries must be unique positive integers in order")
        self.checkpoints: list[dict] = []
        self.validations: list[dict] = []

    def _on_step(self) -> bool:
        count_now = int(self.num_timesteps)
        saved = {row["decision_steps"] for row in self.checkpoints}
        skipped = [boundary for boundary in self.boundaries
                   if boundary < count_now and boundary not in saved]
        if skipped:
            raise RuntimeError(f"checkpoint boundary skipped: {skipped[0]}")
        for count in (boundary for boundary in self.boundaries
                      if boundary == count_now and boundary not in saved):
            destination = self.output_dir / f"checkpoint-{count}.pt"
            digest = atomic_torch_save({"decision_steps": count,
                                        "policy": self.model.policy.state_dict()}, destination)
            self.checkpoints.append({"decision_steps": count, "path": str(destination), "sha256": digest})
            if count in (4096, TRAINING_DECISIONS) and self.validate is not None:
                supplied = self.validate(count, destination)
                if supplied is None:
                    raise ValueError(f"validation supplier returned no result at {count}")
                if self.boundaries == CHECKPOINT_BOUNDARIES:
                    per_style_rows = MIDPOINT_ROWS if count == 4096 else FINAL_ROWS
                    if (sorted(style["style"] for style in supplied["styles"]) != ["surge", "switch"]
                            or any(len(style["rows"]) != per_style_rows for style in supplied["styles"])):
                        raise ValueError(f"validation must supply {per_style_rows} rows per style at {count}")
                supplied = json.loads(json.dumps(supplied, sort_keys=True, allow_nan=False))
                record = {"decision_steps": count, "result": supplied}
                if self.boundaries == CHECKPOINT_BOUNDARIES:
                    digest = hashlib.sha256(json.dumps(supplied, sort_keys=True, separators=(",", ":"),
                                                       allow_nan=False).encode()).hexdigest()
                    record["validation_sha256"] = digest
                self.validations.append(record)
        return True
