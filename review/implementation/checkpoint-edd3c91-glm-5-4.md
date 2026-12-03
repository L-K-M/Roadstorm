# Independent J40 final recheck: edd3c91 (GLM 5.4, deleted-profile reload, evidence path, quarantine refusal)

Date: 2026-12-03 (UTC). Reviewer route: **Pi direct Z.ai GLM 5.4** (`PI_PROVIDER=zai`, `PI_MODEL=glm-5.4`), main thread. No agent or model was invoked. No production file, Git ref, worktree or GUI was touched. The shared checkout was read only for `git archive`, `git show` and `git grep`.

## Candidate and scope

- Exact candidate: `edd3c91f7d96dde52955fc07efe46c7ca64db604` ("Clear stale profile state after reload"), parent `1c6a1b7702cb8acaf4e4ef0aab05d9755b482772`, tree `b59b1527211a26b3e398e091ff7cafd92f680bb3`. Six files, +374/-3: production changes in `src/boot/main_menu.gd` (+9/-1) and `src/save/profile_session.gd` (+8/-3); new coverage in `tools/menu_save_lab/profile_runtime_checks.gd` (+39); three evidence records.
- Shared checkout HEAD at start: `edd3c91`. It advanced to `8beea5f` during the review (other agents' commits: Practice tuning, race verification, garage, Arcade Rush). Nothing in the checkout was read for source; every source byte came from a plain `git archive` of the exact SHA at `/tmp/roadstorm-j40-final-glm-edd3c91/base` (removed after the review).
- Scope: the three follow-ups confirmed on `3742bf3` and repaired here, plus the pinned `menu_save_lab` and `save_recovery_lab`. Out of scope: race/world motion, audio, hardware, export, CI, release or milestone acceptance.
- Prior discussion read: `docs/evidence/checkpoint-3742bf3-decision-20261203.md`, `review/implementation/checkpoint-3742bf3-step-5-preview.md`, `review/implementation/checkpoint-3742bf3-glm-5-4.md`, `docs/evidence/wave4-j40-retry-20261203.md`, `work/agents/continuation-20261203/current-handoff.md` (J40 lines only), and the coordinator's `j40-reload-repair/green-runner.log` and `green.log`.

### Independence disclosure

While scanning every `j40-*` directory for `SCRIPT ERROR` counts, one glob line from `work/agents/continuation-20261203/j40-recheck-*/` also matched `j40-final-step/report.log` and printed a single sentence of that report. This happened after the harness finding below had been fully derived and reproduced (wall-clock records, `await` experiment, coordinator `green.log`). Its `report.md` was not opened and nothing from it was used.

## Evidence binding

Engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`, SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`, reports `4.7.2.stable.official.ed1daf0bf`. `/opt/homebrew/bin/godot` is the identical binary (same digest). Matches `tools/toolchain/pin/engine.txt`.

| File | SHA-256 at edd3c91 | vs 3742bf3 |
| --- | --- | --- |
| `src/boot/main_menu.gd` | `dea05a948d49fd166a58617970d3d3f9104d46a07686b9a358ff24c4be3fe314` | changed (`d7f71a06…`) |
| `src/save/profile_session.gd` | `6dd87c158d8a48832d355fedb5a28093730bb310e511f59d86fcdf62b271d3c0` | changed (`2e1a77d4…`) |
| `tools/menu_save_lab/profile_runtime_checks.gd` | `deb19a5a7b954444903b3c3edfdafcbad6c74037eddeda21cb1992a57921ebc4` | changed (`72ba52a9…`) |
| `src/save/snapshot_recovery.gd` | `cef13a696b34c0d94c5840e407b6b689b49614b7a22fff155bc0d87997ca559b` | unchanged |
| `src/save/profile_store.gd` | `96fbd3e3eb214a76f4e9417062e7f6fe000fec6a7702c857726e3bd8ced052db` | unchanged |
| `src/save/profile_lock.gd` | `2072aef8f2905bb973b64eb5dc35b21b876f6b2eea35ea1c5825e53809b64233` | unchanged |
| `src/save/profile_schema_v2.gd` | `404c5f4077f699396434ae0b0905d00025ff736675c3a7f51a33757c68895b67` | unchanged |
| `tools/menu_save_lab/menu_profile_checks.gd` | `550107c469d86726841bcc9310a84ee71ae7c1d0e62e14b8aab2e39c47a35ecb` | unchanged |
| `tools/menu_save_lab/run_validation.sh` | `43c880dfa855bc5d0491f380f8c3dc3bd98a1ea9722e118cde9434f81b629db4` | unchanged |
| `tools/save_recovery_lab/recovery_checks.gd` | `a81f6b4f494520c51e0f09958440cdfee2c9191c870b8fdcbce1ff701e9d8621` | unchanged |

Hashes were re-taken after all runs and are identical. No Godot process remained at any checkpoint (`ps -axo pid=,comm= | grep '[G]odot'` returned none before, between and after).

## Verdict

**Pass** for the repaired software scope at `edd3c91f7d96dde52955fc07efe46c7ca64db604`: all three confirmed follow-up defects are fixed and independently reproduced through the real menu scene, real files and real leases (42 of 42 probe checks, twice). The 78 runtime, 44 menu and 262 recovery counts reproduce exactly (5 of 5 and 1 of 1 runs). No remaining serious production defect was found.

**One required follow-up outside production code** (finding 1): `menu_save_lab` carries a pre-existing harness defect from `3742bf3` that makes the pinned runner fail 3 of 5 times on this machine and silently drops 13 of its 18 real-process checks from the counted 78. It does not change the software verdict and is not in CI at this SHA, but the evidence claims "with both deliberate failure controls" and the README's process-contention and death-reclamation claims are not supported by execution. These should be corrected before the lab is cited again.

## Commands

Private root `P=/tmp/roadstorm-j40-final-glm-edd3c91`; private `HOME`, `XDG_*`, `TMPDIR`; private locks `P/private/godot-menu.lock`, `godot-recovery.lock`, `godot-probe.lock`; one job dir per run.

```sh
git archive --format=tar edd3c91f7d96dde52955fc07efe46c7ca64db604 | tar -xf - -C $P/base
tools/save_recovery_lab/run_validation.sh --project $P/base --godot <pinned> --job-dir $P/private/job-recovery --timeout 150 --log $P/private/recovery-validator.log
tools/menu_save_lab/run_validation.sh --project $P/base --godot <pinned> --lock $P/private/godot-menu.lock --timeout 120 --log $P/private/menu-validator-run<N>.log   # x5
```

Independent probe (own script, own stage, own import, `lockf` on a private lock):

```sh
godot --headless --path $P/private/probe-stage --import
lockf -k -w -t 120 $P/private/godot-probe.lock godot --headless --fixed-fps 60 --path $P/private/probe-stage --script res://tools/probe/independent_probe_edd3c91.gd   # x2
```

Observed counts:

| Run | Exit | J40 runtime | Menu | Deliberate controls run | `SCRIPT ERROR` in retained runtime log |
| --- | --- | --- | --- | --- | --- |
| menu run 1 | 1 | 78/0 pass | 44/0 pass | 0 (skipped: "validator failure") | yes, `_hold_child:391` |
| menu run 2 | 0 | 78/0 pass | 44/0 pass | 2 (rc=1, rc=1) | yes, `_hold_child:391` |
| menu run 3 | 1 | 78/0 pass | 44/0 pass | 0 (skipped) | yes |
| menu run 4 | 1 | 78/0 pass | 44/0 pass | 0 (skipped) | yes |
| menu run 5 | 0 | 78/0 pass | 44/0 pass | 2 (rc=1, rc=1) | yes |
| recovery | 0 | `{"cases":17,"checks":262,"failed":0,"pass":true}`, deliberate rc=3 | | 1 | 0 error lines |
| probe run 1 | 0 | `PROBE_SUMMARY {"checks":42,"failed":0,"pass":true}` | | | 0 |
| probe run 2 | 0 | `{"checks":42,"failed":0,"pass":true}`, records identical modulo random evidence hex | | | 0 |

Retained evidence: `work/agents/continuation-20261203/j40-final-glm/evidence/` (gitignored): probe script, both probe logs, five runner stdout files, five validator logs, recovery runner and validator logs, diagnostic wall-clock records.

## Repaired findings: independent verification

Probe script `evidence/independent_probe_edd3c91.gd` instantiates the real `main_menu.tscn` against the archived `ProfileSession`, `ProfileStore`, `SnapshotRecovery` and `ProfileLock`. Records quoted are verbatim `PROBE_RECORD` lines.

### A. Old progression after deleted-profile reload (StepFun finding 1). Fixed.

Repair: `src/boot/main_menu.gd:199-203` resets `_has_valid_profile`, `_recovered_primary`, applies defaults and publishes an invalid flow snapshot on `NOT_FOUND`; `src/save/profile_session.gd:88-89` returns `stale_writer` "Saved profile was removed. Reload before saving." when the session baseline is nonzero and recovery finds nothing.

Sequence: real menu with primary gen 6 (123 credits, "Persisted") and backup gen 5 (88); both files removed externally; real Save; real lobby press; real Reload button; real Save.

```text
A1 {"status":"Profile read-only (stale_writer): Saved profile was removed. Reload before saving.","write_refused":true,"save_disabled":true,"has_valid":false,"flow_valid":false,"primary_exists":false,"backup_exists":false}
A2 {"status":"No saved profile yet. Defaults shown; Save to create one.","has_valid":false,"flow_valid":false,"load_refused":false,"recovered":false,"write_refused":false,"save_disabled":false,"save_text":"Save profile","menu_gen":1,"menu_credits":0,"menu_name":"Racer One","flow_gen":1,"flow_credits":0}
A3 {"status":"Profile saved. Generation 1.","disk_ok":true,"disk_gen":1,"disk_credits":0,"disk_name":"Racer One","flow_valid":true}
```

Observed: the stale Save writes nothing and turns the menu read-only with the new reason; the lobby is refused while read-only; Reload clears every validity and recovery flag, replaces the deleted name and credits with defaults in both the menu and `FlowSceneScript.profile_snapshot`, and re-enables Save with its normal label; the next Save creates generation 1 with zero credits. Generation 7, generation 2 and the 123 credits never appear. StepFun's exact reproduction (gen 2 on disk with "Persisted") no longer occurs.

### B. Failed save omitted the preserved invalid-temp evidence path (StepFun finding 2). Fixed at the session API.

Repair: `src/save/profile_session.gd:113-116` copies `recovery.quarantined_paths + preserved.quarantined_paths` onto the failure result.

Setup: valid gen 1 primary; raw bytes `ff 00 3f 05` at `a.json.tmp`; `InjectedFileSystem` with `primary_flush`; `save()`.

```text
B1 {"ok":false,"code":"write_failed","message":"atomic write failed (Can't create); previous primary preserved","reported_paths":1,"reported_paths_list":["…/B-invalid-temp/a.json.tmp.corrupt-2ba5dbe7…"],"raw_retained_on_disk":true,"primary_unchanged":true,"tmp_still_at_slot":false}
```

Observed: exactly one reported path, it exists, holds the original four raw bytes, and is named in the primary slot namespace; the primary is byte-identical; the live temp slot is clear. This matches the lab's two new assertions (`profile_runtime_checks.gd:354-362`), which do execute (see finding 1 for which checks do not).

Residual (low, finding 2 below): the menu status text does not name the file.

### C. Explicit quarantine when a valid profile reappears (GLM finding 1). Fixed.

Repair: `src/save/profile_session.gd:139-142` returns `stale_writer` "A valid profile is available. Reload it before changing progression." with `ok=false` when recovery finds a valid writable snapshot; `src/boot/main_menu.gd:342-346` routes a read-only refusal to `_refuse_writes`.

Sequence: corrupt primary `{bad`, no backup; Save offers quarantine; a valid gen 1 (7 credits, "Restored") appears externally; Save (quarantine) pressed; Reload; Save.

```text
C1 {"status":"Profile not saved: no valid snapshot for expected profile identity. Choose Create new profile to quarantine the old bytes and start fresh.","offered":true,"btn":"Create new profile (quarantine old)","primary_still_corrupt":true}
C2 {"status":"Profile read-only (stale_writer): A valid profile is available. Reload it before changing progression.","write_refused":true,"save_disabled":true,"has_valid":false,"flow_valid":false,"offered":true,"primary_unchanged":true,"disk_ok":true,"disk_gen":1,"disk_credits":7,"disk_name":"Restored","files":["a.json"]}
C3 {"status":"Loaded profile generation 1.","has_valid":true,"write_refused":false,"menu_gen":1,"menu_credits":7,"baseline":1}
C4 {"status":"Profile saved. Generation 2.","disk_gen":2,"disk_credits":7}
C5 {"ok":false,"code":"stale_writer","message":"A valid profile is available. Reload it before changing progression.","read_only":true,"quarantined":0}
```

Observed: no "New profile saved" text, no adoption of the reappeared profile without an explicit reload, no quarantine or evidence file created, restored bytes untouched; after Reload the baseline is the restored generation and Save advances to generation 2 with the restored credits. GLM's false "Generation 1 … quarantined:" followed by a spurious `stale_writer` no longer occurs.

## Finding 1 (required follow-up, harness, pre-existing from 3742bf3): 13 of 18 real-process checks never execute and the pinned runner fails intermittently

**Paths:** `tools/menu_save_lab/profile_runtime_checks.gd:78` (call without `await`), `:168-216` (`_contested_and_processes`), `:188` and `:206` (first `await _wait_file` in each spawn), `:189-226` (checks after the first suspension), `:86` (`_remove_tree(scratch)` immediately after the summary), `:384-398` (`_hold_child`), `:45-50` (`_write`); `tools/menu_save_lab/run_validation.sh:95` (`error_re` grep on `runtime.log`), `:119` (controls skipped); `tools/menu_save_lab/README.md:27-28` (claims real two-process contention, lease release and observed-PID death reclamation); `docs/evidence/checkpoint-3742bf3-decision-20261203.md` ("with both deliberate failure controls").

Mechanism, from wall-clock records in a diagnostic copy (only two `_diag` lines and a kept scratch added; archive untouched; `evidence/diag6-wallclock-records.txt`):

```text
wall=…690.187 PARENT spawned hold-lock#1 pid=84071
wall=…690.291 PARENT summary printed
wall=…690.296 PARENT scratch removed
wall=…690.375 HOLD-CHILD acquire=reclaim_failed dir_exists=false ready=ready.json
```

- `_contested_and_processes()` is a coroutine (it awaits at `:188`). `_run` calls it at `:78` without `await`, so it suspends at the first `_wait_file`, returns a discarded state, and `_run` continues through every later test, prints the 78-check summary, removes the scratch tree at `:86` and calls `quit(0)`, all within about 105 ms of spawning the child. The child Godot process needs about 190 ms on this machine to reach `_hold_child`; it then finds its folder gone (`dir_exists=false`, `acquire=reclaim_failed`) and `_write` at `:391` dereferences a null `FileAccess` at `:47`.
- The suspended poll never resumes before the process loop ends, so the check at `:188` and the 12 checks at `:190-215` are never evaluated. `hold-lock#2` (`:205`) is never spawned in any of 6 instrumented runs. Of the function's 18 `_check` calls, 5 (`:174-181`) execute and 13 (`:188` onward, including "lock-holder process observed ready", "two-instance process contention observed", "holder normal completion releases process lease", "only observed dead owner reclaimed", "reclaim operation releases new lease") are absent from the counted 78. At `3742bf3` the same 13 were absent from the counted 68. The prior GLM recheck's statement that the lab's real-process checks "also passed here" was an inference from the summary count, not an observation.
- With `await` added at `:78` in the diagnostic copy (3 of 3 runs): `{"checks":79,"failed":1,"failures":["lock-holder process observed ready"],"pass":false}`. Under `--fixed-fps 60` the 600-frame poll expires in tens of milliseconds, far short of child startup, so the real-process checks cannot pass in this harness as written even when awaited.
- The orphaned child's `SCRIPT ERROR` lands on the inherited stderr of `runtime.log` about 80 ms after the parent exits. `run_validation.sh:95` greps that file immediately after `wait`: when the child wins (runs 1, 3, 4) the runner prints `14:SCRIPT ERROR: …`, sets `status=1`, skips both deliberate failure controls (`:119`) and exits 1 with `FAIL`; when the grep wins (runs 2, 5) the runner prints `PASS` while the retained log still carries the error. The coordinator's own `j40-reload-repair/green-runner.log` reports `PASS` and its `green.log` line 14 carries the identical `SCRIPT ERROR` at `_hold_child:391`. The prior GLM recheck's retained `j40-recheck-glm/probe/menu-validation.log` line 12 carries it at `_hold_child:352` (the 3742bf3 line number) while its report states no `SCRIPT ERROR` lines exist.
- Direct sampling (`ps` at 5 ms) in one clean run sighted exactly one `--hold-lock` child (pid 82072, args naming `05-processes/a.json`, `ready`, `release`) and no `--hold-lock` for `dead-ready`, consistent with the above.

Impact: no production code is involved and CI does not run this lab at `edd3c91` (`git grep` over `.github`, `tools/ci`, `scripts` at the SHA finds nothing; the only hits are a stale `tools/ci/out/project-copy/`). The 78 checks that do run, including the 7 new `_deleted_profile_reload` assertions (awaited at `:81`) and the 3 new `_interrupted_invalid_temp` assertions (inline), are sound and were independently confirmed by the probe. But the runner is flaky as shipped (3 of 5 exit 1 here), the "both deliberate failure controls" claim holds only when the grep loses the race, and no process-contention, lease-release or death-reclamation verification can be attributed to this lab. The task's caution against reporting shared read-only as process-death verification is borne out: the only lock checks that execute (`:173-181`) are same-process `ProfileLock.acquire` refusals.

Required change (follow-up, not a production blocker): `await _contested_and_processes()` at `:78`; give the child handshake a wall-clock deadline rather than a frame count under `--fixed-fps` (or drop `--fixed-fps` for the process section); remove scratch only after every spawned PID has been observed to exit; keep the runner's `error_re` gate. Until then, evidence records should state that the counted 78 already exclude the 13 process checks (the full function would add 13, to 91), include only the 5 same-process lock checks at `:174-181`, and should not claim process contention, death reclamation or reliable deliberate controls. Refresh `README.md:27-28` and `:42-43` accordingly.

## Finding 2 (low, residual): menu text on a failed save still omits the evidence path

`src/boot/main_menu.gd:317` renders `"Profile not saved: %s. Previous profile preserved; fix the problem and try again." % result.message`. The session result now carries `quarantined_paths` (finding B above), but the menu does not join it into the text. Probe record `B2 {"status":"Profile not saved: atomic write failed (Can't create); previous primary preserved. Previous profile preserved; fix the problem and try again.","menu_text_names_evidence_file":false}`. Operability only; no byte is lost and the API now exposes the path. Recommended: append the quarantined paths to the menu message as `_create_new_profile_after_quarantine` already does at `:354`.

## Read-only stale lock and native limits (observed, unchanged)

- `ProfileSession.verifier` still defaults to an invalid `Callable()` and `main_menu.gd` does not set it, so a `.lock` directory left by a crash mid-operation is a permanent `contested` read-only state until an operator removes it by hand. `profile_lock.gd` is byte-identical to 61cdd1c/3742bf3 (`2072aef8…`): leftover `<lock>.reclaiming` guard blocks reclaim (`:130-133`), lock directory without `owner.json` is `invalid_owner` forever (`:106`). The observed-PID/token reclamation path exists only in test code and, per finding 1, is not even exercised by this lab's counted checks.
- Shared read-only `contested` refusal in the same process was exercised here (lab `:173-181` and the probe's lease use); it is not process-death verification.
- Native/platform: macOS APFS only. `OS.create_process` startup latency of roughly 190 ms for the pinned binary on this volume is the trigger for finding 1 and will differ elsewhere.

## Not verified

- Real SIGKILL or power loss between filesystem calls; directory-entry fsync; Windows or Linux rename, `make_dir` and directory-removal semantics.
- The 13 process-contention and death-reclamation checks: not executable in this harness (finding 1). No claim is made about them in either direction.
- PID reuse and any production stale-owner verifier.
- Rendered GUI, gamepad, audio, hardware, export packages, CI, PR review, merge.
- The other new final review (`j40-final-step`), by instruction; see the independence disclosure for the one accidentally printed sentence.

## Disposition

**Pass** for the repaired software scope of J40 at `edd3c91f7d96dde52955fc07efe46c7ca64db604`. The three confirmed follow-ups from `3742bf3` (deleted-profile reload retaining and resurrecting progression; failed save dropping the preserved invalid-temp path; explicit quarantine adopting a reappeared valid profile under a false message) are fixed and independently reproduced with the pinned engine through the real menu scene. The 78, 44 and 262 counts reproduce. Follow-up required on the `menu_save_lab` harness (finding 1): it drops 13 of its 18 real-process checks from its count and fails 3 of 5 runs as shipped, so its process-contention and deliberate-control claims must be corrected or the harness repaired before being cited. Finding 2 is a low operability residual. No hardware, platform, release or milestone acceptance is implied.
