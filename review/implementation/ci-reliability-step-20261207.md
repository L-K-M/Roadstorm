# StepFun review rounds, CI reliability: R7, export lock, self-test logs and lab shards (2026-12-07)

## Round 1

- minor: `tools/ci/ci.sh:2266` returns early from `ci_labs_run_one` when `ci_labs_exec` fails (timeout, setup, cleanup), before counting `jolt_job_waits` and before emitting the detailed lab report at `tools/ci/ci.sh:2309`. Thus an R7-bearing timed-out lab is absent from the aggregate wait count, contrary to `tools/ci/warnings.allow:35` and the evidence claim that every lab report carries it. The verdict remains failure; this is observability, not false success.
- minor: `tools/ci/warnings.allow:32` says race traces were identical with and without the wait, but `docs/evidence/ci-reliability-20261207.md:99` and `:340` explicitly say no race trace was observed with R7 present. Correct the acceptance comment to distinguish identical probe outputs from mechanism-based race-trace reasoning.
- minor: `tools/ci/ci.sh:1900` accepts arbitrarily large decimal shard counts. `ci_labs_shard_assign` at `tools/ci/ci.sh:1921` then allocates and scans n buckets, so a malformed/resource-abusive value such as `1/1000000000` can hang or exhaust memory instead of receiving a prompt usage error. Normal matrix values are unaffected; bound n or reject values beyond shell/awk integer range.

R7 acceptance is otherwise narrow: the anchored entry matches only the complete wait message; the classifier still recognizes all five shapes and filters only accepted warnings, leaving the other four fatal. The recorded identical non-warning probe outputs support timing-only behavior; race identity remains explicitly unobserved.

Lock acquisition precedes every engine export call, fails closed on timeout/tool/path errors, and release covers success and nonzero returns. Signals/crashes close process descriptors; the watchdog closes fd 6, and export-smoke's child intentionally retains it so a surviving writer keeps staging locked. No stale-file deletion or unlocked-export success path was found. Static review covers POSIX sh/dash and bash 3.2 constructs; no commands were executed.

Sharding assigns the complete selected-tier set before filtering, deterministically and disjointly; empty selections fail, and the workflow passes shards through a safe bash array while quarantine receives no shard. Self-test logs are create-only under the unpruned subdirectory and write failure fails validation. New cases target the old code's missing helpers/locking/retention behavior and the watchdog regression is recorded as failing before its fix.

Evidence totals and shard rows agree with the final logs (344/344, 330/330, 117/117, 7/7; 95 extended rows partitioned). Hosted shard execution remains explicitly unverified, as disclosed.

VERDICT: PASS
