# Independent review: backup evidence quarantine

Static review of `work/agents/backup-evidence/fix.diff` and the patched sources. No Godot, builds, tests, network, agents, or `HOME` changes were used. Only this report was written.

## Important findings

1. **Rollback can overwrite a backup recreated after the guard.** `src/save/profile_store.gd:356-359` checks `FileAccess.file_exists(backup_path)` and then calls `DirAccess.rename_absolute(displaced, backup_path)`. On POSIX/macOS, rename replaces an existing destination, so another writer can create `backup_path` between those operations and have its bytes deleted. `ProfileSession` excludes cooperating writers with its lease, but `ProfileStore.save()` is also directly callable and neither takes nor validates a lease (`src/save/profile_store.gd:288`), so the new rollback introduces a data-loss race for that API. The test at `tests/save/test_profile_slot_guard.gd:215-225` only fails before `write_bundle()` writes anything; it does not exercise recreation or this race. Use an atomic no-replace restore, require exclusive ownership, or retain the quarantine instead of restoring when ownership cannot be proven.

## Minor findings

1. **Quarantine bypasses the accepted filesystem seam.** `_move_aside()` uses global `FileAccess`/`DirAccess` (`src/save/profile_store.gd:408-414`) rather than `fs`, although `_valid_seam()` accepts any `RefCounted` providing only `read_file()` and `write_bundle()` (`src/save/profile_store.gd:443-444`). A direct memory/mock seam with an invalid backup now fails `QUARANTINE_FAILED` instead of using its `write_bundle()`; the existing `MemoryFileSystem` shape at `tools/save_lab/profile_save_checks.gd:42-59` demonstrates the accepted contract. Production real-filesystem flows are unaffected.
2. **Failure diagnostics omit the retained path.** If `write_bundle()` fails after recreating the backup, the displaced path appears only in `message` (`src/save/profile_store.gd:356-359`); `quarantined_paths` is appended only on success (`src/save/profile_store.gd:360-361`). `ProfileSession.save()` also drops `saved.quarantined_paths` on failure (`src/save/profile_session.gd:114-117`). The bytes remain retained, but structured diagnostics are incomplete.
3. **Valid backups are parsed twice.** `_is_invalid_evidence()` parses every readable backup (`src/save/profile_store.gd:400-404`), then `_replaceable_slot_refusal()` parses valid backups again (`src/save/profile_store.gd:429`). This is a minor CPU/allocation regression for normal saves of up to 1 MiB.
4. **The new test does not prove every claim.** It proves successful preservation and rotation for oversized/invalid backups (`tests/save/test_profile_slot_guard.gd:107-123,205-214`), unreadable refusal, ordinary controls, and pre-write rollback. It does not cover rename failure, failure after backup recreation, no-reread or collision behavior, promotion with an oversized backup, direct-caller concurrency, or v1/Guest combined with quarantine. Existing suites cover ordinary v1 migration (`tools/save_lab/profile_save_checks.gd:357-392`) and Guest behavior (`src/boot/main_menu.gd:292-320,834-837`), not those combinations.

## Verified behavior

- Unreadable backups remain refused before any move or write (`src/save/profile_store.gd:324-329,400-404`; `tests/save/test_profile_slot_guard.gd:191-202`).
- In a single-writer flow, rename failure leaves the backup in place; pre-write failure restores it; failure after backup rotation leaves the invalid bytes at the displaced path; success reports that path (`src/save/profile_store.gd:350-361`).
- Recovery promotion cannot rotate over an oversized backup. A selected primary returns without promotion (`src/save/snapshot_recovery.gd:238-240`); otherwise `_preserve_promotion_evidence()` rejects the non-OK backup before publication (`src/save/snapshot_recovery.gd:241-249,441-455`). Conflict promotion passes empty `old_text`, so it does not rotate the backup (`src/save/snapshot_recovery.gd:367-370`).
- Normal rotation remains intact. v1 still migrates through `parse_profile()` (`src/save/profile_store.gd:162-170`), and Guest returns before any session save (`src/boot/main_menu.gd:292-320,834-837`).
- No obvious Godot 4.7 GDScript correctness issue was found: `Crypto.new()`, `PackedByteArray.hex_encode()`, and the static `FileAccess`/`DirAccess` calls are valid. This was not compiler-verified because engine execution was prohibited.

## Verdict

One important data-loss race remains for direct or non-cooperating writers in the new rollback path. Apart from that, the scoped single-writer behavior is sound.
