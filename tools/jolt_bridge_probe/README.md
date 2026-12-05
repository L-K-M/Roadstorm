# Jolt bridge probe

Opt-in, lab-only first proof that the existing `RaceTrainingBridge` can issue
one synchronous decision through the production `RaceJoltBackend` over a real
Jolt `World3D` and the baked Riviera course. This is not production training,
a backend switch, or a parity result.

## Run

From the frozen source checkout:

```sh
tools/jolt_bridge_probe/run_validation.sh \
  --godot /absolute/path/to/Godot \
  --log work/jolt_bridge_probe/validation.log
```

The runner checks the pinned engine version, imports a scratch source copy,
runs the positive validator, verifies an attached Jolt backend refuses a direct
logical reset without changing its state, and reruns the positive validator with
two deliberate failure injections. It checks log summaries and rejects `SCRIPT ERROR`/`ERROR`/parse failures in
addition to exit statuses. By default, scratch and the lock live under the project's ignored
`work/jolt_bridge_probe/` directory; scratch is removed afterward. The runner
uses macOS `lockf` and GNU `timeout` with its separate process group. It does not override `HOME` or `CODEX_HOME`.

## Host contract

- `RaceTrainingBridge.configure()` builds the existing logical simulation.
- `CourseSceneBaker` and `CourseSceneInstance` build the committed full course.
- A lab-owned `SubViewport` supplies a private live `World3D`.
- `RaceSimulation.attach_jolt_backend()` constructs the production backend.
- `install_bodies()` parents the eight production hulls under the course.
- Setup awaits a process frame for deferred `_place_all()`, then two physics
  frames for Jolt registration. It checks every hull has a static-safe anchor
  and belongs to the intended world before allowing a decision.
- The host has no process callbacks and automatic physics processing disabled.
  All logical advancement is through `bridge.step()`.
- Shutdown releases backend references before freeing the lab scene tree.

## Checks and controls

The positive validator checks real backend identity, eight hulls, baked
collision, deferred placement readiness, 60 Hz, one nonterminal decision with
exactly 12 consumed/observed logical ticks and 12 observed race ticks, movement
of production bodies, and exact logical/body freeze across three idle physics
frames before and after the decision.

`--control=decision-extra-tick` deliberately submits one extra logical tick
after a decision. The validator's own observed logical and race clock
assertions must reject the resulting 13-tick delta.

`--control=idle-extra-tick` deliberately submits a logical tick at the real
post-decision idle boundary. The validator's own post-decision logical-state
and body-transform assertions must reject it. The runner requires a nonzero
validator result, a failing summary, and the named intended assertion in that
summary. Unrelated setup errors cannot satisfy these controls.

## Limits

Only one seeded, eight-car Riviera decision is exercised. This proves neither
reset parity nor kinematic/Jolt parity, wall/contact coverage, reward/contact
semantics, early termination, multi-decision determinism, timing/performance,
training readiness, nor release readiness. Production files, project settings,
default backend behavior, existing labs and reward semantics are unchanged.

The runner compares the complete reported engine version literally with the
pinned version; that check does not verify the publisher archive digest. To
exercise its version gate with fake engines, supply an existing private parent
and run:

```sh
ROADSTORM_PIN_TEST_ROOT=/path/to/private/parent sh tools/jolt_bridge_probe/test_pin_gate.sh
```

The test rejects altered punctuation and suffixes, and confirms an exact
version reaches the next invocation. It retains its small test logs under the
supplied parent.

The pin-gate test also checks that `--project` determines the default scratch
location. To check interrupt cleanup with a fake engine, use another existing
private parent:

```sh
ROADSTORM_RUNNER_TEST_ROOT=/path/to/private/parent sh tools/jolt_bridge_probe/test_runner_interrupt.sh
```

The test interrupts the runner during its version check with a fake engine
that ignores TERM. It requires termination of the engine and its child, exit
143, removal of the staged directory, and no later engine invocation.
