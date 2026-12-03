# Follow-up review: candidate `54e31e2` (Mistral Large 4)

- Reviewer model/provider: Mistral Large 4 through Mistral Vibe
  (`VIBE_ACTIVE_MODEL=mistral-large-4`, "Mistral Large 4"); job/session suffix
  `d20f741f-3292-44ec-94d2-a21884783de4`.
- Date: 2026-12-03 (UTC).
- Candidate: `54e31e269fed22f7c490eedf2c3c03fa390e2cfb` ("Add the starter car
  showcase scene"); tree `1afea4e8a68ca4a3a146e757c8dc5cd07c58b69b`.
- Base: `9b91df4` (the reviewed M5 checkpoint). The diff contains 3 commits:
  `86babe2` (M5 checkpoint record + follow-up fixes), `285ddc1` (race replay),
  `54e31e2` (showcase). 67 files changed.
- Archive: `git archive 54e31e269fed22f7c490eedf2c3c03fa390e2cfb | tar -x -C
  work/agents/d20f741f-3292-44ec-94d2-a21884783de4/verify/export`; tar stream
  SHA-256 `9921d182e528b453a8b30ef6035f183d9538ff3dd312d10e6ccac2445d5dbcf1`.
  All executable checks below ran against this immutable export, never against
  the changing shared checkout (whose HEAD had already moved to `7708a53b`
  during this review and whose working tree carries other agents' uncommitted
  UI-flow files; the export correctly excludes those).
- Verdict: **changes required** (one confirmed registry/evidence metadata
  defect, F1 below; small, surgical fix). Every executable check I ran passes
  and no runtime, test, determinism or release-exclusion defect was found.

## Capability limits

- No listening: the twelve engine loops and the race theme were never heard;
  timbre, rasp, smoothness and seam audibility remain unverified.
- I inspected the showcase proof PNG as a static image only (three distinct
  flat-shaded cars, non-overlapping telemetry labels); this is not in-race
  visual, performance, accessibility or hardware approval.
- No physical controller, display, gamepad or target-platform launch test.
- No hosted GitHub CI observation; the Windows-native guard tests
  (14) cannot run on this macOS host and `run_windows_manifest_ci.py` exits 1
  off-Windows by design, so hosted Windows acceptance remains unverified.
- Did not rerun learning training, the 300-race matrix, export smoke packaging
  or package-content inventory.
- Single host (macOS ARM64), Python 3.15.2, Godot
  `4.7.2.stable.official.ed1daf0bf` (Homebrew `/opt/homebrew/bin/godot` and the
  coordinator `Godot.app` both report this exact string; the game-flow lab also
  verified engine hash `ed1daf0bf001b61586d9930840f2f1394092c079`).
- The race-replay runner requires `git -C <project>` (it self-stages via
  `git archive HEAD`), so for that one lab I used
  `verify/export-git`, a scratch git repo I initialized under my own ignored
  verify directory containing a byte-identical copy of the export (whole-tree
  content hash `cd736d8e8aa877cc76de39cd99342a3e05361f328916491b8c324415700e5959`
  for both `export` and `export-git`, compared excluding `work/`/`.git`). Its
  staged `source_sha` was therefore my scratch commit `011786b`, not
  `54e31e2`; content equality was proven by the tree hash above. Note for future
  reviewers: pointing `--project` at a non-git export inside the shared repo
  makes the runner silently archive the shared repo's moving HEAD (my first
  attempt staged `7708a53b` and failed); always use an isolated snapshot.

## What was reviewed and executed (all from the export)

Files inspected: `src/presentation/game_flow.gd`, `src/race/race_replay.gd`,
`src/presentation/car_showcase.gd`, `scenes/car_showcase.tscn`,
`src/save/profile_store.gd`, `assets/manifest.json`,
`assets/audio/engines/engine_family_manifest.json`,
`assets/audio/race_theme_manifest.json`, `assets/cars/starter/manifest.json`,
all twelve `assets/audio/engines/*.wav`, `.gitattributes`,
`.github/workflows/manifest-windows.yml`, `tools/engine_audio_lab/**`,
`tools/game_flow_lab/**`, `tools/race_replay_lab/**`, `tools/car_showcase_lab/**`,
`tools/save_lab/**`, `tools/menu_save_lab/**`, `tools/music_lab/**`,
`tools/asset_manifest/**` (validator + tests), `tools/asset_manifest_lab/**`,
`tools/car_visual_lab/generate.py`, and evidence docs
`engine-family-loops-20261203.md`, `game-flow-state-20261203.md`,
`race-replay-20261203.md`, `car-showcase-20261203.md`,
`asset-registry-candidates-20261203.md`, `menu-profile-save-20261203.md`,
`original-race-theme-20261203.md`, `profile-save-roundtrip-20261202.md`,
`starter-car-visuals-20261202.md`, `m5-checkpoint-9b91df4-decision-20261203.md`,
plus the PLAN.md M5/M5.3 and docs contracts.

Commands and outcomes (working directory = the export unless noted):

| Check | Command | Result |
| --- | --- | --- |
| Engine audio lab | `tools/engine_audio_lab/run_validation.sh --private-dir work/verify-engine-audio --log work/verify-engine-audio.log --timeout 120 --overall-timeout 300` | exit 0, `[engine-audio-lab] PASS`, `CHECKS_TOTAL=1 CHECKS_FAILED=0`, `INTENTIONAL_FAILURE_PROOF {"checks":9,"detected":9,"pass":true}`, `repeat_byte_identical: true` |
| Engine determinism (mine) | `python3 tools/engine_audio_lab/render_engine_loops.py --output-dir /tmp/rs-rerender`, then `sha256sum` compare vs committed | all 12 WAVs byte-identical to committed files |
| WAV metadata (mine) | Python `wave` decode of all 12 loops | each 48000 Hz, mono, sampwidth 2 (16-bit), 96000 frames (2.0 s), peak -1.50 dBFS; matches evidence table |
| Evidence hashes (mine) | `sha256sum` on the 17 files tabulated in `engine-family-loops-20261203.md` | all match, incl. family manifest `293c3665…` and content hash `e070a9f6…` |
| Game-flow lab | `tools/game_flow_lab/run_validation.sh --project <export> --timeout 120 --lock … --log …` (pinned Godot) | exit 0, engine `4.7.2.stable.official.ed1daf0bf`, 13 cases, `CHECKS_TOTAL=487 CHECKS_FAILED=0`, summary `pass:true`; failure probe rc=1 with `pass:false` |
| Race replay lab | `tools/race_replay_lab/run_validation.sh --timeout 180 --project <export-git> --godot /opt/homebrew/bin/godot --stage-root <canonical abs path> … --keep-scratch` | exit 0, `CHECKS_TOTAL=38 CHECKS_FAILED=0`, 9/9 cases (`pass:true`), `failure_probe_rc=3`, validator log has 0 ERROR/Parse lines |
| Showcase lab + render proof | `tools/car_showcase_lab/run_validation.sh --godot /opt/homebrew/bin/godot --project <export> --work-root work/verify-showcase --timeout 180 --keep-scratch` (real Cocoa display via WindowServer, GL Compatibility) | exit 0, `CAR_SHOWCASE_LAB_PASS`, `CHECKS_TOTAL=104 CHECKS_FAILED=0`, probe exit 3, `proof.png` 1600x900, 179510 bytes, SHA-256 `161b6f2f708d9182c7120bdd76797f4fcf6f73043f66744204ded99519fdce0e` — byte-identical to the hash recorded in `car-showcase-20261203.md`; layout 0 intersections, 13 px min gap |
| Save lab | `tools/save_lab/run_validation.sh --project <export> --godot /opt/homebrew/bin/godot --timeout 120 …` | exit 0, 8 cases, `checks:108, checks_failed:0, pass:true` incl. new `bounded_reads` case; deliberate failure rc=1 |
| Menu save lab | `tools/menu_save_lab/run_validation.sh …` | exit 0, `MENU_PROFILE_SUMMARY {"checks":34,"checks_failed":0,"pass":true}` |
| Canonical profile fixture (mine) | recompute sorted-key compact JSON + newline | 222 bytes, SHA-256 `346dcb224e46b01faa93683b81f5608672a0dd8354db9592fefab70556bd7048` — matches updated evidence |
| Music lab (Python) | `tools/music_lab/run_validation.sh` | exit 0, `[music-lab] PASS`, repeat render byte-identical, `wav_sha256 7e836739…`, `CHECKS_TOTAL=1 CHECKS_FAILED=0`, 5/5 deliberate failures incl. manifest-tamper detection |
| Music Godot import lab | `tools/music_lab/run_godot_validation.sh --godot /opt/homebrew/bin/godot --private-dir work/verify-music-godot …` | exit 0, `CHECKS_TOTAL=47 CHECKS_FAILED=0`, failure proof `pass:false`, `[music-godot] PASS` |
| Manifest validator | `python3 tools/asset_manifest/validate_manifest.py --check-hashes assets/manifest.json` | exit 0, PASS (0 errors, 0 warnings) |
| Manifest test suite | `sh tools/asset_manifest/run_tests.sh` | `Ran 212 tests … OK (skipped=14)` (14 Windows-native skips, as documented) |
| Candidate checker | `python3 tools/asset_manifest_lab/check_candidates.py --root .` | exit 0, "checked 8 entries, 34 unique output paths … PASS" |
| Windows CI runner off-Windows | `python3 tools/asset_manifest/tests/run_windows_manifest_ci.py` | exit 1 by design: "Windows acceptance NOT established" (14 native tests skipped off-Windows); shipped-registry `--check-hashes` exit 0 inside it |
| Registry output hashes (mine) | sha256 of every `hashes` path of all 8 entries | all 34 match on disk |
| Release exclusion (mine) | parse `assets/manifest.json` | all 8 entries `review.release_inclusion: false`, `review.status: pending` |
| LF attributes | `git check-attr text eol -- …` on json/obj/mtl/styles.json paths | `text: set`, `eol: lf` for all covered paths |
| LF blob bytes (mine) | scan all 43 registry-hashed text blobs of `54e31e2` for `\r` | none; all LF-only |
| Shell syntax | `sh -n` on all six changed lab runners | all OK |
| Whitespace | `git diff --check 9b91df4..54e31e2` | 48 trailing-whitespace lines, all in `review/implementation/m5-checkpoint-9b91df4-seaglass-8e797bee.md` (see F3) |

## Findings, ranked

### F1. Medium, evidence/registry accuracy defect: stale music `technical` hashes in `assets/manifest.json` and the evidence doc

In the candidate, the music entry's `technical` block records hashes that do
not match the committed artifacts:

- `assets/manifest.json:697`:
  `technical.source_sha256["assets/audio/race_theme_manifest.json"] =
  "0d5c978909cc16e32b8993de5b45efd5bfe803433242755a7c71838e9a751eca"`, but
  `sha256sum assets/audio/race_theme_manifest.json` is
  `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810`
  (verified both in the export and via `git cat-file blob 54e31e2:…`).
- `assets/manifest.json:704`: `technical.manifest_content_sha256 =
  "d81ede34f5588229830b06174629b4a153dbaa718da8d3e298d49dfd36e11633"`, but
  the nested manifest's own self-hash at
  `assets/audio/race_theme_manifest.json:21` is
  `3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4`
  (self-consistent; the music lab's tamper check verifies it).
- `docs/evidence/original-race-theme-20261203.md:30` (candidate version)
  repeats the stale `0d5c9789…` in its hash table.

Why it passes silently: the full validator treats `technical` as
recorded-not-verified, `--check-hashes` only verifies the `hashes` output group
(whose WAV hash `7e836739…` is correct), and
`tools/asset_manifest_lab/check_candidates.py` cross-checks
`technical.manifest_content_sha256` only for the engine entry
(`check_candidates.py:177-178`), not the music entry. The engine entry's values
are correct (its `manifest_content_sha256 e070a9f6…` matches the family
manifest self-hash, and all five engine `source_sha256` values match on disk).

This contradicts the M5 decision record
(`m5-checkpoint-9b91df4-decision-20261203.md`: "the nested manifest and
registry hashes are refreshed") for these two fields: the nested manifest was
regenerated for the `bits_per_sample` fix (correctly, and now at 16 in both
`technical` and `technical_results` — I confirmed the actual WAV is 16-bit),
but the registry's recorded hash of that manifest and the recorded content hash
are from a stale intermediate state.

Impact: no effect on release exclusion, output hashes, or any executable gate;
it is a provenance-record inaccuracy in a committed registry and a repeated
wrong hash in evidence. Fix: set `assets/manifest.json:697` to
`6a956c4c…`, `:704` to `3d33a8ac…`, correct
`docs/evidence/original-race-theme-20261203.md:30`, and extend
`check_candidates.py` to verify every entry's `technical.source_sha256` and
`manifest_content_sha256` the way it already does for the engine entry.

### F2. Low, carried-over open release gate (not new in this range): `release_inclusion` still not enforced by export

All 8 entries correctly carry `review.release_inclusion: false` (verified),
but `export_presets.cfg` is unchanged in this range and still ships `assets/`
with `export_filter="all_resources"`; no export path reads the flag. Same open
M9 gate as M5 review F1 — keep open, not a defect of this candidate.

### F3. Minor, cosmetic: trailing whitespace in a committed review doc

`git diff --check 9b91df4..54e31e2` flags 48 trailing-whitespace lines, all in
`review/implementation/m5-checkpoint-9b91df4-seaglass-8e797bee.md` (added by
`86babe2`). Not product source; optional cleanup.

### F4. Minor, stale wording (optional): engine-loops evidence says "not registered"

`docs/evidence/engine-family-loops-20261203.md` states the engine WAVs "are
not registered in `assets/manifest.json`; that file was outside this task's
owned paths." True for that task, but within this candidate range `d58c7a8`
registered them as `audio.engine_family_loops_candidate_01`, and
`asset-registry-candidates-20261203.md` records that update. A one-line
pointer in the engine doc would prevent misreading.

### Optional improvements (not defects)

- Cross-check all entries' `technical` hashes in `check_candidates.py` (see F1).
- Hosted `manifest-windows` run on a real Windows host remains the only way to
  close the 14 native guarded-open tests.

## Verified as accurate (no finding)

- Twelve engine loops: deterministic (my independent re-render is
  byte-identical), 48 kHz/mono/16-bit/96000-frame metadata confirmed by
  independent decode, 9/9 deliberate-failure controls detected, evidence
  hashes all match, registry entry covers exactly 12 WAVs + manifest with
  matching hashes.
- GameFlow: 13 cases/487 checks/0 failed reproduced exactly; atomic refusals,
  result immutability, rematch identity, cancellation/abandonment outcomes all
  covered; failure probe behaves.
- Race replay: 9 cases/38 checks/0 failed; capture contract, deterministic
  serialization, restore equality, corrupted-hash/schema/override/size/duration
  refusals, identity/atomicity; sealed-but-wrong final digest rejected; probe
  rc=3.
- Showcase: 104 checks/0 failed; graphical render proof reproduced
  byte-identically (same SHA-256 as evidence); I visually inspected the PNG —
  three distinct cars on stands, cyan bounds, four non-overlapping telemetry
  labels; validator bounds match the evidence table (label uses
  `box.position.round()` for display only, exact floats are checked).
- Profile/save: 108-check save lab and 34-check menu lab pass; canonical
  sorted-key serialization hash independently reproduced; `file_too_large`
  bounded read present and tested; no fsync/durability overclaim (comment
  fixed).
- Music metadata fix: `bits_per_sample` now 16 in both manifest fields, actual
  WAV is 16-bit, renderer asserts 16 and rejects mismatch, WAV hash unchanged;
  stale limitation wording replaced with the accurate Godot-lab statement
  (47/47 reproduced by me).
- Windows portability controls: `.gitattributes` `eol=lf` resolves on all
  covered paths; all 43 registry-hashed text blobs are LF-only in the
  candidate; workflow runs on `windows-latest`; suite 212 tests OK with the 14
  expected native skips off-Windows.
- Registry: 8 entries, 34 output paths, all hashes match on disk, all
  `release_inclusion: false`, engine entry's technical cross-checks pass.
- docs/STATUS.md addition is accurate against my runs (8 entries/34 paths,
  487 flow checks, etc.).

## Artifacts

- Immutable export: `work/agents/d20f741f-3292-44ec-94d2-a21884783de4/verify/export`
  (tar SHA-256 `9921d182…`).
- Scratch git snapshot for the replay runner: `verify/export-git` (content
  hash-identical to the export).
- Lab logs/outputs: `verify/export/work/verify-*`,
  `verify/verify-replay5/` (incl. `runner.out`, staged validator log),
  `verify/export/work/verify-showcase/run.JzwFMU/` (result.json, proof.png,
  proof-layout.json), `/tmp/rs-rerender` (independent re-render).
- No tracked product source was edited, staged, committed, pulled or pushed; no
  branches, worktrees, clones of the shared repo, chats or agents were
  created. This report is the only file I added to the checkout.
