Coordinator corrections: the source export included the lab README in addition to the three hashed executable files; its digest was separately compared across all snapshots. The host rejects a nonempty backend setup error, not an empty one. The export has no Git metadata, so `git status` from within it does not independently bind the exported source. These corrections do not change the reported test outcomes. Actual reviewer: Mistral Vibe `mistral-large-4-0-3`.

# Independent review: opt-in JoltTrainingHost candidate

Reviewer: Mistral Vibe coding agent (harness mistral-vibe 3.1.0, VIBE_APP_SERVER_BIN
`/opt/homebrew/Cellar/mistral-vibe/3.1.0/...`), running as the assigned review agent
`resume-jolt-host-review-mistral`. This is an independent candidate review, not a
milestone acceptance.

Scope: the immutable export at `.../resume-jolt-host-review-mistral/source`
(git HEAD ca6453fc9b257ead0912184d88b6bc798ed2adfb, "Record decision diagnostic
recheck") plus exactly three added files. No git mutations, no agent spawning, no
/tmp, no HOME changes, no edits to the source; all scratch under the supplied private
TMPDIR/XDG area (`.../resume-jolt-host-review-mistral/{tmp,cache,config,data,state}`),
probe stage under `.../resume-jolt-host-review-mistral/probe`, log under
`.../resume-jolt-host-review-mistral/logs`.

## Source hash verification (before and after all runs)

```
sha256sum source/src/learning/jolt_training_host.gd
  3464041d7c63f34424c533c8f0501e901eb14eb151fe5db69cfda2cf69b05b6d  (matches)
sha256sum source/tools/jolt_training_host_lab/run_validation.sh
  d8936a93bd7fad31e8589e02e5ebf00f2f243cd9ddf24156d2dac2ae5f71b4ba  (matches)
sha256sum source/tools/jolt_training_host_lab/validate_jolt_training_host.gd
  717c1a411c39133bb8a6d4beb07d76919d4464c5633b4e75d261df72de05b65a  (matches)
```

`git status --porcelain` in the source shows no modified tracked files and the three
hashes were re-verified unchanged after the runs.

## Commands and results

1. Hash verification: commands above, all three match the stated digests.
2. Godot pin: `/opt/homebrew/bin/godot --version` -> `4.7.2.stable.official.ed1daf0bf`
   (exactly the runner's `PINNED`, run_validation.sh:63).
3. Full lab run (own scratch only; nothing written into `source/`):

   ```
   ROADSTORM_PROBE_DIR=.../probe ROADSTORM_LOG=.../logs/validation.log \
   sh source/tools/jolt_training_host_lab/run_validation.sh \
     --project source --godot /opt/homebrew/bin/godot --timeout 600
   ```

   Result: exit code 0, final line `[jolt-training-host] PASS`.

   - Positive: `JOLT_HOST_SUMMARY {"checks":96,"failed":0,"pass":true,...}` —
     matches the coordinator's observed 96 positive checks. Metrics:
     `body_count:8`, `backend_id:"roadstorm.race_jolt.v1"`,
     `ownership_regressions:true`, `same_seed_host_reset:true`,
     `interruption_cleanup:true`, `training:false`, `parity_claim:false`;
     `initial_state_digest` d6f7aa3... and `epoch1_state_digest` ==
     `epoch2_state_digest` == 4e078f8... (same-seed reset replays exactly).
   - Negative control `changed-body-transform`: 99 checks, `pass:false`, failed the
     intended assertion "same-seed reset restores all eight actual initial body
     transforms" plus the three replay assertions; epoch2 digest differs as expected.
   - Negative control `stale-retained-backend`: 96 checks, `pass:false`, failed
     exactly "reset releases old backend/world/host/course/all hull references".
   - Runner gates held: exactly one summary per log, positive `pass:true`, each
     control rc=1 with `pass:false` and the intended assertion present, zero lines
     matching the error regex in all logs (705-line combined log, 0 matches).
   - Stage cleaned: `probe/tmp` empty after exit; only the lock file remains.
   - The three godot processes produced identical initial/epoch digests, incidental
     cross-process repeatability within this runner invocation.

## Code examination (independent of the coordinator)

Read end to end: `src/learning/jolt_training_host.gd` (478 lines),
`tools/jolt_training_host_lab/{run_validation.sh, validate_jolt_training_host.gd,
README.md}`, and the production dependencies it touches
(`src/learning/race_training_bridge.gd`, `src/race/race_simulation.gd`,
`src/race/race_jolt_backend.gd`, `src/course/course_scene_baker.gd`,
`src/course/course_scene_instance.gd`), plus `project.godot:31`
(`3d/physics_engine="Jolt Physics"`).

Verified properties, with locations:

- Ownership on bridge/backend replacement: `is_ready()`
  (jolt_training_host.gd:217) requires `_backend_is_attached()` ->
  `_ownership_is_current()` (:442) which requires `_bridge.simulation == _simulation`,
  `_simulation.jolt_backend == _backend`, and `_backend.owner_simulation() ==
  _simulation`. Replacing either the backend or the simulation revokes READY and all
  of decide/decide_intent/snapshot/start_reset return `not_ready` (:402
  `_ready_or_error`). `_construct_host` (:246) and `_validate_placement` (:336)
  re-check ownership synchronously and at placement time, returning
  `ownership_changed`. `_cleanup_epoch` (:364) detaches `simulation.jolt_backend`
  only when it still equals the host's backend, so caller-installed foreign
  backends/simulations survive host shutdown. All exercised live by the validator's
  `_ownership_regressions` (`ownership_regressions:true` in metrics).
- Cancellation and signal timing: `shutdown()` (:156) bumps `_operation_id`, clears
  the operation, and synchronously runs `_cleanup_epoch`; the deferred
  `_complete_setup`/`_complete_reset` (:278/:296) then see a stale operation id and
  resolve the pending operation with `interrupted` (:439). `_finish_operation`
  (:314) sets `pending.result` before emitting `finished`, so awaiters always read a
  resolved result. Empirically: shutdown during a pending reset returned
  `interrupted:true`, the pending op resolved `{"ok":false,"error":"interrupted"}`,
  state became SHUTDOWN, backend detached, weak refs released, no host/racer nodes.
- Real Jolt deferred placement/failure and cleanup: `RaceJoltBackend.install_bodies`
  defers `_place_all` (race_jolt_backend.gd:138-141); the host awaits
  process_frame + two physics frames (`_await_placement` :321) before READY, and
  `_validate_placement` (:336) rejects empty `setup_error`, wrong world, missing
  safe transform, non-finite transforms; `deferred_placement_failed` (:343) is
  returned on real raycast failure. The collisionless-scene control hit exactly
  this path and left the bridge backend detached with no host nodes.
- Deterministic reset: `start_reset` (:127) detaches the old backend before
  `_bridge.reset(p_seed)` (bridge refuses reset while a backend is attached,
  race_training_bridge.gd:167-169, so ordering is load-bearing and correct), then
  rebuilds; same-seed reset restored identical logical digest, all eight body
  transforms, and the exact first decision (validator checks, all passed).
- No fallback: the host refuses any decision unless the production Jolt backend is
  attached and healthy (:402), requires the pinned `Jolt Physics` engine setting
  (:242), and `RaceSimulation._step_tick` (race_simulation.gd:441-442) routes only
  to `jolt_backend.step` when attached; the host never permits the null-backend
  kinematic path while READY. Environment failures tear the host down to FAILED
  via `_fail_ready` (:170-179), while ordinary refusals leave it READY.
- Runner pin and gates: exact `--version` equality with
  `4.7.2.stable.official.ed1daf0bf` (run_validation.sh:63,75-77), staged scratch copy
  with `.godot` pruned (:35,60), private TMPDIR/XDG (:66-68), no HOME override,
  `timeout -k 5` + `lockf` serialization (:67-68), process-group kill on signals
  (:44-53), EXIT-trap stage removal (:54), import error gate (:83), and the
  summary/pass/control gates (:86-121). All observed passing in my run.
- Opt-in confirmed: nothing under `src/`, `scenes/`, `tests/`, or `project.godot`
  references `jolt_training_host` except the lab itself; the host is not wired into
  any production scene.

## Findings

No important findings. Minor observations (not defects for this opt-in lab):

- `run_validation.sh:84` error regex requires a colon after `ERROR`/`SCRIPT ERROR`/
  `FATAL`/`USER ERROR`; Godot warnings and un-coloned messages are not gated. The
  one-summary and pass/fail gates are the effective controls, and they held.
- The runner is macOS-specific (`/usr/bin/lockf`); fine for this machine, not portable.
- The validator is white-box: `_host_proof` reads host private members
  (`host._backend`, `_viewport`, ...) — acceptable for a private lab.
- `changed-body-transform` control intentionally produces 4 failing checks (body
  plus the three replay assertions), not 1; the runner only requires the intended
  assertion to be present, which it is.

## Limitations (what this does not establish)

- One seed, one action, one decision per generation, sequential same-process
  reconstruction only. No multi-decision episodes, contact/reward correctness,
  kinematic/Jolt parity, full-course performance, throughput, long-run stability,
  parallel workers, or macOS package behavior.
- The identical digests across the runner's three godot processes are incidental
  evidence, not a cross-process determinism guarantee.
- This review verifies lifecycle feasibility of the candidate on real Jolt only. It
  does not claim actual training ran, training parity, gameplay, or release
  readiness; the lab itself reports `"training":false,"parity_claim":false` and I
  make no stronger claim.

## Verdict

PASS — the candidate and its lab behave as described under independent execution on
the pinned engine, including ownership replacement, cancellation/signal timing,
real deferred placement failure and cleanup, deterministic same-seed reset, no
fallback, and the runner's pin and safety/failure gates. Within the stated limits,
no changes are required for this opt-in candidate review.
