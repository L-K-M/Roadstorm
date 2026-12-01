# Bounded Classic behavioral-cloning pilot

Date: 2026-12-01. Scope: M4B.3 bounded training-path feasibility. Revision:
`e62d9d68586492421bbce4c3680824f42d49883f` plus the uncommitted files in
`tools/learning_pilot/`. This record does not claim M4B acceptance.

## Result and limits

The pilot loaded and validated the committed Classic corpus, trained an original
64-32-32-4 MLP with two tanh hidden layers for 300 epochs, exported numeric
weights and normalization, and wrote a model card, summary and learning curve.
The completed run used 12,600 optimizer steps (41 full batches plus one batch of
24 per epoch), seed 1729, Adam at learning rate 0.001, batch size 64, MSE loss,
float32 CPU and one PyTorch thread. It stopped at the epoch cap, not the
120-second wall cap.

The corpus contains 3,240 transitions, below the required 20,000. Its planner
coverage is 3,171 `follow_line` and 69 `recover`; there are no overtake, defend or
follow-leader examples. This pilot is not a Surge or Switch model. It does not
run PPO, the Godot simulation, GDScript inference, held-out tactical tests,
completion/contact/pace checks, or style review. A lower cloning loss is not
evidence of tactical competence or M4B acceptance.

## OI-06 update: resolved development stack, still not closed

The earlier `learning-toolchain-20261201.md` OI-06 conditions remain the governing
record. This pilot adds platform artifact resolution and an isolated install;
OI-06 is still open. The task-provided interpreter is CPython 3.11.18, not the
earlier pin's exact 3.11.9 patch version. The four required package versions
match exactly.

The installation used only the official index:

```sh
uv venv --python /Volumes/PaseoData/TrueNAS/paseo-home/.local/share/uv/python/cpython-3.11-macos-aarch64-none/bin/python3.11 work/learning-venv
uv pip compile --python work/learning-venv/bin/python --index-url https://pypi.org/simple --generate-hashes --output-file tools/learning_pilot/requirements.lock tools/learning_pilot/requirements.in
uv pip install --python work/learning-venv/bin/python --index-url https://pypi.org/simple --require-hashes -r tools/learning_pilot/requirements.lock
work/learning-venv/bin/python tools/learning_pilot/record_environment.py --output tools/learning_pilot/artifacts/environment.json
```

`requirements.lock` resolves 25 direct/transitive packages with SHA-256 hashes.
`artifacts/environment.json` records the installed versions, selected official
artifact URLs and SHA-256 hashes, wheel tags, license expressions or metadata,
bundled license/notice paths and hashes, dependencies, interpreter and platform.
The private venv contains the actual license texts. Direct artifacts are:

| Package | Resolved artifact | SHA-256 | License |
| --- | --- | --- | --- |
| PyTorch 2.5.1 | `torch-2.5.1-cp311-none-macosx_11_0_arm64.whl` | `31f8c39660962f9ae4eeec995e3049b5492eb7360dd4f07377658ef4d728fa4c` | BSD-3-Clause |
| SB3 2.4.0 | `stable_baselines3-2.4.0-py3-none-any.whl` | `c37c6986d8b3b253e4e52620dc1e4eaeb28b896ee411de289782deab8f83721f` | MIT |
| Gymnasium 0.29.1 | `gymnasium-0.29.1-py3-none-any.whl` | `61c3384b5575985bb7f85e43213bcb40f36fcdff388cae6bc229304c71f2843e` | MIT |
| NumPy 1.26.4 | `numpy-1.26.4-cp311-cp311-macosx_11_0_arm64.whl` | `edd8b5fe47dab091176d21bb6de568acdd906d1887a4584a15a9a96a1dca06ef` | BSD-3-Clause |

The complete environment inventory SHA-256 is
`ea287b09b2e4cac03552cd2f857d887662ff01d4869200c8b460559db10e1f24`
(measured with `shasum -a 256`). The lock SHA-256 is
`e5ad78df6135c4191d419ba8dfc5d9392516e994eb5c5a1a0dcce1919c199464`.

OI-06 remains open because publisher signatures were not verified, no
Gymnasium checker or bounded SB3/PPO compatibility smoke was run, the pinned
3.11.9 interpreter was not used, and no production three-seed configuration or
cumulative final-training allocation was preregistered. Imports of all four
required packages and their exact versions were verified by the successful run;
that alone is not PPO compatibility evidence. No training package entered the
game, CI, export path or system Python.

## Data validation and deterministic split

The corpus SHA-256 is
`0d8454b825482021f09856e53c51c1a06e48d5d416e75b9a36d2f17bb21ee0a3`, matching
the committed metadata. The loader checked all 3,240 rows against the committed
schema's field, shape, finite-value, range, enum and constant constraints,
including both 64-feature observations and the four-value action. It also
checked the metadata schema and transition count.

Whole `(scenario_seed, difficulty, personality)` groups are ordered by SHA-256 of
their tuple representation. The lowest five of 27 groups are validation; the
other 22 are training. This gives 2,640 training transitions and 600 validation
transitions, with zero scenario-group overlap. No validation normalization is
fitted. The observations already use `ai_shared_v1_norm`, so the export uses mean
zero, scale one and clipping to [-1,1]. This split is a feasibility validation
set, not a preregistered final tactical holdout.

## Measured learning curve

MSE decreases from train `0.22971607744693756` / validation
`0.245490163564682` at epoch 1 to train `0.01123123150318861` / validation
`0.012226440012454987` at epoch 300. Validation is noisy between logged epochs,
as expected for this tiny corpus and lack of checkpoint selection. The complete
31-point curve with elapsed time is in `artifacts/summary.json`.

| Epoch | Train MSE | Validation MSE | Elapsed seconds |
| ---: | ---: | ---: | ---: |
| 1 | 0.22971607744693756 | 0.245490163564682 | 0.44293045898666605 |
| 50 | 0.03954232856631279 | 0.0444101057946682 | 0.8386215420032386 |
| 100 | 0.025343894958496094 | 0.028026940301060677 | 1.1077215840050485 |
| 150 | 0.01773405447602272 | 0.018330788239836693 | 1.51438920898363 |
| 200 | 0.013963377103209496 | 0.014893711544573307 | 1.78249599999981 |
| 250 | 0.012832093983888626 | 0.013802431523799896 | 2.1910212920047343 |
| 300 | 0.01123123150318861 | 0.012226440012454987 | 2.4610153749817982 |

The table is the recorded first completed artifact run. After the final code
edit, the committed-artifact re-run again completed 300 epochs and 12,600
optimizer steps with identical losses in `2.429566832986893` seconds of measured
pilot wall time (`3.045` seconds including interpreter startup and imports in an
earlier shell measurement). Both are far below the 120-second cap. These are
single-process measurements, not simulator throughput estimates.

Hardware: Apple M4 Max, arm64, 38,654,705,664 bytes reported physical memory,
macOS 27.0.1, CPython 3.11.18. Training used CPU only; no paid service or GPU was
used. The small-pilot compute is seconds, not an allocation for production
training.

## Export and verification

`artifacts/actor.json` uses `roadstorm.learning_pilot.actor.v1`. It contains only
numeric/string JSON data: layer sizes and activations, 3,268 float32 parameters
in named shaped tensors, identity normalization constants, action clipping and
order, and a SHA-256 checksum over canonical tensor JSON. Its file SHA-256 is
`a8de297b93fdac2e55c6f7083d8194d37ba0ea93267efcf6c0e714caca32ff7d`; its tensor
checksum is
`8e829bf523b203d2ca8a877e1e61e52206d6a5e38d9530067e48a4e6c3f05fdb`.

Reloading the export through NumPy and comparing with PyTorch on all 600
validation observations gave maximum absolute error
`8.642673492431641e-07` after identical clipping. A separate test compares
10,000 seeded random observations at the M4B `1e-4` threshold. Neither check is
GDScript parity. A corrupted tensor checksum is rejected.

`artifacts/model_card.json` records the corpus and model hashes, source/schema
hashes, seed, epochs, losses, wall time, hardware, architecture, normalization,
action contract and limitations. Its file SHA-256 in the final artifact run is
`3b1980390c7620f2486db86db8fc5924871065848e82721c41773c8702891460`.

## Commands and observed results

From the checkout:

```sh
work/learning-venv/bin/python tools/learning_pilot/pilot.py --validate-only
work/learning-venv/bin/python tools/learning_pilot/pilot.py
work/learning-venv/bin/python tools/learning_pilot/test_pilot.py
work/learning-venv/bin/python tools/learning_pilot/failure_probe.py
```

Validation printed 3,240 valid rows, the committed digest, 2,640 training and
600 validation rows. Six tests passed: corpus/shapes, deterministic grouped
split, invalid schema values, export round-trip/checksum/10,000-observation
parity, artifact hashes/summary totals, and the deliberate corruption probe.
The probe changed one action from 1.0 to 2.0 in a temporary copy and observed:

```text
PASS: corrupted corpus refused with rc=74, BC_CORPUS_REFUSED, SHA-256 mismatch
```

A repeated same-host run into a scratch output directory produced a
byte-identical `actor.json` and identical final losses and epoch/step counts.
Elapsed-time fields differed, as documented. The scratch output was removed.

## Remaining work

Expand and rebalance original demonstrations to at least 20,000 transitions,
with passing/defending/patience coverage and separate training/validation/final
scenario sets. Preregister the production seeds, thread/worker/memory limits
and cumulative budget. Complete OI-06's interpreter match, signature review,
Gymnasium checker and bounded SB3/PPO smoke. Implement PPO, actor transfer into
SB3, GDScript inference and parity, safety/fallback handling, the two styles,
and independent tactical evaluation. This pilot supplies a working bounded BC
path and export evidence only.
