Reviewer route: Mistral Vibe CLI, model `mistral-large-4-0-3`.

# Review: Roadstorm host-lab runner safety repair

Reviewer scope: static review only of
`work/agents/resume-host-runner-safety/source/tools/jolt_host_preparation_lab/`
(`run_validation.sh`, `supervised_run.py`, `fake_engine.py`, `test_runner.py`,
`README.md`), compared against the old runner
`work/agents/resume-host-preparation-final/source/tools/jolt_host_preparation_lab/run_validation.sh`
and the task evidence `work/agents/resume-host-runner-safety/evidence/RUNNER_SAFETY_REPORT.md`
(plus `evidence/fake-tests.log`, `evidence/coordinator-fake.log`,
`work/agents/resume-host-preparation-final/RUNNER_SAFETY_NOTES.md`).
No tests were executed, no processes were signalled or scanned, no source or
Git state was modified, HOME/CODEX_HOME were not set, /tmp was not used, no
agents were spawned, nothing was trained, and the quarantined
`watchdog_cleanup.sh` was not read, run or inspected.

## Exact SHA-256 (computed by reviewer, `shasum -a 256`)

| File | SHA-256 | Matches evidence report |
|---|---|---|
| new `run_validation.sh` | `477ec43d25ab681479a17fbe47c909adec1e63880c72a3687afcf75951a696f4` | yes |
| new `supervised_run.py` | `1aba8060d070c1d069b9adad499f793647d79926ff3fbfac4cad4187690e17fe` | yes |
| new `fake_engine.py` | `e1b0566ea2d32878b37024aa060c327dea7e2f72e91f9c9942632c93b4edc97c` | yes |
| new `test_runner.py` | `44c7854461560248eb065946ca8900cdaeda4f70dc497611faf1286679aa8267` | yes |
| new `README.md` | `b88b2d81b285366aa9356e286c292371b52cfc691e3faf31f7787fea4ecf33ef` | yes |
| `validate_jolt_host_preparation.gd` (new) | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` | yes |
| `validate_jolt_host_preparation.gd` (old) | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` | byte-identical to new (diff empty) |
| `evidence/RUNNER_SAFETY_REPORT.md` | `6061c41e0d615ee4f796f81734c6889cb6d9ae8e54133332c9903c4f4a0520a8` | n/a (the report itself) |
| `evidence/fake-tests.log` | `ff7836a2ae35f9789a8caef3fba511c15aebe8ab9730876218b9c7e7caaea94a` | yes |
| old `run_validation.sh` | `8d1aa00161c750aa7666924dd784d3e7f5c12c13ba6eb3e2259596d87901952b` | n/a (input under review) |
| `RUNNER_SAFETY_NOTES.md` (input) | `e707d5c42b78547d074e774a79fcc24017fb58f5fa873fd1e8adee039a251461` | yes |
| ranking `supervised_run.py` (provenance) | `96066aa1a99956a7044cb17cd038e69d2182f507791fed4c87d66b5d78ff6b16` | yes; contains the required `--lock` argument that the new helper removed |
| old lab `README.md` | `4b372c395b04192ab331b9c35ce663ba11ac76a15908fe7bb49e018179c438d9` | n/a |

All nine hashes claimed in `RUNNER_SAFETY_REPORT.md` reproduce exactly.

## Old runner hazards (confirmed by diff)

Old `run_validation.sh` (lines 60-72): on HUP/INT/TERM it ran
`ps -o pgid= -p "$active_pid"`, and if the pgid equalled the saved PID it sent
`kill -TERM -- -$active_pid`, `sleep 1`, then an unconditional
`kill -KILL -- -$active_pid` to the numeric group; otherwise a direct
`kill -TERM $active_pid`. If the group disappeared and its ID was reused, the
group KILL could hit unrelated processes; the direct-PID fallback had the
analogous reuse risk. It also used external `timeout -k 5`. This matches
`RUNNER_SAFETY_NOTES.md` exactly. The new runner contains no `ps`, `pgrep`,
`pkill`, `kill -`, `-- -PID`, or saved numeric PID used for signalling (grep
verified); the only removals are `rm -f`/`rm -rf` of the stage and FIFO.

## Findings

### 1. Direct-child Popen signal identity — sound

`supervised_run.py:57` launches with `subprocess.Popen(..., start_new_session=True)`;
all signalling goes through the handle only: `proc.send_signal(sig)`
(line 73) and `proc.kill()` (line 86), each guarded by `proc.returncode is None`,
with `ProcessLookupError` swallowed and a final `proc.wait()` (line 89) that
reaps. There is no `os.kill` with a saved numeric PID anywhere. The identity
argument is correct: an exited-but-unreaped direct child is a zombie, so its
PID cannot be recycled until `wait()`/`poll()` sets `returncode`; after that
no signal is sent. `start_new_session` is setsid in the child before exec
(job-control isolation only); no `killpg`/group signal exists. The shell side
never signals at all; it forwards H/I/T tokens over the FIFO and `wait`s on
the saved `$!`. The engine child does not inherit the control fd 3 because
`Popen`'s default `close_fds=True` closes it, so the supervised child cannot
inject control tokens.

### 2. FIFO interruption and launch races — sound

Per `run_bounded` (new lines 105-123): the FIFO is `mkfifo`+`exec 3<>` (O_RDWR,
so trap writes never block) before launch; `launch_critical=1` covers the
async launch until `supervisor_pid=$!` is saved (line 116); a signal in that
window is deferred by `defer_signal` into `pending_signal` and replayed by
`finish_pending_signal` (line 118) only after the handle is saved; otherwise
`on_signal` writes one token to fd 3 and waits for the supervisor. Signals
before fd 3 exists fail the `printf` harmlessly (`|| :`) with no child to
signal. First signal wins if several arrive in the window; later ones are
dropped, which is sufficient for termination. In the supervisor, signals
arriving before/during `Popen` are queued in `requested` and handled right
after launch, so no signal is lost; `drain_control` reads up to 16 bytes and
maps every T/I/H token. The control FIFO is removed and fd 3 closed after
each `wait`. Residual risk is minimal and documented (see test bugs below for
the harness side).

### 3. Timeout and exit handling — sound

Timeout: `deadline = started + timeout`; on expiry the supervisor prints an
error, sends SIGTERM to the still-unreaped child, waits a grace capped at
`min(kill_grace, remaining to deadline+kill_grace)` (kill_grace validated
`0 <= x <= 5`), polling at 20 ms, then `proc.kill()` on the same unreaped
handle, `proc.wait()`, and returns `128+15 = 143`. Forwarded HUP/INT/TERM
return 129/130/143. Normal exit returns `proc.returncode`. Launch failure
returns 127; bad arguments return 2. The shell propagates `wait` results
through `run_bounded`, so a version/import timeout exits 1 via `fatal` and a
mode timeout surfaces as rc 143 in the mode checker. One doc imprecision:
README says "the runner returns 143 for timeout", but the top-level runner
exits 1 on timeout (143 is the supervisor/`run_bounded` code); the tests
assert rc 1, so behavior and tests agree — only the README sentence is loose.

### 4. Real/fake mode checks — preserved and exercised

The pin `4.7.2.stable.official.ed1daf0bf` is byte-compared with `cmp` against
`--version` output; import output is grepped for error patterns; each of the
four modes requires exactly one `JOLT_PREPARATION_SUMMARY` line, a matching
`control` marker, `deliberate_violation is bool(control)`, and exact
exit-code/failure-text expectations (positive and `pending-actual-body`:
rc 0, pass, failed 0; the two negative controls: rc 1, pass false, exact
failure strings). `fake_engine.py` reproduces the gates (`bad-version` prints
"PIN extra" so `cmp` fails; `version-error` exits 7; `import-error` prints an
ERROR line; hang modes self-expire via `signal.alarm(4)`). The diff shows the
mode logic, error regex, source freeze/hash list, and output artifacts are
unchanged from the old runner; only the supervision block changed. The
recorded `fake-tests.log` shows all four classifications plus the three gate
failures and the final `HOST_RUNNER_FAKE_TESTS pass=11 ...` line.

### 5. Path isolation and cleanup — sound

`safe_private_path` resolves symlinks and requires the path to be strictly
inside the selected task dir (parent of the resolved project) and strictly
outside the project checkout; `--output-dir` must not exist (including as a
dangling symlink); `TMPDIR`/`XDG_CACHE_HOME`/`XDG_DATA_HOME`/`XDG_CONFIG_HOME`
are required, validated the same way, and exported; per-mode subprocess env
dirs live under `$stage/env/<mode>`; `umask 077`; the stage is
`mktemp -d` under `--stage-root`. `HOME` is never read as identity or modified
and Git is never touched (tar excludes `.git` and friends). The EXIT trap
closes fd 3, removes the FIFO and `rm -rf`s the stage; tests assert
`stage-root` is empty after every case. `/tmp` is never used.

### 6. Limitations for unsupervised descendants — explicitly documented

Stated in three places that agree: the `supervised_run.py` docstring, the
README ("Limit: descendants are unsupervised... session isolation is not
descendant containment"), and the evidence report. Grandchildren are never
enumerated, signalled or reaped; a descendant can outlive the direct child and
must expire on its own (the fake engine's 4 s alarm is the test-side bound).
The repair does not overclaim containment, matching the coordinator's
instruction to preserve the ranking lab's limitation.

### 7. Bugs and weaknesses in the test (`test_runner.py`)

Non-blocking, but real:

1. The legacy ("prior") fixture does not inject the pause hook: after
   `needle.replace("\tsupervisor_pid=$!\n", "")` the later
   `replacement.replace("\tsupervisor_pid=$!", hook + ...)` finds no target, so
   no hook is inserted. `launch_case(..., fixed=False)` therefore fails at
   `assert wait_for(root / "launch-ready")` after a 4 s stall — the injected
   signal is never sent and `rc == 128 + sig` is never evaluated. The legacy
   control still proves the old shape is unsafe (AssertionError is expected
   and caught), and the `wait: '': not a pid or valid job spec` diagnostic is
   visible in `fake-tests.log`/`coordinator-fake.log`, but the control does
   not deterministically exercise the missing wait/forward in the launch
   window as the comment claims.
2. In `launch_case`, `(root / "inject.fifo").open("w")` is an unbounded
   blocking open. If the runner processes the deferred signal and closes fd 4
   before the test opens the FIFO for writing, the open blocks forever and the
   suite hangs (no timeout on the open). Latent deadlock; it did not trigger in
   the recorded run because the runner holds fd 4 O_RDWR from before
   `launch-ready` is written.
3. In the legacy control the runner exits 1 after `wait ''` fails while the
   backgrounded supervisor and fake keep running orphaned until the fake's
   4 s alarm kills it; the test only reaps its own direct runner. Bounded
   (~4 s) but untracked.
4. The final immutability check `assert before == {p: digest(p) for p in before}`
   only re-hashes the original key set: a file added to the lab during the run
   is not detected, and a deleted file raises FileNotFoundError instead of a
   clean assertion failure.
5. `hang_case` uses `ROADSTORM_TEST_TIMEOUT=1` with marker waits of up to 4 s.
   For the SIGTERM case the outcome is insensitive (timeout and signal both
   yield 143 plus the `term` marker), but the margin is timing-dependent.
6. Cosmetic: `make_case` copies the whole lab (including `test_runner.py`
   itself) into the snapshot, so `source-sha256.txt` hashes test artifacts too;
   `__import__("json")` is used inline. Harmless.

None of these weaken the runner's safety properties; the three fixed
launch-window cases (HUP/INT/TERM) do genuinely exercise the defer/forward path
and are recorded as passing.

## Verdict

**PASS.** The repair removes the PID-reuse-unsafe `ps` group lookup, group
TERM/KILL, sleep-and-KILL and external `timeout` from the old runner; replaces
them with FIFO-deferred forwarding plus a Popen-handle-only direct-child
supervisor with bounded timeout, grace, kill and reap; preserves the pin
gate, four-mode classification, private path/environment isolation and
cleanup; and documents the unsupervised-descendant limitation in the code,
README and evidence. Every SHA-256 in `RUNNER_SAFETY_REPORT.md` reproduces
exactly, and the recorded fake-suite output is consistent with the code's
actual exit-code behavior. The test-harness findings above (legacy control
degenerating to a marker wait, unbounded FIFO open, bounded orphan,
immutability-check scope) are minor robustness issues in the test, not safety
defects in the runner; no changes are required for the safety repair to be
accepted. Optional hardening, if desired later: give the inject-FIFO open a
timeout, make the legacy fixture insert the hook without the `$!` save, and
re-hash the lab directory listing rather than the original key set.
