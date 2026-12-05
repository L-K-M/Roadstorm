# RaceWorld lab fixture review (read-only, commit 6935d82)

Scope: read-only investigation of the pre-existing `configured_event_entry_point`
failure in `tools/race_world_lab/validate_race_world_lab.gd`. No production
edits, no script execution, HOME untouched. `git diff 6935d82 HEAD` is empty
for every file involved, and the pristine baseline copy under
`work/agents/resume-race-world-baseline/source/` is byte-identical for
`race_world.gd`, `validate_race_world_lab.gd` and `profile_schema_v2.gd`, so
the failure is identical at 6935d82 and HEAD (d8ca810).

## Failure mechanism

`_configured_event_case()` (`tools/race_world_lab/validate_race_world_lab.gd:547`)
builds an event with `"configuration": "garage"` (line 553; `mode` defaults to
`"quick_race"`, `src/modes/event_config.gd:17`, so `EventConfig.validate`
accepts it), sets a two-key `Presentation.profile_snapshot`
(`{"profile_id": "profile.j10.lab", "settings": {...}}`, line 551), instantiates
`RaceWorld`, assigns `fresh.event_config`, and adds it to the tree. It never calls
`bind_solo_profile`.

On `_ready` -> `_initialize()`, `src/presentation/race_world.gd:308-319`:
`solo_garage` is true, so it calls
`Loadout.resolve_motor(_solo_profile, ...)`. `_solo_profile` is `{}`
(race_world.gd:140); only `bind_solo_profile` (race_world.gd:1992-1996) populates
it, and only `src/boot/main_menu.gd:715` and `:1008` call that, from the real
menu launch paths (`_open_solo_race`, main_menu.gd:1003-1008). In the lab the
saved profile is nil/unbound.

`Loadout.resolve` (`src/progression/loadout.gd:153-176`) treats
`QUICK_RACE_GARAGE` as a progression context, so it runs
`ProfileSchemaV2.validate({})`, which fails the size check at
`src/save/profile_schema_v2.gd:144-147` — "profile must contain exactly the 17
v2 fields" (the baseline's "exactly 17 fields"; the pristine
`work/agents/resume-race-world-baseline/run.log` is the menu-only boot with no
profile snapshot published, i.e. nil). race_world.gd:313-314 then sets
`setup_error = "Solo Garage: profile must contain exactly the 17 v2 fields"`,
`_initialize` returns false, and the lab check
`c.check(fresh.setup_error.is_empty(), "configured scene initializes ...")`
fails, so case `configured_event_entry_point` reports `"pass": false` and the
summary exits 1.

History: the case was added in 3c6d021 with `"configuration": "garage"` while
race_world.gd had no garage handling (configuration was only carried through).
adc399b "Offer Stock and Garage tuning in solo modes" added the
`resolve_motor(_solo_profile, ...)` block at race_world.gd:308-319, breaking the
fixture from that commit onward — pre-existing at 6935d82.

## Proposed minimal repair

Change one word in the fixture at `validate_race_world_lab.gd:553`:
`"configuration": "garage"` -> `"configuration": "stock"`.

The case's stated purpose (comment above `_configured_event_case`, line 544-546)
is J10: "the supported pre-tree EventConfig entry point must drive the real
scene and preserve the selected profile identity for GameFlow." Every check in
the case (laps/seed/finish_policy/car_id propagation, eight-car field, palette,
`flow.snapshot()["profile_id"]` and `["car_id"]`) is satisfied by the stock path;
none exercises garage behavior. With `"stock"`, `solo_garage` is false, the
`resolve_motor` block is skipped, and setup succeeds with the partial
`profile_snapshot`, which production code only reads for `profile_id`
(race_world.gd:1113-1115) and `settings` — never schema-validated there.

Keeping `"garage"` instead would not be minimal: `profile_id "profile.j10.lab"`
violates `ID_PATTERN` (`^[a-z][a-z0-9_]{0,31}$`, profile_schema_v2.gd:15), and
`car.thunderbrick` is a non-starter that a valid sealed profile can only unlock
via a cup-earned entry (`_valid_cars`/`_car_earned`, profile_schema_v2.gd:229-266)
plus a matching `upgrades` entry (`_valid_upgrades`, :269-287), and
`bind_solo_profile` also needs a `ProfileSession` for later saves.

## Behavior no longer covered by this lab

With `"stock"`, `validate_race_world_lab.gd` stops exercising the garage branch
of `RaceWorld._initialize` (race_world.gd:308-319), the Solo Garage setup-error
refusal, AI inheriting the human's saved garage motor (race_world.gd:495-500),
and `_solo_loadout`/garage configuration hash (race_world.gd:1910-1918). That
behavior remains covered elsewhere:

- `tools/solo_config_lab/validate_solo_config.gd` (added with adc399b): real
  menu, real sealed profile saved through a `ProfileSession` to a private
  fixture, starts Garage Quick Race (8 cars, Engine 1/Tires 1 effects on human
  and all 7 AI, saved paint, real ticks) and Garage Time Attack (record-key
  distinctness, ghost reload) through the real scene via `bind_solo_profile`.
- `tools/loadout_lab/validate_loadout.gd`: `Loadout.resolve`/`resolve_motor`
  per context, `invalid-profile:` refusal, car-locked refusal, hash
  determinism.
- `tools/local_cup_lab/validate_local_cup_garage.gd` /
  `validate_local_cup_garage_live.gd`: local-cup garage motors
  (race_world.gd:605-613).

## Validation procedure (not executed here)

1. Apply the one-word fixture change on a branch from origin/main.
2. `tools/race_world_lab/run_validation.sh` — it stages a frozen `git archive`
   copy under `work/tmp` with its own scratch HOME, so no HOME override is
   needed. Expect `RACE_WORLD_LAB_CASE` `configured_event_entry_point` with
   `"pass": true`, summary `"pass": true`, `CHECKS_FAILED=0`, and
   `race_world_status=0`.
3. `python3 tools/solo_config_lab/run_validation.py` to confirm the garage
   scene path still passes (`SOLO_CONFIG_PRIVATE_VALIDATION PASS`,
   `CHECKS_TOTAL=76 CHECKS_FAILED=0`).
4. `tools/ci/ci.sh` (doctor/import/validate/test) on the branch before merge.
