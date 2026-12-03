# Arcade Rush timer lab

Focused isolated regression harness for `src/modes/arcade_rush_timer.gd`.
It stages only the timer, lab scripts and a minimal project into a temporary
private directory under the requested `--stage-root`. Godot imports and runs
headless with `--fixed-fps 60`; private `HOME`, `TMPDIR` and XDG directories hold
all caches. The live checkout's `.godot/` cache is never used or modified.
No downloads or installs are performed.

## Run

```sh
python3 tools/arcade_rush_lab/run_validation.py \
  --stage-root work/agents/continuation-20261203/j56-arcade-timer/scratch \
  --summary-out work/agents/continuation-20261203/j56-arcade-timer/lab-result.json
```

`--godot PATH` or `ROADSTORM_GODOT` selects an existing engine. The runner
requires exactly `4.7.2.stable.official.ed1daf0bf` from
`tools/ci/pin/engine.txt`. `--timeout` is bounded to 1..120 seconds per engine
call. Scratch is deleted on exit unless `--keep-scratch` is supplied.

Exit 0 means the validator passed and the deliberate failure probe failed as
expected. Exit 1 means a behavioral check failed. Exit 2 means setup or engine
execution failed. The probe must exit 3 with exactly one failed check; treating
exact-expiry finish success as failure is intentionally wrong.

## Production API for J58

```gdscript
var loaded := ArcadeRushTimer.from_dictionary(config, measured_reference)
if not loaded["ok"]:
    return loaded # code/error; no timer was constructed
var timer: ArcadeRushTimer = loaded["timer"]
var result := timer.consume_tick(crossings, race_tick_end_us)
```

`config` supplies `mode=arcade_rush`, `course_id`, `car_id`, `laps=1`,
`configuration=stock`, `difficulty`, `start=standing`, an assist identifier, and
engine/handling/course/reference-driver revision fields. The reference must
supply schema `roadstorm.arcade_rush_reference.v1`, an explicit `revision`,
`provenance`, the exact matching `binding`, and four integer `sector_us` plus
four integer `mistake_margin_us` values. These are caller-provided measured
standing-start sector times and measured mistake margins. The timer does not
fetch, infer, invent, tune or persist them.

The caller selects the three authored intermediate timing gates and the finish
from the accepted route travel. Pass their dense ordinals 0–3 as
`gate_index`, with absolute race microseconds in `crossing_time_us`.
Do not pass physical validation gate IDs directly. The list is ordered by
crossing time and bounded to 16 samples per tick. Reset, correction and
teleport segments produce no timing crossings. Dictionaries with an explicit
`motion_kind` must use TRAVEL (0).

The result snapshot exposes `state` (`running`, `succeeded`, `failed`),
`clock_us`, `deadline_us`, `next_gate_index`, `accepted_gates`, this tick's
`rejected` samples and their codes, all four `budgets_ms`, reference binding and
revision, pause state, and `credits=0`. Invalid tick times return `ok=false`
without mutation. Duplicate, skipped, reversed, malformed, non-travel, paused
and out-of-tick samples are ignored and listed; no sample can award twice.
Three intermediate gates add the next budget once. Finish at exact expiry
succeeds. Without a valid crossing, a tick ending at expiry fails immediately.
Terminal snapshots ignore later input. Rejection diagnostics live in the
returned snapshot for that call.

The timer has no reset-to-zero operation. Recovery resets consume ordinary race
time and cannot create crossings. The caller freezes the race clock while
paused, calls `set_paused(true)`, and resumes with `set_paused(false)`.

## Fixture scope

`fixture.gd` is explicitly synthetic integer-arithmetic data, not measured
production reference data or gameplay evidence. It covers exact budget rounding
for all factors, exact and one-microsecond-late expiry at all four gates,
multiple crossings within one 60 Hz tick, visible invalid-sample rejection,
duplicate/skip handling, reset time consumption, pause freeze, stable terminal
states, zero credits, reference binding/refusal checks, and the object-shaped
crossing path used by J58.
