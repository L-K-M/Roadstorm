# Round-2 review: economy pacing (fix.diff, base 85a65be)
Read-only review of `work/agents/economy-fix/fix.diff` against the patched tree `work/agents/economy-integrate/source/`, the round-1 reviews, the delivered logs, and the committed content. No files modified; no Godot, builds, network, agents, or HOME changes. git and python3 execution were denied by the approval callback, so numeric checks used `shasum`/`grep` and hand arithmetic instead of the planned `python3 -I` script. The diff matches the patched tree for every production file I read in full; the project.godot isolation rename is ignored as instructed.

## (A) MAX_SCHEDULE_REVISION_LENGTH 96 -> 192 — sound
- Recomputed from `content/progression/cups.json` and `career_cup.gd:385-387`: prefix 29 + revision "0.1.0" (5) + ":" + six course IDs (125 + 5 separators) = 165 for Storm Tour; regionals 74/81/78; worst case with an 11-char revision = 171 — all fit 192 with headroom, matching `logs/before-fix-schedule.log`.
- Save compatibility: the bound only widens; `SCHEMA_VERSION` unchanged (`profile_schema_v2.gd:9`); no bound value is stored in saves; both consumers re-derive and compare the revision (`career_cup.gd:76,112`), so a malformed long revision is still refused on resume. The remaining 96s in the schema are unrelated bounds (event_id, fingerprint).
- `tests/save/test_profile_schedule_revision.gd` cannot silently pass: the bound is read from the constant map (fails when absent), enforced exactly (bound passes, bound+1 is `invalid_schema`), old-bound saves round-trip, and the full Storm Tour lifecycle runs through the production services. Logs: exit 1 / 7 failures on `85a65be`, exit 0 / 22 after.

## (B) Reference duration + safety cap — correct, one latent gap (I1)
- Derivation verified (`src/modes/event_config.gd:65-129`): `laps x flying_lap_median_us / 1e6 + 3.5`, accepted only when the medal entry names the course entry's current `file_sha256` and revision; refusals return 0.0 and the config keeps the 600 s floor (`event_config.gd:119-127`, `safety_cap_seconds()` :54-55).
- Consumer chain: `main_menu.gd:759,1119` (Career, Quick Race only) -> `race_world.gd:531-538` passes reference and derived cap -> `race_state.gd:1853-1875` computes `max(600, 3 x reference)`; cap DNF at `race_state.gd:1244` pays nothing. MAX_DEADLINE_SECONDS is 1e9 and RaceSimulation allows 1e6 ticks, so the largest new cap (2,020.5 s -> 123,900 ticks) fits.
- Hash/revision binding verified on disk: all six `catalog.json` `file_sha256` values equal `shasum -a 256` of the course files, and all six medal entries name exactly those hashes/revisions; `Drift.RULE_REVISION` and `MAX_DURATION_US` accept the real medians. Missing medal file, stale hash, unknown course and bad laps each return a distinct refusal.
- No race is cut off earlier than before: the cap is `max(600, 3 x ref)` >= 600, only menu Quick Race/Career get a nonzero reference, and the Time Attack/Arcade Rush/Practice builders are untouched (`main_menu.gd:1134-1238`); one-lap caps stay at the 600 s floor either way.
- Deterministic: pure functions of committed, hash-verified content. A stale measurement degrades play to the 600 s floor with a `push_warning` (`main_menu.gd:1127-1131`) — a warned, documented fallback, strictly better than the previous unconditional floor.
- Local exhibition/Local Cup at the 600 s floor is disclosed three times (fix section, deviations table, recommendation 1) with the quantified cost (cuts a player slower than ~1.48x reference on Alpine three-lap); `race_world.gd:297-298` confirms the lobby cannot pass an event_config beside a local_config. Honestly documented.
- `tests/progression/test_event_safety_cap.gd` cannot fail silently: dynamic API lookup fails on base (log: 13 checks, 5 failures, cap 600 s), derivation is checked against raw JSON medians, the menu tests drive the real scene, and `--intentional-failure` proves the exit path.

## (C) Lab, tests, evidence honesty — round-1 findings resolved
- STEP 1 (bypassed production path): FIXED — `production_safety_cap()` calls `EventConfig.apply_reference_duration`; the test drives the real menu scene.
- STEP 2 (freshness not enforced): FIXED — `freshness_failures()` fails the CI test (`test_economy_pacing.gd` `_lap_scaling`), the simulator (`_durations`), and `check_report.py` (`check_durations`, hashes files itself); `EventConfig` refuses stale at source.
- STEP 3 / GLM 4 (stale evidence, overreach): FIXED — regenerated on `85a65be`; all six table hashes/medians match the committed files (shasum-verified); reworded to reference-pace entrants.
- STEP 5 (sim passed after unexpected refusals): FIXED — refusals keyed `<category>:<code>`, `unexpected_refusals()` fails sim and CI test, and the test pins 4 levels / 4,800 (`EXPECTED_PURCHASABLE_*`).
- STEP minors: FIXED — headline separates the latent schema blocker from the `preset-physics-pending` guard; the probe reads the schema constant.
- GLM 1 ("nothing runs tests/*.gd"): refuted, correctly — `tools/ci/ci.sh` `ci_discover_tests` finds `tests/**/*.gd` and `tools/smoke/**/*.gd`.
- GLM 2 / GLM 5 (retained logs): FIXED — `logs/check-report.log` shows 509 checks passed; the run record lists one log per command.
- GLM nit (payout -1 fallback): decline justified — `check_report.py` recomputes every payout with the Fraction oracle.
- Allowance flags gone: no `KNOWN_*` defect flags remain in either test. `check_report.py` really recomputes payouts, expectations, per-lap excess, production references/caps, and per-file SHA-256 freshness.
- Evidence honesty: distributions, pace bands and the 60 s overhead are labelled assumptions/estimates; "no playtest data exists" is stated; credits-per-minute is marked estimated; the first-cup overrun is reported.

## Findings

### Important
1. **The reference derivation drops the engine-revision binding while claiming the same acceptance rules as the medal catalog.** `event_config.gd:82` says "Same catalog acceptance rules as TimeAttackMedalCatalog.for_identity()" (the evidence repeats it), but `reference_event_duration_from` never checks the medal catalog's `engine_revision`, which `for_identity` does bind (`time_attack_medal_catalog.gd:32`, against the engine string at :26). Latent, not currently wrong: today's catalog says "4.7.2-stable (official)" and the data is correctly bound. But a future engine/handling change without re-measuring would make Time Attack medals correctly refuse (identity mismatch) while the safety cap silently keeps deriving from pre-change lap times — exactly the stale-measurement class this fix promises to refuse — and neither CI nor `check_report.py` would catch it, since both bind only to course hashes. Fix by comparing `medal_catalog.get("engine_revision")` against the same engine string `for_identity` uses, or correct the "same rules" claim and add the axis to recommendation 6 (which names only course-file changes today).

### Minor
2. Evidence wording: "one-lap events keep the 600 s floor, which is larger than the design value" is wrong — for one lap the design cap is exactly 600 s (`max(600, 3 x ~107-137 s)`); the floor equals it. Applied caps are correct; only the sentence overstates.
3. The before-fix regression logs come from earlier revisions of the two test files: `before-fix-schedule.log` records `min_checks: 25` and `before-fix-safety-cap.log` `min_checks: 40`, while the committed tests declare 22 and 65. The observed failures are the genuine behavior, but the committed suites themselves were never observed failing on unmodified `85a65be`, and the run record presents before/after as the same test.
4. `apply_reference_duration` accepts a null config and reports `not-capped` instead of refusing; defensive dead path, harmless today (`event_config.gd:123-125`).

## Notes
- I could not execute the suites (instructions and approval callback); pass claims rest on the delivered logs, which are mutually consistent, and on static re-derivation, which reproduced the 165/171/74/81/78 revision lengths, all six course-file hashes, the medal bindings, and cap-table spot rows (Alpine 5 laps: ref 673.5 / cap 2020; Emerald 3 laps: 314.9/945).
- The round-1 GLM verdict ("no important findings") covered the earlier slice on base 759ff26; every STEP finding against that slice is resolved here.

Verdict: one important finding remains (finding 1 — a latent engine-revision binding gap in `EventConfig.reference_event_duration_from` and its overstated "same rules" claim); the two production fixes, the tests, and the evidence are otherwise correct, honestly labelled, and all round-1 important findings are fixed.
