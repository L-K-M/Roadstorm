# Quit guard review

Static read-only review of `work/agents/quit-guard/fix.diff`, the patched source, base source, test, and retained logs. No Godot, builds, network, or agents were used.

## Important

1. **A pending-blocked profile switch does not disarm Quit.** `src/boot/main_menu.gd:318-327` refuses switching to another saved profile while a result is pending, but unlike `_refuse_while_pending()` at `src/boot/main_menu.gd:889-896`, it never clears `_quit_armed_digest`. After arming Quit, attempting that refused switch removes the banner note through `_refresh_pending_banner()` while leaving the button armed; the next Quit press exits. This violates the stated “blocked actions disarm it” behavior. Clear the digest in this refusal path and add a regression check.

## Minor

2. **The test does not prove all claimed behavior.** `tests/save/test_pending_quit_guard.gd:40-58` never presses Quit after rearming, so it does not prove the second press quits. It also omits Retry success, RaceWorld clearing the record, digest replacement, scene reload, Guest mode, hidden-banner behavior, and Discard-first disarm ordering. The confirmation checks at `tests/save/test_pending_quit_guard.gd:43` and `:53` assert only text inequality, not the exact confirmation label.
3. **The old-code failure path skips scratch cleanup.** The early return at `tests/save/test_pending_quit_guard.gd:45-49` bypasses removal at `:61-65`.

## Old-code control

The nonzero mechanism is structurally correct: the base handler requests `quit(0)`, then failed checks call `_finish()` and `quit(1)` before the frame ends (`tests/save/test_pending_quit_guard.gd:45-49`, `:69-72`). The retained `red.log` reports `pass:false`; it does not record the shell exit status. This was not executed during this review.

## Other inspected paths

Menu Retry success clears the arm before retrying and refreshes to normal text (`src/boot/main_menu.gd:898-910`). RaceWorld Retry clears the static record (`src/presentation/race_world.gd:2110-2122`), and returning creates a fresh menu whose banner build initializes normal Quit text (`src/boot/main_menu.gd:833-850`, `:861-885`). Digest changes re-arm rather than quit, Discard clears the Quit arm, and no GDScript correctness issue was found by inspection. The unintercepted WM close request remains the documented intentional limit (`src/boot/main_menu.gd:1237-1239`).
