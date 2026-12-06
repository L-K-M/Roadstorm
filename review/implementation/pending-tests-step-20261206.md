# Independent review: pending-result test additions

Scope: read-only review of `work/agents/pending-tests/fix.diff` and patched snapshot against base `759ff26`. No Godot, builds, network, agents, or other file changes were used. Line numbers below refer to the patched snapshot.

## Important findings

1. **The Time Attack case can skip every post-lap check without failing.** `tests/save/test_pending_result.gd:383-393` loads `base`, but never checks `base.ok`; the start check at line 390 also omits it, and the early-return guard at lines 391-393 silently returns when the initial profile save failed. Stock Time Attack can still start after a generic save failure because `src/boot/main_menu.gd:1121-1151` does not require `_has_valid_profile`, and `src/boot/main_menu.gd:1186-1198` binds the default profile/session anyway. The suite would still have 129 checks, above `MIN_CHECKS`, and could report pass with all new Time Attack behavior unexercised. Add an explicit pre-race save check and include `base.ok` in the start assertion or failure path.

2. **Ghost cleanup is conditional on the pending candidate and is not isolation-safe.** `tests/save/test_pending_result.gd:402-411` derives `ghost_path` only from the pending record, then lines 432-433 remove it only if nonempty. In the supplied no-pending mutant, the ghost write at `src/presentation/race_world.gd:2177-2185` still occurs, but `record` is empty, so the blob under fixed `user://ghosts/` is left outside `_user_root`. Early returns or runtime errors before cleanup also leak it. Conversely, a pre-existing content-addressed blob is accepted by `TimeAttackGhostStore.save()` and then unconditionally deleted by this test. Canonical CI invokes tests without a private `HOME`/`XDG_DATA_HOME` (`tools/ci/ci.sh:1445`, `tools/ci/lib/common.sh:453-477`). Snapshot and restore the ghost directory, remove only files created by this case, and perform cleanup from `_run` finalization.

## Minor findings

3. **The garage no-write assertion does not exercise a valid garage candidate.** `tests/save/test_pending_result.gd:488-491` passes an unchanged profile with the saved generation. Without the pending gate, `ProfileStore.save()` rejects it for `generation_regression` before any write (`src/save/profile_store.gd:321-322`), so the hash assertion could pass for the wrong reason. The status assertion does catch the supplied mutant, but a real `GarageLoadout.select_paint()` candidate with generation + 1 would prove that an otherwise valid garage save is blocked.

4. **The Time Attack checks count records and ghosts but do not prove they are associated.** `tests/save/test_pending_result.gd:406-410` and `:425-427` verify one entry of each kind and a valid blob, but not that the sole record key equals the sole ghost-index key, nor that the published profile equals the frozen candidate. A mismatched key would pass while ghost playback could not find the record. Compare key sets and canonical candidate text.

## Verification notes

- Once the case runs, line 401 makes a lap that never completes fail loudly; the replay checks call both `rematch()` and the input paths.
- On the normal path, Retry Save clears static pending state before `_store_contract()`, and the Time Attack scene is closed at line 431.
- No Godot 4.7/GDScript correctness issue was found statically; the supplied runtime logs contain no script or parse errors.
- The deterministic tick loops and 73 s local runtime against a 300 s timeout leave about 4.1x margin; no likely CI timeout was identified.
