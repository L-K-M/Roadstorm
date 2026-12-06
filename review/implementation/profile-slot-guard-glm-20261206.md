# Slot-guard fix review (independent, read-only)

Scope: `work/agents/slot-guard/fix.diff` against patched sources in
`work/agents/slot-guard/source/` (profile_store.gd, snapshot_recovery.gd,
profile_session.gd, main_menu.gd) plus `tests/save/test_profile_slot_guard.gd`.
All line references are to the patched files. Nothing was executed or modified.

## Verdict

No important findings. The three reproduced defects (unreadable newer backup
overwritten by the next session save; direct save overwriting a readable newer
backup; `backup_path == primary_path + ".tmp"` deleted) are closed by the diff,
and I found no remaining path in `recover()`, `resolve_conflict()`,
`ProfileSession.save()`/`create_new_profile_after_quarantine()` or
`ProfileStore.save()`/`create_new_profile_after_quarantine()` where uninspected,
newer, conflicting or other-identity bytes are replaced or deleted. Six minor
findings and two accepted-risk notes below.

## Why the main paths are closed (verification notes)

- Session save re-runs `recover()` under a fresh lease
  (profile_session.gd:166-178); any primary/temp/backup read that is neither
  OK, not_found nor file_too_large now returns `slot_unreadable`, read-only,
  before selection, promotion or any write (snapshot_recovery.gd:174-176),
  which fixes defect (a). `ProfileSession._failure` maps it to read_only
  (profile_session.gd:288).
- Oversized backup blocks before selection (snapshot_recovery.gd:237-240);
  oversized primary/temp block promotion because
  `_preserve_promotion_evidence` refuses any displaced slot that is not
  read_code OK (snapshot_recovery.gd:534-549).
- Direct `ProfileStore.save` inspects the backup before rotation and refuses
  newer generations, same-generation payload conflicts and other identities
  (profile_store.gd:317-321, 372-391), fixing defect (b). The backup is
  inspected again at publication time, not trusted from the recovery pass
  (the seam-based late-read test proves the re-read happens).
- `path_pair_error` (profile_store.gd:353-365) rejects empty, equal or
  suffix-aliasing pairs (including case-folded and `./` spellings); it is
  applied in `save` (289), `create_new_profile_after_quarantine` (215),
  `recover` (129), `resolve_conflict` (280) and `ProfileSession._acquire`
  (profile_session.gd:248), fixing defect (c) and the promotion-staging,
  marker and `.lock` alias variants (RESERVED_SUFFIXES,
  snapshot_recovery.gd:32).
- `resolve_conflict` now honors a caller-supplied backup for both validation
  and the `paths` map (snapshot_recovery.gd:271-291); losers are moved to
  digest-bound evidence before publication, the winner is published first,
  and interrupted retries are covered by the marker/evidence revalidation
  (326-364, 560-599).
- Quarantine fallback still renames, never deletes
  (profile_store.gd:239-256, rollback 279-291), and the session wrapper only
  reaches it after an observed NO_VALID_SNAPSHOT/NOT_FOUND recovery with the
  temp preserved aside (profile_session.gd:205-239).
- `superseded` tracking (profile_store.gd:296, 312, 321, 330) makes the new
  staging check compare against the profile the candidate actually supersedes,
  so post-promotion saves still pass when the leftover temp is a byte-identical
  copy (controls at test lines 265-301; `publish_recovered` retains the temp,
  snapshot_recovery.gd:50-106).

## Minor findings

1. **write_bundle still deletes `backup_path + ".tmp"` uninspected** —
   profile_store.gd:66-67, 84-85. The new guard inspects only
   `primary_path + ".tmp"` (338). Under this codebase's own write ordering
   that staging twin can only ever hold the previous primary's text (written
   at profile_store.gd:68 before the backup rename), which a candidate that
   passed the primary/staging guards supersedes, so no loss is reachable
   in-system; but it contradicts the fix's stated principle that nothing
   uninspected is deleted, and an external or future writer could break the
   invariant. Suggest inspecting it with `_replaceable_slot_refusal` too, or
   documenting the invariant at the deletion site.
2. **Menu never treats `slot_unreadable` as read-only** — the code lists at
   main_menu.gd:370, 523, 688, 751, 866 omit `Recovery.SLOT_UNREADABLE`. A
   load falls into the generic branch (381) reporting "the corrupt profile is
   never deleted", which is misleading for an unreadable (not corrupt) slot,
   and saves fall into the retry-able branch (869) with the Save button left
   enabled. No data loss: every retry re-runs recovery under a lease and is
   refused (profile_session.gd:166-178), and race entry is blocked by
   `_profile_load_refused`. Add the code to the refuse lists for a correct
   status and a disabled Save button.
3. **First save beside a complete valid staging file is now permanently
   refused** — profile_store.gd:338-341 with `superseded = {}` gives baseline
   0, so any valid same-identity temp (generation >= 1) yields
   GENERATION_REGRESSION even when it is an interrupted copy of exactly this
   candidate. Direct-store only (the session promotes such a temp on load
   instead); the refusal is safe and the test asserts it deliberately (test
   line 218-223), but the user's only remedy is moving the file by hand. Worth
   a follow-up: allow replacement when the staging bytes equal the candidate.
4. **Case-folded alias check over-refuses on case-sensitive filesystems** —
   profile_store.gd:361 lowercases keys, so `profile.json.BAK` is refused as
   an alias of `profile.json.bak` on Linux although both files could exist.
   Documented in the comment (355-356); acceptable for the real callers, whose
   paths never differ in case.
5. **CONFLICT message wording is wrong for the same-generation case** —
   profile_store.gd:386-388 fires when `generation == baseline` and payloads
   differ, yet says "holds a different generation %d". Cosmetic, but it is the
   string shown to the user.
6. **Direct save rotation discards unparseable backup bytes without
   quarantine** — profile_store.gd:377-379 returns null (replaceable) for a
   backup that fails `parse_profile`, then rotation overwrites it. Recovery
   quarantines displaced invalid bytes as evidence
   (snapshot_recovery.gd:534-549); direct save does not. Torn writes cannot
   produce such a file through this code (staging + rename), so the bytes are
   external-corruption debris; still an asymmetry worth closing if direct
   saves are ever reused elsewhere.

## Accepted-risk notes (pre-existing or by design, verified not new)

- `save()` with `accept_recovered_primary` over an oversized primary replaces
  bytes it cannot inspect (profile_store.gd:301-313). This is the documented
  "judged invalid within the store bound" policy, requires explicit
  acceptance after load() discloses it, and predates the diff.
- Inspection-to-publication is a TOCTOU window in direct `Store.save` calls,
  which hold no lease; the single-writer assumption is documented and the
  session path is lease-protected.
- `user://` vs globalized spellings and symlinks are not detected by
  `path_pair_error` (documented at profile_store.gd:355-356).

## GDScript correctness (Godot 4.7)

No defects found. Checked specifically: `-> Result` functions returning
`null` are valid (object types are nullable; profile_store.gd:372);
`reserved_suffixes: Array = [STAGING_SUFFIX]` default is a legal constant
expression and is only read (353); passing the typed-const
`Array[String] RESERVED_SUFFIXES` into the untyped `Array` parameter is
allowed (snapshot_recovery.gd:129, 280; profile_session.gd:248);
`code not in [...]` and typed lambdas in `_named_slots` calls are valid
GDScript 2 syntax (174, 238); `", ".join(named)` converts `Array[String]` to
PackedStringArray implicitly (415); `RESERVED_SUFFIXES` const folding of
`MARKER_SUFFIX + ".tmp"` is fine (32). The test's `SceneTree`/`_initialize`
form, `super.read_file` in the `Recovery.FileSystem` subclass, and the
`-> Error` override signatures all match the parents.

## Regression-test assessment

The test proves what it claims; the recorded red baseline (69/89 checks
failing without the fix, red.log) rules out vacuous passes, and the recorded
green runs pass (slot-guard 89/89; save-lab 157, recovery 262, runtime 110,
local-profiles 51 checks all pass in final/).

- Each refusal case asserts not only `not saved.ok` but `writes == 0` and
  byte-for-byte hashes of every touched slot, so a refusal for the wrong
  reason could not mask a write; the late-read cases additionally assert the
  slot was actually re-read (`reads >= 2`, test lines 140-157), proving the
  publication-time inspection is exercised rather than short-circuited.
- Controls cover ordinary rotation, temp and backup promotion follow-ups,
  oversized-temp quarantine with exact byte preservation, superseded and
  partial staging cleanup, and identical same-generation backup rotation, so
  the guards demonstrably do not over-block those states.
- Weaknesses, all minor: most `_store_*` refusal cases assert `not saved.ok`
  without asserting the specific code (only the alias cases check
  `INVALID_SCHEMA`, test line 241), so a hypothetical refusal caused by an
  unrelated serialization fault would still pass those specific assertions —
  mitigated by the byte-unchanged and controls checks. `_check(not (loaded.ok
  and loaded.writable), ...)` in the unreadable-slot session cases would also
  pass if load failed for a different reason, again mitigated by the byte and
  sibling-file assertions. The first-save-beside-valid-temp case asserts the
  refusal is intended, so if finding 3 is ever "fixed" the test must be
  updated with it.
