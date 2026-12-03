# Original engine-family loop candidate lab

Standard-library-only recipes, renderer and technical checks for four original
engine-family loop candidates: light/high-rev, rally/raspy, muscle/low and
exotic/smooth. Each family has idle, load and coast variants. This is not an
in-engine mix, listening approval or M5 acceptance record.

## Sources and artifacts

- `engine_family_recipes.json`: explicit deterministic recipes. Every family
  carries a `synth` block matching the committed
  `src/audio/vehicle_feedback_synth.gd` fundamental, level and noise maps, plus
  an `extension` block for loop-oriented waveshaping, band-shaped noise,
  amplitude modulation and vibrato.
- `render_engine_loops.py`: standard-library renderer. It quantizes every
  oscillator, detune, amplitude-modulation and vibrato frequency to an integer
  number of cycles in the two-second loop. Noise is generated from a local
  seeded table and shaped with circular one-pole filters, so the buffer is
  periodic without an endpoint fade.
- `check_engine_loops.py`: independent WAV decoder and technical/hash gates,
  family-distinctness analysis, within-family variation checks and nine
  deliberate-failure probes.
- `run_validation.sh`: bounded runner that stages only this lab and the
  committed engine WAVs under ignored `work/`, renders twice and compares the
  bytes. It never invokes Git, Godot or a shared `.godot/` cache.
- `assets/audio/engines/engine_<family>_<variant>.wav`: twelve 48 kHz mono
  16-bit PCM loops, two seconds each.
- `assets/audio/engines/engine_family_manifest.json`: per-loop hashes, recipe
  snapshots, technical results and review limitations.

No external samples, soundfonts, downloads or generation services are used.

## Run

From the repository root:

```sh
tools/engine_audio_lab/run_validation.sh \
  --private-dir work/agents/<job-id>/private/engine_audio_lab \
  --log work/agents/<job-id>/logs/engine-audio-lab.log \
  --timeout 120 --overall-timeout 300
```

The private directory must not exist and must be under `work/`. Each Python
step has a 120-second subprocess timeout; the shell has a 300-second outer
watchdog. Logs and staged copies remain under ignored `work/` for inspection;
delete them when no longer needed.

Focused commands, also valid inside the staged copy:

```sh
python3 tools/engine_audio_lab/render_engine_loops.py \
  --repeat-dir repeat_assets/audio/engines
python3 tools/engine_audio_lab/check_engine_loops.py --case all
python3 tools/engine_audio_lab/check_engine_loops.py --case intentional_failure
```

The renderer recomputes source hashes and the manifest content hash.
`check_engine_loops.py` verifies those hashes and every WAV before measuring
decoded PCM. The deliberate-failure case must print
`INTENTIONAL_FAILURE_PROOF` with `"pass": true`, meaning all nine introduced
defects were detected; it exits nonzero if detection is incomplete.

## Loop and technical contract

- Exactly 2.0 seconds, 48 kHz, mono, 16-bit PCM, 96,000 frames per loop.
- Every sinusoidal component completes an integer number of cycles in the
  loop. The seam is therefore periodic by construction; no fade-in or fade-out
  is applied, because a fade would dip the loop on every repetition.
- Periodic band noise is built from a seeded local table and circular one-pole
  lowpasses, then mean-removed and RMS-normalized before mixing.
- Output is lowpassed with a circular one-pole filter, DC is removed, and the
  loop is scaled to -1.5 dBFS sample peak. No sample exceeds -1.0 dBFS.
- The technical gate requires finite samples, peak at or below -1 dBFS, RMS
  between -45 and -6 dBFS, absolute DC at or below 0.001, and a seam whose
  one-sample step and second difference are no larger than the loop's largest
  interior step and second difference (with a small tolerance).
- Family distinctness uses an independently decoded spectral feature vector
  (log centroid, log dominant frequency, low/high band energy ratios, crest
  factor, spectral flatness), normalized across all twelve loops. The minimum
  pairwise distance between the four family centroids must reach
  `DISTINCTNESS_MIN`; per-loop nearest-centroid assignments are reported for
  diagnosis but are not required, because idle/load/coast intentionally span a
  wide pitch range inside each family.
- Within-family checks require idle, load and coast to remain separated in the
  same feature space, so a renamed copy of one loop cannot pass.

RMS is reported in dBFS only. It is **not** LUFS. Sample peak is not true peak;
no intersample/true-peak meter is implemented. The seam checks are numerical
continuity gates, not audible-click guarantees.

## Limits

No human or capable independent listener has approved these candidates.
Musical character, comfort, actual speaker playback, engine-loop seeking,
compressed-decoder cost, Godot import, bus balance and four-player mix are
unverified. The recipes use a small additive oscillator vocabulary with
waveshaping and filtered noise, not a full production synth engine. Rights
remain a candidate for later CC0 dedication; the manifest does not resolve
provenance gate OI-02 or establish third-party-rights clearance.
