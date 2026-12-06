# Review: pending-tests/fix.diff (test_pending_result.gd, base 759ff26)

Verdict: no important findings. Both coverage gaps are closed by checks that
can genuinely fail, and I traced each new check against the production paths
(main_menu.gd:560, race_world.gd:2179/2187, race_world.gd:2094-2101) to confirm
non-vacuity. Minor notes below.

## 1. Do the new checks prove their messages?

- Garage gate (test_pending_result.gd:488-490, in `_expect_starts_blocked`,
  reached from both the quick and held cases): non-vacuous. If the pending gate
  were missing, `_refuse_while_pending` (main_menu.gd:890-897) would not fire,
  the session save would proceed, and both the status-text check and the
  following "blocked actions write nothing" sha256 check (:491) would fail.
  A wrong early return ("load a writable profile first", main_menu.gd:557)
  also fails the check because neither asserted text would be set. The mutant
  log confirms both garage checks fail together with the gate removed.
- Time Attack case (test_pending_result.gd:376-434): the loop breaks on
  RESULTS or `last_step_error`, and :401 fails loudly if the lap never
  completes, so later checks cannot pass on an incomplete lap. `record` from
  `_pending()` is empty unless registration happened, and `.get("mode")` on an
  empty dict fails the :404 check. The ghost checks are chained safely:
  ghost_path stays empty when the candidate carries no entry (:409-411), and
  the retry-verification branch has an explicit `_check(false, ...)` else
  (:425-429), so no silent pass. "No credits" is asserted against the disk
  profile (:422). "Results claim no saved record" (:413) also fails if
  registration failed but the text used the unretained prefix, since
  `_unsaved_result_text` only emits the NOT-SAVED block when the scene owns
  the pending result (race_world.gd:2094-2101).
- The post-retry "Personal best and ghost saved" text (:419) asserts the
  display string frozen at failure time (`_pending_saved_block`,
  race_world.gd:2099), not a fresh ghost save — but the real proof is the
  disk-side verification load at :427, so this is display-level only.

## 2. Isolation

- Ghost blobs live at the fixed `user://ghosts/<sha256>.ghost`, outside the
  per-process scratch root, and `_remove_tree` only covers `_user_root`. The
  case removes its one blob at :432-433, and run_suites.sh pre-clears
  `user://ghosts` before every run — but that cleanup lives in the runner,
  not the test. Running the test outside run_suites.sh after a crashed run
  could see a stale blob; because the address is content-derived and the
  candidate-carries-ghost check (:407) independently proves publication, this
  cannot mask a real regression. Minor.
- :432-433 runs only on the normal path; a hard script error mid-case
  (e.g. the hard `timed["state"]`/`timed["identity"]` index at :400/:428 on a
  future snapshot change) aborts the function and leaks the blob. The
  unchanged `error_string`-free return of `DirAccess.remove_absolute` is also
  unchecked. Minor (content-addressed, harmless to reruns, runner clears it).
- Static pending state cannot leak into `_store_contract`: the only early
  return (:386-389) happens before any lap runs, so no pending is registered
  on that path; the happy path always clears the pending at :419-420.
- Scene cleanup matches the existing cases (`_close_scene` frees whichever
  scene current, and the post-acknowledgement `world.rematch()` at :430 is
  freed there, same pattern as the rush case).

## 3. Flakiness / CI runtime

- TIME_ATTACK_MAX_TICKS = 39000 is an upper bound, not a sleep: the loop
  breaks on RESULTS, so overshoot degrades to a failed "completed" check,
  never a hang. Ticks are manual (`set_physics_process(false)` +
  `advance_fixed_tick`), deterministic under the runner's `--fixed-fps 60`,
  and per-tick work adds only ghost-sample interpolation. 73 s measured
  against a 300 s ci-timeout leaves ample margin. No timing-dependent
  assertion found.

## 4. GDScript 4.7 correctness

- All new code is valid typed 4.x: `Dictionary.values()` into `Array`,
  `is Dictionary` guard before element access, `FileAccess.file_exists`,
  `DirAccess.remove_absolute`, `ProjectSettings.globalize_path`,
  `const` int bounds in `for`. `TimeAttackGhostStore.new()` defaults to a
  real filesystem (time_attack_ghost_store.gd:161-168), so the verification
  load at :427 reads the published blob for real.

Minor findings only: the two isolation notes in section 2. Nothing important
remains.
