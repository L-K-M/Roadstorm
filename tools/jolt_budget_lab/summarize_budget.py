#!/usr/bin/env python3
"""Summarize JOLT_BUDGET_SUMMARY lines from jolt_budget_lab logs.

Usage: summarize_budget.py LOG [LOG ...]

Prints one row per run (label, course, profiled, ticks, advance p50/p95/p99,
trace hash prefix), then, for profiled runs, a per-phase table of the median
across runs of each statistic with the run-to-run minimum and maximum of the
mean and p99. The median keeps one host-disturbed run from dominating a row.
Standard library only; it fails loudly on a log without a summary.
"""

import json
import statistics
import sys

MARKER = "JOLT_BUDGET_SUMMARY "


def load(path):
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if line.startswith(MARKER):
                return json.loads(line[len(MARKER):])
    raise SystemExit(f"error: no {MARKER.strip()} line in {path}")


def main(paths):
    if not paths:
        raise SystemExit(__doc__)
    runs = [(path, load(path)) for path in paths]
    print("| label | course | profiled | pass | ticks | advance p50 | p95 | p99 | max | backend p99 | trace |")
    print("| --- | --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | --- |")
    for _path, run in runs:
        advance = run.get("advance_ms", {})
        backend = run.get("backend", {}).get("total_ms", {})
        print(f"| {run.get('label', '')} | {run.get('course', '')} | {run.get('profiled')} | {run.get('pass')} "
              f"| {run.get('ticks', 0)} | {advance.get('p50', 0):.3f} | {advance.get('p95', 0):.3f} "
              f"| {advance.get('p99', 0):.3f} | {advance.get('max', 0):.3f} "
              f"| {backend.get('p99', float('nan')):.3f} | {str(run.get('trace_sha256', ''))[:12]} |")
    profiled = [run for _path, run in runs if "backend" in run]
    if not profiled:
        return
    phases = list(profiled[0]["backend"]["phases_ms"].keys())
    print()
    print(f"Per-phase backend time, median over {len(profiled)} profiled run(s), ms per tick.")
    print("| phase | mean | mean range | p95 | p99 | p99 range | replan-tick mean | tail mean |")
    print("| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")
    rows = []
    for phase in phases + ["total"]:
        if phase == "total":
            stats = [run["backend"]["total_ms"] for run in profiled]
        else:
            stats = [run["backend"]["phases_ms"][phase] for run in profiled]
        means = [item["mean"] for item in stats]
        p99s = [item["p99"] for item in stats]
        row = (phase, statistics.median(means), min(means), max(means),
               statistics.median(item["p95"] for item in stats), statistics.median(p99s), min(p99s), max(p99s),
               statistics.median(item.get("replan_mean", float("nan")) for item in stats),
               statistics.median(item.get("tail_mean", float("nan")) for item in stats))
        rows.append(row)
    for row in sorted(rows[:-1], key=lambda item: -item[1]) + rows[-1:]:
        print(f"| {row[0]} | {row[1]:.3f} | {row[2]:.3f}-{row[3]:.3f} | {row[4]:.3f} | {row[5]:.3f} "
              f"| {row[6]:.3f}-{row[7]:.3f} | {row[8]:.3f} | {row[9]:.3f} |")


if __name__ == "__main__":
    main(sys.argv[1:])
