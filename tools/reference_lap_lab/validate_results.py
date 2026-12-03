#!/usr/bin/env python3
"""Fail-loud contract check for the development-only reference lap capture."""
import json
import math
import pathlib
import sys

def validate(path: pathlib.Path, course: str = "course.riviera_run", car: str = "") -> list[str]:
    cars = [car] if car else ["car.balanced_starter", "car.sparrow"]
    expected = {(mode, car_id) for mode in ("time_attack", "arcade_rush") for car_id in cars}
    attempt_count = len(expected) * 5
    errors = []
    try:
        data = json.loads(path.read_text())
    except (OSError, ValueError) as exc:
        return [f"cannot read {path}: {exc}"]
    if data.get("schema") != "roadstorm.reference_lap_lab.development.v1":
        errors.append("wrong schema")
    if data.get("status") != "development_only":
        errors.append("development-only label missing")
    if data.get("physics_hz") != 60 or data.get("assists") != "standard":
        errors.append("fixed settings changed")
    if data.get("course_id") != course or data.get("cars_requested", cars if not car else []) != cars:
        errors.append("unexpected course or car scope")
    attempts = data.get("attempts", [])
    if len(attempts) != attempt_count:
        errors.append(f"expected {attempt_count} retained attempts, found {len(attempts)}")
    warmups = data.get("warmups", [])
    if len(warmups) != len(expected) or {
        (item.get("mode"), item.get("car_id")) for item in warmups if item.get("attempt") == 0
    } != expected:
        errors.append("missing retained warm-up attempts")
    seen = set()
    for a in attempts:
        key = (a.get("mode"), a.get("car_id"))
        if key not in expected:
            errors.append(f"unexpected attempt binding {key}")
            continue
        seen.add((*key, a.get("attempt")))
        if a.get("clean"):
            if a.get("abort_reason"):
                errors.append(f"clean attempt has abort reason: {key}")
            if int(a.get("elapsed_us", 0)) <= 0:
                errors.append(f"clean attempt lacks positive elapsed time: {key}")
            sectors = a.get("sector_us", [])
            expected_sectors = 4 if a.get("mode") == "arcade_rush" else 2
            if len(sectors) < expected_sectors or any(int(s) <= 0 for s in sectors):
                errors.append(f"clean attempt lacks {expected_sectors}+ positive sectors: {key}")
            elif sum(map(int, sectors)) != int(a.get("elapsed_us", 0)):
                errors.append(f"sector sum differs from elapsed: {key}")
            if a.get("mode") == "time_attack":
                crossings = a.get("crossings", [])
                if not crossings or crossings[0].get("crossing_time_us", -1) < 0:
                    errors.append(f"flying start evidence absent: {key}")
                if len(crossings) < 2:
                    errors.append(f"flying finish evidence absent: {key}")
            elif [g.get("gate_index") for g in a.get("crossings", [])] != [0, 1, 2, 3]:
                errors.append(f"Arcade Rush lacks four ordered gates: {key}")
            elif a.get("start_distance_m") != 0 or a.get("start_speed_m_s") != 0:
                errors.append(f"Arcade Rush lacks a standing start at the seam: {key}")
            if any(a.get(field) != 0 for field in ("recovery_count", "off_corridor_ticks", "wrong_way_ticks")):
                errors.append(f"dirty attempt classified as a clean reference: {key}")
            expected_state = "completed" if a.get("mode") == "time_attack" else "succeeded"
            if a.get("terminal", {}).get("state") != expected_state:
                errors.append(f"timing session did not finish: {key}")
        if a.get("recovery_count", 0) < 0 or a.get("off_corridor_ticks", -1) < 0:
            errors.append(f"invalid cleanliness evidence: {key}")
        speeds = a.get("speed_samples_m_s", [])
        if not speeds or any(not math.isfinite(float(v)) for v in speeds):
            errors.append(f"missing/nonfinite speed samples: {key}")
    if seen != {(*key, number) for key in expected for number in range(1, 6)}:
        errors.append("attempt numbering is incomplete or duplicated")
    probes = data.get("failure_probes", [])
    if len(probes) != 2 or {p.get("mode") for p in probes} != {"time_attack", "arcade_rush"}:
        errors.append("missing retained failure probes")
    for probe in probes:
        if probe.get("clean") or not probe.get("failure_probe") or not probe.get("abort_reason"):
            errors.append("failure probe was not retained as an explicit abort")
    summaries = {(s.get("mode"), s.get("car_id")): s for s in data.get("series", [])}
    if set(summaries) != expected:
        errors.append("missing mode/car series")
    for key, s in summaries.items():
        matching = [a for a in attempts if (a.get("mode"), a.get("car_id")) == key]
        clean = [a for a in matching if a.get("clean")]
        if s.get("clean") != len(clean) or s.get("aborted") != len(matching) - len(clean):
            errors.append(f"summary discards attempts: {key}")
        if s.get("clean", 0) < 1:
            errors.append(f"no clean measured lap (abort evidence retained): {key}")
        times = sorted(int(a["elapsed_us"]) for a in clean)
        if times:
            mid = len(times) // 2
            median = times[mid] if len(times) % 2 else round((times[mid-1] + times[mid]) / 2)
            if s.get("median_us") != median or s.get("min_us") != min(times) or s.get("max_us") != max(times):
                errors.append(f"incorrect clean-only statistics: {key}")
    return errors


if __name__ == "__main__":
    if len(sys.argv) not in (2, 4):
        raise SystemExit("Usage: validate_results.py MEASUREMENTS_JSON [COURSE_ID CAR_ID]")
    course, car = sys.argv[2:4] if len(sys.argv) == 4 else ("course.riviera_run", "")
    problems = validate(pathlib.Path(sys.argv[1]), course, car)
    for problem in problems:
        print("REFERENCE_LAP_VALIDATION_FAIL " + problem, file=sys.stderr)
    if problems:
        raise SystemExit(1)
    print("REFERENCE_LAP_VALIDATION_OK " + sys.argv[1])
