# Independent J40 checkpoint recheck

Date: 2026-12-03 UTC. Reviewer route: Pi, provider `stepfun`, model `step-5-preview`, reasoning `medium`, session `01a23d88-aa5c-7794-b4cb-151d55646a70`.

## Candidate and method

- Exact candidate: `3742bf307a38f22eefd0dba735b547133ba23b6f` (`Resume interrupted profile recovery in the menu`).
- Engine: `/opt/homebrew/bin/godot`, reported `4.7.2.stable.official.ed1daf0bf`.
- Prior findings reviewed: `review/implementation/checkpoint-61cdd1c-stepfun.md` and `docs/evidence/checkpoint-61cdd1c-decision-20261203.md`.
- Source was obtained with a plain private `git archive` at `/tmp/roadstorm-j40-recheck-3742bf3-20261203/source`. No clone, worktree, branch, commit, push or other Git mutation was made.
- All imports, caches, profile data, logs and probes were private. The menu lab and independent probe used distinct private lock files. No other model, desktop tool or live source edit was used. This report is the only intended live-checkout write.

Key pinned-source SHA-256 values:

```text
d7f71a06b8bf9dd2715a46d28240c7d0dce449116cede2bbbacf74824b70d0e9  src/boot/main_menu.gd
2e1a77d4f56fec187a49fe26746f0083ca129db08bacccc84640b6e795cc0830  src/save/profile_session.gd
cef13a696b34c0d94c5840e407b6b689b49614b7a22fff155bc0d87997ca559b  src/save/snapshot_recovery.gd
96fbd3e3eb214a76f4e9417062e7f6fe000fec6a7702c857726e3bd8ced052db  src/save/profile_store.gd
2072aef8f2905bb973b64eb5dc35b21b876f6b2eea35ea1c5825e53809b64233  src/save/profile_lock.gd
```

## Verdict

**Changes required.** The prior destructive-promotion and interrupted-conflict findings are closed in the reproduced scope. A new real-menu reload defect remains: after external deletion of both profile files, `Reload latest` reports that no profile exists while retaining the deleted profile as valid, allowing navigation with it and resurrecting it as generation 2 on the next save.

This is a scoped J40/menu checkpoint verdict, not milestone, platform or release approval.

## Ranked findings

### 1. Medium: reload after external deletion retains and can resurrect a deleted profile

**Paths:** `src/boot/main_menu.gd:177-212`, especially `:199-200`; `src/boot/main_menu.gd:281-302`, especially `:290`; `src/boot/main_menu.gd:89-102`; `src/save/profile_session.gd:52-71`.

The `ProfileStore.NOT_FOUND` branch in `_load_profile()` changes only the status text. It does not reset `_profile`, `_has_valid_profile`, `_recovered_primary`, the controls, or `FlowSceneScript.profile_snapshot`. After a previously valid profile is deleted and the user presses the actual `Reload latest` button, the menu therefore says `No saved profile yet. Defaults shown; Save to create one.` while `_has_valid_profile` and `FlowSceneScript.has_valid_profile` remain true. The lobby/Practice read-only guards also remain false, so `_on_local_lobby_pressed()` reaches `change_scene_to_file()` with the stale snapshot.

Saving then uses the retained generation plus one at `src/boot/main_menu.gd:290`. The new `ProfileSession` has baseline generation zero, and `ProfileStore.save()` accepts a candidate when both active files are absent, so the deleted career is written back as a new generation rather than generation 1.

**Independent reproduction:** the private probe created and saved a real menu profile, removed both primary and backup, called the real `_load_profile()`, then called the real `_on_save_pressed()`.

Observed:

```json
{"after_reload":{"flow_valid":true,"generation":1,"has_valid":true,"load_refused":false,"save_disabled":false,"status":"No saved profile yet. Defaults shown; Save to create one."},"before":{"flow_valid":true,"generation":1,"has_valid":true},"case":"menu_reload_after_delete","disk_after_save_ok":true,"disk_generation":2,"disk_name":"Persisted","save_status":"Profile saved. Generation 2.","saved_generation":1}
```

Required change: make `NOT_FOUND` reset the menu to a genuinely fresh default profile, clear validity and recovered state, publish an invalid flow snapshot, reset controls, and ensure the next save starts at generation 1. Add a real-menu regression for delete-both-files, reload, navigation refusal/default handling, and save.

### 2. Low: failed save omits the retained invalid-temp evidence path

**Paths:** `src/save/profile_session.gd:102-111` and `src/save/profile_session.gd:187-190`.

`_preserve_invalid_temp()` moves invalid temp bytes to a `.tmp.corrupt-*` evidence path before `ProfileStore.save()`. If that save then fails, the failure return at line 111 discards `preserved.quarantined_paths`. The bytes remain on disk, but the result does not identify where they moved.

**Independent reproduction:** valid generation-1 primary, invalid raw temp bytes, and injected `primary_flush` failure.

Observed:

```json
{"case":"invalid_temp_failed_save","load_ok":true,"reported_quarantine_paths":0,"raw_retained":true,"save_code":"write_failed"}
```

Required improvement: carry `preserved.quarantined_paths` into the failure result or message. This is reporting/operability only in the reproduced case, not byte loss.

## Prior findings and focused independent checks

### Higher backup availability after publication failure: closed in reproduced scope

With primary generation 2, temp generation 4, backup generation 3, and injected `backup_rename` failure, the candidate returned `promotion_failed` while leaving primary 4, temp 4 and backup 3 available. A retry returned `ok`, generation 4, primary 4 and backup 3.

```json
{"case":"promotion_failure_higher_backup","failed_code":"promotion_failed","failed_state":{"backup":3,"primary":4,"temp":4},"retry_backup":3,"retry_generation":4,"retry_ok":true,"retry_primary":4}
```

This independently verifies the repaired publication order at `src/save/snapshot_recovery.gd:67-95` for the higher-prior-backup case.

### Real menu conflict publication retry: closed in reproduced scope

A real menu with conflicting generation-5 primary/temp payloads exposed two choices. The first explicit temp selection failed once during publication. The menu remained read-only with save disabled, retained the marker, and exposed only the original choice. The second press completed with credits 200, restored writes, and removed the marker.

```json
{"after_failure":{"choices":1,"marker":true,"read_only":true,"save_disabled":true},"case":"menu_publication_retry","credits":200,"initial_choices":2,"marker":false,"retry_writable":true}
```

### Marker version and identity modification: fail closed in reproduced scope

After a real interrupted selection, changing the resolving marker to version 1 or changing its profile identity to `player_two` caused both startup recovery and same-choice retry to return `conflict` with `read_only=true`. No winner was published.

```json
{"case":"marker_version","initial_failure":"promotion_failed","retry_code":"conflict","startup_code":"conflict","startup_read_only":true}
{"case":"marker_identity","initial_failure":"promotion_failed","retry_code":"conflict","startup_code":"conflict","startup_read_only":true}
```

### Invalid temp, stale writers and old menu behavior

- The pinned menu lab passed invalid raw-temp preservation for normal save and temp-only explicit creation.
- The pinned runtime lab passed stale-generation refusal, same-generation payload conflict, real process lock contention, read-only conflict navigation, explicit selection, v1 migration, ordinary save failure/retry, and corrupt-no-backup quarantine.
- The independent failed-save probe confirmed invalid temp bytes are still retained, subject to the low reporting finding above.

## Commands and outputs

Private archive:

```sh
P=/tmp/roadstorm-j40-recheck-3742bf3-20261203
mkdir -p "$P/source" "$P/godot-save" "$P/godot-menu" "$P/home"
git archive 3742bf307a38f22eefd0dba735b547133ba23b6f | tar -x -C "$P/source"
```

Save recovery lab:

```sh
HOME="$P/home" \
XDG_CACHE_HOME="$P/godot-save/xdg-cache" \
XDG_CONFIG_HOME="$P/godot-save/xdg-config" \
XDG_DATA_HOME="$P/godot-save/xdg-data" \
TMPDIR="$P/godot-save/tmp" \
sh "$P/source/tools/save_recovery_lab/run_validation.sh" \
  --project "$P/source" --godot /opt/homebrew/bin/godot \
  --job-dir "$P/godot-save/job" --log "$P/save-validator.log"
```

Observed exit 0:

```text
SAVE_RECOVERY_SUMMARY {"cases":17,"checks":262,"failed":0,"failure_cases":[],"pass":true}
[save-recovery] deliberate failure rc=3 (nonzero expected)
[save-recovery] PASS
```

Menu save lab:

```sh
HOME="$P/home" \
sh "$P/source/tools/menu_save_lab/run_validation.sh" \
  --project "$P/source" --godot /opt/homebrew/bin/godot \
  --lock "$P/godot-menu/private-godot.lock" --log "$P/menu-validator.log"
```

Observed exit 0:

```text
J40_RUNTIME_SUMMARY {"checks":68,"failed":0,"failures":[],"pass":true}
MENU_PROFILE_SUMMARY {"checks":44,"checks_failed":0,"failures":[],"pass":true}
[menu-save-lab] J40 deliberate failure rc=1 (nonzero expected)
[menu-save-lab] deliberate failure rc=1 (nonzero expected)
[menu-save-lab] PASS
```

Independent probe, after a private import of the archived project:

```sh
HOME="$P/godot-probe/home" \
XDG_CACHE_HOME="$P/godot-probe/cache" \
XDG_CONFIG_HOME="$P/godot-probe/config" \
XDG_DATA_HOME="$P/godot-probe/data" \
TMPDIR="$P/godot-probe/tmp" \
/usr/bin/lockf -k -w -t 120 "$P/godot-probe/private.lock" \
timeout 120 /opt/homebrew/bin/godot --headless --fixed-fps 60 \
  --path "$P/source" --script "$P/probes/independent_probe.gd"
```

The probe used the candidate's real `ProfileStore`, `ProfileLock`, `SnapshotRecovery`, `ProfileSession`, and `main_menu.tscn`. Its final output is retained at `$P/independent-probe.out` with SHA-256 `bf8b96df3a7342a5abd8d92eddfab2eaef00c8fcf2187410a56892f2bffc5866`.

## Not verified

- No Windows/Linux filesystem, network-filesystem, native power-loss, fsync, directory-durability or crash-consistency claim.
- No GPU, rendered GUI, physical controller, audible quality, gameplay, milestone or release-readiness inference.
- No full CI/export/package run and no review of any ongoing new review.
- No source fix was implemented or validated; the required menu reset remains open.
