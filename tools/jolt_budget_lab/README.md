# Jolt budget lab

Development measurement for the eight-car Jolt race tick on the real
`RaceWorld` scene. One process runs one course: the scene opts into the Jolt
backend, the countdown runs, then a fixed number of running ticks are driven
through `RaceWorld.advance_fixed_tick()` with the scripted human command of
the race backend runtime lab. Every tick is timed.

With `--profile` the lab attaches the development `RaceTickProfiler`
(`src/race/race_tick_profiler.gd`) to the backend and reports per-phase
mean, p50, p95, p99, maximum, replan-tick mean and slowest-5% tail mean. The
profiler is off by default in every other caller; attaching it changes only
timing, never the trace.

The lab also hashes a per-tick trace (every car's committed pose, route state,
commands, recoveries and ranking, plus a final digest of results, retained
telemetry and initial state). Profiled and unprofiled runs of the same source
must report the same `trace_sha256`. Compare hashes across variants to prove
that an optimization is behavior-neutral.

## Invocation

Headless with the pinned Godot 4.7.2 binary and private XDG/TMPDIR paths:

```sh
godot --headless --fixed-fps 60 --path <checkout> \
  --script res://tools/jolt_budget_lab/jolt_budget_lab.gd -- \
  [--course=course.riviera_run] [--ticks=1500] [--profile] \
  [--attribute-world] [--trace-out=/absolute/trace.jsonl] [--label=name]
```

The last line is `JOLT_BUDGET_SUMMARY {json}`; failures print
`JOLT_BUDGET_FAIL <reason>` and exit 1. `summarize_budget.py LOG...`
(standard library) tabulates runs and takes the median of the per-phase
statistics across profiled runs.

Runs of a newer source must reproduce the older source's trace hash when
the newer changes are meant to be exact.

With `--profile` the summary also reports planner calls per tick
(`replans_per_tick`), resubmissions by refused motion status and
kind (`resubmissions`), and `tick_classes`: whole-tick and pair-resolver
statistics for ticks with a resolver contact, with a resolver candidate pair
but no contact, and with no candidate pair, plus the classes of the 1%
slowest ticks.

`--attribute-world` drives the running ticks through a step-by-step replica
of `RaceWorld.advance_fixed_tick()` (single view, command override) and
reports per-part statistics in `world_segments_ms`. It must reproduce the
production path's trace hash; it checks that the RaceWorld members it calls
still exist, but a changed `advance_fixed_tick()` needs the replica updated.

## Budget table for a quiet window

`run_budget_table.sh` copies two or more trees, gives each a private
`config/name`, copies one tree's budget lab over the others, imports them and
runs every course with interleaved repeats (A B B A per repeat, A B C C B A
for three trees), logging the load average around every run.
`summarize_table.py` prints the table. `--out` must be a new or empty
directory, so a table never includes runs of an earlier invocation; tree
names use lowercase letters, digits and underscores, and arguments after
`--` reach the lab unchanged.

```sh
TMPDIR=<tmp> tools/jolt_budget_lab/run_budget_table.sh \
  --tree base=<base checkout> --tree source=<source checkout> \
  --out <dir> --godot <godot> [--repeats 2] [--ticks 1500]
```

A run takes about 27 s on the shared 14-core development host, so two trees
with two repeats (48 runs) take about 22 minutes and three trees (72 runs)
took 32 to 33 minutes. Stop other engine processes first; the table reports
the load around every run, and the 1-minute load should stay near idle.

## Limits

Timing on a shared host is noisy. Interleave baseline and candidate runs,
repeat them, and report the spread. `performance_claim` is always false: the
lab measures one scripted race per process, does not render, and is not
release-budget evidence by itself. The measured tick includes the RaceWorld
presentation and audio work around the backend step; the profiler covers only
the backend step.
