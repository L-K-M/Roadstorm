# M4B.2 learning bridge laboratory

Local-only feasibility spike for `RaceTrainingBridge`. This lab does not install
or import PyTorch, Stable Baselines3, Gymnasium, or any training model. It does
not demonstrate behavioral cloning, PPO, policy export, GDScript inference
parity, learned Surge/Switch styles, or M4B acceptance.

## Run

```sh
tools/learning_bridge_lab/run_validation.sh
# Small deterministic smoke:
tools/learning_bridge_lab/run_validation.sh --steps 100 --timeout 300
# Keep the isolated source archive and logs for inspection:
KEEP_SCRATCH=1 tools/learning_bridge_lab/run_validation.sh --steps 10000 --timeout 600 --log /tmp/learning-bridge.log
```

Requirements: the pinned Godot `4.7.2.stable.official.ed1daf0bf`, POSIX shell,
`tar`, `timeout`, and Node.js (tested with v24.22.2). On macOS `/usr/bin/lockf`
serializes engine calls on the coordinator lock. No Python, npm package,
network service, or paid dependency is used. `ROADSTORM_GODOT`, `--godot`,
`--project`, `--steps`, `--timeout`, `--stage-dir`, and `--log` are supported.
Steps are capped at 100,000; wall time defaults to 600 seconds.

The runner copies the checkout through a plain source tar, excluding `.git`,
`.godot`, `work`, and `build`, overlays this lab, gives Godot private HOME/TMPDIR
and XDG directories, verifies the exact engine build, and imports the private
archive. It never mutates Git or the shared import cache. Temporary spool files
have mode 0600 and are removed on completion.

## Protocol

`src/learning/race_training_bridge.gd` owns synchronous reset/step/observation/
reward semantics. `bridge_server.gd` is a lab-only SceneTree adapter using
line-delimited JSON on stdin/stdout. It creates no socket or listener. Requests
have `id` and `type`; responses echo `id`. Maximum request line size is 1 MiB.
The supplied Node client spools a bounded conversation to a private regular
file because Godot `FileAccess` cannot consume interactive pipe stdin on this
host. The component API remains suitable for a future local transport adapter.

```json
{"id":1,"type":"hello"}
{"id":2,"type":"reset","seed":77}
{"id":3,"type":"step","action":[0,1,-1,-1]}
{"id":4,"type":"query"}
{"id":5,"type":"shutdown"}
```

- `hello` reports protocol, observation schema/layout, reward revision, action
  names and transport capabilities.
- `reset` rebuilds the exact initial scenario. The same seed reproduces the
  initial digest. A different seed builds a new deterministic initial scenario.
- `step` validates four finite values in `[-1,1]`. `steer` is bipolar. Throttle,
  brake and handbrake use bipolar transport encoding `(value + 1) / 2`, then
  the committed `DriverCommand` range `[0,1]`.
- `query` returns the current digest and logical clocks. No request advances
  the race. Logical simulation and reward clocks freeze between steps.
- `shutdown` exits the adapter. Unknown types, malformed actions and steps
  after terminal return `ok:false`; invalid actions do not mutate state.

A nonterminal decision consumes exactly 12 logical 60 Hz ticks (0.2 seconds).
The bridge stops on the first finish, safety-cap ending, tick-limit truncation,
or simulation error. Termination is currently race-level (`all_terminal` when
the whole `RaceState` resolves), not trainable-participant-level as
`docs/OPPONENT_AI.md` describes; this spike records that deviation rather than
claiming participant-level termination. The response includes `consumed_ticks`, `elapsed_ticks`,
`episode_steps`, `logical_ticks`, `race_ticks`, `terminated`, `truncated`,
`termination_reason`, and the post-ending observation. `max_ticks` includes
countdown ticks; the lab's transport fixture uses zero countdown. A capped
unfinished episode is truncation, not a successful finish. Further steps refuse
until reset.

## Observation and reset contract

The observation is the committed `schemas/observation/observation_record.schema.json`
shape: schema `1.0.0`, layout `ai_shared_v1`, 64 clipped finite features,
normalization `ai_shared_v1_norm`, neighbor masks, traffic age arithmetic,
reset defaults and fallback fields. Raw physical values are included in the
optional `raw_inputs` map.

This spike explicitly uses `road_width / 2` for index 4's usable-half-width
divisor, following the schema's illustrative convention. M4B.1 must ratify that
choice before demonstrations. `occupancy_encounter_gap_m` is null because the
encounter distance is not ratified. Features unavailable from the committed
route-local simulation (yaw rate, grade, bank, and the 0.6-second lane-target
history) are deterministic zeros and listed as a limitation, not silently
invented. The simulation reports proximity but no physical contact impulses,
so proximity is diagnostic only and is not a contact reward event.

Reset uses `RaceSimulation.restore_initial`, rebuilding every participant,
car velocity/pose, gate and timer, planner and rules history, recovery/contact
state, queued telemetry, traffic history, reward bookkeeping and counters from
the captured initial scenario. The lab compares complete runtime digests before
and after a mutated episode.

## Reward revision

`roadstorm.reward.m4b2_spike.v1` is a deterministic function of committed
simulation telemetry and state:

| Component | Rule |
| --- | --- |
| progress | valid forward route distance / 10 m, clipped to `[-1, 1.5]` |
| clean pass | +0.5 the first time a field member changes from ahead to behind |
| contact | 0 in this spike; proximity is not a committed contact |
| off-road decision | -0.2 once if any committed tick reports off-corridor |
| recovery | -3 per newly committed recovery |
| valid finish | +2 on the trainable participant's valid finish |
| heavy contact, lane reversal, style bonuses | unavailable and explicitly reported as zero |

Every step logs all six implemented component keys, unavailable detectors, the
total, and the exact revision. Clean-pass bookkeeping resets with the episode.
This is a feasibility recipe, not a ratified production reward.

## Development-only learning toolchain pins

The following compatible versions are pinned as the intended M4B.3 development
environment. They are **not installed by this lab**.

| Package | Version | Upstream license |
| --- | --- | --- |
| Python | 3.11.9 | PSF-2.0 |
| PyTorch | 2.5.1 | BSD-3-Clause |
| Stable Baselines3 | 2.4.0 | MIT |
| Gymnasium | 0.29.1 | MIT |
| NumPy | 1.26.4 | BSD-3-Clause |

Open item before M4B.3: verify these exact package versions and license texts
against the selected host's resolved distribution artifacts, record hashes,
and add them to the development dependency inventory. No training-library
source or notice is relicensed as project CC0 material.

## Checks and interpretation

The direct Godot suite runs eight cases and 589 checks: full and early-ending
tick budgets, valid-finish termination, reset completeness, idle freeze,
same-seed replay, action rejection/atomicity, bipolar decoding, observation
shape/normalization, reward revision/component accounting, and delayed traffic
history across the 180-tick ring rollover. The history regression seeds true
tick zero at reset, records each post-commit runtime, and compares delayed
distance, lateral position and velocity magnitude with telemetry at the
declared tick through sampled tick 204 / target tick 192. It also checks the
neighbor features against delayed traffic and confirms the history freezes
between steps. The Python-free Node client adds 26 protocol checks, including
reset/step replay and a bounded throughput run. The deliberate failure probe asserts an incorrect twelve-tick
expectation against the real twelve-tick result, prints `pass:false`, and must
exit with the distinctive code 73. The runner rejects any other exit code.

The benchmark resets every 100 decision steps so ordinary race endings do
not truncate the batch. Throughput is decision steps per wall second for the
bounded client conversation, including startup, resets, JSON serialization and
transport. RaceSimulation telemetry exposes speed magnitude rather than forward
and lateral components, so the history regression compares the recorded
velocity magnitude; it cannot independently recover those components from
telemetry alone. The result is not physics ticks per second, a real-time acceleration claim,
a multiworker measurement, or an M4B acceptance result. The eight-car
route-local simulation, observation construction and state digesting are
included. Run `--steps 2000` or `--steps 10000` for the spike measurement; no
pilot training is started automatically.

Remaining limitations: no Jolt body/collision fidelity, physical contact
severity, grade/bank/yaw-rate sensors, long lane-target history, batch vector
transport, multiworker measurement, memory sampling, Gymnasium checker,
framework adapter, model training or export. Product recipes and code outside
this lab and `src/learning/race_training_bridge.gd` are unchanged.
