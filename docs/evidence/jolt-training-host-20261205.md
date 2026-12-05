# Opt-in Jolt training host lifecycle

This development slice adds `JoltTrainingHost`, a caller-owned bridge wrapper
that constructs and tears down a private world, real baked course, production
Jolt backend and eight hulls. It waits for deferred placement before accepting
decisions. It is not connected to the training transport or live race and does
not establish training parity, contact/reward correctness, throughput, gameplay
or release readiness.

The host refuses a reset or decision when its captured bridge, simulation or
backend is no longer attached. Cleanup shuts down its own backend and detaches
it only if it remains attached to the captured simulation, preserving a
replacement owned by another caller. Setup and reset can be interrupted; their
pending operations eventually report interruption. A real collisionless course
exercises failure after partial allocation and checks cleanup.

## Candidate and validation

The candidate was tested in an isolated source export of `ca6453f` with these
four additions. The intervening `a76081e` commit changed documentation only.
The final integrated files have the same SHA-256 values:

| File | SHA-256 |
| --- | --- |
| `src/learning/jolt_training_host.gd` | `3464041d7c63f34424c533c8f0501e901eb14eb151fe5db69cfda2cf69b05b6d` |
| `tools/jolt_training_host_lab/run_validation.sh` | `d8936a93bd7fad31e8589e02e5ebf00f2f243cd9ddf24156d2dac2ae5f71b4ba` |
| `tools/jolt_training_host_lab/validate_jolt_training_host.gd` | `717c1a411c39133bb8a6d4beb07d76919d4464c5633b4e75d261df72de05b65a` |
| `tools/jolt_training_host_lab/README.md` | `e6a1e943d066e20c122dd1b291b84780c97e72f36aae38a7916c3e22e7eb2b93` |

Using pinned Godot `4.7.2.stable.official.ed1daf0bf`, the final positive lab
passed 96 checks. The changed-body negative control failed four intended
transform/replay assertions, and the retained-backend control failed the one
intended cleanup assertion. Both controls produced failing summaries without
engine errors. The runner's exact version and selected-project scratch-path
checks and its process-interruption/cleanup check passed. A strict project build
passed import, settings, script scan, tooling self-tests, seven engine checks
and the failure-exit proofs. These tests use one seed and one decision per
generation; they are not long-run or cross-platform guarantees.

Two independent reviews used separate source exports and reproduced the lab:
[Mistral Large 4](../../review/implementation/jolt-training-host-mistral-20261205.md)
and [GLM 5.3 Flash](../../review/implementation/jolt-training-host-glm-20261205.md),
both through Mistral Vibe. Their reports contain coordinator corrections for
incorrect model, source-binding and code descriptions. Neither is a milestone
acceptance review.

The initial implementation and ownership repair used StepFun Step 5 through
Pi. During those private repair runs, two worker commands used `/tmp` despite
being instructed not to; the coordinator stopped the affected commands and
reran final validation using private scratch. Earlier ownership test attempts
also stalled because the test awaited a signal after allowing it to fire;
the final test prepares the foreign backend before starting each pending
operation and verifies actual weak-reference cleanup.

## Remaining integration

The existing curriculum arranges logical car positions after reset, while the
host currently creates Jolt bodies during setup. The production placement
helper also clamps lateral positions, which requires particular attention for
the off-corridor recovery scenario. Actual physical placement, velocities and
scenario semantics must be verified before the transport can use this host.
No final training, optimized opponents, performance or release gate is claimed.
