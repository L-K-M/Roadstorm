# Independent review: pending race-result retention

Scope: read-only review of `work/agents/pending-integrate/fix.diff` and the patched sources against `docs/TECHNICAL_DESIGN.md:155-159`. No Godot, builds, network, agents, or other file changes were used.

## Important findings

1. **Retry can write the profile before proving that the frozen base is unchanged.** `PendingResultStore.retry()` calls `ProfileSession.load()` before reconciliation (`src/save/pending_result_store.gd:140-167`). `ProfileSession.load()` runs `SnapshotRecovery.recover()` (`src/save/profile_session.gd:52-71`), which can promote a newer temp/backup into primary and can write conflict markers/evidence (`src/save/snapshot_recovery.gd:210-258`). Therefore a retry against a newer or conflicting temp/backup can modify the profile and still return HOLD, contrary to the stated "writes only the exact frozen candidate over an unchanged base and otherwise holds" behavior. It can also turn a previously savable pending result into one that must be discarded. Use a non-writing inspection path for classification, or defer recovery writes until after the exact baseline/candidate decision. Add tests with newer temp, newer backup, and same-generation conflict snapshots; the current fault seam does not override `publish_recovered()` and the tests only change primary (`tests/save/test_pending_result.gd:228-287`, `373-411`).

2. **Menu recovery controls bypass the pending-result write block.** The Reload button calls `_load_profile()` directly (`src/boot/main_menu.gd:817-820`), conflict resolution calls `_session.resolve_conflict()` without a pending check (`src/boot/main_menu.gd:948-954`), and menu startup/slot selection also calls `_load_profile()` (`src/boot/main_menu.gd:139`, `324-367`). Those paths can promote or resolve profile snapshots while a result is pending, violating the requirement not to write the profile until resolution. This is reachable after a failed save leaves a conflict or recoverable temp/backup. Block these actions while pending, or make pending-time loads read-only; the existing test never invokes reload or conflict resolution with a pending result.

## Minor findings

3. **The test does not prove all requested regression areas.** It exercises Quick Race, Career round 1, Arcade Rush, Guest, Practice, primary-only changed-base holds, and replay guards (`tests/save/test_pending_result.gd:77-82`, `93-370`). It does not exercise a normal successful race save, Time Attack record/ghost retention, local exhibition availability, Career round 2 progression, garage-save blocking, or the recovery paths in finding 2. Those paths look correct by inspection, but remain unverified by this test.

4. **Discard confirmation is not disarmed by every unrelated action despite the comment.** `_pending_discard_armed` is described as disarmed by any other action (`src/boot/main_menu.gd:106`), but slot changes and garage toggles do not clear it (`src/boot/main_menu.gd:288-305`, `540-546`). The confirmation label remains visible, so this is minor, but centralizing the reset would match the intended two-press behavior.

## Other observations

- No double-application path was found in the reviewed exact-candidate reconciliation: retry acknowledges only an exact candidate match or publishes the exact candidate over an exact baseline (`src/save/pending_result_store.gd:154-167`, `228-244`).
- The results UI and wallet snapshot are not advanced on failed publication, and keyboard/gamepad/button replays route through the pending guard (`src/presentation/race_world.gd:2045-2063`, `2144-2191`, `2483-2499`, `2844-2858`).
- Static review found no obvious Godot 4.7 issues with the static variables, preload constants, nested result class, or typing. Runtime parsing and tests were not run per instructions.
