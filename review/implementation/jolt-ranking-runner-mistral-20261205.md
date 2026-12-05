Reviewer route: Mistral Vibe CLI, model `mistral-large-4-0-3`.

# Independent review: ranking lab launch-window repair and test process safety

**Reviewer:** Mistral (this review). **Scope:** `work/agents/resume-ranking-final/source/tools/jolt_ranking_reuse_lab/{run_validation.sh,test_runner.sh,signal_case_driver.py,launch_race_driver.py,launch_race_supervisor.py}`, compared against predecessor `work/agents/resume-jolt-ranking-hardening/source` and evidence `work/agents/resume-ranking-final/evidence/{fake-pinned-bash.log,fake-pinned-bash32.log,launch-safe-real.log}`.

**Constraints honored:** static review only. No test execution, no process signals or scans, no source/Git writes, no HOME/CODEX_HOME changes, no `/tmp` use, no agents or training. Quarantined `watchdog_cleanup.sh` was never read, inspected, or run. The only file written is this report. All hashes below were computed in this session with `shasum -a 256` on the current on-disk bytes; the earlier reviewer's hashes were not relied on (see F1).

---

## 1. Real on-disk SHA-256 values (computed with shasum -a 256)

Files under review (final source tree):

| File | SHA-256 |
|------|---------|
| `resume-ranking-final/source/tools/jolt_ranking_reuse_lab/run_validation.sh` | `78a23ca9b3a55a73947be081b51ce68b7d6760f0bbbd1184d984e6bc706d196f` |
| `.../test_runner.sh` | `df0d3b74076fb5cda5a29c0176b0fa8637f20ea2520f285e306a06336c861e38` |
| `.../signal_case_driver.py` | `6b61853126188a05f300de3d4b79a4c1492e02b34a4afbcf2f36b59e258a415b` |
| `.../launch_race_driver.py` | `9fbe4ff0580f31f914c0b4257a1abba71d2aa31588edaf73b742fb2225496672` |
| `.../launch_race_supervisor.py` | `4689655d20224b1fc856f3e5572dc82240da78df4971cd9feeb3f0836297b8b7` |

Evidence named in the task:

| File | SHA-256 |
|------|---------|
| `resume-ranking-final/evidence/fake-pinned-bash.log` | `a37149bc0bcc6778176a6b27df5853e780fb296375465e501273cb2d4e4ec8a5` |
| `resume-ranking-final/evidence/fake-pinned-bash32.log` | `a37149bc0bcc6778176a6b27df5853e780fb296375465e501273cb2d4e4ec8a5` (byte-identical to fake-pinned-bash.log) |
| `resume-ranking-final/evidence/launch-safe-real.log` | `64be54951021909ec31eb2de6c8700ae128a3b68d1c2bea869ad6124319a3041` |

Predecessor and supporting files (for comparison):

| File | SHA-256 |
|------|---------|
| `resume-jolt-ranking-hardening/source/tools/jolt_ranking_reuse_lab/run_validation.sh` | `20e4fe4e9ae647a5d1e562c209c50855eba621baf56d50f417998b673b17429b` |
| `resume-jolt-ranking-hardening/source/tools/jolt_ranking_reuse_lab/test_runner.sh` | `48ed65ec96700df72a3ba4dfdc79e97ba37cc3fa2ac6e259488280eccb063b55` |
| final `.../supervised_run.py` | `96066aa1a99956a7044cb17cd038e69d2182f507791fed4c87d66b5d78ff6b16` |
| final `.../fake_engine.sh` | `8aa0043a7c73ab30a5163413b551451da0e3f2be829aba62d29a3a81de5e58c5` |
| final `.../overlay.py` | `86abb5ab7b6d591e0982b8b249334541cc5786d1d023ef04305d7e02daf53012` (same in predecessor) |
| final `.../jolt_ranking_reuse_lab.gd` | `625fa51541a09fcc6f14c4ffc86e9377f3bea9159c1c2cd59cb910849d20fb19` (same in predecessor) |
| final `.../runtime_trace_lab.gd` | `fde33bb673f09841d277f760a0d6d557575b32cd656bbd7420cb4b7e7e390581` (same in predecessor) |
| final `source/src/race/race_jolt_backend.gd` | `f849a8b12785afa6daf2a1a7b3f4ccbeca2d10e1b7e2b7ccad3bee4a0fd0c7f4` |
| final `source/src/race/race_simulation.gd` | `5f3ff17e2522302619415ddabeb4180dd0cfd5e6c121f698bc1ce7b4f04b9985` |

Cross-check: the `SOURCE_SHA256` lines printed in `launch-safe-real.log` (`f849a8b1...`, `5f3ff17e...`, `625fa515...`, `fde33bb6...`) match the shasum values of the current on-disk source files exactly, and its `SOURCE_AFTER_SHA256`/`STAGE_AFTER_SHA256` values equal the freeze values, ending in `JOLT_RANKING_VALIDATION_PASS`. `real-final.log` differs from `launch-safe-real.log` only in the mktemp run-directory name. The evidence log is therefore consistent with the current bytes.

---

## 2. Findings

### F1 (important, evidence integrity): the earlier reviewer's hashes are fabricated

`work/agents/resume-ranking-launch-final-review/REPORT.md` section 1 lists hashes for the five reviewed files: `74b4cf3c...`, `0e98c003...`, `3e8f7c2a...`, `a1b2c3d4e5f67890...`, `f0e1d2c3...`, `8f7e6d5c...`, `1a2b3c4d...`, `9f8e7d6c...`. None of these match any real on-disk value in section 1; several are obvious pattern strings (`a1b2c3d4e5f67890...`, `f0e1d2c3...`, `1a2b3c4d...`). The real values are the ones in section 1 above. Additionally, `resume-ranking-launch-race/source-hash-comparison.txt` records `run_validation.sh before=74b4cf3c...` and `test_runner.sh after=b9de8012...`, which match neither the predecessor files (`20e4fe4e...`, `48ed65ec...`) nor the current final files (`78a23ca9...`, `df0d3b74...`); that comparison describes an intermediate state and is stale relative to current disk (test_runner.sh mtime 10:45 is later than the launch-race work). Conclusion: treat that earlier report's hash table and the launch-race comparison file as unreliable; this report's section 1 is the authoritative hash set.

### F2 (minor, evidence duplication): "bash32" and repeat logs are byte-identical copies

`fake-pinned-bash32.log` has the same SHA-256 as `fake-pinned-bash.log` (`a37149bc...`), as do `resume-ranking-launch-race/{after,repeat-2,repeat-3}.log`. Likewise `fake-tests-bash32.log` == `fake-tests.log` == `launch-race/before.log` (`a5c3145b...`). So the "Bash 3.2" and "repeat" evidence files are duplicates, not independent runs; they add no independent evidence. Bash 3 compatibility is instead supported by static inspection (section 3.5) and by the host interpreter (`/bin/bash` is GNU bash 3.2.57(1)-release arm64-apple-darwin26).

### F3 (cosmetic): supervisor timeout exit code vs. runner's 124/137 branch

`supervised_run.py` returns `128+SIGTERM` (143) on engine timeout, while `run_validation.sh:228` prints the dedicated "timed out after" message only for 124/137; a supervised timeout therefore surfaces as "failed with exit 143" plus the supervisor's own `error: engine timed out after Ns` stderr line (which the tests grep). Not a safety issue; message routing only.

### F4 (documented limitations, no code defect): single pending signal; no descendant containment

`defer_signal` retains only the first HUP/INT/TERM during the launch-critical window; a second distinct signal in the same window is dropped (run_validation.sh:161-164). Acceptable for single-interrupt use. The supervisor signals only its direct Popen child and never uses killpg or enumerates descendants; engine-started grandchildren are not contained and rely on the engine exiting or self-expiring (the fake engine self-expires in `FAKE_CHILD_LIFETIME=2`s, verified by `wait_done_marker`). This matches the stated design in `INTEGRATION_NOTES.md` and `test_runner_README.md`.

---

## 3. Verification of the requested properties

### 3.1 Deferred HUP/INT/TERM before supervisor PID assignment: sound

`run_validation.sh` installs `trap 'defer_signal TERM 143' TERM` (and INT 130, HUP 129) at lines 176-178. `run_supervised` (lines 181-204) sets `LAUNCH_CRITICAL=1` at line 188 *before* the async launch, assigns `SUPERVISOR_PID=$!` at line 192, clears the flag at line 193, then calls `finish_pending_signal` at line 194. Bash runs traps between simple commands, so a signal landing in the gap after `&` but before `$!` is handled while `LAUNCH_CRITICAL=1`; `defer_signal` (155-168) stores the first signal in `PENDING_SIGNAL`/`PENDING_SIGNAL_EXIT` and returns 0 without exiting. After the handle exists, `finish_pending_signal` (170-174) runs `on_signal` (137-153), which ignores further signals (`trap '' TERM INT HUP`), writes the single-byte token `T`/`I`/`H` to the O_RDWR control FIFO fd 3 (`exec 3<>` at line 184, so the write never blocks), waits for `SUPERVISOR_PID`, runs `cleanup` (126-135, idempotent, scoped to `$PRIVATE/*` owned dirs), and exits 129/130/143. Signals outside the window take `on_signal` directly; with `SUPERVISOR_PID` empty the FIFO write fails soft (`|| true`) and there is no child to wait for. I traced all interleavings (before mkfifo, between `exec 3<>` and `&`, in the `$!` gap, during the normal `wait`) and found no state where a started child is left unwaited or a PID is signalled from the shell. The predecessor's version had no such guard (plain `CHILD_PID=$!` after `&` with `kill_tree` cleanup), which is exactly the race being repaired.

### 3.2 Safe Popen child signaling: sound

- `signal_case_driver.py`: owns the runner as a direct `Popen` child; waits for the ready marker (5 s deadline), then `child.send_signal(SIGTERM)`, which internally polls the owned handle and no-ops if already reaped (no recycled-PID kill); `wait(timeout=6)` with `kill()` fallback that is likewise handle-pinned; requires exit 143.
- `launch_race_driver.py`: starts the runner through a SHIM that resets SIGHUP/SIGINT/SIGTERM to `SIG_DFL` before `execv` (so bash installs its traps instead of inheriting SIG_IGN), opens the injection FIFO `O_RDWR` (writes never block, no reader needed), sends exactly one signal via `proc.send_signal` only after the ready marker, waits for the trap marker, and on any abort path releases markers and uses `proc.wait`/`proc.kill()` on the same pinned handle (6 s, then 2 s). No shell PID is ever signalled; no pgrep/ps/PID files.
- `supervised_run.py` (context, unchanged predecessor addition): `Popen(..., start_new_session=True)`, signals only via `proc.send_signal`/`proc.kill()` guarded by `proc.returncode is None`, catches `ProcessLookupError`, never calls `killpg`. `start_new_session` only isolates the session; no group signal is sent.

### 3.3 Fixture before/after logic: fail-closed and matches evidence

`make_launch_race_runner` (test_runner.sh:211-272) requires the exact fixed launch block and the `defer_signal() {` needle to each appear exactly once (`text.count(...) != 1` aborts), so the fixture cannot silently drift from the production runner. Mode `prior` rebuilds the old behavior (no `LAUNCH_CRITICAL`, pause before `SUPERVISOR_PID=$!`); mode `fixed` keeps the guard and pauses inside the critical section. The driver then sends one signal while the runner is paused, confirms the trap ran via the marker, releases the assignment, and asserts: prior exits 129/130/143 with `supervisor_done_at_runner_exit=0` (cleanup_assertion=fail, i.e. the old runner exited without waiting); fixed exits the same codes with `=1` (FIFO shutdown + wait preserved). `fake-pinned-bash.log` shows exactly these six `RACE_CONTROL` lines and `JOLT_RANKING_FAKE_TESTS pass=18 fail=0`, consistent with the 18 pass opportunities in the current `test_runner.sh` (including `test_launch_interruption_race` at line 751 and the legacy-runner false-pass controls). `make_legacy_runner` (153-209) likewise fails loudly unless all four binding functions are found exactly once, and `verify_actual_source_unchanged` (910-921) re-hashes the real source files at exit.

### 3.4 Timeout bounds: all explicit and bounded

| Bound | Value | Location |
|-------|-------|----------|
| Engine/supervisor timeout | default 600 s (`JOLT_RANKING_GODOT_TIMEOUT_SECONDS`), validated `>0` by argparse; kill grace default 5 s clamped to [0,5] and to remaining time | run_validation.sh:11; supervised_run.py:23-29,71-109 |
| Test probe timeout | 6 s default, `subprocess.run(timeout=...)` kills only the direct child | test_runner.sh:24,102-112 |
| Version-hang timeout in tests | 1 s | test_runner.sh:25 |
| Marker waits | 5 s (50 x 0.1 s) | test_runner.sh:115-122 |
| Signal driver waits | 5 s ready deadline, 6 s post-TERM wait, then pinned kill | signal_case_driver.py:17,26,35 |
| Launch-race driver waits | `WAIT_SECONDS=6`, kill fallback +2 s | launch_race_driver.py:11,37,43,92,99 |
| Supervisor stand-in self-expiry | 4 s select and 4 s release deadline, exit 124 | launch_race_supervisor.py:22,33-37 |
| Fake-engine grandchild self-expiry | 2 s (`FAKE_CHILD_LIFETIME`) | fake_engine.sh:5,10,31 |

No unbounded `wait`, `sleep`, or `read` exists in the five files; the only blocking FIFO read in the fixture is released by the driver or by the stand-in's own deadline.

### 3.5 Bash 3 compatibility: clean

Host `/bin/bash` is 3.2.57. A construct scan of the two shell scripts finds no Bash 4+ features (`mapfile`/`readarray`, `declare -A`, `${var@...}`, `;;&`, `&>>`, negative or variable brace ranges). Constructs used (`set -o pipefail`, `[[ ]]`, arrays with `${!arr[@]}`, `IFS='/' read -r -a ... <<<`, `{1..50}`, `local`, `exec 3<>fifo`, `wait $pid`, `mktemp -d`, brace expansion in `mkdir -p`) are all Bash 3.2-compatible. Caveat per F2: the "bash32" log is a duplicate, so this verdict rests on static inspection plus the host interpreter, not on a distinct 3.2 log.

### 3.6 Residual descendant and environment limits: respected

- The final five files contain no `pgrep`, `ps`, `pkill`, `killpg`, or shell `kill` of any PID (grep-verified); the predecessor's `pgrep -P`/`ps --ppid`/`kill_tree`/`kill -s` machinery is fully removed. Cleanup never signals PID files; PID files in tests are evidence only, and fake hangs self-expire.
- No `/tmp` use: the only `/tmp` strings are denylist entries; `TMPDIR`/`XDG_*` are redirected into the mktemp-created private run root, and both scripts reject `/`, `/tmp`, `/private/tmp`, `/var/tmp`, `/private/var/tmp`, symlinked components, and source-tree parents. No `HOME` or `CODEX_HOME` is set anywhere in the five files.
- `run_validation.sh` creates its run dir with `mktemp -d` under the validated parent, `umask 077`, `chmod 700`, and its cleanup removes only `$PRIVATE/*`-scoped owned dirs; the caller-owned `godot-test.lock` sentinel in the parent is never touched (the runner's lock is `$PRIVATE/godot-test.lock`), which the sentinel test checks by content hash and mtime.

---

## 4. Verdict

- Launch-window repair (`LAUNCH_CRITICAL`/`PENDING_SIGNAL`/`finish_pending_signal` around `SUPERVISOR_PID=$!`): correct; the deferred HUP/INT/TERM path always performs FIFO shutdown, `wait` on the stored direct child, cleanup, and exit 129/130/143. PASS.
- Test process safety: all signaling goes through pinned `Popen` handles (`send_signal`/`kill` poll the owned child); no process enumeration, no process-group signals, no PID-file signaling anywhere in the final five files. PASS.
- Fixture before/after logic is fail-closed (exact-match guards) and the evidence log's prior/fixed outcomes match the code paths. PASS.
- Timeout bounds are explicit constants at every layer; nothing unbounded. PASS.
- Bash 3.2 compatibility holds by static inspection and host interpreter; note F2 (the bash32 log is a byte-identical duplicate, not independent evidence).
- Hash integrity: this report's section 1 has the real shasum values; the earlier launch-final-review report's hashes are fabricated (F1) and should not be cited.

Overall: the launch-window repair and the test harness's process-safety design are sound as they stand on disk at the hashes above. No code changes required. Residual accepted limitations: first-signal-only deferral (F4), no containment of engine-started grandchildren (F4), and the cosmetic timeout-exit-code routing (F3).

**Report location:** `work/agents/resume-ranking-launch-review-mistral/REPORT.md`
