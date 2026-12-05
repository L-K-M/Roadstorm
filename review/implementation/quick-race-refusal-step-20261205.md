# Independent review: Quick Race profile-write refusal

Date: 2026-12-05
Reviewer model/provider: `stepfun-ai-step-plan/step-5` via OpenCode
Candidate: `work/agents/resume-profile-write-refusal`, based on `d8ca8109088fabb4f804bf235f9d2db4fa3f4257`
Scope: read-only source and evidence review. No scripts, Godot, lint or typecheck were run. No source files were edited. `HOME` was not set or overridden.

## Verdict

**Changes required before treating this as closing the Quick Race unwritable-profile entry issue.**

The three-line `_profile_write_refused` guard is correct for the exact flag it checks, and the coordinator red/green evidence validly demonstrates that regression. However, the candidate leaves another non-Guest load-refused path able to launch the same unbound credit-paying event, and it explicitly preserves Guest Quick Race even though `GameFlow` still classifies that mode as reward-eligible. The new tests do not exercise either finish path. Pending-result retention also remains open, as the implementation report discloses.

## Findings

### 1. Important: non-Guest `_profile_load_refused` still launches unbound Stock Quick Race

- `src/boot/main_menu.gd:370-381` sets `_profile_load_refused` for `no_valid_snapshot` and other load failures, while `_profile_write_refused` remains false.
- The new guard at `src/boot/main_menu.gd:924-927` checks only `_profile_write_refused`, so it does not run for this state.
- `_open_solo_race()` at `src/boot/main_menu.gd:1006-1012` deliberately refuses to bind when `_profile_load_refused` is true, but still changes to the race scene.
- A completed solo Quick Race is reward-eligible at `src/presentation/game_flow.gd:186-189,331-346`; `src/presentation/race_world.gd:1867-1868` therefore calls `_award_solo_finish()`, which returns `Credits could not be saved for this profile.` at `src/presentation/race_world.gd:2009-2011`.
- The local-profile suite creates this exact corrupt-slot state at `tools/menu_save_lab/local_profiles_checks.gd:150-157`, but switches back to slot 2 at lines 158-159 without pressing Quick Race. It never covers the resulting credit-entry path.

This is pre-existing rather than introduced by the candidate, but it is the same observable defect class and the same Stock Quick Race entry boundary. Include `_profile_load_refused` in the preventive guard, or explicitly leave it as a separately tracked blocker rather than implying that known-unwritable non-Guest Quick Race entry is closed.

### 2. Important: Guest Quick Race is still reward-eligible, and the new tests codify an unbound credit-paying finish path

- Guest selection sets `_profile_write_refused = true` at `src/boot/main_menu.gd:301-316`.
- The new guard exempts Guest at `src/boot/main_menu.gd:925`, and `_open_solo_race()` does not bind Guest at `src/boot/main_menu.gd:1010-1011`.
- `_initialize_flow()` maps Quick Race to `Flow.Mode.QUICK_RACE` at `src/presentation/race_world.gd:1118-1128`. `GameFlow.mode_allows_rewards()` accepts Quick Race at `src/presentation/game_flow.gd:186-189`, and `_submit_result()` derives `reward_eligible = true` for a completed solo Quick Race at lines 331-346.
- Consequently a completed Guest Quick Race reaches `_award_solo_finish()` and displays the no-binding credit refusal at `src/presentation/race_world.gd:1867-1868,2009-2011`. The result screen still offers Rematch and Return to Menu at lines 2143-2155, and `rematch()` accepts another attempt at lines 2691-2700.
- The new Guest test at `tools/menu_save_lab/local_profiles_checks.gd:165-184` proves real scene entry, no session binding, unchanged saved bytes and return-to-menu, but it abandons while racing. It never submits a finish or checks `flow.accepted_result()["reward_eligible"]`, the credit-refusal footer, or rematch behavior.
- The changed cadence fixture at `tools/play_check_lab/validate_play_check.gd:74-89` now sets `_guest = true` to get past the new guard. That script does run to results, but it has no assertion about reward eligibility or the credit-refusal footer. Its comment that the lab “does not award progression” is not implemented by making the event non-credit; progression is suppressed only because no profile is bound.

Guest is intentionally memory-only, so the product decision may be to block Guest solo Quick Race or to make it explicitly non-credit. Either is defensible; the current implicit “reward-eligible mode with no writable profile” state is not. Add a finish/rematch regression for the chosen semantics.

### 3. Open design gap: pending-result retention, retry/export and next-event blocking are still absent

`docs/TECHNICAL_DESIGN.md:157` requires a failed result save to retain the pending result, show retry/export options, and prevent another credit-paying event until resolved.

The current implementation only returns a string from `_award_solo_finish()` on publication failure (`src/presentation/race_world.gd:2020-2023`), displays it in the ordinary results panel (`src/presentation/race_world.gd:2143-2155`), permits rematch (`src/presentation/race_world.gd:2691-2700`), and permits return to menu (`src/presentation/race_world.gd:2782-2822`). No pending-result journal or retry/export state is present in these paths.

The candidate is honestly described as a preventive menu guard rather than pending-result handling (`REPORT.md:33,81`). Keep this issue open. The guard reduces one way to reach a known failure but cannot handle a writer becoming stale, conflicted or read-only after the race has started.

### 4. Minor evidence and cleanup limitations

- The retained green/red logs cover only `profile_runtime_checks.gd` and `local_profiles_checks.gd`. There are no retained `menu_profile_checks`, deliberate-failure, version, or play-check logs in `work/agents/resume-profile-write-validation/`.
- The green snapshot still contains the old `tools/play_check_lab/validate_play_check.gd:77` (`_profile_write_refused = true`), not the candidate's Guest change. The changed cadence fixture is therefore not validated by these logs.
- `tools/menu_save_lab/local_profiles_checks.gd:54-59` destructively removes the four `user://` slot files and creates `local-profiles-private-data`, but the script has no final cleanup for that directory or the slot files. The canonical wrapper stages the project and sets isolated `HOME`/XDG paths at `tools/menu_save_lab/run_validation.sh:72-80`, then removes the stage at lines 46-49, so normal wrapper execution contains this risk. The retained logs do not record the actual invocation or environment values, so they alone cannot prove which `user://` was used.
- `_snapshot()` at `tools/menu_save_lab/local_profiles_checks.gd:34-41` hashes only top-level files and records directories as empty markers. The assertion text “leaves every saved byte untouched” is stronger than the check: changes inside existing subdirectories would not be detected. This does not affect the specific Quick Race/Practice paths under review, but the claim should be narrowed or the snapshot made recursive.

## What the red/green evidence does prove

- Candidate `main_menu.gd` and green-snapshot `main_menu.gd` have the same SHA-256 (`ae9bd1b5b1bc70972d4993f94da4ee742afada617b73fe02959abca1f8cf6bcd`). The red snapshot has `3af588c5f15c78017e997c8f53ac29bf2e9a94611a408c9ab057236a6dd3095e` and differs by the three-line guard.
- Both menu-save test scripts are byte-identical across candidate, red and green snapshots. The red run therefore fails against the same assertions used by the green run.
- Red `runtime.log:12-13,21` fails exactly the conflict Quick Race scene and actionable-message assertions, with 94 checks and two failures. Green `runtime.log:19` passes the same 94 checks with zero failures.
- Red `local.log:5-6,11` fails exactly the stale-writer Quick Race scene and actionable-message assertions, with 48 checks and two failures. Green `local.log:9` passes the same 48 checks with zero failures.
- The conflict fixture is real: same-generation primary/temp payloads are written at `tools/menu_save_lab/profile_runtime_checks.gd:262-265`, the menu loads the conflict at lines 266-272, and the new checks at lines 275-288 verify no scene change, actionable status and unchanged primary/temp bytes. Explicit resolution still restores writes at lines 289-292.
- The stale-writer fixture is real: an independent session advances the same slot at `tools/menu_save_lab/local_profiles_checks.gd:114-132`, the menu's stale save is refused at lines 133-136, and lines 137-149 verify Quick Race refusal, byte preservation and successful reload.
- The valid saved-profile path remains covered at `tools/menu_save_lab/local_profiles_checks.gd:91-113`, including a real RaceWorld binding and credit publication.

For the narrow `_profile_write_refused` regression, the tests pass for the intended reason: the red source enters a race and lacks the refusal message, while the green source returns before scene creation and reports the actionable message. The green result does not prove the broader credit-entry invariant described in findings 1 and 2.

## Mode-scope assessment

- The new guard is confined to `_on_race_graybox_pressed()`. It covers both Stock and Garage because it runs before configuration handling.
- Practice, local lobby and Career already refuse non-Guest write-refused profiles at `src/boot/main_menu.gd:179-185,656-665,1019-1022`.
- Time Attack and Arcade Rush remain unchanged. They do not award credits, although their record/ghost persistence remains unavailable when no profile is bound.
- Valid writable profiles still use the existing binding path at `src/boot/main_menu.gd:1006-1012`.
- Guest Quick Race is the exception that needs an explicit product/test disposition because it is not a non-credit mode in `GameFlow`.
