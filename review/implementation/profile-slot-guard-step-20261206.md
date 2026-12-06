# Independent slot-guard review

Static review only. No Godot, build, network, agents, or sessions were used. Paths below are relative to `work/agents/slot-guard/source/`. The supplied full sources match `fix.diff` for the changed production files.

## Findings

### Important 1: `backup_path + ".tmp"` is still deleted without inspection

`ProfileStore.save()` inspects the backup and primary staging file, but never inspects the backup staging file (`src/save/profile_store.gd:317`, `src/save/profile_store.gd:338`). Nevertheless, `write_bundle()` unconditionally removes `backup_path + ".tmp"` before writing (`src/save/profile_store.gd:64-67`).

Concrete failure: primary generation 1, backup generation 1, and `profile.json.bak.tmp` containing a valid generation 2 or another identity. Saving generation 2 succeeds and deletes those bytes. An unreadable or oversized backup staging file is deleted too. This also affects first saves with no primary/backup and `ProfileSession.create_new_profile_after_quarantine()`, which ultimately calls the same writer (`src/save/profile_session.gd:153-158`; `src/save/profile_store.gd:248`). Recovery cannot protect this file because it reads only the three active slots (`src/save/snapshot_recovery.gd:143-150`).

The new regression suite never creates or snapshots `backup + ".tmp"`; its temp cases cover only `primary + ".tmp"` (`tests/save/test_profile_slot_guard.gd:192-222`).

### Important 2: Direct saves replace a valid primary belonging to another identity

The new identity check applies only to retained backup/staging snapshots (`src/save/profile_store.gd:383-384`). The valid-primary branch checks generation but never compares `existing.profile["profile_id"]` with the candidate identity (`src/save/profile_store.gd:313-320`).

Concrete failure: primary contains valid `player_two` generation 1, backup is absent, and direct `Store.save(player_one generation 2, ...)` succeeds. The other-identity primary is replaced and rotated into backup. `ProfileSession` prevents this through its own identity checks, but the explicitly requested direct `ProfileStore.save()` path does not. The test's other-identity case places the foreign profile in backup, not primary (`tests/save/test_profile_slot_guard.gd:157-173`).

### Important 3: Multibyte oversized backup bytes bypass the oversized refusal and are overwritten

`FileSystem.read_file()` bounds only the file's byte length before decoding (`src/save/profile_store.gd:54-59`). A file of `MAX_TEXT_LENGTH` two-byte UTF-8 characters has a byte length below the limit, so it returns `OK` while its decoded text is over twice the byte bound. `parse_profile()` then rejects it as `FILE_TOO_LARGE` (`src/save/profile_store.gd:162-165`), but `_replaceable_slot_refusal()` treats every parse failure as a disposable invalid leftover (`src/save/profile_store.gd:380-382`). The subsequent rotation overwrites that backup (`src/save/profile_store.gd:317-341`).

Thus the oversized-backup guarantee covers ASCII files only. The tests use `"x".repeat(...)` exclusively (`tests/save/test_profile_slot_guard.gd:99`, `tests/save/test_profile_slot_guard.gd:181`, `tests/save/test_profile_slot_guard.gd:200`). The helper should distinguish an in-band parse failure from `retained.code == FILE_TOO_LARGE`, and the reader should enforce the bound on encoded bytes/read errors as well.

### Minor 1: New refusal codes are not consistently propagated as read-only

`ProfileStore.save()` can now return `GENERATION_REGRESSION` for a newer primary staging file (`src/save/profile_store.gd:387-388`), but `ProfileSession._failure()` does not mark that code read-only (`src/save/profile_session.gd:286-288`). The menu's save, garage, and career handlers only enter `_refuse_writes()` for their enumerated codes (`src/boot/main_menu.gd:523-524`, `src/boot/main_menu.gd:751-752`, `src/boot/main_menu.gd:866-869`). After this failure the UI can still present the profile as writable although every retry refuses until reload/recovery.

Conversely, `Recovery.SLOT_UNREADABLE` is produced on load (`src/save/snapshot_recovery.gd:174-176`) but is omitted from the menu's load-time read-only branch (`src/boot/main_menu.gd:370-381`). It falls into the generic corrupt-profile message rather than the intended unreadable-slot/read-only state. No byte loss follows, but the new result contract is handled inconsistently.

### Minor 2: Most negative tests assert refusal, not the claimed guard/result

The newer/conflicting/foreign backup and temp cases assert only `not saved.ok`, zero writes, and unchanged bytes (`tests/save/test_profile_slot_guard.gd:171-173`, `tests/save/test_profile_slot_guard.gd:187-189`, `tests/save/test_profile_slot_guard.gd:213-215`). Those are useful safety assertions, but an unrelated earlier refusal would also pass. Exact code assertions, at least for `GENERATION_REGRESSION`, `CONFLICT`, and `IDENTITY_MISMATCH`, would prove that each intended guard was reached. The constructed cases do reach those guards by inspection; I found no current false-positive control among them.

## Regression and correctness assessment

- The originally reproduced unreadable-backup session case and direct newer/conflicting backup case are addressed for the three active slots. The `backup == primary + ".tmp"` family is rejected before I/O (`src/save/profile_store.gd:353-365`).
- No additional legitimate-state refusal was found for temp/backup promotion follow-ups, interrupted `write_bundle()` states, ordinary first saves, or v1 migration. The canonical comparison permits identical promoted copies to remain in staging/backup (`src/save/profile_store.gd:389-391`). Existing runtime/save suites cover first save, v1, and injected publication failures; the new suite itself does not.
- Guest bypasses `ProfileSession` entirely (`src/boot/main_menu.gd:301-320`), so these changes do not alter Guest behavior.
- I found no Godot 4.7 typing defect in the added lambdas, typed `Array[String]` accumulation, constant array/default argument, or nullable `Result` returns.
- `resolve_conflict()` retains unreadable non-conflict slots rather than publishing over them in the examined paths; its evidence validation and loser moves remain bound to the marker.
- Important findings remain. The regression suite is auto-discovered by `tools/ci/ci.sh:1378-1401`, but it cannot detect Important 1 or 3, and its identity coverage omits Important 2.
