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
  [--trace-out=/absolute/trace.jsonl] [--label=name]
```

The last line is `JOLT_BUDGET_SUMMARY {json}`; failures print
`JOLT_BUDGET_FAIL <reason>` and exit 1. `summarize_budget.py LOG...`
(standard library) tabulates runs and takes the median of the per-phase
statistics across profiled runs.

## Limits

Timing on a shared host is noisy. Interleave baseline and candidate runs,
repeat them, and report the spread. `performance_claim` is always false: the
lab measures one scripted race per process, does not render, and is not
release-budget evidence by itself. The measured tick includes the RaceWorld
presentation and audio work around the backend step; the profiler covers only
the backend step.
