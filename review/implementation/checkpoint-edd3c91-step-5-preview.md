# Independent narrow J40 final recheck

Date: 2026-12-03 UTC. Reviewer route: Pi, `stepfun/step-5-preview`, medium reasoning. No other agent or model was invoked, and no other new final review was consulted.

## Candidate and isolation

- Exact candidate: `edd3c91f7d96dde52955fc07efe46c7ca64db604` (`Clear stale profile state after reload`). Live-checkout HEAD matched at startup, then moved to `d56744828a5ab467996d0bdc88335e7d18fb3ea3` during the review due to other active work. Every source read and execution used the frozen archive of the exact candidate above.
- Engine: `/opt/homebrew/bin/godot`, `4.7.2.stable.official.ed1daf0bf`, SHA-256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.
- Source was frozen with a plain private `git archive` at `/tmp/roadstorm-j40-final-edd3c91-20261203/source.tar`, SHA-256 `6477e3e0d5d96bdb94a7388e9b6f41d6ae3bbbd427c156f1046286c0b4c7d5cb`. No clone, worktree, branch, commit, push or other Git mutation was made.
- Every lab run used a new private job directory, HOME, XDG cache/config/data directory, TMPDIR and Godot lock. The focused probe used a separately extracted archive, import cache, process and data directory.
- No production file was edited. No GUI, training, export or package launch was run. No process associated with the private review root remained at the end.

Key pinned-source SHA-256 values:

```text
dea05a948d49fd166a58617970d3d3f9104d46a07686b9a358ff24c4be3fe314  src/boot/main_menu.gd
6dd87c158d8a48832d355fedb5a28093730bb310e511f59d86fcdf62b271d3c0  src/save/profile_session.gd
deb19a5a7b954444903b3c3edfdafcbad6c74037eddeda21cb1992a57921ebc4  tools/menu_save_lab/profile_runtime_checks.gd
550107c469d86726841bcc9310a84ee71ae7c1d0e62e14b8aab2e39c47a35ecb  tools/menu_save_lab/menu_profile_checks.gd
```

## Verdict

**Changes required for clean checkpoint verification.** The three repaired production behaviors pass independent real-menu and real-filesystem probes. However, the canonical `menu_save_lab` is nondeterministic: all four retained runtime logs contain a late child-process `SCRIPT ERROR`, three runner attempts failed and skipped their deliberate controls, and the one runner attempt that reported `PASS` retained the same error after its log check. This is a validation-harness integrity defect, not evidence of profile data loss, but it prevents treating the exact 78+44-plus-controls result as clean.

## Repaired production behaviors

### 1. Deleted profile reload no longer retains or resurrects old progression: pass

Paths: `src/boot/main_menu.gd:199-204`, `src/save/profile_session.gd:85-93`, `tools/menu_save_lab/profile_runtime_checks.gd:290-317`.

The lab's new real-menu case and the independent probe both exercised external deletion of primary and backup, a stale save, the actual `Reload latest` button, and the next save.

Observed independently:

```json
{"deleted_stale_save":{"backup_exists":false,"code_status":"Profile read-only (stale_writer): Saved profile was removed. Reload before saving.","primary_exists":false,"read_only":true,"save_disabled":true},"deleted_reload":{"credits":0,"flow_valid":false,"generation":1,"menu_valid":false,"read_only":false,"recovered":false,"status":"No saved profile yet. Defaults shown; Save to create one."},"deleted_next_save":{"credits":0,"generation":1,"ok":true,"status":"Profile saved. Generation 1."}}
```

The stale generation-6 profile was not rewritten. Reload cleared both menu and flow validity, exposed fresh defaults, and the next save created generation 1 with zero credits.

### 2. Invalid raw temp is preserved and its failure evidence path is returned: pass

Paths: `src/save/profile_session.gd:104-115`, `src/save/profile_session.gd:186-198`, `tools/menu_save_lab/profile_runtime_checks.gd:340-364`.

With valid generation 1, raw invalid temp bytes `ff 00 3f 05`, and injected `primary_flush` failure, the independent probe observed:

```json
{"code":"write_failed","message":"atomic write failed (Can't create); previous primary preserved","message_contains_path":false,"ok":false,"path":".../profile.json.tmp.corrupt-bd7cd851d71f0e37e3141b1026901ab0","path_count":1,"raw_exact":true,"temp_exists":false}
```

The service result now carries the exact preserved path and the file at that path contains the original raw bytes. The menu's generic failure text still does not print the path, but the prior requirement allowed the result or the message; the result path is present and was independently exercised.

### 3. Explicit quarantine refuses a concurrently reappearing valid profile: pass

Paths: `src/save/profile_session.gd:137-146`, `src/boot/main_menu.gd:340-346`, `tools/menu_save_lab/profile_runtime_checks.gd:362-363`.

The independent probe used the real menu: corrupt-only startup, first Save to offer quarantine, external restoration of valid generation 7 with 777 credits, then the explicit create press.

Observed:

```json
{"quarantine_reappearance":{"disk_exact":true,"flow_valid":false,"menu_valid":false,"read_only":true,"save_disabled":true,"status":"Profile read-only (stale_writer): A valid profile is available. Reload it before changing progression."},"quarantine_reload":{"credits":777,"generation":7,"menu_valid":true,"ok":true,"status":"Loaded profile generation 7."}}
```

The restored bytes were untouched, no progression was published, writes were disabled, and explicit reload adopted generation 7.

## Full menu lab reproduction and remaining serious issue

Command used for each attempt:

```sh
HOME=<private-home> \
XDG_CACHE_HOME=<private-cache> \
XDG_CONFIG_HOME=<private-config> \
XDG_DATA_HOME=<private-data> \
TMPDIR=<private-tmp> \
ROADSTORM_JOB_DIR=<private-job> KEEP_SCRATCH=1 \
sh /tmp/roadstorm-j40-final-edd3c91-20261203/source/tools/menu_save_lab/run_validation.sh \
  --project /tmp/roadstorm-j40-final-edd3c91-20261203/source \
  --godot /opt/homebrew/bin/godot \
  --lock <private-lock> --log <private-log>
```

Four independent attempts produced:

| Attempt | Runtime | Menu | Deliberate controls | Runner | Retained runtime log |
| --- | --- | --- | --- | --- | --- |
| 1 | 78 checks, 0 failed | 44 checks, 0 failed | skipped | FAIL | late `SCRIPT ERROR` |
| 2 | 78 checks, 0 failed | 44 checks, 0 failed | both rc=1, expected | PASS | late `SCRIPT ERROR` |
| 3 | 78 checks, 0 failed | 44 checks, 0 failed | skipped | FAIL | late `SCRIPT ERROR` |
| 4 | 78 checks, 0 failed | 44 checks, 0 failed | skipped | FAIL | late `SCRIPT ERROR` |

The retained error is:

```text
J40_RUNTIME_SUMMARY {"checks":78,"failed":0,"failures":[],"pass":true}
SCRIPT ERROR: Cannot call method 'store_string' on a null value.
          at: _write (res://tools/menu_save_lab/profile_runtime_checks.gd:47)
          GDScript backtrace (most recent call first):
              [0] _write (res://tools/menu_save_lab/profile_runtime_checks.gd:47)
              [1] _hold_child (res://tools/menu_save_lab/profile_runtime_checks.gd:391)
              [2] _run (res://tools/menu_save_lab/profile_runtime_checks.gd:67)
```

This is a real race in the validation path:

- `tools/menu_save_lab/profile_runtime_checks.gd:168-215` creates holder/contender child processes, and `:384-398` has the holder write `ready.json`.
- `tools/menu_save_lab/run_validation.sh:92-95` waits for the top-level Godot process and immediately greps `runtime.log`.
- `run_validation.sh:121-125` copies that same log later. In attempt 2 the child error arrived after the line-95 grep but before the line-122 copy, so the runner printed `PASS` while its retained evidence contained `SCRIPT ERROR`.
- In attempts 1, 3 and 4 the error arrived before the grep, so the runner set failure and skipped both deliberate controls at `run_validation.sh:118-120`.

The exact child scheduling sequence was not fully isolated, but the late write and false-pass window were reproduced. Required follow-up: make the runtime lab reap or synchronously own every child before summary/scratch cleanup, and make the runner rescan stabilized logs after all controls. Add a regression asserting that no retained lab log contains `SCRIPT ERROR` or `ERROR`. Until then, the 78+44 counts are reproducible but the canonical proof is not clean.

## Focused independent probe

A separate GDScript probe used a fresh archive extraction and import cache. It exercised the real `ProfileStore`, `ProfileSession`, `MainMenu` scene, injected write failure and real files. Result:

```text
FOCUSED_PROBE_SUMMARY {"checks":18,"failed":0,"failures":[],"pass":true}
```

The probe log contains no `SCRIPT ERROR`, `ERROR`, parse or load failure. Expected Unicode warnings appeared while the raw invalid temp was decoded for diagnostics; the raw evidence bytes themselves were verified exactly.

Artifacts:

```text
/tmp/roadstorm-j40-final-edd3c91-20261203/logs/menu-validation.log
/tmp/roadstorm-j40-final-edd3c91-20261203/logs/menu-validation-2.log
/tmp/roadstorm-j40-final-edd3c91-20261203/logs/menu-validation-3.log
/tmp/roadstorm-j40-final-edd3c91-20261203/logs/menu-validation-4.log
/tmp/roadstorm-j40-final-edd3c91-20261203/logs/focused-probe.log
/tmp/roadstorm-j40-final-edd3c91-20261203/focused_probe.gd
```

## Recorded limits observed

- Production stale-lock recovery remains fail-closed. `ProfileSession.verifier` defaults to an invalid `Callable()` at `src/save/profile_session.gd:41`, is passed to the lock at `:213`, and `src/boot/main_menu.gd` never supplies one. `src/save/profile_lock.gd:113-123` therefore returns read-only `contested` for an unverified owner.
- The 78 runtime checks include death reclamation only after the test observes the exact owner PID/token, terminates that PID and observes exit (`profile_runtime_checks.gd:200-215`). This is not production stale-owner verification, and shared read-only behavior was not reported as process-death verification.
- Native verification was macOS only. No Windows/Linux filesystem, network-filesystem, power-loss, fsync, directory-durability, PID-reuse, rendered GUI, hardware, gameplay, milestone or release claim is made.

## Disposition

The repaired production delta passes the narrow deleted-reload, invalid-temp-evidence and quarantine-reappearance scope. The checkpoint as a whole still requires a lab-harness fix and one clean 78+44 run with both deliberate controls before a pass verdict can be recorded.
