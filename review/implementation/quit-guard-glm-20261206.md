# Review: quit-guard (fix.diff vs main 13aba98)

Scope: src/boot/main_menu.gd, tests/save/test_pending_quit_guard.gd. Verified against
base/ and source/ trees, pending_result_store.gd semantics, race_world.gd consumers,
and archived run logs.

## Verdict

No important findings. The guard is correct on every path I could construct; two
minor notes below.

## (1) Paths where the first press quits, or the guard sticks

No such path found.

- `_on_quit_pressed` (source/src/boot/main_menu.gd:1241-1248) is the only quit path
  in the menu (grep for `get_tree().quit` matches line 1248 only). It quits
  immediately only when `pending_digest()` is empty or already armed; otherwise it
  arms and returns before `quit()`.
- Cleared by Retry success in the menu: `_on_pending_retry_pressed`
  (main_menu.gd:899-911) clears `_quit_armed_digest` up front; on success
  `_refresh_pending_banner()` sees an empty record (store `_acknowledge` at
  pending_result_store.gd:238-245 sets `_record = {}`) and resets the digest and
  button text (main_menu.gd:867-869).
- Cleared by race_world: `PendingResults.retry` success in
  race_world.gd:2113 clears the store record; the menu is not alive then, and the
  return path is `change_scene_to_file(MAIN_MENU_SCENE)` (race_world.gd:2962, 2991),
  so a fresh menu instance starts with `_quit_armed_digest = ""` and gets the
  correct text from `_build_pending_controls` -> `_refresh_pending_banner`
  (main_menu.gd:848-850). No stale armed state survives a reload.
- Different digest: the store rejects a second `register` while pending
  (pending_result_store.gd:118-121), so the digest cannot silently change while the
  menu is shown; a genuinely different digest would simply re-arm (`!=` at 1242),
  which is the safe direction.
- Stuck guard: with a pending record the second press always reaches
  `get_tree().quit()`; with no record the empty digest short-circuits to `quit()`.
  Even a hypothetical stale `_quit_armed_digest` with no record cannot block quit.

## (2) Button text after reload / Guest / hidden banner

- Scene reload: fresh instance; `_ready` -> `_refresh_pending_banner` sets
  `PENDING_QUIT_CONFIRM_TEXT` iff armed (main_menu.gd:884-885). Correct.
- Guest mode: switching to slot 0 is never refused (`_refuse_slot_change`,
  main_menu.gd:319) and does not touch quit state; the pending box stays visible in
  Guest mode (banner visibility depends only on the record, main_menu.gd:865-866),
  so the warning text stays on screen. The armed digest matches the unchanged
  record, so text and behavior stay consistent. Guest retry success still reaches
  `_refresh_pending_banner` (main_menu.gd:907-910). Correct.
- Hidden banner: the only early return is `_pending_box == null`
  (main_menu.gd:862-863), which cannot hold while the Quit button is pressable
  (built in `_ready` via `_build_pending_controls`). When the banner hides because
  the record is empty, lines 867-869 reset both state and text. Correct.

## (3) Interaction with two-press Discard

Symmetric and safe. Arming quit resets `_pending_discard_armed` (main_menu.gd:1244);
Discard, Retry, Export and `_refuse_while_pending` all reset `_quit_armed_digest`
(892-893, 899-900, 913-914, 926). Both armings key on the same
`candidate_digest`, and `_refresh_pending_banner` renders each button's state from
its digest (882-885), so a stale arm cannot survive a banner redraw. Minor UX note:
the quit warning does not mention that a Discard confirmation was reset, but the
discard button text visibly reverts to "Discard Result", so the state is discoverable.

## (4) GDScript 4.7 correctness

No issues. Typed consts, ternary text assignment, `Dictionary.is_empty()`,
`String.is_empty()`, `pending_digest()` returning `str(_record.get(...))` are all
valid Godot 4 GDScript. The handler calls `grab_focus()` on a node that is always
in the tree. The comment above the handler documents the WM-close limit as claimed
(main_menu.gd:1237-1239); no `NOTIFICATION_WM_CLOSE_REQUEST` handling exists, and
that is the declared, intentional limit — the OS window close still loses a pending
result.

## (5) Test

- Mechanism is sound: the checks after `menu._on_quit_pressed()` run synchronously
  in the same frame, before Godot's deferred `quit()` takes effect, and `_finish`'s
  `quit(1)` overrides the earlier `quit(0)` code. On the old handler the
  "asks for confirmation" and banner checks fail, so the run exits non-zero.
- Caveat (minor): the archived red run (logs/red.log, 12:02) shows
  `checks:4, failed:1` — only "first Quit press asks for confirmation" failing —
  but the final test (fix.diff, mtime 12:04:31) would also fail the banner check on
  old code (expected 2 of 4 failures). The red evidence appears to come from an
  earlier test draft, not the committed test. The green run (logs/green.log,
  checks:8, pass) and deliberate run (checks:9, deliberate probe failing) match the
  committed test. I have not rerun Godot myself (per instructions); the red claim
  would be airtight if re-recorded against base with the final test.
- The green path is 8 checks against `MIN_CHECKS := 8` — exactly at the floor, so
  any silently skipped check fails the run. Good.
- Not covered (minor, acceptable): the actual second-press quit (would end the
  process), and failed-retry re-arming.

## Summary

No important findings: no data-loss path, no stuck or bypassable guard, text state
is derived from the armed digest on every redraw, and the Discard interaction is
symmetric. Minor items: stale red-run evidence, and the unintercepted window close
(documented) remains the one way to lose a pending result silently.
