# Recheck result: Roadstorm 3108eec (audio recheck)

Coordinator's invocation record: Reflection Beam Contributor via Command Code (`reflection/beam-contributor:free`).

## Route
Scoped independent recheck of Roadstorm candidate `3108eec`, technical fixes after the `cba06a8` menu/results audio checkpoint. Only the focused test and candidate-registry changes were under recheck. No source, tooling, or repository state was modified. Checks ran against a disposable staged copy with private `HOME`, `TMPDIR`, and `XDG_*` paths; no shared/home writes.

## Candidate
`3108eec`

## Exact commands and outcomes

1. Engine pin verified: `4.7.2.stable.official.ed1daf0bf` (Godot 4.7.2 stable official, commit `ed1daf0bf`).

2. RaceWorld audio integration (staged copy, private env):
   ```
   HOME=<private> TMPDIR=<stage>/tmp XDG_CACHE_HOME=<stage>/cache \
   XDG_CONFIG_HOME=<stage>/config XDG_DATA_HOME=<stage>/data \
   timeout -k 5 180 godot --headless --audio-driver Dummy --fixed-fps 60 \
     --path <stage> --script res://tools/race_world_audio_lab/validate_race_world_audio.gd \
     -- --case=integration
   ```
   Exit status: `0`.
   Output: `CHECKS_TOTAL=133 CHECKS_FAILED=0`; `RACEWORLD_AUDIO_RESULT ... "pass":true ... "checks":133`.
   Expected deliberate error present once: `ERROR: RaceWorld setup failed: audio setup failed: profile volumes must be finite numbers in [0, 1]` (invalid-profile refusal proof). No other `ERROR`/`SCRIPT ERROR`/`FATAL`/`USER ERROR` lines.

3. Candidate registry:
   ```
   python3 tools/asset_manifest_lab/check_candidates.py
   ```
   (run from repository root)
   Exit status: `0`.
   Output: `checked 24 entries, 78 unique output paths`; `candidate registry checks: PASS`.

## Meaningful findings

- Integration validation passed all 133 checks with 0 failures; the only error line is the intended invalid-profile refusal, which confirms the deliberate-failure path and partial audio cleanup.
- Candidate registry validation passed for 24 entries across 78 output paths; engine-family evidence (4 families, 12 WAVs, 1 manifest, 1/1 technical checks, 9/9 deliberate-failure probes) is consistent.
- Test-change inspection: `tools/race_world_audio_lab/validate_race_world_audio.gd` lines 193-201 add explicit active playback under the Dummy driver (`menu._menu_music.play()` when `AudioServer.get_driver_name() == "Dummy"`), assert `menu._menu_music.playing`, then invoke `menu._notification(NOTIFICATION_APPLICATION_FOCUS_OUT/IN)` and assert `stream_paused` toggles. This exercises the real `_notification` focus callbacks in `src/boot/main_menu.gd` on a playing stream in both audio drivers; the passing run confirms those assertions (including "menu focus probe has an active soundtrack") succeeded.
- No audible quality, comfort, speaker output, M3, or M5 acceptance is claimed; Dummy audio verifies structure and numerics only.

## Scoped verdict
PASS within scope. 133/133 integration checks pass (0 failed) with only the expected deliberate invalid-profile refusal error; candidate registry passes for 24 entries. No source edits, Git, network, GUI, audible claims, or shared/home writes were performed.
