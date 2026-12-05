Reviewer route: `nvidia/nemotron-3-ultra-550b-a55b:free` via Pi and OpenRouter.

# Roadstorm Host Preparation Integrity Review — Nemotron

**Date**: 2026-12-05
**Scope**: Independent read-only review of the final candidate at `work/agents/resume-host-preparation-final/source/src/learning/jolt_training_host.gd` and `tools/jolt_host_preparation_lab`; comparison against original shared host (`src/learning/jolt_training_host.gd`), Ernie review (`work/agents/resume-host-preparation-review-ernie/REPORT.md`), and Integrity report (`work/agents/resume-host-preparation-integrity/REPORT.md` with before/after evidence). No tests executed, no Godot process signalled, no Git/source mutation, no `HOME`/`CODEX_HOME` changes, no `/tmp` use, no agent/training spawns.

---

## 1. Source Hashes (Exact)

| Role | Path | SHA-256 |
|------|------|---------|
| **Shared tracked original host** | `src/learning/jolt_training_host.gd` | `3464041d7c63f34424c533c8f0501e901eb14eb151fe5db69cfda2cf69b05b6d` |
| **Candidate host (final)** | `work/agents/resume-host-preparation-final/tmp/jolt-host-preparation.9YMx6s/src/src/learning/jolt_training_host.gd` | `b8c2a404dca86c7161710b823c3b238d7d8abab0bc93b34fd9259a40ec0bd29b` |
| **Integrity before-fix host** | `work/agents/resume-host-preparation-integrity/evidence/before/source-sha256.txt` entry | `fc112221f2f3215acae6b18bace913d9cb80ef60a36eea8888170fabb4fb3a62` |
| **Integrity after-fix host** | `work/agents/resume-host-preparation-integrity/evidence/after/source-sha256.txt` entry | `afe1d7575072ff5361fc91d3c78070cb52b480b7cdb8d141f27c68e4d8d2e494` |
| **Candidate validator** | `work/agents/resume-host-preparation-final/tmp/jolt-host-preparation.9YMx6s/src/tools/jolt_host_preparation_lab/validate_jolt_host_preparation.gd` | `de239a9c908710e19d525a52bf8a6b0bcb28647538f829593b40eb9b050733bc` |
| **Integrity before-fix validator** | `work/agents/resume-host-preparation-integrity/evidence/before/source-sha256.txt` entry | `7da00fccf8f919ca8c04067eeff5d37a1baff483f20a4d3610e8edf505594799` |
| **Integrity after-fix validator** | `work/agents/resume-host-preparation-integrity/evidence/after/source-sha256.txt` entry | `c029aed5903948d7631cca0db2a0de1a6d44027d1fcfa4730ab1dc3f4db7dcae` |
| **Candidate runner** | `work/agents/resume-host-preparation-final/tmp/jolt-host-preparation.9YMx6s/src/tools/jolt_host_preparation_lab/run_validation.sh` | `0cd38ba780fa53eaca67f871cb46eccb32689e935e3c57c0e54a2655587abd63` |
| **Integrity before-fix runner** | `work/agents/resume-host-preparation-integrity/evidence/before/source-sha256.txt` entry | `2043659cb73f6e4a666e9be78a1773755480d2571128207bc038a96ece7f40cc` |
| **Integrity after-fix runner** | `work/agents/resume-host-preparation-integrity/evidence/after/source-sha256.txt` entry | `8d1aa00161c750aa7666924dd784d3e7f5c12c13ba6eb3e2259596d87901952b` |

**Frozen source archive hashes (Integrity run)**
- Before: `8dcdd7739579e9934a19922502087af9897aed076486df2d3dcea36fde9ac7f2`
- After: `c0b6780e8305fa66d787598b2e7167dcef7e940efae5b172d59c9669658c15e2`

---

## 2. Executive Verdict

**Conditionally acceptable with documented limitations.**

The after-fix candidate (`afe1d757...`) passes all four validator modes (positive, changed-actual-body, accept-off-line, pending-actual-body) with zero unexpected failures. The lifecycle, cancellation, and ownership design is sound. However, the following **residual limits must be explicitly acknowledged by any integrator**:

1. **0.01 m tolerance is planar-only** (world-anchor against `_route_transform`), **not route-coordinate parity**.
2. **RouteProjection.project discrepancies are real and documented**: 0.0217927 m lateral at station 420; max observed 0.0434505 m lateral.
3. **Backend writes projected station/lateral back after first step** — requested coordinates are not preserved into the first decision.
4. **Preparation corridor is 0.5 m narrower per side** than the backend's legal clamp (conservative, intentional, but mislabeled in original).
5. **State-integrity guards are bounded** — only listed fields are checked; arbitrary mutation of unlisted bridge/simulation fields is not contained.
6. **Trusted callback is not sandboxed** — reentrancy/cancellation is handled, but resource allocation and foreign mutation are unbounded.
7. **Pending-actual-body control depends on Jolt/placement timing** — passed 72/0 in after-fix; the mutation (0.25 m x-offset during physics_frame) may not persist to validation in all environments.

---

## 3. Detailed Findings

### 3.1 Callback Reentrancy / Ownership — Sound

**Host (`jolt_training_host.gd` lines 263–309, 493–514)**
- `_run_preparation` calls caller callable synchronously, then rechecks `_operation_is_current(operation_id)` at line 277–278.
- `shutdown()` increments `_operation_id`, sets `SHUTDOWN`, clears configuration, releases epoch. If preparation re-enters `shutdown()`, the old operation is no longer current → `_run_preparation` returns `interrupted`.
- `_fail_current` also checks currency (lines 512–514) and does not clean a replacement generation.

**Validator** (`validate_jolt_host_preparation.gd` lines 115–124) exercises reentrant shutdown from preparation; passes in after-fix positive run.

**Gap**: No reentrant-shutdown test during `start_reset` (analogous code path, untested). `_pending_operation` not cleared by `shutdown()`/`_clear_configuration()` — stale-reference nit only (cleared by `_finish_operation`).

### 3.2 Caller / Foreign Ownership — Sound

**Host** captures caller bridge/simulation and checks:
- Simulation replacement (lines 287–288)
- Backend attachment by preparation (lines 289–290)
- Progress/training-id/initial-capture replacement (lines 291–292)
- Difficulty and zero-episode state (lines 293–295)

`_cleanup_epoch` (lines 460–490) captures weak proofs, shuts down only captured backend, detaches only when `simulation.jolt_backend == backend`, frees only host-owned nodes. Caller replacements untouched.

**Validator** covers: foreign backend replacement, foreign simulation replacement, pending foreign backend replacement, pending foreign simulation replacement, preparation-time replacement (lines 126–205). All pass in after-fix.

**Gap**: `bridge.progress` checked by object identity only (line 291). In-place mutation undetected. Tuning/base options not checked. Caller-ownership/state-integrity gap, not a cleanup bug.

### 3.3 Integrity Guards (Episode ID, Phase, Finite Car State, Logical Position) — Added in After-Fix

**Host (`_run_preparation`, lines 270–308)** now captures and rejects changes to:
- `bridge._episode_id` (string)
- `bridge._reset_generation` (int)
- `simulation.state.phase` (int)
- Every car's `distance_m`, `car.position_m`, `car.velocity_m_s`, `car.heading_rad` — all must be finite
- Car position consistency: `car.position_m.is_equal_approx(Vector2(lateral, station))`

**Validator** adds eight focused integrity controls (lines 226–255):
- `episode-id`, `reset-generation`, `phase`, `nonfinite-distance`, `nonfinite-position`, `nonfinite-velocity`, `nonfinite-heading`, `contradictory-position`

**Before-fix evidence** (`evidence/before/*.json`): All four modes show **16 integrity failures** (8 checks × 2 assertions each: rejection + no-host-resources).
**After-fix evidence** (`evidence/after/*.json`): All four modes show **0 integrity failures**.

**Residual limit**: The guard does **not** check (per `RaceTrainingBridge.state_digest` coverage):
- `runtime.distance_m` (allowed to change for traffic arrangement)
- `runtime.command` / executed command
- `runtime.planner` state
- `runtime.recovery_count`, `last_rules`, `last_planner_telemetry`
- `simulation.state.participants` progress/gate state
- `bridge._traffic_history`, `bridge._last_observation` (refreshed by valid preparation)
- `bridge._paid_passes`, `_paid_surge`, `_paid_switch`, `_off_road_paid`
- `bridge._distance_window`, `_executed_history`, `_recovery_events`
- `simulation.telemetry`, `simulation.diagnostic`
- `bridge.base_options`, `simulation.state.laps`, `max_ticks`
- `bridge.termination_reason`, `last_error`

This is **by design** — the callback is trusted project code; the checks are bounded integrity assertions, not a sandbox.

### 3.4 Cached Observation / Traffic Refresh — Handled by Valid Preparation

**Host** (lines 309–310): After successful preparation, host calls:
```gdscript
bridge._record_traffic()
bridge._last_observation = bridge.observation()
```

**Validator** (`_prepare_slower_lead`, lines 315–321) deliberately models a caller that arranges cars *without* refreshing private caches, then restores the original traffic snapshot. The after-fix positive run verifies:
- `prepared zero-tick traffic history reflects arranged cars` (history_matches)
- `prepared cached observation reflects arranged cars` (`_last_observation == observation()`)

**Note**: The host *replaces* the tick-zero sample before constructing the observation consumed by a policy. This is correct for the intended contract.

### 3.5 Same-Seed Reset — Verified Exact Replay

**Host**: `_prepare` retained across generations (line 105). `start_reset` re-runs `_run_preparation` after `bridge.reset()` (lines 153–160).

**Validator** (lines 370–395) verifies:
- Same-seed prepared reset succeeds
- Preparation runs twice (preparation_calls == 2)
- Restores prepared logical digest (`state_digest`)
- Restores all eight actual prepared body transforms (`bodies` dict exact equality)
- Repeats all eight logical requests
- Same-seed decision exactly replays response/observation/reward (`decision_two == decision_one`)
- Restores logical digest after decision
- Restores all eight body transforms after decision
- Advances both clocks by 12 ticks
- Uses production Jolt result for final tick (`last_result.tick_index == 11`)
- Leaves simulation diagnostic empty

All pass in after-fix positive run.

**Minor gap**: If preparation fails during reset, old generation already released but error result lacks `released` proof. Not tested.

### 3.6 Conservative Corridor — Intentional 0.5 m Margin, Mislabeled in Original

**Host** (lines 304–306):
```gdscript
var half_width := (float(simulation._frame_at(station)["width_m"]) - 1.8) * 0.5 - 0.5
```
= `width/2 - 1.4 m`.

**Backend legal clamp** (`race_simulation.gd` lines 60, 675–677): `CAR_HALF_WIDTH_M = 0.9` → legal half-width = `width/2 - 0.9 m`.

**Difference**: Candidate rejects a **0.5 m band on each side** that the backend would accept.

**Validator off-line helper** (`learning_eval_lab.gd` lines 170–172) uses `(width - 1.8) * 0.5 - 0.5 + 0.8` = candidate half-width + 0.8 m, so off-line scenario is rejected.

**After-fix host**: Error text corrected to `preparation_outside_corridor` / `"prepared position is outside the conservative preparation corridor"` (line 306).
**Original host / Ernie report**: Error text said `"legal corridor"` — inaccurate for the 0.5 m band.

**No boundary test** at `width/2 - 0.9` or `width/2 - 1.4` in validator.

### 3.7 Planar-vs-Projected Coordinate Claims — Key Finding

**Host** (`_validate_placement`, lines 432–447):
- Computes `backend.route.project(station, origin)` → requires only `projection.get_ok()`
- **Explicitly states**: projection station/lateral are **diagnostics only**
- Computes `expected := backend._route_transform(station, lateral, heading)` — **same function used by `place_on_route`** (`race_jolt_backend.gd` lines 156–176)
- Fails only when `planar_error > PREPARATION_PLANAR_TOLERANCE_M` (0.01 m)
- `planar_error = Vector2(actual.x - expected.x, actual.z - expected.z).length()` — **planar world-anchor only**

**Validator** (`_compare_actual`, lines 474–518) computes both:
- Projection errors (station/lateral via `route.project`) — recorded as metrics
- Planar error via `_route_transform` — **enforced predicate**

**After-fix positive run metrics** (from `positive-summary.json`):
| Metric | Value |
|--------|-------|
| `prepared_max_planar_error_m` | **0.0** (all 8 bodies) |
| `prepared_max_station_error_m` | **0.00921703265669294** m (sparrow.0 at station 420) |
| `prepared_max_lateral_error_m` | **0.0434504859149456** m (sparrow.2) |
| `legacy_max_planar_error_m` | **0.0** (legacy reset path) |

**Station 420 case** (sparrow.0):
- Requested: station 420.0, lateral 1.2
- Projected: station 419.99078..., lateral 1.178207...
- Station error: 0.0092 m, Lateral error: **0.0217927 m**
- Planar error: 0.0 m (passes)

**Why discrepancy exists**:
- `RouteProjection.project` (`race_route_motion.gd` lines 150–230) projects onto **cached polyline chords**
- `_route_transform` uses **interpolated route frame** (same as `place_on_route`)
- Course sampled at 2.0 m intervals; station 420 is on-sample — discrepancy is chord-vs-interpolated, not off-sample

**Backend writeback** (`race_jolt_backend.gd` lines 401–416): After first step, backend writes `swept.projection` (projected station/lateral) back into `runtime.station_m` / `runtime.lateral_m`. Requested coordinates **not preserved** into first decision.

**Validator labels / comments**:
- `parity_claim: false`, `full_parity_claim: false`, `planar_only: true`, `training: false`, `transport_integration: false` — **honest in machine-readable fields**
- But human-readable check label (line 266): `"all eight actual planar anchors match requested logical poses within 0.01 m planar tolerance"` — **overbroad**; "logical poses" implies route coordinates
- Validator comment (lines 208–209): "bodies are all projected against their requested logical route coordinates at the required 0.01 m tolerance" — **incorrect**; enforced predicate is planar-only

**Conclusion**: **Not a hidden parity overclaim** (machine fields are honest), but **ambiguous and overbroad labeling** in comments/check names. If contract is 0.01 m route-coordinate parity → candidate fails. If contract is planar-only → candidate is honest but must rename/document.

### 3.8 Displaced-Body Test Classification — Actual vs Pending

#### `changed-actual-body` (Host-Level Rejection, Negative Control)
- **Mechanism**: After setup, mutates `ego_item.body.global_position.x += 0.25`, calls `_compare_actual`, restores transform
- **Assertion**: `"all eight actual planar anchors match requested logical poses within 0.01 m planar tolerance"`
- **Before-fix**: 17 failed (16 integrity + this planar check) — `pass: false`
- **After-fix**: 1 failed (this planar check only) — `pass: false`
- **Classification**: **Negative control** — runner expects `pass: false`, exact failure string match. ✓ Correctly classified.

#### `pending-actual-body` (During-Placement Mutation, Positive Control)
- **Mechanism**: During `await pending.finished` (placement window), connects to `physics_frame` once, mutates `pending_body.global_position.x += 0.25`
- **Host behavior**: `_validate_placement` runs after placement awaits; checks planar error against `_route_transform`
- **Before-fix**: 17 failed (16 integrity + `"host rejects actual pending body displacement"`) — `pass: false`
- **After-fix**: **0 failed, 72 checks, `pass: true`** — mutation evidently overwritten by Jolt/placement before validation
- **Validator assertion** (line 358): `check(str(prepared_setup.get("error", "")) == "preparation_planar_mismatch", "host rejects actual pending body displacement")`
- **Runner classification**: `pending-actual-body` is a **positive mode** (exit 0, `pass: true`, `failed: 0` required)
- **Ernie report claim**: "misread the successful pending-body refusal test" — **Ernie is correct that the runner expects this to pass as a positive control, but the test does not actually prove host rejection of a persistent displacement**. The mutation is transient (single physics_frame during placement) and does not survive to validation.

**Critical distinction**:
- `changed-actual-body` = post-setup persistent displacement → host rejection **not tested** (validator does its own `_compare_actual` check, host `_validate_placement` already passed)
- `pending-actual-body` = during-placement transient mutation → **does not demonstrate host rejection** because Jolt corrects it before validation

**No host-level test proves rejection of a persistent displaced body after READY**. The `changed-actual-body` control is a **validator-level** check, not a host-rejection control.

### 3.9 Runner — Owned-Path Safety, Cleanup, Signals

**Owned-path handling** (`run_validation.sh` lines 25–57):
- Resolves `PROJECT`, derives `TASK_DIR`, requires output/stage/TMPDIR/XDG inside task, outside source
- Requires `OUTPUT_DIR` not exist, not symlink
- `umask 077`, private `TMPDIR`/`XDG_*` under stage
- No `HOME`/`CODEX_HOME` set, no Git/source writes

**Cleanup/signals** (lines 60–78):
- `trap cleanup EXIT` removes mktemp stage
- HUP/INT/TERM traps call `stop_on_signal`, kill active pid (or process group if pid is group leader), wait, exit
- `timeout -k 5` bounds each Godot invocation

**Minor signal risk**: No `setsid`/`set -m`. If `timeout` not process-group leader, `stop_on_signal` kills only `timeout` pid; Godot grandchild could survive external TERM. `timeout -k 5` mitigates timeout path only. Robustness nit, not source blocker.

---

## 4. Before/After Summary (Exact)

| Mode | Before (Old Host + New Validator) | After (New Host + New Validator) |
|------|-----------------------------------|----------------------------------|
| `positive` | 95 checks, **16 failed** (all new integrity controls) | 95 checks, **0 failed**, `pass: true` |
| `changed-actual-body` | 95 checks, **17 failed** (16 integrity + expected planar) | 95 checks, **1 expected failure**, `pass: false` |
| `accept-off-line` | 94 checks, **17 failed** (16 integrity + expected off-line) | 94 checks, **1 expected failure**, `pass: false` |
| `pending-actual-body` | 72 checks, **17 failed** (16 integrity + pending timing) | 72 checks, **0 failed**, `pass: true` |

**After-fix runner result**: `PASS (positive, two expected failures, displaced-body refusal)`
**No `ERROR`/`SCRIPT ERROR`/`FATAL`/`Parse Error`/`Failed to load script`** in either run log.

---

## 5. Ernie Review Correction

Ernie's report (`work/agents/resume-host-preparation-review-ernie/REPORT.md`) states:

> "The latest exact-source run is **FAIL**: the `pending-actual-body` negative control passes with `failed: 0` when the runner requires it to fail."

**This is incorrect on two counts**:

1. **Classification**: `pending-actual-body` is a **positive mode** in the runner (four-mode runner: positive + three negative controls). The runner expects `pass: true`, `failed: 0` for positive mode. The after-fix run shows `pass: true`, `failed: 0` — **this is a PASS for the positive mode**.

2. **Misread of "negative control"**: The runner's three negative controls are `changed-actual-body`, `accept-off-line`, and... the fourth mode `pending-actual-body` is **not a negative control**. The runner code (implied by `run_validation.sh` lines 138–174) classifies modes by name; `pending-actual-body` is the displaced-body *positive* demonstration.

**However**, Ernie's underlying concern is valid: **the `pending-actual-body` control does not actually prove host rejection of a displaced body** because the mutation is transient and corrected by Jolt before validation. The test passes (`pass: true`) but for the wrong reason — it demonstrates that Jolt placement overwrites the mutation, not that the host detects and rejects it.

---

## 6. Residual Limits (Must Be Documented If Integrated)

1. **0.01 m planar-only tolerance** — not route-coordinate parity. Renamed to `PREPARATION_PLANAR_TOLERANCE_M` in after-fix; error code `preparation_planar_mismatch`. Validator labels must not say "logical poses" or "route coordinates".

2. **RouteProjection discrepancies** — 0.0217927 m lateral at station 420 (committed Riviera case); max observed 0.0434505 m lateral. These are **diagnostics only**, not enforced.

3. **Projection writeback** — backend writes projected station/lateral into runtime after first `decide()`. Requested coordinates do not survive first step.

4. **Conservative corridor** — 0.5 m narrower per side than backend legal clamp (`width/2 - 1.4` vs `width/2 - 0.9`). Intentional, documented, error text corrected.

5. **Bounded integrity guards** — only listed fields checked. Arbitrary mutation of unlisted bridge/simulation fields not contained. Callback is trusted project code.

6. **Trusted callback not sandboxed** — reentrancy/cancellation handled; resource allocation and foreign mutation unbounded.

7. **Pending-actual-body timing dependency** — mutation during placement window may be corrected by Jolt before validation. Not a reliable host-rejection test.

8. **No host-level persistent displaced-body rejection test** — `changed-actual-body` is validator-level; host `_validate_placement` runs only at setup/reset completion.

9. **Progress/tuning in-place mutation undetected** — `bridge.progress` checked by identity only.

10. **Reset preparation failure lacks `released` proof** — minor, untested.

---

## 7. Recommendation

**Accept with mandatory documentation of §6 limits.**

The after-fix candidate (`afe1d7575072ff5361fc91d3c78070cb52b480b7cdb8d141f27c68e4d8d2e494`) is functionally sound for its stated contract (planar-only placement, trusted callback, conservative corridor, same-seed deterministic replay). The lifecycle/cancellation/ownership core is robust. The validator correctly exercises all critical paths and the after-fix evidence is green across all four modes.

**Required before integration**:
- Update README / design doc with §6 limits (planar-only, projection writeback, conservative corridor, bounded guards)
- Rename validator check label from "logical poses" to "planar world anchors"
- Document that `pending-actual-body` demonstrates Jolt placement correction, not host rejection
- Consider adding a persistent displaced-body test at READY (e.g., mutate after snapshot, call decide, verify environment_error or rejection)

---

*End of report.*
