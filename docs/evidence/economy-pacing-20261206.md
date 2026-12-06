# Economy simulation and pacing (PLAN M6.6 draft)

Date: 2026-12-06. Source: `1b4fbf3` plus this change (private plain archive,
pinned Godot `4.7.2.stable.official.ed1daf0bf`, headless). Implementer: Claude
Opus 5.5 worker. Status: draft for coordinator and owner review, after review
rounds 1 and 2. Two production defects found by the first simulation run are fixed
here (see "Production fixes"). No tuning constant was changed.

## What this covers

`tools/economy_pacing_lab/` drives the production rules on real sealed v2
profiles: `RewardRules`, `RaceProgress`, `GarageLoadout`, `CareerCup`,
`CareerLaunch`, `CupCatalog` and `CupStandings`. The model chooses inputs only
(finish places, style credits, laps, purchase order, retries). It restates no
payout, price, award or safety-cap formula: the cap comes from
`EventConfig.apply_reference_duration`, the same call the menu makes before
handing an event to RaceWorld. `check_report.py` recomputes every payout,
expectation and per-lap figure with the independent Fraction oracle in
`tools/reward_rules_lab/reward_oracle.py`, recomputes reference durations and
the design cap from the committed content files, and fails when any duration
source does not name the SHA-256 of its course file as it is on disk or the
engine pinned in `TimeAttackMedalCatalog.ENGINE_REVISION`.

Four CI suites, all auto-discovered by `tools/ci/ci.sh test`:
`tests/progression/test_economy_pacing.gd` (design invariants),
`tests/progression/test_reward_interruption.gd` (interruption rules),
`tests/save/test_profile_schedule_revision.gd` and
`tests/progression/test_event_safety_cap.gd` (regressions for the two fixes).

## Headline results

All figures are regenerated on `1b4fbf3` data, including the reshaped Alpine,
Canyon, Emerald, Metro and Stormpeak courses.

- Every standard three-lap solo Quick Race or Career finish affords the first
  upgrade: the lowest payout is the 800 base, equal to the Engine/Tires level 1
  price. A one-lap finish never does (best 433). At the reference
  distribution it takes three one-lap finishes; two best one-lap finishes
  (866) are enough.
- The documented reference (uniform places 1-8, 50 style) expects exactly 975
  credits per finish, 7.38 finishes for the 7,200 design car, so eight. Cycling
  places 1-8 through `RaceProgress` reaches 7,200 on finish 8. Every modelled
  distribution and style level needs 6 to 9 finishes, inside the design range.
- In this build Chassis cannot be bought (`GarageLoadout.purchase` refuses it
  with `unrepresentable-effects`), so a car tops out at Engine 2 + Tires 2 for
  4,800 credits: 5 finishes at the reference. The CI suite pins exactly these
  four levels and 4,800 credits, and every simulator run fails on any other
  purchase refusal.
- Lap scaling holds. Per lap, one lap can exceed three laps only by the single
  half-up rounding, at most 1/3 credit per lap. Per minute, one lap pays 18-25%
  less than three laps on every course and pace once a 60 s event overhead is
  included, and 1.5-2.1% less on racing time alone.
- Estimated credits per minute at the reference distribution, three laps,
  silver pace and 60 s overhead: 114 (Alpine) to 142 (Emerald).
- First cup (Coastal: Riviera and Emerald, three laps each): an estimated 13.1
  minutes at the scripted reference pace, 14.4 at silver pace and 15.9 at
  bronze pace, against a target of roughly ten. Racing time alone is 11.1 to
  13.9 minutes.
- Full collection at design (all four cups): 12 events and about 1.6 hours
  for a player who always wins; a median 18 events and 2.4 hours for the
  intermediate skew; a median 46 events and 5.9 hours (p90 17 hours) for
  uniform places. Only 25 of 100 beginner-skew runs finished within 400 events.
  Thunderbrick (Storm Tour victory) is the long pole.
- In the current build only Coastal and Highlands can be launched from the
  menu, so actual play reaches 7 of 12 cars: a median 10 events and about 74
  minutes at silver pace for uniform places (4 events and 31 minutes when
  always winning).
- With the safety-cap fix every offered course and lap count finishes before
  its cap at bronze pace. Three- and five-lap caps are 945 s (Emerald, three
  laps) to 2,020 s (Alpine, five laps), about three times the measured race;
  one-lap events keep the 600 s floor, which equals the design value there
  (three times the longest one-lap reference is 412.5 s). Quick Race,
  Career, local exhibition and Local Cup all derive their cap this way.

## Production fixes

Both fixes followed the bug-fix workflow: the regression test was written
first, run on the unmodified base and observed failing for the behavior (no
engine errors), then the fix was applied and the test observed passing. The
known-defect allowances in `test_economy_pacing.gd` are removed; its strict
checks now cover both.

### 1. Storm Tour schedule revision rejected by the profile schema

Root cause: `CareerCup._schedule_revision` for Storm Tour
(`roadstorm.career.schedule.v1:<catalog revision>:<six course IDs>`) is 165
characters, and `ProfileSchemaV2._valid_track_metadata` bounded
`schedule_revision` at 96, so `CareerCup.start` returned `invalid_schema` for
Storm Tour on every profile that completed the regional cups. Regional cups are
74 to 81 characters.

Fix: `ProfileSchemaV2.MAX_SCHEDULE_REVISION_LENGTH := 192`. A schedule of
all six current course IDs under an 11-character catalog revision
(`999.999.999`) is 171 characters; today's catalog revision is `0.1.0`. This
is headroom for the current revision format, not its maximum:
`CupCatalog` accepts numeric revision components of any length, and a
revision long enough to pass 192 would be refused as `invalid_schema`, not
truncated. The revision format and the schema version are unchanged, and the
bound only widens, so every save written under the old bound still validates.

Scope today: the menu stops Storm Tour earlier, at
`CareerLaunch.preset_physics_status` (`preset-physics-pending`, because its
2/1/1 AI preset includes Chassis). That is a deliberate guard and is
unchanged. The schema refusal was a latent blocker behind it: it would have
refused Storm Tour as soon as the preset physics landed, leaving Vortex,
Arrowhead and Thunderbrick unreachable. `storm_tour_start_probe.gd` now reports
both gates separately and reads the bound from the schema.

Regression test `tests/save/test_profile_schedule_revision.gd`: every cup's
revision and the 171-character headroom case fit the bound; Coastal's real
revision and a crafted 96-character revision still validate and round-trip
through `ProfileSession`; the bound is enforced exactly (bound passes, bound +
1 is `invalid_schema`); after the three regional cups Storm Tour starts, saves,
reopens, resumes, completes all six rounds, awards its three cars and saves
with all twelve cars. The committed test file, added alone to an unmodified
`1b4fbf3` copy: exit 1, 13 checks, 7 failed (including "CareerCup.start
accepts Storm Tour (invalid_schema inconsistent or oversized cup progress)").
After the fix: exit 0, 22 checks.

### 2. Race safety cap fixed at 600 s

Root cause: GAME_DESIGN asks for a GO-based safety cap of
`max(600 s, 3 x authored reference event duration)`. RaceWorld passes
`EventConfig.safety_cap_seconds()` to RaceState, but nothing set
`reference_event_seconds`, so every event got 600 s. At the measured
standing-start race time, a reference-pace entrant in a five-lap race on
Alpine (673 s), Canyon (626 s), Metro (602 s) or Stormpeak (645 s) was
classified DNF at the cap and earned nothing; faster driving may still have
finished. Five-lap Riviera needed a pace within 3.1% of the reference, and
five-lap Emerald at bronze pace (653 s) was cut off as well.

Fix, in one production helper (`src/modes/event_config.gd`):

- `EventConfig.reference_event_duration(course_id, laps)` reads the course
  catalog through `CourseCatalog.load_catalog` (which verifies every course
  file's SHA-256) and the committed medal catalog, and returns
  `laps x flying-lap median + STANDING_START_ALLOWANCE_SECONDS`.
- The flying-lap median is the stock Comet Time Attack median in
  `content/progression/time_attack_medals.json`, accepted only when its entry
  names the course's current `file_sha256` and `revision`. The catalog must
  pass the catalog-level rules of `TimeAttackMedalCatalog.for_identity`
  (schema, source revision, engine revision, drift phase revision) and the
  entry its median and provenance rules. The catalog's `engine_revision` and
  the running engine must both equal `TimeAttackMedalCatalog.ENGINE_REVISION`
  (`4.7.2-stable (official)`, now a named constant that `for_identity` also
  uses); otherwise the code is `engine-mismatch`. A course-mismatched entry is
  ignored (`stale-measurement`); a missing one is `unmeasured-course`. The car
  identity rules of `for_identity` (stock configuration, recipe, handling
  revision) are not repeated, so a handling change without re-measurement is
  not detected by the cap derivation.
- `STANDING_START_ALLOWANCE_SECONDS := 3.5`. The stock Comet Arcade Rush
  standing lap minus the Time Attack flying median is 3.08 to 3.32 s on all
  six courses (same driver and car, both bound to the current course hashes).
  Three times the allowance moves a cap by at most 10.5 s.
- `EventConfig.apply_reference_duration(config)` sets
  `reference_event_seconds`, or 0.0 with the refusal returned, so a config
  without a valid reference keeps the explicit 600 s floor.
- `main_menu.gd` calls it for every Quick Race and Career event it builds and
  `push_warning`s the refusal code and reason when no valid reference exists;
  the race still starts on the floor. Time Attack and Arcade Rush are one lap,
  where the floor already exceeds three times the longest one-lap reference
  (412.5 s), and Practice has no cap, so those builders are unchanged.

Regression test `tests/progression/test_event_safety_cap.gd`: for every
course and offered lap count the
reference is laps x the measured flying lap plus the allowance and the cap is
`max(600, 3 x reference)`; each course's measured standing-start cost fits the
allowance; a measurement bound to another course hash, medians measured on
another engine, a game running another engine and an unknown course are each
refused with a distinct code and a reason and keep 600 s; a five-lap Stormpeak
Quick Race and Career round one, both started from the real menu scene, hand
RaceWorld the derived reference, and RaceState's `safety_cap_tick` equals the
derived cap. The committed test file, added alone to an unmodified `1b4fbf3`
copy: exit 1, 13 checks, 5 failed (no derivation API; the menu Quick Race and
Career events reached RaceWorld with reference 0.0 and cap 600 s). After the
fix: exit 0, 68 checks.

Local exhibition and Local Cup (follow-up change, base `bfe2ddd`). RaceWorld
builds those events itself from the lobby handoff and refuses an
`event_config` alongside a `local_config`, so the menu fix could not reach
them and they kept a flat 600 s. RaceWorld now calls
`EventConfig.apply_reference_duration(_active_event)` once the local course
and lap count are final (`_apply_local_reference_duration`, only when a lobby
`local_config` is present), with the same `push_warning` and 600 s floor when
no valid reference exists. A one-lap exhibition now carries its reference and
keeps the 600 s cap, which is the design value for one lap. A three-lap Local
Cup round gets 945 to 1,216 s instead of 600 s; before, every modelled pace
still finished (slowest bronze three-lap race 506 s) but a player slower than
1.48 times the reference on Alpine was cut off. Practice, Time Attack and
Arcade Rush are built by the menu without a `local_config` and are unchanged.

Regression test `tests/presentation/test_local_event_safety_cap.gd`, through
the real lobby scene and RaceWorld: Highlands Local Cup round one (Alpine,
three laps, two seats) reaches RaceWorld with the derived 405.5 s reference, a
1,216 s cap and the matching RaceState `safety_cap_tick`, and steps; a
one-lap Stormpeak exhibition carries its 131.9 s reference and keeps 600 s;
Time Attack and Arcade Rush started from the menu keep no reference and the
600 s floor, and Practice keeps no cap. The committed test file, added alone
to an unmodified `bfe2ddd` copy: exit 1, 36 checks, 4 failed (reference 0.0
for both lobby events, Local Cup cap 600 s). After the fix: exit 0, 36
checks. With the Alpine measurement bound to another course hash, the round
starts on the 600 s floor and logs "local_exhibition on
course.alpine_switchback keeps the 600 s safety cap floor: ...
(stale-measurement)".

Compatibility. Saved profiles: unaffected; Career and Quick Race records do
not store event configs, and the schema change only widens one bound.
Replays: `reference_event_seconds` was already part of the EventConfig
dictionary, the RaceSimulation options and the RaceReplay keys, so no format
changed. RaceWorld's `max_ticks` for the longest cap is now
ceil((2,020.475 + 45) x 60) = 123,929 ticks (Alpine, five laps), inside
RaceSimulation's 1,000,000 limit.
`RaceReplay.MAX_DURATION_TICKS` is 45,000 (750 s), below every new three- and
five-lap cap (the longest Local Cup round allows (1,216.5 + 45) x 60 = 75,690
ticks). No script under `src/` or `scenes/` uses RaceReplay; it is used only
by the replay CLI and labs (6,000-tick races) and by a drift test that
records 150- and 330-tick replays, so no
production recording path can hit the bound. A lab that replays a
production-capped three- or five-lap race through it would need a larger
bound.

## Review round 1

Two independent reviews of the first draft (base `759ff26`): STEP (changes
required, five important findings) and GLM (no important findings).

| Finding | Source | Disposition |
| --- | --- | --- |
| Safety-cap helper and probe built their own EventConfig, so a production fix would not flip them | STEP 1 | Applied. The reference is derived only in `EventConfig`; the model (`production_safety_cap`), the probe and the CI test call `apply_reference_duration`, the menu path. The regression test drives the real menu scene. |
| Lap-data freshness computed but not enforced | STEP 2 | Applied. `duration_sources()` binds each source to the course catalog's verified SHA-256 and revision and lists the reason when stale; the CI test, the simulator and `check_report.py` (which hashes the course files itself) fail on any stale source. Mutations below confirm each path. |
| Evidence stale for current main | STEP 3, GLM 4 | Applied. Every table, figure and provenance entry here is regenerated on current data (`1b4fbf3` since round 3), including per-entry measurement sources. |
| "Every entrant is DNF'd" overreaches | STEP 4, GLM 3 | Applied. Reworded: reference-pace entrants were DNF'd; faster driving may finish. |
| Simulator passes after unexpected purchase refusals; CI test did not pin levels and cost | STEP 5 | Applied. Refusals are keyed `<category>:<code>`; any key other than `chassis:unrepresentable-effects` fails the run and the CI test, which pins 4 levels and 4,800 credits. |
| Headline should separate the latent schema blocker from the `preset-physics-pending` guard | STEP minor | Applied (fix 1 "Scope today"; the probe reports both gates). |
| Probe hard-coded the 96 bound | STEP minor | Applied. The probe reads `ProfileSchemaV2.MAX_SCHEDULE_REVISION_LENGTH`. |
| "Nothing runs `tests/*.gd`" | GLM 1 | Refuted. `tools/ci/ci.sh test` (and `all`) discovers every `*.gd` under `tests/` and `tools/smoke/` (`ci_discover_tests`) and runs each with its `ci-timeout`; the round 0 suites passed there, and this round's `ci.sh all` ran all four suites (run record). The `pending` `tests/` line in `contracts.list` is the content-contract inventory, not test discovery. |
| `check_report.py` result had no retained log | GLM 2 | Applied. Its output is kept with the run logs (`logs/check-report.log` in the job directory). |
| Stale `test-economy.log` | GLM 5 | Applied. The run record below lists one log per command from this run. |
| `payout()` falls back to -1 if asserts are stripped | GLM nit | Declined. The lab runs only on the editor binary, where the assert fires, and `check_report.py` recomputes every payout with the oracle, so a -1 cannot pass. |

## Review round 2

Two independent reviews of round 2 (base `85a65be`): STEP (pass, minor
findings only) and GLM (one important finding).

| Finding | Source | Disposition |
| --- | --- | --- |
| The reference derivation ignored the medal catalog's `engine_revision` while claiming `for_identity`'s rules | GLM 1 (important), STEP minor 5 | Applied. `TimeAttackMedalCatalog.ENGINE_REVISION` is a named constant used by `for_identity` and by `EventConfig`; the catalog and the running engine must both match it, else `engine-mismatch`. The test covers both cases and the 600 s floor; `duration_sources()` and `check_report.py` check the same axis (and the Arcade Rush entries' engine). The "same rules" comment now names exactly which rules are shared, and recommendation 6 names engine and handling changes. Mutations dropping either half of the check fail the test. |
| `check_report.py` did not verify the displayed expectation `mean` | STEP minor 1 | Applied; a report copy with one `mean` off by 1 fails. |
| 171 characters called the worst case | STEP minor 2 | Applied. Qualified in the schema comment, the test and fix 1 as headroom for the current revision format, not a maximum. |
| CI does not pass `--fixed-fps 60` | STEP minor 3 | Applied. The claim is removed; the test passes without the flag, as CI runs it. |
| One-lap "takes three" | STEP minor 4 | Applied; scoped to the reference distribution. |
| One-lap floor called larger than the design value | GLM minor 2 | Applied; it equals the design value. |
| Before-fix logs came from earlier test revisions | GLM minor 3 | Applied. The committed test files were added alone to an unmodified base copy (`85a65be`, and again `1b4fbf3` after the rebase) and observed failing (fixes 1 and 2, run record). |
| `apply_reference_duration` accepts a null config | GLM minor 4 | Declined: a harmless defensive path that returns `not-capped`. |

## Measured, derived, estimated and assumed

| Item | Kind | Source |
| --- | --- | --- |
| Payouts, prices, awards, standings, unlock order | Production rules, executed | `src/progression/*`, `src/data/upgrade_definition.gd`, `content/progression/cups.json` |
| Flying lap per course | Measured (scripted route-local stock Comet, kinematic backend, median of five) | `content/progression/time_attack_medals.json`: Alpine, Canyon, Emerald and Stormpeak entries name source `course-reshape-20261206` (course reshape 0.2.0 overlay), Metro names `metro-reshape-20261206` (Metro reshape 0.2.0 overlay on `85a65be`); Riviera inherits the catalog's `9415859` |
| Standing lap per course | Measured (same driver, standing start, four-sector sum) | `content/progression/arcade_rush_references.json` (catalog `dac6ba1`): the same four courses carry revision `roadstorm.rush.development.course-reshape-20261206`, Metro `roadstorm.rush.development.metro-reshape-20261206`, Riviera `roadstorm.rush.development.dac6ba1` |
| Course identity | Verified | `content/courses/catalog.json` `file_sha256`, checked against the files by `CourseCatalog.load_catalog` and again by `check_report.py`; all twelve duration sources name the current hash |
| Model race time | Derived: standing + (laps - 1) x flying, no traffic | both measurement files |
| Production reference event duration | Derived in `EventConfig`: laps x flying + 3.5 s standing-start allowance (measured standing cost 3.08-3.32 s) | medal catalog bound to the course hash |
| Human pace bands | Assumption: race time = model race time x 1.00 / 1.05 / 1.12 / 1.25, reusing the production medal factors as labels | `TimeAttackSession.MEDAL_FACTOR_HUNDREDTHS` |
| Per-event overhead | Estimate: 60 s (3 s countdown is a constant; loading, grid, results and the up-to-45 s classification wait are not measured) | RaceWorld options, GAME_DESIGN |
| Place distributions | Reference (uniform) plus assumptions: beginner P(p) proportional to p (mean 5.67), intermediate proportional to 9 - p (mean 3.33) | no playtest data exists |
| AI order within a race | Assumption: uniformly random each round | drives cup places, not payouts |
| AI race times by difficulty | Not measured | no full AI races were run |

The beginner and intermediate skews are the simplest monotone distributions
with every place reachable. They stand in for "difficulty" because rewards do
not depend on difficulty; difficulty changes only where the human finishes and
which finish window applies. Replace them with M8 playtest results.

No full AI race was run for pacing. The host was shared with timing-sensitive
workers, and the committed reference laps already give comparable per-course
durations. Credits per minute per difficulty therefore remain estimates, not
measurements. The two menu races in `test_event_safety_cap.gd` only start the
race and check its configuration.

## Payouts and expected finishes

### Payout per finish (RewardRules, solo Quick Race; Career equals the 3-lap row)

| Laps | Style | 1st | 2nd | 3rd | 4th | 5th-8th |
| ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| 1 | 0 | 400 | 367 | 333 | 300 | 267 |
| 1 | 50 | 417 | 383 | 350 | 317 | 283 |
| 1 | 100 | 433 | 400 | 367 | 333 | 300 |
| 3 | 0 | 1200 | 1100 | 1000 | 900 | 800 |
| 3 | 50 | 1250 | 1150 | 1050 | 950 | 850 |
| 3 | 100 | 1300 | 1200 | 1100 | 1000 | 900 |
| 5 | 0 | 2000 | 1833 | 1667 | 1500 | 1333 |
| 5 | 50 | 2083 | 1917 | 1750 | 1583 | 1417 |
| 5 | 100 | 2167 | 2000 | 1833 | 1667 | 1500 |

### Expected finishes to afford (exact expectation, three laps)

| Distribution | Style | Mean credits | First upgrade (800) | Purchasable car today (4,800) | Design full car (7,200) | Design full garage (86,400) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| uniform | 0 | 925.0 | 1 | 6 (5.19) | 8 (7.78) | 94 |
| uniform | 50 | 975.0 | 1 | 5 (4.92) | 8 (7.38) | 89 |
| uniform | 100 | 1025.0 | 1 | 5 (4.68) | 8 (7.02) | 85 |
| always_first | 0 | 1200.0 | 1 | 4 (4.00) | 6 (6.00) | 72 |
| always_first | 50 | 1250.0 | 1 | 4 (3.84) | 6 (5.76) | 70 |
| always_first | 100 | 1300.0 | 1 | 4 (3.69) | 6 (5.54) | 67 |
| always_last | 0 | 800.0 | 1 | 6 (6.00) | 9 (9.00) | 108 |
| always_last | 50 | 850.0 | 1 | 6 (5.65) | 9 (8.47) | 102 |
| always_last | 100 | 900.0 | 1 | 6 (5.33) | 8 (8.00) | 96 |
| beginner | 0 | 855.6 | 1 | 6 (5.61) | 9 (8.42) | 101 |
| beginner | 50 | 905.6 | 1 | 6 (5.30) | 8 (7.95) | 96 |
| beginner | 100 | 955.6 | 1 | 6 (5.02) | 8 (7.53) | 91 |
| intermediate | 0 | 994.4 | 1 | 5 (4.83) | 8 (7.24) | 87 |
| intermediate | 50 | 1044.4 | 1 | 5 (4.60) | 7 (6.89) | 83 |
| intermediate | 100 | 1094.4 | 1 | 5 (4.39) | 7 (6.58) | 79 |

### Lap-count scaling (uniform places, 50 style)

| Laps | Mean credits | Credits per lap | Finishes for first upgrade | Finishes for design full car |
| ---: | ---: | ---: | ---: | ---: |
| 1 | 324.88 | 324.88 | 3 | 23 |
| 3 | 975.00 | 325.00 | 1 | 8 |
| 5 | 1625.12 | 325.02 | 1 | 5 |

Largest per-lap advantage over three laps from the single rounding: one lap 0.333 credits/lap (place 1, style 2), five laps 0.067 credits/lap.

## Quick Race grind from a fresh profile

Seeded runs through `RaceProgress` and `GarageLoadout`; 50 runs per random
configuration. `focus` buys the cheapest next level on one favourite car;
`spread` buys every owned car's level 1 before any level 2. "Design full car"
is the first finish whose earned credits reach 7,200, because Chassis cannot be
bought; "purchasable" milestones use the actual purchases.

### Quick Race grind milestones (finishes; median, 10th-90th percentile over seeded runs)

| Distribution | Style | Laps | Policy | Runs | First upgrade | Purchasable car (4,800) | Design full car (credits >= 7,200) | Purchasable starters | Design three starters (21,600) |
| --- | ---: | ---: | --- | ---: | --- | --- | --- | --- | --- |
| uniform | 0 | 3 | focus | 50 | 1 (1-1) | 6 (5-6) | 8 (8-9) | n/a | 24 (23-25) |
| uniform | 0 | 3 | spread | 50 | 1 (1-1) | 14 (13-15) | 8 (8-9) | 16 (15-17) | 24 (23-25) |
| uniform | 50 | 1 | focus | 50 | 3 (3-3) | 15 (15-16) | 23 (22-23) | n/a | 67 (65-69) |
| uniform | 50 | 1 | spread | 50 | 3 (3-3) | 40 (39-41) | 23 (22-23) | 45 (44-46) | 67 (65-69) |
| uniform | 50 | 3 | focus | 50 | 1 (1-1) | 5 (5-6) | 8 (7-9) | n/a | 23 (22-23) |
| uniform | 50 | 3 | spread | 50 | 1 (1-1) | 14 (13-14) | 8 (7-9) | 15 (15-16) | 23 (22-23) |
| uniform | 50 | 5 | focus | 50 | 1 (1-1) | 4 (3-4) | 5 (5-6) | n/a | 14 (13-15) |
| uniform | 50 | 5 | spread | 50 | 1 (1-1) | 8 (8-9) | 5 (5-6) | 9 (9-10) | 14 (13-15) |
| uniform | 100 | 3 | focus | 50 | 1 (1-1) | 5 (5-6) | 7 (7-8) | n/a | 22 (21-22) |
| uniform | 100 | 3 | spread | 50 | 1 (1-1) | 13 (12-14) | 7 (7-8) | 14 (14-15) | 22 (21-22) |
| always_first | 0 | 3 | focus | 1 | 1 | 4 | 6 | n/a | 18 |
| always_first | 0 | 3 | spread | 1 | 1 | 11 | 6 | 12 | 18 |
| always_first | 50 | 3 | focus | 1 | 1 | 4 | 6 | n/a | 18 |
| always_first | 50 | 3 | spread | 1 | 1 | 11 | 6 | 12 | 18 |
| always_first | 100 | 3 | focus | 1 | 1 | 4 | 6 | n/a | 17 |
| always_first | 100 | 3 | spread | 1 | 1 | 10 | 6 | 12 | 17 |
| always_last | 0 | 3 | focus | 1 | 1 | 6 | 9 | n/a | 27 |
| always_last | 0 | 3 | spread | 1 | 1 | 16 | 9 | 18 | 27 |
| always_last | 50 | 3 | focus | 1 | 1 | 6 | 9 | n/a | 26 |
| always_last | 50 | 3 | spread | 1 | 1 | 16 | 9 | 17 | 26 |
| always_last | 100 | 3 | focus | 1 | 1 | 6 | 8 | n/a | 24 |
| always_last | 100 | 3 | spread | 1 | 1 | 15 | 8 | 16 | 24 |
| beginner | 0 | 3 | focus | 50 | 1 (1-1) | 6 (6-6) | 9 (8-9) | n/a | 26 (25-27) |
| beginner | 0 | 3 | spread | 50 | 1 (1-1) | 16 (15-16) | 9 (8-9) | 17 (17-18) | 26 (25-27) |
| beginner | 50 | 3 | focus | 50 | 1 (1-1) | 6 (5-6) | 9 (8-9) | n/a | 24 (24-25) |
| beginner | 50 | 3 | spread | 50 | 1 (1-1) | 15 (14-15) | 9 (8-9) | 16 (16-17) | 24 (24-25) |
| beginner | 100 | 3 | focus | 50 | 1 (1-1) | 6 (5-6) | 8 (8-8) | n/a | 23 (23-24) |
| beginner | 100 | 3 | spread | 50 | 1 (1-1) | 14 (13-14) | 8 (8-8) | 16 (15-16) | 23 (23-24) |
| intermediate | 0 | 3 | focus | 50 | 1 (1-1) | 5 (5-6) | 8 (7-8) | n/a | 22 (21-23) |
| intermediate | 0 | 3 | spread | 50 | 1 (1-1) | 13 (13-14) | 8 (7-8) | 15 (14-16) | 22 (21-23) |
| intermediate | 50 | 3 | focus | 50 | 1 (1-1) | 5 (5-6) | 7 (7-8) | n/a | 21 (20-22) |
| intermediate | 50 | 3 | spread | 50 | 1 (1-1) | 13 (12-14) | 7 (7-8) | 14 (14-15) | 21 (20-22) |
| intermediate | 100 | 3 | focus | 50 | 1 (1-1) | 5 (4-5) | 7 (7-8) | n/a | 20 (19-21) |
| intermediate | 100 | 3 | spread | 50 | 1 (1-1) | 12 (12-13) | 7 (7-8) | 14 (13-14) | 20 (19-21) |

## Durations and finish limits

### Reference race durations (derived from measured scripted Comet laps)

| Course | Course SHA-256 | Standing lap s | Flying lap s | 1 lap s | 3 laps s | 5 laps s | Sources current |
| --- | --- | ---: | ---: | ---: | ---: | ---: | --- |
| Riviera | `036f23bf8ba8` | 119.0 | 115.7 | 119.0 | 350.4 | 581.9 | yes |
| Emerald | `f7d3cb8b698b` | 107.1 | 103.8 | 107.1 | 314.7 | 522.3 | yes |
| Alpine | `70c1e6f43e99` | 137.1 | 134.0 | 137.1 | 405.1 | 673.1 | yes |
| Canyon | `2d70609d0eea` | 127.8 | 124.6 | 127.8 | 377.1 | 626.3 | yes |
| Metro | `c6d8de2f1661` | 123.1 | 119.8 | 123.1 | 362.7 | 602.3 | yes |
| Stormpeak | `a523f8c0054d` | 131.5 | 128.4 | 131.5 | 388.3 | 645.1 | yes |

Every duration source names the course file's current SHA-256 (first 12 hex
digits shown); a stale source fails the simulator, `check_report.py` and the CI
suite.

### Safety cap check (production reference and cap from EventConfig.apply_reference_duration)

Production reference = laps x flying lap + 3.5 s standing-start allowance; cap = max(600 s, 3 x production reference). Human race time = pace factor x the measured standing-start race. `DNF` would mean that pace cannot finish before the cap.

| Course | Laps | Measured race s | Production reference s | Cap s | reference x1.00 | gold x1.05 | silver x1.12 | bronze x1.25 |
| --- | ---: | ---: | ---: | ---: | --- | --- | --- | --- |
| Riviera | 1 | 119 | 119.2 | 600 | 119 | 125 | 133 | 149 |
| Riviera | 3 | 350 | 350.7 | 1052 | 350 | 368 | 392 | 438 |
| Riviera | 5 | 582 | 582.1 | 1746 | 582 | 611 | 652 | 727 |
| Emerald | 1 | 107 | 107.3 | 600 | 107 | 112 | 120 | 134 |
| Emerald | 3 | 315 | 314.9 | 945 | 315 | 330 | 352 | 393 |
| Emerald | 5 | 522 | 522.4 | 1567 | 522 | 548 | 585 | 653 |
| Alpine | 1 | 137 | 137.5 | 600 | 137 | 144 | 154 | 171 |
| Alpine | 3 | 405 | 405.5 | 1216 | 405 | 425 | 454 | 506 |
| Alpine | 5 | 673 | 673.5 | 2020 | 673 | 707 | 754 | 841 |
| Canyon | 1 | 128 | 128.1 | 600 | 128 | 134 | 143 | 160 |
| Canyon | 3 | 377 | 377.4 | 1132 | 377 | 396 | 422 | 471 |
| Canyon | 5 | 626 | 626.7 | 1880 | 626 | 658 | 702 | 783 |
| Metro | 1 | 123 | 123.3 | 600 | 123 | 129 | 138 | 154 |
| Metro | 3 | 363 | 362.9 | 1089 | 363 | 381 | 406 | 453 |
| Metro | 5 | 602 | 602.5 | 1807 | 602 | 632 | 675 | 753 |
| Stormpeak | 1 | 131 | 131.9 | 600 | 131 | 138 | 147 | 164 |
| Stormpeak | 3 | 388 | 388.7 | 1166 | 388 | 408 | 435 | 485 |
| Stormpeak | 5 | 645 | 645.5 | 1936 | 645 | 677 | 723 | 806 |

Before the fix the cap was 600 s for every row. Reference-pace entrants in the
five-lap Alpine, Canyon, Metro and Stormpeak races were cut off, and so was
every slower band on five-lap Riviera and bronze pace on five-lap Emerald.

### Standard Finish window (45 s after the first finisher) as a share of a reference-pace winner's race

| Course | 1 lap | 3 laps | 5 laps |
| --- | ---: | ---: | ---: |
| Riviera | 37.8% | 12.8% | 7.7% |
| Emerald | 42.0% | 14.3% | 8.6% |
| Alpine | 32.8% | 11.1% | 6.7% |
| Canyon | 35.2% | 11.9% | 7.2% |
| Metro | 36.6% | 12.4% | 7.5% |
| Stormpeak | 34.2% | 11.6% | 7.0% |

Standard Finish ends the race 45 s after the first finisher. Quick Race uses it
at every difficulty; solo Career uses it at Racer and Expert, while Rookie
Career waits for humans (300 s). The window is a fixed time, so the tolerated
gap shrinks with laps: about 11-14% of a reference-pace winner's three-lap race
but 33-42% of a one-lap race. A slow player can therefore be classified DNF in
three- and five-lap Quick Races yet still finish one-lap races. The size of
this effect depends on AI pace by difficulty, which is not measured here.

## Credits per minute

### Estimated credits per minute (uniform places, 50 style; 60 s overhead per event)

| Course | Laps | reference | gold | silver | bronze | Racing only, silver |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| Riviera | 1 | 109 | 105 | 101 | 93 | 146 |
| Riviera | 3 | 143 | 137 | 129 | 117 | 149 |
| Riviera | 5 | 152 | 145 | 137 | 124 | 150 |
| Emerald | 1 | 117 | 113 | 108 | 101 | 162 |
| Emerald | 3 | 156 | 150 | 142 | 129 | 166 |
| Emerald | 5 | 167 | 160 | 151 | 137 | 167 |
| Alpine | 1 | 99 | 96 | 91 | 84 | 127 |
| Alpine | 3 | 126 | 121 | 114 | 103 | 129 |
| Alpine | 5 | 133 | 127 | 120 | 108 | 129 |
| Canyon | 1 | 104 | 100 | 96 | 89 | 136 |
| Canyon | 3 | 134 | 128 | 121 | 110 | 139 |
| Canyon | 5 | 142 | 136 | 128 | 116 | 139 |
| Metro | 1 | 106 | 103 | 99 | 91 | 141 |
| Metro | 3 | 138 | 133 | 125 | 114 | 144 |
| Metro | 5 | 147 | 141 | 133 | 120 | 145 |
| Stormpeak | 1 | 102 | 98 | 94 | 87 | 132 |
| Stormpeak | 3 | 130 | 125 | 118 | 107 | 135 |
| Stormpeak | 5 | 138 | 132 | 125 | 113 | 135 |

### Estimated credits per minute by place distribution (three laps, silver pace, 50 style, with overhead)

| Course | Beginner | Uniform | Intermediate |
| --- | ---: | ---: | ---: |
| Riviera | 120 | 129 | 138 |
| Emerald | 132 | 142 | 152 |
| Alpine | 106 | 114 | 122 |
| Canyon | 113 | 121 | 130 |
| Metro | 117 | 125 | 134 |
| Stormpeak | 110 | 118 | 127 |

## Career pacing

The walk starts from a fresh profile, races each cup once as it opens, then
retries in catalog order every cup whose award cars are not all owned. Each
event goes through `CareerCup.start/complete`, Storm Tour included, and
`CareerLaunch.bind` is consulted before every round. Skyline and Storm Tour
are raced through `CareerCup` although `CareerLaunch` cannot launch them today
(`preset-physics-pending`); the "Launch blocked" column records that. The
model's rules-level fallback for a cup `CareerCup.start` refuses is unused in
every run ("Rules-level cups: none"). Cup places depend on the uniformly random
AI order assumption.

### Per-attempt cup odds (CupStandings; AI in a uniformly random order each round)

| Distribution | Two-round regional cup podium | Regional victory | Six-round Storm Tour podium | Storm Tour victory |
| --- | ---: | ---: | ---: | ---: |
| always_first | 100.0% | 100.0% | 100.0% | 100.0% |
| always_last | 0.0% | 0.0% | 0.0% | 0.0% |
| beginner | 12.8% | 2.0% | 4.1% | 0.5% |
| intermediate | 65.8% | 29.8% | 80.8% | 48.6% |
| uniform | 37.2% | 11.8% | 40.4% | 13.5% |

### Career from a fresh profile (style 50, focus policy; events, then estimated minutes at silver pace)

| Distribution | Runs | Collections completed | First cup | Trailbox | Longshot | Meridian | Rook | Sandhammer | Prism | Vortex | Arrowhead | Thunderbrick | Full collection |
| --- | ---: | ---: | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| uniform | 100 | 100 | 2 (2-2) | 2 (2-2) | 14 (2-20) | 4 (4-4) | 16 (4-24) | 6 (6-6) | 18 (6-30) | 12 (12-12) | 26 (12-54) | 46 (12-132) | 46 (20-132) |
| always_first | 1 | 1 | 2 | 2 | 2 | 4 | 4 | 6 | 6 | 12 | 12 | 12 | 12 |
| always_last | 1 | 0 | 2 | 2 | not reached (1/1) | 4 | not reached (1/1) | 6 | not reached (1/1) | 12 | not reached (1/1) | not reached (1/1) | not reached (1/1) |
| beginner | 100 | 25 | 2 (2-2) | 2 (2-2) | 22 (2-48) | 4 (4-4) | 36 (14-76) | 6 (6-6) | 54 (6-98) | 12 (12-12) | 138 (58-270), 13/100 not reached | 186 (86-346), 75/100 not reached | 186 (86-346), 75/100 not reached |
| intermediate | 100 | 100 | 2 (2-2) | 2 (2-2) | 2 (2-16) | 4 (4-4) | 4 (4-18) | 6 (6-6) | 6 (6-18) | 12 (12-12) | 12 (12-20) | 18 (12-36) | 18 (14-36) |

| Distribution | First cup min | First upgrade min | Purchasable favourite min | Full collection min (reference / silver / bronze) |
| --- | --- | --- | --- | --- |
| uniform | 14.4 (14.4-14.4) | 7.5 (7.5-7.5) | 38.8 (38.8-47.0) | 323 (142-939) / 356 (156-1036) / 392 (172-1141) |
| always_first | 14.4 | 7.5 | 31.0 | 85 / 94 / 104 |
| always_last | 14.4 | 7.5 | 47.0 | not reached (1/1) / not reached (1/1) / not reached (1/1) |
| beginner | 14.4 (14.4-14.4) | 7.5 (7.5-7.5) | 47.0 (38.8-47.0) | 1308 (613-2465), 75/100 not reached / 1443 (677-2719), 75/100 not reached / 1589 (745-2995), 75/100 not reached |
| intermediate | 14.4 (14.4-14.4) | 7.5 (7.5-7.5) | 38.8 (38.8-47.0) | 130 (98-252) / 143 (108-278) / 158 (119-307) |

Compared with the round 0 draft, the `spread` purchase marks are later (for
uniform places, a median 39 events instead of 33 to finish the favourite's
purchasable levels): Storm Tour's award cars are now real garage cars, so
`spread` also buys their level 1 upgrades. Places, cup results and unlock
events are unchanged for the same seeds.

### Career playable in this build (cups CareerLaunch can launch; focus policy, 50 style)

| Distribution | Runs | Excluded cups | Cars reachable | Completed | Events | Minutes (reference / silver / bronze) |
| --- | ---: | --- | ---: | ---: | --- | --- |
| uniform | 100 | cup.skyline: preset-physics-pending | 7 | 100 | 10 (4-18) | 67 (28-122) / 74 (31-134) / 82 (34-148) |
| always_first | 1 | cup.skyline: preset-physics-pending | 7 | 1 | 4 | 28 / 31 / 34 |
| always_last | 1 | cup.skyline: preset-physics-pending | 5 | 0 | not reached (1/1) | not reached (1/1) / not reached (1/1) / not reached (1/1) |
| beginner | 100 | cup.skyline: preset-physics-pending | 7 | 100 | 28 (10-72) | 205 (67-515) / 226 (74-567) / 249 (82-624) |
| intermediate | 100 | cup.skyline: preset-physics-pending | 7 | 100 | 6 (4-10) | 41 (28-73) / 45 (31-81) / 50 (34-89) |

| Distribution | Policy | Runs | First upgrade (events) | Purchasable favourite (events) | Launch blocked | Rules-level cups |
| --- | --- | ---: | --- | --- | --- | --- |
| uniform | focus | 100 | 1 (1-1) | 5 (5-6) | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| uniform | spread | 20 | 1 (1-1) | 39 (37-40), 5/20 not reached | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| always_first | focus | 1 | 1 | 4 | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| always_first | spread | 1 | 1 | not reached (1/1) | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| always_last | focus | 1 | 1 | 6 | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| always_last | spread | 1 | 1 | 31 | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| beginner | focus | 100 | 1 (1-1) | 6 (5-6) | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| beginner | spread | 20 | 1 (1-1) | 32 (29-41) | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| intermediate | focus | 100 | 1 (1-1) | 5 (5-6) | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |
| intermediate | spread | 20 | 1 (1-1) | 40 (40-40), 19/20 not reached | cup.skyline: preset-physics-pending, cup.storm_tour: preset-physics-pending | none |

## Interruption coverage

Existing coverage before this work:

- CI: `tests/save/test_pending_result.gd` (failed publication after Quick Race,
  Career and Arcade Rush results keeps one pending result; Retry Save
  acknowledges it once; another writer forces a hold),
  `tests/save/test_pending_quit_guard.gd`, `tests/save/test_profile_slot_guard.gd`
  and `tests/presentation/test_pending_result_reconcile.gd`.
- Manual labs, not run by `ci.sh`: `tools/career_cup_lab` (duplicate and
  conflicting completions, stale tokens, rebind after Quick Race, replays),
  `tools/career_race_lab` (real menu flow, DNF pending, fresh-session resume),
  `tools/save_lab`, `tools/save_recovery_lab` and
  `tools/pending_result_reconcile_lab`.

Added to CI, `tests/progression/test_reward_interruption.gd`, with real
ProfileSession files and a new session for every relaunch:

- quit after an acknowledged Career result and before the next grid: the
  wallet holds the round once, receipts hold its event, the cup resumes with
  one round and `CareerLaunch.bind` offers the second grid;
- replaying that result after reopening pays nothing, a conflicting result is
  refused, and `RaceProgress` reports it as already applied;
- quit after a result was computed but before publication: credits, cup and
  garage are unchanged, the same pending event is offered again, the replay
  pays once, and the interrupted writer's stale candidate is refused as
  `stale_writer`;
- quit after the final round: both rounds are paid once, the awarded cars
  match the stored cup place, a replay of the final round pays and awards
  nothing, Highlands opens and its first grid binds;
- a three-lap Quick Race between Career rounds pays once across a reopen, the
  stale cup token cannot pay, and the next grid rebinds through the menu's
  publish-then-bind path without changing credits or points;
- a human DNF pays nothing and leaves the round pending.

Power-loss durability, write failures during publication (covered by
`test_pending_result.gd`) and non-macOS file replacement are outside this
suite.


## Deviations from GAME_DESIGN targets

| Target | Result | Status |
| --- | --- | --- |
| Three-lap finish buys the first upgrade | Lowest payout 800 = price | Met |
| About eight ordinary finishes for a full favourite car | 7.38 expected, 8 by sequence; 6-9 across all modelled cases | Met at design prices; 4,800 purchasable today |
| Short and long Quick Races scale with laps | Exact scaling, single rounding; one lap pays 18-25% less per minute | Met; five laps now finish within the cap on every course |
| GO-based safety cap max(600 s, 3 x reference) | Applied to Quick Race, Career, local exhibition and Local Cup from the measured references | Met for every circuit event |
| First cup in roughly ten minutes | Estimated 13.1-15.9 minutes including overhead, 11.1-13.9 racing only | Over by about 30-60% |
| Complete collection within a few hours | 1.6 h (always first), 2.4 h median (intermediate), 5.9 h median and 17 h p90 (uniform); beginner skew rarely finishes | Met only for improving players; Thunderbrick dominates |
| Unlock graph reaches twelve cars without credits | Yes; every cup, Storm Tour included, starts through CareerCup | Met by rules; Skyline and Storm Tour still wait for AI preset physics in the menu |
| Poor results still progress | Eighth everywhere earns all four completion cars and the base | Met |

## Recommendations for the owner (no constants changed)

1. Done in the follow-up change: RaceWorld routes local exhibition and Local
   Cup through `EventConfig.apply_reference_duration` once the local course
   and laps are set, so every circuit event uses the design cap.
2. First-cup pacing: the overrun comes from lap length (104-134 s reference
   laps), not from credits. Options for the owner: shorter Coastal events,
   fewer laps for the opening cup, or accepting about 13-16 minutes.
3. Collection pacing: a Storm Tour victory is the bottleneck (13.5% per
   attempt at uniform places, 0.5% for the beginner skew, about 47 minutes per
   attempt at silver pace). Rookie AI tuning and real human data will decide
   whether this is a problem; consider whether Thunderbrick should require
   victory on Rookie.
4. Quick Race Standard Finish: a fixed 45 s window penalises slower players
   more in longer races. Measure Rookie AI pace and consider Wait for Humans
   for Rookie Quick Race, matching Rookie Career.
5. Replace the beginner and intermediate assumptions with M8 playtest place
   data and rerun the lab; report measured credits per minute per course and
   difficulty then.
6. Re-measure the Time Attack medians whenever a course file or the pinned
   engine changes: the safety cap now depends on them, and a stale entry or
   another engine falls back to the 600 s floor in play (with a warning)
   while CI fails. A handling change is not detected by the cap derivation
   (only Time Attack's car identity check refuses it), so re-measure after
   stock Comet handling changes too.

## Reproduce

From an imported private snapshot (`--path <snapshot>`; use private
TMPDIR/XDG paths and a unique `config/name`):

```sh
godot --headless --path <snapshot> --script res://tools/economy_pacing_lab/run_economy_sim.gd \
  -- --output=<abs>/economy-sim.json --seeds=100 --quick-seeds=50
python3 -I <snapshot>/tools/economy_pacing_lab/check_report.py <abs>/economy-sim.json --tables <abs>/tables.md
godot --headless --path <snapshot> --script res://tests/progression/test_economy_pacing.gd
godot --headless --path <snapshot> --script res://tests/progression/test_reward_interruption.gd
godot --headless --path <snapshot> --script res://tests/save/test_profile_schedule_revision.gd
godot --headless --path <snapshot> --script res://tests/progression/test_event_safety_cap.gd
godot --headless --path <snapshot> --script res://tools/economy_pacing_lab/storm_tour_start_probe.gd
godot --headless --path <snapshot> --script res://tools/economy_pacing_lab/safety_cap_probe.gd
```

Godot exits 0 on script errors, so treat any `SCRIPT ERROR`, `Parse Error` or
`ERROR:` log line as a failure. All four tests accept `--intentional-failure`.

## Run record

Round 3 was rebased from `85a65be` to `1b4fbf3` (Metro Sunset reshape: new
course hash, revision 0.2.0, medal median 119,790,632 us, new Arcade Rush
references); no changed file overlaps that diff. All runs below used a private
plain archive of `1b4fbf3` with this change, a unique `config/name`, private
TMPDIR/XDG paths (HOME untouched) and one Godot process at a time on Apple
Silicon macOS. No log contained `SCRIPT ERROR`, `Parse Error` or `ERROR:`
lines.

| Command | Exit | Checks |
| --- | ---: | --- |
| `run_economy_sim.gd --seeds=100 --quick-seeds=50` | 0 | 3,682 passed, 0 failed (487 s) |
| `check_report.py` on that report | 0 | 554 oracle, freshness, engine, mean and cap cross-checks passed |
| `tests/progression/test_economy_pacing.gd` | 0 | 113 passed (floor 113) |
| `tests/progression/test_reward_interruption.gd` | 0 | 47 passed (floor 45) |
| `tests/save/test_profile_schedule_revision.gd`, committed file added alone to unmodified `1b4fbf3` | 1 | 13 checks, 7 failed (Storm Tour `invalid_schema`) |
| same with the fix | 0 | 22 passed (floor 22) |
| `tests/progression/test_event_safety_cap.gd`, committed file added alone to unmodified `1b4fbf3` | 1 | 13 checks, 5 failed (no API; menu events at reference 0.0, cap 600 s) |
| same with the fix | 0 | 68 passed (floor 68) |
| each of the four tests with `--intentional-failure` | 1 | 1 deliberate failure |
| `storm_tour_start_probe.gd` | 0 | start `cup-started`; launch guard `preset-physics-pending`; bound 192 |
| `safety_cap_probe.gd` | 0 | every course and lap count has a current production reference and fits its cap |
| `tools/time_attack_race_lab/validate_time_attack_medals.gd` (`for_identity` now uses the named engine constant) | 0 | no failures |
| `tools/quick_race_lab/quick_race_lab.gd` | 0 | 48 passed |
| `tools/career_race_lab/validate_career_race.gd` (menu Career flow) | 0 | 74 passed |
| `tools/career_cup_lab/validate_career_cup.gd` (its own lab project over `src/` and `content/`) | 0 | 158 passed |
| `tools/race_start_lab/validate_race_start_lab.gd` | 0 | 427 passed (on `85a65be` one Metro finish-tick check failed identically with and without this change; the Metro reshape removed it) |
| `tools/race_start_lab/failure_probe.gd` | 3 | expected: all 3 probe checks fail |
| `tools/ci/ci.sh all` (`--out` outside the snapshot) | 0 | import, validate and 17 discovered checks passed (including all four suites and `tests/save/`), plus both exit-code proofs (394 s) |

The lab scripts were run directly with the same engine flags as their
`run_validation.sh` wrappers, because the wrappers set HOME or archive a git
checkout. Without a fresh HOME the career race lab shares Godot's user data
directory between runs and needs it free of a saved profile (an earlier rerun
in the same directory failed 4 of 9 checks, "a fresh menu offers the Coastal
Cup", until the previous run's profile was moved aside). The local exhibition
lab was not run: the lobby is unchanged.

Mutations, each applied to one file of the snapshot (or a report copy) and
restored byte-for-byte (verified), all on `1b4fbf3`:

| Mutation | Result |
| --- | --- |
| Schedule-revision bound back to 96 | schedule test exit 1 (Storm Tour `invalid_schema`); economy test exit 1 |
| Quick Race builder without `_apply_reference_duration` | safety-cap test exit 1 (reference 0.0, cap 600 s) |
| Career builder without `_apply_reference_duration` | safety-cap test exit 1 |
| Alpine Time Attack median bound to another course hash | economy test, safety-cap test, `safety_cap_probe.gd`, a one-seed simulator run and `check_report.py` each exit 1 |
| Stormpeak Arcade Rush standing lap bound to another course hash | economy test and `check_report.py` exit 1 |
| GarageLoadout refuses Tires level 2 | economy test exit 1 (3 levels for 3,200; unexpected `tires:` refusal); one-seed simulator exit 1 |
| `EventConfig` accepts a measurement for another course hash | safety-cap test exit 1 |
| `EventConfig` engine check removed | safety-cap test exit 1 (3 failed: both engine cases and the floor) |
| only the catalog half of the engine check removed | safety-cap test exit 1 (2 failed) |
| only the running-engine half removed | safety-cap test exit 1 (1 failed) |
| medal catalog `engine_revision` set to `4.7.1-stable (official)` | safety-cap test (42 failed), economy test (20 failed), `safety_cap_probe.gd` (five-lap Alpine, Canyon, Metro and Stormpeak back to impossible) and `check_report.py` each exit 1 |
| one expectation `mean` off by 1 in a report copy | `check_report.py` exit 1 |

Round 0 mutations (payout, price, podium, award and interruption-rule
mutations against `test_economy_pacing.gd` and `test_reward_interruption.gd`)
are unaffected by later rounds and were not repeated.

## Integration and reviews

Round 3 (`fix-r3.diff`, base `1b4fbf3`) was applied unchanged to main
`ea6647a` (release packaging, engine audio and a `.gitattributes` line on top
of the base, none touching these files). On that tree the canonical
`tools/ci/ci.sh all` passed (import, validate, 18 checks including all four
economy suites, and both exit-code proofs). Godot-generated `.uid` files for
the new scripts come from that run's import.

Reviews: round 1 by StepFun Step 5 (five important findings) and GLM 5.3
Flash (none important; its claim that nothing runs `tests/*.gd` was refuted);
round 2 by both (StepFun: pass with minors; GLM: one important, the missing
engine-revision binding); round 3 by GLM, which found every round-2 finding
fixed, `TimeAttackMedalCatalog.for_identity` unchanged by the constant
refactor, the regenerated Metro figures consistent with the committed content,
and no new important problem. Declined: GLM's round-2 minor 4 (a null config
reports `not-capped` instead of refusing; a defensive path with no caller).
Reports: `review/implementation/economy-pacing-*-20261206.md`.

Recommendation 1 (local exhibition and Local Cup) is done in a follow-up
change on `bfe2ddd`; see "Local exhibition and Local Cup" under fix 2 and the
follow-up run record below.

## Follow-up run record: local exhibition and Local Cup

Private plain archive of `bfe2ddd` with the follow-up change, a fresh
`config/name` (fresh Godot user data), private TMPDIR/XDG paths (HOME
untouched) and one Godot process at a time on Apple Silicon macOS. No log
contained `SCRIPT ERROR`, `Parse Error`, `ERROR:` or leak lines. The local
lab scripts ran directly with their wrappers' engine flags (`--headless
--fixed-fps 60`).

| Command | Exit | Checks |
| --- | ---: | --- |
| `tests/presentation/test_local_event_safety_cap.gd`, committed file added alone to unmodified `bfe2ddd` | 1 | 36 checks, 4 failed (reference 0.0 for both lobby events, Local Cup cap 600 s) |
| same with the fix | 0 | 36 passed (floor 36) |
| same with `--intentional-failure` | 1 | 1 deliberate failure |
| same with the Alpine measurement bound to another course hash | 1 | 2 failed (reference 0.0, cap 600 s); the run logs the floor warning (`stale-measurement`) |
| same with the RaceWorld call removed | 1 | 4 failed, as on the base |
| `tools/local_exhibition_lab/validate_local_exhibition.gd` | 0 | 155 passed |
| `tools/local_cup_lab/validate_local_cup.gd` | 0 | 914 passed |
| `tools/local_cup_lab/validate_local_cup_rounds.gd` (two real three-lap Coastal rounds driven to the finish) | 0 | 49 passed |
| `tools/local_cup_lab/validate_local_cup_deferred_host.gd` | 0 | 35 passed |
| `tools/local_cup_lab/validate_local_cup_garage.gd` | 0 | 159 passed |
| `tools/local_cup_lab/validate_local_cup_garage_live.gd` | 0 | 93 passed |
| `tools/local_cup_lab/validate_local_cup_withdrawal.gd` | 0 | 34 passed |
| `tools/career_cup_lab/validate_career_cup.gd` (its own lab project over `src/` and `content/`) | 0 | 158 passed |
| `tools/ci/ci.sh all` (`--out` outside the snapshot) | 0 | import, validate and 19 discovered checks passed, plus both exit-code proofs (477 s) |

Coordinator integration check: a fresh `git archive bfe2ddd` with the diff
applied and its own `config/name`. The new test passed 36/36, and with
`--intentional-failure` it exited 1 (37 checks, 1 failed). Every lab in the
table above reproduced its count. `ci.sh all` passed with 19 test checks.
Run standalone with `--fixed-fps 60`, the new test reports 7 audio stream
and playback objects leaked at exit, in two of two runs. Run the way
`ci.sh` runs it (no `--fixed-fps`), it exits clean. This is audio teardown
timing at quit, not the change under test.

Reviews: StepFun (`review/implementation/economy-local-cap-step-20261206.md`)
and GLM (`review/implementation/economy-local-cap-glm-20261206.md`) found no
important issues. Applied: the five-lap `max_ticks` figure (123,929, not
123,900) and the drift test's replay lengths in the compatibility note.
Declined: a player-facing notice when a lobby race falls back to the 600 s
floor (GLM). The fallback logs the same warning the menu path logs, and the
design rule is to refuse a stale reference rather than guess one. Noted, no
change: lobby exhibitions use the EventConfig default of one lap, so a
future lap selector must set laps before the cap is derived. The call site
reads `_active_event.laps`, so it already would. The test-only leak above
was StepFun's other minor finding.
