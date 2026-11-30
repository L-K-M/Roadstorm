# Learning toolchain pin and Classic demonstration capture

Date: 2026-12-01. Scope: the bounded M4B.3 toolchain/demonstration task. This
record does not claim M4B acceptance.

## Intended development-only stack

`tools/learning_toolchain/pin.json` pins Python 3.11.9 (PSF-2.0), PyTorch 2.5.1
(BSD-3-Clause), Stable Baselines3 2.4.0 (MIT), Gymnasium 0.29.1 (MIT), and NumPy
1.26.4 (BSD-3-Clause). It records each upstream artifact/release URL and upstream
license URL. Upstream dependencies retain their own licenses; none is relicensed
under the project's CC0/Unlicense.

Nothing was installed and no virtualenv was created. The packages are absent
from the game, Godot scripts, CI and export path. The offline verification command
for a future session is:

```sh
python3 tools/learning_toolchain/verify.py
python3 tools/learning_toolchain/verify.py --remote
```

The first command passed locally: five exact versions and HTTPS provenance were
checked without network or imports. `--remote` was not run in this task. The
verifier can inspect an already-created private venv with `--venv`; it never
creates or installs one.

## OI-06 closure conditions

OI-06 remains open. Closure requires all of the following, none of which this
bounded task performs:

1. Select the actual development host/platform and resolve exact wheel/source
   artifacts for every direct and transitive dependency.
2. Record artifact URLs, SHA-256 digests, publisher/signature verification where
   available, and the complete dependency lock. Version pins alone are not an
   authenticated artifact inventory.
3. Verify the pinned interpreter and package versions in an isolated development
   environment; record the Gymnasium environment checker and a bounded SB3/PPO
   compatibility smoke result. Do not put this stack in normal CI or builds.
4. Preserve and review all required license/notice texts in the development
   environment and any distributed model/training artifacts. The URLs in this
   record are provenance pointers, not bundled license texts.
5. Preregister the actual machine, workers, threads, memory limits, three-seed
   matrix, cumulative pilot step/wall/core-hour budget and data/model provenance
   before training. The M4B pilot and final-training caps remain those in
   `docs/OPPONENT_AI.md`; no compute was allocated or consumed here.
6. Record the selected environment/lock/model-card revisions with every training
   result. A stack or simulator change must invalidate or demonstrate
   compatibility with affected results.

## Demonstration corpus

The committed `tools/demonstration_lab/classic_demonstrations.jsonl` contains
3,240 transitions in schema `roadstorm.demonstrations.classic.v1`, 11,266,329
bytes, SHA-256:

```text
0d8454b825482021f09856e53c51c1a06e48d5d416e75b9a36d2f17bb21ee0a3
```

The generator drives the committed training bridge and Classic planner over 27
bounded scenarios: seeds 1101, 2202 and 3303 crossed with rookie/racer/expert and
cautious/balanced/assertive. Each scenario contributes 120 decisions. Each
difficulty/personality pair has 360 transitions. The actual decision histogram
is 3,171 `follow_line` and 69 `recover`. There are no overtake, defend or
follow-leader decisions, no finishes and no truncations inside the cap. The
corpus is therefore not balanced or sufficient for accepted training.

Every row includes seed, difficulty, personality, pre-action tick, episode step,
full observation/action/reward/next-observation, terminal metadata, and teacher
identity. Actions are finite bridge-range commands accepted by `step`. “Legal”
is limited to that transport contract; it is not a claim of physical-contact or
full race-rule legality. The external teacher has separate planner history from
the integrated planners in `RaceSimulation`. The reward is the M4B.2 spike recipe,
and the observation inherits its unavailable-feature limitations.

## Verification

Final command from the checkout:

```sh
tools/demonstration_lab/run_validation.sh --timeout 120 --log /tmp/demonstration-final.log
```

Result: PASS under `4.7.2.stable.official.ed1daf0bf`. The final private plain
source archive SHA-256 was
`e7035bbc4c083a9c4c1901e4e328cc708634de03848a005f6fd782465085d38f`.
The runner excludes Git, import caches, `work` and `build`; uses private
HOME/TMPDIR/XDG directories; regenerates all 27 scenarios; requires the
regenerated corpus hash to match the committed hash; and removes its scratch
copy. The committed corpus was also hashed independently with `shasum -a 256`.

Exact validator totals: 4 cases passed, 13,064 checks passed, zero failed.
Cases/checks: manifest and engine 9; record contract 3,241; coverage and temporal
links 9,693; first-scenario replay 121. The deliberate probe expected 11 consumed
ticks incorrectly, observed the real 12, printed `pass:false`, and exited 73 as
required. The runner rejected no valid generation step and recorded zero teacher
refusals or rejected bridge steps.

## Scaling and remaining gates

`generate_corpus.gd --steps 750` would produce 20,250 transitions across the same
27 scenarios if none ends early. Count alone does not satisfy M4B. Before
accepted data, expand the scenario/curriculum and seed matrix, reserve disjoint
training/validation/evaluation scenarios, inspect decision/outcome coverage,
ratify the observation and reward configuration, and regenerate with a new hash.
The current 3,240 transitions are below the required 20,000.

Behavioral cloning, PPO, export, GDScript inference parity, learned Surge/Switch
styles, Jolt contact fidelity and M4B acceptance remain separate. No product code
or recipe was changed.
