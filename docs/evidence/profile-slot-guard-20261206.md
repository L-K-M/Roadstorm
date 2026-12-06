# Profile slot guard

A profile save could destroy profile bytes it had never inspected. The
coordinator reproduced three cases with disposable files on `ff63931`:

- With a valid primary and a backup whose read failed while it held a newer
  generation, `ProfileSession.load()` reported the profile writable and the
  next save replaced the backup, reporting success after one write.
- A direct `ProfileStore.save()` replaced a readable, newer valid backup.
- `ProfileStore.save()` accepted `backup_path == primary_path + ".tmp"` and
  the backup was deleted.

## Change

- `SnapshotRecovery.recover()` refuses with `slot_unreadable` when any of the
  primary, staging or backup reads fails for a reason other than absence or
  the size bound. This happens before selection, conflict markers or
  promotion. An oversized backup also blocks a writable result, because every
  save rotates over the backup. The result is read-only and nothing is
  written.
- `ProfileStore.save()` inspects the backup before rotating over it, and both
  staging files (`primary.tmp`, `backup.tmp`) before `write_bundle()` deletes
  them. It refuses unreadable or oversized bytes, a newer generation, different
  data at the same generation, and another profile's snapshot. It also refuses
  a valid primary that belongs to another profile. Absent files, invalid
  leftovers and copies the saved profile already contains are still replaced.
  The quarantine path inspects both staging files the same way.
- The store, recovery and session reject path pairs whose names alias each
  other or a reserved working name (`.tmp`, `.publish.tmp`, the conflict
  marker and its staging file, `.lock`). Comparison uses `simplify_path()` and
  lowercasing. Links and alternate spellings of one directory are not
  detected.
- The menu treats a `slot_unreadable` load as read-only, naming the slot.
  "Reload latest" restores writing once the file reads normally or has been
  moved aside.

## Verification

All runs used the pinned Godot `4.7.2.stable.official.ed1daf0bf` on this Mac,
headless, in a private snapshot with a unique application name.

- New CI-discovered test `tests/save/test_profile_slot_guard.gd`: 82 of 104
  checks failed on unchanged `ff63931` code with no script errors (the new code
  constants were replaced by their string values for that run), and 104 of 104
  passed on the fix with no engine errors or warnings. The deliberate-failure
  flag exits 1. On the old code the menu case also showed a save press
  changing the oversized backup's bytes. It covers
  session and direct-store refusals with exact codes, reads that fail between
  recovery and save, both staging files, path aliases, an end-to-end menu case,
  and controls for ordinary rotation, temp and backup promotion follow-ups, an
  oversized temp moved aside, superseded and partial staging leftovers, and an
  interrupted rotation copy.
- Existing suites on the final source: save recovery 262/0 (17 cases), profile
  save 157/0, J40 runtime 110/0, menu profile 44/0, local profiles 51/0,
  pending-result comparison 440/0, Career cup 158/0, garage 30/0, plus the
  record-mode guard, Guest binding and result, Career token and record-entry
  probes. Two expectations changed with the contract. The recovery lab's
  unreadable-backup case now expects `slot_unreadable` instead of
  `quarantine_failed`; it still fails closed with bytes retained. The profile
  save lab's worst-case save now uses a fresh path pair, because the store
  refuses to replace another profile's primary.
- Warnings: the profile save lab's two warnings come from intentional
  invalid-number fixtures and also appear on unchanged code. The menu profile
  lab logs an existing anchor warning. The Career token, record-entry and both
  Guest scene probes logged audio-related ObjectDB exit warnings (6 to 39
  objects). These runs did not select the Dummy audio driver, unlike the
  earlier warning-free repeats, and this change does not touch audio.
- The garage lab first failed on a rerun because the previous run's fixture
  profile was still in the private application directory; that lab expects
  its runner to supply a fresh one. It passed after those two fixture files
  were removed. The Time Attack ghost store lab was not run because it
  requires its own runner; that store is unchanged.

Unreadable reads are injected through the filesystem seam; oversized files
are real. No platform permission error, Windows sharing violation or network
filesystem was exercised.

## Reviews

StepFun Step 5 and GLM 5.3 Flash reviewed the first revision independently.
GLM found no important issues. StepFun found three: the backup staging file
was still deleted uninspected, and a direct save replaced another profile's
valid primary. Both were fixed. Its third finding, that multibyte text could
bypass the size bound, was declined: a file of that many two-byte characters
exceeds the byte bound on disk and is refused, and text that grows only through
invalid UTF-8 replacement is readable invalid data. A scoped StepFun recheck of
the revision found no remaining defects and confirmed that decline. GLM did not
review the revision. The reports are in `review/implementation/`.

## Limits and follow-ups

- A readable but invalid backup is still replaced by rotation without being
  kept as evidence, as before this change. Moving invalid or oversized backups
  aside before rotation, as the session already does for the staging file,
  would keep evidence and avoid the new read-only state for an oversized
  backup.
- An oversized backup now leaves the profile read-only until the file is moved.
  Only foreign data can produce one; the store never writes over the bound.
- Both items above were addressed later the same day; see
  [backup evidence](backup-evidence-20261206.md).
- Checks and writes are separate steps. The lease excludes cooperating game
  sessions only; another program can still change files in between.
- A direct first save beside a complete valid `primary.tmp` is refused even
  when that file equals the candidate. Sessions promote such a file on load.
- Pending-result retention, event leases and full game validation remain open.
