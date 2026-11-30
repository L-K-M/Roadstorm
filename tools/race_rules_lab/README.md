# Race rules laboratory

`src/race/race_rules.gd` is a pure, deterministic `RaceRules` component for
the M4.4 race-rules slice, plus this directory's headless Godot 4.7.2
validation entry point and bounded isolated runner. It is not scene, physics,
contact, DriveLab or seeded-harness integration and does not claim M4.4
acceptance.

## Files

| Path | Role |
| --- | --- |
| `src/race/race_rules.gd` | owned component: wrong-way, stuck, shortcut protection, respawn immunity |
| `tools/race_rules_lab/race_rules_checks.gd` | 14 lab cases and shared assertions |
| `tools/race_rules_lab/validate_race_rules_lab.gd` | headless `SceneTree` validation entry point |
| `tools/race_rules_lab/failure_probe.gd` | deliberate failing-check control, exit 3 |
| `tools/race_rules_lab/run_validation.sh` | frozen-source, private-cache, shared-lock runner |

## Component behaviour

`RaceRules.build(course, options)` accepts a committed
`CourseProgress.Progress` or the documented equivalent dictionary
(`lap_length_m`, ordered `gates`, optional `progress_samples`,
`reset_anchors`, `closed`). It validates the ordered gate model and the
options, and returns `{"ok":true, ..., "rules":RaceRules}` or a structured
refusal with `rules:null`.

`rules.advance_tick(race, cars, dt_s)` consumes a committed `RaceState` (or a
documented phase/progress dictionary) and one committed `CarState` per
participant (or a documented car dictionary). It returns a result dictionary
with `decisions` (typed `Decision` records) and `decision_dicts` (plain
dictionaries), keyed by participant ID.

Wrong-way evidence requires a grounded car moving at or above a configurable
speed, facing at or beyond a configurable cosine threshold away from the local
route forward vector, and decreasing committed progress. Evidence accumulates
distance and time; the warning activates at either threshold and clears only
after forward travel or a quiet interval. Grid and countdown phases are
excluded.

Stuck detection requires a grounded, nearly stationary car that is not making
progress, held for a configurable window. Grid/countdown cars and airborne
cars are excluded. A moving interval must hold for a configurable clear time
before accumulated stuck time is discarded.

Shortcut protection compares committed progress with the ordered gate stations
and the authoritative accepted-gate state. A missed required gate is a warning
beyond 10 m and a reset refusal beyond 30 m or two seconds, matching
`docs/GAME_DESIGN.md`. A single-tick jump beyond a configurable distance is a
`progress_jump` refusal. Leaving the road corridor and re-entering ahead of
the departure point is an `off_corridor_reentry` refusal; remaining
off-corridor beyond two seconds is an `off_corridor_timeout` refusal. A reset
refusal latches until `clear_shortcut()` or a respawn, and names the reset
anchor at or behind the relevant legal progress.

`note_respawn()` or a per-tick `respawned` flag starts a 1.5 s per-car
immunity timer. The timer decays by exactly the supplied tick duration.
`is_immune()` exposes the current state. The component never writes
`CarState.contact_immunity_s` or any other authoritative simulation field.

`clear_shortcut()` clears one latched refusal, `clear_shortcuts()` clears all
of them, and `reset()` clears every derived per-car state so a race restart or
a new event cannot inherit the previous attempt's history.

Options (all optional) cover the tick rate, immunity duration and every
wrong-way, stuck, shortcut and corridor threshold. See `OPTION_KEYS` in the
component for the documented set.

## Run

From the repository root, with the pinned Godot 4.7.2 binary on `PATH` (or
`--godot`):

```sh
sh tools/race_rules_lab/run_validation.sh \
  --project . \
  --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/race_rules_lab \
  --lock-wait 300 --outer-timeout 120 \
  --log work/race_rules_lab/validator.log \
  --summary-out work/race_rules_lab/summary.json \
  --evidence-out work/race_rules_lab/evidence.txt \
  --keep-scratch
```

The runner exports a plain `git archive` of the committed HEAD, overlays only
`src/race/race_rules.gd` and `tools/race_rules_lab/**`, uses private
`HOME`/`TMPDIR`/XDG directories, verifies the pinned engine string, serializes
the engine sequence on `work/agents/coordinator/godot-test.lock` with
`/usr/bin/lockf -k`, and bounds every engine call with `timeout -k 5`. It runs
the validator and the deliberate failure probe. Exit code 0 means the
validator passed, the summary gates held, and the probe exited its distinctive
rc 3; 1 means a validation/output/cleanup gate failed; 2 means unsafe inputs or
an unusable engine.

## Scope limits

- Pure headless component checks; no scene, physics, rendering, audio, GUI,
  contacts or integrated race wiring.
- Gate crossings and progress are caller-committed RaceState inputs; this
  slice does not detect swept crossings itself.
- The corridor is the local committed road width plus a configurable runoff;
  a banked or tightly curved support plane can rotate relative to the route
  frame, and the 2D road-plane record cannot fully resolve that residual.
- No paired vehicle contacts, no seeded race harness, no DriveLab integration
  and no M4.4 milestone acceptance is claimed.
- The fixtures are original lab data, not Riviera Run or any shipped course.
