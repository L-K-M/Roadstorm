# M5.4 original race-theme candidate lab

A standard-library-only symbolic composer and deterministic oscillator/noise
renderer for one original 60-second race-theme candidate. This is not a game
integration, listening approval or M5 acceptance record.

## Sources and artifact

- `race_theme_score.json`: editable score, 120 BPM, 4/4, 30 bars, D-major palette,
  671 note events, seven instrument roles, four arrangement sections and a
  full-duration wrapped loop.
- `render_music.py`: additive-saw/triangle/sine oscillators, sub-oscillator,
  detune, kick pitch drop, ADSR envelopes, local seeded filtered noise,
  equal-power pan, per-channel DC removal and peak normalization.
- `check_music.py`: independent WAV decoding and technical/hash gates, plus five
  deliberate-failure probes.
- `run_validation.sh`: bounded runner using a fresh owned-source/asset copy under
  ignored `work/`. It never invokes Git, Godot or a shared `.godot/` cache.
- `assets/audio/race_theme_candidate.wav`: 48 kHz, stereo, 16-bit PCM master.
- `assets/audio/race_theme_manifest.json`: hashes, origin, rights status,
  regeneration command, technical results and review limitations.

The arrangement is intro (bars 0–7), main (8–19), contrasting bell-led break over
Bm/G (20–23), and full final return (24–29). The motif is original project-authored
material, not a transcription or imitation request based on a named soundtrack.
No external samples, soundfonts, music, downloads or generation services are used.

## Run

From the repository root:

```sh
tools/music_lab/run_validation.sh \
  --private-dir work/agents/<job-id>/private/final \
  --log work/agents/<job-id>/logs/runner.log \
  --timeout 120 --overall-timeout 300
```

The private directory must not exist and must be under `work/`. Each Python
step has a 120-second subprocess timeout; the shell has a 300-second outer
watchdog. A watchdog termination can leave the currently running Python child
until its own shorter timeout expires. Logs, repeat WAVs and staged source
copies remain under ignored `work/` for inspection; delete them when no longer
needed.

Focused commands, also valid inside the staged copy:

```sh
python3 tools/music_lab/render_music.py --repeat-to repeat_render.wav
python3 tools/music_lab/check_music.py --case all
python3 tools/music_lab/check_music.py --case intentional_failure
```

The renderer recomputes source hashes and WAV hash. `check_music.py` verifies the
score/renderer/checker/runner hashes, the manifest's canonical content hash and
the WAV bytes before measuring the decoded PCM. The deliberate-failure case
must print `INTENTIONAL_FAILURE_PROOF` with `"pass": true`, meaning all five
introduced defects were detected; it exits nonzero if detection is incomplete.

## Loop and technical contract

Every event is placed on a 2,880,000-frame circular buffer. Note releases that
cross 60 seconds wrap to the beginning. Pad attacks/releases and other envelopes
reach zero at their event boundaries, so wrapped tails preserve phase and slope.
There is no end fade. Per-channel constant mean removal precedes uniform
normalization to -1.5 dBFS; neither changes boundary slopes.

Checks require exactly 60 seconds, 48 kHz, stereo, 16-bit PCM, finite decoded
samples, peak at or below -1 dBFS, per-channel DC magnitude at or below 0.001,
and these boundary tolerances in full-scale units:

- `abs(first - last) <= 0.01` per channel.
- `abs((first - last) - (second - penultimate)) / 2 <= 0.005` per channel.

The second value compares one-sample boundary slope against the centered slope
of the neighboring interior samples. It is a numerical continuity gate, not an
audible-click guarantee. RMS is reported in dBFS only. It is **not LUFS**.
Sample peak is not true peak; no intersample/true-peak meter is implemented.

## Limits

No human or capable independent listener has approved this candidate. An
isolated pinned-Godot import and loop-configuration check passed (47 checks,
0 failed). Musical quality, orchestration balance, comfort, actual speaker
playback, audible seam quality, runtime loop seeking, compressed-decoder cost,
bus balance and four-player mix remain unverified. The score uses a small
additive oscillator vocabulary and simple noise percussion, not a full
production synth engine. Rights remain a candidate for later CC0 dedication;
the manifest does not resolve provenance gate OI-02 or establish
third-party-rights clearance.
