# M4.5 seeded matrix after recovery: bounded rerun

Date: 2026-12-02. This is mechanical lab evidence, not M4 or M4.5 acceptance.

## Source and isolation

The shared checkout's `HEAD` was `45b184c20a6566df7b9e8a6a00e7478108c05057`.
The runner created a private plain `git archive` of that commit, then overlaid
`src/race/race_simulation.gd` and the complete current
`tools/seeded_race_lab/` directory. The staged
`frozen_source_sha.txt` contained the same commit. No Git mutation, shared
`.godot/` cache, branch, worktree or clone was used by this worker.

The engine was `/opt/homebrew/bin/godot`, reporting
`Godot Engine v4.7.2.stable.official.ed1daf0bf`. Every engine stage used private
`HOME`, `TMPDIR` and XDG directories and serialized through
`work/agents/coordinator/godot-test.lock` with `/usr/bin/lockf -k`.

The 100-seed command was:

```sh
ROADSTORM_GODOT=/opt/homebrew/bin/godot \
  tools/seeded_race_lab/run_validation.sh --seeds 100 --timeout 1800 \
  --keep-scratch \
  --stage-root work/agents/f9cc8bec-50f4-4b06-9427-98d941a77821/stage \
  --log work/agents/f9cc8bec-50f4-4b06-9427-98d941a77821/matrix-100-validator.log
```

The executed runner's SHA-256 was
`b15c04a176fb83f4bf6df58d1bb7928cc1754a9a87193a8cc73455efe914b2f7`,
matching the working-tree runner. The validator log's SHA-256 was
`4fd02be08ac52741c38e1de41ef6d43aba279c2eb050e43e6c0b933f278f9ec7`.

## Wall-clock result

Start was `2026-12-02T21:07:43Z`; end was `2026-12-02T21:20:55Z`.
Exact elapsed wall time was **792 seconds (13 minutes 12 seconds)**, including
staging, waiting for the shared lock, import, validator and probe. The runner
exited **0**. The validator stage began after earlier engine users released the
lock and completed well inside its 1800-second bound. This is a wall-clock
measurement, not a CPU-time or performance claim.

## Matrix

All 100 seeds ran once at each of three difficulties, one lap and eight AI cars
per race: **300 races, 2400 starts, 800 starts per difficulty**.

| Difficulty | Races completed | Starts | Finishers | Finish rate | Deadlocks | DNF races | DNF cars |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| rookie | 100 | 800 | 800 | 100% | 0 | 0 | 0 |
| racer | 100 | 800 | 800 | 100% | 0 | 0 | 0 |
| expert | 100 | 800 | 800 | 100% | 0 | 0 | 0 |
| Total | 300 | 2400 | 2400 | 100% | 0 | 0 | 0 |

Every difficulty had an empty `deadlock_seeds` list and
`mechanical_pass:true`. The batch reported `ok:true` and
`mechanical_pass:true`. The validator passed 11/11 cases and 86/86 checks,
including the 21 bounded-matrix checks. No script, parse, resource-load, runtime
error or fatal error was reported in the validator. Import reported only the
known nested `tools/font_lab` project warning; the runner's error gate remained
active.

The deliberate failure probe exited **3** as required. Its log reported one
check, one intentional failure and `pass:false`. The runner printed
`failure_probe_rc=3 (expected 3)` and
`seeded_race_lab_status=0 source_sha=45b184c20a6566df7b9e8a6a00e7478108c05057 seeds=100 timeout=1800`.

## Timeout interpretation and regression proof

The earlier 600-second run ended because its hardcoded wrapper timeout expired.
It emitted neither a matrix summary nor a probe result. That was an incomplete
run, not a deadlock finding and not a pass. The runner now accepts
`--timeout SECONDS`, validates a positive integer before staging, defaults to
600, and applies that value to the outer `timeout -k 5` and the shared lock wait
for version, import, validator and failure probe. The five-second kill grace,
lock path and per-stage serialization remain. Simulation tick, safety and
standard-finish limits are unchanged; no acceptance threshold was relaxed.

`python3 tools/seeded_race_lab/test_runner.py -v` passed four focused tests in
5.871 seconds on the final rerun (also 3.072 seconds on the initial run) on
2026-12-02. Using a fake engine and an isolated lock, it:

- records argv and timeout/lock process ancestry for all four engine stages;
- proves explicit `--timeout 37` and default `600` reach each wrapper;
- rejects `0`, `-1`, `1.5`, `abc` and empty values with exit 2 before staging or
  engine execution;
- kills a sleeping validator with a one-second bound, requires runner failure
  and proves the probe does not run;
- checks the unchanged default ten-seed engine argument and successful fake
  probe gate.

A separate real ten-seed control used the same source commit, engine, shared
lock, `--timeout 1800`, private import and failure probe. It exited 0 in 75
seconds wall time, passed 11/11 cases and 86/86 checks, and completed 30 races /
240 starts with 240 finishers, 100% finish rate, zero deadlocks, zero DNF races
and zero DNF cars at every difficulty. Its deliberate probe exited 3 as
required. Logs are `matrix-10-{runner,validator}.log` and
`matrix-10-timing.txt` in the same job directory. This confirms the default
ten-seed selection still runs normally with the timeout option; it is not used
to strengthen the 100-seed evidence.

## Evidence and limits

Private logs and scratch are under
`work/agents/f9cc8bec-50f4-4b06-9427-98d941a77821/`:

- `matrix-100-timing.txt`: exact UTC start/end, epoch values, wall seconds and rc.
- `matrix-100-runner.log`: complete wrapper output, including lock/environment
  diagnostics emitted by macOS `lockf`.
- `matrix-100-validator.log`: complete validator output.
- `stage/seeded-race-lab.cRGX9m/{version,import,validator,failure_probe}.log`:
  individual stage logs and the preserved frozen project.
- `runner-tests.log`: the four-test fake-engine result.

This lab uses a kinematic route-local simulation, not Jolt body contacts. It
covers deterministic mechanical completion, not paired-vehicle handling,
visual quality, production replay serialization, performance on target hardware,
or M4/M4.5 acceptance. One successful host run does not establish cross-host or
cross-engine determinism. The 792-second wall time includes lock contention and
is not a benchmark.
