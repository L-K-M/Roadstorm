# Independent review: economy round 2

Scope: `work/agents/economy-fix/fix.diff` (base `85a65be`) and patched tree
`work/agents/economy-integrate/source/`. Paths below are relative to that tree.
The coordinator's `project.godot` isolation change is excluded. The 13 changed
files in `economy-fix/source/` match the patched tree byte-for-byte.

Read-only verification performed:

- `python3 -I -B tools/economy_pacing_lab/check_report.py` on the retained full
  report: 509 checks passed, 0 failed.
- Recomputed all course-file SHA-256 values and medal/Rush bindings: all six
  current. Recomputed schedule lengths: Coastal 74, Highlands 81, Skyline 78,
  Storm Tour 165; the tested 171-character case also fits 192.
- Recomputed all 18 production caps. One-lap caps remain 600 s; three/five-lap
  caps match the evidence. No cap is lower than the old 600 s floor.
- Compared the generated tables with the evidence document: every nonempty
  table line is present. Current expectation `mean` fields match their exact
  numerator/denominator values.
- No Godot, build, export, network, agent, HOME change, or source modification.

## Important findings

None remain.
## Production fixes

### A. Schedule revision

`src/save/profile_schema_v2.gd:33,412` widens only the schedule-revision bound
from 96 to 192; type, nonempty, control-character, checksum, and all other schema
checks are unchanged. Old valid saves therefore remain valid. The regression
test exercises real cups, old 96-character saves, exact bound/bound+1 behavior,
Storm Tour save/reopen/resume/completion, and all twelve awards
(`tests/save/test_profile_schedule_revision.gd:71-150`). The retained base run
fails Storm Tour with `invalid_schema`; the fixed run passes 22 checks.

### B. Safety cap

The derivation is `laps * flying_lap_median_us / 1e6 + 3.5`
(`src/modes/event_config.gd:99-113`). It requires the medal entry's course hash
and revision to match the verified course entry, validates catalog/source and
median shape/range, and returns explicit refusal codes otherwise
(`src/modes/event_config.gd:85-116`). Missing/malformed medal data and stale
measurements set the reference to zero, preserving the 600 s floor
(`src/modes/event_config.gd:122-127`). One-lap references are below 200 s, so
their cap remains 600 s.

The consumer chain is correct: menu Quick Race/Career call the helper
(`src/boot/main_menu.gd:759,1119`), RaceWorld passes both reference and cap
(`src/presentation/race_world.gd:531-539`), RaceSimulation forwards them
(`src/race/race_simulation.gd:233-242`), and RaceState applies the explicit cap
(`src/race/race_state.gd:1853-1870`). Because the formula is
`max(600, 3 * reference)`, this change cannot introduce an earlier cutoff than
the old flat 600 s for these paths. The calculation is deterministic.

The real-menu regression covers five-lap Stormpeak Quick Race and Career round
one through RaceState's `safety_cap_tick`, plus stale/unknown references
(`tests/progression/test_event_safety_cap.gd:85-187`). Local exhibition/Local
Cup remaining at 600 s is disclosed accurately, including the slow-player
consequence and the required RaceWorld follow-up
(`docs/evidence/economy-pacing-20261206.md:160-170`).

### C. Lab and evidence

The known-defect allowance flags are absent. `check_report.py` independently
recomputes payout rows with the Fraction oracle (`:77-86`), expectations and
finish counts (`:89-104`), per-lap rounding (`:107-114`), and content durations
and caps (`:124-192`). The evidence labels place distributions, pace bands,
overhead, AI order, and AI times as assumptions/estimates rather than playtest
data (`docs/evidence/economy-pacing-20261206.md:201-226`).

## Round-1 important findings

| Finding | Status | Evidence |
| --- | --- | --- |
| STEP 1: helper/probe bypassed production config path | FIXED | `economy_model.gd:652-659` calls production `EventConfig.apply_reference_duration`; the regression drives the real menu (`test_event_safety_cap.gd:136-187`); menu-call mutations fail. |
| STEP 2: freshness computed but not enforced | FIXED | `economy_model.gd:590-625` records and rejects stale hash/revision data; CI (`test_economy_pacing.gd:183-202`), simulator (`run_economy_sim.gd:166-188`), probe (`safety_cap_probe.gd:22-43`), and Python checker (`check_report.py:124-192`) enforce it. |
| STEP 3: evidence stale for current data | FIXED | Durations, caps, provenance, and tables are regenerated for `85a65be`; independent hashes and all embedded table lines match the retained report. |
| STEP 4: "every entrant DNF'd" overreach | FIXED | `docs/evidence/economy-pacing-20261206.md:117-123` now says reference-pace entrants and explicitly allows faster finishes. |
| STEP 5: unexpected purchase refusals could pass | FIXED | Refusals are keyed and rejected outside Chassis (`economy_model.gd:194-258`); simulator and CI enforce this (`run_economy_sim.gd:88-90,232-236,310-314`; `test_economy_pacing.gd:158-164`); the Tires mutation fails. |

GLM round 1 reported no important findings. Its minor CI-discovery concern is
refuted by `tools/ci/ci.sh:1378-1401`; the retained CI log shows all four suites.

## Minor findings

1. `check_report.py:89-101` verifies each expectation's numerator/denominator
   but not its displayed `mean`, which the renderer uses at `:237-248`. A
   corrupted `mean` could therefore pass and appear in the table. The current
   report has no such mismatch.
2. The 171-character case is not the format's true maximum.
   `src/progression/cup_catalog.gd:401-411` accepts numeric version components
   of unbounded length, while the schema comment/test call 171 the worst case
   (`profile_schema_v2.gd:29-32`; `test_profile_schedule_revision.gd:80-84`).
   Current `0.1.0` is safe; qualify the claim or bound catalog revisions.
3. `docs/evidence/economy-pacing-20261206.md:148,579` says CI runs the safety
   test with `--fixed-fps 60`, but `tools/ci/ci.sh:1445` does not pass that flag.
   RaceWorld still explicitly builds 60 Hz simulation, so this is a run-record
   wording error, not a cap-correctness failure.
4. `docs/evidence/economy-pacing-20261206.md:36` says a one-lap first upgrade
   "takes three." That is true for the reference distribution, but two best
   one-lap finishes pay 866, enough for 800. Clarify the distribution scope.
5. `src/modes/event_config.gd:90-94` omits the medal catalog `engine_revision`
   check performed by `TimeAttackMedalCatalog.for_identity`
   (`src/modes/time_attack_medal_catalog.gd:29-34`), despite claiming the same
   acceptance rules. Current content and the pinned engine are correct; this
   is malformed-catalog hardening.

Verdict: PASS with minor findings; no important findings remain.
