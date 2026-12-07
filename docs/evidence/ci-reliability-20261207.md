# CI reliability under load: Jolt job-system wait and export collisions

Two sources of false `ci.sh` failures on a loaded host, investigated on
`a47e0ed` with the pinned Godot 4.7.2.stable.official.ed1daf0bf, headless,
macOS arm64 (14 logical CPUs), while other workers ran Godot on the same host.
Engine source references are to the pinned commit
`ed1daf0bf001b61586d9930840f2f1394092c079` (the source archive's pax header
names that commit). No engine, project setting or `src/` code changed; both
fixes are in `tools/ci/`.

| problem | cause | before | after |
| --- | --- | --- | --- |
| R7 Jolt warning fails labs | the engine waits for a free job slot and says so; CI treated the message as fatal | 84 of 84 warning runs judged fatal | 84 of 84 pass, each counted as `jolt_job_waits=1` |
| self-test macOS export fails | concurrent exports share the engine's temp directory, which ignores `TMPDIR` and `HOME` | 8 of 10 paired macOS exports failed | 0 of 10 failed |

Section 3 records a related change: the hosted extended tier now runs as five
deterministic shards. Two follow-ups came later: `ci.sh` keeps the full
tooling self-test output on every run, and `tools/export_smoke` takes the
same engine export lock. The change was rebased onto `fe74ced`; the checks at
the end say which tree each ran on.

## 1. Jolt job-system wait (R7)

### Mechanism

The warning comes from `JoltJobSystem::CreateJob`
(`modules/jolt_physics/spaces/jolt_job_system.cpp:112-138`):

```cpp
while (true) {
    job_index = jobs.ConstructObject(...);
    if (job_index != cInvalidObjectIndex) { job = &jobs.Get(job_index); break; }
    WARN_PRINT_ONCE("Jolt Physics job system exceeded the maximum number of jobs. ... Waiting for jobs to become available...");
    OS::get_singleton()->delay_usec(100);
    _reclaim_jobs();
}
```

- **Nothing is dropped, run inline or retried differently.** The loop sleeps
  100 µs, returns finished jobs to the pool and retries the same
  `ConstructObject` with the same arguments. When it succeeds, `CreateJob`
  continues exactly as without the warning. The message is printed once per
  process (`WARN_PRINT_ONCE`), so a log line marks a run that waited at least
  once, not how often or how long.
- **Why slots run out.** The pool holds `JPH::cMaxPhysicsJobs` = 2,048 jobs
  (`thirdparty/jolt_physics/Jolt/Physics/PhysicsSettings.h:25`,
  `jolt_job_system.cpp:163`); no project setting changes it. Queuing a job
  takes a reference and posts a `WorkerThreadPool` task
  (`jolt_job_system.cpp:98-106`); that task runs `Execute()` and then
  `Release()` (`:40-59`). The physics thread's barrier wait executes ready
  jobs itself (`Jolt/Core/JobSystemWithBarrier.cpp:105-140`), and `Execute()`
  runs a job only once (`Jolt/Core/JobSystem.h:235`). So a job the physics
  thread already ran still occupies its slot until its pool task gets a CPU,
  and slots are reclaimed only after the step (`post_step`, `:170-172`) or in
  the loop above. When pool threads are starved while the physics thread keeps
  stepping (headless `--fixed-fps 60` runs steps back to back), unreclaimed
  slots from several steps add up to 2,048. This is inferred from the source
  and the load dependence below; the shipped binary was not instrumented.
- **Results cannot depend on the wait.** The loop only delays the calling
  thread, which the OS scheduler can do at any instruction anyway. Jolt's
  results already must not depend on thread timing: job claiming is
  first-come, and the solver sorts constraints and contacts
  (`PhysicsSystem.cpp:1511-1518`, `mDeterministicSimulation = true` by default
  at `PhysicsSettings.h:105`; Godot does not change it). The project's replay
  and trace labs depend on that property on every run.
- **Residual engine risk (not excluded).** The completed-job list is a
  lock-free stack (`jolt_job_system.cpp:76-96`). Normally only `post_step`
  pops it, after all jobs finished. In the wait loop, two threads can pop it
  at once if a running job spawns another job while the physics thread is
  also waiting; the only such job in this project is FindCollisions
  (`PhysicsSystem.cpp:828-875`, no CCD or soft bodies in `src/`), which spawns
  when 16 or more body pairs queue up. Two concurrent pops are not ABA-safe. If
  that ever corrupted the list, a double destruction would print
  `ERROR: Invalid Task ID` from `WorkerThreadPool::wait_for_task_completion`
  (`core/object/worker_thread_pool.cpp:403-409`), which the log gate fails;
  other corruption would have to get past the labs' replay and digest checks.
  None was seen in 84 warning runs.

### Reproduction

`bin/repro.sh` in the job directory runs one lab repeatedly
(`godot --headless --fixed-fps 60 --path <copy> --script <lab>`, the registry
command) and hashes each log with the WARNING lines and their `at:` lines
removed. Burners are CPU-bound `yes` processes; they and the loops ran at
nice 5 (the shell's background default) beside other workers' Godot runs.
Runs with the warning, by load:

| lab | conditions | warning runs | distinct outputs |
| --- | --- | --- | --- |
| `wall_impact` | ambient, load about 7 | 1 of 60 | 1 |
| `wall_impact` | 28 CPU burners, load to 58 | 1 of 60 | 1 |
| `wall_impact` | 28 burners and 3 parallel labs, load 60 to 93 | 5 of 100 | 1 |
| `body` | same | 45 of 100 | 1 |
| `support_ground_adapter` | same | 31 of 100 | 1 |
| `body` | load 10 to 25 | 0 of 80 | 1 |

In every row, the warning runs printed the same output, byte for byte apart
from the warning lines, as the runs without it, including full-precision
measurements such as `final_speed_mps`. The race
labs did not print the warning under the same load: 0 of 22
`cosmetic_race_integration`, 0 of 11 `jolt_eight_car` and 0 of 3
`jolt_full_race` runs. Their digests were identical in all 36 runs (cosmetic
trace `7b75e0fd...f3392`, eight car result digest `3c43fda4...232c76`, full
race result digest `8af818e2...af6b03d`, the last two over the RESULT lines
without `elapsed_ms`). So race-trace identity was observed under load but not
with the warning present.

Before and after for CI: the 84 warning logs judged with the old and new
`lib/common.sh` (`bin/rejudge.sh`, the same test `ci_labs_judge` and
`ci_run_one_test` apply): before, 84 fatal Jolt warnings; after, 0 fatal and
84 counted job waits. The warning rate itself is unchanged by design.

### Fix

`tools/ci/warnings.allow` accepts the exact engine message, anchored, with the
reason above. Accepted warnings are still printed and labelled
`(N accepted in warnings.allow)` by `ci.sh test`, `labs` and
`warning_watch.sh`. New `ci_log_jolt_job_wait_count` adds `jolt_job_waits=` to
every check, completed lab and labs report line (a lab whose run fails, for
example on a timeout, is not counted), and `labs` prints a note when any lab
waited. The other four Jolt warnings (contacts ignored, slower allocator)
stay fatal, as does any job-system line that is not the exact message. The
runtime-error gate now injects the contact-constraint warning as its fatal
control and adds a case where the exact job-system message passes, is printed
as accepted and is counted. `wall_impact` was not moved back to `fast`; that
is a registry decision left to the coordinator.

### Rejected options

- **A project setting.** None of the 32 `physics/jolt_physics_3d/*` settings
  sizes the job pool (it is a compile-time constant).
  `threading/worker_pool/max_threads=2` (in an `override.cfg` copy) still
  printed the warning (1 of 80 `body` runs, identical output);
  `max_threads=0`, which would run every job on the calling thread, aborts the
  pinned engine at startup in 80 of 80 runs
  (`Index p_index = 0 is out of bounds (count = 0)`). Either would also change
  the shipped game's threading.
- **Keeping it fatal and retrying the lab.** Adds cost, still fails when the
  retry waits too (up to 45% per run for `body` under load), and treats a
  wait the source shows to be harmless as a failure.
- **Suppressing or filtering the line.** Rejected by the task and by the
  warnings policy; the line stays visible and counted.

## 2. Concurrent export collision in the self-test

### Mechanism

- The engine's export scratch directory is `EditorPaths::get_temp_dir()`, set
  from `OS::get_temp_path()` (`editor/file_system/editor_paths.cpp:186`). On
  macOS that is `NSTemporaryDirectory()` (`platform/macos/os_macos.mm:451`),
  the per-user `DARWIN_USER_TEMP_DIR`; other Unix builds return the fixed
  `/tmp` (`drivers/unix/os_unix.cpp:320`). Measured: with `TMPDIR` pointing at
  this job's directory, `OS.get_temp_dir()` returned
  `/var/folders/.../T`. HOME only places data, config and cache paths
  (`os_macos.mm` `get_config_path`/`get_cache_path`), not this one, and the
  self-test already gives every export a private HOME; the failures happened
  anyway.
- Shared paths in it: every export writes and deletes `tmpproject.binary`
  (`editor/export/editor_export_platform.cpp:1841`); a macOS zip export stages
  its bundle in `<temp>/<config/name>/` and erases that directory at start
  and end (`platform/macos/export/export_plugin.cpp:1706`, `:1727`, `:2450`);
  code signing extracts fat binaries into `<temp>/_lipo/`
  (`editor/export/codesign.cpp:1239`); Windows writes `<temp>/_tmp.ico`
  (`platform/windows/export/export_plugin.cpp:531`).
- So two macOS exports of one project by one user erase each other's bundle
  while it is being signed or zipped. The logged shapes match:
  `Condition "rename_error != 0"` (`drivers/unix/file_access_unix.cpp:218`,
  a file renamed into a deleted directory), `CodeSign: Failed to process
  nested resources`, `MachO: Can't open file` and `da.is_null()` in
  `zip_folder_recursive`.

### Reproduction

`bin/export_pair.sh` builds a synthetic project like the self-test's (unique
`config/name`, so other workers' self-tests were not targeted) and starts two
`ci.sh export --export "macOS Apple Silicon"` runs at once with separate
`--out`, `TMPDIR` and destination; HOME unchanged. Five trials each:

- `a47e0ed` tooling: 8 of 10 exports failed, all with `MachO: Can't open file`
  in `<temp>/ci-reliability export repro/...`, most also `da.is_null()`
  (`logs/export-pair-before.txt`).
- patched tooling: 0 of 10 failed; in each trial one side reported
  `waited 6s` or `waited 7s for the engine export lock`
  (`logs/export-pair-after.txt`).

### Fix

`ci.sh export --export` takes an advisory lock on
`<engine temp dir>/roadstorm-ci-engine-export.ci-lock` (fd 6, `flock` or
`lockf` as for destination locks) right before the engine export call and
releases it when the call returns. It is taken after the destination locks
and the stale-output check, so the existing lock ordering and refusals are
unchanged. The engine child inherits it and the watchdog closes it, like the
destination locks. A wait is reported; after `CI_EXPORT_ENGINE_LOCK_WAIT`
(default 900 s) the export fails closed with `reason=lock-timeout`.
`CI_EXPORT_ENGINE_LOCK` overrides the path for a caller that already
excludes other exporters. The lock covers the self-test, whose export cases
run through `ci.sh export`, and every other `ci.sh export`.

`tools/export_smoke/run_export_smoke.sh` takes the same lock around each
platform's engine export, through the same helper
(`ci_engine_export_lock_take` in `tools/ci/lib/common.sh`), with the same
900 s fail-closed wait and `reason=lock-timeout` text in its report. Its
timeout watchdog (`es_run_bounded`) now closes fd 6: the watchdog's `sleep`
outlives `kill "$_watch"`, and before that change it kept the lock for the
whole export timeout (120 s by default) after the export returned. The new
export-smoke case "the engine export lock is free once the runner returns"
failed before the watchdog change and passes after it.

Self-test changes: four new cases (the lock path does not move with
`TMPDIR`; the engine runs with the lock held and it is free afterwards; a held
lock fails closed before the engine runs; two concurrent macOS exports of one
project both pass). The held-export case now gives its second export a
private lock, since the first one holds the shared lock while parked, and the
lock-closing child closes fd 6 as well as 8 and 9.

### Rejected options

- **Set HOME per run.** Not allowed, and HOME does not move the temp
  directory.
- **Per-run `TMPDIR`.** Already set; the engine ignores it on macOS and Linux.
- **Unique `config/name` per run.** Separates only the bundle directory, not
  `_lipo/` or `tmpproject.binary`, and would rename the real game's package.
- **Self-contained editor mode** (`._sc_` next to the executable). Moves the
  temp directory but also the template and settings directories, and needs a
  per-run copy of the editor.
- **Retry the export.** A collision damages both runs, so a retry in one does
  not protect the other, and ci.sh refuses to overwrite a half-written output.
- **Lock only the macOS preset.** `tmpproject.binary` is shared by every
  platform; a cross-project race there could put one project's settings in
  another's package without any error.

## 3. Sharding the hosted extended tier

Hosted run 47819258067 on `4c1fccf` ran the extended tier as one job: 89
labs, 16,708 s (4.6 h) of lab time, 86 passed, 3 timed out (race_world
900 s, controller_input 900 s, local_cup_rounds 2,400 s). Against two local
extended runs most labs ran 2.4x to 3.7x slower and the multi-seat
local-race labs 5x to 7x slower (local_exhibition 527 s against 76 to 84 s).
One job sat too close to the 300-minute job limit.

`ci.sh labs --shard k/n` keeps the rows of shard `k` of `n`. The assignment
is longest-processing-time first on the registry `timeout_s`: rows sorted by
timeout descending, then by id in the C locale, each placed on the
least-loaded shard (lowest index on ties). It depends only on the registry
rows of the selected tiers and is computed before `--filter`, so a filter
narrows a shard and never moves a row between shards. Invalid values
(`0/5`, `6/5`, `2`, `a/b`, `01/5`, `1/5/2`, ...) exit 2. The `labs-extended`
job runs legs `extended-1-of-5` to `extended-5-of-5` plus the unchanged
`quarantine` leg (still `continue-on-error`), each with its own artifact
`labs-<leg>-logs`. `export-preparation` still has no job-level condition.

| shard | rows | timeout sum | hosted rows | measured hosted minutes | rows with no hosted time |
| --- | --- | --- | --- | --- | --- |
| 1/5 | 18 | 8,820 s | 18 | 52 | none |
| 2/5 | 17 | 8,700 s | 17 | 63 (local_cup_rounds timed out at 2,400 s) | none |
| 3/5 | 18 | 8,700 s | 18 | 63 (race_world timed out at 900 s) | none |
| 4/5 | 20 | 8,700 s | 17 | 56 (controller_input timed out at 900 s) | 3 race_world_budget rows, 600 s of timeout |
| 5/5 | 21 | 8,760 s | 19 | 44 | 2 race_world_budget rows, 420 s of timeout |

If the three timed-out labs ran to completion at 6.9x their local time, the
largest shard would hold about 78 minutes. No shard's lab phase can outlast
its timeout sum, 145 to 147 minutes, well under the 300-minute job limit.

The tooling self-test checks the partition for `extended` at 5 and 3 shards
and for `fast,extended` at 4: the union of the shards equals the unsharded
selection, no row appears twice, and no shard is empty. The same holds for
`extended --filter race` at 5, where a shard may be empty. It also checks
that the same shard lists the same rows twice, that invalid values exit 2,
and that the workflow matrix names shards `1/N` to `N/N` exactly once.

Sharding does not change any per-lab timeout. At the hosted ratios three
rows look too tight for their registry timeout; they were not changed here:

| lab | local seconds | timeout | hosted |
| --- | --- | --- | --- |
| local_cup_rounds | 433 to 480 | 2,400 | timed out; about 3,000 to 3,300 s at 6.9x |
| race_world | 166 to 184 | 900 | timed out; about 830 to 1,270 s at 5x to 7x |
| controller_input | 138 to 160 | 900 | timed out; about 690 to 1,100 s at 5x to 7x |
| local_exhibition | 76 to 84 | 600 | passed at 527 s |

## Checks and limits

All runs used `/opt/homebrew/bin/godot`, a scratch copy with its own
`config/name`, and `TMPDIR`/`XDG_*` under the scratch directory. `HOME` was
never set for an investigation or a run; the self-test's export cases run the
inner `ci.sh` under the suite's own sandbox home, as they did before this
change. Logs are under `work/agents/ci-reliability/logs/`.

On `a47e0ed` plus the R7 and lock fixes, before sharding:

- `ci.sh ... all`: PASS, self-test 327/327, `test` 34 checks.
- `ci.sh ... labs --tier fast`: 115/115, `jolt_job_waits=0`.
- `runtime_error_gate.sh`: 7/7.
- Extended Jolt rows: `jolt` 15/15 (702 s; jolt_full_race 268 s,
  jolt_eight_car 37 s), `wall_impact` 1/1, `cosmetic_race_integration` 1/1,
  `seeded_race` 2/2. Digests: cosmetic `7b75e0fd...f3392`, full race
  `8af818e2...6b03d`, eight car `3c43fda4...32c76`, equal to the recorded
  values.

On `a0fef05` plus the R7, lock and sharding changes, before the follow-ups:

- `run_tests.sh` run directly: 342/342. `labs --tier fast`: 115/115.
  `runtime_error_gate.sh`: 7/7, twice.
- `ci.sh ... all`: 3 PASS and 2 FAIL in 5 runs, every failure in the
  self-test. In the first, `relative --out exports preset 'macOS Apple
  Silicon'` exited 1 and its inventory case failed, the Problem 2 pattern,
  while another worker's unpatched `ci.sh all` (`wf-pin-verify`, 18:12 to
  18:18) ran its own self-test exports without the engine lock. The second
  was one exit-0 case that `ci.sh` did not name, because it kept only the
  `-> no` lines. That gap is why `ci.sh` now keeps the full output.

On `fe74ced` plus the full change (a fresh `git archive fe74ced` with
`fix.diff` applied, `config/name` "Roadstorm Racer CI Reliability Check3"):

- `run_tests.sh` run directly: 344/344.
- `ci.sh ... all`: 3 PASS in 3 runs, self-test 344/344 and `test` 36/36
  each time. Each run kept its full self-test output in
  `<out>/logs/tooling-selftest/`, and it survived the 20-log prune. During
  the first run, other workers' unpatched checkouts ran Godot exports for
  about six minutes, macOS among them; none was sampled during the second
  and third.
- `ci.sh ... labs --tier fast`: 117/117, `jolt_job_waits=0`.
- `runtime_error_gate.sh`: 7/7.
- `tools/export_smoke/tests/test_common.sh`: 330/330 under `sh` and under
  `dash` (321/321 on `fe74ced` without the change).
- `labs --tier extended --list --shard k/5` for k = 1 to 5: the union is the
  95 extended rows of `--list` and of `labs.list`, with no duplicates.
- `actionlint` on `.github/workflows/ci.yml`: clean.

Limits:

- The engine export lock only orders exports that take it. Until every
  checkout on a host has this change, an older `ci.sh`, self-test or export
  smoke run can still collide with a new one. That is the most likely cause
  of the first `a0fef05` failure, but it is not proven; the cause of the
  second is unknown. Neither recurred in the three `fe74ced` runs, and a
  recurrence is now identifiable from the kept self-test output.
- The sharded hosted workflow has not run. The shard minutes are 47819258067's
  durations regrouped, not a measurement of the new jobs.
- Race traces were never observed with the R7 wait present. Identity rests on
  the mechanism (a wait before the same job runs) and the identical outputs of
  the probe runs above.
- On Linux the lock lives in the shared `/tmp`; a second user cannot open a
  lock file the first created, so that export fails closed. Hosted CI uses one
  user. `ci_engine_temp_dir` does not support Windows hosts, so an export on
  one fails closed with `reason=engine-lock-path`; no workflow exports there.
- No workflow runs the export-smoke suite, so its lock cases run only when
  someone runs it.
- R7 frequency is host- and load-dependent; the numbers above are one host on
  one afternoon. The residual two-consumer risk above is an engine property
  that only an engine change can remove.

## Coordinator verification and review

The coordinator applied the worker's diff (sha256 `47eb888c...`) to a fresh
`git archive c951beb` (main after the race controls change) and ran, with
private `TMPDIR` and XDG paths (`work/agents/cv4/`):

- `tools/export_smoke/tests/test_common.sh`: 321/321 under `sh` on
  `c951beb`, 330/330 under `sh` and under `dash` with the change;
- `actionlint` on `.github/workflows/ci.yml`: clean;
- `labs --tier extended --list` and `--list --shard k/5` for k = 1 to 5:
  18, 18, 19, 20 and 20 rows, whose union is the 95 extended rows of
  `--list` and of `labs.list` with no duplicates; `--shard 6/5` exits 2;
- `run_tests.sh`: 344/344; `runtime_error_gate.sh`: 7/7;
- `labs --tier fast`: PASS, 117 labs, every lab `jolt_job_waits=0`;
- `ci.sh all` three times in a row: PASS each time, self-test 344/344,
  each run kept its self-test output under `<out>/logs/tooling-selftest/`.

Both reviews (StepFun step-5 and DeepSeek v4 pro) passed round 1 with
minor findings only. StepFun's first attempt ended early, without a
verdict, when it asked for a file outside the repository (a mistyped
path); it was rerun with the same prompt and a note on the allowed paths.

Applied, comment and documentation only, both from StepFun: the
`warnings.allow` comment said race traces were identical with and without
the wait, which no race lab showed; it now says identity rests on the
mechanism. The comment and this document said every lab report counts the
wait; a lab whose run fails has no count, and both now say so. On the
final diff (sha256 `0241ca65...`, a fresh `c951beb` plus the change),
`run_tests.sh` passed 344/344. `runtime_error_gate.sh` first passed 6 of 7
cases: case 4's scratch import was killed at the gate's 120 s per-call
bound (exit 143) while the host ran two race batches. The edits since the
7/7 run are a comment and prose only; the rerun passed 7/7.

Declined, open: shard counts have no upper bound, so `--shard
1/1000000000` is slow instead of refused (the value comes only from the
workflow and operators; StepFun); a non-numeric
`CI_EXPORT_ENGINE_LOCK_WAIT` fails closed but reports a misleading
timeout; an empty `--shard=` is treated as no shard instead of an error;
the `ci_labs_select` header comment omits the new shard argument
(DeepSeek). None changes a verdict in the workflow or the self-test.
