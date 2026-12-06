# Backup evidence before rotation

Follow-up to [the profile slot guard](profile-slot-guard-20261206.md). A save
rotates the previous primary over the backup. Before this change, a readable
but invalid backup was overwritten without a copy, and an oversized backup
made the whole profile read-only until the file was moved by hand.

`ProfileStore.save()` now renames an oversized or readable-invalid backup to a
new unique sibling, `<backup>.corrupt-<random hex>`, immediately before
publication and after every refusal check has passed. The bytes are not read
again or rewritten. The new path is reported in `quarantined_paths`. If
publication then fails, the moved file stays where it is and the failure reports
its path; renaming it back could replace a backup another program created
meanwhile. A rename failure refuses the save. `SnapshotRecovery` no longer treats an oversized backup as
read-only. A backup whose read fails is still refused, because its content is
unknown and could be the newest generation.

## Verification

Pinned Godot `4.7.2.stable.official.ed1daf0bf`, headless, private snapshot
of `d85e97e`:

- `tests/save/test_profile_slot_guard.gd` was updated first. On the old code it
  failed 8 of 111 checks, all in the new oversized and invalid backup cases.
  The final version passes 113 of 113 with no engine errors or warnings, and
  the deliberate-failure flag exits 1. It covers session and direct saves over
  oversized and invalid backups, byte-exact preserved copies, the reported
  copy and a writable reload after an injected publication failure, the
  unreadable backup refusal, and
  the menu's read-only state for an unreadable backup, cleared by reload.
- Save recovery 262/0, profile save 157/0, J40 runtime 110/0, menu profile
  44/0 and local profiles 51/0. The two profile save warnings and the menu
  anchor warning are pre-existing.

StepFun Step 5 and GLM 5.3 Flash reviewed the change independently. GLM found
no important issues. StepFun found that renaming the moved backup back after a
failed write could replace a backup created in between; the restore was
removed, and a scoped StepFun recheck confirmed the fix with no new issues.
Declined minor findings: the rename bypasses the filesystem seam, as the
existing quarantine code does; valid backups are parsed twice; a failed rename
is not retried under a new name. Reports are in `review/implementation/`.

## Limits

- Recovery promotion still refuses when an oversized backup would be
  displaced by a newer staging file; that path stays read-only.
- Renames are same-directory filesystem operations, not a power-loss
  guarantee. Another program can still change files between checks and
  writes; the lease covers cooperating game sessions only.
