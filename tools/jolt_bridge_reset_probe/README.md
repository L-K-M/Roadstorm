# Private Jolt full-host reset probe

Opt-in experiment only. This lab does not change production code, project
settings, reward semantics, the default backend, or the older
`tools/jolt_bridge_probe` candidate.

`RaceTrainingBridge.reset()` rebuilds the logical simulation. It does **not**
call `RaceJoltBackend.shutdown()`, detach the old backend, free old production
hulls, create a new `World3D`, or rebuild the Jolt attachment. This lab proves
only that an external full host teardown and same-seed reconstruction works.
The summaries explicitly set `bridge_reset_full_host_lifecycle` and
`bridge_reset_lifecycle_supported` to `false`.

## Reproduce

From the private archive root:

```sh
tools/jolt_bridge_reset_probe/run_validation.sh \
  --godot /opt/homebrew/bin/godot \
  --log work/jolt_bridge_reset_probe/validation.log
```

The engine must report exactly `4.7.2.stable.official.ed1daf0bf`. The runner
copies only the required source into a disposable private stage, uses private
`TMPDIR` and XDG cache/data/config directories, and never changes `HOME` or
`CODEX_HOME`. Scratch stages are removed. Engine runs share the existing
private `godot-test.lock` with the other lab.

The runner rejects import/validator script errors and requires exactly one
passing summary for the positive run and exactly one failing summary for each
control. A zero process status alone cannot pass the runner.

## Lifecycle exercised

1. Build the committed Riviera course and a fresh production bridge with seed
   73, eight participants, zero countdown, and the existing default bridge
   observation/reward revisions.
2. Create a private live Jolt `World3D` and attach the production
   `RaceJoltBackend`. Install its real `CharacterBody3D` hulls into the baked
   course tree.
3. Await one process frame for deferred placement and two physics frames for
   Jolt registration. Check all eight safe transforms and world ownership.
4. Capture the initial logical digest and every hull's full 12-component
   global transform. Submit `[0, 1, -1, -1]` for one 12-tick decision.
5. Call production `shutdown()`, clear the production attachment, drop the old
   bridge/simulation, free the course/host/viewport/world, and await a frame.
   Weak references must show the old backend, simulation, bridge, world,
   course, viewport, host and all eight hulls are actually gone.
6. Repeat setup from scratch with the same seed and attachment path. Require
   identical initial logical/initial-capture digests, observations, and all
   eight body transforms.
7. Submit the same action. Require exactly equal responses (including
   observations and reward), equal final logical digests, equal all-eight-body
   transforms, and exactly 12 logical/race ticks on each epoch.
8. Release the second host and verify the same real-object cleanup through
   weak references and a search of the actual `SceneTree`.

## Negative controls

- `--control=changed-body-transform` changes the X origin of one real installed
  production hull by 0.25 m. The positive body-transform equality check must
  fail; subsequent logical/body replay checks also expose the perturbation.
- `--control=stale-retained-backend` keeps the actual old backend object in a
  lab-only retention list after its production shutdown. The same positive
  weak-reference cleanup and no-stale-retention checks must fail. The list is
  emptied during final teardown.

Neither control edits a captured dictionary to manufacture a difference and
neither satisfies its expected failure through setup or script errors.

## Limits

One seed, one action, one decision per epoch, and sequential same-process
reconstruction are covered. No multi-decision run, cross-process determinism,
parallel worker determinism, contact/reward correctness, kinematic/Jolt
parity, full-course performance, training throughput, or release readiness is
established. Runtime checks are headless Godot and are not macOS package or
hardware verification. Publisher archive digests are not checked; only the
literal engine version is gated.

The runner defaults to scratch and a lock under the selected project's ignored
`work/jolt_bridge_reset_probe/` directory. It uses macOS `lockf` and a
GNU `timeout` with its separate process group. The literal version gate checks the engine
version string; it does not verify publisher archive digests.

Use `ROADSTORM_PIN_TEST_ROOT=/path/to/private/parent sh
tools/jolt_bridge_reset_probe/test_pin_gate.sh` to check the pin gate and
selected-project scratch path. Use `ROADSTORM_RUNNER_TEST_ROOT=/path/to/private/parent
sh tools/jolt_bridge_reset_probe/test_runner_interrupt.sh` to check interruption
and scratch cleanup. Both require existing private parents and retain test logs.
