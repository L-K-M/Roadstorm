# Independent checkpoint recheck: 3742bf3 (GLM 5.4, J40 snapshot recovery and live profile session/menu)

Date: 2026-12-03 (UTC). Reviewer model and route: **Pi direct Z.ai GLM 5.4** (`PI_MODEL=glm-5.4`, `PI_PROVIDER=zai`, reasoning level high, main thread). No other agent or model was invoked; no new independent reviewer report for this candidate was opened. The prior 61cdd1c reports (GLM 5.4 and the decision record) were read only to derive regression checks.

## Candidate and scope

- Exact candidate: `3742bf307a38f22eefd0dba735b547133ba23b6f` ("Resume interrupted profile recovery in the menu"), parent `725aca7`. Commit type `commit`, 10 files, +1550/-113.
- Shared checkout HEAD at start: `e7130bd` with unrelated untracked work. HEAD moved to `1c6a1b7` during the review and gained an unrelated tracked edit to `src/presentation/camera_rig.gd` (other agents' active work, not read or touched). Nothing in the checkout was edited, no Git mutation, commit, push, GUI, training or worktree. Every source read came from a plain `git archive` of the exact SHA at `/tmp/roadstorm-j40-recheck-glm-3742bf3/base` (removed after the review). Only this report, the probe script and probe logs were written under `work/agents/continuation-20261203/j40-recheck-glm/` (gitignored).
- Scope: `src/save/snapshot_recovery.gd`, `src/save/profile_session.gd`, `src/boot/main_menu.gd`, the unchanged `profile_lock.gd`/`profile_store.gd` they depend on, and the two pinned labs. Out of scope: race/world motion, audio, hardware, release or milestone acceptance.

## Evidence binding (hash check at the exact SHA)

Pinned engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`, SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`, reports `4.7.2.stable.official.ed1daf0bf`.

| File | SHA-256 at 3742bf3 | Recorded in evidence |
| --- | --- | --- |
| `src/save/profile_lock.gd` | `2072aef8…b64233` | matches runtime record (unchanged since 61cdd1c) |
| `src/save/profile_store.gd` | `96fbd3e3…052db` | matches |
| `src/save/profile_schema_v2.gd` | `404c5f40…895b67` | matches |
| `tools/menu_save_lab/README.md` | `6570b303…1f40` | matches |
| `tools/menu_save_lab/menu_profile_checks.gd` | `550107c4…a35ecb` | matches |
| `tools/menu_save_lab/run_validation.sh` | `43c880df…629db4` | matches |
| `src/save/snapshot_recovery.gd` | `cef13a69…a559b` | records name `f63de63f…` (runtime) and `5eafae67…` (retry): stale |
| `src/save/profile_session.gd` | `2e1a77d4…c0830` | record names `861ed8eb…`: stale |
| `src/boot/main_menu.gd` | `d7f71a06…d0e9` | record names `29b0519c…`: stale |
| `tools/menu_save_lab/profile_runtime_checks.gd` | `72ba52a9…41c75` | record names `dfec049d…`: stale |
| `tools/save_recovery_lab/recovery_checks.gd` | `a81f6b4f…9d8621` | record names `b0abbc8e…`: stale |

The five stale rows are explained by the coordinator integration sections appended to both records (post-hash edits), but the tables themselves were not refreshed, so the records do not bind the shipped bytes. Documentation finding, low.

## Commands and observed results

Private HOME, XDG and TMP directories; a new scratch Godot lock (`private/godot-recheck-glm.lock`, never shared); the runners' own private stages.

```sh
git archive --format=tar 3742bf307a38f22eefd0dba735b547133ba23b6f | tar -xf - -C /tmp/roadstorm-j40-recheck-glm-3742bf3/base
tools/save_recovery_lab/run_validation.sh --project base --godot <pinned> --job-dir job/recovery --timeout 150 --log private/recovery-validator.log
tools/menu_save_lab/run_validation.sh --project base --godot <pinned> --lock private/godot-recheck-glm.lock --timeout 120 --log private/menu-validation.log
```

- `save_recovery_lab`: exit 0, 3 s. `SAVE_RECOVERY_SUMMARY {"cases":17,"checks":262,"failed":0,"failure_cases":[],"pass":true}`, `[save-recovery] deliberate failure rc=3 (nonzero expected)`, `PASS`. The coordinator's 262 is reproduced. Cases include `backup_selected_promotion_interruption` (24 checks) and `conflict_resolution_interruption` (58 checks).
- `menu_save_lab`: exit 0, 4 s. `J40_RUNTIME_SUMMARY {"checks":68,"failed":0,"failures":[],"pass":true}`, `MENU_PROFILE_SUMMARY {"checks":44,"checks_failed":0,"failures":[],"pass":true}`, `J40 deliberate failure rc=1`, `deliberate failure rc=1`, `PASS`. The coordinator's 68 and 44 are reproduced.

Focused probe (one Godot run plus real child processes, real files, real `ProfileLock` leases, script `probe/review_probe_3742bf3.gd`, log `probe/probe-run7.log`): **63 of 67 checks pass**. The four failing checks are one menu finding below, reproduced in isolation by a second script (output quoted under finding 1; that log was not retained). The probe data lived in `probe-data/` under the same private root; no Godot process remained afterwards (`ps` count 0).

### Regression of the two 61cdd1c "changes required" findings

| Probe | Observed at 3742bf3 |
| --- | --- |
| Primary `{bad`, backup = only valid gen 2, `recover(..., "primary_rename")` | `promotion_failed`; backup still gen 2 bytes, primary still `{bad`; retry `ok` gen 2 credits 20; `{bad` retained as `a.json.recovery-*`. Fixed. |
| Same with `backup_rename` | `promotion_failed`; primary already gen 2, backup untouched; retry `ok` gen 2 without promotion. Fixed. |
| Valid older primary gen 1, backup gen 3, `primary_rename` | backup untouched; retry `ok` gen 3 credits 30, promoted, backup becomes gen 1. The former silent regression to gen 1 is gone. |
| Same with `backup_rename` | primary gen 3 published, backup keeps gen 3; retry `ok` gen 3, no promotion. |
| Conflict (primary gen 5/100, temp gen 5/200), select temp, failure after the real primary-to-evidence move (`publication_primary_rename`) | `promotion_failed`; `resolving` marker with `selected_slot: temp`; primary absent; evidence file `a.json.conflict-…` holds the exact prior primary bytes. Changed choice (primary) refused `conflict` "The pending explicit snapshot choice changed." with nothing overwritten. Same-choice retry `ok` gen 5 credits 200, primary = selected bytes, marker removed, loser evidence retained. Fixed. |
| Three-way conflict (primary/100, temp/200, backup/300), select primary, interruption between the temp move and the backup move (`conflict_backup_rename`) | `quarantine_failed`; marker `resolving`, temp moved, backup not; retry `ok` gen 5 credits 100 without promotion; both losers retained as `.conflict-…` evidence (copies plus moved originals, `-1` suffix); next session save rebuilds the backup from the selected generation. |
| Evidence binding and namespace | destinations validated by `_evidence_path_is_bound` (`snapshot_recovery.gd:729`): `source + ".conflict-<16 hex>"` or `-N` suffix only; a marker-bound path outside the slot namespace fails `_resolution_evidence_valid` (`:688`). Observed destination `a.json.conflict-…` for the primary loser. |

### Stale writer and lease across real processes

- Child Godot process loaded gen 1 and saved gen 2 under its own lease (`CHILD_RESULT ok, generation 2`). The parent session (baseline gen 1) then saved: `stale_writer`, read-only, child's gen 2 bytes intact, lease released. Parent reload accepted gen 2; the next save reached gen 3.
- A child holding the lease made the parent `load()` return `contested` (read-only); after the holder exited normally the lock directory was gone and the parent loaded gen 3.
- These add to the lab's own real-process checks (contention, normal release, observed-PID/token death with a test verifier), which also passed here.

### Menu normal flow, temp-only crash, orphan marker

- The lab's 44 menu checks cover first save, zero credits, settings reload, invalid names, injected `primary_flush` failure with retry, corrupt-primary recovery, stale refusal with reload controls, and the explicit quarantine flow; the 68 runtime checks cover the invalid temp beside a valid primary and the temp-only crash through explicit create (`_interrupted_invalid_temp`). Both pass.
- Probe: invalid temp bytes `[ff 00 3f 05]` handling is by session code `_preserve_invalid_temp` (`profile_session.gd:179`): moved to `<primary>.tmp.corrupt-<random>` before `ProfileStore.save`, which would otherwise delete `.tmp` (`profile_store.gd:59,63`). Consistent with the lab.
- Probe: an `open` marker whose recorded temp is absent and whose primary digest is real: `load()` returns `conflict`, read-only, `conflicts` empty ("Unresolved conflict marker retained. Explicit resolution is required.", `snapshot_recovery.gd:217`); `save()` refused with the valid primary untouched; `resolve_conflict(1, "primary")` refused "Conflicting temp is missing or unreadable." (`:244` loop). The menu shows no selectable snapshot and no resolve button; only "Reload latest", which re-enters the same state. Fail-closed and pre-existing (the marker is only created by a real conflict), but there is no in-app or documented operator path other than deleting the marker by hand. Low.

## Findings

### 1. Menu: the quarantine path can adopt an existing profile while reporting "New profile saved", leaving a stale session baseline. Low; changes recommended, not blocking.

`src/save/profile_session.gd:135-139`: when `create_new_profile_after_quarantine` finds a valid snapshot (recovery `ok`), it returns `_from_recovery(recovery)` with `ok = true` without `_remember` (contrast `:155`). `src/boot/main_menu.gd:325-347` treats `ok` as a created profile. Reproduced in isolation with the real menu scene (corrupt primary, no backup; a valid gen 1 file with 7 credits restored externally after the first Save):

```text
after load: Profile refused: no valid snapshot ... | load_refused=true write_refused=false valid=false
press1: Profile not saved: no valid snapshot ... Choose Create new profile to quarantine the old bytes | offered=true btn=Create new profile (quarantine old)
press2: New profile saved. Generation 1. Old bytes quarantined:  | offered=false load_refused=false valid=true baseline=0
press3: Profile read-only (stale_writer): another writer advanced generation 0 to 1; reload before saving | write_refused=true
reload+press4: Profile saved. Generation 2. gen=2 credits=7
```

The second press writes nothing, shows a false "New profile saved" with an empty quarantine list, enables writes and keeps `_session.baseline_generation == 0`; the following Save is refused `stale_writer` and the menu turns read-only until "Reload latest" (then Save reaches gen 2 with the restored credits). No byte is lost or overwritten; the message is false and the refusal spurious. Requires an external restore or sync between two presses. Fix: `_remember_profile` on the adopt path (or return a distinct code) and report "Loaded existing generation N" instead.

Related probe note: in the combined probe run the first Save after this scenario did not offer quarantine; the isolated run and the lab's quarantine flow do. Not reproduced in isolation; recorded as unexplained probe variance, not counted as a defect.

### 2. Live leases: production has no stale-owner verifier, so a crash while a lease is held is a permanent read-only state until manual removal. Documented limitation; be precise about what is verified.

- `ProfileSession.verifier` defaults to an invalid `Callable()` (`profile_session.gd:41`) and `main_menu.gd` never sets it, so `ProfileLock.acquire` reclaims nothing (`profile_lock.gd:113-123`, "alive, unknown, reused, invalid, or unverified; read-only refusal").
- Verified stale recovery exists only in tests with a supplier that observed the exact PID and token (`profile_runtime_checks.gd:204-217`, save lab `stale_verdicts_and_reclaim`, `stale_reclaim_races`). The OS-process check is macOS `OS.is_process_running`; PID reuse is untested and would be "reused" only if a verifier says so.
- Leases are held only for the duration of one load/save/resolve (milliseconds), so the exposure is a crash or force-quit inside that window. The result is a `.lock` directory with a well-formed owner record whose PID is gone; every later operation is `contested`. The lock directory is not removed by any product code without a verifier.
- Crash windows in `profile_lock.gd` are unchanged from 61cdd1c (`2072aef8…`): a leftover `<lock>.reclaiming` guard (`:130-133`) blocks every later reclaim; a lock directory without `owner.json` yields `invalid_owner` forever (`:106`); a non-EEXIST `make_dir` failure is mislabeled "lock path exists but is not a directory" (`:100-101`). An operator procedure for removing a verified-dead `.lock` is still absent from the README and evidence.

### 3. Release failure converts a completed operation into a reported failure. Low.

`profile_session.gd:208-214` (`_finish`): a failed `lease.release()` replaces the load or save result. After `Store.save` succeeded (`:106-113`), the menu shows "Profile not saved … Previous profile preserved" although generation N+1 was written; the next Save is then refused `stale_writer` until Reload latest. Only reachable if owner-record or directory removal fails (`profile_lock.gd:40-54`). Data-safe; diagnostic only.

### 4. Rotation leftovers. Informational.

`snapshot_recovery.gd:98-110` (`_write_recovery_temp`): on a write or flush failure of `backup.publish.tmp` the partial file is not removed. It is not a recovery slot (slots are primary, `.tmp`, `.bak`), the next promotion removes it (`:52-53`), and the retry is safe (primary already published). No deletion of profile bytes was found: `_remove_if_present` touches only `.publish.tmp` and `.tmp` paths, displaced primary/backup bytes are copied to `.recovery-*` before publication (`_preserve_promotion_evidence`), and losers go to `.conflict-*`.

### 5. Evidence records name superseded hashes. Low, documentation.

See the binding table. The appended coordinator sections describe the final edits, but the tables should be refreshed so the records bind the shipped bytes (five files).

## Verified facts (pass)

- 262 save checks across 17 cases, 68 runtime and 44 menu checks, and all three deliberate-failure controls reproduce at the exact SHA with the pinned engine; no `SCRIPT ERROR`/`ERROR` lines in either validator log.
- Both 61cdd1c "changes required" findings are fixed by my own real-filesystem reproduction: selected backup never consumed before the primary rename (`snapshot_recovery.gd:67-84`), invalid primary text never becomes backup (`_newest_prior_text`, `:391-400`), and explicit resolution resumes after real moves, after publication and after a failed resolved-marker update or removal, refusing a changed slot or generation (`:244-320`).
- Marker lifetime: created `open` only on a detected conflict (`:503`), progressed `resolving` → `resolved` before the first move and after publication (`_begin_resolution` `:628`, `_write_resolution_marker` `:657-669`), removed only after publication and the `resolved` update succeed; any interruption leaves startup read-only with the originally selected slot as the only retry choice (`:167-175`), and the menu reopens with Save disabled and a single retry entry (`main_menu.gd:240-256,258-266`).
- Optimistic baseline: newer generation → `stale_writer`, changed same-generation bytes → `conflict`, non-lease-holder → `contested`; all three disable Save and the lobby/Practice entries and publish no valid progression snapshot (`main_menu.gd:281-284,350-353,89-92,240-256`; `profile_session.gd:217-222`). Confirmed across two real processes.
- Evidence destinations stay in their slot namespace; an unrelated path or changed bytes refuse the retry without overwriting either file (probe, changed-choice case; lab `conflict_resolution_interruption`).

## Not verified

- Windows and Linux filesystem semantics (atomic `make_dir`, rename over an open file, directory removal), power-loss durability, directory-entry fsync: macOS APFS only.
- Real SIGKILL or power loss between filesystem calls: every interruption here and in the labs is replayed on-disk state or an injected stage.
- PID reuse and a production verifier; no platform process-identity probe exists in the product.
- Rendered GUI, gamepad, audio, hardware, export packages, CI, PR review and merge: none run, by instruction.
- The combined-probe menu variance noted under finding 1.

## Disposition

**Pass** for the repaired macOS software scope of J40 snapshot recovery and the live profile session/menu at `3742bf307a38f22eefd0dba735b547133ba23b6f`. The two blocking findings from 61cdd1c are fixed and independently reproduced; the coordinator's 262/68/44 counts reproduce. Findings 1, 3 and 5 are low and recommended for a follow-up; finding 2 is a documented platform and operational limitation (no production stale-owner verification, manual `.lock` removal after a crash mid-operation, macOS only) and does not change the pass. No hardware, platform, release or milestone acceptance is implied.
