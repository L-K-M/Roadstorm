# Independent M5 checkpoint review — candidate `9b91df4`

## Identification

- **Review ID:** `m5-checkpoint-9b91df4-seaglass-8e797bee`
- **Reviewer model/provider:** I can't share which model I'm built on or who made it; this is my configuration. I did not infer or fabricate a model/provider name. (No name is claimed for me.)
- **Date:** 2026-12-03
- **Candidate (immutable):** `9b91df413332556f558e31564b31e1b3b0d060c5`
- **Base:** `f90c7f86b117cd50af199b987f052217a2a65388`
- **Review scope:** M5/M3 candidate changes vs base — main-menu profile load/save, `ProfileStore` atomicity/recovery, repaired 100%/150% rendered layout; original font degree glyph + deterministic verification + HUD binding + font-lab main-project import safety; starter-car OBJ/MTL LOD generation + hashes + bounds + import warnings; `AudioMixPlayer` backend voice lifecycle + dummy-driver evidence; race-theme WAV/score deterministic rendering + Godot import/loop + honest listening limits; asset-registry hashes + known provenance + pending rights/review + release exclusion; evidence accuracy + CI status; code defects vs open acceptance gates.

## Method, source identity, and read-only guarantees

- HEAD at start: `git rev-parse HEAD` = `9b91df413332556f558e31564b31e1b3b0d060c5`. Both candidate and base SHAs resolve (`git rev-parse 9b91df4...`, `git rev-parse f90c7f8...`).
- **Candidate delta inspected:** `git diff --stat f90c7f8...9b91df4`, `git diff f90c7f8...9b91df4 -- <paths>`, `git show 9b91df4:<path>`, `git log`. 102 files changed vs base (candidate-internal additions listed in `docs/STATUS.md`, `docs/evidence/*`, new labs, `assets/manifest.json`, `src/save/profile_store.gd`, `src/audio/audio_mix_player.gd`, `src/boot/main_menu.gd`, `scenes/main_menu.tscn`, `scenes/ui/speed_hud.tscn`, `src/presentation/speed_hud.gd`, `tools/font_lab/*`, `tools/car_visual_lab/*`, `tools/audio_mix_playback_lab/*`, `tools/music_lab/*`, `tools/menu_visual_lab/*`, `tools/menu_save_lab/*`, `tools/save_lab/*`, `tools/asset_manifest_lab/*`). `9b91df4` itself = "Clarify the scoped checkpoint coverage", modifying only `docs/evidence/checkpoint-a2e2896-decision-20261203.md`.
- **My own plain archive of the exact candidate:** `git archive --format=tar 9b91df413332556f558e31564b31e1b3b0d060c5 > work/agents/8e797bee-ad04-4549-9c7c-77009b611993/archive/candidate-9b91df4.tar`, extracted with `tar -x` into `work/agents/8e797bee-ad04-4549-9c7c-77009b611993/candidate`. Tar SHA-256 `4e1977f7f3ae26c4ce5b980e77df666e9be37642e96e47a83a8b96e26a95bea3`. All labs ran against this extracted snapshot, **not** the shared checkout. Snapshot integrity re-checked (`git show 9b91df4:<p> | sha256sum` vs extracted file sha256): `assets/manifest.json` `ee4896e0…`, `src/save/profile_store.gd` `e95ad1ff…`, `src/boot/main_menu.gd` `c387d451…`, `assets/audio/race_theme_manifest.json` `8e44ebf5…`, `tools/music_lab/render_music.py` `0d9e7a0e…`, `src/audio/audio_mix_player.gd` `9a3623a5…`, `scenes/ui/speed_hud.tscn` `9550df90…`, `src/presentation/speed_hud.gd` `bce48bc4…`, `assets/fonts/roadstorm_ui.ttf` `dfcd9b5a…`, `scenes/main_menu.tscn` `9c6df821…`.
- **No tracked source edited; nothing staged/committed/pushed/pulled; no branches/worktrees/clones created; no agents spawned.** No `git commit`. (A `ci.sh pin` call briefly wrote an ignored `tools/ci/out/reports/pin-*.txt`; removed. `ci.sh` output went to my scratch.) **Concurrency note:** the shared checkout at `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm` has *other concurrent agents'* uncommitted changes in `assets/manifest.json`, `assets/audio/race_theme_manifest.json`, `assets/cars/starter/manifest.json`, `tools/music_lab/render_music.py`, `tools/music_lab/README.md`, plus untracked `assets/audio/engines/`, `tools/engine_audio_lab/`, `docs/evidence/engine-family-loops-20261203.md`, `review/implementation/m5-checkpoint-9b91df4-deepseek-eb250f44.md`. I did **not** read those as candidate content; all findings below reference `9b91df4` blobs via `git show` and my extracted archive. Only my assigned report is written in `review/`.
- **Scratch/logs:** under ignored `work/agents/8e797bee-ad04-4549-9c7c-77009b611993/`. No secrets read/logged.

## Engine / environment

- **Godot** `4.7.2.stable.official.ed1daf0bf` (`/opt/homebrew/bin/godot` → `/Applications/Godot.app/Contents/MacOS/Godot`, sha256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`; `ci.sh pin` tag `4.7.2-stable`, `version_string=4.7.2.stable.official.ed1daf0bf`). Jolt Physics backend reported. Renderer `gl_compatibility`, OpenGL 4.1 Metal (Apple M4 Max) for graphical captures. macOS, arm64.
- **Pinned-digest note:** version string matches pin. The preinstalled **macOS** binary sha256 `c7cccbf8…` does **not** match `tools/ci/pin/engine.txt` `release_binary_sha256=8d106cbe…` (pinned Linux `x86_64` binary). No engine archive was downloaded; `ci.sh verify-engine` was **not** run. Hosted GitHub CI verifies pinned digests before extraction; my local runs did not. This is a capability limit, not a candidate defect.
- **Python:** system `python3`; `work/learning-venv/bin/python` with **fontTools 4.69.1** + **Pillow 13.0.0** for the font lab; music lab standard-library-only (its evidence cites Python 3.15.2; not independently re-pinned here).
- **Private caches:** `HOME`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `TMPDIR`, `ROADSTORM_GODOT_LOCK`, `--lock`, `--private-dir`, `--job-dir`, `--work-root`, `--out`, `--output-dir`, `--log` all under my job dir. **Bounded timeouts:** `timeout 60/120/150/160/200/210/260/270/300/320` + lab `--timeout`(≤180)/`--overall-timeout`(≤300)/`lockf`+`timeout`. No `fs_usage`/tracers.

## Required checks — exact source SHA + commands + results

All on `9b91df4…`, extracted archive, `$JOB=work/agents/8e797bee-ad04-4549-9c7c-77009b611993`, `$CAND=$JOB/candidate`, `GODOT=/opt/homebrew/bin/godot`. (Abbreviated `env …` = `HOME="$JOB/cache/home" XDG_CACHE_HOME="$JOB/cache/xdg-cache" XDG_CONFIG_HOME="$JOB/cache/xdg-config" XDG_DATA_HOME="$JOB/cache/xdg-data" TMPDIR="$JOB/cache/tmp"`.)

### Setup (my own archive)

```sh
git rev-parse HEAD                                          # 9b91df413332556f558e31564b31e1b3b0d060c5
git rev-parse 9b91df413332556f558e31564b31e1b3b0d060c5     # same
git rev-parse f90c7f86b117cd50af199b987f052217a2a65388     # base resolves
git archive --format=tar 9b91df413332556f558e31564b31e1b3b0d060c5 > "$JOB/archive/candidate-9b91df4.tar"
tar -x -f "$JOB/archive/candidate-9b91df4.tar" -C "$JOB/candidate"
shasum -a 256 "$JOB/archive/candidate-9b91df4.tar"          # 4e1977f7f3ae26c4ce5b980e77df666e9be37642e96e47a83a8b96e26a95bea3
```
`git archive` of the commit (not worktree); no `.git`, `.godot`, `work`. 

### 1. Menu visual (100%/150%) — `tools/menu_visual_lab`

```sh
env … timeout 260 sh "$CAND/tools/menu_visual_lab/run_menu_visual_lab.sh" \
  --project "$CAND" --godot "$GODOT" --timeout 120 --lock "$JOB/cache/menu-visual.lock" \
  --log "$JOB/logs/menu-visual.log" --output-dir "$JOB/menu-visual-proof"
```
→ `MENU_VISUAL_RESULT {"captures":4,"defect_captures":0,"injected_defect":"","status":"pass"}`; deliberate `--expect-failure` → `"status":"defect"`, `display_name_shrink`, `text_overflow`, 4/4 defect captures, nonzero; runner `PASS`. JSON `schema=roadstorm.main_menu.visual_lab.v1`, `source_sha=9b91df4…`, `renderer=gl_compatibility`, `scene=res://scenes/main_menu.tscn`, `scale_definition` 100% 960x540 / 150% 640x360@1.5. 4 PNGs. Zero viewport clipping/sibling intersections/undersized/text-overflow/missing-glyphs. (Matches committed `docs/evidence/menu-visual-proof-20261203.md`.)

### 2. Menu save — `tools/menu_save_lab`

```sh
env … timeout 150 sh "$CAND/tools/menu_save_lab/run_validation.sh" \
  --project "$CAND" --godot "$GODOT" --timeout 120 --lock "$JOB/cache/menu-save.lock" --log "$JOB/logs/menu-save.log"
```
→ `MENU_PROFILE_SUMMARY {"checks":34,"checks_failed":0,"failures":[],"pass":true}`; deliberate-failure `rc=1`; `[menu-save-lab] PASS`. (Matches `docs/evidence/menu-profile-save-20261203.md`.)

### 3. Profile store round trip — `tools/save_lab`

```sh
env … timeout 150 sh "$CAND/tools/save_lab/run_validation.sh" \
  --project "$CAND" --godot "$GODOT" --timeout 120 --lock "$JOB/cache/save.lock" --log "$JOB/logs/save-lab.log"
```
→ `PROFILE_SAVE_SUMMARY schema=roadstorm.profile_save_lab.summary.v1 store_schema=roadstorm.profile.v1` **cases=7 checks=90 checks_failed=0 pass=true**; `[round_trip 9, invalid_profiles 17, strict_json_and_versions 9, generation_and_corrupt_primary 5, backup_recovery 11, atomic_failure_preservation 32, filesystem_errors 7]`; deliberate `rc=1`; `[save-lab] PASS`. All 8 injected write stages (`backup_temp_write/backup_flush/backup_close/backup_rename/primary_temp_write/primary_flush/primary_close/primary_rename`) `write_failed`, primary preserved, temps cleaned. 222-byte `37aa419b…` reproduced; `sha256`. (Matches `docs/evidence/profile-save-roundtrip-20261202.md`.)

### 4. Practice flow — `tools/practice_flow_lab`

```sh
env … timeout 150 sh "$CAND/tools/practice_flow_lab/run_practice_flow_lab.sh" \
  --godot "$GODOT" --timeout 120 --lock "$JOB/cache/practice.lock" --log "$JOB/logs/practice.log"
```
→ `PRACTICE_RESULT … CHECKS_TOTAL=42 CHECKS_FAILED=0`, `cycles=2`, font `roadstorm_ui.ttf`, `allow_system_fallback` off, HUD `<Freed Object>`, no root CanvasLayer; deliberate `--expect-failure` `CHECKS_FAILED=1`; `PASS`. (Matches `docs/STATUS.md`.)

### 5. Font runner — `tools/font_lab`

```sh
env … ROADSTORM_GODOT_LOCK="$JOB/cache/font.lock" timeout 200 sh "$CAND/tools/font_lab/run_validation.sh" \
  --godot "$GODOT" --python "$PWD/work/learning-venv/bin/python" --job-dir "$JOB/font-job"
```
(Run on extracted `$CAND`. First attempt failed only because scratch `$CAND/work/agents/coordinator` didn't exist for default `lockf`; supplying `ROADSTORM_GODOT_LOCK` fixes it.) → `PASS`. `checkout sha=9b91df4…` separately from `recorded font source sha (provenance)=b1b2857b15f35750c4bf7a676e37ae3affefb750`; `font sha256=dfcd9b5a…`; `fontTools=4.69.1`; `FONT_LAB_PASS checks=19 failed=0`; wrong-count `--expected-glyph-count=80` → `FONT_LAB_FAIL failed=1` rc3; snowman `☃` coverage rc1 `U+2603`; 3/3 `test_verification`; deterministic `--verify` (no write); `glyph_count=79 cmap_character_count=78`; U+00B0 present. **Main-project import safety:** `tools/font_lab/project.godot` renamed `font_lab_project.godot`, copied to isolated stage root as `project.godot`, no shared `.godot`, scene wrapper `font_lab.tscn` removed. `--verify` reads only. (Matches `docs/evidence/original-ui-font-20261202.md`, `checkpoint-a2e2896-decision`.)

### 6. HUD binding + scale — `tools/hud_lab`

```sh
env … timeout 150 sh "$CAND/tools/hud_lab/run_validation.sh" --godot "$GODOT" --timeout 120
```
→ `HUD_RESULT checks_total=414 checks_failed=0`, `scales_checked=[1.0,1.25,1.5]`, `scene=res://scenes/ui/speed_hud.tscn`, backend Jolt; deliberate `CHECKS_TOTAL=415 CHECKS_FAILED=1`. `REQUIRED_HUD_CHARACTERS` incl `°`. 100/125/150% layout `font_size` scaled. All 6 labels `theme_override_fonts/font=ExtResource("2_ui_font")` + `allow_system_fallback=false`/`fallbacks=[]`. `°` `_drift_text` `"%s %d°"`. (Scope lists 100%/150%; lab also 125%; matches `docs/evidence/speed-hud-font-20261202.md`.)

### 7. Starter-car OBJ/MTL LOD — `tools/car_visual_lab`

```sh
timeout 60 work/learning-venv/bin/python -m unittest discover -s "$CAND/tools/car_visual_lab" -p 'test_*.py' -v   # 4 tests OK
env … timeout 200 sh "$CAND/tools/car_visual_lab/run_validation.sh" \
  --godot "$GODOT" --project "$CAND" --work-root "$CAND/work/car_visual_lab" --timeout 180
```
→ **4/4** generator tests (`test_counts_bounds_hashes_and_targets`, `test_deterministic_and_recipe_outputs`, `test_distinct_silhouettes_and_rally_wing`, `test_mismatched_dimensions_are_refused`); `[car-visual-lab] regenerating twice`, byte-identical vs committed; `summary checks=369 failed=0 proof_artifacts=4`, `CAR_VISUAL_LAB_PASS`; rc3 failure probe. Manifest schema `roadstorm.starter_car_visual_manifest.v1`. 

### 8. AudioMixPlayer playback — `tools/audio_mix_playback_lab`

```sh
env … timeout 320 sh "$CAND/tools/audio_mix_playback_lab/run_validation.sh" \
  --project "$CAND" --godot "$GODOT" --private-dir "$JOB/private-audio-mix" \
  --timeout 180 --overall-timeout 300 --log "$JOB/logs/audio-mix-playback.log"
```
→ `AUDIO_MIX_PLAYBACK_RESULT schema=roadstorm.audio_mix_playback.validation.v1 audio_driver=Dummy` **cases=7 checks_total=654 checks_failed=0**; `[setup_and_streams 143, token_mapping 102, admission_changes 65, pause_mute 157, atomic_refusals 18, steady_state 93, teardown_reset 76]`; `setup_players=16 setup_playing=16`, `object_count 1731→1731`, `orphan 0→0`, `steady_ticks=1000`, `limits audible_output=false hardware_playback=false mix_quality=false`; deliberate `CHECKS_FAILED=1 pass=false` rc3; `[audio-mix-playback] PASS`. `--headless --audio-driver Dummy --fixed-fps 60`, rc2 if not Dummy. `WARNING: 18 ObjectDB instances were leaked at exit` (Dummy WAV; not fatal; `orphan_count` stable; documented). `src/audio/audio_mix_player.gd` sha matches `docs/evidence/audio-mix-playback-20261202.md`. (Matches `docs/evidence/audio-mix-playback-20261202.md`.)

### 9. Race theme — music technical + Godot import

```sh
env … timeout 300 sh "$CAND/tools/music_lab/run_validation.sh" \
  --private-dir "$CAND/work/private-music" --log "$CAND/work/music-technical.log" --timeout 120 --overall-timeout 300
env … timeout 300 sh "$CAND/tools/music_lab/run_godot_validation.sh" \
  --godot "$GODOT" --private-dir "$CAND/work/private-godot" --log "$CAND/work/music-godot.log" --timeout 180 --overall-timeout 300
```
**Technical (`check_music.py`):** `CHECKS_TOTAL=1 CHECKS_FAILED=0 status=pass`, repeat byte-identical; **60.0 s, 48000 Hz, stereo, 16-bit PCM, 2,880,000 frames**; `peak_dbfs=-1.5002633770788845`, `rms_dbfs=-18.18953249458187`, DC `7.95e-10/3.74e-9`, `boundary_step≤0.01`, `boundary_derivative≤0.005`, loop `0..2880000`; `wav_sha256=7e8367391e0a8c7f119c0a5789f381d0688e3fa1eddc9534e7e57bbc2925d841`; `INTENTIONAL_FAILURE_PROOF checks=5 detected=5 pass=true`; `PASS`. `score` 671 events/120 BPM/4-4/30 bars/D-major/7 roles/4 sections; `race_theme_score.json` `da43f5a4…`, `render_music.py` `0d9e7a0e…`, `check_music.py` `05280e60…`, `race_theme_manifest.json` `8e44ebf5…`, `race_theme_candidate.wav` `7e836739…`. 
**Godot (`verify_godot_import.gd`):** `MUSIC_GODOT_RESULT schema=roadstorm.music_godot_import.validation.v1` **cases=4 checks_total=47 checks_failed=0** `[imported_stream 17, decoded_pcm 5, loop_configuration 14, dummy_playback 11]`; `AudioStreamWAV format=1 mix_rate=48000 stereo length=60 data_bytes=11520000`; `source_pcm_sha256==imported_pcm_sha256=5e1fa810c506f95ec4710c9b5aeb8cfdf2497177095b68088f372d87abb225a7`; `decoded_samples=5760000 nonfinite=0 decoded_peak=-1.500263dBFS`; **loop forward `0..2880000`**, interior `48000..2832000`, restored; lab `.wav.import` `compress/mode=0`,`edit/loop_mode=2`,`loop_begin=0`,`loop_end=2880000`; `dummy_play_flag=true`; rc-proof; `PASS`. `WARNING: 2 ObjectDB...` Dummy. **Listening explicitly not performed; no in-game mix; no LUFS/true-peak; no compressed-import; no seam-audibility.** (Matches `docs/evidence/original-race-theme-20261203.md`.) `docs/STATUS.md` says "Godot import/loop checks" (see Finding 1 re `assets.manifest` wording).

### 10. Asset registry — `tools/asset_manifest_lab` + `tools/asset_manifest`

```sh
sh "$CAND/tools/asset_manifest_lab/run_checks.sh"
# python3 tools/asset_manifest_lab/check_candidates.py --root .
# python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes
```
→ `checked 7 entries, 21 unique output paths`, `candidate registry checks: PASS`, `asset manifest validation: PASS (0 error(s), 0 warning(s))`. `manifest_id=roadstorm-asset-manifest`, `schema_version=0.1.0`, `registry_status=populated`, `schema_version…`. 7 assets `[font.roadstorm_geometric_ui_regular, car.comet_starter_visual, car.slidewinder_starter_visual, car.sparrow_starter_visual, music.race_theme_candidate_01, model.style_surge_ppo, model.style_switch_ppo]`. `hashes` `sha256:<64>` on-disk match; no duplicate output; source+nested hashes; `origin=llm_script_generated`; `authoring`; `generation`; `reproducibility_class=canonical_deterministic`; `rights.license_spdx=CC0-1.0`, `rights_holder_record=provenance/OWNER_AUTHORITY.md`, `service_terms_ref`, `not_applicable` for first-party; **`review.status=pending`, `review.release_inclusion=false`, `review.reviewer=unknown`, no M5/M4B acceptance, no release-rights clearance; `open_items=[OI-01,OI-02,OI-03]`; limitations reference OI-01/OI-02/OI-03**. Known route `pi-stepfun`/`step-5-preview`; `provenance/OPEN_ITEMS.md` OI-01 open, OI-02/OI-03 `COMPATIBLE-WITH-CONDITIONS`, OI-12 review-route; OI-08 trademark; M8.6/M9.1 notices. (Matches `docs/evidence/asset-registry-candidates-20261203.md`, `provenance/MANIFEST_CONTRACT.md`, `docs/ASSET_PRODUCTION.md`.) 

### 11. CI

```sh
env … timeout 300 sh "$CAND/tools/ci/ci.sh" --project "$CAND" --godot "$GODOT" \
  --out "$JOB/ci-out" --source-sha 9b91df413332556f558e31564b31e1b3b0d060c5 --no-color all
```
→ `[ci:ok] validate: PASS`, `import` ok, `test: PASS (2 check(s))`, exit-code proofs `3`/`1`, `all: PASS`; `ci.sh pin` `4.7.2.stable.official.ed1daf0bf`, pinned digests recorded; `ci.sh verify-engine` not run (macOS binary ≠ pinned Linux sha); `models/`+`training/` `[ci:warn] absent`, content-contract `non-blocking`; `1` `ObjectDB` warning `surfaced, not fatal`. `scripts/build.sh`→`ci.sh all`. `tools/ci/warnings.allow`. `--strict-warnings` available. 
**Hosted CI (read-only `gh`, no pull/push):** `.github/workflows/ci.yml` jobs `checks`, `content-contracts(non-blocking)`, `export-preparation`, `contract-suites`; `manifest-windows.yml`; `zai-code-review.yml`. **`9b91df4` `ci` = `completed success`** (`gh run list --commit 9b91df4…`, run `47011476501`; `gh run list --commit 9b91df4… --workflow manifest-windows` = none). Latest `manifest-windows` on main = **`failure`** run `47008960822` at parent `f57b42a` ("Register candidate assets and learned models"), `WindowsNativeGuardTestCase` (`An operator-supplied real manifest outside the root still validates`, `Open-boundary control`, `A valid outside document must not PASS through a linked manifest path`, Windows Python 3.12); `9b91df4` doesn't modify `tools/asset_manifest/` or `assets/manifest.json` vs `f57b42a`, didn't re-trigger it, **can't verify on Windows**. `automated zai review` not independently inspected; not a substitute. **Not full `scripts/build.sh --export`, `ci.sh export`, `export_smoke`, export-notice/license packaging, `capture`, `runtime_error_gate`, `car_recipe_bake`, contract-suite re-run, or hosted Windows re-check on `9b91df4`.** 

### Inspected committed proofs/summaries (not re-running full learning/race matrices)

`docs/STATUS.md`; `docs/evidence/{menu-profile-save-20261203,menu-visual-proof-20261203,profile-save-roundtrip-20261202,speed-hud-font-20261202,original-ui-font-20261202,starter-car-visuals-20261202,audio-mix-playback-20261202,audio-mix-20261202,original-race-theme-20261203,asset-registry-candidates-20261203,checkpoint-a2e2896-decision-20261203,checkpoint-a2e2896-glm-recheck-65fabaae,checkpoint-a2e2896-stepfun-recheck-38ca335d,checkpoint-f90c7f8-glm-5-4-49c9bf6d,checkpoint-f90c7f8-stepfun-c5b6ddda,oi-02-03-resolution-20261128,m01-pin-decision-20261127,m05-ci-decision-20261127,learning-styles-20261202,learning-tactics-metrics-20261202,m45-post-recovery-matrix-20261202}.md`; `provenance/{OPEN_ITEMS,OWNER_AUTHORITY,PROVIDER_TERMS,MANIFEST_CONTRACT}.md`; `docs/ASSET_PRODUCTION.md`; `tools/music_lab/GODOT_IMPORT.md`; lab `README.md`s; `assets/manifest.json`; `assets/fonts/roadstorm_ui_manifest.json`; `assets/fonts/roadstorm_ui_glyphs.json`; `assets/audio/race_theme_manifest.json`; `assets/cars/starter/manifest.json`. Prior `a2e2896`/`f90c7f8` reviews read only as committed candidate context; this review did not read other independent reviewers' reports and formed its own assessment. `docs/STATUS` `model.style_*` + `models/`/`training/` = M4B scope noted, not re-verified.

## Source files inspected (in `9b91df4`, read-only)

- **Menu/profile:** `src/boot/main_menu.gd`, `scenes/main_menu.tscn`, `src/save/profile_store.gd`, `scenes/ui/speed_hud.tscn`, `src/presentation/speed_hud.gd`, `tools/menu_visual_lab/{README,menu_visual_lab.gd,run_menu_visual_lab.sh}`, `tools/menu_save_lab/{README,menu_profile_checks.gd,run_validation.sh}`, `tools/save_lab/{README,profile_save_checks.gd,validate_profile_save.gd,run_validation.sh}`, `tools/practice_flow_lab/{README,practice_flow_lab.gd,run_practice_flow_lab.sh}`.
- **Font:** `tools/font_lab/{README,generate_font.py,validate_coverage.py,font_lab.gd,render_proof.py,test_verification.py,run_validation.sh,font_lab_project.godot,font_lab.tscn}`, `assets/fonts/{roadstorm_ui.ttf,roadstorm_ui_glyphs.json,roadstorm_ui_manifest.json,README}`, `tools/hud_lab/{README,validate_speed_hud.gd,render_speed_hud_proof.gd,run_validation.sh}`.
- **Car:** `tools/car_visual_lab/{README,generate.py,test_generator.py,obj_contract.gd,proof_renderer.gd,validate_car_visual_lab.gd,failure_probe.gd,run_validation.sh,lab_project.godot}`, `assets/cars/starter/{README,manifest.json}`, `assets/cars/starter/{comet,slidewinder,sparrow}/*`, `content/cars/starter/*.json`.
- **Audio:** `src/audio/{audio_mix_player.gd,audio_director.gd,vehicle_feedback_synth.gd,audio_director…}`, `tools/audio_mix_playback_lab/{README,run_validation.sh,validate_audio_mix_playback.gd}`, `tools/audio_mix_lab/*`.
- **Music:** `tools/music_lab/{README,GODOT_IMPORT.md,race_theme_score.json,render_music.py,check_music.py,run_validation.sh,run_godot_validation.sh,verify_godot_import.gd}`, `assets/audio/{race_theme_candidate.wav,race_theme_manifest.json}`.
- **Registry/provenance:** `assets/manifest.json`, `tools/asset_manifest_lab/{README,check_candidates.py,run_checks.sh}`, `tools/asset_manifest/{validate_manifest.py,…}`, `provenance/*`, `docs/ASSET_PRODUCTION.md`, `licenses/*`.
- **CI:** `.github/workflows/{ci.yml,manifest-windows.yml,zai-code-review.yml}`, `tools/ci/ci.sh`, `tools/ci/{README,contracts.list,warnings.allow,pin/*}`, `scripts/{build.sh,release.sh}`, `tools/export_smoke/run_export_smoke.sh`.
- **Base-line checks:** `git diff f90c7f8…9b91df4`; `git show 9b91df4:<p>`; `sha256sum`/`shasum`; `wave`; `gh`. 

## Empirical probes I ran myself (scratch `SceneTree`, not editing source)

- `JSON.stringify(d,"",false,true)` → **not** sorted; `stringify(d,"",true,true)` → sorted. `STRINGIFY_FALSE_TRUE={"b":1,"a":2,...}`. profile output insertion-order. (Finding 3.)
- `ProfileStore.validate_profile`/`parse_profile` `music_volume=1`/`0` (int) → `invalid_schema "settings.music_volume must be a finite number in 0..1"`, `ok=false`; `1.0`/`0.0` → `ok=true`. (Finding 4.)
- `ProfileStore.serialize_profile(sample).message` → **222 bytes**, `SHA-256=37aa419bae67363fdf4df0a0c446111a780fb7d7151d1476cefb3978f956e5c5`. 
- WAV `wave`: `nchannels=2 sampwidth=2 framerate=48000 nframes=2880000`; fmt `bits_per_sample=16`. `race_theme_manifest.bits_per_sample=2`. (Finding 2.)

## Findings (ranked)

**No confirmed code defects in the reviewed M5/M3 implementation.** The `ProfileStore`, `main_menu`, `AudioMixPlayer`, font generator/binding, car generator, music renderer, registry, and labs behave as documented and all focused labs + `ci.sh all` pass. Findings below are **minor evidence-accuracy / metadata issues**, not functional blockers, separated from **open acceptance gates**. Severity = `minor`.

1. **[minor / evidence accuracy] Race-theme Godot decoder/loop test is claimed both present and absent.**
   - Claims absent: `assets/manifest.json` `music.race_theme_candidate_01.review.limitations` (line ~588) "No listening approval, musical-quality approval, in-game mix test, **Godot decoder/loop test** or M5 acceptance is claimed."; `assets/audio/race_theme_manifest.json` (line ~19) "No Godot decoder, in-game loop, bus mix or runtime integration is tested."; `docs/evidence/asset-registry-candidates-20261203.md` "**Race theme:** no capable independent listener…; no Godot decoder/loop test, in-game mix or LUFS/true-peak measurement is claimed."; `music.race_theme_candidate_01.measured_checks` lists only repeat/technical/5-defects.
   - Claims present + evidence: `docs/evidence/original-race-theme-20261203.md` "Pinned-Godot isolated import and playback check… `MUSIC_GODOT_RESULT … CHECKS_TOTAL=47 CHECKS_FAILED=0`"; `tools/music_lab/{run_godot_validation.sh,verify_godot_import.gd,GODOT_IMPORT.md}`; `docs/STATUS.md` "Race-theme WAV/score deterministic rendering, Godot import/loop checks"; `docs/evidence/checkpoint-a2e2896-decision-20261203.md`. `original-race-theme` notes music-godot files are "not part of the Python manifest source-hash set" but still tests Godot. 
   - **I independently ran `music_lab/run_godot_validation.sh` on `9b91df4`: 4/47 pass.** 
   - **Recommendation:** in `assets/manifest.json` + `assets/audio/race_theme_manifest.json`, change `music.race_theme_candidate_01` limitation to "no listening/in-game-mix/LUFS/true-peak; **lab-only pinned-Godot PCM import + loop config passed (see `original-race-theme-20261203.md`, `GODOT_IMPORT.md`); not in-game, not audible**", update `asset-registry-candidates`, and note music-godot not in `manifest_content_sha256`. Keep `release_inclusion=false`, `status=pending`. Not a code defect; open gate (listening/in-game) unaffected.

2. **[minor / metadata accuracy] `bits_per_sample` = 2, but artifact is 16-bit PCM.**
   - `tools/music_lab/render_music.py`: `SAMPLE_WIDTH=2` (line 22); `wave` writes `sampwidth=SAMPLE_WIDTH`, `SAMPLE_WIDTH*8=16` (lines 198,209); `render_music.py:40` checks score `bits_per_sample==16`; but output manifest sets `"bits_per_sample": SAMPLE_WIDTH` (lines 235,339). 
   - `assets/audio/race_theme_manifest.json` `technical.bits_per_sample=2`, `technical_results.bits_per_sample=2`. Actual WAV fmt `bits_per_sample=16`; `wave.getsampwidth()=2`. `check_music.py` `getsampwidth()==2`. `music-godot` `format=1`. `assets.manifest` `music…technical.bit_depth=16`. `docs/evidence/original-race-theme` "16-bit PCM". 
   - **Recommendation:** output `"bits_per_sample": SAMPLE_WIDTH * 8` (16), or rename field `sample_width_bytes`. Not fabricated execution; WAV itself is 16-bit. `check_music` `manifest_content_sha256` would need recompute; `original-race-theme` source-hash `8e44ebf5…` would change. Not a code defect in rendering. (On this `9b91df4` snapshot, field=2.)

3. **[minor / code-vs-doc] `serialize_profile` uses `sort_keys=false`, but docs say sorted keys.**
   - `src/save/profile_store.gd:168` `JSON.stringify(checked.profile, "", false, true)`. Godot 4.7.2 `JSON.stringify(data, indent, sort_keys, full_precision)`; here `sort_keys=false, full_precision=true`. `_StrictJson` preserves source order; `data.duplicate(true)`; `validate_profile` doesn't reorder; key set exactly six but order preserved. `full_precision=true`. 
   - Contradicts `tools/save_lab/README.md:48` "`JSON.stringify(..., sort_keys=true, full_precision=true)`" and `docs/evidence/profile-save-roundtrip-20261202.md:77` "Serialization uses sorted JSON object keys…". 
   - The **222-byte `37aa419b…` sample still matches** because sample order == schema order; `_round_trip_and_determinism` `_read(other)==_read(primary)`. Save-lab does **not** test key ordering. **Byte determinism holds for a fixed in-memory order; not canonical sorted form.** `load→save` preserves on-disk order. Not a roundtrip correctness defect. 
   - **Recommendation:** either call `stringify(..., "", true, true)` or correct docs; add a test that a scrambled-but-valid six-key input serializes sorted / to a stable canonical form. 

4. **[minor / code strictness vs doc] `_validate_settings` requires `is float`; integer `0`/`1` volumes rejected.**
   - `src/save/profile_store.gd:274-281`, line 278 `not value[key] is float`. `_StrictJson._number` returns `int` for integer tokens; `_is_int` (line 298) notes int-vs-float. Schema message says "must be a finite number in 0..1". `tools/save_lab/README.md` "Volumes are finite numbers in 0..1". But `music_volume=1`/`0` (int) → `invalid_schema`; `1.0`/`0.0` → ok. `_nested(...,"music_volume",1.5)` rejected. `main_menu` always writes `HSlider.value` floats. Roundtrip unaffected. 
   - **Recommendation:** accept finite numeric `int`/`float` in `[0,1]` (normalize to float), or document "must be JSON `float`". Not a code defect for produced profiles.

5. **[minor / durability wording] "Backup is durable before primary replacement" without fsync.**
   - `src/save/profile_store.gd:58-59` comment. `_write_temp` (line 92): `store_string`, `get_error`, `flush`, `close`, `get_error`; `DirAccess.rename`. **No `fsync` (none in Godot `FileAccess`); no directory fsync.** 
   - Core atomicity **is** correct: same-dir temps; backup temp written+renamed before primary temp+rename; every pre-final-rename failure leaves previous primary; `old_text` exact previous bytes; `_remove_if_present`. 
   - But `tools/save_lab/README.md` Limits explicitly: "Flush means userspace stream flush, not an `fsync`/hardware-durability claim." `docs/evidence/profile-save-roundtrip-20261202.md` same. `menu-profile-save` same. Code comment overstates. **No power-loss/process-crash test.** 
   - **Recommendation:** reword `durable`→`written+closed before primary replacement`, or fsync where platform allows. Not a lab failure.

6. **[minor / CI status] `manifest-windows` latest = failure on `f57b42a`, not `9b91df4`.**
   - `.github/workflows/manifest-windows.yml`. `gh run list --workflow manifest-windows`. Latest `failure` run `47008960822` at `f57b42a`, `WindowsNativeGuardTestCase`. `9b91df4` `ci`=success (`47011476501`); `manifest-windows` not triggered on `9b91df4`. `9b91df4` doesn't change `tools/asset_manifest`/`assets.manifest`. 
   - `ci.sh all` (Linux scratch) `validate_manifest` passes on `9b91df4`. **Cannot verify Windows re-run on `9b91df4`; no claim `manifest-windows` green.** `provenance/OPEN_ITEMS` OI-12 review-route terms, OI-01, M8.6/M9.1. Not a `9b91df4`-introduced defect; separate workflow + open CI status. 
   - **Recommendation:** trigger `manifest-windows` on `9b91df4`, verify `WindowsNativeGuardTestCase`. 

7. **[minor / bounded-read] `FileSystem.read_file` reads whole file before `MAX_TEXT_LENGTH`.**
   - `src/save/profile_store.gd:40-48` `file_exists`,`open`,`get_as_text`,`close`; `MAX_TEXT_LENGTH=65536` checked in `parse_profile` (line 175) after read. `MAX_GENERATION`, schema strict. "Bounded… profile" but an oversized/corrupt primary reads fully into memory. Recovery then rejects. Not a lab failure; local self-owned profile. 
   - **Recommendation:** check `get_length()`/size cap before `get_as_text()`. 

8. **[unverified, not a finding] `_StrictJson` `\uXXXX` scanner doesn't check UTF-16 surrogate pairing.**
   - `_string` line 413-435 validates 4 hex + `JSON.parse_string`, no unpaired-surrogate rejection; `_has_control` `code<32||127`. Schema would likely reject resulting chars, but **not empirically verified on `9b91df4`**. No claim.

### Open acceptance gates (not code defects)

- **M5 not accepted.** `docs/STATUS` `@…`: full join/select/race/results/rematch flow, **M6.4 acknowledgement**, M4B, hardware/controller, audible/visual/hardware acceptance, whole M0–M9, M8.6 notice selection, M9.1 offline Licenses, export/notices remain open. No M5 acceptance claimed. 
- **Menu:** headless `SubViewport`, not launched exported app/physical 150%; no keyboard/controller/focus/hover/animation/split-screen; no contrast/localization/accessibility; 32-char names can scroll; long dynamic error messages can wrap/grow panel; Practice/Quit presence checked, not full navigation; "Needs review" `menu-visual-proof`. 
- **ProfileStore:** one-writer; no concurrency; no process-crash/power-loss durability (no fsync); no Windows rename test; no symlink adversary; no multi-device; no economy/reward schema; `schema v1` six fields; `menu-profile-save`. 
- **Font:** `review.status=pending`, no final visual approval, independent coordinator image review, localization/accessibility, release-rights; `glyph inventory` small, `allow_system_fallback=false`, no hinting/kerning; lexical coverage best-effort (doesn't resolve `%s %d°`, concatenation, `%`, translation…); degree glyph authored `300`-advance ring `(190,440)-(266,720)`; original CC0 candidate not release-cleared. 
- **Starter car:** visual-only; no collision/contact proxy/handling/physics/scene integration; no textures/decals/paints/damage/animation; `release_inclusion=false`; `review` pending; limited static software proof not in-engine; `car.balanced_starter` vs `car.comet_starter_visual` naming across nested/registry manifests. 
- **AudioMixPlayer:** Dummy driver proves node/stream/token/play-stop/pause/`stream_paused`, no audible output/mix quality/speaker/bus/stereo/four-player/frame-time; no crossfade/playhead migration/pan/compressor/limiter; other 16 voices not allocated/enforced; `ObjectDB` Dummy exit warning; `AudioDirector` `SOURCE_PEAK_ASSUMPTION`/`PEAK_CEILING`, coefficients provisional; "resume restarts voices admitted while suspended" (documented; no requirement to preserve playhead; pause/mute `-80dB`+`stream_paused`). 
- **Race theme:** no human/capable-independent **listening** approval; no musical-quality/balance/fatigue/seam; no in-game voice/bus/four-player; no LUFS/true-peak; RMS≠LUFS; sample-peak≠true-peak; no compressed-import; no runtime loop seek; lab-only `.wav.import` `compress/mode=0`+loop forced; loop numeric continuity ≠ audible click-free; `GODOT` Dummy not audible; `boundary…` not audible; CC0 candidate-for-later-dedication; **provenance OI-02, OI-01, release rights open; `release_inclusion=false`; `review.status=pending`**. 
- **Registry/provenance:** first-party CC0-1.0 *intended*; **no release-rights clearance; `release_inclusion=false`; `review.status=pending`; `reviewer=unknown`; `approval_revision`/`approval` unknown; OI-01/OI-02/OI-03; OI-08 trademark; OI-12; M8.6/M9.1; `models/training` absent; learned actors not M4B-accepted (`Switch 63/81`, `Surge 81/81`, `style`…); `model.*` `release_inclusion=false`.** `pi-stepfun`/`step-5-preview` known route; `provider_model`/`unknown` vs `pi-stepfun` recorded variations preserved; `not_applicable` service-terms sentinel first-party; `COMPATIBLE-WITH-CONDITIONS` ≠ provider waiver ≠ legal conclusion. 
- **CI/evidence:** no full `--export`, export-notices, `capture`, contract-suite re-run here; `manifest-windows` (see Finding 6); `models/`/`training/`; non-blocking content-contract; `ObjectDB` Dummy warnings; `--strict-warnings`; `automated zai review` not a substitute; my run used `godot` version-match but not digest-verified macOS binary. 

## Capability limits (this review)

- **No audible/visual human acceptance.** No physical 150% display, no exported app launch, no GPU/frame-time/split-screen/controller/localization/accessibility/contrast measurement, no listening, no in-game mix. Static PNGs + headless geometry + `SubViewport` + Dummy audio + software rasterizer are evidence, not approval. 
- **Headless Godot Dummy driver** proves structure/flags/import/loop/PCM, not audible output; `ObjectDB`-leaked-at-exit warnings surfaced. 
- **No Windows re-verify;** macOS-only; pinned **macOS** Godot version-match, **not** pinned-Linux digest; no engine archive download; `ci.sh verify-engine`/`verify-templates`/`install-templates` not run; no `manifest-windows`. 
- **No hosted GitHub CI re-run;** used `gh` read-only for `9b91df4` status (`ci` success; `manifest-windows` note); did not inspect `zai-code-review` output; cannot verify my own review output. 
- **No full learning/race matrices;** inspected committed `docs/evidence` `M4B`/`M4.5`/`style-*`/`m45` summaries + `checkpoint-*`; not re-run. 
- **No `scripts/build.sh --export`, `ci.sh export`, `export_smoke`, `tools/export_notices`, release packaging, `LICENSE`/notice completeness; no M8.6/M9.1.** 
- **No legal review;** rights/provenance recorded, not cleared. 
- **Read-only;** didn't read other reviewers' reports; concurrent shared-checkout changes isolated via `git show` + my archive. `git status` clean for tracked `9b91df4` files in my snapshot; original repo has unrelated concurrent edits not by me. 
- **Unverified minors** noted as such; no fabricated execution. 

## CI status summary

- `9b91df4` **`ci` = completed success** (`47011476501`, `main`, push). 
- `tools/ci/ci.sh … all` on my `9b91df4` archive (pinned Godot version-match, scratch, `--source-sha 9b91df4…`, private caches, `--no-color`) → `all: PASS`. `validate` PASS; `import` ok; `test` PASS; `pin` recorded digests; not `--strict-warnings`; not `verify-engine`; not `all` + `export`. 
- `manifest-windows` separate: latest **failure** `f57b42a` (`47008960822`); **not re-triggered/verified on `9b91df4`.** 
- `content-contracts` non-blocking; `models/`/`training/` absent; `contract-suites` not re-run. `zai-code-review` not independently assessed. 

## Verdict

**pass**

No confirmed code defect in the reviewed M5/M3 candidate. All required focused labs run on my own immutable `git archive` of `9b91df413332556f558e31564b31e1b3b0d060c5` (private caches, bounded timeouts) pass: menu visual (4 @100/150%) + 34 save + 42 practice-flow; `ProfileStore` 7/90; font 19 + 3 + deterministic + 78/79 + U+00B0 + lab-safe `font_lab_project.godot`; HUD 414 @100/125/150% + `°`; car 4 + 369; `AudioMixPlayer` 7/654 Dummy; music 60s/48k/16-bit `-1.500263 dBFS` byte-identical + 5 probes + Godot 4/47 + loop `0..2880000`; registry 7/21 PASS. `ci.sh all` `all: PASS`; `9b91df4` `ci` green. 

Verdict is **not** M5 acceptance and does **not** clear release: open acceptance gates (M5/M6.4/M4B, audible/visual/hardware, `manifest-windows`, `release_inclusion=false`, `review.status=pending`, OI-01/OI-02/OI-03, OI-12, no listening, no in-game mix, no fsync, etc.) remain. **Minor recommended corrections** (not blocking; see Findings 1–7): (1) reconcile race-theme Godot-test wording; (2) `bits_per_sample`=2→16/rename; (3) `sort_keys=false`→true or fix docs; (4) `is float`→accept numeric 0/1 or document; (5) reword `durable`; (6) re-run `manifest-windows` on `9b91df4`; (7) size-cap before read. No code defect; hence **pass** for this scope rather than **changes required**. **not verified** only for items in Capability limits (Windows, hosted re-run, export/packaging, listening, in-game, full matrices, `ci.sh verify-engine`).
