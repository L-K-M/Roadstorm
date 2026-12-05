# Jolt training host lifecycle lab

Private, opt-in laboratory for `src/learning/jolt_training_host.gd`. It does
not modify `RaceTrainingBridge`, `RaceSimulation`, `RaceJoltBackend`, race
scenes, project settings, rewards, or the default kinematic backend.

The lab uses the full committed Riviera Run source, its real baked collision
scene, eight configured participants, and the production Jolt backend. It is a
lifecycle feasibility check only. It does not run training or establish
production training parity, release readiness, cross-process determinism,
parallel-worker determinism, long-run stability, or macOS package behavior.

## Component contract

`JoltTrainingHost.setup(tree, bridge, scene, seed)` accepts:

- a live `SceneTree`;
- a caller-configured `RaceTrainingBridge` with no attached Jolt backend;
- the baked `CourseSceneBaker.SceneDescription` whose progress data exactly
  matches the bridge progress;
- an integer seed.

The caller retains the bridge, progress/tuning, scene description, and tree.
The host owns only its private `SubViewport`, `World3D`, `Node3D` host,
instantiated course, backend, and hulls for the current generation. The caller
must not step/reset the bridge or attach another backend while the host is
`READY`.

`setup()` and `reset()` are coroutines that resolve only after deferred hull
placement and two physics synchronizations. `start_setup()` and
`start_reset()` expose the same operation without awaiting it; their returned
`operation` object emits `finished` and then contains `result`. This permits
ready-gating and interruption checks. `shutdown()` synchronously cancels a
pending operation, detaches the backend before releasing course/hulls, and
returns weak references for cleanup verification. The caller-owned bridge is
not freed.

Decisions are refused unless the host is `READY` and the production backend is
still attached. There is no kinematic fallback. Environment failures clean the
current generation and enter `FAILED`; ordinary bridge validation or terminal
refusals leave the host `READY`.

## Reproduce

From this private source snapshot:

```sh
tools/jolt_training_host_lab/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --log work/jolt_training_host_lab/validation.log
```

The runner requires exactly `4.7.2.stable.official.ed1daf0bf`, copies the
required source into a disposable stage under
`work/jolt_training_host_lab/tmp`, and uses private `TMPDIR` and XDG cache,
data, and config directories. It never overrides `HOME`, uses `/tmp`, or
accesses the network. The stage is removed on exit.

## Checks

The positive validator proves:

- decisions before and during setup are refused;
- setup/reset overlap is refused;
- mismatched bridge/scene data fails explicitly without mutating the bridge;
- all eight production hulls are placed in a private world before `READY`;
- idle physics frames do not advance logical state or move hulls;
- one decision consumes exactly 12 logical/race ticks and moves real hulls;
- same-seed reset restores the initial logical digest, observation-facing
  state, all eight body transforms, and the exact first decision response;
- old backend/world/host/course/hull weak references are released;
- shutdown during reset returns `interrupted`, detaches the backend, and
  leaves no host or racer nodes;
- the caller still owns the configured bridge after shutdown.

Negative controls:

- `changed-body-transform` moves one real installed hull by 0.25 m. Body and
  replay comparisons must fail.
- `stale-retained-backend` retains the real old backend RefCounted across
  reset. The weak-reference cleanup assertion must fail.

The runner requires one passing positive summary and one failing summary for
each control, with the intended assertion present and no engine/script errors.

## Limits

One seed, one action, one decision per generation, and sequential same-process
reconstruction are covered. Multi-decision episodes, contact/reward correctness,
kinematic/Jolt parity, full-course performance, training throughput, hardware
physics behavior, and release readiness remain unverified.
