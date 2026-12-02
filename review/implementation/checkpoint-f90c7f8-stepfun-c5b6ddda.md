# Independent checkpoint review: f90c7f8 (StepFun 5 Preview)

Date: 2026-12-02 (UTC)
Reviewer model/provider: `step-5-preview` / `stepfun`, through Pi
Candidate: `f90c7f86b117cd50af199b987f052217a2a65388`
Base used: `96fe4910a1db731d9d905e9c58af60d3c5082b2f`

**Verdict: changes required**

## Identity and scope limitation

The task's full base SHA, `96fe4910257c98d86cbd10aa276a32fac0ea98b1`, is not
present in this checkout. The local history contains `96fe4910a1db731d9d905e9c58af60d3c5082b2f`
("Address the session recheck residuals"), seven commits before the candidate.
I used that unique `96fe491` commit as the intended base and did not fetch or
mutate Git. This identity discrepancy should be corrected in the checkpoint
record. The two blocking findings below are reproducible against the exact
candidate itself and do not depend on accepting a changed-file boundary.

I created the required plain archive at:

```text
work/agents/c5b6ddda-4757-4d08-bc3e-795ea902a507/source
```

Its read-only `git archive --format=tar` SHA-256 is
`4fd0c7cda4f1eb79fc56ce66ab0962b37f5deb852600bee32e249ab6fde81f49`.
The learning runners require Git even when given a plain archive. I used a
job-local read-only `git` adapter that returns the candidate SHA and archives
that exact commit from the live object database. It created no repository,
branch, worktree or clone. Final logs explicitly report candidate `f90c7f8`.
The shared checkout advanced during this review; no result from that newer HEAD
is used below.

## Files inspected

- `src/audio/audio_director.gd` and all `tools/audio_mix_lab/**`.
- `src/race/race_simulation.gd`, `src/learning/roadstormer_policy.gd`, and all
  `tools/learning_eval_lab/**`.
- `tools/learning_pilot/prepare_style_policy.py`, `run_style_eval.sh`,
  `run_style_tactics.sh`, `style_tactics.gd`, `styles.json`, style tests,
  README, actor cards, and committed style-evaluation summaries.
- All `tools/seeded_race_lab/**`, including `test_runner.py`.
- All `assets/fonts/**` and `tools/font_lab/**`.
- Evidence: `audio-mix-20261202.md`, `recovery-arrangement-fix-20261202.md`,
  `m45-post-recovery-matrix-20261202.md`, `learning-styles-20261202.md`,
  `learning-tactics-metrics-20261202.md`, `learning-eval-deadline-fix-20261202.md`,
  `original-ui-font-20261202.md`, and the changed `docs/STATUS.md` entries.

## Commands and outcomes

All Godot runs used the pinned
`4.7.2.stable.official.ed1daf0bf` editor at
`work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`.
Python used `work/learning-venv/bin/python` (CPython 3.11.18, fontTools 4.69.1,
Pillow 13.0.0). Outputs, stages and caches were job-local. No live `.godot/`
cache was used.

### Audio lab: PASS

```sh
tools/audio_mix_lab/run_validation.sh --project <archive> \
  --godot <pinned-editor> --private-dir <job>/audio-run \
  --log <job>/audio-validation.log
```

Exit 0: 10/10 cases, 554/554 checks, zero failures. The deliberate failure
case exited 3 with `pass:false` and one failed check. Artifacts:
`audio-runner.log`, `audio-validation.log`, and `audio-run/`.

### Learning evaluation regressions: PASS

```sh
tools/learning_eval_lab/run_validation.sh --project <archive> \
  --godot <pinned-editor> --stage-dir <job>/scratch --timeout 500 \
  --regressions-only --log <job>/learning-eval.log
```

Exit 0: 5/5 cases, 5,801/5,801 checks, failure probe rc 74. The slow-policy case
finished at 210.67 simulated seconds with the production deadline set to
`1000000000.0` and safety cap retained at 600 seconds. Artifacts:
`learning-eval-runner.log`, `learning-eval.log`.

### Style Python tests: PASS

```sh
python -m unittest discover -s <archive>/tools/learning_pilot \
  -p 'test_*.py' -v
```

Exit 0: 21/21 tests. This includes the real GDScript tactical self-test and
negative-counter probe through the isolated style runner. Artifact:
`python-tests.log`.

### Generated-overlay negative control: reproduced defect

I generated the overlay with `prepare_style_policy.py`, copied the Surge card
to scratch, changed only `style` to `none`, and removed `style_inputs`. The
actor hash remained valid. Then:

```sh
ROADSTORM_STYLE_ACTOR=<archive>/tools/learning_pilot/artifacts/styles/surge/actor.json \
ROADSTORM_STYLE_CARD=<job>/surge-card-none.json \
ROADSTORM_STYLE_POLICY=<job>/style-overlay.gd \
tools/learning_pilot/run_style_eval.sh --project <archive> \
  --godot <pinned-editor> --stage-dir <job>/scratch --timeout 240 \
  --seeds 2202 --log <job>/style-mismatch-run.log
```

Exit 0 with runner PASS despite the card no longer specifying Surge. Artifacts:
`style-overlay.gd`, `style-overlay.json`, `surge-card-none.json`,
`style-mismatch-runner.log`, `style-mismatch-run.log`.

### Seeded runner: PASS

```sh
tools/seeded_race_lab/run_validation.sh --project <archive> \
  --godot <pinned-editor> --lock <job>/godot.lock \
  --stage-root <job>/scratch --seeds 10 --timeout 180 \
  --log <job>/seeded-validation.log
```

Exit 0: 86 checks, zero failures, failure probe rc 3. The hermetic fake-engine
suite also passed 4/4 tests, including propagation of timeout 37 to every
stage, default 600, invalid-value refusal before staging, and killing a sleeping
validator without running the probe. Artifacts: `seeded-runner.log`,
`seeded-validation.log`, `seeded-python-tests.log`.

### Font deterministic/coverage/lab checks: artifact PASS, runner FAIL

The committed font runner was attempted against the exact candidate:

```sh
tools/font_lab/run_validation.sh --godot <pinned-editor> \
  --python <learning-venv>/bin/python --job-dir <job>/font
```

Exit 1 at generator verification: `manifest differs from deterministic rebuild`.
Artifact: `font-runner.log`.

Independent checks isolated the cause:

- Rebuilding with the manifest's recorded source SHA
  `cca8423e610a3839f87545f6415f687ca041166b` passed byte-for-byte. TTF SHA-256:
  `f976a079c977a6df9d44bb08ef77eb4613b0c404ed6c593bc6718f14719b2a50`.
  Manifest SHA-256:
  `3c5441929dd5236fb967c5e3051b31b10eba7e3c13301bd430037b06b82dae7a`.
- Verifying the same artifacts with candidate SHA `f90c7f8` failed as expected
  from the runner's source-SHA substitution, not from changed glyph bytes.
- Literal coverage passed. The snowman negative control exited 1 and identified
  U+2603. Artifacts: `font-coverage.json`, `font/coverage-negative.json`.
- Manual isolated pinned-Godot import and FontFile lab passed 19/19 checks; the
  wrong-glyph-count control failed exactly one check and exited 3. Logs are in
  `font/font-lab-run/logs/*-manual.txt`.
- Proof-sheet generation passed. Its SHA-256 is
  `d753de5020b66d84b02262316a01657e46a7fa58533c48a46aa8eb7de977ba9f`, matching
  the evidence document. I inspected the rendered image for gross generation
  defects only; it showed distinct, unclipped glyphs at 32 px and 48 px. This is
  not final visual, contrast, scaling, localization or accessibility approval.

### Evidence inspection

I parsed every committed `*summary.json` under
`tools/learning_pilot/artifacts/style-eval/` and checked the cited SHA-256
values. The old invalid baseline, corrected tactical baseline, deadline-enabled
Switch baseline, and final deadline-disabled Surge/Switch summaries are present
with the documented hashes. In particular:

- Final Switch summary SHA-256:
  `3a9a60a4d204a331b9141a83d0ff7fab11ded2ac84d0f8e61b1f087f5f4c0d54`.
- It has `pass:false`, 11/12 cases, 19 failed checks, 63 participant finishes and
  18 `safety_cap` terminations, with zero errors/refusals/truncations.
- Final Surge has `pass:true` and 81/81 finishes.

I did not rerun the 300-race matrix, the 243-row tactical matrix, or the full
81-episode style matrices. I inspected their committed summaries and evidence
instead. The one-seed overlay negative control above is the only additional
style evaluation I ran.

## Ranked actionable findings

### 1. Blocker: the generated style overlay silently evaluates an unconditioned actor and reports PASS

`tools/learning_pilot/prepare_style_policy.py:16-27` accepts any dictionary card.
It applies conditioning only when `style` is exactly `surge` or `switch`;
otherwise it silently proceeds with the original observation. It checks only
that `style_inputs` is a two-element array, not that the values are finite or
the exact one-hot pair for the named style. It does not validate the actor hash
against the card.

`tools/learning_pilot/run_style_eval.sh:12-16,48-50` accepts independent actor,
card and policy paths but never binds `ROADSTORM_STYLE_NAME` to the card or
requires the generated overlay. The main lab's model-card check verifies only
`model_sha256`, so the actor/card mismatch is not caught elsewhere.

I reproduced this with a valid Surge actor and unchanged actor hash, but a card
whose style was changed to `none` and whose style inputs were removed. The
one-seed style runner exited 0 and printed PASS. A caller can therefore produce
a falsely labeled style result with `[0,0]` conditioning, exactly the failure
mode the corrected tactical wrapper was designed to prevent.

Required change: validate card schema, actor SHA-256, expected style and exact
one-hot values before inference; refuse every mismatch rather than falling back
to unconditioned inference. Bind the runner's requested style to that
validation, and add negative controls for `style:none`, wrong one-hot values,
nonfinite values, missing inputs and actor-hash mismatch. The stricter
`StyledPolicy` in `style_tactics.gd` is a useful model, but its tests do not
cover this separate generated-overlay path.

### 2. Blocker: the font validation runner cannot validate the committed candidate

`tools/font_lab/run_validation.sh:79,100-104` passes the current checkout HEAD
to `generate_font.py --verify`. The generator includes that value verbatim in
the manifest (`generate_font.py:287-297,356-366`). The committed manifest records
the earlier font-producing commit `cca8423e610a3839f87545f6415f687ca041166b`.
Every later checkout therefore changes the expected manifest even when the TTF,
glyph recipes and generator are byte-identical.

The exact-candidate runner exited 1 before coverage, negative controls or the
Godot lab. Rebuilding with the recorded source SHA passed byte-for-byte, while
using candidate `f90c7f8` failed only on that manifest field. Thus this is a
runner/reproducibility defect, not evidence that the font bytes are
nondeterministic or invalid.

Required change: verify deterministic font bytes independently of the mutable
checkout HEAD. For example, verify against the manifest's recorded source SHA
and validate that identity separately, or compare a normalized manifest that
excludes only the source-identity field. Add a regression that runs the full
font runner from a later commit with unchanged font inputs.

## Minor suggestions, not correctness blockers

- `tools/learning_pilot/style_tactics.gd:494-508` emits `participant_finished`
  but not the termination reason, configured deadlines or safety-cap outcome.
  The main lab reports these correctly. Adding them to tactical rows would make
  the retained 63/81 Switch result self-describing instead of requiring a
  separate main-lab artifact.
- The font evidence correctly labels proof-sheet inspection as limited. Keep
  the final visual/accessibility gates open; the new image inspection does not
  close them.
- Update the checkpoint task's base SHA to the actual full commit used for the
  intended `96fe491` base.

## Areas that looked sound

- Audio admission uses public car ID before voice kind for equal-rank ties and
  passed the reversed-input regression. Validation precedes committed target
  mutation, pause/mute preserve admitted objects, and the limiter's source-peak
  assumption is explicit. These are headless target contracts, not audible or
  backend verification.
- Recovery now rewinds participant progress and gate history together, and the
  regression checks a genuine missed gate followed by a second non-recovering
  decision. Deadline disabling is exercised by a real slow valid policy while
  the 600-second safety cap remains enabled.
- Safety substitutions with executable non-null Classic commands are counted
  and executed rather than mislabeled as evaluator refusals. Per-tick pass
  metrics exclude recovery, wrap and discontinuous/nonfinite transitions.
- Seeded timeout propagation and fake-engine termination behavior passed both
  the real ten-seed lab and hermetic tests.
- The final Switch failure is not hidden: the committed summary is `pass:false`,
  the evidence documents 18 safety-cap terminations and rejects the actor as an
  acceptable learned rival. The remaining `ok:true` tactical summary is
  explicitly documented as instrumentation success, not policy completion or
  style success.

## Final assessment

The candidate contains useful, mostly well-tested repairs and honest failure
evidence. However, the separate generated-overlay path can silently invalidate
a style evaluation while returning PASS, and the committed font runner fails on
the exact candidate for a reproducible source-identity coupling defect. These
require correction and focused negative regressions before checkpoint approval.
No tracked source was edited, staged, committed, pulled or pushed; this report
is the only file I added to the checkout.
