# DeepSeek v4 pro review rounds, race audio cleanup and quit path (2026-12-07)

## Round 1

## Important

1. `src/boot/app_quit.gd:85-87` (with `:70`): the window-close quit path may
   never fire. AppQuit intercepts close only via
   `_notification(NOTIFICATION_WM_CLOSE_REQUEST)` on a *child* of the root
   Window. A real Cmd+Q / close button is delivered as the root Window's
   `close_requested` signal, which `SceneTree` gates on `auto_accept_quit`;
   with `auto_accept_quit = false` (`:70`) the tree does not auto-quit, and
   AppQuit never connects to `close_requested`. If the WM close notification is
   not propagated to child nodes (not guaranteed, not demonstrated), the
   request is dropped and the window becomes unclosable - a regression worse
   than the leak. The lab only simulates close via `propagate_notification(...)`
   + `close_requested.emit()` (`quit_probe.gd:1048-1049`), which always reaches
   children, so it cannot catch this, and the evidence's Limits admits no real
   click/Cmd+Q was made. `_exit_tree` restoring `auto_accept_quit = true`
   (`:80-82`) does not help: it runs only if AppQuit leaves the tree. Recommend
   connecting to `get_tree().root.close_requested` and testing a real close.

## Minor

2. `docs/evidence/race-audio-cleanup-20261207.md:7` (also `:239`, `:256`): base
   stated as `a47e0ed`, but the review base is `debfeaa` (three commits later).
   Intervening commits touch only CI workflows and a four-view lab, so the
   diff/results are unaffected, but the CI ran against a stale base.

3. `src/boot/app_quit.gd:156`: `OS.delay_msec(1)` busy-sleeps the main thread
   each drain frame. Acceptable (bounded by `DRAIN_TIMEOUT_MSEC`), but blocks
   input/rendering up to 500 ms; the evidence documents the frozen window.

4. `src/boot/app_quit.gd:124-129`: drain polls `is_instance_id_valid` on freed
   IDs and never re-scans children added after `_start()`. ID reuse or a late
   re-add could wait to timeout or leave a playback untracked. Bounded, minor.

5. Window close still bypasses the menu's pending-quit confirm (loses an
   unsaved result). Pre-existing, not a regression: `main_menu.gd:1254-1256`
   says "Closing the window is not intercepted", and the base auto-quit. No new
   data loss: `RaceWorld._exit_tree` (`race_world.gd:2897`) only tears down;
   profiles are written by explicit `ProfileSession` calls.

## Verified sound

- Audio caches are correct: `audio_mix_player.gd` writes `pitch_scale` /
  `volume_db` only on change, resets the cache in `_init`/`setup`/`teardown`,
  and no other path mutates those player properties (streams assigned once;
  restarts inherit player properties). `race_world.gd:1006-1021` stale/music
  logic is right: `_rebuild_targets` has no relied-upon side effect for an
  unchanged flag, and the multi-view revision mismatch still forces apply.
- Test fails on base, passes on fix; lab fails on base (3/45), passes on fix
  (45) for Dummy and CoreAudio. Both real.
- Evidence numbers match the cited logs: paced `audio_sha256`/`race_sha256`
  are identical base-vs-fix (`logs/paced-*.log`); quit figures agree with the
  table. The base-SHA label is the one discrepancy (#2).

VERDICT: CHANGES REQUIRED: window close is intercepted only via
NOTIFICATION_WM_CLOSE_REQUEST on a child of the root Window with no
close_requested connection; with auto_accept_quit disabled this can leave the
window unclosable, and the path is unverified by the lab.

## Round 2

## Findings

- minor: `src/presentation/race_world.gd:1016-1019` sets `_audio_error` when the
  sync apply is refused but never clears it when a later apply succeeds, so
  after the retry repairs the state the diagnostic (surfaced at
  `race_world.gd:3476` in `ownership_report`'s audio error) still names the
  resolved failure. Pre-existing pattern: round 0 and base also set it only on
  failure and never on success. The retry merely makes the set-then-recover
  cycle reachable. Diagnostic only; no behavior impact.

## Verified sound

- Retry correctness (`race_world.gd:1011-1019`, field `:239`, teardown reset
  `:1048`): `_audio_apply_failed` is set only by a refusal (`= not
  _audio_mix.apply()`), cleared only by a successful apply, and folded into
  `stale`, so the mix re-applies every sync until an apply here succeeds. It
  cannot stay set forever (each sync retries while it is set), cannot clear
  without committing (cleared only when `apply()` returns true, which commits
  `_validate_targets`-approved targets), and cannot cause an every-sync apply
  in normal play, because `apply()` fails only on a `_validate_targets`
  refusal, which is deterministic given the director's committed voices and
  impossible for valid state (never transient). Single-view tick is covered by
  the revision-mismatch arm (`_audio_director.update` bumps the revision; a
  failed `apply` leaves `_last_revision` stale), and the multi-view path always
  mismatches revision, so the flag is additive there, not the sole trigger.
  Music `stream_paused`/volume are written unconditionally each sync, so they
  need no retry.
- Test is real: fails on `r0deb` with exactly "the next sync applies the
  pending pause to every active voice" and passes on the final tree
  (`logs/r1-checks.log`, rc 1 / rc 0). The slot corruption models a genuine
  refusal (`audio_mix_player.gd:208-209` rejects `target.slot != slot` with
  "invalid voice slot"); `CORRUPT_SLOT = 31` is an inactive slot,
  `_rebuild_targets` never rewrites `voice.slot` (`audio_director.gd:695-706`),
  and repair restores validation. The test uses only pre-round-2 APIs on
  `_audio_director`/`_audio_mix`/`_music_player`; on `debfeaa` base it cannot
  even load (references `AppQuit`), which the evidence states.
- Round-1 triage: retry flag + regression test present (APPLIED); `app_quit.gd:20-24`
  and evidence Limits describe the 500 ms bound as a drain-poll bound, not a
  quit cap (APPLIED); evidence names `debfeaa` as the final-check base and
  marks `a47e0ed` figures as round-0 (APPLIED). Window-close propagation item
  not re-raised per coordinator's engine-source citation.
- Evidence vs logs: `r1-checks.log` shows director rc1-on-`basedeb`/rc0-on-`verify`
  and retry rc1-on-`r0deb`/rc0-on-`verify`, plus the Dummy quit-lab PASS with 45
  checks; `ci-all.log` shows 36 checks including both new audio tests, matching
  "36 tests including both new ones" (round 0 was 35).

VERDICT: PASS
