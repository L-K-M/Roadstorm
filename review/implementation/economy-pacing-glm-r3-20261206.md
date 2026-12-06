# Round-3 recheck: economy pacing (fix-r3.diff on 1b4fbf3)

Read-only recheck of the round-3 patch against the patched tree
`work/agents/economy-integrate/source/` (= main `ea6647a` + the diff). No
Godot, builds, network, agents, or HOME changes; scratch copies only in the
scratch directory.

## GLM important 1 — engine-revision binding

**FIXED.** `src/modes/event_config.gd:104-106` now refuses with
`REFERENCE_ENGINE_MISMATCH` unless the medal catalog's `engine_revision` and
the running engine both equal `MedalCatalog.ENGINE_REVISION`
(`"4.7.2-stable (official)"`, `time_attack_medal_catalog.gd:17`).
`TimeAttackMedalCatalog.for_identity` is unchanged: only the literal was
replaced by the identical-valued constant (`time_attack_medal_catalog.gd:32`),
so no behavior change there. The "same rules" comment is now scoped
(`event_config.gd:73-75` names the handling axis as not detected).

## GLM minors 2-3

- Minor 2 (one-lap floor "larger than the design value"): **FIXED** — the
  evidence now says the floor "equals the design value there" with the 412.5 s
  arithmetic shown (`docs/evidence/economy-pacing-20261206.md:71-72`).
- Minor 3 (before-fix logs from older test revisions): **FIXED** —
  `logs/r3/base-final-schedule.log` (min_checks 22, 13 checks / 7 failed) and
  `base-final-safety-cap.log` (min_checks 68, 13 checks / 5 failed) match the
  committed tests' `MIN_CHECKS` constants
  (`test_profile_schedule_revision.gd:30`, `test_event_safety_cap.gd:29`), and
  the run record says "committed file added alone to unmodified 1b4fbf3"
  (`economy-pacing-20261206.md` run-record table).

## StepFun minors 1-5

- Minor 1 (displayed `mean` unverified): **FIXED** — `check_report.py:100-101`
  recomputes each expectation's mean with the Fraction oracle and compares it
  to the rendered `mean` (abs diff < 1e-9).
- Minor 2 (171 called the worst case): **FIXED** — qualified as headroom in
  the schema comment (`profile_schema_v2.gd:27-35`), the test
  (`test_profile_schedule_revision.gd:12,83`) and the evidence (`:94`).
- Minor 3 (`--fixed-fps` claim): **FIXED** — removed; the run record no longer
  claims it and CI runs the suites without the flag.
- Minor 4 (one-lap "takes three"): **FIXED** — scoped to the reference
  distribution (`economy-pacing-20261206.md:38-39`), two-best-finishes
  counterexample (866) stated.
- Minor 5 (EventConfig omits the medal `engine_revision`): **FIXED** — the
  binding above; both halves (catalog and running engine) are tested
  (`test_event_safety_cap.gd`, mutations "engine check removed" exit 1, both
  catalog-only and running-only variants covered in the mutation table).

## Regenerated evidence consistency

- Metro hash `c6d8de2f1661...` matches `shasum -a 256` of
  `content/courses/metro_sunset.json` and both medal and Rush entries bind it.
- Metro flying median 119,790,632 us matches
  `content/progression/time_attack_medals.json`; standing 123.1 s matches the
  four-sector sum in `arcade_rush_references.json`; 1/3/5-lap references
  (123.3 / 362.9 / 602.5 s) and caps (600 / 1089 / 1807 s) recompute exactly
  from laps x median + 3.5 s.
- `logs/r3/check-report.log`: 554 checks, 0 failed.
- A stale engine now keeps the floor: `reference_event_duration_from` returns
  `engine-mismatch`, `apply_reference_duration` writes 0.0, and
  `Config.safety_cap_seconds()` / `race_state.gd:1853-1861` fall back to
  `DEFAULT_SAFETY_CAP_SECONDS` = 600.0. The engine axis is additionally
  enforced in `economy_model.gd:603-604` (duration_sources) and
  `check_report.py:168-171`.

## New findings

None at important severity. One nit, not blocking: in the GDScript lab,
`duration_sources()` surfaces an Arcade Rush engine mismatch only as a
course-hash reason string ("names course (none), current is X") because the
engine comparison happens inside `ArcadeRushReferences.lookup`; the failure
itself is still caught, and the check-report path states the engine reason
explicitly.

Verdict: all round-2 findings are fixed with evidence that matches the
committed content; the ENGINE_REVISION refactor preserves `for_identity`
behavior; no new important problem. PASS.
