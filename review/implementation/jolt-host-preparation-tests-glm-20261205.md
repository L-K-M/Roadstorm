Reviewer route: GLM 5.3 Flash through Vibe (`zai-glm-5-3-flash`).

# Final scoped review: host runner test harness fixes

Reviewer scope: static inspection only of the final harness changes in
`work/agents/resume-host-runner-safety/source/tools/jolt_host_preparation_lab/`
(`test_runner.py`, `fake_engine.py`, `README.md`), compared with the prior
review findings in `work/agents/resume-host-runner-review-mistral/REPORT.md`
section 7 and the worker record
`work/agents/resume-host-runner-test-fix/output.log`. The unchanged production
files (`run_validation.sh`, `supervised_run.py`,
`validate_jolt_host_preparation.gd`) were read only to verify the fixtures'
injection needles and control-flow claims.

Compliance: no tests were executed, no processes were signalled, scanned or
enumerated, no source or Git state was modified, HOME/CODEX_HOME were not set,
/tmp was not used, and no agents were spawned or trained. The only file written
is this report.

## Exact SHA-256 (computed by reviewer, `shasum -a 256`)

| File | SHA-256 | Matches worker output.log |
|---|---|---|
| `test_runner.py` | `81d58c477ae95748abab273180b702f0fbd98bec60c52d7b81743b83bef6433b` | yes |
| `fake_engine.py` | `a342a6c2c059c8fb32320abd1d6ad91262f079b1efbac690308b6ef8eb3ca675` | yes |
| `README.md` | `f6af7b5f3a5bc75e332d3aa3e63d693927e61eb6acf939a867507152b8e044b2` | yes |

Unchanged production/validator files re-hashed and identical to the prior
review's recorded values:

| File | SHA-256 | Prior review value |
|---|---|---|
| `run_validation.sh` | `477ec43d25ab681479a17fbe47c909adec1e63880c72a3687afcf75951a696f4` | identical |
| `supervised_run.py` | `1aba8060d070c1d069b9adad499f793647d79926ff3fbfac4cad4187690e17fe` | identical |
| `validate_jolt_host_preparation.gd` | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` | identical |

The change surface is exactly the three scoped files.

## Verification of prior review findings (section 7)

### 7.1 Prior fixture did not insert the pause hook — fixed

`make_case` (test_runner.py:109-141) now replaces the single
`launch + assignment` needle in one step. Verified against the actual
`run_validation.sh` bytes: the `launch` string and the
`supervisor_pid=$!`/`launch_critical=0` assignment each occur exactly once
(consecutive; grep-count verified this session), and the `waited` and
`cleanup` needles each occur exactly once, so every injected replacement is
deterministic and asserted with `count == 1`.

- `fixed`: `launch + hook + assignment` — the FIFO pause sits between the
  asynchronous launch and the `$!` save, i.e. inside the
  launch-before-child-handle window with `launch_critical=1`.
- `prior`: `launch + hook + '\tlaunch_critical=0\n'` — the hook is present
  and the `$!` save is genuinely removed, so `supervisor_pid` stays empty and
  the replayed signal takes the `on_signal` path that skips the
  `wait "$supervisor_pid"` block entirely (including the injected
  `supervisor-waited` printf, which sits inside that guarded block).

The prior fixture therefore deterministically exercises the legacy
launch-before-child-handle shape: deferred signal, replay after
`launch_critical=0`, token forwarded, runner exits `128+sig` without waiting
for the live supervisor, cleanup removes the stage while the gated fake child
is still alive. The old failure mode (needle not found, marker-wait stall) is
gone.

### 7.2 Unbounded blocking FIFO open — fixed

`write_fifo` (test_runner.py:74-96) opens `O_RDWR|O_NONBLOCK` (an `O_RDWR`
FIFO open never blocks and the runner's hook holds fd 4 from before
`launch-ready`), then loops on `select.select` with a remaining-time deadline,
raises `TimeoutError` on expiry or non-writability, treats `BlockingIOError`
as retry, and raises on a zero-length write. The fixture's shell read is also
time-bounded (`read -r -t 6 -u 4`). README documents both bounds accurately.

### 7.3 Bounded orphan in the legacy control — improved, residual disclosed

The prior fixture still orphans the supervisor and gated fake when the runner
exits early. The harness now tracks the fake's completion: after releasing
`term-release` it waits (bounded 3 s each) for the `term` and `engine-exit`
markers, and the `finally` block always releases the gate and reaps or kills
its own direct runner. The fake's `signal.alarm(4)` and the gate's own 3 s
wait bound everything. The orphan supervisor is still never enumerated,
signalled or reaped; the worker's output.log discloses this residual
limitation explicitly, and the README's "descendants are unsupervised"
limitation covers it. Acceptable and disclosed.

### 7.4 Immutability check scope — fixed

`lab_snapshot` (test_runner.py:33-49) captures the complete lab entry set with
type and per-file SHA-256 (symlink target, directory, file digest, other),
before and after; `main` asserts full dict equality with a diff that names
additions, deletions and changed entries. A file added during the run is now
detected and a deletion fails as a clean assertion, not `FileNotFoundError`.
The `snapshot_digest` line (`LAB_SNAPSHOT ... sha256=...`) matches the
worker's recorded format. README's claim "including detection of additions and
deletions" is accurate.

### 7.5 Signal-versus-timeout conflation — fixed

`hang_case` (test_runner.py:200-232): the timeout control (`version-hang`,
`sig=None`, `timeout=1`) asserts top-level rc 1 with `timed out` in the run
log. The signal control (`signal` mode, SIGTERM, `timeout=8`) asserts
`rc == 128+sig`, `timed out` not in the log, and `elapsed < timeout`, so a
timeout can no longer masquerade as a forwarded signal; the 8 s supervisor
deadline cannot expire while a real forward completes in well under a second.
The fake's 4 s alarm remains the last-resort bound. README's description
("separate eight-second runner timeout, versus one second for the timeout
control, and rejects timeout log evidence") matches the code.

### 7.6 Cosmetic items

The lab copy into each case still includes the test artifacts (unchanged;
harmless, and the freeze-hash behavior of the production runner is what it
is). The inline `__import__("json")` is gone; `fake_engine.py` now imports
`json` normally at the top. No action needed.

## Popen-only signal safety (re-verified)

- `test_runner.py` contains no `os.kill`, `killpg`, `getpgid`, `pgrep`,
  `pkill`, `os.system`, or process enumeration (grep verified this session).
  Signalling is exclusively `subprocess.Popen(..., start_new_session=True)` +
  `proc.send_signal(sig)` on the owned, unreaped direct runner
  (test_runner.py:209, 247); `proc.kill()` appears only in `finally` blocks
  for outer-bound cleanup of a still-live direct child, always followed by
  `proc.wait()` reaping (test_runner.py:213, 296). The ordinary invocation is
  `subprocess.run(..., timeout=15)`, which kills and reaps only its own direct
  child on expiry.
- `fake_engine.py` writes PID marker files as evidence only and never reads
  any PID file as a signal handle; it installs SIGTERM/SIGINT/SIGHUP handlers
  and a `SIGALRM` self-expiry, and raises `SystemExit(128+sig)` itself. Its
  docstring states the same.
- The test asserts `wait_for(root / "term")` in every hang and launch case, so
  every signal path must show real handler evidence in the direct fake child.

## Prior fixture before/after behavior (inspection-derived)

Because execution was out of scope, the observable behavior below is derived
from the fixture replacements and the byte-verified `run_validation.sh`
control flow, cross-checked against the worker's recorded evidence table.

- Before (both fixtures): signal delivered while `launch_critical=1` during
  the FIFO pause; `defer_signal` stores it; `launch-ready` and `ready`
  markers exist; the test's `send_signal` targets only the owned runner.
- After, `fixed`: replay after handle save writes the token to fd 3, the
  supervisor forwards to the gated fake (`term-pending` appears), the runner
  is provably still inside `wait "$supervisor_pid"` (`proc.poll() is None`,
  no `cleanup` event, stage still present), then rc `128+sig`,
  `supervisor-waited HUP/INT/TERM` event, `term` marker, `cleanup` event,
  stage-root empty. Matches the worker's recorded fixed-fixture rows
  (129/130/143 with supervisor wait, fake termination, then cleanup).
- After, `prior`: replay finds `supervisor_pid` empty, so the guarded wait
  block is skipped; rc `128+sig`, no `supervisor-waited` event, `cleanup`
  present, stage-root empty, `term` still absent while the fake stays gated
  alive; only after the test releases `term-release` do `term` and
  `engine-exit` appear. Matches the worker's recorded prior-fixture rows.

## Unverified items (execution out of scope)

- The three passing suite runs, the 0.405 s SIGTERM-control elapsed time, and
  the lab snapshot digest `b2812a00d51483fedecd25a0e71162317fb9e897d45be66480df5650e910387a`
  in the worker's output.log are recorded claims; this review could not
  reproduce them without running the suite.
- The timing sensitivity noted in the prior review remains in principle: the
  gated fake waits only 3 s for `term-release`, so a machine stall longer than
  that between `term-pending` and the release could fail the final `term`
  marker wait spuriously. The intervening work is a few fast local
  operations, so this is a theoretical flake, not a correctness defect.

## Verdict

**PASS.** All five scoped claims verify by inspection: the prior fixture now
deterministically targets the launch-before-child-handle window with observed
before/after behavior for HUP/INT/TERM; the injection FIFO is nonblocking with
a write deadline on both ends; the signal and timeout controls are separated
by distinct deadlines, exit codes and log-evidence assertions; lab immutability
is checked over the complete entry set including additions and deletions; and
all signalling goes through owned, unreaped `Popen` handles only, with the fake
engine treating PID files as evidence rather than handles. All six section-7
findings are fixed or disclosed as bounded residuals, the three modified-file
hashes match the worker's claims exactly, and the production files are
byte-identical to the prior reviewed revision.
