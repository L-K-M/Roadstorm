# Engine-family loop candidates, 2026-12-03

Four original engine-family loop candidates with idle, load and coast variants
were generated from explicit deterministic recipes. This record covers the
technical lab only. It does not claim listening approval, in-engine mix quality,
Godot import, or M5 acceptance.

## Artifacts

- `tools/engine_audio_lab/engine_family_recipes.json`: four families and twelve
  variants. Each family carries a `synth` block matching the committed
  `src/audio/vehicle_feedback_synth.gd` fundamental, level and noise maps, plus
  an `extension` block for loop-oriented waveshaping, band-shaped periodic
  noise, amplitude modulation and vibrato.
- `tools/engine_audio_lab/render_engine_loops.py`: standard-library renderer.
- `tools/engine_audio_lab/check_engine_loops.py`: independent decoder and
  technical, hash, distinctness and deliberate-failure checks.
- `tools/engine_audio_lab/run_validation.sh`: bounded isolated runner.
- `assets/audio/engines/engine_<family>_<variant>.wav`: twelve 48 kHz mono
  16-bit PCM loops, 2.0 seconds (96,000 frames) each.
- `assets/audio/engines/engine_family_manifest.json`: per-loop hashes, recipe
  snapshots, metrics and limitations.

No external samples, soundfonts, downloads or generation services were used.
The twelve loops and their manifest are registered as the production candidate
`audio.engine_family_loops_candidate_01` in `assets/manifest.json`, with
`release_inclusion: false` and pending review.

## Commands and results

From the repository root:

```sh
python3 tools/engine_audio_lab/render_engine_loops.py
python3 tools/engine_audio_lab/check_engine_loops.py --case all
python3 tools/engine_audio_lab/check_engine_loops.py --case intentional_failure
```

Results:

- Renderer exit 0, 12 loops written.
- Technical check exit 0, `status: pass`, `CHECKS_TOTAL=1 CHECKS_FAILED=0`.
- Deliberate-failure check exit 0,
  `INTENTIONAL_FAILURE_PROOF {"checks": 9, "detected": 9, "pass": true}`.
  Detected defects: duration, sample rate, nonfinite samples, clipping, DC
  offset, loop seam discontinuity, identical families, deterministic mismatch
  and manifest tampering.

Full isolated runner:

```sh
tools/engine_audio_lab/run_validation.sh \
  --private-dir work/agents/ff26a92c-b073-4cdf-bc35-ed55f5f8fbfc/private/engine_audio_lab \
  --log work/agents/ff26a92c-b073-4cdf-bc35-ed55f5f8fbfc/logs/engine-audio-lab.log \
  --timeout 120 --overall-timeout 300
```

Result: exit 0, `[engine-audio-lab] PASS`. The runner stages only this lab and
the committed engine WAVs under ignored `work/`, renders every loop twice in the
same process, then renders a fresh copy and compares it byte-for-byte with the
committed files. `repeat_byte_identical` was `true`, and no committed WAV or
manifest differed from the fresh render.

Manifest content hash (canonical JSON without its own
`manifest_content_sha256` field):

```text
e070a9f6151d2cafeb0187569a0656000528ba18ad4a1fe5bf6ab72833b084aa
```

## File hashes

SHA-256:

| File | SHA-256 |
| --- | --- |
| `assets/audio/engines/engine_family_manifest.json` | `293c366519907f807864de3e6aa1f86d3495bcea7f9524f675b76651910b74cf` |
| `assets/audio/engines/engine_light_high_rev_idle.wav` | `00fd129c421e09e2dd18a5737474e7e251aaa11b4b2a53b61aad1cfea175873d` |
| `assets/audio/engines/engine_light_high_rev_load.wav` | `516b0eeeb2f9db59818d3264a1f9a6a189f48ffc4b5e037a257ee01c7eea7354` |
| `assets/audio/engines/engine_light_high_rev_coast.wav` | `89b26f6dd8eb53f513f5c3a201befe27f704fa7ced18f72c40a9ac2e693b5bca` |
| `assets/audio/engines/engine_rally_raspy_idle.wav` | `b79263354870127736495744da48b94a5cbe03ae99f4a514d5cf15eb8f64c87a` |
| `assets/audio/engines/engine_rally_raspy_load.wav` | `e85aeda99c92360a960328b3bc82efcfa4516e3101da072f765562cff1b944e5` |
| `assets/audio/engines/engine_rally_raspy_coast.wav` | `daa9d7528a7f61895f4d3e4d09af215cc8b73d7842686eca2bc975dbec2aff16` |
| `assets/audio/engines/engine_muscle_low_idle.wav` | `b889e36e9085d5a87ae7a4d76397939879734403c9c17d54ee1d41e5bd59339a` |
| `assets/audio/engines/engine_muscle_low_load.wav` | `37a78c7c360f8146b322ec0a52d61779d2f844e866994cfe064798de3748144a` |
| `assets/audio/engines/engine_muscle_low_coast.wav` | `88f9509fa86da2fd45ab00c62b5dfe103e4175f751d4f8faebc95647294f47c4` |
| `assets/audio/engines/engine_exotic_smooth_idle.wav` | `616ae9557d53436edd9130b7509f8b4879cb06e4288e111cef8e7be9f79f4e2a` |
| `assets/audio/engines/engine_exotic_smooth_load.wav` | `bdefcaa9d7cf62aff8e17be365d26616afe7a09cac38de6b438ec8334accddf2` |
| `assets/audio/engines/engine_exotic_smooth_coast.wav` | `f362f570d2d6e8310abc80b7a56eaebb1b34ec2b2f02d06946d915304115a7c3` |
| `tools/engine_audio_lab/engine_family_recipes.json` | `0457e7ef9d264a9961e2b123c2a348e4191f553aa5f725bd8ec5d34c08ea2417` |
| `tools/engine_audio_lab/render_engine_loops.py` | `3bc2c245f1056c13df1cb1a14a6fd20a3bc49a6ff04fbb5a842ccc9e9f2b38f0` |
| `tools/engine_audio_lab/check_engine_loops.py` | `f3b25a3c8fdb9ffb551767278708ce81a13aa02fcfc9a34179c85d3d9fef400e` |
| `tools/engine_audio_lab/README.md` | `d0c657e2988d3f44a3ce1bc6adf0933814905d93ee79d90a785ff0a8d8e9efb4` |
| `tools/engine_audio_lab/run_validation.sh` | `60f8b2bdc382a0dbd9363dbd608e210a224989da4188c3e3511c016c9a21fd3e` |

## Loop construction

Every loop is exactly 2.0 seconds at 48 kHz mono, 96,000 frames, 16-bit PCM.
Each oscillator, detune, amplitude-modulation and vibrato frequency is
quantized to an integer number of cycles per loop. Noise is generated from a
local seeded table and shaped with circular one-pole filters, then mean-removed
and RMS-normalized. The output is lowpassed circularly, DC-removed and scaled
to -1.5 dBFS sample peak. No endpoint fade is applied; the periodic construction
keeps the seam continuous without the level dip a fade would create on every
repetition.

The four families differ through their recipes, not only their names:

| Family | Distinctive recipe choices |
| --- | --- |
| Light / high-rev | High 92 Hz idle and 430 Hz top, 11 partials with 0.82 rolloff, odd-weighted, light high-band induction noise, fast small wobble. |
| Rally / raspy | 15 partials with 0.70 rolloff, odd-weighted, 22 cent detune, `tanh` drive 2.8, pulse amplitude modulation and pulse-gated noise. |
| Muscle / low | 36 Hz idle and 128 Hz top, strong 0.50 sub-octave, dark 1.45 rolloff, low-band noise, pulse amplitude modulation and 4.2 kHz output lowpass. |
| Exotic / smooth | Seven even-weighted partials, 1.55 rolloff, gentle 8 cent chorus detune, slow vibrato and a soft 7.6 kHz output lowpass. |

## Measured technical results

All values are from the independent decoder in `check_engine_loops.py`.
Peak is sample peak, not true peak. RMS is dBFS, not LUFS.

| File | Family | Variant | Peak dBFS | RMS dBFS | DC | Centroid Hz | Dominant Hz | Crest | Seam step | Seam second diff |
| --- | --- | --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `engine_light_high_rev_idle.wav` | light_high_rev | idle | -1.50 | -10.87 | -6.14e-08 | 575.8 | 90.8 | 2.94 | 0.06876 | 0.20908 |
| `engine_light_high_rev_load.wav` | light_high_rev | load | -1.50 | -11.96 | -2.16e-08 | 2032.6 | 401.4 | 3.33 | -0.07834 | 0.24313 |
| `engine_light_high_rev_coast.wav` | light_high_rev | coast | -1.50 | -10.59 | -1.27e-08 | 637.3 | 193.4 | 2.85 | -0.03439 | 0.18219 |
| `engine_rally_raspy_idle.wav` | rally_raspy | idle | -1.50 | -11.79 | -1.08e-08 | 668.2 | 58.6 | 3.27 | 0.10614 | 0.15228 |
| `engine_rally_raspy_load.wav` | rally_raspy | load | -1.50 | -11.72 | -1.14e-08 | 1057.4 | 225.6 | 3.24 | 0.06360 | 0.19461 |
| `engine_rally_raspy_coast.wav` | rally_raspy | coast | -1.50 | -13.64 | 2.83e-08 | 694.3 | 108.4 | 4.04 | 0.02377 | 0.10333 |
| `engine_muscle_low_idle.wav` | muscle_low | idle | -1.50 | -7.59 | -1.37e-08 | 52.4 | 35.2 | 2.02 | 0.01337 | 0.02411 |
| `engine_muscle_low_load.wav` | muscle_low | load | -1.50 | -9.60 | 3.66e-08 | 131.5 | 85.0 | 2.54 | 0.01282 | 0.00830 |
| `engine_muscle_low_coast.wav` | muscle_low | coast | -1.50 | -9.26 | 2.42e-08 | 57.7 | 52.7 | 2.44 | 0.01132 | 0.01358 |
| `engine_exotic_smooth_idle.wav` | exotic_smooth | idle | -1.50 | -9.19 | 1.81e-08 | 250.0 | 35.2 | 2.43 | 0.05908 | 0.00751 |
| `engine_exotic_smooth_load.wav` | exotic_smooth | load | -1.50 | -10.45 | 2.23e-08 | 313.3 | 234.4 | 2.80 | -0.03650 | 0.02997 |
| `engine_exotic_smooth_coast.wav` | exotic_smooth | coast | -1.50 | -8.78 | -3.43e-08 | 267.6 | 70.3 | 2.31 | 0.03372 | 0.05646 |

The seam gate compares the wrapped one-sample step and its second difference
against the largest interior step and second difference with a 1.25 factor and
0.0005 tolerance. All twelve loops passed.

## Family distinctness

Features are log centroid, log dominant frequency, low-band ratio, high-band
ratio, crest factor and spectral flatness, normalized across all twelve loops.
Per-loop nearest-centroid assignments are diagnostic only because idle, load and
coast intentionally span a wide pitch range inside a family. The gate requires
the minimum pairwise family-centroid distance to reach 1.0 and the minimum
within-family variant distance to reach 0.015.

| Family pair | Centroid distance |
| --- | ---: |
| `exotic_smooth` / `light_high_rev` | 2.476 |
| `exotic_smooth` / `muscle_low` | 2.500 |
| `exotic_smooth` / `rally_raspy` | 2.477 |
| `light_high_rev` / `muscle_low` | 4.563 |
| `light_high_rev` / `rally_raspy` | 1.358 |
| `muscle_low` / `rally_raspy` | 4.501 |

| Family | Minimum within-family variant distance |
| --- | ---: |
| `exotic_smooth` | 1.144 |
| `light_high_rev` | 1.048 |
| `muscle_low` | 1.149 |
| `rally_raspy` | 1.843 |

Two diagnostic misclassifications remain: `engine_light_high_rev_idle.wav` is
nearest the exotic centroid, and `engine_rally_raspy_load.wav` is nearest the
light centroid. They are reported for review and are not treated as gate
failures because the family-centroid separation and within-family variation
checks pass.

## Limitations

- No human or capable independent listener has approved these candidates.
  Timbre, comfort, rasp character, smoothness and family recognizability remain
  perceptual questions.
- No Godot decoder, runtime loop, seek behavior, compressed encoding, bus
  routing, four-player mix or in-engine gain staging was tested.
- RMS is not LUFS, and sample peak is not true peak. No loudness or intersample
  peak claim is made.
- The seam checks are numerical continuity gates, not audible-click guarantees.
- The recipes use a small additive oscillator vocabulary with waveshaping and
  filtered noise, not a full production synth engine.
- Byte-identical regeneration is demonstrated on the tested macOS/Python host.
  Other hosts may differ in libm transcendental results, so cross-host byte
  equivalence is not claimed.
- Rights remain a candidate for later CC0 dedication. The manifest does not
  resolve provenance gate OI-02 or establish third-party-rights clearance.
- M5 acceptance is not claimed.
