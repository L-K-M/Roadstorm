# Original race themes for all six circuits

Emerald Rally now uses **Fernline Gallop**, a 116 BPM D-major loop with a
dotted-note pluck, an original reed motif and a half-time bell section.
Canyon Voltage now uses **Redline Mesa**, a 126 BPM E-Mixolydian loop with
clipped open fifths, syncopated lead replies and a half-time whistle section.
StepFun 5 Preview through Pi authored the two scores for Roadstorm under
the recorded StepFun terms disposition. Both use the existing procedural
renderer and contain 28 bars of stereo 48 kHz signed 16-bit PCM.

| Technical measurement | Emerald Rally | Canyon Voltage |
| --- | ---: | ---: |
| Duration | 57.93104 s | 53.33333 s |
| Integrated loudness | −15.1 LUFS | −14.9 LUFS |
| True peak | −1.5 dBTP | −1.5 dBTP |
| Loudness range | 1.7 LU | 1.8 LU |
| Maximum loop boundary step | 0.001129 FS | 0.000153 FS |

Both rendered twice with identical bytes. Independent regeneration by the
coordinator matched each WAV and the manifest validated every output hash.
Reproduction commands and source hashes are in `assets/manifest.json`.

RaceWorld maps each of the six courses to its own track. An unassigned
course returns an audio setup error. The pinned Godot lab verified that all
six courses import distinct QOA audio, select the expected stream in the
actual race scene, loop its decoded duration, pause and return to the menu.
The latest run passed 54 checks.

All race themes remain development candidates. Independent listening,
audible loop seams and the final single-player and split-screen mix need
approval. See the [Alpine](j57-alpine-theme-20261204.md) and
[Metro and Stormpeak](j57-metro-stormpeak-themes-20261204.md) evidence for
the earlier original compositions.


In a frozen source export with private HOME and XDG directories, use the
pinned Godot executable and run:

```sh
godot --headless --path <snapshot> --import
godot --headless --audio-driver Dummy --fixed-fps 60 --path <snapshot> \
  --script res://tools/music_lab/scores/validate_theme_selection.gd
```

The expected result is exit 0 and `RACE_THEME_SELECTION` with 54 checks
and no failures.
