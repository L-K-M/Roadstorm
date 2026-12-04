# M4B environment and notice prerequisites

Date: 2026-12-04 UTC. Input revision: `186ac92aba82c85269b9857b8507a60661e203c8`.
Status: proposed corrections and evidence only. No training, optimization, actor
replacement, paid service, Git mutation, worktree, agent spawn, OI-06 closure or
M4B acceptance is claimed.

## Source binding

The working source is a plain `git archive` extraction with no `.git` directory:

- Source tree: `3c596c156eaea25cf288d4e7b9a13e64d68579a4`
- Archive SHA-256: `4292c2c16e03f0cc484e782ff5462b436f9ff1507fdf4c33fe3a7a70a14cda92`
- `PLAN.md` SHA-256: `27dffc14719030cebab8000dda9e02c45459e8d33a8ae382cdccd22597550f0f`
- `docs/STATUS.md` SHA-256: `cb1c1112801ff85e3c65254c7635aa83a6b5f5edc82e5521d88d40123497525b`
- `provenance/OPEN_ITEMS.md` SHA-256: `493da67ec8939e733cc616df3cca41cf199f19e612de1511c93e16a7e905fa23`
- Original `tools/learning_toolchain/pin.json` SHA-256: `7ef18e02f8748e73a17aa7303f24333e45df002af70098d407c176e766f69607`
- Patched `tools/learning_toolchain/pin.json` SHA-256: `244948d76510e6bd934e7c57e87eb23d95d723a0209eb9d0398671f2c6d8f67c`
- `requirements.lock` SHA-256: `e5ad78df6135c4191d419ba8dfc5d9392516e994eb5c5a1a0dcce1919c199464`
- Original `artifacts/environment.json` SHA-256: `ea287b09b2e4cac03552cd2f857d887662ff01d4869200c8b460559db10e1f24`

The governing records are PLAN M4B, `docs/OPPONENT_AI.md`, OI-06, the approved
M4B v2 pilot plan, `tools/learning_pilot/ITERATION3.md`, and the existing pilot,
transport, re-baseline and frozen dry-run evidence. The production backend,
contact behavior and frozen starter handling remain outside this
environment-only task. The user has authorized completing the game and training
within the existing plan; this record requests no additional user approval.

## Actual environment

The existing private `work/learning-venv` is available and was inspected without
installing or changing it.

| Item | Observed value |
| --- | --- |
| Interpreter | CPython 3.11.18, final, Clang 23.1.3 |
| Host | macOS 27.0.1, Apple M4 Max, arm64 |
| Base executable SHA-256 | `2dbdd6e2fd14df61c675551e8409243fbfbf3910d48cc5c1617a697c81ff6b9a` |
| CPython license SHA-256 | `3b2f81fe21d181c499c59a256c8e1968455d6689d269aa85373bfb6af41da3bf` |
| Intended interpreter pin | CPython 3.11.9 |
| Locked/installed distributions | 25, exact version-set match |
| Lock verification | `uv pip install --offline --dry-run --require-hashes`: checked 25 packages, no changes |
| Installed `RECORD` verification | 18,207 hashed entries checked, zero missing or mismatched; 25 unhashed `RECORD` rows |
| Package notice texts copied | 38 files, plus the CPython license |
| Public PyPI metadata | All 25 selected filenames, URLs and SHA-256 values matched; none yanked |
| Model actors checked | BC, PPO, Surge and Switch; four tensor checksums and model-card bindings match |

The four direct artifacts are:

| Package | Version | Selected wheel | SHA-256 |
| --- | --- | --- | --- |
| PyTorch | 2.5.1 | `torch-2.5.1-cp311-none-macosx_11_0_arm64.whl` | `31f8c39660962f9ae4eeec995e3049b5492eb7360dd4f07377658ef4d728fa4c` |
| Stable Baselines3 | 2.4.0 | `stable_baselines3-2.4.0-py3-none-any.whl` | `c37c6986d8b3b253e4e52620dc1e4eaeb28b896ee411de289782deab8f83721f` |
| Gymnasium | 0.29.1 | `gymnasium-0.29.1-py3-none-any.whl` | `61c3384b5575985bb7f85e43213bcb40f36fcdff388cae6bc229304c71f2843e` |
| NumPy | 1.26.4 | `numpy-1.26.4-cp311-cp311-macosx_11_0_arm64.whl` | `edd8b5fe47dab091176d21bb6de568acdd906d1887a4584a15a9a96a1dca06ef` |

The exact uv-managed interpreter archive URL, archive digest and publisher
signature status are not present in the existing evidence. The observed binary
digest identifies the installed executable but does not authenticate its
publisher artifact. This is the interpreter decision OI-06 still requires.

## License and notice findings

The copied notice bundle is development evidence, not a distribution approval.
It includes the actual license/notice texts from the installed distributions,
including Stable Baselines3's `NOTICE`, fontTools' external license, Matplotlib
font licenses, NumPy's bundled-component notices, Pillow's bundled codec notices
and PyTorch's bundled-component notices.

Several packages do not expose a machine-readable SPDX expression in their
installed metadata. Farama Notifications and Jinja2 still have unambiguous MIT
and BSD-3-Clause texts in their copied license files. Other custom or bundled
licenses must be reviewed from those texts rather than inferred from a short
metadata label. The audit records both the raw metadata and the copied files.

The four actor files contain numeric tensors and versioned JSON metadata, not
Python, PyTorch, SB3, Gymnasium or NumPy code. Under the current runtime design,
shipping the numeric weights alone does not embed those libraries. The model
card and original-project CC0 scope should ship with the weights. If a future
artifact includes training code, a Python environment, `.pt` checkpoints, plots,
fonts or other generated files, reassess that artifact's notices separately.

Historical model-card issues remain visible:

- The BC card says "Corpus below 20,000 transitions" although it records 24,300.
- PPO and style cards do not bind both the lock and environment-record hashes.
- PPO and style cards contain an absolute source path.
- All four cards state that they are development evidence, not accepted models.

These historical artifacts were not rewritten. New model cards should bind the
source commit, archive hash, lock hash, environment-record hash, interpreter
artifact identity, dataset hash, actor hash and evaluation hashes.

## Corrections in this patch

1. `pin.json` now distinguishes the intended interpreter pin from the resolved
   development environment and records the observed interpreter/license hashes.
   It still requires a technical 3.11.9 versus 3.11.18 reconciliation.
2. The learning-toolchain README no longer says that no environment exists and
   documents the read-only audit and remaining OI-06 evidence.
3. `audit_environment.py` verifies lock, environment and installed metadata,
   installed `RECORD` hashes, public PyPI artifact metadata, copied notices and
   model tensor/card bindings. It refuses a non-venv invocation, a mismatched
   `--venv`, a file or nonempty output directory, missing source inputs, unsafe
   paths and corrupt model data.
4. `test_audit_environment.py` covers lock/direct-pin parsing, hashless and
   duplicate refusal, changed, missing and invalid-size installed records, path
   escape, output/source guards, notice-code exclusion and model
   checksum/card binding.
5. `provenance/DEPENDENCIES.md` records the changed pin status and SHA-256 and
   distinguishes historical checker/smoke evidence from the rebinding still
   required after environment and backend reconciliation.

The audit's first run exposed two implementation issues before the final pass:
the direct-pin comparison needed the `PyTorch` to `torch` distribution-name map,
and wheel `RECORD` files legitimately use `../../../bin` paths that remain
inside the venv. Both are covered by the final checks. Review follow-up also
reproduced and fixed unclean failures for corrupt RECORD sizes, file-valued
output paths and missing source inputs.

## Production preregistration worksheet

The user's existing authorization covers game completion and training within
the declared plan and caps. No additional approval is requested here. This
worksheet is not execution-ready: every value marked `PLACEHOLDER` must be
replaced from a real machine/throughput measurement and a bounded
preregistration record before production training starts. It does not create a
fourth pilot iteration.

### Existing fixed constraints

- At least three training seeds, with checkpoint selection through validation
  results only.
- Total final-training allocation remains at most 48 machine-hours and 192
  core-hours. One diagnosed revision round may reuse that allocation.
- CPU, float32 and no paid compute remain the baseline. Worker and thread counts
  must be measured and recorded within the existing four-worker ceiling.
- The cumulative ledger includes prior pilot, check-only, failed and partial
  runs. The M4B v2 pilot remains separately classified as iteration 3 of 3.

### Technical entry evidence

1. J24/J38 production backend and bridge parity are verified, including twelve
   logical physics ticks per nonterminal decision and real contact telemetry.
2. Starter handling, car, surface and course candidates are frozen at one
   committed source revision.
3. At least 20,000 legal v2 demonstration transitions have balanced family,
   difficulty, personality and style coverage, with train/validation/final
   holdout seeds disjoint and all dataset hashes recorded.
4. OI-06 environment evidence is reconciled:
   - Record either exact CPython 3.11.9 or a technically reviewed CPython 3.11.18
     reconciliation with the exact uv artifact URL, digest and signature status.
   - Review publisher signatures where available for direct and transitive
     artifacts; record unavailable signatures explicitly rather than inventing
     them.
   - Refresh `artifacts/environment.json` so stale checker/smoke residue is
     removed only by linking current evidence, while genuinely open items stay
     visible.
   - Rebind the Gymnasium environment-checker result to the final wrapped
     environment. Historical checker evidence exists, but the environment
     record predates it.
   - Rebind a bounded SB3/PPO compatibility smoke to the final interpreter,
     package lock and production bridge. Historical smoke evidence exists, but
     it does not establish compatibility after those revisions change.
   - Reconcile copied CPython and package notice texts for the intended
     distribution, including bundled binary-component notices.
5. Constant/unsafe controls discriminate before learned results are seen, the
   no-optimization probe passes, and the existing plan's independent technical
   reviews are complete for the frozen candidate.

### Measurement-derived placeholders

| Field | Value before production training |
| --- | --- |
| Machine ID, OS, CPU and physical memory | `PLACEHOLDER: record the actual final host` |
| Throughput probe | `PLACEHOLDER: bounded real probe on the final backend; record decisions/s, ticks/s, peak RSS and episode timing` |
| Worker count | `PLACEHOLDER: choose from measured 1/2/4-worker results, at most four` |
| Torch threads | `PLACEHOLDER: record the measured setting` |
| Trainer and Godot memory limits | `PLACEHOLDER: derive from measured peak RSS with headroom; implement and test enforcement` |
| Three training seeds | `PLACEHOLDER: choose three fresh seeds and prove train/validation/holdout disjointness` |
| Per-seed decision cap | `PLACEHOLDER: derive from measured throughput within the total allocation` |
| Per-seed wall cap | `PLACEHOLDER: derive from measured throughput within the total allocation` |
| Evaluation rows and wall cap | `PLACEHOLDER: derive from measured full-episode timing` |
| Source/archive/lock/environment/dataset hashes | `PLACEHOLDER: bind the frozen candidate and reconciled environment` |

No seed IDs, per-seed caps or memory ceilings in this worksheet are proposed
as final values. The earlier hypothetical choices were removed because the
existing plan requires them to come from measured throughput and the actual
machine.

### Selection and evaluation

Select one checkpoint using validation results only. Preserve all three seed
results. Open a fresh final holdout only after actor/code freeze, then evaluate
every launch course and difficulty after the M8.1 handling freeze. A holdout
used for tuning becomes validation data and requires a new final holdout.

### Notice package proposal

- `licenses/learning/`: copied CPython and 25-package notice texts, plus a
  generated index with versions, artifact URLs, hashes and review limitations.
- `models/<revision>/`: numeric actor, model card, summary, source/archive,
  environment/lock, dataset and evaluation hashes, and the original-project
  CC0/Unlicense scope statement.
- Keep training libraries out of runtime exports. If any training environment
  or checkpoint is distributed, include the corresponding source/notice
  obligations and reassess bundled binary components.

## Commands and focused results

Run from the assigned agent directory's source snapshot unless noted.

```sh
work/learning-venv/bin/python -m unittest discover \
  -s tools/learning_toolchain -p 'test_audit_environment.py' -v
# 11 tests passed.

work/learning-venv/bin/python tools/learning_toolchain/audit_environment.py \
  --venv work/learning-venv --output work/learning-environment-audit --remote
# pass_with_limitations: 25 packages, 4 model artifacts, 0 failures, 10 warnings.

work/learning-venv/bin/python tools/learning_toolchain/verify.py
# PASS: offline pin structure, five exact versions and HTTPS provenance.

work/learning-venv/bin/python tools/learning_toolchain/verify.py --remote
# PASS: Python 3.11.9 and the four direct package releases exist upstream.

uv pip install --python work/learning-venv/bin/python --offline --dry-run \
  --require-hashes -r tools/learning_pilot/requirements.lock
# Checked 25 packages; would make no changes.
```

The `verify.py --venv` path is expected to refuse the current environment
because it enforces the unchanged 3.11.9 interpreter pin. That refusal is
recorded as evidence of drift, not treated as an environment failure.

## Limitations and unavailable checks

- No publisher signatures were verified for PyPI artifacts or the uv interpreter.
- No wheel or interpreter archive was downloaded or rehashed; remote checks used
  public registry metadata, and installed files were checked against `RECORD`.
- The exact uv interpreter archive identity remains unavailable in existing
  evidence.
- The notice bundle has not been reconciled against a real distribution package.
- No measurement-derived production three-seed preregistration is complete.
- No training, optimization, probe, evaluation matrix or holdout was run.
- Production Jolt contact behavior, backend verification, handling freeze and
  the existing plan's independent technical reviews remain open.
- OI-06 and M4B remain open. These are technical evidence gaps, not requests
  for additional user approval.

## 2026-12-05 interpreter executable follow-up

After the audit above, the coordinator downloaded the candidate CPython 3.11.18
standalone archive and checked its published checksum. Its interpreter
executable has the same SHA-256 as the installed executable. The original archive,
full installed environment, signatures and the 3.11.9-versus-3.11.18 technical
reconciliation remain unverified. See
[interpreter evidence](m4b-interpreter-executable-20261205.md). The earlier
statement that no interpreter archive was downloaded describes the original
audit, before this follow-up.
