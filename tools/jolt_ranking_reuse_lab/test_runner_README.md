# Jolt ranking-reuse runner fake-engine tests

`test_runner.sh` is a bounded regression harness for
`run_validation.sh`. It uses a fake Godot executable and a minimal source
snapshot, so it does not run the real engine, ranking parity, benchmarks, or
training.

## Requirements

- Bash, `mktemp`, `cp`, `find`, `shasum`, and `python3`.
- An existing private writable directory outside the source tree, passed as
  `JOLT_RANKING_TEST_PARENT`. The runner creates a unique root below it and
  removes that root on exit unless `KEEP_TEST_ROOT=1`.
- The runner under test defaults to `run_validation.sh` beside this file.
  Set `JOLT_RANKING_RUNNER=/path/to/run_validation.sh` to test another copy.

The test runner sets task-private `TMPDIR`, `XDG_DATA_HOME`,
`XDG_CONFIG_HOME`, and `XDG_CACHE_HOME`. It does not use `/tmp` and does not
set `HOME` or `CODEX_HOME`.

## Run

```sh
JOLT_RANKING_TEST_PARENT=/absolute/path/to/existing/private/parent \
  tools/jolt_ranking_reuse_lab/test_runner.sh
```

The command exits zero only when every scenario passes. It prints one `PASS`
or `FAIL` line per scenario and a final count.

## Scenarios

- Existing sentinel: a caller-owned `godot-test.lock` sentinel keeps both its
  content and mtime after a successful fake run.
- Symlink parent: a symlinked private parent is rejected without writes.
- Source parent: the source tree and a source subdirectory are rejected as
  private parents without writes.
- File parent: a regular file is rejected with a clear error.
- Missing private parent: an unset `JOLT_RANKING_PRIVATE_DIR` is rejected; the
  fake source parent intentionally has no `tmp/` directory.
- Version gates: incorrect, leading-space, trailing-space, multiline, and
  trailing-blank-line version output are rejected before any stage is made.
- Version-stage failure: nonzero exit, timeout and TERM are handled without
  leaving the fake engine running or changing unrelated files.
- Missing Godot: a missing executable path fails with a clear error.
- Signal cleanup: `TERM` to the runner kills the fake engine child, prevents
  the lab stage from starting, preserves run logs, and leaves unrelated files
  unchanged.
- Launch-interruption race: a disposable fixture pauses after backgrounding the
  supervisor and before assigning `$!`. The test sends `HUP`, `INT`, or `TERM`
  only to that directly owned, unreaped runner while it is paused, confirms the
  trap ran, and then releases the assignment. A Python `Popen` driver retains
  the pinned child handle and uses `send_signal()`, which polls before sending;
  no stored shell PID is signalled. A gated supervisor makes the wait assertion
  deterministic: the prior fixture exits before supervisor completion
  for all three signals, while the fixed fixture performs FIFO shutdown, waits,
  and exits 129/130/143. The stand-in self-expires after four seconds if a test
  fails to release it.
- Source and stage mutation controls: modified copies fail the binding check.

The supervisor signals and reaps its direct engine child. It does not signal
descendants that the engine itself starts; those require separate supervision.
The launch-race test does not enumerate processes, signal process groups, or use
PID files as handles.
