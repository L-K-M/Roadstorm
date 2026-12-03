# RaceWorld audio integration evidence

Date: 2026-12-03. Scope: eight-car synthesized mix and looped race music in the
kinematic RaceWorld graybox. This is not audible-quality, comfort, controller,
M3/M5 or release acceptance.

## Implementation

- One `AudioDirector` and one `AudioMixPlayer` own the committed 16 engine/tire
  voices for the eight RaceWorld cars.
- Listener and car records are built from committed simulation positions,
  speed, slip, throttle and grounded state after each accepted tick.
- Stable car IDs 0..7 follow participant construction order, never rank.
- Profile effects volume is applied as input gain before the director limiter;
  music volume maps to bounded dB.
- The committed race-theme WAV loops through one owned `AudioStreamPlayer`.
- Pause, focus loss, non-racing states and menu return mute/pause or tear down
  audio. Audio never writes simulation state.
- Ownership reports setup, voice counts, stable IDs, pause/mute state, music
  loop state and teardown without changing existing course/car/camera fields.

## Verification

```sh
sh tools/race_world_audio_lab/run_validation.sh --case all \
  --timeout 120 --overall-timeout 180
```

Result: exit 0, 114 integration checks, 0 failed, plus the intentional-failure
proof. Engine: `4.7.2.stable.official.ed1daf0bf`.

The lab verifies all 16 voice owners and tokens, deterministic complete-mix
updates, array-order independence, duplicate/nonfinite/null refusal, profile
volume mapping, limiter/headroom, pause/focus/non-racing behavior, music looping,
invalid-profile refusal and zero leaked players after menu return.

Affected stock regressions:

- RaceWorld: 117 checks, nine negative controls and four Compatibility renders,
  all passing with no shutdown resource leak.
- Menu entry: 29 checks, three menu renders and the injected hidden-entry defect,
  all passing with unchanged profile bytes/mtimes and no surviving camera.

## Concrete fixes

1. The first runner used an overcomplicated portable watchdog that failed in its
   own shell function. It was replaced with the simple bounded `timeout`/`lockf`
   pattern used by the other labs.
2. The validator read engine arguments instead of Godot user arguments, causing
   the intentional-failure case to rerun integration. Dispatch now uses
   `OS.get_cmdline_user_args()`.
3. The dummy driver retained the cached imported WAV resource at exit. Playback
   now uses a fresh `AudioStreamWAV` copy, matching the committed music-lab
   workaround and eliminating the resource audit failure.

## Input hashes

| Path | SHA-256 |
| --- | --- |
| `src/presentation/race_world.gd` | `3e5dbfbee0598193c9035dfe8cb3448bedaf4bfde741fe0e9183694ec443e291` |
| `tools/race_world_audio_lab/run_validation.sh` | `24c0f49e779290fe482d4c474ef15fb5929c519cf063d1ac73203662aa5931b9` |
| `tools/race_world_audio_lab/validate_race_world_audio.gd` | `d981870a580ea13c00ccb35ba050df69467225dbdd551be4d451d09597dbe357` |

## Limitations

- Dummy-driver evidence cannot establish audible output, mix quality, comfort,
  speaker/headphone behavior or perceptual balance.
- No physical controller, human playtest, four-player audio presentation or
  platform audio verification was performed.
- The mix remains provisional and uses the existing synthesized reference
  streams; no final audio mastering or release approval is claimed.
- No Jolt handling, final art, save/reward, M3/M5 or release acceptance is
  claimed.
