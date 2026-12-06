# Quit guard recheck

Static read-only recheck of `fix-r2.diff` and the patched sources. No Godot, `HOME` changes, agents, network, or test execution. Source citations are under `work/agents/quit-guard/source/`.

## Important

None. The prior important issue is fixed: `_refuse_slot_change()` clears `_quit_armed_digest` before refreshing the banner (`src/boot/main_menu.gd:323-327`), so `_refresh_pending_banner()` restores `QUIT_TEXT` when the digest no longer matches (`src/boot/main_menu.gd:885-886`). This is the only production addition in r2.

## Minor

None in scope. The only assignment that arms Quit is the guarded first-press branch (`src/boot/main_menu.gd:1242-1248`): it requires a nonempty pending digest different from the arm, shows the loss warning and exact confirmation label, then returns. `get_tree().quit()` is reached only with no pending digest or the same warned digest (`src/boot/main_menu.gd:1243-1249`). Every other assignment clears the arm (`src/boot/main_menu.gd:324`, `:869`, `:894`, `:901`, `:915`, `:927`). The button connects only to that handler (`src/boot/main_menu.gd:156`); the documented WM-close limitation remains (`src/boot/main_menu.gd:1238-1240`).

## Test evidence

- Exact confirmation text is asserted after initial arming, post-export rearming, and post-refusal rearming (`tests/save/test_pending_quit_guard.gd:14`, `:48`, `:58`, `:62`); the loss banner is checked at `:49`.
- The refused slot switch must retain slot 1 and restore normal Quit text, then the next press must rearm (`tests/save/test_pending_quit_guard.gd:59-62`).
- The early-failure path calls `_finish()` (`tests/save/test_pending_quit_guard.gd:50-54`), which removes scratch state (`:77-81`); the deliberate-failure probe remains (`:68-69`).
- Retained logs show the base failing the label and banner checks (`work/agents/quit-guard/basejob/logs/red-final.log:4`), the fix passing 10 checks (`work/agents/quit-guard/logs/green.log:4`), and the deliberate probe failing as intended (`work/agents/quit-guard/logs/deliberate.log:4`). Those logs do not record shell exit statuses; none were rerun here.
- Not invoking the actual second press is acceptable because it requests process termination; the test proves rearming and stops first.
