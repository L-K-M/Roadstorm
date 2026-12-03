# Cup rules lab (M6.2, J21)

This lab checks three files against `docs/GAME_DESIGN.md`:

- `src/progression/cup_catalog.gd` (cups, schedules, the Career unlock graph,
  car awards, Career AI presets and roster family counts);
- `src/progression/cup_standings.gd` (points, tie-breaks, shared places and
  solo Career outcomes);
- `content/progression/cups.json`.

```sh
python3 tools/cup_rules_lab/run_validation.py \
  [--timeout 120] [--stage-root DIR] [--lock FILE] [--summary-out FILE] [--keep-scratch]
```

## What the runner does

The runner builds a disposable private Godot stage. It holds:

- the three progression scripts;
- the read-only dependencies `src/data/car_catalog.gd` and
  `src/course/course_catalog.gd`;
- `cups.json`;
- the lab scripts.

The engine runs with a private HOME, TMPDIR and XDG directories, and GDScript
warnings are raised to errors.

The runner then works through these steps:

1. Python (`cup_oracle.py`) checks that the committed catalog equals the
   GAME_DESIGN table exactly.
2. The oracle generates 41 broken catalogs, each paired with the refusal code
   the loader must report. It also generates 300 seeded standings cases (seed
   20261203) with expected rows. Those expected rows come from a
   single-sort-key restatement of the tie-break rules, independent of the
   pairwise GDScript comparison.
3. The runner checks the pinned engine, runs an import, then runs
   `validate_cup_rules.gd`.
4. It runs `failure_probe.gd`, which claims a final-race-only win awards
   Thunderbrick. It must exit 3 with `CHECKS_FAILED=1`.
5. It runs eight source mutants. Each must be caught by a failing check, not
   by a parse error:
   - tie-break scanned earliest-first;
   - DNF sentinel set to 0;
   - wins ignored;
   - podium extended to 4th;
   - Thunderbrick awarded on a podium;
   - non-idempotent awards;
   - an open schema that accepts extra keys;
   - Career gates ignored.

Exit codes: 0 means pass, 1 means a check failed, 2 means a setup or usage
error.

## Cases covered

- **Catalog:** cup order, schedules, three-lap events, awards for exactly 9
  reward cars, starters, Career AI presets (Coastal 0/0/0, Highlands 1/0/0,
  Skyline 1/1/1, Storm Tour 2/1/1), deterministic loading and deep-copy
  lookups.
- **Availability:** only Coastal is open at first. Each completion opens the
  next cup, and Storm Tour needs all three regional cups. Completed cups stay
  open for retry. Every Local Cup schedule is available immediately.
- **Graph walks with zero credits:**
  - Victory everywhere reaches all 12 cars.
  - 8th place everywhere still completes every cup and unlocks 7 cars.
    Retrying those cups with victories reaches 12.
  - A podium everywhere gives 11 cars, without Thunderbrick.
- **Awards:** all thresholds are awarded together, in idempotent re-application.
  A later podium grants only the missing car. A worse result never removes or
  re-grants a car. Malformed collections are refused.
- **Standings:**
  - points 10/8/6/5/4/3/2/1, with DNF earning 0;
  - tied points broken by wins before the final event;
  - then the final event;
  - then earlier events, from latest to earliest;
  - DNF uses sentinel place 9 and ranks behind every valid finish;
  - identical results share a cup place, and participant ID orders the
    screen only;
  - a shared third place counts as a podium;
  - roster order never changes the result;
  - malformed rosters and events are refused.
- **Thunderbrick and Career:**
  - winning only the final race while finishing 2nd in the standings gives
    no Thunderbrick;
  - a standings victory without the final race win gives Thunderbrick;
  - a points tie won on race wins gives victory;
  - a points-and-wins tie lost on the final event gives 2nd place;
  - incomplete or extra events, a human DNF (the event stays pending), an
    unknown human or an unknown cup are refused;
  - AI DNFs do not block completion.

## Limits

These are pure rule checks. They cover no profile persistence or cup resume
(J28/J45), no grid seeding or rotation, no AI personality or name
assignment, no Local Cup Stock/Garage snapshot and no UI. The lab is not
wired into `tools/ci/ci.sh` test discovery.
