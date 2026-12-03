#!/usr/bin/env python3
"""M4B v2 stop rules, post-update checkpoint seams and validation-only selection.

This module does not train or evaluate. Validation records must be supplied by the
separately owned evaluator; absent results are refused, never synthesized.

Matrix documents follow interface I1 (``roadstorm.learning_intent_matrix.v1``
plus ``wall_seconds``, ``rows_executed``, ``classic_rows_executed``, ``matrix``,
``actor_sha256``, ``source_commit`` and per-style clean-pass counts). Every
counter that a gate reads is recomputed from typed rows; a reported aggregate
that disagrees with its rows is refused as corrupt evidence.
"""
from __future__ import annotations

from collections import Counter
import hashlib
import json
import math
import os
from pathlib import Path
import re
import tempfile
from typing import Callable, Iterable, Mapping, Sequence

from curriculum import FAMILIES, DIFFICULTIES, TRAINING_DECISIONS

CHECKPOINT_BOUNDARIES = (2048, 4096, 6144, 8192)
# Matrix seams. Both run after the optimizer update that completes the count.
VALIDATION_SEAMS = {4096: "midpoint", TRAINING_DECISIONS: "final"}
PREREGISTERED_SEEDS = (1811, 1812)
IMMEDIATE_ABORT_CATEGORIES = (
    "seed_leakage", "manifest_mismatch", "schema_revision_mismatch",
    "reward_revision_mismatch", "unknown_reward_component", "reward_component_contract",
    "nonfinite_observation", "nonfinite_reward", "worker_failure", "export_parity_exceeded",
)
EXPORT_PARITY_LIMIT = 1e-4
MIDPOINT_ROWS = 27
FINAL_ROWS = 81
STYLES = ("surge", "switch")
MATRIX_SCHEMA = "roadstorm.learning_intent_matrix.v1"
# Status written by ppo_pilot for a curriculum seed whose midpoint and final
# matrices passed. Selection admits no other status.
SEED_PASSED_STATUS = "curriculum_seed_passed_not_m4b_acceptance"
VALIDATION_MANIFEST_PATH = Path(__file__).with_name("m4b_validation_v2.json")
VALIDATION_MANIFEST_SHA256 = "3834fec9790c7eaa8989367306c37c032309c9c6d76ccceaacc54ac11009f9f0"
_HEX64 = re.compile(r"[0-9a-f]{64}")
_HEX40 = re.compile(r"[0-9a-f]{40}")


class ValidationGateFailure(RuntimeError):
    """A complete, schema-valid matrix failed a preregistered gate."""

    def __init__(self, matrix: str, decision_steps: int, failures: Sequence[str]) -> None:
        super().__init__(f"{matrix} validation failed at {decision_steps}: {sorted(set(failures))[:20]}")
        self.matrix = matrix
        self.decision_steps = decision_steps
        self.failures = sorted(set(failures))


class ExportParityError(RuntimeError):
    def __init__(self, decision_steps: int, error: float) -> None:
        super().__init__(f"export parity failed at {decision_steps}: {error}")
        self.decision_steps = decision_steps
        self.error = error


def is_sha256(value: object) -> bool:
    return isinstance(value, str) and _HEX64.fullmatch(value) is not None


def is_commit(value: object) -> bool:
    return isinstance(value, str) and _HEX40.fullmatch(value) is not None


def _fraction(numerator: int, denominator: int, name: str) -> float:
    if type(numerator) is not int or type(denominator) is not int or denominator <= 0:
        raise ValueError(f"{name} requires integer counts and a positive denominator")
    return numerator / denominator


def immediate_abort(flags: Mapping[str, bool], *, export_parity_error: float | None = None) -> list[str]:
    """Return every immediate abort category present (section 9.1)."""
    if export_parity_error is not None and not math.isfinite(export_parity_error):
        raise ValueError("export parity must be finite")
    found = [name for name in IMMEDIATE_ABORT_CATEGORIES if flags.get(name, False)]
    if export_parity_error is not None and export_parity_error > EXPORT_PARITY_LIMIT:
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
    """Immediate and per-episode rules; call early_stop/late_stop on the batch.

    Applies to completed and in-progress episodes alike: the >10 recovery rule
    in section 9.1 is not restricted to completed episodes.
    """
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
        # recovery_count is the one-based ordinal, not an event increment.
        counts[key] += 1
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


def _manifest_contract() -> tuple[str, dict, dict]:
    """Return the pinned canonical digest and exact validation identities."""
    raw = VALIDATION_MANIFEST_PATH.read_bytes()
    document = json.loads(raw)
    supplied = document["manifest_sha256"]
    if supplied != VALIDATION_MANIFEST_SHA256:
        raise ValueError("committed validation manifest digest changed")
    canonical = {key: value for key, value in document.items() if key != "manifest_sha256"}
    digest = hashlib.sha256(json.dumps(canonical, sort_keys=True, separators=(",", ":"),
                                       allow_nan=False).encode()).hexdigest()
    if digest != supplied:
        raise ValueError("canonical validation manifest digest mismatch")
    if document["selection_rule"]["expected_rows"] != MIDPOINT_ROWS:
        raise ValueError("validation manifest row count changed")
    rows = document["scenarios"]
    expected_ids = document["expected_ids"]
    if len(rows) != MIDPOINT_ROWS or len(expected_ids) != MIDPOINT_ROWS:
        raise ValueError("validation manifest must contain exactly 27 rows")
    identities = {}
    for row in rows:
        identity = (row["id"], row["seed"], row["family"], row["difficulty"], row["personality"])
        if identity in identities:
            raise ValueError("duplicate validation manifest identity")
        identities[identity] = row["scenario_id"]
    expected_identities = {(value, int(value.split("/")[0]), value.split("/")[1],
                            value.split("/")[2], value.split("/")[3]) for value in expected_ids}
    if set(identities) != expected_identities:
        raise ValueError("validation manifest expected IDs disagree with scenarios")
    final_identities = {}
    personalities = document["selection_rule"]["personality_order"]
    for identity, scenario_id in identities.items():
        for personality in personalities:
            full = (f"{identity[1]}/{identity[2]}/{identity[3]}/{personality}", *identity[1:4], personality)
            final_identities[full] = scenario_id
    if len(final_identities) != FINAL_ROWS:
        raise ValueError("validation manifest must expand to exactly 81 final rows")
    return digest, identities, final_identities


def _bind_validation_rows(validation: Mapping, identities: Mapping, count: int, seam: str) -> list[str]:
    failures = []
    for result in validation["styles"]:
        style = result["style"]
        rows = result["rows"]
        if len(rows) != count:
            failures.append(f"{style}:{seam}_row_count")
            continue
        seen = set()
        for row in rows:
            scenario_id = row.get("scenario_id")
            matches = [(identity, expected_scenario) for identity, expected_scenario in identities.items()
                       if row.get("scenario") == identity[0] or
                       (scenario_id == expected_scenario and (row.get("seed"), row.get("family"),
                        row.get("difficulty"), row.get("personality")) == identity[1:])]
            if len(matches) != 1:
                failures.append(f"{style}:validation_matrix_identity")
                continue
            identity, expected_scenario = matches[0]
            if (row.get("seed"), row.get("family"), row.get("difficulty"),
                    row.get("personality")) != identity[1:]:
                failures.append(f"{style}:validation_matrix_identity")
            if scenario_id is not None and scenario_id != expected_scenario:
                failures.append(f"{style}:validation_matrix_scenario_id")
            if identity in seen:
                failures.append(f"{style}:validation_matrix_duplicate")
            seen.add(identity)
        if seen != set(identities):
            failures.append(f"{style}:validation_matrix_incomplete")
    return sorted(set(failures))


_ROW_BOOLS = ("valid_finish", "safety_cap", "refusal", "environment_error", "over_300",
              "personality_valid", "placement_valid")
_ROW_COUNTS = ("recoveries", "refusals", "environment_errors", "material_proposals",
               "material_corrections", "emergency_replacements", "decisions")
_EVENT_FIELDS = ("episode_id", "participant_id", "recovery_count", "tick", "lap_index",
                 "station_m", "route_bin", "course_revision", "difficulty")
_CLEAN_PASS_ROW_FIELDS = ("clean_pass_successes", "clean_pass_opportunities")


# Godot 4.7 JSON parses every number as a double and writes integer-valued
# numbers with a decimal point. Only exactly representable, nonnegative counts
# survive that transport without changing their value; bools are never counts.
MAX_TRANSPORTED_COUNT = 2 ** 53 - 1


def _is_count(value: object) -> bool:
    if type(value) is int:
        return 0 <= value <= MAX_TRANSPORTED_COUNT
    return type(value) is float and math.isfinite(value) and 0.0 <= value <= MAX_TRANSPORTED_COUNT \
        and value.is_integer()


def _is_finite_number(value: object) -> bool:
    return type(value) in (int, float) and math.isfinite(value)


def _row_schema_failures(row: object, style: str, prefix: str) -> list[str]:
    """Strict row types: bools are JSON booleans and counters are JSON integers."""
    if not isinstance(row, Mapping):
        return [f"{prefix}:row_not_object"]
    failures = []
    for name in _ROW_BOOLS:
        if type(row.get(name)) is not bool:
            failures.append(f"{prefix}:type:{name}")
    for name in _ROW_COUNTS:
        if not _is_count(row.get(name)):
            failures.append(f"{prefix}:type:{name}")
    if failures:
        return failures
    if row.get("style") != style:
        failures.append(f"{prefix}:style")
    expected_inputs = [1, 0] if style == "surge" else [0, 1]
    inputs = row.get("style_inputs")
    if not isinstance(inputs, list) or len(inputs) != 2 or not all(_is_count(value) for value in inputs) \
            or inputs != expected_inputs:
        failures.append(f"{prefix}:style_inputs")
    if row["material_corrections"] > row["material_proposals"]:
        failures.append(f"{prefix}:material_corrections_exceed_proposals")
    if row["refusal"] != (row["refusals"] > 0):
        failures.append(f"{prefix}:refusal_flag_counter")
    if row["environment_error"] != (row["environment_errors"] > 0):
        failures.append(f"{prefix}:environment_error_flag_counter")
    if row["over_300"] != (row["decisions"] > 300):
        failures.append(f"{prefix}:over_300_flag_counter")
    if "recovery_count" in row and row["recovery_count"] != row["recoveries"]:
        failures.append(f"{prefix}:recovery_count_counter")
    if row["valid_finish"] and (row["safety_cap"] or row["refusal"] or row["environment_error"]
                                or row.get("termination_reason") not in (None, "participant_finished")
                                or row.get("participant_finished") is False):
        failures.append(f"{prefix}:valid_finish_contradiction")
    events = row.get("recovery_events")
    gates = row.get("recovery_gates")
    if not isinstance(events, list) or len(events) != row["recoveries"]:
        failures.append(f"{prefix}:recovery_events_count")
        events = events if isinstance(events, list) else []
    if not isinstance(gates, list) or len(gates) != row["recoveries"] \
            or any(not isinstance(gate, str) or not gate for gate in gates):
        failures.append(f"{prefix}:recovery_gates_count")
    for index, event in enumerate(events):
        if not isinstance(event, Mapping) or any(name not in event for name in _EVENT_FIELDS):
            failures.append(f"{prefix}:recovery_event_schema")
            continue
        if not _is_finite_number(event["station_m"]) or event["station_m"] < 0:
            failures.append(f"{prefix}:recovery_event_station")
            continue
        if type(event["route_bin"]) is not int or event["route_bin"] != math.floor(event["station_m"] / 100.0):
            failures.append(f"{prefix}:recovery_event_route_bin")
        if type(event["recovery_count"]) is not int or event["recovery_count"] != index + 1:
            failures.append(f"{prefix}:recovery_event_ordinal")
        if event["difficulty"] != row.get("difficulty") or not isinstance(event["course_revision"], str) \
                or not event["course_revision"]:
            failures.append(f"{prefix}:recovery_event_identity")
    carried = [name for name in _CLEAN_PASS_ROW_FIELDS if name in row]
    if carried and (len(carried) != len(_CLEAN_PASS_ROW_FIELDS)
                    or not all(_is_count(row[name]) for name in _CLEAN_PASS_ROW_FIELDS)
                    or row["clean_pass_successes"] > row["clean_pass_opportunities"]):
        failures.append(f"{prefix}:clean_pass_row_counts")
    return failures


def _recomputed_counters(rows: Sequence[Mapping]) -> dict:
    clusters = Counter()
    for row in rows:
        for event in row["recovery_events"]:
            clusters["%s/%s/%d" % (event["course_revision"], event["difficulty"], event["route_bin"])] += 1
    return {
        "valid_finishes": sum(row["valid_finish"] for row in rows),
        "safety_caps": sum(row["safety_cap"] for row in rows),
        "refusals": sum(row["refusals"] for row in rows),
        "environment_errors": sum(row["environment_errors"] for row in rows),
        "over_300": sum(row["over_300"] for row in rows),
        "recoveries": sum(row["recoveries"] for row in rows),
        "max_recoveries": max((row["recoveries"] for row in rows), default=0),
        "emergency_replacements": sum(row["emergency_replacements"] for row in rows),
        "material_proposals": sum(row["material_proposals"] for row in rows),
        "material_corrections": sum(row["material_corrections"] for row in rows),
        "recovery_clusters": dict(clusters),
    }


def clean_pass_counts(result: Mapping) -> tuple[int, int, float]:
    """Validate I1 per-style clean-pass counts and return (successes, opportunities, rate).

    When rows carry their own counts the style totals must equal the row sums.
    """
    successes = result.get("clean_pass_successes")
    opportunities = result.get("clean_pass_opportunities")
    rate = result.get("clean_pass_rate")
    if not _is_count(successes) or not _is_count(opportunities) or successes > opportunities:
        raise ValueError("clean_pass_successes/opportunities must be integers with successes <= opportunities")
    if type(rate) not in (int, float) or not math.isfinite(rate):
        raise ValueError("clean_pass_rate must be a finite number")
    expected = successes / opportunities if opportunities else 0.0
    if abs(float(rate) - expected) > 1e-12:
        raise ValueError("clean_pass_rate does not equal successes/opportunities")
    rows = result.get("rows", [])
    carried = [all(name in row for name in _CLEAN_PASS_ROW_FIELDS) for row in rows]
    if any(carried):
        if not all(carried):
            raise ValueError("clean-pass row counts must be present on every row or none")
        if (sum(row["clean_pass_successes"] for row in rows) != successes
                or sum(row["clean_pass_opportunities"] for row in rows) != opportunities):
            raise ValueError("clean-pass style totals disagree with row sums")
    return successes, opportunities, expected


def matrix_schema_failures(document: object, matrix: str, *, source_commit: str | None = None,
                           actor_sha256: str | None = None, require_clean_source: bool = True) -> list[str]:
    """Return every evidence-integrity failure of one I1 matrix document.

    A nonempty result means the document is not valid evidence at all; it is
    distinct from a gate failure on valid evidence. ``require_clean_source``
    refuses a matrix whose runner overlaid files differing from the commit;
    only an explicitly unfrozen development dry run relaxes it.
    """
    if matrix not in ("midpoint", "final"):
        raise ValueError("matrix must be midpoint or final")
    if not isinstance(document, Mapping):
        return ["matrix_schema:not_object"]
    failures = []
    expected_rows = MIDPOINT_ROWS if matrix == "midpoint" else FINAL_ROWS
    if document.get("schema") != MATRIX_SCHEMA:
        failures.append("matrix_schema:schema")
    if type(document.get("pass")) is not bool:
        failures.append("matrix_schema:pass_type")
    if document.get("matrix") != matrix:
        failures.append("matrix_schema:matrix")
    if not _is_count(document.get("decision_steps")) \
            or document["decision_steps"] != (4096 if matrix == "midpoint" else TRAINING_DECISIONS):
        failures.append("matrix_schema:decision_steps")
    if document.get("manifest_sha256") != VALIDATION_MANIFEST_SHA256:
        failures.append("matrix_schema:manifest_sha256")
    if not is_sha256(document.get("actor_sha256")):
        failures.append("matrix_schema:actor_sha256")
    elif actor_sha256 is not None and document["actor_sha256"] != actor_sha256:
        failures.append("matrix_schema:actor_sha256_mismatch")
    if not is_commit(document.get("source_commit")):
        failures.append("matrix_schema:source_commit")
    elif source_commit is not None and document["source_commit"] != source_commit:
        failures.append("matrix_schema:source_commit_mismatch")
    if require_clean_source and document.get("source_tree_clean") is not True:
        failures.append("matrix_schema:source_tree_not_clean")
    wall = document.get("wall_seconds")
    if not _is_finite_number(wall) or wall < 0:
        failures.append("matrix_schema:wall_seconds")
    rows_executed = document.get("rows_executed")
    classic_rows = document.get("classic_rows_executed")
    if not _is_count(rows_executed) or not _is_count(classic_rows):
        failures.append("matrix_schema:row_counters")
    else:
        # I2: midpoint matrices run no Classic rows; a final matrix runs the
        # 81-row Classic matrix at most once (zero when reusing a reference).
        allowed_classic = (0,) if matrix == "midpoint" else (0, FINAL_ROWS)
        if classic_rows not in allowed_classic:
            failures.append("matrix_schema:classic_rows_executed")
        if rows_executed != 2 * expected_rows + classic_rows:
            failures.append("matrix_schema:rows_executed")
    styles = document.get("styles")
    if not isinstance(styles, list) or sorted(str(result.get("style")) if isinstance(result, Mapping) else ""
                                              for result in styles) != list(STYLES):
        return failures + ["matrix_schema:styles"]
    if any(not isinstance(result.get("rows"), list) or any(not isinstance(row, Mapping) for row in result["rows"])
           for result in styles):
        return failures + ["matrix_schema:rows_not_objects"]
    _, identities, final_identities = _manifest_contract()
    failures.extend(_bind_validation_rows({"styles": styles},
                                          identities if matrix == "midpoint" else final_identities,
                                          expected_rows, matrix))
    for result in styles:
        style = result["style"]
        rows = result.get("rows")
        if not isinstance(rows, list):
            failures.append(f"{style}:rows_type")
            continue
        row_failures = []
        for index, row in enumerate(rows):
            row_failures.extend(_row_schema_failures(row, style, f"{style}:row{index}"))
        failures.extend(row_failures)
        if row_failures:
            continue
        recomputed = _recomputed_counters(rows)
        for name, value in recomputed.items():
            if name in result and result[name] != value:
                failures.append(f"{style}:counter_mismatch:{name}")
        try:
            clean_pass_counts(result)
        except ValueError as error:
            failures.append(f"{style}:clean_pass:{error}")
        ratios = result.get("matched_classic_finish_ratios")
        if matrix == "final" and (not isinstance(ratios, Mapping)
                                  or set(ratios) != {*FAMILIES, "aggregate"}
                                  or not all(_is_finite_number(value) for value in ratios.values())):
            failures.append(f"{style}:matched_classic_finish_ratios")
    return sorted(set(failures))


def matrix_gate_failures(document: Mapping, matrix: str) -> list[str]:
    """Apply the preregistered midpoint/final gates to schema-valid rows."""
    failures = [] if document.get("pass") is True else [f"{matrix}_pass_false"]
    styles = document["styles"]
    for result in styles:
        style = result["style"]
        rows = result["rows"]
        for row in rows:
            if not row["personality_valid"]:
                failures.append(f"{style}:personality")
            if not row["placement_valid"]:
                failures.append(f"{style}:placement")
            if row["refusal"] or row["environment_error"] or row["over_300"]:
                failures.append(f"{style}:invalid_termination")
            if row["safety_cap"]:
                failures.append(f"{style}:safety_cap")
    if matrix == "midpoint":
        failures.extend(midpoint_stop(styles))
        return sorted(set(failures))
    for result in styles:
        style = result["style"]
        rows = result["rows"]
        valid = [row for row in rows if row["valid_finish"]]
        if len(valid) != FINAL_ROWS:
            failures.append(f"{style}:valid_finishes")
        for dimension, groups in (("family", FAMILIES), ("difficulty", DIFFICULTIES)):
            counts = Counter(row[dimension] for row in valid)
            if any(counts[name] != 27 for name in groups):
                failures.append(f"{style}:{dimension}_finishes")
        recoveries = [row["recoveries"] for row in rows]
        if sum(recoveries) / len(recoveries) > 1.0 or any(value > 3 for value in recoveries):
            failures.append(f"{style}:recoveries")
        events = [event for row in rows for event in row["recovery_events"]]
        if any(count >= 3 for count in recovery_clusters(events).values()):
            failures.append(f"{style}:reset_cluster")
        counters = _recomputed_counters(rows)
        if counters["emergency_replacements"] > 0:
            failures.append(f"{style}:emergency_replacements")
        proposals = counters["material_proposals"]
        corrections = counters["material_corrections"]
        if proposals == 0:
            # No proposals cannot demonstrate a measured <5% rate.
            failures.append(f"{style}:missing_material_denominator")
        elif corrections / proposals >= 0.05:
            failures.append(f"{style}:material_correction_rate")
        ratios = result["matched_classic_finish_ratios"]
        if any(not 0.90 <= float(value) <= 1.10 for value in ratios.values()):
            failures.append(f"{style}:matched_classic_pace")
    return sorted(set(failures))


def validation_hard_gates(validation: Mapping) -> list[str]:
    """Strictly validate both matrices of one seed, then apply every hard gate.

    ``validation`` is ``{"manifest_sha256", "source_commit", "midpoint", "final"}``
    where each matrix is the I1 document augmented by ppo_pilot with its
    checkpoint/actor/matrix file hashes. Any schema or binding failure is a
    hard-gate failure; nothing is trusted from aggregate booleans alone.
    """
    if not isinstance(validation, Mapping):
        return ["validation_schema:not_object"]
    digest, _, _ = _manifest_contract()
    if validation.get("manifest_sha256") != digest:
        return ["validation_manifest_sha256"]
    source_commit = validation.get("source_commit")
    if not is_commit(source_commit):
        return ["validation_source_commit"]
    failures = []
    for matrix in ("midpoint", "final"):
        document = validation.get(matrix)
        schema = matrix_schema_failures(document, matrix, source_commit=source_commit)
        if schema:
            failures.extend(f"{matrix}:{failure}" for failure in schema)
            continue
        for name in ("actor_sha256", "checkpoint_sha256", "matrix_sha256"):
            if not is_sha256(document.get(name)):
                failures.append(f"{matrix}:binding:{name}")
        failures.extend(matrix_gate_failures(document, matrix))
    return sorted(set(failures))


def validation_provenance(results: Sequence[Mapping]) -> str:
    """Hash seeds and validation records only, never training telemetry."""
    payload = [{"seed": result["seed"], "validation": result["validation"]} for result in results]
    canonical = json.dumps(payload, sort_keys=True, separators=(",", ":"), allow_nan=False)
    return hashlib.sha256(canonical.encode()).hexdigest()


def selection_metrics(validation: Mapping) -> dict:
    """Ranking metrics recomputed from final rows and I1 clean-pass counts."""
    styles = validation["final"]["styles"]
    rows = [row for result in styles for row in result["rows"]]
    recoveries = sum(_recoveries(row) for row in rows) / len(rows)
    clean_rates = []
    material = []
    for result in styles:
        clean_rates.append(clean_pass_counts(result)[2])
        counters = _recomputed_counters(result["rows"])
        if not counters["material_proposals"]:
            raise ValueError("material proposals required for selection")
        material.append(counters["material_corrections"] / counters["material_proposals"])
    return {"mean_recoveries": recoveries,
            "clean_pass_rate": sum(clean_rates) / len(clean_rates),
            "clean_pass_rate_by_style": {result["style"]: rate for result, rate in zip(styles, clean_rates)},
            "material_correction_rate": sum(material) / len(material)}


def _binding_failures(result: Mapping) -> list[str]:
    """One verified actor: summary, checkpoint and final matrix hashes must agree."""
    validation = result.get("validation")
    final = validation.get("final") if isinstance(validation, Mapping) else None
    if not isinstance(final, Mapping):
        return ["binding:final_absent"]
    failures = []
    for source, target in (("actor_sha256", "actor_sha256"), ("checkpoint_sha256", "checkpoint_sha256"),
                           ("final_matrix_sha256", "matrix_sha256")):
        value = result.get(source)
        if not is_sha256(value):
            failures.append(f"binding:{source}_absent")
        elif value != final.get(target):
            failures.append(f"binding:{source}_mismatch")
    if result.get("source_commit") != validation.get("source_commit"):
        failures.append("binding:source_commit_mismatch")
    return failures


def select_checkpoint(results: Sequence[Mapping]) -> dict:
    """Hard gates first, then lower recoveries, higher clean-pass rate, lower
    material-correction rate and finally the lower preregistered seed.

    Each result is ``{"seed", "status", "source_commit", "actor_sha256",
    "checkpoint_sha256", "final_matrix_sha256", "validation"}``. Only seeds
    1811/1812 are admitted; a seed is eligible only with the passed status,
    complete strict validation and one consistent actor/checkpoint/matrix hash.
    """
    ordered = sorted((json.loads(json.dumps(result, allow_nan=False)) for result in results),
                     key=lambda result: result.get("seed") if type(result.get("seed")) is int else -1)
    if not ordered:
        raise ValueError("no validation results supplied")
    seeds = [result.get("seed") for result in ordered]
    if any(type(seed) is not int or seed not in PREREGISTERED_SEEDS for seed in seeds):
        raise ValueError(f"only preregistered seeds {PREREGISTERED_SEEDS} may be selected: {seeds}")
    if len(set(seeds)) != len(seeds):
        raise ValueError("duplicate training seed")
    candidates = []
    gates = {}
    metrics = {}
    for result in ordered:
        failures = []
        if result.get("status") != SEED_PASSED_STATUS:
            failures.append(f"status:{result.get('status')}")
        try:
            failures.extend(validation_hard_gates(result.get("validation")))
        except (KeyError, TypeError, ValueError) as error:
            failures.append(f"validation_schema:{error}")
        failures.extend(_binding_failures(result))
        if not failures:
            try:
                metrics[str(result["seed"])] = selection_metrics(result["validation"])
            except (KeyError, TypeError, ValueError) as error:
                failures.append(f"selection_metrics:{error}")
        gates[str(result["seed"])] = sorted(set(failures))
        if not failures:
            candidates.append(result)
    if not candidates:
        raise ValueError(f"no checkpoint passes hard gates: {gates}")

    def rank(result):
        values = metrics[str(result["seed"])]
        return (values["mean_recoveries"], -values["clean_pass_rate"],
                values["material_correction_rate"], result["seed"])

    winner = sorted(candidates, key=rank)[0]
    return {"selected_seed": winner["seed"], "selected_validation": winner["validation"],
            "selected_actor_sha256": winner["actor_sha256"],
            "selected_checkpoint_sha256": winner["checkpoint_sha256"],
            "selected_final_matrix_sha256": winner["final_matrix_sha256"],
            "selection_basis": "validation_only",
            "ranking": ["hard_gates", "lower_mean_recoveries", "higher_clean_pass_rate",
                        "lower_material_correction_rate", "lower_seed"],
            "ranking_metrics": metrics,
            "validation_manifest_sha256": VALIDATION_MANIFEST_SHA256,
            "validation_sha256": validation_provenance(ordered),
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


def atomic_json(path: Path, value: object) -> str:
    return atomic_write(path, (json.dumps(value, indent=2, sort_keys=True, allow_nan=False) + "\n").encode())


def atomic_torch_save(model, path: Path) -> str:
    """Serialize to bytes before creating the destination temporary file."""
    import io
    import torch
    stream = io.BytesIO()
    torch.save(model, stream)
    return atomic_write(path, stream.getvalue())


class PostUpdateCheckpoints:
    """Checkpoint, export, parity-check and validate immediately after an update.

    Install as ``SeamPPO.post_update``. SB3 calls ``train()`` after each full
    rollout, so at count ``n`` the policy has been optimized on exactly ``n``
    decisions and nothing changes it afterwards at the final seam. The exported
    actor that the matrix evaluates is therefore the final reported actor.

    ``exporter(policy, checkpoint_path, actor_path) -> document`` writes the
    intent-v2 actor; ``parity(policy, document) -> float`` returns the maximum
    absolute actor-output error; ``validate(count, checkpoint_path, actor_path)
    -> result`` runs the matrix for a validation seam. ``before_checkpoint`` may
    raise (for example on a deadline) before any file is written.
    """

    def __init__(self, output_dir: Path, *, exporter: Callable, parity: Callable,
                 validate: Callable[[int, Path, Path], Mapping] | None = None,
                 boundaries: Sequence[int] = CHECKPOINT_BOUNDARIES,
                 validation_seams: Mapping[int, str] = VALIDATION_SEAMS,
                 before_checkpoint: Callable[[int], None] | None = None) -> None:
        self.output_dir = Path(output_dir)
        self.exporter = exporter
        self.parity = parity
        self.validate = validate
        self.boundaries = tuple(boundaries)
        self.validation_seams = dict(validation_seams)
        self.before_checkpoint = before_checkpoint
        if (not self.boundaries or any(type(value) is not int or value <= 0 for value in self.boundaries)
                or tuple(sorted(set(self.boundaries))) != self.boundaries):
            raise ValueError("checkpoint boundaries must be unique positive integers in order")
        if not set(self.validation_seams) <= set(self.boundaries) \
                or sorted(self.validation_seams.values()) not in (["final", "midpoint"], ["final"], []):
            raise ValueError("validation seams must be checkpoint boundaries named midpoint/final")
        self.checkpoints: list[dict] = []
        self.validations: list[dict] = []
        self.validated_actor: dict | None = None

    def __call__(self, model) -> None:
        count = int(model.num_timesteps)
        saved = {row["decision_steps"] for row in self.checkpoints}
        skipped = [boundary for boundary in self.boundaries if boundary < count and boundary not in saved]
        if skipped:
            raise RuntimeError(f"checkpoint boundary skipped: {skipped[0]}")
        if count not in self.boundaries or count in saved:
            return
        if self.before_checkpoint is not None:
            self.before_checkpoint(count)
        policy = model.policy
        updates = int(getattr(model, "updates_completed", 0))
        destination = self.output_dir / f"checkpoint-{count}.pt"
        digest = atomic_torch_save({"decision_steps": count, "optimized_decision_steps": count,
                                    "updates_completed": updates, "policy": policy.state_dict()},
                                   destination)
        actor_path = self.output_dir / f"intent-v2-{count}.json"
        document = self.exporter(policy, destination, actor_path)
        parity_error = float(self.parity(policy, document))
        row = {"decision_steps": count, "optimized_decision_steps": count, "updates_completed": updates,
               "path": str(destination.resolve()), "sha256": digest,
               "actor_path": str(actor_path.resolve()), "actor_sha256": hashlib.sha256(actor_path.read_bytes()).hexdigest(),
               "parity_max_abs_error": parity_error}
        self.checkpoints.append(row)
        if not math.isfinite(parity_error) or parity_error > EXPORT_PARITY_LIMIT:
            raise ExportParityError(count, parity_error)
        matrix = self.validation_seams.get(count)
        if matrix is None or self.validate is None:
            return
        result = self.validate(count, destination, actor_path)
        if result is None:
            raise ValueError(f"validation supplier returned no result at {count}")
        result = json.loads(json.dumps(result, sort_keys=True, allow_nan=False))
        if result.get("actor_sha256") != row["actor_sha256"] or result.get("checkpoint_sha256") != digest:
            raise ValueError(f"validation at {count} is not bound to the exported checkpoint actor")
        record = {"decision_steps": count, "matrix": matrix, "result": result,
                  "validation_sha256": hashlib.sha256(json.dumps(result, sort_keys=True, separators=(",", ":"),
                                                                 allow_nan=False).encode()).hexdigest()}
        self.validations.append(record)
        if result.get("pass") is not True:
            raise ValidationGateFailure(matrix, count, result.get("failures") or [f"{matrix}_pass_false"])
        if matrix == "final":
            self.validated_actor = {"decision_steps": count, "optimized_decision_steps": count,
                                    "updates_completed": updates,
                                    "path": row["actor_path"], "sha256": row["actor_sha256"],
                                    "checkpoint_path": row["path"], "checkpoint_sha256": digest,
                                    "final_matrix_path": result.get("matrix_path"),
                                    "final_matrix_sha256": result.get("matrix_sha256"),
                                    "parity_max_abs_error": parity_error}
