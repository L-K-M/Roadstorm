# Independent review: backup evidence preservation (fix.diff, d85e97e follow-up)

Scope: `work/agents/backup-evidence/fix.diff` against patched sources in
`work/agents/backup-evidence/source/`. All citations are to that tree.
No files modified; no Godot, builds, network, or agents used.

## Verdict

No important findings. The change preserves the evidence it claims to, refuses
where it cannot, and I found no path where backup or other slot bytes are
destroyed that were not already destroyed (or refused) before this diff.
Findings below are minor.

## 1. Data-loss paths examined

- Rename failure (`_move_aside`, profile_store.gd:408-415): returns "" and save
  is refused with QUARANTINE_FAILED at profile_store.gd:353-354; bytes stay in
  place. Safe.
- Write failure after the move (profile_store.gd:356-358): restore renames the
  displaced file back only when `backup_path` is absent. If `write_bundle()`
  recreated `backup_path` (failure after the backup rotation rename,
  profile_store.gd:78-84), the junk stays at `displaced` and the failure
  message names it (profile_store.gd:358). No loss; but see minor M1.
- Promotion over an oversized backup (snapshot_recovery.gd): an oversized slot
  is never `valid` (snapshot_recovery.gd:154-169), so it cannot be selected.
  Automatic promotion (TEMP selected) calls `_preserve_promotion_evidence`,
  which refuses any present slot whose read_code is not OK
  (snapshot_recovery.gd:449-450). `resolve_conflict` refuses an oversized
  expected slot before publication (snapshot_recovery.gd:326-328). Nothing
  rotates over oversized bytes.
- Direct callers without a lease: the backup is read at profile_store.gd:324
  and renamed at profile_store.gd:352. A concurrent writer can insert newer
  valid bytes into the backup in that window; they are displaced (preserved)
  rather than destroyed. Pre-diff code computed the refusal from the same stale
  read and then rotated, which could destroy newer bytes. Strictly better; the
  lease requirement (snapshot_recovery.gd:4-5) still governs correctness of the
  generation chain, unchanged.
- `.corrupt-<hex>` siblings are never deleted by any product flow (only
  created at profile_store.gd:224, 262, 410 and profile_session.gd:196), so
  displaced evidence is not later cleaned away.

## 2. Regression scan

- Normal rotation with a valid superseded backup: unchanged refusal logic
  (profile_store.gd:326-330, 421-439); covered by `_controls`
  (test lines ~340-397).
- Recovery promotion: `_preserve_promotion_evidence` and `publish_recovered`
  untouched.
- Quarantine fallback and v1 migration: `displace_backup` is only set in the
  valid-existing-primary branch (profile_store.gd:303, 325); the
  accept_recovered_primary and NOT_FOUND-primary branches are untouched. An
  oversized backup with absent primary still refuses READ_FAILED
  (profile_store.gd:341-342), which is correct: the backup is then the only
  copy.
- Guest: menu Guest path is memory-only (main_menu.gd:303-316); diff does not
  touch it.
- Unreadable (read_failed) backups: still refused before any move
  (profile_store.gd:400-406 excludes READ_FAILED; 326-330 keeps the refusal),
  matching the stated intent.

## 3. GDScript correctness (Godot 4.7)

- `Crypto.new().generate_random_bytes(8).hex_encode()` (profile_store.gd:410):
  valid; PackedByteArray.hex_encode() exists in 4.x.
- `DirAccess.rename_absolute`, `DirAccess.dir_exists_absolute`,
  `FileAccess.file_exists` are real static 4.x APIs.
- Loop-body `var primary :=` redeclared after the loop in
  `_store_displaced_backup` is legal block scoping in GDScript 2.0.
- Typed assignment `var code: String = read_result.get("code", "")` is safe for
  the seam's always-String codes.

## 4. Test-claim audit (tests/save/test_profile_slot_guard.gd)

Proven: displacement of oversized and parse-invalid backups through Session
(lines 110-123) and Store (lines 203-214) with byte-exact quarantine content;
unreadable backup refusal with no bytes moved (lines 189-200); restore of the
displaced file after a write failure, including sibling inventory (lines
217-228); menu read-only flow for an unreadable backup end to end (lines
400-425); SnapshotRecovery no longer read-only for an oversized backup
(`loaded.ok and loaded.writable`, line 119).

Not covered (minor):
- The restore branch where `write_bundle()` recreated `backup_path` before
  failing (profile_store.gd:357 skip-arm): the test's `fail_writes` fails
  before any write, so only the rename-back arm is exercised.
- The recovery-promotion refusal for an oversized backup now returns
  QUARANTINE_FAILED instead of slot_unreadable (snapshot_recovery.gd:449-450):
  a behavior change in an edge path with no test.

## Minor findings

- M1. On WRITE_FAILED with an unrestorable displaced file, the kept path is
  only in `message` (profile_store.gd:358); it is not appended to
  `quarantined_paths` (append happens only on success, profile_store.gd:360-361),
  and Session drops `saved.quarantined_paths` on failure
  (profile_session.gd:116). Programmatic consumers cannot locate the evidence;
  bytes are safe.
- M2. `_move_aside` and the restore check use FileAccess/DirAccess/Crypto
  directly (profile_store.gd:357, 408-415), bypassing the fs seam; mock seams
  cannot intercept or inject failures there. Tests pass only because Seam
  extends the real FileSystem.
- M3. Oversized backup with an invalid/absent primary and a valid TEMP still
  blocks the user (load refused; menu shows the generic "Profile refused ...
  corrupt profile is never deleted" branch, main_menu.gd:379-381, instead of
  the more actionable read-only message). Same stuck-ness as before, different
  code and weaker message. Asymmetry: an oversized *backup* is displaced by
  save, but an oversized *staging* file still refuses saves outright
  (profile_store.gd:425-426, unchanged from d85e97e).
- M4. `_move_aside` gives up on the first rename failure instead of retrying
  with a fresh name (profile_store.gd:413); the 8-attempt loop only retries on
  a pre-existing destination. Fails safe.
- M5. Menu-level coverage for the newly writable oversized-backup case was
  replaced by an unreadable case; the oversized path is covered only at
  Session/Store level (menu delegates to Session, so acceptable).

## Conclusion

The fix does what it claims: oversized and parse-invalid backups are moved to a
unique sibling before rotation, restored or reported on failure, unreadable
backups remain refused, and SnapshotRecovery promotion refuses rather than
rotates over oversized bytes. Nothing important remains; M1-M5 are polish.
