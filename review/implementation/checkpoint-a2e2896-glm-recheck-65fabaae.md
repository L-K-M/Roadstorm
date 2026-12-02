# Independent checkpoint recheck: candidate `a2e2896` (GLM 5.4)

- Reviewer model/provider: GLM 5.4 (`glm-5.4`) through the Pi `zai` provider,
  reasoning level high, session `65fabaae-a099-4881-93e9-815e8ddfe39c`. Scoped
  recheck of the two `f90c7f8` findings plus the minor dispositions named in the
  task. I did not read the StepFun recheck of `a2e2896` before writing this.
- Date: 2026-12-02 (UTC).
- Candidate: `a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41` ("Reject mismatched
  generated style overlays"), 5 files, +370/-29.
- Previous checkpoint: `f90c7f86b117cd50af199b987f052217a2a65388`; ten commits
  between them, merge-base `f90c7f8`.
- Verdict: **pass**. Both findings that made `f90c7f8` "changes required" are
  fixed and reproduce from the candidate itself: the StepFun style-overlay
  false PASS now exits 1 with every styled prediction refused, and the full
  font runner passes from a tree whose HEAD differs from the recorded
  provenance. One new minor finding came out of my own negative control (the
  runner's "generated overlay" gate is a two-line marker grep, item 8). The
  remaining minors from both `f90c7f8` reviews are documented, not re-litigated.

## Capability limits of this review

Text and headless only. No audible, visual, gameplay or acceptance claim was
tested. The rendered proof sheet was hashed, not visually approved. Single host,
pinned `4.7.2.stable.official.ed1daf0bf` only. I did not rerun the 81-episode
style matrices, the 300-race matrix, the tactical matrix, `tools/ci/ci.sh`,
export smoke or any training. The three style-evaluation lab runs I made are
one seed (2202, 27 episodes) each: a positive control, the StepFun scenario,
and one new negative control.

Wall time was about 40 minutes (23:07Z to 23:47Z), of which roughly 22 were
lost to a mistake of mine described under "Git adapter" below. Effective review
time was about 20 minutes.

## Source, engine and isolation

- Source: plain `git archive --format=tar a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41`
  extracted to `work/agents/65fabaae-a099-4881-93e9-815e8ddfe39c/source/`.
  The tarball's SHA-256 is
  `2b38ea927df95d74dfbe8a0401c7bdf1d4afeccf48169d7d903e71a57767339c`
  (2,051 entries). No `.git` is inside the archive.
- Engine: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`,
  `--version` = `4.7.2.stable.official.ed1daf0bf`, binary SHA-256
  `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`,
  equal to `editor_sha256` in `tools/toolchain/pin/checksums.txt:15`. The
  coordinator's `verify_then_extract.log` records the archive as VERIFIED
  against the pinned SHA-512 before extraction.
- Python: `work/learning-venv/bin/python` (CPython 3.11.18, fontTools 4.69.1,
  Pillow 13.0.0) for everything, including `test_styles.py`, which needs
  gymnasium and numpy through `style_env.py`. The runners' own inline
  `python3` calls used Homebrew 3.15.2.
- Private state: every Godot call ran with the runners' job-local HOME, TMPDIR
  and XDG directories under the job directory; the lock was
  `scratch/godot.lock`; no shared `.godot/` cache was read or written.
- No tracked source was edited, nothing was staged, committed, pulled or
  pushed, and no branch, worktree, clone or agent was created. This report is
  the only file I added to the checkout.

The shared checkout moved during the review: HEAD went `a2e2896` to `fc21b9c`
("Record the a2e2896 StepFun recheck", one file under `review/`) to
`190b477`, and at 23:45Z it carried another agent's uncommitted font-lab edits
(` M docs/evidence/original-ui-font-20261202.md`, ` D
tools/font_lab/project.godot`, ` M tools/font_lab/run_validation.sh`, `??
tools/font_lab/font_lab_project.godot`). Nothing from that newer HEAD or those
working-tree edits is used below; every result comes from the archive.

### Git adapter (deviation, disclosed)

`git archive <sha>` run with `-C` pointing at a directory nested under the
ignored `work/` tree emits 0 entries, because git archive applies the current
directory as an implicit pathspec. The learning runners therefore staged an
empty tree and exited 2 at their first overlay `cp`
(`cp: .../stage/src/src/learning/roadstormer_policy.gd: No such file or
directory`) when I first drove `run_style_eval.sh` from the archive. This is
fail-loud, not a false pass, and is the same limitation that led the StepFun
reviewer to an adapter.

For the three style-evaluation runs only, I put a job-local read-only `git`
wrapper first on `PATH` (`scratch/bin/git`). It answers
`git -C <dir> rev-parse --verify HEAD^{commit}` with the exact candidate SHA,
refuses to archive any other SHA, and otherwise execs `/opt/homebrew/bin/git`.
The runner then printed `frozen source a2e2896e4ad7…` and
`source archive sha256 2b38ea92…`, identical to my plain archive. The font
runner was run without the adapter.

My first draft of that wrapper resolved the real git with
`command -v -p git`. Under the modified PATH that found the wrapper itself, and
`exec` replaced the process in a tight loop (pid 3293, 100% CPU, 23:16Z to
23:38Z). I found and killed it, pinned the absolute path, and re-verified. No
file was affected. The disk watchdog did not fire.

## Files inspected

Read in full from the archive: `tools/learning_pilot/prepare_style_policy.py`,
`run_style_eval.sh`, `test_styles.py`, `test_style_tactics.py` (harness
dependency only), `src/learning/roadstormer_policy.gd`,
`tools/font_lab/run_validation.sh`, `generate_font.py` (args, manifest, verify),
`validate_coverage.py`, `test_verification.py`, `README.md` (font lab),
`assets/fonts/roadstorm_ui_manifest.json` (key fields),
`tools/audio_mix_lab/README.md` (case list) and
`validate_audio_mix.gd` (case registry). Read in part: the `git diff
f90c7f8..a2e2896` for every in-scope file, `run_style_tactics.sh:40-62`,
`learning_eval_lab.gd` constants (lines 12-19),
`docs/evidence/original-ui-font-20261202.md`, `learning-styles-20261202.md`
(overlay-repair section), `speed-hud-font-20261202.md` (coverage lines),
`docs/STATUS.md` tail, `tools/learning_pilot/README.md:178-215`.

## Commands actually run and outcomes

All paths below are relative to the job directory
`work/agents/65fabaae-a099-4881-93e9-815e8ddfe39c/` unless absolute.

1. Archive: `git -C <main> archive --format=tar a2e2896e4ad7ed10481b81e6d16dfa408bd1ac41 | tee source.tar | tar -x -C source`.
2. Font runner, committed script, from the archive, no adapter:
   `cd source && tools/font_lab/run_validation.sh --godot <pinned> --python <venv> --job-dir <job>/scratch/font-lab`
   with `ROADSTORM_GODOT_LOCK=<job>/scratch/godot.lock`. Result: exit 0 in 3 s
   (23:11:02Z to 23:11:05Z), `[font-lab] PASS`. Log: `logs/font-runner.log`.
3. Font negative control I added:
   `git show f90c7f8…:assets/fonts/roadstorm_ui.ttf > scratch/font-u00b0-negative/roadstorm_ui_f90c7f8.ttf`
   then `python tools/font_lab/validate_coverage.py --root source --font <that file> --json`.
   Result: exit 1, `missing_required: ["° (U+00B0)"]`. Log:
   `logs/coverage-u00b0-negative.json`.
4. Style tests: `cd source/tools/learning_pilot && <venv> -m unittest discover -s . -p 'test_styles.py' -v`
   with `ROADSTORM_GODOT=<pinned>`. Result: 6/6 OK in 2.164 s. Log:
   `logs/test_styles.log`.
5. Extended overlay probe (my scratch `scratch/extended_probe.py`): stages a
   minimal project like the committed test, generates the overlay with the
   candidate's generator, runs a GDScript probe that records the exact
   `last_error` per card, the feature count after each refusal, a stray-path
   case, a BC-at-wrong-path case, a cache-reset case, and predict() timing.
   Run for `surge` and `switch`. Result: both `pass=True`, 0 engine/script
   error lines. Logs: `logs/extended-probe-{surge,switch}.log`,
   `logs/extended-probe-summary.log`.
6. Timing baseline (my scratch `scratch/timing-project`): product policy
   `predict()` on one held-out observation. Result: 144.5 µs/call; SHA-256 of
   the 98 KB actor file 230.3 µs/call.
7. Style-evaluation runner, three one-seed runs, all with `--project <archive>`,
   `--godot <pinned>`, `--stage-dir scratch/style-eval-stage`, `--timeout 300`,
   `--seeds 2202`, `KEEP_SCRATCH=1`, `ROADSTORM_STYLE_NAME=surge`,
   `ROADSTORM_STYLE_ACTOR=scratch/style-repro/surge-actor.json` (byte copy of
   the committed Surge actor, SHA-256 `9c0c31af…`), and the adapter on `PATH`:
   - RUN A, positive control: `ROADSTORM_STYLE_CARD=scratch/style-repro/surge-card.json`
     (byte copy of the committed Surge card),
     `ROADSTORM_STYLE_POLICY=scratch/style-repro/surge-overlay.gd` (generated by
     the candidate's `prepare_style_policy.py --style surge`, SHA-256
     `9cceef8a…`). Result: exit 0, PASS, 12/12 cases,
     `CHECKS_TOTAL=8859 CHECKS_FAILED=0`, failure probe rc 74.
   - RUN B, the StepFun scenario: same actor and overlay; card copied and
     mutated exactly as StepFun did (`style` set to `none`, `style_inputs`
     removed, `model_sha256` left valid). Result: exit 1, FAIL, 12/10 cases,
     `CHECKS_TOTAL=8855 CHECKS_FAILED=140`, failure probe rc 1.
   - RUN C, my negative control: correct card and actor, but
     `ROADSTORM_STYLE_POLICY=scratch/style-repro/product-with-markers.gd`, the
     product `roadstormer_policy.gd` with the two marker constants appended
     (SHA-256 `ef3f8b6b…`, 254 lines, no `_validate_style_overlay`). Result:
     exit 0, PASS, 12/12 cases, `CHECKS_TOTAL=8859 CHECKS_FAILED=0`, probe rc 74.
   Logs: `logs/style-repro-{positive,mismatch,c}-runner.log` (runner output),
   `logs/style-repro-*-lab.log` (combined lab log), per-run staged policy,
   card fields, summary and validate logs under `scratch/staged-policies/`.

Not run: the other learning runners (`run_style_tactics.sh`,
`learning_eval_lab/run_validation.sh`, `seeded_race_lab`), `test_style_tactics.py`,
`test_pilot.py`, `test_ppo.py`, the audio labs, `hud_lab`, `ci.sh`, export
smoke, any matrix.

## Findings

### Scope 1: generated style-overlay false PASS (StepFun finding 1)

Verified fixed. Evidence:

1. **Generation requires a style and embeds it.**
   `prepare_style_policy.py:108` makes `--style` required with choices
   `surge|switch`; line 128 substitutes it into
   `const STYLE_OVERLAY_EXPECTED_STYLE := "__STYLE__"` (line 33). Output is
   refused outside `work/` (lines 111-117); `test_styles.py:92-104` covers both
   refusals and passed.
2. **Every malformed card refuses before inference.** The generated
   `predict()` runs the product observation validator first, resets
   `style_overlay_features`, and for the PPO path calls
   `_validate_style_overlay()` (`prepare_style_policy.py:44-72`), which checks
   in order: card parses as a JSON object (47-54), schema
   `roadstorm.learning_pilot.ppo_model_card.v1` (55), style equals the
   embedded style (57), two `style_inputs` (59-61), the exact finite one-hot
   pair `[1.0, 0.0]` for surge or `[0.0, 1.0]` for switch (62-65), a 64-char
   lowercase-hex `model_sha256` (66-68), and the staged actor's SHA-256
   (69-71). The only `inference.predict(` call site in the generated file is
   line 155, immediately after `style_overlay_features = features` on line
   154, so an empty `style_overlay_features` after a refusal proves inference
   was never reached. My extended probe ran 24 malformed cards per style: the
   committed seven (`none`, `wrong-style`, `wrong-one-hot`, `nonfinite`,
   `missing-inputs`, `bad-schema`, `actor-hash`) plus 17 I added
   (`swapped-one-hot`, `nan-input`, `three-inputs`, `one-input`,
   `string-inputs`, `bool-inputs`, `inputs-not-array`, `near-one-hot`,
   `style-null`, `style-missing`, `hash-missing`, `hash-short`,
   `hash-uppercase`, `hash-not-string`, `schema-missing`, `invalid-json`,
   `non-object`, `empty-file`). All 48 refusals returned null, left
   `style_overlay_features` empty, and began with `invalid_style_overlay:`;
   each message matched the gate I expected it to trip. The same PPO actor at a
   non-allowlisted path and the BC actor at a wrong path were both refused
   with `unexpected evaluation actor path or BC control hash`. A reset of the
   cached card followed by a bad card was refused.
3. **Correct Surge uses `[1,0]`.** With the committed Surge card the probe
   reached inference with features 60/61 = `1.0/0.0` (64 features); the switch
   overlay reached it with `0.0/1.0`. The committed test asserts the surge
   pair (`test_styles.py:29-30, 192`) and passed under the pinned engine.
4. **BC remains unconditioned.** The `elif` at `prepare_style_policy.py:27-28`
   admits only `res://tools/learning_pilot/artifacts/actor.json` with SHA-256
   `131ecf06…` (constant at line 38; I recomputed the committed BC actor's
   hash and it matches). That path performs no card read and no feature
   replacement. With the card path set to a missing file the BC actor
   predicted normally with features 60/61 = `0.0/0.0`. The lab's own
   `BC_ACTOR_PATH` (`learning_eval_lab.gd:17`) is the identical string, so the
   real lab takes this branch.
5. **The runner binds the requested style to the overlay and the actor to the
   card before staging.** `run_style_eval.sh:33-65` runs before any `git`
   call (line 77): `none` rejects a file containing the generated marker
   (35-37); `surge|switch` require a file that is not the product policy
   (`-ef`, 41-43), that contains both exact marker lines (44-46), and whose
   card is a PPO card whose `model_sha256` equals the actor's hash (47-61);
   anything else exits 2 (63-64). `test_styles.py:106-126` exercises the three
   shell-level refusals and passed. Line 108 now prints
   `style=<name> policy_sha256=<sha>` for audit.
6. **The StepFun scenario fails loudly through the real runner.** RUN B is the
   exact mutation StepFun reported (valid actor hash, card style `none`, no
   inputs). The shell gate passed as designed (actor and card are consistent),
   the lab ran, and every styled prediction was refused: `evaluate_ppo`
   recorded 27 episodes, 0 finishes, 27 refusals, mean decisions 0.0, and
   every `last_refusal` was `invalid_style_overlay: evaluation model card
   style does not match generated overlay`; `runtime_ppo_actor` and
   `evaluate_ppo` failed, 140 checks failed, the failure probe returned rc 1
   because its control prediction was refused, and the runner printed
   `[learning-eval] FAIL` and exited 1. Classic and BC cases still passed.
   RUN A with the correct card passed 12/12 with 27/27 finishes and 0
   refusals, matching the candidate's recorded one-seed result
   (`docs/evidence/learning-styles-20261202.md`, "12/12 cases and 8,859/8,859
   checks" and "10/12 cases, 8,855 checks, 140 failures"). Every number I
   observed reproduces that record.

Observations on this scope, none blocking:

7. **The committed `nonfinite` variant is refused by Godot's JSON parser, not
   by the finite check.** Godot rejects the `Infinity` token outright
   (`Expected 'true', 'false', or 'null', got 'Infinity'`); `NaN` likewise.
   Godot's JSON cannot produce a non-finite float from text, so the
   `is_finite` branch inside `_number` is unreachable through the card file.
   The refusal still happens before inference, so the control proves what it
   needs to; the variant name just overstates which gate fired.
8. **New minor: the runner's "generated overlay" gate verifies two declared
   marker lines, not generator output.** RUN C used the product policy with
   `const STYLE_OVERLAY_GENERATED := true` and
   `const STYLE_OVERLAY_EXPECTED_STYLE := "surge"` appended. It passed
   `run_style_eval.sh:35-46`, the runner printed `style=surge`, and the lab
   reported PASS 12/12 while the staged policy had no validator and never
   wrote features 60/61. The outcome differs from RUN A (mean decisions 163.4
   vs 158.1; proximity episodes 24 vs 27), so this is a genuinely mislabeled
   unconditioned evaluation, not a no-op. I rank it minor rather than
   important because it requires deliberately fabricating the markers; every
   plausible mistake is now refused (product policy as-is: exit 2; overlay
   with missing or different style const: exit 2; overlay from the
   pre-`a2e2896` generator: no marker, exit 2; consistent actor and card with
   the wrong style: FAIL at runtime). The runner's own usage string says
   "styles require a matching generated policy overlay" (`run_style_eval.sh:17`),
   which states more than the gate checks; the README sentence at
   `tools/learning_pilot/README.md:201-202` ("rejects the product/default policy
   or an overlay whose embedded style differs") is accurate. Suggested fix,
   small: have the runner regenerate the overlay from `$PROJECT/src/learning/roadstormer_policy.gd`
   with `--style "$STYLE_NAME"` into the stage and require `cmp` equality
   with `$POLICY_SOURCE` (generation is deterministic: the surge overlay's
   SHA-256 is `9cceef8a…` from product policy `6d400e6d…`), or at least
   `grep -q 'func _validate_style_overlay'`. Recording the generated seam
   hashes in the evidence would make the printed `policy_sha256` auditable;
   the evidence does not record them.
9. **The runner's inline Python check does not compare `card.style` to
   `ROADSTORM_STYLE_NAME`.** A consistent switch actor and card requested as
   `surge` with a surge overlay passes the shell gate and is only refused at
   runtime by the GDScript (every tick). Fail-closed, but a one-line shell
   check would refuse before staging.
10. **The actor hash is recomputed on every `predict()` while the card is
    cached** (`prepare_style_policy.py:45-54` cache the card; line 69 hashes
    every call; line 27 hashes every BC call). Measured: product `predict()`
    144.5 µs, SHA-256 of the 98 KB actor 230.3 µs, overlay `predict()` 328 to
    376 µs per call. Evaluation-only, and it makes the check robust to the
    actor file changing mid-run, but the asymmetry looks unintentional.
11. **The committed 81-episode style matrices predate the repaired seam.** The
    evidence says so ("the historical evaluation hashes above still describe
    the pre-repair seams") and limits the claim to "refusal and runner
    binding". My one-seed RUN A (27/27 Surge finishes) is consistent with the
    committed Surge 81/81 but does not replace a rerun; Switch 63/81 has not
    been re-observed through the repaired seam.

### Scope 2: font runner HEAD coupling (GLM finding 1, StepFun finding 2)

Verified fixed. Evidence:

1. **The full committed runner passes from the candidate.** Exit 0; every
   step produced its artifact under `scratch/font-lab/font-lab-run/logs/`.
   Generator verify `"status": "verified"`; `test_verification.py` 3/3;
   coverage `"status": "pass"`; coverage negative rc 1; version probe equal to
   the pin; import with no error lines; `FONT_LAB_PASS checks=19 failed=0`;
   Godot negative `FONT_LAB_FAIL checks=19 failed=1` with rc 3; proof sheet
   rendered 1600 x 2654, SHA-256
   `240bc9883bff6a01a4581f990190d22a1097c4bdbc4677580f58d293a4d406c6`,
   equal to the value recorded at `docs/evidence/original-ui-font-20261202.md:175`.
2. **Recorded provenance, not HEAD, drives deterministic verification.**
   `run_validation.sh:80` reads `repository_source_sha` from the committed
   manifest and lines 102-106 call `generate_font.py --verify` with no
   `--source-sha`; `generate_font.py:351-359` then reads the recorded SHA from
   the manifest before rebuilding, and lines 373-376 compare TTF and manifest
   bytes. `CHECKOUT_SHA` (line 79) is only echoed (97) and written to the
   summary (193) next to `recorded_font_source_sha` (194) and
   `source_sha_role` (195). In my run the checkout identity was
   `fc21b9c1ab083febd5f91219eddf0965a568a446` while the recorded provenance
   was `b1b2857b15f35750c4bf7a676e37ae3affefb750`, and the verify still
   passed. The recorded run in the evidence had both values equal, so this is
   stronger evidence of decoupling than the evidence itself shows. The
   verified font is `dfcd9b5a…`, 7,784 bytes, 79 glyphs, 78 cmap characters;
   manifest `bbed051d…`; generator `f7abf9e4…`; glyph recipes `5450d7bd…`.
   All four match the table at `original-ui-font-20261202.md:36-40`.
3. **U+00B0 coverage passes, by the required-character rule.**
   `generate_font.py:36` and `validate_coverage.py:26` both list `°` in
   `REQUIRED_CHARACTERS`; the validator computes `missing_required = required
   - cmap` (line 166) and reports `required_characters: 78, missing_required:
   []`. The committed TTF's best cmap contains U+00B0 mapped to a glyph with
   18 coordinate points. The Godot lab's "every required character has a
   non-.notdef glyph" check covers it too. My negative control: the candidate
   validator against the `f90c7f8` font (`f976a079…`, 7,700 bytes, 77 cmap)
   exits 1 with `missing_required: ["° (U+00B0)"]`, so the rule is distinctive
   for the degree sign specifically.
4. **Negative controls remain distinctive.** Snowman U+2603 scene: rc 1,
   `"status": "fail"`, `unsupported: ["☃ (U+2603)"]` with the literal
   occurrence recorded. Wrong expected glyph count (80): exactly one of 19
   checks failed, rc 3. `test_verification.py`: a later checkout verifies
   without `--source-sha` and preserves the producing SHA (43-51); a flipped
   font byte fails with "TTF differs from deterministic rebuild" (53-58); an
   explicit wrong provenance fails with "manifest differs" (60-63).

Residual, minor:

5. **The runner still requires a git checkout and still reports the enclosing
   repository's HEAD.** `run_validation.sh:62` requires `git` and line 79
   runs `git rev-parse HEAD` under `set -eu`, so the script cannot run
   outside any repository, and from a nested archive `checkout_sha` is the
   enclosing checkout's HEAD, which may differ from the archive's commit (it
   did here: `fc21b9c1` vs the candidate `a2e2896`). This is a reporting
   imprecision only; no verification depends on it.
6. **The lexical extractor does not see the one HUD literal that uses the
   degree sign.** `src/presentation/speed_hud.gd:389` is
   `return "%s %d°" % [...]`, a formatted return matched by none of the
   patterns at `validate_coverage.py:30-33, 95-100`; `°` is absent from
   `extracted_characters` (53 unique). The pass therefore rests on the
   required-character rule and the FontFile and HUD labs, not on extraction.
   The evidence says exactly this (`original-ui-font-20261202.md:184-186`,
   `speed-hud-font-20261202.md:22-23, 108`), and the task's phrase "U+00B0
   coverage passes" is true in that sense. Noted so nobody reads the coverage
   report as proof that the HUD literal was extracted.

### Scope 3: minor dispositions

Verified:

- **Audio README lists ten cases.** `tools/audio_mix_lab/README.md:74-76`
  now ends `..., teardown_reset, unsorted_tie_break`. The validator registry
  (`validate_audio_mix.gd:8-11, 54-63`) defines exactly those ten, and
  `docs/evidence/audio-mix-20261202.md:47` says "All ten cases passed".
- **Stale tactical runner comment updated.** `run_style_tactics.sh:51-52`
  now reads "Overlay the current simulation explicitly so this runner can
  evaluate a pending repair without silently staging an older HEAD
  implementation", which accurately describes the `cp` of
  `$PROJECT/src/race/race_simulation.gd` on line 53. The earlier
  "uncommitted product source" wording is gone.

Still open, documented, not re-litigated here:

- GLM minor 3 (learning runners HEAD-bound, cannot target a SHA): unchanged
  for `learning_eval_lab`, `run_style_eval`, `run_style_tactics`,
  `seeded_race_lab`. The nested-archive manifestation in this report (0-entry
  archive, exit 2 with a `cp` error rather than a clear "empty stage" message)
  is a concrete consequence.
- GLM minor 4: `run_style_eval.sh:17` still prints `Usage: run_validation.sh`;
  lines 80 and 85 both `rm -rf "$stage/src/tools/learning_eval_lab"`.
- GLM minor 5 (station selector seeds all divisible by 3) and minor 6
  (headroom accessor redundancy): out of this recheck's scope, not rechecked.
- StepFun minor (`style_tactics.gd` rows omit termination reason and
  deadlines): `style_tactics.gd` is unchanged since `f90c7f8`.
- StepFun minor (checkpoint task base SHA): coordinator record, not code.
- StepFun minor (font visual gates): still open by the evidence's own words
  (`original-ui-font-20261202.md:188-190`).
- New trivial: `tools/font_lab/README.md:51-52` numbers two list items "6."

## Disposition of the `f90c7f8` findings

| Prior finding | Status at `a2e2896` | Evidence |
| --- | --- | --- |
| GLM 1 / StepFun 2: font runner cannot pass from the candidate | Fixed, verified | Font runner exit 0 from the archive; verify uses recorded `b1b2857b…` with checkout HEAD `fc21b9c1…`; `test_verification.py` 3/3 |
| StepFun 1: generated overlay evaluates unconditioned actor and PASSes | Fixed, verified | RUN B exits 1 with 27/27 styled refusals; 48 malformed cards refused before inference in the probe; surge `[1,0]`, switch `[0,1]`, BC `[0,0]` |
| GLM 2: audio README lists nine of ten cases | Fixed | `README.md:74-76` |
| GLM 3 (comment part): stale tactical runner comment | Fixed | `run_style_tactics.sh:51-52` |
| GLM 3 (runner part), GLM 4, 5, 6; StepFun minors | Remain, minor | Listed under scope 3 |
| New: marker-grep gate accepts a fabricated overlay (RUN C) | Open, minor | Item 8; suggested `cmp` against a regenerated overlay |

## What I checked and found sound beyond the findings

- The overlay inserts after the unique anchor following
  `_validate_observation` (`prepare_style_policy.py:15, 118-121`), so the
  product validator always runs on the original observation before any style
  edit, and the generator refuses a non-unique anchor.
- The product action block replacement (`prepare_style_policy.py:122-126`)
  preserves the product's refusal codes for wrong-size actions and
  unnormalized commands (`_style_command`, lines 75-88).
- `_style_card` is re-read whenever it is not a Dictionary, so a failed first
  parse is retried, not cached as a refusal.
- The runner copies the generated policy onto the lab's committed path
  (`run_style_eval.sh:81`) and the actor and card onto the lab's committed
  paths (82-83), so `Lab.PPO_ACTOR_PATH` (`learning_eval_lab.gd:16`) equals
  `STYLE_ACTOR_PATH` string for string.
- The font runner's staged project is built from the archive's own files
  (lines 85-89), so the live checkout's uncommitted font-lab edits did not
  reach my run.
- `test_verification.py` uses `tempfile` under the runner's job-local
  `TMPDIR` (line 108), leaving nothing behind.

## Artifacts

All under `work/agents/65fabaae-a099-4881-93e9-815e8ddfe39c/`:

- `source/` (archive of `a2e2896`, extracted; `source.tar` deleted after the
  SHA-256 above was recorded and reproduced by the adapter).
- `logs/font-runner.log`, `scratch/font-lab/font-lab-summary.json`,
  `scratch/font-lab/proof-sheet.png`,
  `scratch/font-lab/font-lab-run/logs/*` (generator-verify.json,
  verification-tests.txt, coverage.json, coverage-negative.json, version.txt,
  import.txt, font-lab.txt, font-lab-negative.txt, proof-sheet.json);
  `logs/coverage-u00b0-negative.json`,
  `scratch/font-u00b0-negative/`.
- `logs/test_styles.log`.
- `scratch/extended_probe.py`, `logs/extended-probe-{surge,switch,summary}.log`,
  `scratch/extended-probe-project/` (generated overlays, 24 variant cards
  each, `probe.gd`).
- `scratch/timing-project/` (baseline timing probe).
- `scratch/style-repro/` (`surge-actor.json`, `surge-card.json`,
  `surge-card-none.json`, `surge-overlay.gd`, `product-with-markers.gd`,
  `run_repro.sh`, `run_c.sh`); `logs/style-repro-*-runner.log`,
  `logs/style-repro-*-lab.log`, `logs/style-repro-*-driver.log`;
  `scratch/staged-policies/{A-positive,B-mismatch,C-handcrafted}/` (staged
  policy, card fields, `learning_eval_summary.json`, validate, import, probe
  logs). The three extracted stage trees and their tarballs were deleted after
  these were copied out (about 1.4 GB freed).
- `scratch/bin/git` (the read-only adapter), `scratch/env.sh`.

Scratch total after cleanup: 225 MB.
