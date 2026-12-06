# Slot-guard r2 scoped recheck

Static review only. No Godot, build, network, agents, or sessions were used. Paths are relative to `work/agents/slot-guard/source/`.

## Result

No important or minor defects found in the scoped revision. Important 1 and Important 2 are fixed for the examined save, promotion follow-up, interrupted-rotation, and quarantine paths. The decline of Important 3 is factually correct. No new important finding remains.

## Important 1: backup staging

- `_staging_refusal()` reads both `primary + ".tmp"` and `backup + ".tmp"` through the same identity/generation/conflict/readability guard (`src/save/profile_store.gd:375-380`).
- `save()` invokes it before `write_bundle()` can delete either file (`src/save/profile_store.gd:340-345`; deletion at `src/save/profile_store.gd:64-67`).
- Quarantine invokes the same guard before moving either active slot (`src/save/profile_store.gd:233-251`), so a refusal leaves primary, backup, and both staging files untouched.
- A normal interrupted rotation leaves `backup.tmp` containing the current primary. After rotation, that copy canonically matches `superseded`, so it remains accepted (`src/save/profile_store.gd:400-406`). The new control exercises exactly this state (`tests/save/test_profile_slot_guard.gd:365-370`).
- Temp-promotion follow-ups retain a staging copy equal to the newly published primary and therefore match the superseded baseline. Backup-promotion follow-ups likewise retain a backup equal to that baseline. Both remain accepted; existing controls cover them (`tests/save/test_profile_slot_guard.gd:322-341`).
- `ProfileSession.create_new_profile_after_quarantine()` preserves an invalid active temp before calling the store (`src/save/profile_session.gd:149-158`, `src/save/profile_session.gd:188-200`), so the new staging guard does not block the legitimate temp-only crash flow. A valid temp instead prevents entering quarantine during recovery.
- New direct-store and direct-quarantine tests assert exact refusal codes, zero writes, and unchanged bytes (`tests/save/test_profile_slot_guard.gd:234-259`).

## Important 2: foreign valid primary

- The valid-primary branch now rejects a candidate whose identity differs from the saved primary before generation checks or publication (`src/save/profile_store.gd:316-324`).
- The new regression asserts `IDENTITY_MISMATCH`, zero writes, and unchanged primary/absent backup (`tests/save/test_profile_slot_guard.gd:262-270`).
- No legitimate v1 migration regression is apparent: both migrated existing profiles and sealed candidates expose the same normalized `profile_id` before this comparison.

## Important 3 decline

The decline is correct. `FileSystem.read_file()` rejects an on-disk byte length above `MAX_TEXT_LENGTH` before decoding (`src/save/profile_store.gd:54-56`), so two-byte UTF-8 text cannot bypass that check. Invalid UTF-8 that expands during decoding is readable invalid data; `parse_profile()` rejects it (`src/save/profile_store.gd:162-165`), and recovery also classifies it invalid. Rotating over a readable-invalid backup is pre-existing policy, not the uninspectable-byte loss previously reported. The stated consistency concern is valid: recovery can report a valid primary writable while the save guard treats the invalid backup as disposable.

## Minor 1 and async menu test

- Menu load now routes `SLOT_UNREADABLE` through `_refuse_writes()` (`src/boot/main_menu.gd:370-371`). Leaving staging `GENERATION_REGRESSION` retryable is consistent with the coordinator's decision.
- The test now defers `_run()` until the SceneTree can await frames (`tests/save/test_profile_slot_guard.gd:46-80`). The menu is added to the tree before awaiting, its synchronous `_ready()` has completed, and `current_scene` is cleared before freeing it (`tests/save/test_profile_slot_guard.gd:381-398`). The extra timer allows deferred cleanup before scratch removal. I found no new async lifecycle defect by inspection.
- Exact-code assertions now cover the principal negative cases (`tests/save/test_profile_slot_guard.gd:165-181`, `tests/save/test_profile_slot_guard.gd:201-231`).

Runtime behavior remains unverified because this recheck was expressly read-only.
