# Pinned-Godot import and playback check

A bounded, isolated Godot check for the committed 60-second
`assets/audio/race_theme_candidate.wav`. It complements the deterministic
Python renderer and decoder checks; it is not a game integration, listening
approval or M5 acceptance record.

## Files

| Path | Role |
| --- | --- |
| `verify_godot_import.gd` | Headless `SceneTree` validator: imported stream identity, source-data preservation, decoded sample finiteness, loop configuration and dummy-driver play/stop flags |
| `run_godot_validation.sh` | Isolated-copy runner: pin check, lab-only WAV import sidecar, bounded headless import, validator, engine error gates and deliberate-failure proof |

The runner never imports into the live checkout. It stages a private copy under
an ignored `work/` directory, keeps Godot's XDG cache and temporary files in
private directories, and bounds every Godot invocation.

## Run

From the repository root:

```sh
tools/music_lab/run_godot_validation.sh \
  --private-dir work/agents/<job-id>/private/godot \
  --log work/agents/<job-id>/logs/godot.log \
  --timeout 180 --overall-timeout 300
```

The private directory must not already exist. The per-engine timeout is capped
at 180 seconds and the outer deadline at 300 seconds. Use `--case <id>` to run
one case or `--case intentional_failure` to run only the failure proof.

## Import sidecar

Before the headless import, the runner writes a `.wav.import` sidecar only in the
private copy. It forces:

- `compress/mode=0` (uncompressed 16-bit PCM)
- `edit/loop_mode=2` (forward loop)
- `edit/loop_begin=0`
- `edit/loop_end=2880000`

Forcing PCM makes the imported bytes inspectable and lets the validator compare
them with the source WAV data chunk. It is a laboratory setting, not a claim
about the project's eventual compressed-import configuration.

## Cases

- `imported_stream`: `ResourceLoader` finds the WAV, the resource is an
  `AudioStreamWAV`, format is 16-bit PCM, mix rate is 48000 Hz, stereo is true,
  length is 60 seconds, the PCM byte count matches, the source WAV header is
  stereo/48 kHz/16-bit PCM, and the imported PCM SHA-256 matches the source data
  chunk.
- `decoded_pcm`: decodes every signed 16-bit sample, requires 5,760,000 samples,
  zero nonfinite values, nonzero peak and RMS, and normalized peak at or below
  1.0.
- `loop_configuration`: verifies the imported forward loop at frames
  `0..2880000`, duplicates the stream, reconfigures the full loop, checks an
  interior `48000..2832000` region, and restores the full region.
- `dummy_playback`: assigns the imported stream to an `AudioStreamPlayer`, then
  plays and stops a lab-created equivalent stream under the Dummy audio driver.
- `intentional_failure`: always exits nonzero and prints
  `INTENTIONAL_FAILURE_PROOF` with `"pass":false`, proving the harness detects a
  failed check instead of inferring a pass from exit status.

## Limits

- No audible output, musical quality, balance, comfort or speaker playback is
  tested. The Dummy audio driver can report a playing flag but carries no sound.
- The lab-forced PCM import does not test the default compressed import, decoder
  cost or seek behavior.
- Loop points are inspected as configured sample indices. Runtime loop seeking,
  click-free seam audibility and engine scheduling are not tested.
- Godot's dummy driver leaves its playback objects for process exit and prints a
  known ObjectDB leak warning. Playback uses a lab-created equivalent stream so
  the cached import resource is not pinned; no ERROR-level engine diagnostic is
  emitted.
- No bus routing, listener, attenuation, stereo placement, four-player mix or
  in-game integration is exercised.
- Technical import and playback evidence is not listening approval and makes no
  M5 acceptance claim.
