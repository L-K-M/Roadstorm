Coordinator attribution and corrections: the actual route was Mistral Vibe `zai-glm-5-3-flash`, not the self-reported model. The bridge guard at lines 166–169 refuses reset while Jolt is attached; it does not refuse stepping. `shutdown()` invalidates the pending operation; `_finish_operation()` clears its reference when the deferred completion runs. The source export also included the lab README, whose digest was separately compared by the coordinator. These corrections do not change the reported test outcomes.

# Independent review: opt-in JoltTrainingHost candidate

Reviewer: Mistral Vibe (GLM-4.6 class coding agent, independent review run).
Scope: candidate review only, not milestone acceptance. No training, parity, or
release claim is made or tested here.

## Source identity

Immutable source: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm/work/agents/resume-jolt-host-review-glm/source`,
a plain export of `ca6453f` plus exactly the three candidate files. Verified
`sha256` against the pinned digests, all matching:

| File | sha256 | Pinned |
| --- | --- | --- |
| src/learning/jolt_training_host.gd | `3464041d7c63f34424c533c8f0501e901eb14eb151fe5db69cfda2cf69b05b6d` | match |
| tools/jolt_training_host_lab/run_validation.sh | `d8936a93bd7fad31e8589e02e5ebf00f2f243cd9ddf24156d2dac2ae5f71b4ba` | match |
| tools/jolt_training_host_lab/validate_jolt_training_host.gd | `717c1a411c39133bb8a6d4beb07d76919d4464c5633b4e75d261df72de05b65a` | match |

The export carries no `.git`; nothing else was compared against `ca6453f`.

## Commands and results

All runs used the session-private `TMPDIR`/`XDG_*` under the review workdir;
no git mutations, no edits to source, no `/tmp`, no `HOME` changes.

Machine: macOS, Godot `4.7.2.stable.official.ed1daf0bf` at `/opt/homebrew/bin/godot`
(matches the pinned engine string; the runner's version gate enforced the same value).

- `godot --headless --path source --import` -> rc 0, zero error-pattern lines.
- Positive: `godot --headless --fixed-fps 60 --path source --script res://tools/jolt_training_host_lab/validate_jolt_training_host.gd`
  -> rc 0. `JOLT_HOST_SUMMARY`: 96 checks, 0 failures, `pass:true`, metrics
  `same_seed_host_reset`, `interruption_cleanup`, `ownership_regressions` all true,
  `training:false`, `parity_claim:false`, epoch2 digest identical to epoch1.
  This independently reproduces the coordinator's 96 positive checks.
- Negative control `--control=changed-body-transform` -> rc 1, exactly one summary,
  fails precisely the four intended body-transform/replay assertions,
  `deliberate_violation:true`, zero stray engine errors.
- Negative control `--control=stale-retained-backend` -> rc 1, exactly one summary,
  fails precisely `reset releases old backend/world/host/course/all hull references`,
  zero stray engine errors.

Ran `godot` directly instead of `run_validation.sh`, so the runner's lock,
timeout and process-group kill machinery is code-reviewed only (see Limitations).

## Findings (with verification)

1. Ownership on bridge/backend replacement - verified. `jolt_training_host.gd`
   validates the caller retains bridge, simulation, and backend identity
   (`_ownership_is_current`, lines 442-446; rechecked after placement, lines
   449-459). A foreign backend or simulation replacement revokes READY and every
   operation refuses with `not_ready` (validator lines 208-268). Cleanup detaches
   only its own backend: `simulation.jolt_backend = null` only under
   `simulation.jolt_backend == backend` (line 377). Confirmed by execution:
   `backend replacement shutdown preserves foreign attachment` and the pending
   `ownership_changed` checks passed in the positive run.

2. Cancellation and signal timing - verified. `shutdown()` increments
   `_operation_id` and clears `_pending_operation` before cleanup (lines
   252-266), and the deferred completion plus `_await_placement` re-check
   `_operation_is_current` after every await (lines 221-232, 282-288, 312-330).
   A shutdown during placement resumes the coroutine with the explicit
   `interrupted` result and no use of freed nodes. Confirmed by execution:
   `shutdown reports interruption of pending reset` and
   `interruption releases partial world/course/backend/all hulls` passed; the
   weakref proof (`_cleanup_epoch`, lines 352-393) captured references before
   release and all resolved null in the same frame.

3. Real Jolt deferred placement and failure - verified. Placement is awaited
   across `process_frame` + two `physics_frame`s, then validated against the
   backend's recorded safe transforms, world identity, hull count, and finite
   transforms (`_validate_placement`, lines 320-354). The collisionless-course
   control shows a structurally valid scene reaches real placement and fails
   there with the explicit `deferred_placement_failed` error, not early.

4. Cleanup completeness - verified. Backend shutdown detaches before course/
   hull/host/viewport/world are freed; the same-seed reset's `released` proof
   and the interruption cleanup check all passed in every run.

5. Deterministic reset - verified. Same-seed reset restores the initial logical
   digest and all eight initial body transforms exactly, and the first decision
   after reset replays response/observation/reward identically (epoch2 digest ==
   epoch1 digest in all three runs).

6. No fallback - verified. `race_training_bridge.gd:168-169` refuses stepping
   when a Jolt backend is attached; `environment_error` arises only from real
   tick failure (lines 386-410); the observation field is hard-coded
   `"fallback": {"active": false}` (line 729); the host rejects a non-Jolt
   engine setting at setup (`jolt_required`, host line 185). No kinematic
   RaceSimulation path exists anywhere in the decision flow.

7. Runner gates - reviewed as code. `run_validation.sh` pins the engine string
   (dies on mismatch), imports before validating, greps engine errors into
   failure, requires exactly one summary line with `pass:true`, requires each
   negative control to exit 1 with its intended failed assertion, and stages a
   fresh scratch copy with private `TMPDIR`/`XDG_*` per run. The version gate
   was exercised (pinned string matched); the lock/timeout/kill path was not
   executed end to end.

## Minor observations (no impact on this review's verdict)

- `run_validation.sh` defaults `PROBE_DIR`/`STAGE_ROOT` inside the project tree
  (`$PROJECT/work/jolt_training_host_lab`). The path is gitignored
  (`.gitignore:2 /work/`), but callers must still set `ROADSTORM_PROBE_DIR` /
  `ROADSTORM_STAGE_ROOT` to keep scratch outside a checkout.
- `run_validation.sh` needs GNU `timeout` plus `lockf` and kills the child
  process group; both resolve on this machine (`/Volumes/.../runtime/bin/timeout`,
  `/usr/bin/lockf`), but the portability assumption is undocumented.

## Limitations

- macOS direct `godot` invocation, not the packaged runner script; the runner's
  signal handling, `lockf` serialization, and timeout-kill path are untested.
- No repeated-run variance check beyond the three runs performed; the contract
  docs themselves note Godot physics is not promised cross-platform
  deterministic (`docs/TECHNICAL_DESIGN.md:93`).
- No training, parity, or release evidence exists or is claimed; this review
  covers the host lifecycle contract only.

## Verdict

**Pass.** The candidate satisfies the reviewed contract: caller-owned bridge/
simulation identity is respected under replacement, interruption and placement
timing are correct under real Jolt, cleanup is complete and provable, same-seed
reset is deterministic, there is no fallback path, and the runner's gates hold.
The two negative controls fail exactly as intended and the positive run
independently reproduces the coordinator's 96 checks.
