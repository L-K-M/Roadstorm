# Independent review: Quick Race write-conflict guard

- Reviewer: Mistral Vibe (mistral), review directory `work/agents/resume-profile-write-review-mistral`
- Date: 2026-12-05
- Baseline: `d8ca8109088fabb4f804bf235f9d2db4fa3f4257` (base `d8ca810`, confirmed via `git rev-parse`/`git cat-file` in the candidate's `run.log` and re-verified here)
- Candidate under review: `work/agents/resume-profile-write-refusal` (full `git archive d8ca810` snapshot plus changes), its `REPORT.md`, and the red/green evidence in `work/agents/resume-profile-write-validation/{red,green}`
- Method: read-only. Diffed the snapshot against `git archive d8ca810` extracted to a temp dir; no project script, test, runner or Godot was executed; `HOME` was never set or overridden. Only this `REVIEW.md` was written.

## Verdict

**The reported defect is real, the fix is correctly placed and correctly scoped, and the red/green evidence is genuine. Approve with minor notes.** The guard closes the only unguarded credit-paying entry path at the menu boundary without touching Guest, saved-profile, or non-credit behavior, and the pending-result gap is honestly reported as unchanged.

## Files actually inspected

- Snapshot vs base diff (`diff -rq` against a temp `git archive d8ca810`): exactly `src/boot/main_menu.gd`, `tools/menu_save_lab/profile_runtime_checks.gd`, `tools/menu_save_lab/local_profiles_checks.gd`, `tools/play_check_lab/validate_play_check.gd`, plus added `REPORT.md` and a pre-existing `run.log`. This matches the REPORT's changed-file list exactly; nothing else in the snapshot differs from base.
- Base sources read via `git show d8ca810:...`: `src/boot/main_menu.gd`, `src/presentation/game_flow.gd`, `src/presentation/race_world.gd`, `src/save/profile_session.gd`, `docs/TECHNICAL_DESIGN.md`, `tools/menu_save_lab/run_validation.sh`, both modified test files in full, and the play-check fixture context.
- Validation evidence: `red/` and `green/` each contain an isolated source copy (distinct `config/name` in `project.godot`), per-run `env/{cache,config,data,tmp}` dirs, `import.log`, `runtime.log`, `local.log`, and an empty `local-profiles-private-data/` dir. Shared checkout verified untouched for all four changed files (they still match base `d8ca810`).

## Checklist findings

### 1. Real bug — confirmed

At `d8ca810`, `src/boot/main_menu.gd::_on_race_graybox_pressed()` (base line 924) had no write-refusal guard; its only early return besides course/car validation was the Garage special case (`_solo_configuration.selected == 1 and not _garage_racing_available()`, base line 925). `_garage_racing_available()` (base line 461) returns false when `_profile_write_refused`, so only Stock Quick Race was exposed. `_open_solo_race()` (base line 1003) binds a profile only `if not _guest and not _profile_write_refused and not _profile_load_refused` (base line 1007), so a non-Guest refused slot launched `RaceWorld` with `_solo_profile_session == null`. Every sibling entry was already guarded at base: Practice (line 1017), Join (line 911), local lobby (line 180), Career (line 662). Quick Race was the lone gap. The red logs prove the path is exercised, not theoretical: on base plus new tests, `current_scene` changed after `_on_race_graybox_pressed()` in both the same-generation conflict case (runtime) and the stale-writer case (local profiles).

### 2. Correct timing — confirmed

The added guard is the first statement of `_on_race_graybox_pressed()`:

```gdscript
if _profile_write_refused and not _guest:
	_profile_status.text = "Quick Race refused: profile is read-only. Resolve or reload the profile first."
	return
```

This fires before course/car validation, before `FlowSceneScript.tutorial_enabled/selected_course_id/selected_car_id` are mutated, and before any scene change — so no partial state is left behind, and the message matches the actionable style of the existing Practice/Join/lobby refusals ("Resolve or reload the profile first."). Placing it ahead of the Garage check is harmless because `_garage_racing_available()` is already false for refused slots. The diff to `main_menu.gd` is exactly this one hunk; nothing else in the file changed.

### 3. Guest and saved-profile behavior — confirmed preserved

Guest sets `_profile_write_refused = true` when slot 0 is selected (base line 304), so the `not _guest` exemption is load-bearing and present. The new tests cover it and green passes: Guest Stock Quick Race enters the real `RaceWorld` with `_solo_profile_session == null`, leaves every `user://` byte untouched (`_snapshot()` comparison), and returns to the menu with Guest selection intact; Guest Practice likewise. The retained saved-profile checks still pass in green (48/48): valid slot-two binding into a real `RaceWorld`, finish publication of 1050 credits, stale-writer refusal preserving 1100-credit bytes, explicit reload clearing the refusal. The green local run includes all of these.

### 4. Credit-paying mode scope — confirmed correct

`GameFlow.mode_allows_rewards()` (game_flow.gd line 188) returns true only for `QUICK_RACE` and `CAREER`, and `apply_event` derives `reward_eligible = completed and mode_allows_rewards(mode)` (line 335). `RaceWorld._award_solo_finish()` (race_world.gd line 2009) returns `"Credits could not be saved for this profile."` when `_solo_profile_session == null` (line 2010). So the unbound-launch defect only loses credits on Quick Race (Career is already guarded in the menu); Time Attack, Arcade Rush and Practice pay nothing (`reward_eligible: false` paths at race_world.gd lines 2058/2095). Blocking Quick Race at the menu therefore closes every unguarded credit-paying entry, which is exactly the REPORT's scope claim. This also partially aligns with the design rule "do not launch another credit-paying event until resolved" (TECHNICAL_DESIGN.md line 157) at the menu level.

### 5. Data isolation — confirmed

The candidate modified only its own snapshot under `work/agents/resume-profile-write-refusal`; all four changed files in the shared checkout still match base `d8ca810`. Red and green ran in separate isolated project copies with distinct `config/name` values, each with its own redirected `HOME`/`XDG_*` under `red/env` / `green/env` (per `run_validation.sh`, which stages a scratch copy and exports `HOME=$STAGE/home` etc.), its own scratch private-data dir next to the copy, and a unique lock/log per the REPORT's documented invocation. The private-data dirs and env dirs are empty after the runs (the scripts remove their scratch; stages are cleaned unless `KEEP=1`). The shared `.godot` cache and the real user profile dir were not used as the project or `user://`.

### 6. Test validity — confirmed, with two evidence caveats

- Red/green trees contain byte-identical copies of the modified test files (verified by diff), and differ from each other only in `src/boot/main_menu.gd` (red == base, green == snapshot) plus the renamed `project.godot`. So red = base + new tests, green = fix + same tests: a clean red/green pair.
- Red fails exactly the four new assertions (runtime: 94 checks, 2 failed — scene-change and message; local: 48 checks, 2 failed — same pair) and nothing else, so the tests are sensitive to the fix and not vacuously passing; green passes 94/94 and 48/48. Both suites use the real menu scene, real on-disk profiles, real `ProfileSession`/`Recovery`/lock objects, and the real `race.tscn` `RaceWorld`, including byte-preservation assertions on primary and `.tmp` files. The new checks also clean up a leaked race scene on the red path, so the red run cannot contaminate later checks.
- Caveat A: the retained `red/green` logs are only `import.log`, `runtime.log`, `local.log`. The runner also executes `menu_profile_checks.gd` and three `--intentional-failure` deliberate-failure controls, but those proof logs were not retained in the validation directories, so the deliberate-failure control results cannot be re-inspected from the retained evidence (the controls exist in the scripts and the pass/fail summaries are consistent with genuine runs).
- Caveat B: the `tools/play_check_lab/validate_play_check.gd` change (`menu._profile_write_refused = true` -> `menu._guest = true`) is not exercised by the red/green runs, because `run_validation.sh` only executes the two menu-save scripts and the validator. The change is nevertheless necessary and correct by inspection: with the new guard, the old fixture line would make the cadence lab's race entry refused, while `_guest = true` keeps the fixture's no-progression intent because `_open_solo_race` skips binding for Guest. Unverified by execution, as the REPORT itself discloses.

### 7. Pending-result gap — confirmed unchanged

`docs/TECHNICAL_DESIGN.md` line 157 requires that a failed result save retain the pending result with retry/export options. At base, `RaceWorld._award_solo_finish()` on a failed publish returns `"Credit save refused. " + saved.message` and the result is dropped — no journal, retry or export exists (no `pending` result machinery in `race_world.gd`; the only pending-token code is the separate Career cup flow). The snapshot does not touch `race_world.gd`, `profile_session.gd`, `game_flow.gd` or the save layer at all, so this gap is exactly as wide as at base. The REPORT states this explicitly and does not claim to implement it. Correctly out of scope.

## Ranked findings

1. **Minor — residual load-refusal gap in Quick Race.** The new guard checks only `_profile_write_refused`, while Practice/Join/lobby also refuse on `_profile_load_refused` (corrupt or no-valid-snapshot slot, base lines 373/378). A load-refused non-Guest slot can still start Stock Quick Race unbound (`_open_solo_race` line 1007 skips binding on `_profile_load_refused` too), producing the same "Credits could not be saved" outcome. Impact is lower than the write-refusal case (a load-refused slot has only default, unsaved progression), but mirroring Practice's `(_profile_write_refused or _profile_load_refused) and not _guest` condition would close it. Not a blocker for this change.
2. **Minor — evidence retention.** The red/green directories retain only `import/runtime/local` logs; the runner's validator and deliberate-failure control outputs were not kept, so those controls cannot be audited from the retained artifacts. The retained red/green summaries themselves are internally consistent and genuine.
3. **Minor — unexercised fixture change.** `validate_play_check.gd`'s `_guest = true` substitution is correct by inspection but was not run in the red/green validation; worth one play-check run after integration.
4. **Note — overlap.** The REPORT correctly flags that `src/boot/main_menu.gd` overlaps an independent private candidate; integration must reconcile that file. The other three changed files are test-only.

## Verification limitations

- I did not execute Godot, the labs, or any project script; the red/green logs are taken as reported evidence and were checked for internal consistency (tree diffs, summary lines, failure sets), not re-run.
- The exact coordinator invocation (lock/log paths, engine binary) is documented in the REPORT and consistent with `run_validation.sh`, but the runner's full stage logs are gone with the cleaned stages.
- I did not read other reviewers' reports (e.g. `resume-profile-write-review-step`).
