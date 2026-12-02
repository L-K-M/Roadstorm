# Independent checkpoint review: candidate `f90c7f8` (GLM 5.4 replacement)

- Reviewer model/provider: GLM 5.4 (`glm-5.4`) through the Pi `zai` provider,
  reasoning level high, session `49c9bf6d-ca89-4b0d-b0ad-0747d4e2d2a2`. This is
  the replacement second reviewer; the earlier Mistral reviewer timed out with
  no report. I did not read the StepFun report before forming these findings.
- Date: 2026-12-02.
- Candidate: `f90c7f86b117cd50af199b987f052217a2a65388`.
- Base: `96fe4910a1db731d9d905e9c58af60d3c5082b2f` (merge-base confirmed; 14
  commits, 71 files, +94,613/-3,008 lines).
- Verdict: **changes required**. One important finding: the committed
  `tools/font_lab/run_validation.sh` cannot pass from the candidate commit (or
  any later commit) because it feeds `git rev-parse HEAD` into a manifest
  verify that pins `repository_source_sha` to `cca8423e`. The font itself is
  byte-deterministic and every other focused check reproduced. No product
  defect was found in the audio director, the recovery-progress fix or the
  evaluation lab. Everything else is minor.

## Capability limits of this review

Text and headless only. No audible quality, visual readability, gameplay or
acceptance claim was tested; the proof sheet was rendered but not visually
approved by me. Single host, pinned `4.7.2.stable.official.ed1daf0bf` only.
The 13-minute race matrix and the full style matrices were not rerun; their
committed summaries were inspected instead. The review took about 9 minutes of
wall time (22:36 to 22:45 UTC), within the 20-minute target.

I worked from a plain archive at
`work/agents/49c9bf6d-ca89-4b0d-b0ad-0747d4e2d2a2/source` created with the
command from the task. No tracked source was edited, nothing was staged or
committed, and no branch, worktree, clone or agent was created. Scratch, logs
and private `.godot/` caches live only under that job directory.

The archive has no `.git`. Five committed runners call
`git -C "$PROJECT" rev-parse HEAD`
(`tools/learning_eval_lab/run_validation.sh:41`,
`tools/learning_pilot/run_style_eval.sh:44`,
`tools/learning_pilot/run_style_tactics.sh:46`,
`tools/seeded_race_lab/run_validation.sh:36`,
`tools/font_lab/run_validation.sh:79`). From a plain archive nested under the
ignored `work/` directory of a larger checkout, that resolves to the enclosing
checkout's HEAD (`b1b2857b`, four commits after the candidate), not to the
candidate. I therefore drove the Godot validators directly against the
archive with a private runner (`scratch/run_godot_lab.sh`, private HOME/XDG
directories, private lock file, `timeout` and `lockf` bounds) instead of using
those shell runners, except where noted.

## Files inspected

Source and labs, read in full or in the relevant part:

- `src/audio/audio_director.gd` (full), `tools/audio_mix_lab/README.md`,
  `tools/audio_mix_lab/validate_audio_mix.gd` (case list, priority/tie cases),
  `tools/audio_mix_lab/run_validation.sh` (argument handling, staging,
  watchdog).
- `src/race/race_simulation.gd` (`build`, `_step_tick`, `_recover`,
  `_crossed_gates`, telemetry), `src/race/race_state.gd` (`advance_tick`,
  `_process_gate`).
- `tools/learning_eval_lab/learning_eval_lab.gd` (full),
  `validate_learning_eval_lab.gd` (full), `run_validation.sh` (full).
- `tools/learning_pilot/README.md`, `styles.json`, `style_env.py`,
  `prepare_style_policy.py`, `run_style_eval.sh`, `run_style_tactics.sh`,
  `style_tactics.gd` (full), `test_styles.py`, `test_style_tactics.py`, the
  diffs of `bridge_env.py`, `bridge_transport.gd`, `pilot.py`; the style
  model cards as consumed by `StyledPolicy.load_style`.
- `src/learning/roadstormer_policy.gd` (`predict`, `_validate_observation`).
- `tools/seeded_race_lab/run_validation.sh`, `test_runner.py`.
- `tools/font_lab/run_validation.sh`, `generate_font.py` (manifest and verify
  paths), `assets/fonts/roadstorm_ui_manifest.json`, `.gitignore` change.
- Evidence: `docs/evidence/audio-mix-20261202.md`,
  `learning-styles-20261202.md`, `learning-eval-deadline-fix-20261202.md`,
  `original-ui-font-20261202.md` (SHA and claim lines), `docs/STATUS.md` tail.
- Committed summaries under
  `tools/learning_pilot/artifacts/style-eval/` (all seven JSON files).

## Commands actually run and outcomes

Engine for every run: `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`,
`--version` = `4.7.2.stable.official.ed1daf0bf`. Python: the existing
`work/learning-venv/bin/python` (CPython 3.11.18, fontTools 4.69.1, Pillow
13.0.0, torch 2.5.1) and Homebrew `python3` 3.15.2 for the stdlib runner test.

1. Audio mix lab, committed runner against the archive:
   `tools/audio_mix_lab/run_validation.sh --project <archive> --godot <pinned>
   --private-dir <job>/scratch/audio/private --log <job>/logs/audio-mix-main.log
   --timeout 180 --overall-timeout 300`. Result: PASS, 10 cases, 554 checks,
   0 failed, deliberate-failure proof exit 3 with `"pass":false`. Measured:
   16 active voices and 16 headroom at full participation; five-voice pool
   evicts 11; limiter gain 5.5625e-5 on 16 x 1e6 gains bounded to 0.89;
   unsorted input IDs `[7..0]` admit `[0,0,1,1,2]`; 1000 steady updates with
   unchanged object and orphan counts.
2. Learning-eval regressions, Godot directly on the archive:
   `validate_learning_eval_lab.gd --summary-out=<job>/scratch/learning_eval_regressions_summary.json --regressions-only`.
   Result: PASS, 5/5 cases, 5,801 checks, 0 failed, 14 s. The deadline case
   records standard deadline `1000000000.0`, safety cap `600.0`, max ticks
   36000; the slow valid policy ran 210.67 s, finished, termination
   `participant_finished`. `failure_probe.gd` refused with exit 74 and
   `"pass":true`. No engine or script errors in the import or validate logs.
3. Style tactics, Godot directly on the archive: `style_tactics.gd
   --self-test` PASS 21/21 (per-tick pass counted once; recovery, wrap,
   discontinuous and nonfinite steps excluded; forward and behind pressure
   separate; one-hot inputs reach features 60/61; missing and mismatched cards
   refused); `--failure-probe` refused 9 negative counters, exit 74.
4. `test_styles.py` (venv Python, from the archive): 4/4 OK in 0.03 s.
5. `test_style_tactics.py`: **not run through its harness**, because it
   shells out to `run_style_tactics.sh`, which requires `git rev-parse HEAD`
   and would have staged the enclosing checkout's `b1b2857b` tree. The
   underlying Godot self-test and failure probe it wraps were run directly
   (item 3).
6. `tools/seeded_race_lab/test_runner.py` (Homebrew `python3`, from the
   archive): 4/4 OK in 1.96 s. It ran the committed runner, which staged
   `git archive HEAD` = `b1b2857b`; `git diff f90c7f8 HEAD --
   tools/seeded_race_lab` is empty, so the runner under test is the
   candidate's. Verified: requested `--timeout 37` reaches every stage, default
   600, invalid timeouts exit 2 before staging, a 1 s timeout kills the fake
   engine and skips the probe.
7. Font lab, committed runner against the archive:
   `tools/font_lab/run_validation.sh --godot <pinned> --python <venv>
   --job-dir <job>/scratch/font-lab` with a private
   `ROADSTORM_GODOT_LOCK`. Result: **FAIL** at the first step,
   `generate_font: manifest differs from deterministic rebuild`, after printing
   `source sha: b1b2857b…`. Diagnosis, run by hand:
   `generate_font.py … --source-sha f90c7f86… --verify` gives the same refusal
   (exit 1); `--source-sha cca8423e610a3839f87545f6415f687ca041166b --verify`
   prints `"status": "verified"` (exit 0), font SHA-256
   `f976a079c977a6df9d44bb08ef77eb4613b0c404ed6c593bc6718f14719b2a50`, 7,700
   bytes, 78 glyphs, 77 cmap characters, manifest SHA-256 `3c544192…`.
8. Font lab remaining steps, mirrored by hand with `--source-sha` pinned to
   the manifest value (`scratch/font_lab_steps.sh`): generator verified;
   coverage validator pass (53 unique characters from 34 literals in 5 files,
   all in the cmap); coverage negative control (snowman U+2603) exit 1 with
   `"status": "fail"`; isolated Godot import clean; `font_lab.gd` PASS 19/0;
   Godot negative control `--expected-glyph-count=79` exit 3 with `failed=1`;
   proof sheet rendered (1600x2462, SHA-256 `d753de50…`), status
   `rendered-not-visually-approved`.

Not run: `tools/ci/ci.sh`, export smoke, the 13-minute post-recovery matrix,
the full style evaluation and tactics matrices, `ppo_pilot.py` training.

Artifacts, all under `work/agents/49c9bf6d-ca89-4b0d-b0ad-0747d4e2d2a2/`:
`source/` (archive), `logs/audio-mix-main.log`,
`logs/learning-eval-regressions-validate.log`,
`scratch/learning_eval_regressions_summary.json`,
`logs/style-tactics-selftest-validate.log`,
`logs/style-tactics-failureprobe-validate.log`,
`logs/learning-eval-failureprobe-validate.log`,
`logs/python-and-font-checks.log`, `logs/font-lab-steps.log`,
`scratch/font-lab/font-lab-run/logs/generator-verify.json` (empty: the step
failed), `scratch/font-lab-steps/font-lab-run/logs/*` and
`scratch/font-lab-steps/proof-sheet.png`, `scratch/run_godot_lab.sh`,
`scratch/font_lab_steps.sh`.

## Findings

### Important

1. The documented font validation command fails from the candidate itself.
   `tools/font_lab/run_validation.sh:79` sets
   `SOURCE_SHA=$(git -C "$PROJECT" rev-parse HEAD)` and passes it at line 104
   as `--source-sha "$SOURCE_SHA" --verify`. `generate_font.py:293` writes
   that value into the manifest as `repository_source_sha`, and lines 365-366
   require the rebuilt manifest to equal the committed one byte for byte. The
   committed manifest pins `repository_source_sha` to
   `cca8423e610a3839f87545f6415f687ca041166b`
   (`assets/fonts/roadstorm_ui_manifest.json:512`), the font's own commit.
   Consequence, verified above: with `--source-sha` equal to the candidate
   (`f90c7f8`) or current main (`b1b2857b`), the runner exits 1 before any
   coverage, Godot or proof step; it only passes from a checkout whose HEAD is
   exactly `cca8423e`. The TTF comparison at lines 363-364 passed in both
   runs, so the shipped font is deterministic; the defect is in the
   verification plumbing, not the artifact. The evidence file is honest about
   the SHA at the recorded run (`docs/evidence/original-ui-font-20261202.md:5`,
   "Source revision at the recorded run: `cca8423e…`") but does not say the
   command stops working at the next commit. Suggested fix, low risk: derive
   `--source-sha` from the committed manifest's `repository_source_sha` (or
   exclude that field from the verify comparison), and add a check that the
   runner passes from a clean archive of the commit that carries it.

### Minor

2. The audio README under-reports its own cases. `tools/audio_mix_lab/README.md:72-76`
   lists nine validation cases; the validator runs ten, adding
   `unsorted_tie_break` (46 checks in my run). The evidence file correctly says
   "All ten cases passed" (`docs/evidence/audio-mix-20261202.md:47`).
3. The five lab runners are HEAD-bound and cannot target an explicit SHA. They
   archive `HEAD` and then overlay working-tree files
   (`tools/learning_eval_lab/run_validation.sh:41-46`,
   `run_style_eval.sh:44-53`, `run_style_tactics.sh:46-60`,
   `seeded_race_lab/run_validation.sh:36-43`). From the live checkout they
   test whatever HEAD is plus uncommitted edits; from a plain archive they
   silently resolve to the enclosing repository's HEAD. Each evidence file
   does state the HEAD it ran at, so the recorded results are traceable, but
   the runners are not reproducible against a named revision and
   `test_style_tactics.py` inherits the limitation (item 5 above). The comment
   at `run_style_tactics.sh:51-52` ("The recovery repair is uncommitted
   product source during this implementation run") is stale once this
   candidate merges.
4. `run_style_eval.sh:17` prints a usage line naming `run_validation.sh`; lines
   47 and 52 both remove `$stage/src/tools/learning_eval_lab`.
5. The held-out traffic arrangement's station selector never varies.
   `tools/learning_eval_lab/learning_eval_lab.gd:149` picks
   `[180.0, 420.0, 650.0][seed % 3]`, but all nine committed scenario seeds
   (1101, 1707, 5505, 2202, 3303, 6606) are divisible by 3, so every episode
   starts at 180 m. Line 154 also gives every training seed lateral +1.2 and
   two of three evaluation seeds -1.2. Not a correctness bug; the "arrangement"
   variety is smaller than the code implies.
6. `AudioDirector.get_total_voice_headroom()` and `get_reserved_other_headroom()`
   (`src/audio/audio_director.gd:232-238`) return the same number by
   construction (32 minus active voices). The README documents the second as
   including the unused audio pool, so this is redundancy, not a defect.

## What was checked and found sound

- Audio director. `setup` and `_accept` validate the listener, the count of
  eight, each record, unique IDs and full 0..7 coverage before any write; a
  refusal changes only `get_last_error()`. Admission is a repeated
  selection over fixed arrays with a total order (priority desc, attenuated
  gain desc, car ID asc, engine before tire), so the result does not depend on
  input order; the lab proves this with reversed IDs. Evicted requests are
  counted from the request flags after admission. The limiter is downward
  only (`min(1, 0.89/sum)`), applied uniformly, and the peak estimate is
  rescaled to exactly 0.89. `update` allocates nothing: value-type vectors,
  preallocated `_pending_cars`, no containers. Stream tokens are
  `car_id * 2 + kind` and stable for an unchanged order. Expected attenuation
  gains in the lab (0.18, 0.09, 0.063, 0.0036, 0.00126) are hard-coded
  independent values, not recomputed with the director's formulas.
- Recovery progress. The two added blocks in `_step_tick` commit the rewound
  station to `RaceState` for a recovered participant with no gate indices, so
  the next tick no longer sees the pre-recovery overshoot; the post-commit
  assertion covers every participant. `_recover` itself is unchanged from the
  base. The regression places a car 120 m past gate 2 and observes exactly one
  recovery, progress equal to station afterwards, and coherence on every
  later tick.
- Deadline-disabled completion. The evaluation lab builds its bridge with
  `standard_deadline_seconds = 1e9`, `safety_cap_seconds = 600`, 36,000 ticks,
  zero countdown, and reports both configured values per episode. The
  committed deadline-disabled summaries record `safety_cap_seconds: 600.0`
  for every episode I inspected, and the 18 Switch non-finishes consumed
  exactly 600.0 s each.
- Safety interventions. Executable Classic commands with a non-`none`
  refusal label are executed and counted (`safety_interventions`,
  `last_safety_intervention`), null commands remain refusals. Both the lab
  and `style_tactics.gd` implement this and test it.
- Style conditioning and packaging. `prepare_style_policy.py` inserts after
  the unique anchor that follows `_validate_observation`, duplicates the
  observation, and replaces only features 60/61 and the `style` field from the
  model card; it refuses any output path outside `work/`. `StyledPolicy`
  checks card style name, one-hot values, finite values and actor SHA-256
  before loading. `run_style_eval.sh` copies actor, card and policy onto the
  lab's committed paths, and the lab's own `validate_actor_model_card` then
  compares the overlaid actor against the overlaid card.
- Tactical metrics. A realized pass needs both cars continuous (step in
  [0, 25] m), a recovery-count change on either car drops both snapshots, and
  the crossing is `old_gap <= 0 < new_gap` on the committed per-tick record.
  Counter validation refuses negative, non-integer, over-sample and
  over-decision values; the failure probe exercises nine of them.
- Evidence accuracy. The Switch result is recorded as a failed bounded pilot:
  63/81 finishes, 18 `safety_cap` terminations, `pass: false`, 19 failed
  checks (18 finish-or-truncate requirements plus the aggregate), zero
  refusals and zero errors, mean 25.33 recoveries per episode. The 18
  non-finishing rows are recovery loops: 97 to 101 recoveries each, peak
  distance 0.98 to 0.99 of the lap, final progress 0.91 to 0.93. The
  deadline-baseline summary (18 `standard_deadline`) is retained and labelled
  a misconfigured baseline. Surge deadline-disabled is 81/81 with
  `pass: true`, 10,641 checks. Implementation defects and open acceptance
  gates are kept apart throughout.
