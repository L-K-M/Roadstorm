# M5.4 original race-theme candidate evidence

Date: 2026-12-03. Scope: one original 60-second symbolic composition, deterministic
PCM render and standard-library technical checks. This record does not claim
listening approval, in-game mix quality or M5 acceptance. No Git mutation,
external creative input, generation service, sample or soundfont was used.

## Authored source and form

`tools/music_lab/race_theme_score.json` contains 671 note events at 120 BPM in
4/4, spanning 30 bars / 60 seconds. Its original D-major lead motif uses a
four-bar rising/held/descending cycle over D, A, Bm and G harmony. Seven roles
cover lead, pad, bass, kick, snare, hat and bell. Arrangement sections are:

| Section | Bars | Seconds |
| --- | --- | --- |
| Intro | 0–7 | 0–16 |
| Main | 8–19 | 16–40 |
| Contrasting bell-led break | 20–23 | 40–48 |
| Final return | 24–29 | 48–60 |

No named soundtrack was used as a composition model. The title is a working
candidate title, not a cleared final branding decision.

## Artifact identity at passing run

| File | SHA-256 |
| --- | --- |
| `assets/audio/race_theme_candidate.wav` | `7e8367391e0a8c7f119c0a5789f381d0688e3fa1eddc9534e7e57bbc2925d841` |
| `assets/audio/race_theme_manifest.json` | `6a956c4c197483b0f7b2f3a76fec99a3bd3b227d4d4f02af9c03126ab4a35810` |
| `tools/music_lab/race_theme_score.json` | `da43f5a4984f510342748e5418f3d563213469ac4693323a0ee1cc5ffa1ce0ff` |
| `tools/music_lab/render_music.py` | `8ae30d3ebb6ed0b11d878e40780ce77c2535ff68bcbf943ce085bf09ad5abdde` |
| `tools/music_lab/check_music.py` | `05280e60ff8a4edc1d4877345105ae26e5c54ed01de21928b043e52e57a8e2be` |
| `tools/music_lab/run_validation.sh` | `707a81986087ea12e89af02e6a2ac8d4f1f5974ed6ce7e16e533c7f295e816ab` |
| `tools/music_lab/README.md` | `f206583943d61deaf7dac3de1604a8ece0886c5977d14eca6ce957ed48ed66c8` |

The WAV is 11,520,064 bytes. The manifest's canonical content hash (excluding
its self-hash field) is
`3d33a8ac1c564ac6d074b9c9ab2e8307a3724455f6a3933529eeab1b2568a4a4`.
`check_music.py` verifies all five source hashes, that content hash and the WAV
hash before decoding PCM. The table also records the manifest file's own byte
hash; the renderer does not include a self-referential entry in `source_hashes`.
The manifest records unknown provider/model metadata explicitly rather than
inventing it.

## Post-review metadata correction

The first committed manifest wrote the byte sample width (`SAMPLE_WIDTH = 2`)
into `technical.bits_per_sample` and `technical_results.bits_per_sample`. The
renderer now derives `BITS_PER_SAMPLE = SAMPLE_WIDTH * 8`, asserts it is 16, and
`render_music.py`/`check_music.py` reject a manifest whose bit-depth fields are
not 16. The nested manifest was regenerated and the WAV stayed byte-identical
(`7e836739...`). The registry entry now also records the passing pinned-Godot
import/loop lab (47 checks, 0 failed) and refreshed source hashes.

## Exact final commands and results

Run from the repository root with Python 3.15.2:

```sh
tools/music_lab/run_validation.sh \
  --private-dir work/agents/0de970cd-cd26-44e3-9ded-f478d5f3fe60/private/final2 \
  --log work/agents/0de970cd-cd26-44e3-9ded-f478d5f3fe60/logs/final-runner.log \
  --timeout 120 --overall-timeout 300
```

Exit status: 0. The runner copied only the owned source/asset files into a fresh
directory under ignored `work/`, rendered twice, compared the WAVs with `cmp`,
ran the technical check and required the deliberate-failure proof. Final lines:

```text
CHECKS_TOTAL=1 CHECKS_FAILED=0
INTENTIONAL_FAILURE_PROOF {"checks": 5, "detected": 5, ... "pass": true}
CHECKS_TOTAL=5 CHECKS_FAILED=0
[music-lab] PASS (isolated project: .../private/final2)
```

The live owned artifacts were then regenerated from the identical final sources
and independently checked:

```sh
python3 tools/music_lab/render_music.py \
  --repeat-to work/agents/0de970cd-cd26-44e3-9ded-f478d5f3fe60/previews/final-repeat.wav
python3 tools/music_lab/check_music.py
cmp assets/audio/race_theme_candidate.wav \
  work/agents/0de970cd-cd26-44e3-9ded-f478d5f3fe60/previews/final-repeat.wav
```

All exited 0. `repeat_byte_identical` was `true`; `cmp` produced no output.
Shell syntax and Python compilation checks also passed:

```sh
sh -n tools/music_lab/run_validation.sh
python3 -m py_compile tools/music_lab/render_music.py tools/music_lab/check_music.py
```

## Technical measurements

| Measurement | Result | Gate |
| --- | --- | --- |
| Frames / duration | 2,880,000 / 60.0 s | exact |
| Format | 48,000 Hz, stereo, 16-bit PCM | exact |
| Finite decoded samples | true | required |
| Sample peak | -1.500263 dBFS | <= -1 dBFS |
| RMS | -18.189532 dBFS | reported, not LUFS |
| DC left / right | `7.9473e-10` / `3.7405e-9` | magnitude <= 0.001 |
| Boundary sample step L / R | `0.00042725` / `0.00012207` | <= 0.01 |
| Boundary derivative L / R | `0.00022888` / `0.00007629` | <= 0.005 |
| Repeat WAV | byte-identical | required |

RMS is an unweighted full-scale RMS measurement, **not integrated LUFS**. Sample
peak is **not true peak**. No LUFS, K-weighting or intersample-peak claim is made.

## Loop method and failure proof

Events are accumulated on a circular 60-second buffer; note releases crossing
the boundary wrap to the beginning. Envelopes reach zero at their own event
boundaries. Constant per-channel mean removal and uniform gain normalization
preserve boundary slope. There is no loop fade. The derivative check compares
the boundary sample step to the centered one-sample slope of neighboring
interior samples, then divides by two.

Five deliberate defects were introduced one at a time in the failure probe:
61-second score, excessive boundary step, excessive boundary derivative,
-0.5 dBFS peak, and a tampered manifest hash. All five were rejected with
specific reasons and the proof reported `"pass": true`. A broken checker that
fails to detect any probe makes the proof fail and the runner exit nonzero.

## Pinned-Godot isolated import and playback check

Date: 2026-12-03. Scope: a lab-only import of the committed WAV in a private
staged Godot project, with uncompressed 16-bit PCM and a full-duration forward
loop. This record does not claim audible output, in-game integration or M5
acceptance. The WAV and score were not altered; their SHA-256 values remain the
ones in the artifact table above.

The new lab files are not part of the Python manifest source-hash set:

| File | SHA-256 |
| --- | --- |
| `tools/music_lab/verify_godot_import.gd` | `9df6091dc37e3e42087e0d62a3d1949a25a7caad2887defbffb652e0b1deb175` |
| `tools/music_lab/run_godot_validation.sh` | `ecf83f7d47731a96088410519a59d5823d2f150772861019821f87db85801393` |
| `tools/music_lab/GODOT_IMPORT.md` | `e398e970903dfc0de1c3ccc33e02ed118aebb5e4248db881a170a488091c8848` |

Exact command, run from the repository root:

```sh
tools/music_lab/run_godot_validation.sh \
  --private-dir work/agents/70a0df4b-6f68-406e-bf82-c8fc93311a07/private/godot-final4 \
  --log work/agents/70a0df4b-6f68-406e-bf82-c8fc93311a07/logs/godot-runner4.log \
  --timeout 180 --overall-timeout 300
```

Exit status: 0. The engine was `4.7.2.stable.official.ed1daf0bf`; every Godot
invocation used the Dummy audio driver and private XDG cache/temporary
directories. Final result lines:

```text
CHECKS_TOTAL=47 CHECKS_FAILED=0
INTENTIONAL_FAILURE_PROOF {..., "pass":false}
[music-godot] PASS (isolated project: .../private/godot-final4)
```

The validator imported the real WAV after writing a lab-only `.wav.import`
sidecar in the private copy that forces `compress/mode=0`, forward loop mode,
loop begin 0 and loop end 2,880,000. Measurements:

| Measurement | Result | Gate |
| --- | --- | --- |
| Resource type | `AudioStreamWAV` | required |
| Format | 16-bit PCM (`format=1`) | required |
| Sample rate / layout | 48,000 Hz / stereo | exact |
| Duration / frames | 60.0 s / 2,880,000 | exact |
| Decoded samples | 5,760,000 | exact |
| Nonfinite samples | 0 | required |
| PCM data bytes | 11,520,000 | exact |
| Source WAV SHA-256 | `7e8367391e0a8c7f119c0a5789f381d0688e3fa1eddc9534e7e57bbc2925d841` | required |
| Source data-chunk SHA-256 | `5e1fa810c506f95ec4710c9b5aeb8cfdf2497177095b68088f372d87abb225a7` | required |
| Imported PCM SHA-256 | `5e1fa810c506f95ec4710c9b5aeb8cfdf2497177095b68088f372d87abb225a7` | matches source |
| Decoded peak / RMS | -1.500263 dBFS / -18.189532 dBFS | peak <= 1.0 |
| Imported loop | forward, frames `0..2880000` | exact |
| Configured interior loop | frames `48000..2832000` | exact |
| Dummy play/stop flag | observed | dummy driver only |

The imported PCM hash matching the source data-chunk hash shows the
uncompressed import preserved the committed samples. The loop case also
reconfigured a duplicate to an interior region and restored the full region.
The Dummy driver leaves playback objects for process exit and prints a known
ObjectDB leak warning; playback uses a lab-created equivalent stream so the
cached import resource is not pinned and no ERROR-level engine diagnostic is
emitted.

The existing deterministic/technical suite was rerun unchanged in the same
session:

```sh
tools/music_lab/run_validation.sh \
  --private-dir work/agents/70a0df4b-6f68-406e-bf82-c8fc93311a07/private/music-final \
  --log work/agents/70a0df4b-6f68-406e-bf82-c8fc93311a07/logs/music-final-runner.log \
  --timeout 120 --overall-timeout 300
```

Exit status: 0; `CHECKS_TOTAL=1 CHECKS_FAILED=0`;
`INTENTIONAL_FAILURE_PROOF` reported five of five defects detected with
`"pass": true`; the repeat WAV was byte-identical. Shell syntax checks passed
for both runners. Retained logs for this extension are under
`work/agents/70a0df4b-6f68-406e-bf82-c8fc93311a07/logs/`; the private staged
projects are under the matching `private/` directory.

## Retained diagnostics

All paths below are under ignored `work/agents/0de970cd-cd26-44e3-9ded-f478d5f3fe60/`:

- `logs/final-runner.log`, `logs/final-console.log`: final isolated run.
- `logs/final-render.log`, `logs/final-check.log`: live artifact render/check.
- `previews/final-repeat.wav`: byte-identical repeat preview.
- `private/final2/`: isolated sources, rendered assets and repeat WAV.

Earlier diagnostic logs/stages are development debris and are not passing
evidence. The bounded runner does not clean its retained diagnostics
automatically; remove them when no longer needed.

## Limits and open gates

- No capable independent listener or human has heard and approved this file.
  Musical quality, balance, fatigue and audible seam quality remain open.
- A pinned-Godot lab import and Dummy-driver play/stop check is recorded above.
  No default compressed-import decoder cost, runtime loop seek or seam
  audibility, in-game voice/bus test or four-player mix was performed.
- The technical peak ceiling is sample peak only; true peak is unmeasured.
- The synthesis is intentionally small: additive oscillators, simple envelopes
  and filtered seeded noise. It is a candidate, not a final production master.
- CC0 is the intended project license, but the manifest marks this as a
  candidate for later dedication. Provenance OI-02 and release rights gates
  remain open; this record is not a third-party-rights warranty.
- No `assets/manifest.json` edit was made because that file was outside owned
  paths. Runtime asset registration, notices and release inclusion remain for
  the coordinator after review.
- No independent checkpoint review was performed by this worker.
