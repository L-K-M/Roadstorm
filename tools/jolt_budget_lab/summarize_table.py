#!/usr/bin/env python3
"""Budget table from run_budget_table.sh logs.

Usage: summarize_table.py TREE [TREE ...] -- LOG [LOG ...]

Logs are named COURSE-RUN-TREE.log and hold one JOLT_BUDGET_SUMMARY line plus
LOADAVG_BEFORE/LOADAVG_AFTER lines. For every course and tree it prints the
whole-tick p99 of each run in run order, their mean and range, the mean
tick, the distinct trace hashes and the 1-minute load range. Then each tree
after the first is compared with the first: the mean p99 change and the
paired change of runs adjacent in the interleaved order, and the budget line
counts runs at or under 4 ms. Standard library only; fails loudly on a log
without a summary, a failed run, or a tree that lacks a course.
"""

import json
import os
import re
import statistics
import sys

MARKER = "JOLT_BUDGET_SUMMARY "
NAME = re.compile(r"^(?P<course>[a-z0-9_]+)-(?P<run>\d+)-(?P<tree>[a-z0-9_-]+)\.log$")
BUDGET_MS = 4.0


def parse(path):
    summary = None
    loads = []
    with open(path, encoding="utf-8") as handle:
        for line in handle:
            if line.startswith(MARKER):
                summary = json.loads(line[len(MARKER):])
            elif line.startswith("LOADAVG_"):
                numbers = re.findall(r"\d+(?:\.\d+)?", line.split(" ", 1)[1])
                if numbers:
                    loads.append(float(numbers[0]))
    if summary is None:
        raise SystemExit("error: no %s line in %s" % (MARKER.strip(), path))
    if not summary.get("pass", False):
        raise SystemExit("error: failed run %s" % path)
    return summary, loads


def main(argv):
    if "--" not in argv:
        raise SystemExit(__doc__)
    split = argv.index("--")
    trees, paths = argv[:split], argv[split + 1:]
    if len(trees) < 2 or not paths:
        raise SystemExit(__doc__)
    runs = {}
    for path in paths:
        match = NAME.match(os.path.basename(path))
        if not match:
            raise SystemExit("error: unexpected log name %s" % path)
        summary, loads = parse(path)
        runs.setdefault(match["course"], []).append((int(match["run"]), match["tree"], summary, loads))
    print("Whole-tick `RaceWorld.advance_fixed_tick()` p99 in ms, %d running ticks per run, runs in "
          "interleaved order." % next(iter(runs.values()))[0][2]["ticks"])
    print()
    print("| course | tree | p99 per run | mean p99 | range | mean tick | traces | load 1 min |")
    print("| --- | --- | --- | ---: | ---: | ---: | --- | ---: |")
    comparison = []
    budget = {tree: [0, 0, 0.0] for tree in trees}
    for course in sorted(runs):
        ordered = sorted(runs[course])
        by_tree = {}
        for run, tree, summary, loads in ordered:
            by_tree.setdefault(tree, []).append((run, summary, loads))
        for tree in trees:
            if tree not in by_tree:
                raise SystemExit("error: %s has no %s runs" % (course, tree))
            items = by_tree[tree]
            p99 = [item[1]["advance_ms"]["p99"] for item in items]
            means = [item[1]["advance_ms"]["mean"] for item in items]
            hashes = sorted({item[1]["trace_sha256"][:12] for item in items})
            loads = [value for item in items for value in item[2]]
            budget[tree][0] += sum(1 for value in p99 if value <= BUDGET_MS)
            budget[tree][1] += len(p99)
            budget[tree][2] = max(budget[tree][2], max(p99))
            print("| %s | %s | %s | %.3f | %.3f-%.3f | %.3f | %s | %s |" % (
                course, tree, ", ".join("%.3f" % value for value in p99), statistics.fmean(p99),
                min(p99), max(p99), statistics.fmean(means), " ".join(hashes),
                ("%.1f-%.1f" % (min(loads), max(loads))) if loads else "n/a"))
        base = trees[0]
        for tree in trees[1:]:
            # Pair each run with the nearest earlier or later run of the base
            # tree in the interleaved order.
            base_runs = [(run, summary["advance_ms"]["p99"]) for run, summary, _loads in by_tree[base]]
            paired = []
            for run, summary, _loads in by_tree[tree]:
                nearest = min(base_runs, key=lambda item: (abs(item[0] - run), item[0]))
                paired.append(summary["advance_ms"]["p99"] - nearest[1])
            base_mean = statistics.fmean(value for _run, value in base_runs)
            tree_mean = statistics.fmean(summary["advance_ms"]["p99"] for _run, summary, _loads in by_tree[tree])
            comparison.append("| %s | %s vs %s | %.3f | %.3f | %+.3f | %s |" % (
                course, tree, base, base_mean, tree_mean, tree_mean - base_mean,
                ", ".join("%+.3f" % value for value in paired)))
    print()
    print("| course | comparison | base mean p99 | mean p99 | change | paired changes |")
    print("| --- | --- | ---: | ---: | ---: | --- |")
    for line in comparison:
        print(line)
    print()
    for tree in trees:
        within, total, worst = budget[tree]
        print("%s: %d of %d runs at or under %.1f ms p99; worst run p99 %.3f ms." % (
            tree, within, total, BUDGET_MS, worst))


if __name__ == "__main__":
    main(sys.argv[1:])
