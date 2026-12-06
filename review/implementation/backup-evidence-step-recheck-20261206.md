# Scoped recheck: backup evidence quarantine

Static read-only recheck of `work/agents/backup-evidence/fix-r2.diff` and its sources. No Godot, builds, tests, network, agents, or `HOME` changes were used. Only this report was written.

## Findings

- **Important: fixed.** On write failure, `ProfileStore.save()` no longer renames the displaced backup back. It returns `WRITE_FAILED`, retains the bytes at the displaced path, appends that path to `quarantined_paths`, and includes it in the message (`work/agents/backup-evidence/source/src/save/profile_store.gd:355-363`). Because the failure branch performs no rename to `backup_path`, a backup recreated by another writer cannot be replaced by this path.
- **Important: no new data-loss issue found.** Successful rotation still reports the retained evidence (`work/agents/backup-evidence/source/src/save/profile_store.gd:364-366`). Unreadable backups still refuse before any move or write (`work/agents/backup-evidence/source/src/save/profile_store.gd:324-329,404-408,425-444`), and promotion still refuses unreadable or oversized evidence before publication (`work/agents/backup-evidence/source/src/save/snapshot_recovery.gd:441-453`).
- **Important: no new regression found in normal flow.** Valid backups still pass through the existing replaceability checks (`work/agents/backup-evidence/source/src/save/profile_store.gd:327,425-444`), while oversized or invalid backups are retained rather than overwritten (`work/agents/backup-evidence/source/src/save/profile_store.gd:350-366`).
- **Minor: none newly identified in this scope.** The previously declined minor findings were not reopened.

## Test evidence

`_store_displaced_backup()` forces `write_bundle()` to fail after displacement and asserts `WRITE_FAILED`, exact retained bytes, the displaced path in both `quarantined_paths` and the message, an unchanged primary, no recreated backup, and a writable reload (`work/agents/backup-evidence/source/tests/save/test_profile_slot_guard.gd:215-229`). This regression test would fail the prior restore behavior. It does not deterministically race a recreated backup, but the revised code contains no restore operation to overwrite one.

## Verdict

The prior important issue is fixed. No new important data-loss path or regression was found by static inspection. The updated test covers the removed restore behavior and retained-evidence diagnostics; it was not executed under this scope.
