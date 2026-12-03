#!/usr/bin/env python3
"""Validate the optional Arcade Rush calibration capture without inventing inputs."""
import json
import math
import pathlib
import sys


def validate(path: pathlib.Path, course: str, car: str) -> list[str]:
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError) as exc:
        return [f"cannot read {path}: {exc}"]
    errors = []
    if data.get("schema") != "roadstorm.arcade_rush_calibration.development.v1":
        return ["wrong calibration schema"]
    if data.get("course_id") != course or data.get("cars_requested") != [car]:
        errors.append("unexpected course/car scope")
    attempts = data.get("attempts", [])
    if len(attempts) != 9:
        errors.append("expected five clean and four mistake attempts")
    clean = [a for a in attempts if a.get("mistake_sector", -1) == -1 and a.get("attempt", 0) > 0]
    mistakes = [a for a in attempts if a.get("mistake_sector", -1) >= 0]
    if len(clean) != 5 or len(mistakes) != 4:
        return errors + ["missing clean or sector mistake attempts"]
    for a in attempts:
        key = f"attempt {a.get('attempt')} sector {a.get('mistake_sector')}"
        if not a.get("clean"):
            errors.append(f"incomplete/failed run retained: {key}: {a.get('abort_reason')}")
            continue
        if a.get("mode") != "arcade_rush" or a.get("car_id") != car:
            errors.append(f"wrong binding: {key}")
        if a.get("start_distance_m") != 0 or a.get("start_speed_m_s") != 0:
            errors.append(f"not a standing start: {key}")
        if [g.get("gate_index") for g in a.get("crossings", [])] != [0, 1, 2, 3]:
            errors.append(f"missing ordered quarter crossings: {key}")
        if len(a.get("sector_us", [])) != 4 or sum(a["sector_us"]) != a.get("elapsed_us"):
            errors.append(f"invalid sector sum: {key}")
        if any(a.get(f) != 0 for f in ("recovery_count", "off_corridor_ticks", "wrong_way_ticks", "numerical_error")):
            errors.append(f"dirty run marked clean: {key}")
        if a.get("terminal", {}).get("state") != "succeeded":
            errors.append(f"timer did not succeed: {key}")
    for a in mistakes:
        sector = a["mistake_sector"]
        if a.get("mistake_applied") is not True or a.get("mistake_applied_ticks") != 30:
            errors.append(f"mistake did not apply for exactly 30 ticks: {sector}")
            continue
        if len(a.get("mistake_commands", [])) != 30 or a.get("mistake_start_tick") is None:
            errors.append(f"mistake command evidence incomplete: {sector}")
        if any(c["throttle"] != 0 or c["brake"] != 0.6 for c in a["mistake_commands"]):
            errors.append(f"mistake input changed: {sector}")
    if len(data.get("series", [])) != 1:
        return errors + ["expected one summary"]
    summary = data["series"][0]
    clean.sort(key=lambda a: a["attempt"])
    mistakes.sort(key=lambda a: a["mistake_sector"])
    for i in range(4):
        values = sorted(a["sector_us"][i] for a in clean)
        reference = values[2]
        loss = mistakes[i]["sector_us"][i] - reference
        expected = (reference, max(0, loss), values[-1] - values[0])
        actual = (summary.get("reference_sector_us", [])[i],
                  summary.get("measured_rookie_mistake_margin_us", [])[i],
                  summary.get("measured_expert_variation_us", [])[i])
        if actual != expected:
            errors.append(f"sector {i} calibration differs from raw attempts: {actual} != {expected}")
        if summary.get("mistake_deltas_us", [])[i] != loss:
            errors.append(f"sector {i} mistake delta differs from raw attempts")
        for difficulty, margin, factor in (("rookie", max(0, loss), 1.20), ("expert", values[-1] - values[0], 1.02)):
            budget = int(math.floor((factor * reference + margin) / 1000 + 0.5))
            if summary.get("candidate_budgets_ms", {}).get(difficulty, [])[i] != budget:
                errors.append(f"sector {i} {difficulty} candidate budget differs from measured inputs")
    bindings = clean[0].get("bindings", {})
    required = {"motor_sha256", "motor_adapter_sha256", "timer_sha256", "rush_adapter_sha256", "race_simulation_sha256"}
    if not required.issubset(bindings) or any(not bindings[k] for k in required):
        errors.append("pinned implementation content bindings missing")
    if data.get("mistake_model", {}).get("human_observation") is not False:
        errors.append("human observation must remain false")
    return errors


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit("Usage: validate_calibration.py MEASUREMENTS_JSON COURSE_ID CAR_ID")
    problems = validate(pathlib.Path(sys.argv[1]), sys.argv[2], sys.argv[3])
    for problem in problems:
        print("ARCADE_RUSH_CALIBRATION_FAIL " + problem, file=sys.stderr)
    if problems:
        raise SystemExit(1)
    print("ARCADE_RUSH_CALIBRATION_OK " + sys.argv[1])
