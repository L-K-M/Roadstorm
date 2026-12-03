# Scoped recheck of the `54e31e2` fixes at corrected candidate `cf550b5` (Mistral Large 4)

- Reviewer model/provider: Mistral Large 4 through Mistral Vibe
  (`VIBE_ACTIVE_MODEL=mistral-large-4`, route "Vibe model mistral-large-4").
  Session/job suffix `55de2e2f-f8b0-4080-9f95-e5ce2c212470`.
- Date: 2026-12-03 (UTC).
- Original candidate: `54e31e269fed22f7c490eedf2c3c03fa390e2cfb`.
- Corrected candidate (rechecked): `cf550b5b18d261f0820179495a668621bfce77c2`
  ("Record the Mistral follow-up checkpoint review"; tree
  `dd2eaaf9552ce47c8946cccbd1b320c76b477d97`).
- Original base: `9b91df413332556f558e31564b31e1b3b0d060c5`.
- Scope: recheck only the fixes for the findings in my original report
  `review/implementation/followup-54e31e2-mistral-d20f741f.md` (F1 music
  `technical` hashes, F4 engine-loops wording) and the Seaglass report
  `review/implementation/followup-54e31e2-seaglass-5a389f5a.md` (findings 1-4:
  music `technical` hashes, engine-loops "not registered", stale 7-entry
  registry line, replay runner nested-export failure). No full
  learning/race matrices or unrelated labs were rerun. This is a scoped
  recheck, not a new full review; the original report is preserved unchanged.
- Verdict: **pass** (for this scoped recheck). All four assigned items
  confirmed by execution on an independent immutable export of `cf550b5`;
  no new defect found in the changed paths `54e31e2..cf550b5`.

## Constraints honored

- Worked only inside the assigned report path and the ignored
  `work/agents/55de2e2f-f8b0-4080-9f95-e5ce2c212470/` verification directory
  (`git check-ignore` confirms `/work/` via `.gitignore:2`).
- No product source modified; no Git mutation of the shared repo (no
  stage/commit/pull/push, no branches/worktrees/clones of it); no agents
  spawned. `git archive`, `git rev-parse`, `git ls-tree`, `git diff`,
  `git check-ignore` were used read-only against the object store.
- One exception, documented: to run the replay lab against exactly
  `cf550b5`, I initialized a scratch git repo at
  `verify/export-git` (a byte copy of the export plus one local commit).
  This is not a clone/branch/worktree of the shared repo; its committed
  tree is provably identical to `cf550b5`'s tree (see below). Reason: the
  shared checkout's HEAD moved from `cf550b5` to `9d7940d` ("Record UI flow
  and M4B prerequisite batches", 33 files changed) while this recheck was
  running, so archiving from the shared top-level would no longer stage
  `cf550b5`.

## Independent immutable export of `cf550b5`

- `git archive cf550b5 | tee verify/source-cf550b5.tar | sha256sum` →
  tar stream SHA-256
  `93f6e1d2f43f0714fd694597ce882873d9466fae823855a0e7895bd4a1acacca`;
  extracted to `verify/export` (1881 files).
- Blob-for-blob equality with the commit: every one of the 1881 paths in
  `git ls-tree -r cf550b5` was hashed with `git hash-object` and compared
  to the commit blob SHA — 1881/1881 match, 0 mismatches, 0 extra files in
  the export.
- Scratch git snapshot for the replay runner: `verify/export-git`, scratch
  commit `ee227c990ae4dde9c9a94f1e51f54abae70ee9a1`, tree
  `dd2eaaf9552ce47c8946cccbd1b320c76b477d97` == `git rev-parse
  cf550b5^{tree}` — git-level proof the staged source is exactly `cf550b5`.
- All executable checks ran from `verify/export` (or `verify/export-git`)
  with private locks/logs under `verify/`; the shared working tree was
  never used as source content.

## Recheck 1 — replay lab runner (Seaglass finding 4 / evidence `replay-runner-nested-export-20261203.md`)

Changed file: `tools/race_replay_lab/run_validation.sh` (+11/-2 in
`54e31e2..cf550b5`). The fix, with export line references:

- resolves the Git top-level: `run_validation.sh:31`
  `REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel)` and `:32`
  `SHA=$(git -C "$REPO_ROOT" rev-parse HEAD)`;
- normalizes relative stage roots: `:34`
  `STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P)`;
- writes/extracts a private archive: `:41-44`
  `ARCHIVE=$stage/source.tar; git -C "$REPO_ROOT" archive --format=tar
  "$SHA" >"$ARCHIVE"; tar -xf "$ARCHIVE" -C "$stage"; rm -f "$ARCHIVE"`;
- rejects empty stages: `:45-48` `[ -f "$stage/project.godot" ] || { echo
  "frozen source archive is empty or not a Roadstorm project: $SHA" >&2;
  exit 2; }`.

Commands and outcomes (cwd = `verify/export-git`, the nested ignored
export; `--stage-root` given relative):

| Check | Command / probe | Outcome |
| --- | --- | --- |
| Full lab run | `sh tools/race_replay_lab/run_validation.sh --project . --godot /opt/homebrew/bin/godot --lock $V/replay.lock --stage-root ../replay-stage-rel --log $V/replay-validator.log --timeout 240 --keep-scratch` (godot `4.7.2.stable.official.ed1daf0bf`) | exit 0; `CHECKS_TOTAL=38 CHECKS_FAILED=0`; `RACE_REPLAY_LAB_SUMMARY {"cases":9,"cases_passed":9,"checks":38,"checks_failed":0,"pass":true}` (all 9 cases pass: committed_inputs 1, capture_contract 8, deterministic_serialization 4, restore_equality 4, corrupted_hash_refusal 3, schema_refusal 2, override_refusals 5, size_and_duration_limits 3, identity_refusal_atomicity 5); `failure_probe_rc=3 (expected 3)`; `race_replay_lab_status=0 source_sha=ee227c99…`; validator log has 0 ERROR/Parse lines |
| Relative stage root normalized | same run: `--stage-root ../replay-stage-rel` | scratch printed as absolute physical path `…/verify/replay-stage-rel/race-replay-lab.PpbaDF` |
| Private archive write/extract | kept scratch inspected + manual replay of lines 41-44 | stage contains full extracted project (2266 files) with `project.godot`; `source.tar` absent afterwards (written to `$stage/source.tar`, mode 600, extracted, removed); micro-repro showed a 219054080-byte `source.tar` written inside the private stage, 2134 entries, `project.godot` present after `tar -xf` |
| Staged source identity | `cat $stage/frozen_source_sha.txt` | `ee227c990ae4dde9c9a94f1e51f54abae70ee9a1` (scratch commit; tree `dd2eaaf…` == `cf550b5^{tree}`) |
| Empty-stage rejection | scratch repo `verify/emptyrepo` with one empty commit (`e8e698fa…`) and an untracked `proj/project.godot`; ran the export's runner with `--project $V/emptyrepo/proj` | exit 2, output exactly `frozen source archive is empty or not a Roadstorm project: e8e698fa70c3b14817a06894d0a99a0c3762a3eb` |
| Old vs new archive behavior | from the plain (non-git) nested export `verify/export`: `git -C . archive HEAD \| tar -t \| wc -l` vs `git -C "$(git -C . rev-parse --show-toplevel)" archive HEAD \| tar -t` | old nested archive: 0 entries (the `54e31e2` bug); top-level resolution: `/Volumes/…/Roadstorm`, archive lists 2146 entries incl. `project.godot` |
| Syntax | `sh -n tools/race_replay_lab/run_validation.sh` | OK |

Item 1 confirmed: top-level resolution, relative stage-root normalization,
private archive write/extract, empty-stage rejection all work; the lab run
from a nested ignored export with a relative stage root gives 9/9 cases,
38 checks, 0 failed, probe rc 3, runner rc 0.

## Recheck 2 — music `technical` hashes in `assets/manifest.json` (my F1; Seaglass finding 1)

Changed files: `assets/manifest.json` (music `technical` block: self-entry
removed, `manifest_content_sha256` corrected to `3d33a8ac…`) and
`tools/asset_manifest_lab/check_candidates.py` (+25: new
`check_music_candidate`, lines 182-201, wired at lines 244-245).

Direct comparisons in the export:

- `music.race_theme_candidate_01.technical.source_sha256` ==
  `assets/audio/race_theme_manifest.json` `source_hashes` exactly: both are
  the same five `tools/music_lab/*` entries (`README.md`, `check_music.py`,
  `race_theme_score.json`, `render_music.py`, `run_validation.sh`);
  **no self-entry** (`assets/audio/race_theme_manifest.json` is not a key of
  either map). Dict equality printed `True`.
- `technical.manifest_content_sha256` =
  `3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4` ==
  the nested manifest's own `manifest_content_sha256` (line 21).
- Independent recomputation of the content hash, two methods:
  (a) raw-byte line removal of the `"manifest_content_sha256"` line from
  the manifest file (90→89 lines), SHA-256 =
  `3d33a8ac1c56…a4a4`; (b) `json.dumps(unsigned, indent=2, sort_keys=True)
  + "\n"` (same formula as `render_music.py:35-36 canonical()` and the new
  checker code), SHA-256 = `3d33a8ac…`. Both equal the nested recorded value
  and the registry value; method (a) output is byte-identical to (b).
- On-disk `sha256sum` in the export: manifest
  `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` (the
  actual manifest byte hash, now recorded in the evidence doc), the five
  `tools/music_lab/*` files each match their recorded source hash, and
  `assets/audio/race_theme_candidate.wav` is
  `7e8367391e0a8c7f119c0a5789f381d0688e3fa1eddc9534e7e57bbc2925d841`.

Commands and outcomes:

| Check | Command (cwd = export) | Outcome |
| --- | --- | --- |
| Candidate checker | `python3 tools/asset_manifest_lab/check_candidates.py --root .` | exit 0; `checked 8 entries, 34 unique output paths`; `candidate registry checks: PASS` |
| Lab wrapper | `sh tools/asset_manifest_lab/run_checks.sh` | exit 0; checker PASS + `validate_manifest.py --check-hashes` `PASS (0 error(s), 0 warning(s))` |
| Full validator | `python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes` | exit 0, PASS |
| Music lab + probe | `sh tools/music_lab/run_validation.sh --private-dir work/verify-music-recheck --log work/verify-music-recheck.log --timeout 120 --overall-timeout 300` | exit 0, `[music-lab] PASS`; render `manifest_content_sha256 3d33a8ac…`, `wav_sha256 7e836739…`, `repeat_byte_identical: true`; `CHECKS_TOTAL=1 CHECKS_FAILED=0`; deliberate-failure probe `INTENTIONAL_FAILURE_PROOF {"checks":5,"detected":5,…,"pass":true}` incl. `manifest tampering rejected: manifest content hash mismatch` |
| In-memory mutation detection | `python3 $V/mutation_test.py $V/export` (loads the export's `check_candidates.py`, feeds deep-copied mutated manifests via an overridden `load_manifest`; nothing on disk touched) | baseline in-memory copy: 0 failures; mutation 1 (one char of `technical.source_sha256["tools/music_lab/render_music.py"]`): detected — `assets[5].technical.source_sha256 disagrees with race-theme manifest`; mutation 2 (one char of `technical.manifest_content_sha256`): detected — `assets[5].technical.manifest_content_sha256 disagrees with race-theme manifest`; mutation 3 (re-added self-referential key `assets/audio/race_theme_manifest.json` to `technical.source_sha256`): detected — same source_sha256 mismatch. Output: `ALL MUTATIONS DETECTED: yes` |
| Python syntax | `python3 -m py_compile tools/asset_manifest_lab/check_candidates.py` | OK |

Item 2 confirmed: exact five-source match with no self-entry, content hash
matches nested value and two independent recomputations, checker/music lab/
probe pass, and both mutated `technical` fields are detected by the new
checker code.

## Recheck 3 — evidence docs (my F4; Seaglass findings 2 and 3)

All read in the export and cross-checked against executed results:

- `docs/evidence/engine-family-loops-20261203.md:25-27` now states: "The
  twelve loops and their manifest are registered as the production
  candidate `audio.engine_family_loops_candidate_01` in
  `assets/manifest.json`, with `release_inclusion: false` and pending
  review." Matches the registry (engine entry `release_inclusion: false`,
  `status: pending`; all 8 entries verified `false`/`pending`).
- `docs/evidence/asset-registry-candidates-20261203.md:44` now records
  `checked 8 entries, 34 unique output paths` (matches my checker run), and
  the new `## Follow-up review correction` section (lines 67-75) documents
  the `54e31e2` review finding, the corrected `technical` hashes
  (`3d33a8ac…`), the checker's recompute-and-reject behavior, and "two
  deliberate in-memory mutations were detected" — my mutation test
  reproduced exactly that (plus a self-entry case).
- `docs/evidence/original-race-theme-20261203.md:29-35` hash table now
  records the actual manifest byte hash
  `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` (matches
  `sha256sum`), the WAV `7e836739…`, and the five `tools/music_lab` source
  hashes (all match `sha256sum`); prose at lines 38-43 states
  `check_music.py` verifies all five source hashes and the content hash
  `3d33a8ac…`, and that the table's manifest row is the file's own byte
  hash because the renderer emits no self-referential `source_hashes`
  entry. Accurate.
- New `docs/evidence/replay-runner-nested-export-20261203.md` accurately
  describes the runner fix; its claims (9/9 cases, 38/38 checks, probe
  exit 3, relative and absolute `--stage-root`) match my reproduction in
  Recheck 1.

Item 3 confirmed.

## Recheck 4 — no new defect in the changed paths `54e31e2..cf550b5`

`git diff --name-status 54e31e2..cf550b5` (9 files):

```
M  assets/manifest.json                                  (music technical block only)
M  tools/asset_manifest_lab/check_candidates.py          (+25: check_music_candidate)
M  tools/race_replay_lab/run_validation.sh               (+11/-2: top-level, stage root, private archive, empty-stage guard)
M  docs/evidence/asset-registry-candidates-20261203.md   (8/34 line + correction section)
M  docs/evidence/engine-family-loops-20261203.md         (registration wording)
M  docs/evidence/original-race-theme-20261203.md         (byte hash + five-source wording)
A  docs/evidence/replay-runner-nested-export-20261203.md (runner-fix evidence)
A  review/implementation/followup-54e31e2-mistral-d20f741f.md   (evidence-only report)
A  review/implementation/followup-54e31e2-seaglass-5a389f5a.md  (evidence-only report)
```

Review of the exact diffs (full diff read; evidence-only review reports
checked for accuracy only, per scope — both accurately describe the
`54e31e2` state they reviewed):

- `run_validation.sh`: fail-closed ordering is sound (project check →
  lock-dir check → top-level/SHA → mkdir stage root → normalize → mktemp
  stage → private archive → extract → remove archive → empty-stage guard).
  `set -u` is set; `CDPATH=` is cleared for the `cd` normalizations;
  cleanup trap removes the stage unless `--keep-scratch`. No new defect.
- `check_candidates.py`: `check_music_candidate` compares
  `technical.source_sha256` to the nested `source_hashes` by exact dict
  equality, explicitly rejects a self-referential nested entry, and
  recomputes the content hash with the same canonicalization as
  `render_music.py:35-36`; all three failure paths were exercised by my
  in-memory mutations and fire with distinct messages. No new defect.
- `assets/manifest.json`: only the music `technical` block changed; every
  value verified against on-disk bytes and the nested manifest (Recheck 2);
  `--check-hashes` and the candidate checker pass. No new defect.
- Evidence docs: verified accurate against executed outputs (Recheck 3).
- `git diff --check 54e31e2..cf550b5` exits 2 solely on trailing whitespace
  inside the added evidence-only report
  `review/implementation/followup-54e31e2-seaglass-5a389f5a.md` (carried
  over verbatim from the `86babe2` review text; the same class of cosmetic
  issue as my original F3). Excluding the two evidence-only review reports,
  `git diff --check` exits 0. Per scope, evidence-only reports are ignored
  except for accuracy, so this is noted, not counted as a defect.

Item 4 confirmed: no new defect introduced in the changed paths.

## Findings, ranked

No important (correctness/build/data-loss) findings. Verdict for the scoped
recheck: **pass** — my F1 and F4 and Seaglass findings 1-4 are fixed and
verified by execution; nothing in `54e31e2..cf550b5` regressed.

Minor notes (not defects, no action required):

- N1 (cosmetic, ignored class): trailing whitespace in the added
  evidence-only report `followup-54e31e2-seaglass-5a389f5a.md` (see
  Recheck 4). Out of scope per the recheck instructions.
- N2 (process note): the shared checkout's HEAD moved `cf550b5` →
  `9d7940d` during this recheck, so the replay lab could not archive
  `cf550b5` from the shared top-level; I used the tree-identical scratch
  snapshot `verify/export-git` (tree `dd2eaaf…` == `cf550b5^{tree}`) and
  recorded `source_sha=ee227c99…` in the lab output. Content identity is
  proven at git-tree level, so the 9/9, 38-check, rc-3 result is a
  `cf550b5` result.
- N3 (carried-over open gates, unchanged by this range, out of scope):
  export packaging still does not enforce `release_inclusion=false` (my
  original F2); no listening/visual/native-Windows approval exists; all 8
  registry entries remain `release_inclusion: false`, `status: pending`.

## Capability limits of this recheck

- Scoped only: I did not rerun the engine-audio, game-flow, showcase, save,
  menu, car-visual, music-Godot (47-check) labs, the learning suites, the
  300-race matrix, export smoke, or hosted CI; those were verified at
  `54e31e2` in the original reports and are not re-claimed here beyond the
  music Python lab run in Recheck 2.
- No listening (audio never heard), no image inspection, no native Windows
  host, no target-platform launch; macOS ARM64, Python 3.15.2, pinned
  Godot `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot`).
- The shared working tree was not tested as source; all executable checks
  ran from the immutable export. `git archive HEAD` from the plain nested
  export currently stages shared HEAD `9d7940d`, not `cf550b5` — reviewers
  should pin the candidate explicitly (as I did via the scratch snapshot).

## Artifacts (all under ignored `work/agents/55de2e2f-f8b0-4080-9f95-e5ce2c212470/verify/`)

- `source-cf550b5.tar` — immutable `git archive cf550b5` stream, SHA-256
  `93f6e1d2f43f0714fd694597ce882873d9466fae823855a0e7895bd4a1acacca`.
- `export/` — extracted export (1881 files, blob-verified vs `cf550b5`).
- `export-git/` — scratch git snapshot, commit `ee227c99…`, tree
  `dd2eaaf9552ce47c8946cccbd1b320c76b477d97` == `cf550b5^{tree}`.
- `replay-runner.out`, `replay-rc.txt`, `replay-validator.log`,
  `replay-stage-rel/race-replay-lab.PpbaDF/` (kept scratch stage:
  `frozen_source_sha.txt`, validator/probe logs, no `source.tar`).
- `emptyrepo/`, `empty-stage.out` — empty-stage rejection test (rc 2).
- `mutation_test.py`, `mutation_test.out` — in-memory mutation detections.
- `export/work/verify-music-recheck*` — music lab private dir and logs.
- The only tracked-path file written is this report:
  `review/implementation/followup-54e31e2-mistral-recheck-55de2e2f.md`.
  Nothing was staged, committed, pulled or pushed; the original report
  `followup-54e31e2-mistral-d20f741f.md` is preserved unchanged.
