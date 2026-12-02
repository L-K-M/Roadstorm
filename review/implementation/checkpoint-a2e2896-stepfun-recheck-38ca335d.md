# Scoped checkpoint recheck: a2e2896 (StepFun 5 Preview)

Date: 2026-12-02 (UTC)
Reviewer model/provider: `step-5-preview` / `stepfun`, through Pi
Candidate: `a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41`
Prior findings rechecked: `f90c7f86b117cd50af199b987f052217a2a65388`

**Verdict: pass**

Both blocking findings from `f90c7f8` are corrected within this scoped recheck.
The requested minor dispositions are also confirmed. No tracked source was
edited, staged, committed, pulled or pushed. No branches, worktrees, clones or
agents were created. This report is the only checkout file written.

## Frozen source and execution environment

I inspected and tested a plain `git archive a2e2896`, not the advancing shared
checkout. The source extraction and private caches are under this ignored job
directory:

```text
work/agents/38ca335d-a541-496d-be60-819aff04b5d1/source
work/agents/38ca335d-a541-496d-be60-819aff04b5d1/a2e2896.tar
```

Archive SHA-256:
`2b38ea927df95d74dfbe8a0401c7bdf1d4afeccf48169d7d903e71a57767339c`.

The learning runners invoke Git even for an archive. A job-local read-only Git
adapter returned candidate `a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41` for
`rev-parse` and streamed the frozen candidate tar for `archive`; all other
operations were rejected. The full font runner logged the full candidate SHA.
No result depends on shared-checkout HEAD.

Godot was the pinned
`work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`
(`4.7.2.stable.official.ed1daf0bf`). Python was
`work/learning-venv/bin/python` (fontTools 4.69.1).

## 1. Generated style-overlay false PASS: corrected

### Source evidence

- `tools/learning_pilot/prepare_style_policy.py:44-72` inserts the runtime
  validator into the generated evaluation-only overlay. Before any inference,
  it requires a JSON object, the PPO card schema, exact expected style, two
  inputs equal to the exact finite one-hot pair, a valid lowercase SHA-256, and
  an actor digest matching that hash. The finite check is implemented by
  `src/learning/roadstormer_policy.gd:223-230`.
- In the generated overlay, `prepare_style_policy.py:16-27` calls this validator
  before replacing observations and returns `invalid_style_overlay` on failure.
  The instrumentation vector is populated only after validation
  (`prepare_style_policy.py:20-25`), and inference is the generated action path.
- `tools/learning_pilot/run_style_eval.sh:33-65` binds the requested style to the
  generated overlay. `none` rejects a generated overlay; `surge`/`switch` reject
  the product policy, missing/wrong generated markers, and a different expected
  style. Lines 47-61 additionally validate PPO schema and actor/card SHA-256
  before staging or importing Godot.
- `tools/learning_pilot/test_styles.py:159-193` defines the seven negative card
  variants and asserts refusal before inference, zero populated features,
  `[1,0]` on positive Surge inference, and an unconditioned BC control.

### Execution

Focused tests, with `ROADSTORM_GODOT` explicitly set:

```sh
cd work/agents/38ca335d-a541-496d-be60-819aff04b5d1/source
env PATH="$JOB/bin:$PATH" \
  ROADSTORM_GODOT="$REPO/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot" \
  "$REPO/work/learning-venv/bin/python" -m unittest discover \
  -s tools/learning_pilot -p 'test_styles.py' -v
```

Exit 0: 6/6 tests passed. Artifact: `style-tests.log`.

I also ran an independent preserved probe (`independent_style_probe.py`) using
the candidate generator, committed Surge actor/card, candidate probe contract,
and a copied BC actor. Its exact core invocation was:

```sh
env ROADSTORM_GODOT="$PINNED_GODOT" "$PYTHON" \
  "$JOB/independent_style_probe.py" "$JOB/source" "$JOB/style-controls"
```

It imported the isolated Godot project and executed `res://probe.gd` against
all seven negative cards. Exit 0. Artifact: `style-controls.log`, with:

```json
{"bc_control_unconditioned":true,"failures":[],"pass":true,
 "positive_features_60_61":[1,0],
 "refused_before_inference":["none.json","wrong-style.json",
 "wrong-one-hot.json","nonfinite.json","missing-inputs.json",
 "bad-schema.json","actor-hash.json"]}
```

A null command plus zero `style_overlay_features` in each negative case verifies
refusal before inference. The positive case reached inference with `[1,0]`.
The BC control ran with a missing style card and `[0,0]` observations, as
required. The old valid-Surge-actor/card-`none` false PASS is therefore closed.
The runner product-policy and mismatched-style controls also passed in the
focused suite. No style race matrix was rerun.

## 2. Font runner HEAD coupling: corrected

### Source evidence

- `tools/font_lab/run_validation.sh:79-80` separates checkout identity from the
  manifest's recorded `repository_source_sha`.
- `tools/font_lab/run_validation.sh:100-104` calls `generate_font.py --verify`
  without supplying checkout HEAD.
- `tools/font_lab/generate_font.py:351-359` obtains implicit verification
  provenance from the existing manifest. Lines 370-376 still compare rebuilt
  font and manifest bytes exactly. Lines 391-392 explicitly label this SHA as
  provenance preserved from the recorded manifest.
- `tools/font_lab/run_validation.sh:215-220` records the same provenance role in
  the summary rather than substituting current HEAD.
- `tools/font_lab/test_verification.py:44-52,55-67` covers later-checkout
  verification without an explicit source SHA, byte preservation, font mutation
  rejection, and explicit wrong-provenance rejection.

### Full runner execution

```sh
env PATH="$JOB/bin:$PATH" \
  ROADSTORM_FONT_JOB_DIR="$JOB/font" \
  ROADSTORM_GODOT_LOCK="$JOB/font/godot.lock" \
  ROADSTORM_GODOT="$PINNED_GODOT" \
  ROADSTORM_PYTHON="$REPO/work/learning-venv/bin/python" \
  "$JOB/source/tools/font_lab/run_validation.sh" \
  --godot "$PINNED_GODOT" --python "$PYTHON" --job-dir "$JOB/font"
```

Exit 0: full deterministic verification, 3/3 verification tests, literal
coverage, coverage negative control, isolated pinned-Godot FontFile lab, lab
negative control, and proof generation. Artifact: `font-runner.log`.

The runner reported checkout
`a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41`, recorded provenance
`b1b2857b15f35750c4bf7a676e37ae3affefb750`, font SHA-256
`dfcd9b5a2e11555b520f06ca3929c68d982aa960d116aef422971e062f8287bf`,
and manifest SHA-256
`bbed051dd951f56c5b71071a8040d3511ba6ef57bae867bfe3576847d866cdd9`.
Thus candidate HEAD and producing provenance demonstrably differ while exact
verification succeeds.

U+00B0 is authored in `assets/fonts/roadstorm_ui_glyphs.json:8380`, required by
`tools/font_lab/validate_coverage.py:22-26`, and expected by
`tools/font_lab/font_lab.gd:12`. A direct candidate-TTF check found U+00B0 mapped
to the degree glyph. Coverage passed with 78 required characters,
`missing_required: []`, and `unsupported: []`.

Negative controls remain distinct:

- Coverage snowman control exited 1, `status: fail`, identifying U+2603.
- Godot wrong-glyph-count control exited 3, `FONT_LAB_FAIL`, exactly one failed
  check out of 19.
- Font-byte mutation verification exited 1 with
  `TTF differs from deterministic rebuild`.
- Explicit wrong provenance exited 1 with
  `manifest differs from deterministic rebuild`.

Artifacts are under `font/font-lab-run/logs/`. This is not final visual,
accessibility, localization or release approval.

## 3. Minor dispositions

- `tools/audio_mix_lab/README.md:72-76` now lists ten cases, including the former
  omission `unsorted_tie_break`. Confirmed by source inspection; I did not rerun
  the audio matrix.
- `tools/learning_pilot/run_style_tactics.sh:51-52` now describes explicitly
  overlaying the current simulation for pending repairs, replacing the stale
  claim that the recovery repair is uncommitted. Confirmed by source inspection.
- Other prior minor suggestions, such as adding tactical termination metadata,
  are outside this scoped correction and are not treated as blockers.

## Final assessment

The two reproduced blockers at `f90c7f8` are fixed with passing focused controls
and a passing full font runner on the exact frozen `a2e2896` candidate. This is a
scoped checkpoint approval, not gameplay or release certification.
