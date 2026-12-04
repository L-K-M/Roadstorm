# Alpine Switchback original theme candidate

`Pinewater Climb` is a distinct 60-second candidate for Alpine Switchback. It is
a development candidate selected in Alpine races. Riviera keeps its existing track.

## Composition

- A minor, 128 BPM, 4/4, 32 bars, 518 symbolic note events.
- Five original sections: climb intro (0–3), switchback climb (4–11), narrow
  traverse (12–19), viaduct break (20–23), downhill return (24–31).
- Open-fifth horn calls, a three-plus-three-plus-two bass gallop, clipped
  traverse syncopation and a half-time echo break evoke mountain-road motion
  through general original synth vocabulary. No named tune, soundtrack,
  recording, soundfont, sample or generation service supplied musical material.
- The Riviera candidate remains 120 BPM, 671 events, bright D-major lead and
  four-on-the-floor drive. A deterministic comparison found only two shared
  `(instrument, pitch, beat-within-bar, duration)` event signatures, both generic
  sustained pad voicings; this is a structural comparison, not listening proof.
- Horn, reed, pad, bass, kick, snare, hat and echo all use additive sine,
  triangle, band-limited saw or locally seeded filtered noise recipes.

## Reusable source and artifacts

| Path | Purpose |
| --- | --- |
| `tools/music_lab/scores/alpine_candidate.py` | New author, tempo-aware renderer and meter/verifier |
| `tools/music_lab/scores/alpine_candidate.json` | Reusable symbolic score, arrangement and synthesis recipe |
| `assets/audio/alpine_theme_candidate.wav` | 48 kHz stereo 16-bit PCM master |
| `assets/audio/alpine_theme_candidate.wav.import` | Lab-only PCM/forward-loop import sidecar |
| `assets/audio/alpine_theme_manifest.json` | Hashes, provenance, regeneration and review limits |
| `work/music-lab/alpine-technical.json` | Decoder, seam and EBU R128 results plus meter log |
| `work/music-lab/alpine-godot.json` | Pinned-Godot import/playback evidence |
| `tools/music_lab/scores/verify_alpine_godot.gd` | Alpine-only Godot validator |
| `tools/music_lab/scores/run_alpine_godot_check.py` | Bounded isolated import/playback runner |

From the checkout root:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/alpine_candidate.py --case author
PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/alpine_candidate.py --case render
PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/alpine_candidate.py --case verify
PYTHONDONTWRITEBYTECODE=1 python3 tools/music_lab/scores/run_alpine_godot_check.py
```

The first command overwrites the symbolic source; `render` rewrites the WAV and
manifest and a report under `work/music-lab/`. `verify` renders in memory,
requires byte identity and prints the measured technical checks. The Godot
runner uses only `work/alpine-candidate-godot` inside this checkout and removes
it after success. Existing Riviera files are never imported or changed.

## Technical results

Measured on the final candidate before this report was added to the manifest
source hashes (the renderer itself did not change between those operations):

- WAV SHA-256: `9f85ecf136a6f0938befe1b41fa4df0b516dc3415302d9283133e779ac8cf920`.
- PCM SHA-256: `808a5aec8d36a173369d7d0a20b5e535ddc72c5e4900838c95ee25ce7559cce1`.
- Exactly 2,880,000 frames / 60.000 seconds / 48,000 Hz / stereo / 16-bit PCM.
- Integrated loudness: **-17.0 LUFS**, measured with ffmpeg 9.0.2
  `ebur128=peak=true` (gated BS.1770/EBU R128).
- True peak: **-1.5 dBTP**. Sample peak: -1.50026 dBFS.
- RMS: -19.46833 dBFS. DC: left -0.00001025, right +0.00001024.
- Maximum loop boundary step: 0.00180054 FS (limit 0.01).
- Maximum loop boundary derivative: 0.00122070 FS (limit 0.005).
- All decoded samples finite; repeat render byte-identical; zero technical
  failures. These numerical seam values do **not** establish an inaudible seam.
- Pinned Godot `4.7.2.stable.official.ed1daf0bf` from `/opt/homebrew/bin/godot`
  imported the lab-forced uncompressed stream, preserved the PCM bytes, exposed
  a full forward loop at frames `0..2880000`, and accepted dummy play/stop:
  **13 checks, 0 failed**. The known two-instance ObjectDB leak warning occurred
  at process exit under the Dummy driver; it was not hidden or treated as audio
  evidence.

## Four-view music balance estimate

This is a planning estimate, **not a measured four-player mix**. At a provisional
music-bus setting of -6 dB relative to this -17 LUFS master (about -23 LUFS in
isolation), start each of four engine families 10–14 dB below the music's
perceived level, with tire/environment layers below engines and UI/checkpoint
transients given a short priority duck of 2–3 dB. Avoid additional automatic
music ducking in quadrant 1 versus quadrants 2–4: the shared music bus must be
identical for every view. In four-player mode the summed engines and tires will
mask midrange horn/reed detail first; retain bass and kick audibility without
raising the master into limiter action. Measure the actual mix in one-, two-,
three- and four-view captures, in mono and with reduced dynamic range, before
choosing final bus gains. No actual in-game balance is claimed here.

## Warnings, provenance and review limits

- Authoring model: StepFun Step 5 Preview through Pi, identified from the session
  environment (`PI_MODEL=step-5-preview`, `PI_PROVIDER=stepfun`). No nested agent
  or other model was used. Provider terms and output-rights provenance were not
  independently audited; the coordinator must resolve the project's OI-03 gate.
- Original project material is a candidate for later CC0 dedication. No agent
  signs for a person and this record does not establish third-party clearance.
- No downloads, network, installs, external samples, recorded instruments,
  inherited untracked J57 material, Git operations or GUI playback were used.
- No capable independent listening review occurred. Musical quality, orchestration,
  comfort, audible loop continuity and speaker playback remain unapproved.
- The Godot test forces PCM and uses Dummy audio. It does not measure compressed
  decoder cost, runtime loop seeking, bus routing or four-player presentation.
- The 60-second master suits an 85–100-second lap only as a repeated bed; lap
  synchronization and adaptive intensity are coordinator/runtime decisions.
