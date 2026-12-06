# Scoped read-only recheck

Scope: `work/agents/pending-tests/fix-r2.diff` and the patched `work/agents/pending-tests/source/tests/save/test_pending_result.gd`. Static review only; no Godot, HOME changes, agents, network, or test execution. Line references below are to the patched snapshot.

## Important findings

- None. Prior issue 1 is fixed: the failed pre-run save is recorded at `tests/save/test_pending_result.gd:394`, and the guard at `:401-403` cannot return silently because that failure is already in `_failures`. Arcade Rush has the equivalent check and guard at `:348` and `:355-357`.
- Prior issue 2 is fixed: `_run` snapshots ghost filenames at `tests/save/test_pending_result.gd:88`, awaits the case, then removes only names absent from the snapshot at `:89-92`. This is independent of the pending record and runs after a normal early return. Existing blobs are preserved. The flat filename scan matches the store's content-addressed `user://ghosts/<sha256>.ghost` layout at `src/save/time_attack_ghost_store.gd:13-16`, and existing blobs are never overwritten at `:103-105`.

## Minor findings

- None in scope. The garage check now creates a real generation-incrementing paint candidate through `tests/save/test_pending_result.gd:504-507`; `select_paint()` changes paint and generation at `src/progression/loadout.gd:128-147`, so the refusal and unchanged-hash checks are not satisfied by an invalid no-op candidate. The record/ghost key equality at `tests/save/test_pending_result.gd:417-418` and exact frozen-candidate comparison at `:436` are also non-vacuous.
- No new ghost-isolation problem was found: cleanup is based on the before/after file set rather than pending data, and the mutant's no-pending path still reaches the same cleanup.

## Verification boundary

The coordinator-reported 145/145 pass, deliberate flag exit 1, pre-existing ghost survival, and mutant result of 16 failures with no ghost were not independently rerun.
