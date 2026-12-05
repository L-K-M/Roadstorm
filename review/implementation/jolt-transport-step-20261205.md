Reviewer route: `stepfun/step-5` through Pi.

Initial private candidate, before the raw-boundary and physical-query corrections; its source hash was not retained.

Static review only. No files changed and no commands run.

## Findings

### 1. High: default `RaceBridgeEnv` resets are rejected by the Jolt transport
**Files:**
- `tools/learning_pilot/bridge_env.py:233`
- `tools/learning_pilot/bridge_env.py:329-336`
- `work/agents/resume-episode-namespace/source/tools/learning_jolt_transport_lab/jolt_transport.gd:187-188`

`RaceBridgeEnv` defaults both `scenario_family` and `scenario_difficulty` to `""`, permits those values, and sends them on every reset. The inherited transport permits unspecified scenarios in raw mode, but the Jolt override unconditionally requires a known family and difficulty. A default environment therefore receives `invalid_scenario` on its first reset if pointed at this transport.

This is a concrete Python-client protocol incompatibility, not merely different optional-field semantics.

### 2. Medium: physical Jolt state is discarded, preventing physics attribution
**Files:**
- `work/agents/resume-episode-namespace/source/tools/learning_jolt_transport_lab/jolt_transport.gd:147-150`
- `work/agents/resume-episode-namespace/source/tools/learning_jolt_transport_lab/jolt_transport.gd:157-165`
- `src/learning/jolt_training_host.gd:247-265`

`JoltTrainingHost.snapshot()` exposes generation, logical/race ticks, body transforms, backend identity, setup error, and course identity. The transport retains only `body_count`; the digest and tick fields come from the inherited logical bridge query. Reset and step responses likewise expose bridge state but no host generation or physical-state evidence.

Consequently, a client cannot correlate a decision with the physical body transforms that produced it, or distinguish logical-bridge divergence from placement/backend divergence. This does not prove the physics is wrong, but it makes the requested attribution investigation impossible through this protocol.

### 3. Medium: raw `style_inputs` bypass the client’s validation contract
**Files:**
- `work/agents/resume-episode-namespace/source/tools/learning_jolt_transport_lab/jolt_transport.gd:178-186`
- `work/agents/resume-episode-namespace/source/tools/learning_jolt_transport_lab/jolt_transport.gd:73-77`
- `tools/learning_pilot/bridge_env.py:271-278`

The Python wrapper requires style inputs to be two finite values in `[-1, 1]`. The Jolt transport accepts any array in raw mode, including wrong-length arrays, nonnumeric elements, nested values, or nonfinite numbers if supplied through another JSON producer. `_realized_identity_error` only checks that the realized value equals the original request, so echoing malformed inputs passes the identity check.

The normal Python wrapper masks this, but the transport itself does not enforce the protocol boundary.

### 4. Informational: the existing Python launcher cannot exercise this prototype
**Files:**
- `tools/learning_pilot/bridge_env.py:111-119`
- `tools/learning_pilot/bridge_env.py:141-143`

`BridgeProcess` hardcodes `res://tools/learning_pilot/bridge_transport.gd`. `stage_source()` excludes `work/`, where this experimental transport resides. There is no transport-selection argument.

Thus findings above are source-level compatibility conclusions; the current Python client cannot launch the reviewed script without separate, uncommitted integration work. The file itself says it is not selected by the training client, so this appears intentional rather than a regression.

## Lifecycle assessment

I did not find a concrete stale-episode execution path in the reset/setup failure handling:

- Setup is rebuilt when the host is absent, not ready, or the action mode changes (`jolt_transport.gd:197-224`).
- Same-mode resets detach the old backend through `JoltTrainingHost.start_reset()` before replacing the simulation.
- Failed setup/reset clears `action_mode` (`jolt_transport.gd:225-229`), and subsequent steps also require a ready host (`jolt_transport.gd:140-145`).
- `JoltTrainingHost.decide()` tears down the host on `environment_error` (`src/learning/jolt_training_host.gd:208-216`), so the transport cannot continue stepping that failed generation.

These conclusions are based on control flow, not runtime exercise.

## Evidence limits

- No Godot process, protocol requests, physics simulation, exports, or tests were run.
- I reviewed the four requested files and relevant reset/step/preparation paths in `src/learning/race_training_bridge.gd` and traffic arrangement helpers.
- Actual Jolt placement, synchronization, collision behavior, repeated-reset resource cleanup, and Python timeout behavior remain unverified.
- This is not a release approval or a claim of physics parity.
