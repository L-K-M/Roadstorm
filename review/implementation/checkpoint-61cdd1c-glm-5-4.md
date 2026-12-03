# Component checkpoint review: 61cdd1c (GLM 5.4)

Date: 2026-12-03 (UTC). Reviewer model: **Pi direct Z.ai GLM 5.4** (`zai-coding-plan/glm-5.4` through Pi, main thread). No other model or agent was started. The independent StepFun report `review/implementation/checkpoint-61cdd1c-stepfun.md` was not opened.

## Candidate and scope

- Exact candidate: `61cdd1c32dd9bcdc6a64c607fd13ef8699ce420b` ("Recover profile snapshots under an exclusive lock"), parent `fdaf315`. Commit type `commit`, 12 files, +1407/-0.
- Checkout HEAD at start: `89c2281` (two commits after the candidate). HEAD moved to `53206f8` ("Preserve displaced bytes during profile promotion") during this review; that commit was not read or reviewed. The working tree carried unrelated in-flight edits to `src/save/snapshot_recovery.gd` and `tools/save_recovery_lab/recovery_checks.gd`; they were not read or touched. Every source read used `git show 61cdd1c:<path>`.
- No Git mutation, clone, worktree, GUI, or edit outside this report. The only executed code ran from a plain `git archive` of the exact SHA under `/tmp/roadstorm-review-61cdd1c-glm54/` (deleted after the review).
- Hash binding: all 17 files named in the four evidence records match the candidate bytes (listed under "Verified facts").
- Out of scope by instruction: hardware/audio perceptual checks, milestone approval, broad suites, `work/**`.

## Commands and observed results

Pinned engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`, SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`, `4.7.2.stable.official.ed1daf0bf`.

```sh
git archive --format=tar 61cdd1c32dd9bcdc6a64c607fd13ef8699ce420b | tar -xf - -C /tmp/roadstorm-review-61cdd1c-glm54/base
timeout -k 5 150 base/tools/save_recovery_lab/run_validation.sh \
  --project base --godot <pinned> --job-dir job --timeout 60 --log validator.log
# rc=0, 3 s wall. [save-recovery] engine 4.7.2.stable.official.ed1daf0bf
# SAVE_RECOVERY_SUMMARY {"cases":12,"checks":135,"failed":0,"failure_cases":[],"pass":true}
# [save-recovery] deliberate failure rc=3 (nonzero expected)  /  [save-recovery] PASS
```

Focused real-filesystem probe (one Godot run, 1 s, private stage with private XDG/TMP, script written only into the archive copy as `tools/save_recovery_lab/review_probe_61cdd1c.gd`): real files under a private scratch tree, real `ProfileLock` leases, no mocks. Observed `REVIEW_PROBE` output:

| Probe | Observed |
| --- | --- |
| A. primary `{bad` (invalid, readable), backup = only valid gen 2, `recover(..., "primary_rename")` | `promotion_failed`; after failure backup text is `{bad` and does not parse; primary still `{bad`; `primary.publish.tmp` removed. Retry: `no_valid_snapshot`. The only valid snapshot is gone from every slot the component reads. |
| A control. primary valid gen 1, backup = newest gen 2, same injected failure | `promotion_failed`; backup now holds the gen 1 primary text; retry returns `ok` at **generation 1** (gen 2 lost, silent regression reported as success). |
| B. conflict (primary gen 5/100, temp gen 5/200, backup gen 3), resolve selecting primary, then replay the crash state by restoring the identical marker bytes after the evidence move | `recover()` -> `conflict` "unresolved conflict marker retained; explicit resolution required", writable=false. `resolve_conflict(..., "primary")` and `(..., "temp")` -> `conflict` "conflict evidence changed for temp; refusing resolution". No code path forward. Files: `profile.json`, `.bak`, `.conflict-c73cb2270c817914`, `.recovery-conflict.json`, `.tmp.conflict-573c2b2d66c80664`, `.tmp.conflict-573c2b2d66c80664-1`. |
| C. dead-owner reclaim with a leftover `<lock>.reclaiming` directory | `contested` "another stale lock operation owns the reclaim guard", lease not held. After removing the guard: `ok`. |
| ClassDB on the pinned build | `PhysicsBody3D.move_and_collide(motion:Vector3, test_only:bool, safe_margin:float, recovery_as_collision:bool, max_collisions:int)`; `test_move(from, motion, collision, safe_margin:float, recovery_as_collision:bool, max_collisions:int)`. |

## Findings (ranked)

### 1. Promotion can destroy the newest or only valid snapshot. Changes required.

`src/save/snapshot_recovery.gd:210` passes the primary's raw text (`_slot_text`, `:316-320`, returns text whenever `read_file` succeeded, even when it failed `parse_profile`) to `publish_recovered`, which writes it into the backup and renames it over the backup **before** the primary rename (`:65-73`). On a failed primary rename the private `primary.publish.tmp` is deleted (`:84-86`). When the selected slot is BACKUP, the selected newest payload is therefore consumed before success, contradicting the class comment (`:44-45`, "copied, never consumed before success").

Observed (probe A and control, above): with an invalid primary and the backup as the only valid slot, a `primary_rename` failure leaves no valid slot and the retry returns `no_valid_snapshot`; with a valid older primary, the newest generation is lost and the retry reports `ok` at the older generation. This violates `docs/TECHNICAL_DESIGN.md` "retain the last good backup" and the table row "Replacement complete -> use the highest complete primary/temp/backup generation". `ProfileStore.save` rotates only a validated primary (`src/save/profile_store.gd:303-306`); recovery does not.

Coverage gap: the lab's `_promotion_failure_retry` (`recovery_checks.gd:200-216`) only fails a temp-selected promotion with an empty backup; the `all_invalid_except_backup` and `invalid_primary_older_backup` rows (`:77`, `:79`) pass while leaving `{bad` in the backup because no row asserts backup validity after promotion.

Required: validate `old_text` (parse and identity) before it may replace the backup; never overwrite a backup-selected source during its own promotion (or publish primary first from the copy and rotate afterwards); retain the `.publish.tmp` on failure or read it on the next recovery; add lab rows for backup-selected promotion under `backup_rename` and `primary_rename` failure asserting no slot regresses.

### 2. `resolve_conflict` is not resumable, and its message promises a retry that cannot succeed. Changes required.

The sequence renames non-selected conflicting slots (`snapshot_recovery.gd:268-277`), publishes (`:278-286`), then removes the marker (`:290-293`, message "read-only until explicit retry"). Any failure or crash after the first rename leaves a state where `recover()` refuses because the marker is open (`:194-201`) and `resolve_conflict()` refuses because a renamed slot no longer reads (`:252-257`). Observed in probe B: both retries fail with "conflict evidence changed for temp; refusing resolution". The evidence record (`wave4-j40-recovery-20261203.md:63-66`) says an operator must inspect the evidence rather than retry, but no operator tool or procedure exists, and the code message states the opposite. Fail-closed, no data loss; the profile is read-only until someone deletes the marker by hand. Not covered by the lab (`resolve_conflict` has no failure injection).

Required: make resolution idempotent (treat a slot as already quarantined when its recorded digest matches an existing `.conflict-<digest>` evidence file, or record progress in the marker before moving), and correct the `:292` message.

### 3. An empty `cast_motion` result is planned as unobstructed motion. Changes required (defensive, low).

`src/race/race_world_physics.gd:192-195`: when `cast_motion` returns an empty array (engine-side query failure on this API), `fraction` stays `1.0` and the segment is marked contact-free. The commit's own check (`:267`, `:281-289`: per-segment endpoint error above 1 mm rolls back to the captured start) is the backstop, so no unsafe body write persists, but `Plan.status` reports `PLANNED` for a query the engine did not answer. The J24 coordinator fix for the resolver adapter ("empty-world result" on a refused query, `wave3-j24-motion-20261203.md:190-193`) addressed the same class of fail-open one layer up, not here. Not reproduced (needs an engine query failure); static.

### 4. Crash windows leave permanent, unattended lock states. Low; partly documented.

- `src/save/profile_lock.gd:130-133`: the `<lock>.reclaiming` guard has no owner record and no expiry. A crash between guard creation and the tomb rename (`:146`) refuses every later reclaim with "contested" (probe C). `wave4-j40-recovery-20261203.md:166-168` acknowledges this needs operator intervention.
- `profile_lock.gd:88-90`: a crash between the atomic `make_dir` and `_write_owner` leaves a lock directory with no owner record; every later `acquire` returns `INVALID_OWNER` (`:103-107`) and no verifier can recover a PID from an unparseable record. Fail-closed, permanent until manual removal. Static, not reproduced.
- `profile_lock.gd:99-102`: any non-EEXIST `make_dir` failure (EACCES, ENOSPC) is reported as `RECLAIM_FAILED` "lock path exists but is not a directory; retained" when nothing exists. Misleading diagnostic only.
- `profile_lock.gd:155-158`: a removed-tomb failure returns `ok:false` together with a held `lease`; a caller following the README pattern (`if lock_result.code != ProfileLock.OK: return`) keeps the lock directory until process exit. API sharp edge, no data risk.

### 5. Evidence and message inconsistencies. Low.

- `wave4-j40-recovery-20261203.md:115` reports "12 cases, 131 checks"; `:171`, `docs/STATUS.md` and this rerun report 135.
- `wave4-j37-20261203.md:21-23` says the Join button is the lobby entry and Practice keeps its label; the integrated `src/boot/main_menu.gd:69-72` makes the `PracticeButton` node "Local Multiplayer Lobby" and relabels the `JoinButton` node "Practice". The coordinator section (`:143-145`) describes the swap; the first paragraph is stale.

### 6. Production wiring absent (documented, not a defect of this slice). Informational.

`git grep` at the candidate: no `src/` or `scenes/` file references `ProfileLock`, `SnapshotRecovery` or `resolve_conflict`; no verifier supplier exists; `main_menu.gd:168,227` still call the J28 `ProfileStore` directly, and `ProfileStore.save` has no lease parameter. `docs/STATUS.md` and the evidence record state this. Lease/recovery protocol, exactly-once progression and native interruption checks remain open as recorded.

## Verified facts (pass)

- Exact-SHA lab: 12 cases, 135 checks, 0 failed, deliberate failure rc=3, runner PASS, pinned engine confirmed, no `SCRIPT ERROR`/`ERROR` lines in `validator.log`. Scratch tree removed by the runner.
- Hash binding at `61cdd1c`: `profile_lock.gd` 2072aef8..., `snapshot_recovery.gd` 63f2f9ec..., `recovery_checks.gd` f181f393..., `run_validation.sh` 097ba72e... (match J40 record `:177-180`); `race_world_physics.gd` 8f92a0dc..., `motion_lab_driver.gd` 604e3fdb..., `motion_query_probe.gd` 147a7397..., `race_backend_lab/run_validation.sh` 86bfa6de... (match J24 record `:200-203`); `audio_director.gd` 07fd0c4e..., `audio_mix_lab/*` 7052aa7b..., 88230143... (match J36 table); `main_menu.gd` 08af4030..., `local_lobby.gd` 3dea54a7..., `local_race_config.gd` 190f89fd..., `lobby.tscn` 20b577e5..., `local_lobby_lab/validate_local_lobby.gd` 179d1267..., `local_lobby_lab/run_validation.sh` 0669de75..., `menu_save_lab/run_validation.sh` 6d1d3b7a... (match J37 record `:164-168`). The `2fa976b6` base named in J40/J36 exists as a commit.
- J40 lock semantics (`profile_lock.gd`): atomic create-if-absent via non-recursive `make_dir` (`:86-98`), comment about `make_dir_recursive` is correct; owner record strictly validated (size, duplicate keys, exactly five fields, 32-hex token, positive integral PID, `:161-196`); only a `dead` verdict reclaims, everything else is `contested` (`:113-124`); tomb re-check before removal and restore only into an empty path (`:148-153`); release removes only its own record (`:40-54`). Recovery (`snapshot_recovery.gd`): lease identity/path/live check (`:116`), strict slot reading through `ProfileStore.FileSystem.read_file`/`parse_profile`, identity mismatch refuses everything (`:154-157`), highest generation with primary/temp/backup preference (`:207`, `:328-333`), conflicts preserve originals and write the marker before copies (`:341-372`), lease re-checked after publication (`:216`). Retry after `PROMOTION_FAILED` is safe when the selected slot is temp (lab `promotion_failure_retry`, 5 checks).
- J24 (`race_world_physics.gd`): `plan()` is nonmutating and static-only (`cast_motion` with `collision_mask = static_collision_mask`, areas off, body RID excluded, `:313-323`; endpoint overlap check `:325-334`; witness `test_move` with the mask scoped and restored, `:340-352`); the safe fraction is used; `commit()` refuses non-PLANNED and moved bodies (`:246-253`), moves with explicit displacement under the scoped static mask (`:254-262`), and on discrepancy above 1 mm rolls back to the captured start while retaining `prediction_commit_discrepancy_m`, `prediction_commit_difference_m` and the refused `committed_transform` (`:273-289`); `query()` leaves the session idle (`:296-311`); the probe adapter maps every non-PLANNED status to a blocked result (`motion_query_probe.gd:17-18`). `move_and_collide` and `test_move` argument orders are correct for the pinned build (ClassDB, above); the same `(motion, false, 0.0, false, 8)` pattern in `motor_body_adapter.gd` and `two_car_lab.gd` is therefore also correct.
- J36 (`audio_director.gd`): multi-listener mode is mutually exclusive with single mode (`setup` returns the mode flag when configured, `:210-211`), validates 1 to 4 unique nonnegative listener IDs and bool `mono` (`:281-297`), canonicalises listener order by ID before summation (`:319-330`), averages attenuation for engine/tire gains and uses attenuation-weighted pan centred in mono (`:697-717`), picks the strongest car/listener pair for ambience (`:702-711`, `:738-747`), smooths over 0.25 s from the last limited committed gain (`:344-368`, `:639-650`, `:661-675`), and publishes per-voice pan in `get_multi_snapshot` (`:258-271`). Single-listener targets keep pan 0 (`:638`). Consistent with `wave3-j36-20261203.md` and the design text. Static review only; the 917-check lab was not rerun (out of scope).
- J37 (`main_menu.gd`, `local_lobby.gd`): the real route is `PracticeButton` (unique node in `scenes/main_menu.tscn:202-203`) -> `_on_local_lobby_pressed` (`:82-92`) -> `change_scene_to_file("res://scenes/lobby.tscn")`; the lobby root carries `local_lobby.gd` (`scenes/lobby.tscn:5-12`); it works without a saved profile by sealing a default profile when the snapshot is empty (`local_lobby.gd:49-50`) and refuses when the profile load was refused (`main_menu.gd:83-85`); joins require an explicit router `join_request` event (`:112-125`); guests cannot act on another slot or host controls (`:558-563`); Validate only emits `local_race_requested` and states split-screen is unavailable (`:716-725`); no profile write path exists in the lobby. Consistent with `wave4-j37-20261203.md` and STATUS.

## Not verified

- Windows/Linux filesystem semantics, power-loss durability, directory-entry fsync: macOS APFS local filesystem only, as the J40 record already states.
- Actual crash injection (SIGKILL between filesystem calls): probes replay the on-disk state instead of killing the process.
- Runtime behaviour of an empty `cast_motion` return (finding 3) and the `INVALID_OWNER` crash window (finding 4): static only.
- J36 and J37 labs, rendered lobby captures, real controllers, any audio perceptual check: not run, by instruction.
- Commit `53206f8` and the in-flight working-tree edits: not reviewed. Finding 1 may be what that commit targets; this report speaks only for `61cdd1c`.

## Disposition

**Changes required** for `61cdd1c` as a J40 component checkpoint: finding 1 (recoverable data loss and silent generation regression inside the tested `primary_rename` stage) and finding 2 (unresolvable conflict state with a misleading retry promise). Findings 3 to 5 are low. J24, J36 and J37 static inspection passes against their evidence records; no milestone, hardware or audio acceptance is implied.
