# Independent review: PLAN M6.6 economy simulator (fix.diff, base 759ff26)

Read-only review of `work/agents/economy-sim/fix.diff` against the patched tree `source/`, the delivered `logs/`, and the production `src/`. I re-derived both bug reports from the src code, recomputed the schedule-revision lengths, and recomputed five-lap reference durations against current main (`ca98b6a`) after its lap re-measurement. No files modified; no Godot, builds or network.

**Verdict: no important findings remain.** Both reported production defects are real and correctly diagnosed; the simulator executes the production rules rather than restating them; the allowance flags are presence-assertions, not skips; test isolation is sound. Five minor findings below, none blocking.

## 1. Simulator calls production rules (confirmed)

`economy_model.gd:10-24` preloads the production scripts and drives them on sealed v2 profiles: payouts via `RewardRules.race_credits` (`economy_model.gd:84-91`), finishes via `RaceProgress`/`CareerCup.complete`, purchases via `GarageLoadout`, awards via `CupCatalog` — no restated payout/price/award formula. Model-owned numbers are inputs only, labelled as assumption/estimate in code (`economy_model.gd:52-69`) and in the evidence's "Measured, derived, estimated and assumed" table with pinned provenance. `duration_sources()` (`economy_model.gd:536`) flags per-course staleness by comparing the lap files' `course_sha256` to the committed course file; the rules-level fallback for refused cup starts (`economy_model.gd:355-372`) is labelled and kept out of playable-only figures; `check_report.py` cross-checks payouts/expectations against the independent Fraction oracle.

## 2. Bug report (a): Storm Tour cannot start — CORRECT

`CareerCup._schedule_revision` (`src/progression/career_cup.gd:385-386`) builds `"roadstorm.career.schedule.v1:<revision>:<ids>"`. Storm Tour has six course IDs (`content/progression/cups.json:72-81`); recomputed length 29 + 5 + 1 + 130 = **165** chars; regional cups 74/81/78, matching `logs/final-storm-probe.log`. `ProfileSchemaV2` bounds `schedule_revision` at 96 (`src/save/profile_schema_v2.gd:405`), failing the profile with `invalid_schema` "inconsistent or oversized cup progress" (`profile_schema_v2.gd:168`). `start` inserts the oversized revision via `_new_track` (`career_cup.gd:307`) and `_publish` revalidates, so the start is refused on any profile that can reach Storm Tour. The probe reproduces it (exit 1); the what-if run (`storm-probe-whatif.log`) shows exit 0 with the bound raised — root cause, not just symptom.

## 3. Bug report (b): flat 600 s safety cap — CORRECT

- Design: `docs/GAME_DESIGN.md:85` — cap = `max(600 s, 3 x authored reference event duration)`.
- Production: `reference_event_seconds` defaults to 0.0 (`src/modes/event_config.gd:25`), so `safety_cap_seconds()` (`event_config.gd:38-39`) is always 600. `RaceWorld` passes the cap and the unset reference (`src/presentation/race_world.gd:533-538`); `RaceState` computes the same formula (`src/race/race_state.gd:1853-1861`). No production caller ever sets `reference_event_seconds`.
- Consequence chain: sim `max_ticks = ceil((cap + 45) * 60)` (`race_world.gd:538`); at the cap remaining entries are DNF, which pays nothing (asserted in both suites). Probe figures (Alpine 631.2 / Canyon 660.1 / Stormpeak 696.2 s at five laps) are static derivations, honestly disclosed as "no five-lap race was driven".
- **Main's re-measurement does not change the conclusion.** Recomputed from current main medal/rush data for stock Comet (`car.balanced_starter`): five-lap references now Alpine ~673 s, Canyon ~626 s, Stormpeak ~645 s — all still exceed 600 s; Riviera (582) and Metro (596) unchanged, still within 3.1% / 0.6% of reference. Still exactly three impossible course/lap combinations.

## 4. Tests prove their claims

- **Allowance flags are not vacuous.** `KNOWN_STORM_TOUR_START_DEFECT` true asserts the defect is present in exactly one form — `rules_level == {storm_tour: "invalid_schema"}` — and fails once fixed (`tests/progression/test_economy_pacing.gd:264-267`); `KNOWN_FLAT_SAFETY_CAP_DEFECT` true asserts every course/lap cap equals 600 (`:321-323`), failing as soon as any reference duration is wired in; the strict checks take over in the else-branch. Mutation logs confirm sensitivity (podium mutation fails on the pinned design value 3, `:43`; `mutation-m7/m8` fail the interruption suite). No check cannot fail: podium threshold and prices are pinned to design values, so a production change fails loudly instead of being followed.
- **Lap-time data dependency is safe.** Suites read committed lap files at runtime; no lap time is hard-coded. Checked against main's new numbers: the one-lap-vs-three-lap per-minute ratio is structurally < 1 (p1/p3 <= 0.333, time ratio < 2.93 for laps >= ~100 s) and the bronze three-lap check has ~100 s margin. Tests should pass unchanged on main's data; only the `notes` figures shift. Floors (`MIN_CHECKS` 80/45; 99/47 observed) guard against silent check loss. The interruption suite mirrors production publish semantics (`race_world.gd:2046-2048`) and covers replay-pays-nothing, conflicting results, stale-writer refusal, rebind and DNF-pending.

## 5. Isolation, runtime, evidence

Isolation: only the interruption suite touches disk — a unique `user://reward-interruption-<pid>-<usec>` directory (`test_reward_interruption.gd:56`), removed on every exit path; the pacing test and model run in memory; `run_economy_sim.gd` writes only the requested absolute `--output`. Both suites declare `ci-timeout: 180`; their actual wall times are unlogged, so time them once when wired up.

Evidence: headline numbers check out against the logs (1,795 checks / 247 s; probe figures 165/74/81/78 chars, 631.2/660.1/696.2 s, Riviera/Metro finishing paces 1.031/1.006, Stormpeak bronze three-lap 524 s; first-cup 12.7/14.0/15.4 min recompute exactly from the duration table). Minor findings:

1. **Minor** — Nothing in `.github/workflows/` or `tools/ci/` runs any `tests/*.gd` yet (`tools/ci/contracts.list:19` marks `tests/` pending, M0.4). The "CI suites" wording invites assuming automation; wire them in or reword.
2. **Minor** — The claimed "387 oracle and content cross-checks passed" for `check_report.py` has no retained log in `logs/`, so it cannot be re-verified from the delivered artifacts.
3. **Minor** — Defect 2's "every entrant is classified DNF" extrapolates to AI entrants although AI pace is explicitly unmeasured; the code proves the human-at-reference-or-slower claim. The static-reproduction disclosure mostly covers this.
4. **Minor** — Duration tables describe base-759ff26 lap data; on current main the values differ (673/626/645 s). Provenance is pinned so this is disclosed, but regenerate the tables from main's data before accepting the doc as the M6.6 record.
5. **Minor** — `logs/test-economy.log` records 98 checks while the final and mutation-base logs record 99; a stale artifact invites confusion. Nit: `economy_model.gd:84-91` falls back to -1 after `assert`; asserts vanish in release templates, so a refusal would flow -1 into tables silently — harmless in a debug-headless lab, but a recorded failure would be safer.

Per instructions I did not execute Godot or the suites; pass/fail claims are taken from the delivered logs, which are internally consistent. All static claims (schema bounds, revision lengths, cap wiring, formulas, constants) were re-derived independently from the sources in this checkout.
