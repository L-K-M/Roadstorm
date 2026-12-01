# Bounded Classic behavioral-cloning pilot

Development-only M4B.3 feasibility work. This trains an original MLP to clone the
committed Classic-derived four-value actions. It does not train PPO, implement
GDScript inference, evaluate tactics, produce Surge or Switch, or satisfy M4B.
The 3,240-transition corpus is below the required 20,000 transitions and has only
`follow_line` and `recover` planner decisions.

## Install the isolated stack

Run from the checkout. The interpreter is the task-provided uv CPython 3.11.18;
the earlier toolchain pin names CPython 3.11.9, so this is a compatible patch
release, not an exact interpreter-pin match. Do not install into system Python.

```sh
uv venv --python /Volumes/PaseoData/TrueNAS/paseo-home/.local/share/uv/python/cpython-3.11-macos-aarch64-none/bin/python3.11 work/learning-venv
uv pip compile --python work/learning-venv/bin/python --index-url https://pypi.org/simple \
  --generate-hashes --output-file tools/learning_pilot/requirements.lock \
  tools/learning_pilot/requirements.in
uv pip install --python work/learning-venv/bin/python --index-url https://pypi.org/simple \
  --require-hashes -r tools/learning_pilot/requirements.lock
work/learning-venv/bin/python tools/learning_pilot/record_environment.py \
  --output tools/learning_pilot/artifacts/environment.json
```

`requirements.lock` resolves all 25 installed packages from the official PyPI
index with SHA-256 hashes. `artifacts/environment.json` records each installed
version, selected artifact URL/hash, wheel tags, license expression or fallback,
bundled license/notice file hashes, dependencies, interpreter and host. The
private venv retains the actual license texts. This is resolved OI-06 evidence,
not OI-06 closure: publisher signatures, Gymnasium checker/SB3 PPO smoke, and
production three-seed preregistration remain open.

## Deterministic re-run

```sh
work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only
work/learning-venv/bin/python tools/learning_pilot/pilot.py
work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/failure_probe.py
```

The defaults are seed 1729, 300 epochs, batch size 64, Adam learning rate 0.001,
MSE loss, float32 CPU, one torch thread, deterministic algorithms, and a
120-second wall cap. The loop stops at whichever cap comes first. On this host,
300 epochs take about 2.5 seconds after import. `--output`, `--epochs`,
`--wall-cap-seconds`, `--seed`, `--batch-size`, and `--learning-rate` are explicit
overrides for bounded follow-up experiments.

The split orders whole `(scenario_seed, difficulty, personality)` groups by
SHA-256 of their tuple representation, assigns the first five of 27 groups to
validation, and keeps 22 groups for training. This yields 2,640 training and
600 validation transitions with zero scenario-group overlap. It is deterministic
but is not a final held-out tactical evaluation set.

A repeated run on the same host produced a byte-identical `actor.json` and
identical losses. `summary.json` and `model_card.json` contain measured wall
times, so their bytes are intentionally not promised to match. Compare losses,
completed epochs, optimizer steps and `actor.json`, not timestamps.

## Deliberate failure probe

```sh
work/learning-venv/bin/python tools/learning_pilot/failure_probe.py
```

The probe changes one action from 1.0 to 2.0 in a temporary corpus copy while
preserving the committed metadata. Expected result:

```text
PASS: corrupted corpus refused with rc=74, BC_CORPUS_REFUSED, SHA-256 mismatch
```

The temporary copy is removed automatically. A nonzero probe exit means the
expected refusal did not occur.

## Data and training contract

The standard-library loader checks every record against the constraints used by
`tools/demonstration_lab/schema.json`: required fields, schema/teacher constants,
64-feature pre/post observations, finite values in [-1,1], four finite actions
in [-1,1], difficulty/personality/decision enums, nonnegative ticks and steps,
reward-detail fields, boolean terminal flags, and the metadata transition count.
It also requires the corpus SHA-256 to equal the committed metadata digest.
Additional observation properties are allowed, as in the source JSON schema.
This is a focused implementation of the committed schema, not a general JSON
Schema validator.

The actor is 64 linear inputs, 32 tanh, 32 tanh, four linear outputs: 3,268
parameters. Inputs are already normalized by `ai_shared_v1_norm`; the export
records identity mean zero and scale one plus clipping to [-1,1]. Outputs are
clipped to [-1,1]. There is no learned normalization fitted from validation.

## Versioned numeric export

`artifacts/actor.json` uses `roadstorm.learning_pilot.actor.v1`. It contains only
JSON data:

- `architecture`: layer sizes, activation order, parameter count and dtype.
- `normalization`: revision, clip bounds, per-feature mean/scale and formula.
- `action`: bounds, clipping and four-value order.
- `tensors`: named weight/bias arrays with explicit shapes, in PyTorch
  `state_dict` order (`layers.0`, `.2`, `.4`).
- `checksum`: SHA-256 of canonical compact sorted-key `tensors` JSON.

`numpy_inference()` reloads those numbers, verifies dimensions and the tensor
checksum, applies the same tanh layers and clipping, and compares against the
PyTorch actor. The committed validation maximum absolute error is
`8.642673492431641e-07`. The test also checks 10,000 seeded random observations
at the M4B `1e-4` tolerance. This is Python-to-export parity only, not GDScript
parity or runtime validation.

`artifacts/summary.json` holds the complete learning curve and exact run
measurements. `artifacts/model_card.json` records corpus/model hashes, source
and schema hashes, seed, step counts, losses, wall time, hardware, architecture,
normalization, action contract, environment/lock references and limitations.
These artifacts are development evidence, not an approved game checkpoint.

## Bounded PPO extension

`ppo_pilot.py` runs a development-only PPO pilot through the committed headless
Godot bridge. `bridge_env.py` supplies the Gymnasium environment and isolated
source/import checkout. `bridge_transport.gd` adapts the committed fixture to a
regular-file stdin spool because Godot cannot consume an interactive pipe on this
host; requests and responses remain synchronous local JSONL, with no network
listener and no free-running while PPO optimizes. No additional package is needed.

```sh
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py --check-only
work/learning-venv/bin/python tools/learning_pilot/ppo_pilot.py
work/learning-venv/bin/python tools/learning_pilot/test_ppo.py
work/learning-venv/bin/python tools/learning_pilot/failure_probe_ppo.py
```

The defaults are seed 1729, 512 decisions, a 300-second training wall cap,
100-decision episodes, 128-decision PPO rollouts, batch size 64, four epochs and
Adam learning rate 0.0003. `--steps` must be a multiple of 128. The callback
stops at the first wall deadline; a partial rollout is not optimized. Outputs go
to `artifacts/ppo/` using schema `roadstorm.learning_pilot.actor.ppo.v1`.

The PPO actor has the exact BC 64-32-32-4 architecture. Transfer checks tensor
names, shapes, finite values and checksum, then loads only actor tensors; the
64-32-32-1 critic and optimizer remain newly initialized. The export contains the
deterministic tanh-squashed Gaussian mean, not exploration noise. It preserves
the identity `ai_shared_v1_norm` normalization and four-action contract. The
`test_ppo.py` export check compares 10,000 observations against NumPy inference;
this is not GDScript runtime parity.

The bridge currently terminates at race-level `all_terminal`, not participant
finish. Gymnasium `TimeLimit` supplies bounded unfinished-episode truncation, and
actual terminal observations are preserved. The corpus remains 3,240 transitions
with narrow `follow_line`/`recover` coverage, below the 20,000 requirement. There
is no held-out tactical evaluation or style result. This does not produce Surge or
Switch and does not meet M4B acceptance. See
[`docs/evidence/ppo-pilot-20261201.md`](../../docs/evidence/ppo-pilot-20261201.md)
for the measured learning curve, exact counts/rewards/wall times, deterministic
re-run and deliberate shape-corruption refusal (`rc=75`, `PPO_TRANSFER_REFUSED`).
