# Race state laboratory

`src/race/race_state.gd` is a pure, deterministic `RaceState` for the M4.1
race-state slice, plus this directory's headless Godot 4.7.2 validation entry
point and bounded isolated runner. It is not scene or DriveLab integration and
does not claim M4.1 acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/race/race_state.gd` | owned component: countdown/grid, validated laps, ranking, deadlines, DNF/withdrawal, restart, snapshot/restore |
| `tools/race_state_lab/race_state_checks.gd` | 16 lab cases and shared assertions |
| `tools/race_state_lab/validate_race_state_lab.gd` | headless `SceneTree` validation entry point |
| `tools/race_state_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/race_state_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Component behaviour

`RaceState.build_state(input, participants, options)` accepts a committed
`CourseProgress.Progress` or the documented equivalent dictionary
(`lap_length_m`, ordered `gates` with `station_s`/`role`, optional `closed`,
`course_id`, `revision`). It validates ordered unique gates, a start gate at
station 0, a finish gate at `lap_length_m`, a unique roster and the options.
Construction returns a result dictionary with `ok`, `code`, `code_name`,
`error`, `diagnostic` and `state`.

The state machine is `grid -> countdown -> running -> finished`. Countdown
ticks decrement to GO; the first running tick is tick 0. Per tick the caller
supplies, per participant, an optional committed `progress_m` and an ordered
`gate_indices` list of accepted swept crossings. Gate crossings are
authoritative: a gate equal to the next required gate is accepted; a gate
ahead of it is refused as `skipped`; a gate behind it is refused as
`reversed`, or ignored as a `duplicate` when it was already crossed. A finish
crossing is detected in the tick it is reported, including a tick that also
carries the last checkpoint. A multi-lap race restarts the required gate
sequence after each lap.

Ranking orders finishers by exact finish tick, then exact integer microseconds,
then participant ID; unfinished entries follow by completed laps, next
required gate, committed progress and participant ID. Display times round
independently, so equal display times are a close finish and never a shared
place. `results()` exposes `close_finish_pairs` and `exact_tie_groups`.

Deadline policies are `standard` (45 seconds after the first finisher),
`wait_for_humans` (the last active human or 300 seconds after the first
finisher, then the later of the standard deadline and the last-human finish)
and `none`. A GO-based safety cap defaults to `max(600 seconds, 3 * reference
event seconds)` and can be replaced or disabled. At a deadline or cap, active
participants become DNF with reason `deadline` or `safety_cap`; a crossing in
the same tick is processed first. `withdraw()` retires an active participant as
`withdrawn`, distinct from DNF. `min_participating_slots` ends a humans-only
exhibition explicitly when withdrawals drop below the required participating
slots, leaving still-active cars `unclassified` rather than DNF.

`restart()` returns to the grid with the roster, gate model and options
preserved. `snapshot()` and `RaceState.restore()` round-trip the full state.

Unimplemented seams, explicitly not claimed: scene/DriveLab integration,
physics and accepted-swept-crossing production, respawn immunity, wrong-way
warnings, stuck detection, shortcut protection, overpass/wide-runoff/jump
gate detection, grid pose/rollout, pause, results rewards, and mode rules
beyond the documented deadline and exhibition policies.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
sh tools/race_state_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/race_state_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/race_state_lab/validator.log \
  --summary-out work/race_state_lab/summary.json \
  --evidence-out work/race_state_lab/evidence.txt \
  --keep-scratch
```

The runner exports a plain `git archive` of the committed HEAD, overlays only
`src/race/race_state.gd` and `tools/race_state_lab/**`, uses private
`HOME`/`TMPDIR`/XDG directories, verifies the pinned engine string, serializes
the engine sequence on `work/agents/coordinator/godot-test.lock` with
`/usr/bin/lockf -k`, and bounds every engine call with `timeout -k 5`. It runs
the validator and the deliberate failure probe. Exit code 0 means the
validator passed, the summary gates held, and the probe exited its distinctive
rc 3; 1 means a validation/output/cleanup gate failed; 2 means unsafe inputs or
an unusable engine.

## Scope limits

- Pure headless component checks; no scene, physics, rendering, audio, GUI or
  integrated race wiring.
- Gate crossings are caller-reported accepted swept events; this slice does
  not detect missed, reset, overpass, wide-runoff or jump crossings itself.
- No respawn immunity, wrong-way warnings, stuck detection or shortcut
  protection.
- The fixtures are original lab data, not Riviera Run or any shipped course.
- No M4.1 or milestone acceptance is claimed.
