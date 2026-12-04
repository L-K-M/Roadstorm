# Scoped checkpoint review: menu/Garage and results music (930bb99 -> cba06a8)

- Reviewer: pi coding agent, provider `zai`, model `glm-5.4` (from `PI_PROVIDER`/`PI_MODEL`).
- Candidate: plain archive `cba06a8-presentation-review-glm54/source` (no `.git`, so the
  930bb99 baseline and delta attribution were not available; findings are about the
  candidate as it stands).
- Reviewed: `src/audio/music_loop.gd`, `src/boot/main_menu.gd`, `src/presentation/race_world.gd`,
  `assets/manifest.json` entries `music.menu_theme_candidate_01` / `music.results_theme_candidate_01`,
  `tools/race_world_audio_lab`, `tools/arcade_rush_race_lab`.
- Constraints kept: no Git, GUI, network, nested agents, shared/home writes. The source archive
  was not modified. All engine runs used a private copy.
- Engine: `/Applications/Godot.app/Contents/MacOS/Godot` reports `4.7.2.stable.official.ed1daf0bf`.
  Binary sha256 `c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf`.

## Commands and results

Private root from `mktemp -d` normalized with `pwd -P`:
`/private/tmp/rs-review-cba06a8.S9Jj7Z` (`$PRIV`). The tree was copied with tar to `$PRIV/stage`.
Every Godot call ran with `HOME=$PRIV/home` (absolute, `pwd -P` clean), private
`TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME`, `XDG_DATA_HOME`, `XDG_STATE_HOME`, under `timeout 170`.

| Step | Command | Result |
| --- | --- | --- |
| Import | `Godot --headless --path $PRIV/stage --import` | RC 0, 4 s, 1 unrelated WARNING (`tools/tick_probe` project.godot) |
| Audio lab, integration | `--headless --fixed-fps 60 --script res://tools/race_world_audio_lab/validate_race_world_audio.gd -- --case=integration` | **RC 1, 132 checks, 1 FAIL** `menu pauses on focus loss`; reproduced twice (26 s, 22 s) |
| Audio lab, negative control | same, `--case=intentional_failure` | RC 3, `INTENTIONAL_FAILURE_PROOF {"pass":false}`, `CHECKS_TOTAL=2 CHECKS_FAILED=1` |
| Arcade Rush race lab | `--headless --fixed-fps 60 --script res://tools/arcade_rush_race_lab/validate_arcade_rush_race.gd` | RC 0, `{"checks":28,"failures":[]}`, `finish_us=68663405`, 16 s |
| Checksums | `shasum -a 256 assets/audio/{menu,results}_candidate.wav` | `a5de5e78...9fce88` and `39219451...f0a28`, both equal to the manifest `hashes` |
| Menu focus probe | ad hoc `SceneTree` script (private stage, deleted afterwards) | see F1; `fmt=3` is QOA |

The runner scripts `tools/race_world_audio_lab/run_validation.sh` were not used as-is because
they write `work/` and a lock under the project root. The same engine commands were run directly.

## Verified findings, ranked

### F1 (important, verified): the audio lab is red on this candidate, and the menu focus pause is unproven

`validate_race_world_audio.gd:193-194` calls `menu._notification(NOTIFICATION_APPLICATION_FOCUS_OUT)`
and expects `menu._menu_music.stream_paused`. It is false, so the integration case exits 1.
`docs/evidence/j57-menu-results-music-20261204.md:26` states the lab "passed 132 checks".
The count matches; the pass does not.

Cause, from reading: `main_menu.gd:157` skips `_menu_music.play()` when the driver is `Dummy`,
so in every headless run the menu player has no playback to pause. `race_world.gd:745` plays
unconditionally, and the equivalent race checks (`pause pauses music`, `focus loss pauses music`)
pass in the same process.

Probe (headless, Dummy driver, real `scenes/main_menu.tscn`, run from `_process`):

```
PROBE0 driver=Dummy playing_before=false paused_before=false fmt=3 loop_end=1920000 len*mix=1920000
PROBE_A as-shipped(no play under Dummy) paused_after_focus_out=false
PROBE_B after-explicit-play paused_after_focus_out=true
PROBE_C after-explicit-play paused_after_focus_in=false
PROBE_D results loop_end=768000 expected=768000 fmt=3
```

So the cause is confirmed: `main_menu.gd:164-171` is correct once the player has been started,
and the red lab comes from the Dummy skip at line 157 meeting a lab that expects a pause.
This is a red committed lab plus an inaccurate evidence line, not a shown defect on a real
audio driver. Menu behavior on a real driver stays unverified. Fix one side: play unconditionally as RaceWorld does (preferred, it also
exercises the real path), or make the lab check conditional on a non-Dummy driver and say so.

### F2 (minor, verified by reading): redundant restart right before teardown

`race_world.gd:2451-2452`: `return_to_menu()` runs `_sync_audio_state()` (flow is already MENU,
so the player stops, swaps back to the course theme and replays) and then `_teardown_audio()`
stops and frees it. Harmless, one wasted play per menu return.

### F3 (informational, verified): loop configuration rests on the engine's default import

The archive carries no `*.wav.import` sidecars. The private import generated
`compress/mode=2` (QOA), `edit/loop_mode=0` for all eight themes. `MusicLoop.from_wav`
therefore supplies the loop itself, from the decoded length
(`loop_end = roundi(get_length() * mix_rate)`). The lab checks for the 60 s race theme
(with the old `data.size()/4` formula as a disagreeing negative control) and for the menu
theme passed. This works but is pinned only by the engine version, not by source.

### F4 (minor, verified by reading): silent degradation when a theme does not decode

`main_menu.gd:145-148` returns before connecting the Music slider when the menu theme is
missing, leaving a warning only. The slider then changes nothing until the next scene.
Acceptable for a development candidate; worth an explicit status line later.

## Checked and found consistent

- **Ownership, one player.** RaceWorld owns exactly one `AudioStreamPlayer` (`RaceTheme`),
  created in `_initialize_audio` and released in `_teardown_audio` (`stop`, `remove_child`,
  `free`, streams nulled). Menu owns exactly one (`MenuTheme`), released in `_exit_tree`.
  Lab: `music_players == 1`, zero players leaked after menu return, Garage keeps the same player.
- **QOA loop duration.** Covered by F3; results theme `loop_end` equals decoded frames.
- **Music slider and profile settings.** Slider `value_changed` drives gain immediately;
  `_apply_profile` uses `set_value_no_signal` and then applies gain, so slot switch, load
  and save all follow `settings.music_volume`. Guest makes the slider non-editable. RaceWorld
  re-reads the published profile snapshot on every sync, so unsaved slider moves do not leak
  into a race (consistent with "profile settings").
- **Focus and teardown.** Race: focus-out pauses, focus-in does not resume, explicit resume
  restores; results music pauses and resumes on focus. Menu: see F1.
- **Completed and timed-out results, rematch.** All three submit paths call
  `_sync_audio_state()` after `SUBMIT_RESULT` (`race_world.gd:1570`, `1779`, `1815`), so the same
  player switches to the results theme for COMPLETED and for DNF/time-limit results. The Arcade
  Rush lab proves it: classified result, engines muted, rematch restores the course theme,
  stationary retry shows "Time expired" and uses the results theme, then returns to the menu.
- **Development-only candidate: yes.** Both new entries have id suffix `_candidate_01`,
  `review.status: "pending"`, `reviewer: "unknown"`, `release_inclusion: false`, perceptual
  review open. `assets/manifest.json` is excluded from the export package, so the marker does
  not ship with a build.

## Verdict

**Scoped verdict: changes required** (F1). F2 to F4 are optional.

Not verified: any audible result, real audio driver behavior, loop seam quality, four-view mix,
hardware or platform behavior, the binary digest against a pinned publisher digest (version
string only), the actual 930bb99 diff, and `ci.sh` end to end. No listening was done and none
is claimed.
