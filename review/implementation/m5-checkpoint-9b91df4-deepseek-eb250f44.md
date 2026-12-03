# M5 checkpoint review: candidate `9b91df4` (DeepSeek V4.1 Flash)

- Reviewer model/provider: DeepSeek V4.1 Flash
  (`opencode/deepseek-v4.1-flash-free`) through the opencode CLI; job/session
  suffix `eb250f44`.
- Date: 2026-12-03 (UTC).
- Candidate: `9b91df413332556f558e31564b31e1b3b0d060c5` ("Record the M5
  checkpoint batch").
- Base: `f90c7f86b117cd50af199b987f052217a2a65388`; the diff contains 20
  commits.
- Archive: plain `git archive --format=tar 9b91df4` SHA-256
  `4e1977f7f3ae26c4ce5b980e77df666e9be37642e96e47a83a8b96e26a95bea3`,
  extracted to `work/agents/m5-review-eb250f44/source`. The shared checkout
  also stood at `9b91df4` during the review; results come from the archive, not
  from live working-tree edits.
- Verdict: **pass**.

The M5 component implementations and the named labs reproduce from the exact
candidate. I found no blocking runtime, test, build or data-loss defect. The
findings are minor evidence/metadata corrections plus one open release-control
gate. This checkpoint does not establish M5 acceptance, audible or visual
quality, hardware/controller behavior, or release readiness.

## Capability limits

Text, headless and static-image review only. No listening, human visual
approval, gameplay, physical-display, controller, performance or hardware test
was performed. The menu visual lab used the OpenGL Metal renderer on this host;
that is not a physical 150 percent display check. The font proof sheet and car
proof artifacts were generated and hashed, not perceptually approved. The music
was not heard. I did not rerun the 81-episode style matrices, the 300-race
matrix, training, export smoke launch or package-content inventory. I observed
GitHub Actions results; I did not rerun CI. Single host, pinned Godot only.

## Source, engine and isolation

- Godot:
  `work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot`,
  `4.7.2.stable.official.ed1daf0bf`. Every lab verified that version string.
- Python: `work/learning-venv/bin/python` (CPython 3.11.18, fontTools 4.69.1)
  for the font lab; Homebrew `python3` 3.15.2 for the standard-library labs and
  registry checks. The music registry records Python 3.15.2.
- Every Godot lab staged a private project and private HOME/TMP/XDG/cache
  directories under this job directory or the archived source's ignored
  `work/` tree. No shared `.godot/` cache was read or written.
- No tracked source was edited, staged, committed, pulled or pushed. No
  branch, worktree, clone or agent was created. This report is the only file I
  added to the checkout. An unrelated untracked `tools/engine_audio_lab/` was
  present in the shared checkout and was not touched.

## What was reviewed

Runtime code: `src/save/profile_store.gd`, `src/boot/main_menu.gd`,
`scenes/main_menu.tscn`, `src/presentation/speed_hud.gd`,
`scenes/ui/speed_hud.tscn`, `src/audio/audio_mix_player.gd` and the
`AudioDirector` constants and target lifecycle. Assets: the font, car, music
and registry manifests; the committed WAV, OBJ/MTL and TTF bytes. Evidence:
`docs/evidence/menu-profile-save-20261203.md`,
`menu-visual-proof-20261203.md`, `profile-save-roundtrip-20261202.md`,
`original-ui-font-20261202.md`, `speed-hud-font-20261202.md`,
`starter-car-visuals-20261202.md`, `audio-mix-playback-20261202.md`,
`original-race-theme-20261203.md`, `asset-registry-candidates-20261203.md`,
and the `a2e2896` decision/rechecks. Build/release controls:
`export_presets.cfg` and `tools/export_smoke/lib/pack_inventory.py`.

## Findings, ranked

### F1. Medium, release-control gate, not an M5 code defect: `release_inclusion` is not enforced by export

`export_presets.cfg:66` uses `export_filter="all_resources"` and `:68`
excludes only `assets/manifest.json` from `assets/`. The comment at `:39-44`
explicitly keeps `assets/` as shipped content. The candidate WAV, OBJ/MTL and
font all live under `assets/` and are not excluded. The export inventory policy
also exempts only `assets/manifest.json`
(`tools/export_smoke/lib/pack_inventory.py:88-89`), and its policy text does
not mention `release_inclusion` (`:603-606`).

All seven registry entries correctly set `release_inclusion: false`
(`assets/manifest.json:89,219,353,487,592,703,821`), and the candidate registry
lab proves that. No export or release path reads the flag. The candidate's CI
export-preparation job (run `47011476501`) built macOS, Windows and Linux
packages successfully, but I did not inspect their contents and this review
does not claim a package inventory.

Treat this as an open M9/release gate: exclude pending candidates from release
packages or complete rights disposition and notices first. The font is
runtime-required, so M9 cannot simply exclude it; it needs clearance. This gate
does not invalidate the M5 component evidence.

### F2. Minor, evidence correctness: music manifest reports `bits_per_sample: 2`

`tools/music_lab/render_music.py:22` defines `SAMPLE_WIDTH = 2` (bytes) and
writes that value as `bits_per_sample` at `:235` and `:339`. The nested manifest
therefore records `2` at `assets/audio/race_theme_manifest.json:48` and `:60`.
The WAV writer itself uses 16 bits at `:198`; the actual WAV has 16-bit samples
(`wave` reports a 2-byte sample width), the registry's music entry records
`bit_depth: 16` (`assets/manifest.json:547`), and the Godot lab imports 16-bit
PCM.

The audio and technical checks pass; this is a metadata bug, not an audio
defect. Correct the field to `SAMPLE_WIDTH * 8`, or rename it to
`bytes_per_sample`, regenerate the nested manifest, and update the registry's
recorded nested-manifest SHA under `technical.source_sha256`. A future check
should assert the manifest field equals 16.

### F3. Minor, stale limitation: music evidence denies a Godot test that passed

`assets/audio/race_theme_manifest.json:19` says
"No Godot decoder, in-game loop, bus mix or runtime integration is tested."
The music registry limitation at `assets/manifest.json:587` similarly says no
Godot decoder/loop test is claimed. The committed evidence records the
pinned-Godot import and loop check at
`docs/evidence/original-race-theme-20261203.md:117-174`, and I reproduced
`CHECKS_TOTAL=47 CHECKS_FAILED=0` with the imported stream at 48 kHz, stereo,
16-bit PCM, loop `0..2880000`.

Update both to state that the isolated lab import/loop check passed while
listening, in-game mix and audible seam quality remain open. Underclaiming is
safer than overclaiming, but the contradiction will confuse the next
checkpoint.

### F4. Minor, stale nested report: car manual still says technical pending

`assets/cars/starter/manifest.json:464` keeps
`review.technical: pending_pinned_godot_lab` although the 369-check lab passed
and the registry's car entry records a passing pinned-Godot lab. The
`visual: pending_coordinator_review` at `:465` is still accurate. Update the
technical field; no product change is needed.

### F5. Minor, reproducibility: font regeneration changes provenance and the manifest hash

The documented regeneration command records the current HEAD as provenance
(`assets/fonts/README.md`; `assets/manifest.json:42`;
`docs/evidence/original-ui-font-20261202.md:61-72`). Verification without
`--source-sha` preserves the recorded SHA. I confirmed the TTF is identical
from the candidate with checkout SHA `9b91df4` and recorded provenance
`b1b2857b15f35750c4bf7a676e37ae3affefb750`.

Regenerating exactly as documented changes the manifest and its hash, so the
registry's recorded nested-manifest hash must be refreshed. The evidence
explains the intent; note it for maintenance rather than treating it as a
current defect.

### F6. Minor, portability, previously known: font runner still needs Git for `CHECKOUT_SHA`

`tools/font_lab/run_validation.sh:79` still runs
`git -C "$PROJECT" rev-parse HEAD` for the displayed checkout identity and JSON
field. Verification itself is manifest-based at `:80` and passed with HEAD
`9b91df4` while provenance remained `b1b2857b`. The runner therefore requires
Git and an enclosing repository even though verification no longer depends on
HEAD. This is the deferred HEAD-bound lab-runner minor, not a new blocking
defect.

## Non-findings and notes

- `AudioMixPlayer` resume calls `play()` when a voice was paused, which
  restarts the loop rather than resuming its playhead
  (`src/audio/audio_mix_player.gd:167-168`). The behavior is explicitly
  documented in `tools/audio_mix_playback_lab/README.md:51`; it is not a hidden
  defect.
- The menu-save lab emits a non-equal-anchor warning when it sets
  `menu.size` (`tools/menu_save_lab/menu_profile_checks.gd:151`). That is a
  lab-only setup warning. The menu visual lab independently renders the actual
  menu at 100 and 150 percent and found zero defect captures.
- The practice-flow lab prints a known 4-instance ObjectDB leak warning and the
  audio lab 18. Both runners report no ERROR and all checks pass; the labs
  document the dummy-driver engine warning. No new defect.
- `ProfileStore`'s documented limits (one writer, no `fsync` durability claim,
  corrupt backup without a valid primary requiring manual removal) remain
  explicit. I found no atomicity or recovery defect in the reviewed paths.

## Verification results

All runs used the frozen archive and the pinned engine unless noted.

| Check | Command | Result |
| --- | --- | --- |
| Asset registry | `tools/asset_manifest_lab/run_checks.sh` | 7 entries, 21 output paths; candidate registry PASS; contract validator PASS, 0 errors/0 warnings |
| Car generator tests | `python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v` | 4 tests OK |
| Car visual lab | `tools/car_visual_lab/run_validation.sh ...` | 369 checks, 0 failed, 4 proof artifacts; two regenerations byte-identical |
| Music render/check | `tools/music_lab/run_validation.sh ...` | repeat render byte-identical; technical PASS; 5/5 deliberate defects detected |
| Music Godot import | `tools/music_lab/run_godot_validation.sh ...` | 4 cases, 47 checks, 0 failed; imported 16-bit PCM, loop `0..2880000` |
| Audio playback | `tools/audio_mix_playback_lab/run_validation.sh ...` | 7 cases, 654 checks, 0 failed; Dummy driver; 16 backend / 32 global voices |
| Profile store | `tools/save_lab/run_validation.sh ...` | 7 cases, 90 checks, 0 failed; deliberate failure rc=1 |
| Menu save | `tools/menu_save_lab/run_validation.sh ...` | 34 checks, 0 failed; deliberate failure rc=1 |
| Practice flow | `tools/practice_flow_lab/run_practice_flow_lab.sh ...` | 42 checks, 0 failed, 2 cycles |
| HUD | `tools/hud_lab/run_validation.sh ...` | 414 checks, 0 failed at 1.0/1.25/1.5; deliberate failure 415/1 |
| Font | `tools/font_lab/run_validation.sh ...` | PASS; 79 glyphs, 78 mapped chars; TTF `dfcd9b5a...`; provenance `b1b2857b...` |
| Menu visual | `tools/menu_visual_lab/run_menu_visual_lab.sh ...` | 4 captures, 0 defect captures; deliberate shrink produced 4 defects; OpenGL Metal |
| CI | GitHub run `47011476501` for `9b91df4` | completed success: contracts, import/validate/test, export preparation all success |

## CI status

At the time of writing, the exact candidate's workflow run `47011476501`
completed with conclusion `success`. Its four jobs are content-contract
inventory, contract suites, import/validate/test, and export preparation. The
export job built the three declared presets. I did not launch or inventory those
packages, and the successful build is not platform or release verification.

## Conclusion

**Verdict: pass** for the scoped M5 checkpoint. The reviewed implementations and
the seven asset entries reproduce from `9b91df4` under the pinned toolchain, and
the named labs pass with their deliberate-failure controls.

The follow-ups are: correct the music `bits_per_sample` metadata and refresh the
nested manifest hash; update the stale music and car limitations; and resolve
the open release-inclusion gate before any distribution package. These do not
block the M5 technical claim, but they must remain visible for M9 and the next
checkpoint. No M5 acceptance, visual/audible approval, hardware behavior or
release readiness is claimed.
