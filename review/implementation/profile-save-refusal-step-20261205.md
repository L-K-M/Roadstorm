# Independent review: P0 save false-success fix

Date: 2026-12-05
Reviewer/model: StepFun Step 5 through OpenCode
Base: `eba2e43bd68c653b4959c6017d407bfae4b720e0`
Scope: `src/save/profile_session.gd` and the added `_conflict_with_older_save_refusal` case in `tools/menu_save_lab/profile_runtime_checks.gd`

## Verdict

**Pass for the scoped static review.** The two-line production change correctly makes a refused save report failure without discarding recovery diagnostics, changing load semantics, skipping lease release, or altering ordinary and fresh `NOT_FOUND` saves. Retained corrected red/green logs show the intended regression failure and fix. No scripts were executed and no code was modified during this review.

## Findings

None. No blocker, major, minor, or optional finding was identified in the scoped diff.

## Candidate identity

The shared Git HEAD remains the base commit; the reviewed candidate is the ignored overlay under `work/agents/resume-profile-false-success`. Reviewed SHA-256 values:

- `src/save/profile_session.gd`: `ca86afad2c2b188817a32c40377bf07847b2332bde3871c513da1b7c9977eeb2`
- `tools/menu_save_lab/profile_runtime_checks.gd`: `d1a2d0a603ea035dfec87f90fbb6967b919729fe533a1af4ea794e6e2f1dc189`
- Base `src/save/profile_session.gd`: `6dd87c158d8a48832d355fedb5a28093730bb310e511f59d86fcdf62b271d3c0`

The production diff against `eba2e43` is only `refused.ok = false` and `refused.writable = false` at `src/save/profile_session.gd:90-91`. The test diff adds the call at `tools/menu_save_lab/profile_runtime_checks.gd:83` and the case at `:241-277`.

## Contract trace

### Conflict with an older usable snapshot

`SnapshotRecovery.recover` records same-generation conflicts, writes the fail-closed marker and evidence copies, then selects the highest nonconflicting older generation with `ok = true` and `writable = false` (`src/save/snapshot_recovery.gd:191-213`). That is a valid read-only load result, not a successful save result.

Before this patch, `ProfileSession.save` copied that result with `_from_recovery`, preserving `ok = true`, and returned it from the refusal branch. The new assignments at `src/save/profile_session.gd:90-91` preserve the conflict code, older profile, generation, selected slot, conflicts, slots and evidence paths while changing the operation outcome to `ok = false`. `writable` was already false, but setting it explicitly makes the save refusal state unambiguous. `read_only` remains true through `_from_recovery` (`src/save/profile_session.gd:242-258`).

### Load versus save contract

`load` intentionally returns the older nonconflicting snapshot as `ok = true`, `code = conflict`, `writable = false`, and `read_only = true` (`src/save/profile_session.gd:65-69`; `src/save/snapshot_recovery.gd:197-212`). `save` now returns the same diagnostic payload with `ok = false`, correctly distinguishing “a snapshot can be displayed read-only” from “the candidate was persisted.” The added case asserts both sides at `tools/menu_save_lab/profile_runtime_checks.gd:260-277`.

### Lease release

The refusal branch still calls `_finish` before returning the refused result (`src/save/profile_session.gd:92-95`). `_finish` releases the acquired lease and converts release failure into a failure result (`src/save/profile_session.gd:217-224`). The new assignments do not introduce an early return. The regression case checks that the lock directory is absent after both the refused save and the subsequent read-only load (`tools/menu_save_lab/profile_runtime_checks.gd:271,277`).

### Diagnostic preservation

The fix mutates the existing `ProfileSession.Result` rather than replacing it with `_failure`, so the older snapshot and conflict evidence remain available. The case checks generation 3, backup selection, 30 credits, conflict generation 5 with two slots, all three slot records, two evidence paths, byte-exact evidence, the conflict marker, and unchanged primary/temp/backup bytes (`tools/menu_save_lab/profile_runtime_checks.gd:261-270`).

### Ordinary and `NOT_FOUND` saves

The changed statements are inside the refusal branch only. A normal writable recovery does not enter it, so baseline comparison and `ProfileStore.save` are unchanged (`src/save/profile_session.gd:96-125`). A genuinely fresh session with `NOT_FOUND` and baseline generation 0 bypasses the inner refusal and still creates a profile (`src/save/profile_session.gd:85-99`). Deletion after a loaded or saved profile still becomes `STALE_WRITER` and does not resurrect data (`src/save/profile_session.gd:86-89`). Existing fresh-save and deleted-profile cases remain in the suite (`tools/menu_save_lab/profile_runtime_checks.gd:95-105,352-376`).

### Callers

Production callers gate on `ok`, not merely the conflict code:

- Main-menu save checks `not result.ok` before applying or publishing the candidate (`src/boot/main_menu.gd:858-878`).
- Garage save, career rebind and career start likewise refuse on `not saved.ok` / `not published.ok` (`src/boot/main_menu.gd:520-526,685-691,748-754`).
- Race publication updates the in-memory profile and presentation snapshot only when `saved.ok` is true (`src/presentation/race_world.gd:1999-2006`), and finish rewards report refusal when it is false (`src/presentation/race_world.gd:2020-2023`).

The fix therefore reaches the existing fail-closed caller behavior instead of allowing the older snapshot to be acknowledged as a successful save.

## Regression case assessment

The new case constructs the exact failure shape: load generation 3, legitimately save generation 4, externally create conflicting generation-5 primary and temp snapshots, then attempt generation 6. It verifies the save refusal, diagnostic payload, evidence retention, marker retention, byte preservation, lease release, and the still-usable read-only load (`tools/menu_save_lab/profile_runtime_checks.gd:241-277`). This is a discriminating regression test for the patched branch.

## Retained validation evidence

The authoritative logs are the corrected logs, not the unsuffixed first runs:

- `work/agents/resume-profile-false-validation/red/runtime-corrected.log:11,20`: 108 checks, exactly the target conflict-save check failed, `pass:false`.
- `work/agents/resume-profile-false-validation/green/runtime-corrected.log:19`: 108 checks, 0 failed, `pass:true`.

Source identity matches the reviewed candidate: the green source files are byte-identical to the current overlay, the red `profile_session.gd` hash equals the `eba2e43` base hash, and both red and green test files equal the current test hash. The corrected logs were produced after the current test source timestamp.

The unsuffixed `red/runtime.log` and `green/runtime.log` are superseded. They include an additional failure from the earlier `saved.code == Session.OK` assertion, which is absent from the current test at `tools/menu_save_lab/profile_runtime_checks.gd:251`. They should not be cited as the final red/green result.

## Review limits

No project scripts, Godot commands, lint, typecheck, or tests were executed, per instruction. Runtime results above are retained evidence inspected by the reviewer, not an independent rerun. `HOME` was neither set nor overridden. The only file written by this review is this report.
