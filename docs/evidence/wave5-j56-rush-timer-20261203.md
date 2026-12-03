# J56 Arcade Rush timer evidence

Date: 2026-12-03. Base: `1c6a1b7702cb8acaf4e4ef0aab05d9755b482772`.
Scope: pure Arcade Rush timing only. No UI, scenes, persistence, rewards,
reference generation, Git operations, shared source edits outside the owned
timer, installs or downloads.

## Implemented contract

`src/modes/arcade_rush_timer.gd` adds `ArcadeRushTimer`, schema
`roadstorm.arcade_rush_timer.v1`. It implements GAME_DESIGN lines 103-105 and the
M6/M7 Arcade Rush timing slice. It consumes absolute race microseconds, matching
`RaceRouteMotion.AcceptedSegment` and `GateCrossing.crossing_time_us`.

The initial deadline is budget 0. Each valid ordered intermediate crossing adds
the next budget exactly once. The finish succeeds at `crossing_time_us <=
deadline_us`; one microsecond later fails. Crossings are processed in caller
order with nondecreasing times, so several gates in one 60 Hz tick are resolved
in order. The finish crossing time remains the final timer clock rather than
being overwritten by the later tick end.

Budgets use integer arithmetic:

```text
budget_ms = floor((factor_hundredths * reference_sector_us
                   + 100 * mistake_margin_us + 50000) / 100000)
```

Factors are 120/110/102 for Rookie/Racer/Expert. This is exact round-half-up to
milliseconds for accepted nonnegative integer microsecond inputs. No floating
point is used in the timing decision.

`ArcadeRushTimer.from_dictionary(config, reference)` returns `{ok, timer}` or
`{ok:false, code, error}`. The reference must have schema
`roadstorm.arcade_rush_reference.v1`, a nonempty explicit revision and
provenance, and an exact binding to mode, course, car, one lap, stock
configuration, difficulty, standing start, Standard assists, and explicit
engine/handling/course/reference-driver revisions. Four positive integer
`sector_us` and four nonnegative integer `mistake_margin_us` values are required.
Mismatched, incomplete, float, negative and missing records are refused. The
component never fetches or synthesizes reference data and never tunes budgets.

J58 calls `consume_tick(crossings, tick_end_us)` with legal
`RaceRouteMotion.GateCrossing` objects in nondecreasing crossing-time order.
Equivalent dictionaries are accepted, including optional `motion_kind`; only
TRAVEL (0) counts. Route-motion correction, teleport and reset segments emit no
GateCrossing and therefore cannot award. The timer has no reset-to-zero
operation; reset/recovery ticks consume ordinary race time.

The returned snapshot includes state, pause state, difficulty, all four budgets,
reference revision/binding, clock, deadline, next gate, accepted gates, this
tick's rejected samples and codes, and `credits=0`. Malformed, non-travel,
paused, reversed-time, outside-tick, duplicate, skipped and expired samples are
visibly rejected without awarding. Invalid tick times refuse without mutation.
`set_paused(true)` freezes the timer; the caller also freezes the race clock.
Paused crossings are rejected. Terminal success and failure snapshots are
stable under later calls.

Actual J58 integration sequence and record shape are documented in
`tools/arcade_rush_lab/README.md`.

## Measured checks

Command:

```sh
python3 tools/arcade_rush_lab/run_validation.py \
  --stage-root work/agents/continuation-20261203/j56-arcade-timer/scratch \
  --summary-out work/agents/continuation-20261203/j56-arcade-timer/lab-result.json
```

Pinned engine: `4.7.2.stable.official.ed1daf0bf`.
Engine SHA-256: `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.

The runner staged the timer and lab into a disposable private project, imported
headless, and ran with `--fixed-fps 60`. It used private HOME/TMPDIR/XDG paths
and did not write the live `.godot/` cache. Import completed without warnings or
errors. Results:

- Validator: exit 0, 91 checks, 0 failed, 0.1413509590 seconds engine wall time.
- Intentional failure probe: exit 3, 1 check, 1 expected failure,
  0.1387729170 seconds. It deliberately expects exact-expiry finish success to
  fail, proving the failure gate detects a wrong result.
- Import: 1.3995285410 seconds.
- Source and staged-source SHA-256 matched before and after execution.

Coverage includes all three factor tables, exact half-millisecond rounding,
exact expiry and one-microsecond-late expiry at each of four gates, multiple
crossings in one 60 Hz tick, object-shaped GateCrossing input, duplicates,
skips, reversed times, malformed/missing/future/float times, invalid tick
refusal, reset time consumption without awards, pause freeze at a nonzero
clock, stable terminal states, zero credits, every binding field mismatch,
missing revision, float sectors and negative margins.

The fixture is explicitly synthetic. It is arithmetic test data, not a measured
stock standing-start reference and not gameplay evidence.

## Exact source hashes

| File | SHA-256 |
| --- | --- |
| `src/modes/arcade_rush_timer.gd` | `b0f96f828330dfa16817ba4630a30ea8a3be358344e90c24f66959ec1638f873` |
| `tools/arcade_rush_lab/README.md` | `720c9a80dd6de5a005686c51bcafeceb931c9b691f14abdd4fc5f17228f77f59` |
| `tools/arcade_rush_lab/failure_probe.gd` | `ff2cd8324062cea510d82c59f89bbd9da59c1c394b4900df140263450ce86b0d` |
| `tools/arcade_rush_lab/fixture.gd` | `41cf650b287b1321342bddf011c405582c0c037c5b9112c9fb698eba29fe014c` |
| `tools/arcade_rush_lab/lab_project.godot` | `bf6ecbbbc8d81ce4bdbe45fc3bb57bdadb21a6298c8c4a69244723bbe06d203a` |
| `tools/arcade_rush_lab/run_validation.py` | `1d120e949d795341350e539e71fc48d5a3c331821582e415e751e2b57cd2ccd9` |
| `tools/arcade_rush_lab/validate_arcade_rush_timer.gd` | `cdc6839f950e33d6d39baac3d002d6f172ffb6a80fc88a057f30f31c34df54e7` |

## Remaining limits

- No measured car/course standing-start splits or mistake margins were supplied;
  production records and M7.5/M8.1 pacing validation remain open.
- J58 scene/mode wiring, HUD countdown display, route-sweep integration,
  persistence and recovery flow are not implemented in this slice.
- No gameplay, exported platform, visual, controller or full-project CI check
  was run. The focused staged import and regression harness are the evidence.
- Unrelated pre-existing shared-checkout changes were preserved. No Git writes,
  branches, clones, worktrees, helper models or GUI applications were used.

## Coordinator integration

The first timer candidate failed five new boundary checks. The clock now
expires on the tick that reaches zero without a valid crossing, and its
terminal clock records the actual deadline. Timing sample rejections remain
bounded per call and unrecognized fields cannot turn a reversed record into a
grant. The exact reference binding supports non-Standard assists as well, and
a measured sector that rounds to zero is refused.

The extended lab passed 97 checks under pinned Godot, with the deliberate
failure returning 3. The caller must map authored timing gates to ordinals
0–3 and provide measured standing-start references and margins. The current
fixture is synthetic and supplies no production timings.
