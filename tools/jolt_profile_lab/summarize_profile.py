#!/usr/bin/env python3
"""Render a Jolt profile lab capture as Markdown tables (standard library only).

Usage: python3 -I tools/jolt_profile_lab/summarize_profile.py CAPTURE.json

Per-tick values are milliseconds; per-car values are microseconds. Percentiles
are the lab's nearest-rank values over measured ticks (per tick) or over
(tick, car) samples (per car).
"""

import json
import sys

CAR_PHASES = [
    "support", "control", "restore", "motor", "sweep_cast", "sweep_test",
    "commit", "yaw_probe", "adapter_other", "adapter_total", "progress",
]
TICK_PHASES = CAR_PHASES + ["bookkeeping", "tick_work", "engine_step", "tick_total"]
CONTACT_PHASE = "contact_tick_total"
VARIANTS = ["mirror_cached", "mirror_cached_repeat", "committed_cached", "mirror_per_query"]


def fail(message):
    print("summarize_profile: " + message, file=sys.stderr)
    sys.exit(2)


def ms(value):
    return "%.3f" % (float(value) / 1000.0)


def us(value):
    return "%.0f" % float(value)


def triple(stats, fmt):
    return " / ".join(fmt(stats[key]) for key in ("p50", "p95", "p99"))


def main(argv):
    if len(argv) != 2:
        fail("usage: summarize_profile.py CAPTURE.json")
    with open(argv[1], "r", encoding="utf-8") as handle:
        capture = json.load(handle)
    if capture.get("schema") != "roadstorm.jolt_profile_lab.capture.v1":
        fail("unexpected capture schema")
    runs = [run for run in capture["runs"] if "per_tick_us" in run]
    summary = capture["summary"]
    budget = float(capture["recipe"]["budget_p99_ms"])
    out = []
    out.append("# Jolt profile lab report")
    out.append("")
    out.append("Engine `%s`, %s, processor %s (%d logical CPUs). Checks %d, failed %d, quick=%s."
               % (summary["engine"], summary["backend"], summary["processor"],
                  summary["processor_count"], summary["checks"], summary["checks_failed"],
                  str(summary["quick"]).lower()))
    out.append("")

    out.append("## Eight-car tick total (ms, p50 / p95 / p99) against the %.0f ms p99 budget" % budget)
    out.append("")
    out.append("| Course | Span | " + " | ".join(VARIANTS) + " |")
    out.append("| --- | --- |" + " ---: |" * len(VARIANTS))
    groups = []
    for run in runs:
        key = (run["course"], run["span"])
        if run["cars"] == 8 and key not in groups:
            groups.append(key)
    for course, span in groups:
        cells = []
        for variant in VARIANTS:
            match = [r for r in runs if r["course"] == course and r["span"] == span
                     and r["cars"] == 8 and r["variant"] == variant]
            if not match:
                cells.append("n/a")
                continue
            stats = match[0]["per_tick_us"]["tick_total"]
            mark = "" if match[0]["meets_budget_p99"] else " (over)"
            cells.append(triple(stats, ms) + mark)
        out.append("| %s | %s | %s |" % (course, span, " | ".join(cells)))
    out.append("")

    out.append("## One-car tick total (ms, p50 / p95 / p99)")
    out.append("")
    out.append("| Course | Span | " + " | ".join(VARIANTS) + " |")
    out.append("| --- | --- |" + " ---: |" * len(VARIANTS))
    for course, span in groups:
        cells = []
        for variant in VARIANTS:
            match = [r for r in runs if r["course"] == course and r["span"] == span
                     and r["cars"] == 1 and r["variant"] == variant]
            cells.append(triple(match[0]["per_tick_us"]["tick_total"], ms) if match else "n/a")
        out.append("| %s | %s | %s |" % (course, span, " | ".join(cells)))
    out.append("")

    for variant in ("mirror_cached", "mirror_per_query"):
        for cars in (8, 1):
            selected = [r for r in runs if r["variant"] == variant and r["cars"] == cars]
            if not selected:
                continue
            out.append("## Per-tick phase split, %d car%s, %s (ms, p50 / p95 / p99)"
                       % (cars, "s" if cars > 1 else "", variant))
            out.append("")
            out.append("| Phase | " + " | ".join("%s %s" % (r["course"], r["span"]) for r in selected) + " |")
            out.append("| --- |" + " ---: |" * len(selected))
            for phase in TICK_PHASES:
                out.append("| %s | %s |" % (phase, " | ".join(triple(r["per_tick_us"][phase], ms) for r in selected)))
            out.append("")

    for variant in ("mirror_cached", "mirror_per_query"):
        selected = [r for r in runs if r["variant"] == variant and r["cars"] == 8]
        if not selected:
            continue
        out.append("## Per-car phase split, 8 cars, %s (us, p50 / p95 / p99)" % variant)
        out.append("")
        out.append("| Phase | " + " | ".join("%s %s" % (r["course"], r["span"]) for r in selected) + " |")
        out.append("| --- |" + " ---: |" * len(selected))
        for phase in CAR_PHASES:
            out.append("| %s | %s |" % (phase, " | ".join(triple(r["per_car_us"][phase], us) for r in selected)))
        out.append("")

    out.append("## Counters, 8-car mirror_cached runs (measured ticks)")
    out.append("")
    out.append("| Run | contact car-ticks | wall-contact car-ticks | heading-constrained car-ticks | substeps | yaw probes | mean broadphase candidates | max candidates | static bodies |")
    out.append("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    for run in runs:
        if run["variant"] != "mirror_cached" or run["cars"] != 8:
            continue
        c = run["counters"]
        samples = max(1, int(c["broadphase_candidate_samples"]))
        out.append("| %s | %d | %d | %d | %d | %d | %.2f | %d | %d |" % (
            run["label"], c["contact_car_ticks"], c["wall_contact_car_ticks"],
            c["heading_constrained_car_ticks"], c["substeps"], c["yaw_probe_calls"],
            float(c["broadphase_candidates_sum"]) / samples, c["broadphase_candidates_max"],
            run["static_bodies"]))
    out.append("")

    out.append("## Contact ticks, 8-car runs (ms, n and p50 / p99 / max of tick_total over ticks with any contact)")
    out.append("")
    out.append("| Run | n | p50 / p99 / max |")
    out.append("| --- | ---: | ---: |")
    for run in runs:
        stats = run["per_tick_us"].get(CONTACT_PHASE, {"n": 0})
        if run["cars"] != 8 or int(stats.get("n", 0)) == 0:
            continue
        out.append("| %s | %d | %s / %s / %s |" % (run["label"], stats["n"], ms(stats["p50"]), ms(stats["p99"]), ms(stats["max"])))
    out.append("")

    out.append("## Query attribution by collision group (us per call, 8 cars at final poses)")
    out.append("")
    for run in runs:
        attribution = run.get("attribution") or {}
        if not attribution:
            continue
        out.append("%s:" % run["label"])
        out.append("")
        out.append("| Group | cast_motion | test_move | move_and_collide | intersect_shape |")
        out.append("| --- | ---: | ---: | ---: | ---: |")
        for group, values in sorted(attribution["per_call_us"].items()):
            out.append("| %s | %.2f | %.2f | %.2f | %.2f |" % (
                group, values["cast_motion_us"], values["test_move_us"],
                values["move_and_collide_us"], values["intersect_shape_us"]))
        out.append("")

    out.append("## Digest equality")
    out.append("")
    out.append("| Group | mirror_cached | repeat | committed | per_query |")
    out.append("| --- | --- | --- | --- | --- |")
    keys = []
    for run in runs:
        key = (run["course"], run["span"], run["cars"])
        if key not in keys:
            keys.append(key)
    for course, span, cars in keys:
        cells = []
        for variant in VARIANTS:
            match = [r for r in runs if (r["course"], r["span"], r["cars"], r["variant"]) == (course, span, cars, variant)]
            cells.append(match[0]["pose_digest"][:16] if match else "n/a")
        out.append("| %s %s %dcar | %s |" % (course, span, cars, " | ".join(cells)))
    out.append("")

    kinematic = capture.get("kinematic") or {}
    if kinematic:
        out.append("## Kinematic RaceSimulation tick, 8 cars on Riviera (us, p50 / p95 / p99 / max)")
        out.append("")
        out.append("| Run | finished | race ticks | running | steady (no replan) | replan ticks | countdown | digest |")
        out.append("| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |")
        for index, run in enumerate(kinematic["runs"]):
            def four(stats):
                return "%s / %s" % (triple(stats, us), us(stats["max"]))
            out.append("| %d | %s | %d | %s | %s | %s | %s | %s |" % (
                index + 1, run["finished"], run["race_ticks"], four(run["running_us"]),
                four(run["steady_us"]), four(run["replan_us"]), four(run["countdown_us"]),
                run["digest"][:16]))
        out.append("")
        out.append("Reference `RaceSimulation.run()` digest `%s`, wall %s ms." % (
            kinematic["reference_digest"][:16], kinematic["reference_wall_ms"]))
        out.append("")

    existing = capture.get("existing_full_race_lab") or {}
    if existing:
        out.append("## Committed one-car full-race lab step, unchanged (ms, p50 / p95 / p99)")
        out.append("")
        out.append("`%s`, chunk %d, %d measured ticks: step %s, engine step %s." % (
            existing["lab"], existing["chunk"], existing["measured_ticks"],
            triple(existing["step_us"], ms), triple(existing["engine_step_us"], ms)))
        out.append("")

    micro = capture.get("micro") or {}
    if micro:
        out.append("## Frame-access micro-measurements (us per access)")
        out.append("")
        out.append("| Riviera sampling | frames | FrameTable.frames getter | progress_samples getter |")
        out.append("| --- | ---: | ---: | ---: |")
        for name, row in sorted(micro["tables"].items()):
            out.append("| %s | %d | %.1f | %.2f |" % (
                name, row["frame_count"], row["frame_table_frames_getter_us"],
                row["progress_samples_getter_us"]))
        out.append("")
        out.append("Tuning and adapter config rebuild: %.1f us per call." % micro["tuning_and_config_rebuild_us"])
        out.append("")
    print("\n".join(out))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
