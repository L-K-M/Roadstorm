# Scoped recheck - seaglass alpha - followup 54e31e2 -> cf550b5

Reviewer: scoped recheck reviewer (this session); preserves original report, not a new full review.
Actual model / provider: not disclosed. Under confidentiality policy this session does not state which model it runs on or which company made or trained it, and no maker/company identity is asserted. Model identity is not independently verifiable from inside this sandbox; no missing metadata is invented. (Task header assigns reviewer route; not restated here.) No name is taken from data.
Date: 2026-12-03
Corrected candidate SHA: `cf550b5b18d261f0820179495a668621bfce77c2` (`cf550b5`)
Original candidate SHA: `54e31e269fed22f7c490eedf2c3c03fa390e2cfb` (`54e31e2`)
Original base SHA: `9b91df413332556f558e31564b31e1b3b0d060c5` (`9b91df4`)
Scope: scoped recheck ONLY of fixes from my original report `review/implementation/followup-54e31e2-seaglass-5a389f5a.md` (seaglass, original findings 1-4 + replay runner) and Mistral report `review/implementation/followup-54e31e2-mistral-d20f741f.md` (F1-F4). Not a new full review; no full learning/race matrices; no unrelated labs. Original report and Mistral report preserved unmodified (byte-identical to committed; `git diff` empty).
Engine: `/opt/homebrew/bin/godot`, `Godot Engine v4.7.2.stable.official.ed1daf0bf`, pinned `4.7.2.stable`. Python `3.15.2`. macOS arm64. `PYTHONDONTWRITEBYTECODE=1`. No product-source edit; no Git mutation; no stage/commit/pull/push; no agents spawned; no branches/worktrees/clones created. No Git history rewrite.

## Method / independent immutable expor

Created an independent immutable export of `cf550b5` (not reusing the shared checkout working tree; shared checkout has concurrent other-agent edits and has advanced past `cf550b5`; only committed `cf550b5` tree read from object store):

```sh
mkdir -p work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify
git archive cf550b5b18d261f0820179495a668621bfce77c2 | tar -x -C work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify/expor
```

- Path: `work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify/export` (nested inside ignored `work/`, itself nested under my `verify/`).
- 1881 files; equals `git ls-tree -r cf550b5` count (1881); byte-identical to a second `git archive cf550b5` extraction (`diff -r` IDENTICAL).
- Immutable: snapshot SHA-256 list (`.../verify/export.sha256`, 1881 entries) taken, then `chmod -R a-w`; after all checks re-snapshot equals snapshot (EXPORT UNCHANGED); no `__pycache__`/`.pyc`; no live `.godot` added inside export.
- All scratch (stage roots, locks, logs, nested writable copies, test dirs) confined to `work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify/`. Only file added to the real checkout is this report (not staged/committed).

## Exact diff review 54e31e2..cf550b5 (no new defect in changed paths)

`git diff --name-only 54e31e2..cf550b5` = 9 files, +513/-10. `git diff 54e31e2..cf550b5 --check` clean on all non-review paths (pre-existing trailing whitespace only inside the preserved original seaglass report `review/implementation/followup-54e31e2-seaglass-5a389f5a.md`, not modified, not a product path; `git diff --check` on 54e31e2..cf550b5 excluding the two preserved review reports is clean). Evidence-only review reports added by 1a70d9e/cf550b5 (my original + Mistral) ignored except accuracy; nothing else in those reports re-checked. No confirmed new implementation defect introduced in any changed path; scope of change is evidence/registry metadata + two shell/Python guardrails; no gameplay/save/race/asset-bytes change.

Changed non-review files, reviewed line-by-line:

1. `assets/manifest.json` (music `music.race_theme_candidate_01`, id at :636). Removed self-entry `technical.source_sha256["assets/audio/race_theme_manifest.json"]="0d5c9789..."`; `technical.source_sha256` (:696-701) now exactly five nested sources (no self-entry); `technical.manifest_content_sha256` `d81ede34...` -> `3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4` (:703). No other key touched. Still 8 assets; 34 outputs; `release_inclusion:false`/`status:pending`.
2. `tools/asset_manifest_lab/check_candidates.py`. Adds `MUSIC_ENTRY_ID="music.race_theme_candidate_01"` (:54), `MUSIC_MANIFEST_PATH="assets/audio/race_theme_manifest.json"` (:59), `check_music_candidate` (:182-201), dispatched at :244. Verifies `technical.source_sha256 == nested source_hashes`; no self-referential `MUSIC_MANIFEST_PATH in sources`; recomputes `manifest_content_sha256` independently as `sha256(json.dumps(manifest-without-self-hash, indent=2, sort_keys=True)+"\n")` == nested recorded == `technical.manifest_content_sha256`. Canonicalization matches `render_music.canonical`. Mutations detected (see Req 2). No regression to `check_engine_family` (unchanged). No new defect.
3. `tools/race_replay_lab/run_validation.sh`. `REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel) || exit 2` (:31); `SHA=$(git -C "$REPO_ROOT" rev-parse HEAD) || exit 2` (:32, was `git -C "$PROJECT"`); archive from `REPO_ROOT` (:42); `STAGE_ROOT=$(... cd "$STAGE_ROOT" && pwd -P)` after `mkdir -p` (:33-34); private `stage=mktemp -d "$STAGE_ROOT/race-replay-lab.XXXXXX"`; `ARCHIVE=$stage/source.tar`; `git archive --format=tar "$SHA" >"$ARCHIVE"` (:42); `tar -xf "$ARCHIVE" -C "$stage"` (:43); `rm -f "$ARCHIVE"` (:44); `[ -f "$stage/project.godot" ] || { echo "frozen source archive is empty or not a Roadstorm project: $SHA"; exit 2; }` (:45-48); then overlay `cp "$PROJECT/src/race/race_replay.gd"` + `cp -R "$SCRIPT_DIR"`, clear `.godot`, `frozen_source_sha.txt`, private `home/tmp/xdg-*`, `lockf`, pinned `4.7.2.stable.official.ed1daf0bf`, `--fixed-fps 60`, `CHECKS_FAILED=0`+`pass:true`, probe `failure_probe_rc==3`. Pre-existing `[ -f "$PROJECT/project.godot" ]`, lock-dir, timeout checks retained. `sh -n` OK. No new defect.
4. `docs/evidence/engine-family-loops-20261203.md`. Replaces "not registered...outside owned paths" with "registered as production candidate `audio.engine_family_loops_candidate_01`... `release_inclusion: false` and pending review" (:24-27). Matches `assets/manifest.json`. Req 3.
5. `docs/evidence/asset-registry-candidates-20261203.md`. Earlier result `checked 7 entries, 21 unique output paths` -> `checked 8 entries, 34 unique output paths` (:44); adds `## Follow-up review correction` (:67-75) documenting independent `54e31e2` review, stale music hashes, five-source match, `3d33a8ac...`, checker recompute/reject, two in-memory mutations detected, current 8/34. Req 3.
6. `docs/evidence/original-race-theme-20261203.md`. `assets/audio/race_theme_manifest.json` byte hash `0d5c9789...` -> `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` (:30); adds note table also records manifest own byte hash + renderer no self-referential `source_hashes` entry (:40-44); lists five source hashes; canonical content hash `3d33a8ac...` (:38-39); `check_music.py` verifies five sources + content + WAV. Req 3.
7. `docs/evidence/replay-runner-nested-export-20261203.md` (new). Records nested-export repair, top-level, private archive, relative-stage normalization, empty-stage refusal, `sh -n`, `git diff --check`, 9/9 + 38 + rc3, source SHA note. Reviewed for accuracy against my independent run (see Req 1, incl. caveat on observed `source_sha`).

## Requirement 1 - replay runner nested export + relative stage root (commands / outcomes)

Source SHA (corrected): `cf550b5b18d261f0820179495a668621bfce77c2`. Confirm runner properties read at `tools/race_replay_lab/run_validation.sh:31-48` + executed:

(a) Resolves Git top-level. `git -C <nested-export> rev-parse --show-toplevel` -> `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm` (not nested dir); runner uses that root for `rev-parse HEAD` + `archive` (:31-32,42). Executed `--project .` from nested read-only export `.../verify/export`. `git rev-parse --show-toplevel` confirmed. `sh -n` OK.
(b) Normalizes relative stage roots. Passed `--stage-root ../replay-stage` (relative). Runner `mkdir -p "$STAGE_ROOT"` then `cd && pwd -P` (:33-34); scratch created at absolute `/Volumes/.../verify/replay-stage/race-replay-lab.zBLq1i`; printed `scratch=...` absolute. (Original candidate would `tar -x` from nested producing empty stage; corrected archives from top-level.)
(c) Writes/extracts private archive. `ARCHIVE=$stage/source.tar`; `git -C "$REPO_ROOT" archive --format=tar "$SHA" >"$ARCHIVE"`; `tar -xf "$ARCHIVE" -C "$stage"`; `rm -f "$ARCHIVE"`; private `mktemp -d` (dir `drwx------`/0700); after run no `source.tar` remains; private `home/tmp/xdg-*`; `lockf`.
(d) Rejects empty stages. `[ -f "$stage/project.godot" ] || exit 2`. Executable proof: shadow `git` shim in my verify dir (no git mutation, no scratch repo/clone) emitting a valid-looking `rev-parse --show-toplevel`/`HEAD` but empty `archive`, with untracked working-tree `project.godot`; `[ -f "$PROJECT/project.godot" ]` satisfied; runner prints `frozen source archive is empty or not a Roadstorm project: 0000...`, `rc=2`, no Godot invoked. (On this bsdtar host `tar -x` on empty stream returns 0; on GNU tar `tar ... || exit 2`.)

Replay execution (nested ignored read-only export + relative stage root):

```sh
cd work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify/expor
PYTHONDONTWRITEBYTECODE=1 sh tools/race_replay_lab/run_validation.sh
  --project . --godot /opt/homebrew/bin/godo
  --lock "$VERIFY/replay.locks/godot-test.lock"
  --stage-root ../replay-stage --timeout 180 --keep-scratch
  --log "$VERIFY/replay-validator.log"
```

Outcome `race_replay_lab_status=0`, `CHECKS_TOTAL=38 CHECKS_FAILED=0`, `RACE_REPLAY_LAB_SUMMARY {"cases":9,"cases_passed":9,"checks":38,"checks_failed":0,"pass":true,...}` = 9/9 cases + 38 checks; `failure_probe_rc=3 (expected 3)`. Cases: committed_inputs(1), capture_contract(8), deterministic_serialization(4), restore_equality(4), corrupted_hash_refusal(3), schema_refusal(2), override_refusals(5), size_and_duration_limits(3), identity_refusal_atomicity(5). Limits max_serialized_bytes=1048576 max_override_ticks=4096 max_commands_per_tick=64 max_duration_ticks=36000. No `SCRIPT ERROR|Parse Error|Failed to load script|ERROR|FATAL`. No `ERROR`-level engine diagnostic.
- Replay target verified `staged src/race/race_replay.gd == my verify/export == git cf550b5:src/race/race_replay.gd`, and staged `tools/race_replay_lab == my verify/export` (`diff -r`). `committed_inputs` passes.
- Source-SHA caveat (NOT a defect in changed paths; recorded honestly): runner records `source_sha=$(git -C "$REPO_ROOT" rev-parse HEAD)`. Because the shared checkout is concurrently advanced by other agents, `git -C ... rev-parse HEAD` = `9d7940d7495957e6093e7199e6da66c17ac2d1fd` at run time, NOT `cf550b5`. Observed `source_sha=9d7940d7...`, `frozen_source_sha.txt=9d7940d7...`. Corrected-candidate content is independently proven by my read-only `cf550b5` export + overlay above. Requirement confirms top-level resolution, not pinning corrected SHA. (Mistral original observed similar moving-HEAD caveat at 54e31e2 range.)
- `frozen_source_sha.txt`, `frozen_source_sha` recorded; private scratch retained via `--keep-scratch`. No Git mutation; staged copy removed/cleaned per trap unless `--keep-scratch`.

## Requirement 2 - music technical hashes + candidate checker + music checks/probe (commands / outcomes)

Independent recomputation (my own code, not repo function), source SHA `cf550b5`:

- `assets/manifest.json` `assets[]` count = 8. `music.race_theme_candidate_01.technical.source_sha256` = exactly nested `assets/audio/race_theme_manifest.json` `source_hashes`; count 5; EXACT MATCH; no self-entry `assets/audio/race_theme_manifest.json`.
- Nested `source_hashes` (five; match on-disk SHA-256): `tools/music_lab/race_theme_score.json`=`da43f5a4984f510342748e5418f3d563213469ac4693323a0ee1cc5ffa1ce0ff`; `tools/music_lab/render_music.py`=`8ae30d3ebb6ed0b11d878e40780ce77c2535ff68bcbf943ce085bf09ad5abdde`; `tools/music_lab/check_music.py`=`05280e60ff8a4edc1d4877345105ae26e5c54ed01de21928b043e52e57a8e2be`; `tools/music_lab/run_validation.sh`=`707a81986087ea12e89af02e6a2ac8d4f1f5974ed6ce7e16e533c7f295e816ab`; `tools/music_lab/README.md`=`f206583943d61deaf7dac3de1604a8ece0886c5977d14eca6ce957ed48ed66c8`.
- `manifest_content_sha256` = `3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4`. Nested value == registry `technical.manifest_content_sha256` == independent recomputation `sha256((json.dumps(manifest_without_self_hash, indent=2, sort_keys=True)+"\n").encode())`.
- Nested manifest file byte hash (actual `sha256sum`, 3404 bytes) = `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` (separate from `manifest_content_sha256`; not a `source_hashes` entry).
- WAV `assets/audio/race_theme_candidate.wav` sha256 `7e8367391e0a8c7f119c0a5789f381d0688e3fa1eddc9534e7e57bbc2925d841`, 11,520,064 bytes; unchanged.

Candidate checker (read-only immutable export; `PYTHONDONTWRITEBYTECODE=1`):

- `python3 tools/asset_manifest_lab/check_candidates.py --root .` -> `checked 8 entries, 34 unique output paths`; engine `4 families, 12 WAVs, 1 manifest, 1/1 technical checks, 9/9 deliberate-failure probes`; `candidate registry checks: PASS`, rc=0 (now also runs `check_music_candidate` silently).
- `sh tools/asset_manifest_lab/run_checks.sh` -> check_candidates + `python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes` -> `asset manifest validation: PASS (0 error(s), 0 warning(s))`, rc=0.
- `python3 tools/asset_manifest/validate_manifest.py --root . <export>/assets/manifest.json --check-hashes` -> `PASS (0 error(s), 0 warning(s))`, rc=0. (Technical group remains "recorded, not contract-verified" by full validator; the focused checker now verifies music technical; original limitation retained.)

Music checks / probe (read-only immutable export for Python; writable nested `cf550b5` copy `.../verify/runs/music-export` for Godot lab scratch, product source unmodified):

- `python3 tools/music_lab/check_music.py --case all` -> `CHECKS_TOTAL=1 CHECKS_FAILED=0`, `status=pass`, `failures=[]`, bits_per_sample=16, stereo 48k, 60s/2880000 frames, peak -1.500263, RMS -18.189532, `wav_sha256 7e836739...`, rc=0.
- `python3 tools/music_lab/check_music.py --case intentional_failure` -> `INTENTIONAL_FAILURE_PROOF checks=5 detected=5 pass=true` (invalid duration; boundary step; boundary derivative; peak; manifest tampering rejected via `manifest content hash mismatch`); `CHECKS_TOTAL=5 CHECKS_FAILED=0`, rc=0.
- `sh tools/music_lab/run_validation.sh --private-dir work/music-private --log work/music-lab.log ...` -> render + repeat byte-identical + `CHECKS_TOTAL=1 CHECKS_FAILED=0` + 5/5 probe + `[music-lab] PASS`, rc=0.
- `sh tools/music_lab/run_godot_validation.sh --project . --godot /opt/homebrew/bin/godot ...` -> pinned 4.7.2; `CHECKS_TOTAL=47 CHECKS_FAILED=0` (imported_stream 17 + decoded_pcm 5 + loop_configuration 14 + dummy_playback 11); probe `pass:false` nonzero expected; `[music-godot] PASS`; known `ObjectDB leaked at exit` warning (documented; not ERROR); Dummy driver only (not audible); source/imported PCM `5e1fa810...`; source WAV `7e836739...`; loop 0..2880000. rc=0.
- No external samples/soundfonts/downloads; no listening.

In-memory mutation test (Req 2; NOT written to disk; uses `Checker.check_music_candidate` directly on deep-copied entry; nested manifest read unmodified from disk):

- Baseline (unmodified `music.race_theme_candidate_01`): no new failures.
- Mutation A: `technical.source_sha256` - flip one hex char in one of the five recorded source hashes in memory -> DETECTED `music.race_theme_candidate_01.technical.source_sha256 disagrees with race-theme manifest`.
- Mutation B: `technical.manifest_content_sha256` - flip one hex char in memory -> DETECTED `music.race_theme_candidate_01.technical.manifest_content_sha256 disagrees with race-theme manifest`.
- Extra: inject self-entry `technical.source_sha256["assets/audio/race_theme_manifest.json"]="0000..."` in memory -> DETECTED.
- `MUTATION_TEST_PASS: true`. (Matches corrected `check_candidates.py:190-201`.) Note: `check_music.py` intentional_failure separately mutates a COPY nested manifest `outputs[0].sha256="0"*64` in a temp dir and requires `manifest content hash mismatch`. Two technical fields requirement satisfied. No on-disk mutation; immutable export unchanged.

## Requirement 3 - evidence accuracy (source SHA `cf550b5`)

1. `docs/evidence/engine-family-loops-20261203.md`. States twelve loops + manifest registered as production candidate `audio.engine_family_loops_candidate_01` in `assets/manifest.json`, `release_inclusion: false`, pending review (:24-27). No stale "not registered/outside owned paths". Independently confirmed in `assets/manifest.json` (id :engine entry; `review.release_inclusion=false`, `status=pending`; 12 WAVs + manifest outputs; all 8 entries `release_inclusion=false`).
2. `docs/evidence/asset-registry-candidates-20261203.md`. `checked 8 entries, 34 unique output paths` + `candidate registry checks: PASS` (:44-47); `## Follow-up review correction` (:67-75) documents independent `54e31e2` review, stale music hashes, five-source match, `3d33a8ac...`, checker recompute/reject, two in-memory mutations detected, current 8/34. Independently re-ran `run_checks.sh`: 8/34 PASS + validator PASS.
3. `docs/evidence/original-race-theme-20261203.md`. `assets/audio/race_theme_manifest.json` actual byte hash `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` (:30; independently recomputed `sha256sum`, 3404 bytes); exactly five source hashes (:31-35 + :40-44); canonical `manifest_content_sha256` `3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4` (:38-39); no self-referential `source_hashes`; `check_music.py` verifies five sources + content + WAV. WAV `7e836739...`. No invented provider/model.

## Requirement 4 - no new defect in changed paths

Reviewed exact `git diff 54e31e2..cf550b5` for the 7 non-review changed paths + new evidence; preserved my original + Mistral reports unmodified; evidence-only review reports ignored except accuracy. Executable re-verification on my immutable `cf550b5` export: `sh -n`, `git diff --check`, `python3 -m`-equivalent reads, replay 9/9+38+rc3, candidate checker + validator PASS, music python + Godot checks + probes PASS, in-memory mutation detection. No confirmed new defect in changed paths; no regression to engine-family checks, validator, replay semantics, or preserved reports.

### Ranked findings (none blocking; no NEW defect in changed paths; scoped recheck)

1. [MINOR accuracy, PRE-EXISTING, not introduced by 7708a53/4cbd6dd] `docs/evidence/original-race-theme-20261203.md` trailing note `No assets/manifest.json edit was made because that file was outside owned paths. Runtime asset registration, notices and release inclusion remain for the coordinator after review.` (:236-238) is stale at `cf550b5`: `assets/manifest.json` was edited by 4cbd6dd and `music.race_theme_candidate_01` is registered (:636) with corrected `technical` (:696-703); sibling `No independent checkpoint review was performed by this worker.` (:239) predates independent reviews. Requirement-3-specific checks (hash + five sources) pass; not a changed line in this recheck; preserve as-is unless coordinator edits. Not a new defect.
2. [MINOR accuracy, PRE-EXISTING, scope-confirm] Requirement-1 recheck confirms top-level + nested + relative-stage + private-archive + empty-stage + 9/9 + 38 + rc3, but observed `source_sha`/`frozen_source_sha.txt` = shared-checkout HEAD at run time (`9d7940d7...`, concurrently advanced by other agents), not `cf550b5`, and staged base = that HEAD with my `cf550b5` nested-export overlay. Corrected-candidate identity independently proven via read-only `cf550b5` export + `diff`. Not a changed-path defect; corrected runner by design uses `git -C "$REPO_ROOT" rev-parse HEAD`, no SHA-pin option. Corrected `replay-runner-nested-export` evidence says source SHA = repository HEAD; accurate.
3. [MINOR accuracy, PRE-EXISTING, not in changed paths] Full `git diff 54e31e2..cf550b5 --check` (no exclusions) flags pre-existing trailing whitespace inside preserved `review/implementation/followup-54e31e2-seaglass-5a389f5a.md`; clean excluding preserved review reports; not modified per instruction; not product. (My original report noted analogous historical trailing whitespace; not a new defect.)
4. [MINOR accuracy, carried over / not new] Replay lab still requires a Git working tree (`REPO_ROOT=git -C "$PROJECT" rev-parse --show-toplevel || exit 2`); my original finding 4 noted plain non-git `git-archive` export cannot run; corrected runner fixes NESTED ignored exports inside a repo + empty-stage, but NOT a standalone no-git directory. Requirement-1 scope is nested ignored inside repo + top-level; satisfied. Original finding 4 [OPT] suggestion `top-level + empty guard + project.godot` implemented. Not a new defect; still a documented scope limit. (Corrected `replay-runner-nested-export` doc + `docs/evidence/race-replay-20261203` accurate.)
5. [INFO/limit, unchanged] `release_inclusion=false`, `review.status=pending`, `reviewer=unknown`, `approval_revision=null`, `OI-01/OI-02/OI-03`, no listening, no visual inspection, no native Windows, no packaging exclusion, no notices, no release-rights clearance. Not new; not part of this scoped recheck (original findings 9-12 / Mistral F2 retained).

## Verdic

**PASS.** Scoped recheck confirms every listed fix in `54e31e2..cf550b5`: (1) replay runner resolves Git top-level, normalizes relative stage roots (`mkdir -p`+`pwd -P`), writes/extracts a private archive then removes it, rejects empty stages (rc=2), and from my nested read-only `cf550b5` export with relative `--stage-root` yields 9/9 cases + 38 checks + probe rc 3; (2) `music.race_theme_candidate_01.technical.source_sha256` == nested manifest's exactly five source hashes with no self-entry; `manifest_content_sha256` == nested `3d33a8ac...` == independent recomputation; candidate checker + `run_checks.sh` + full validator + music `check_music --case all` + 5/5 probe + python music lab + Godot music 47/47 + probe pass; two in-memory mutations of `technical.source_sha256` and `technical.manifest_content_sha256` are detected; (3) `engine-family-loops` evidence = registered candidate + `release_inclusion:false`; `asset-registry` = 8 entries/34 paths + documented follow-up correction; `original-race-theme` = actual manifest byte hash `6a956c4c...` + five source hashes; (4) exact diff reviewed; no new defect in changed paths; preserved original + Mistral reports unmodified; only minor pre-existing accuracy notes listed. Not a claim of full CI, M4B/M5/M9, listening, visual, native-Windows, or release clearance. Scoped recheck; not "not verified" because applicable focused checks were independently executed and passed.

## Artifacts (all confined to ignored `work/agents/bb6c74a9-f13c-461d-be63-804bd4d92903/verify/`; only this report added to tracked tree, not staged/committed)

- Independent immutable export: `.../verify/export` (read-only, 1881 files, `cf550b5`); snapshot `.../verify/export.sha256`; unchanged verification.
- Replay: `.../verify/replay-stage` (relative `../replay-stage`, created + `pwd -P`); kept scratch `.../verify/replay-stage/race-replay-lab.zBLq1i`; `.../verify/replay.locks/`; `.../verify/replay-validator.log`; staged `frozen_source_sha.txt`.
- Empty-stage test: `.../verify/empty-stage-test/{bin,project,stage,locks,out.log}`; fake-`git` shim; no repo/clone created.
- Music: `.../verify/runs/music-export` (writable nested `cf550b5`); `music-private`, `music-godot-private`, `work/music-lab.log`, `work/music-godot.log`.
- In-memory mutation harness output (captured in transcript); no file mutation.
- Read-only checks; `PYTHONDONTWRITEBYTECODE=1`; no `__pycache__`. No Godot cache inside export.
- Preserved originals read-only verified: `review/implementation/followup-54e31e2-seaglass-5a389f5a.md`, `review/implementation/followup-54e31e2-mistral-d20f741f.md`.

## Capability limits

- No listening / no audible approval; numerical PCM/decoder/loop/seam/loudness-ish + Godot Dummy/uncompressed-PCM + Compatibility-render import only; no timbre/mix/runtime/four-player/compressed-default-decoder/true-peak/LUFS proof.
- No visual inspection; text-only model; mechanical render/layout/hash only; `release_inclusion=false`; no visual approval.
- No native Windows; macOS arm64 host; native WindowsNativeGuardTestCase not run; no hosted CI; no export packaging in this scoped recheck.
- Pinned Godot `4.7.2.stable.official.ed1daf0bf` only; no cross-host/cross-engine bit-determinism claim; no Jolt contact/mid-race replay; replay route-local kinematic; no M4/M4.5/M4B acceptance.
- Fixed 60 Hz; no learning/PPO/300-race/full matrices; scoped recheck only.
- No independent verification of model identity; model/provider withheld per confidentiality; no maker/company asserted.
- Shared checkout concurrently advanced (`cf550b5` -> `9d7940d7...` + other agents' uncommitted edits); not tested; not read as candidate; not modified; my `git archive cf550b5` + `git diff/show` read committed object store at fixed SHA; replay `source_sha` observation recorded honestly.
- No Git mutation; no product-source change; no agents spawned; no clones/branches/worktrees; original reports preserved.
