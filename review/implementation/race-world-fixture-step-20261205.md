# RaceWorld fixture review

Date: 2026-12-05
Reviewer: Step 5 (`stepfun-ai-step-plan/step-5`)
Scope: `garage` to `stock` in `_configured_event_case`
Verdict: **PASS for the scoped fixture correction. No blocking finding.**

## Evidence

- Pristine baseline `work/agents/resume-race-world-baseline/run.log:1-3` stops after engine startup and one menu marker. It contains no case results, summary, or check total. The baseline fixture blob `c5f47fe423c72fd1f00c5e1e4fac6b93e41582db` matches shared HEAD `d8ca810` and selects `garage` at `tools/race_world_lab/validate_race_world_lab.gd:553`.
- The baseline source explains the non-completion: Garage resolution reads `_solo_profile` at `src/presentation/race_world.gd:308-319`, and `src/progression/loadout.gd:171-176` rejects an empty profile. This fixture never calls `bind_solo_profile`. Because case results print only after `_fresh_world_cases`, an abort in this final case suppresses earlier results. The log does not contain the runtime diagnostic itself.
- Corrected `work/agents/resume-audio-committed/race-world-stock.log:5-17` completes 11/11 cases and 205/205 checks, including `configured_event_entry_point` at 12/12. Its fixture blob `484aef33813d87a55e0a4942967e97529cb7afa0` differs from the baseline only by `garage` to `stock`.
- Independent `work/agents/resume-solo-config-baseline/run.log:8-9` passes 76/76 checks. `tools/solo_config_lab/validate_solo_config.gd:51-65,110-131,175-219` covers the valid bound-profile Garage path: exact Engine 1 and Tires 1 effects on all eight Quick Race entrants, 240 advanced ticks, Garage Time Attack identity, record/ghost persistence, medal and credit rules, and Guest Stock behavior. Production `.gd` files and this lab are unchanged across the three snapshots; only import-generated `.uid` metadata differs.

## Assessment

- Intended configured-event coverage is preserved. `_configured_event_case` still checks explicit config validation, real scene initialization, three laps, seed 77, `wait_for_humans`, eight cars, selected reward car, GameFlow profile/car identity, course palette, and RaceState laps/finish policy (`tools/race_world_lab/validate_race_world_lab.gd:545-583`). It never asserts `configuration` or loadout effects.
- No valid regression is hidden. The removed Garage selection added an unmet saved-profile prerequisite to a generic EventConfig entry-point test. The supported menu path disables Garage without a valid profile and binds the profile before scene entry (`src/boot/main_menu.gd:460-471,924-951,1003-1009`); the independent solo lab exercises that valid EventConfig plus Garage path.
- Nonblocking test-hardening note: `_configured_event_case` should return after a non-empty `setup_error` instead of dereferencing an uninitialized `fresh.flow`. That is pre-existing diagnostic debt, not a defect in the stock fixture correction.

Commands were limited to read-only file and Git inspection. No scripts or tests were run, no production files were edited, and HOME was not set or overridden.
