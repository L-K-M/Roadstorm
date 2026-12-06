# M3.4 AudioDirector backend playback laboratory

Pinned-Godot headless evidence for `src/audio/audio_mix_player.gd`. The adapter
owns 16 real nonpositional `AudioStreamPlayer` nodes and consumes committed
`AudioDirector` targets. The Dummy audio driver proves node, stream, token and
play/stop/pause state only. It does not prove audible output or mix quality.

## Run

```sh
tools/audio_mix_playback_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --private-dir work/agents/<job-id>/private/audio_mix_playback_lab \
  --log work/agents/<job-id>/logs/audio-mix-playback-main.log \
  --timeout 180 --overall-timeout 300
```

The runner verifies the pinned engine string, stages an isolated rsync/tar copy
excluding `.git`, `.godot`, `work`, CI output and Python caches, and uses private
XDG/TMP/cache/config/data directories. Import and both validator runs are
bounded by 180-second watchdogs and one 300-second outer deadline. Both validator
runs pass `--headless --audio-driver Dummy --fixed-fps 60`; the validator exits 2
if the driver is not Dummy. Scratch is removed unless `KEEP_SCRATCH=1`.

Exit 0 requires all checks to pass, `CHECKS_FAILED=0`, no engine/script errors,
and a nonzero deliberate-failure run reporting `"pass":false`. The deliberate
case observes 16 real children and then asserts zero, exiting 3.

## Component contract

- Add `AudioMixPlayer` to the scene tree, configure the caller-owned director,
  then call `setup(director, assignments)`. Setup requires exactly 16 actual
  `AudioStream` instances with finite positive lengths, ordered by stream token.
  Tokens are `car_id * 2 + kind`: even tokens are engines, odd tokens are tires.
- `create_reference_streams()` is a setup-only convenience that renders one
  engine and one tire loop through `VehicleFeedbackSynth` and shares those two
  `AudioStreamWAV` resources across eight pairs. Production callers may instead
  supply 16 validated assets. The component never synthesizes during `apply()`.
- Setup validates the complete director target set before creating children.
  Invalid setup creates no players and can be retried. Completed setup is
  idempotent. The node must be inside the tree.
- The caller performs `director.update(listener, cars)` and checks its result,
  then calls `apply()`. A refused director update leaves the committed targets
  unchanged. `apply()` also revalidates all 32 slots before touching playback,
  protecting against accidental writes to the director's read-only targets.
- Player index is `stream_token`, not rank slot. A rank permutation stops retired
  tokens before starting newly admitted tokens, never exceeding the 16-voice
  reservation. Unadmitted tokens never start. All 16 player and stream identities
  remain fixed during playback.
- Gain uses the director's bounded `volume_db`; pitch uses `pitch_scale`.
  Pause/mute retains admission and uses `stream_paused`; resume restarts voices
  that were admitted while suspended. Godot's Dummy backend reports suspended
  players as not `playing` even though their admission is retained.
- `apply()` uses fixed preallocated arrays and scalars. It creates no containers,
  players or streams. Stream replacement and player creation occur only during
  setup/re-setup.
- `teardown()` stops and frees exactly this adapter's players and drops its stream
  references. It does not tear down the caller's director. Repeated teardown and
  re-setup are supported.
- J22: `setup(director, assignments, engine_voices)` optionally takes one
  `EngineFamilyBank.CarVoice` (or null) per car. A car with a family gets an
  `AudioStreamPolyphonic` engine player that plays at most the target's
  `streams` allowance (one or two) of its idle, load and coast loops, chosen and
  crossfaded from the committed speed and throttle; others keep the assigned
  stream. After each commit the adapter reports the streams it holds to the
  director (`set_live_stream_count`), whose headroom figures use that count.
  This lab exercises only the two-argument form;
  `tests/audio/test_engine_families.gd` covers the layered form.

The adapter consumes 16 of the documented global 32 voices at full participation,
leaving 16 for other audio. The director's 16-voice vehicle budget counts
streams, so a layered engine's second layer is part of it, not extra. The
adapter does not allocate or enforce the external reservation, route buses,
pan, compress, virtualize or manage playheads across stream-token changes.

## Validation cases

| Case | Coverage |
| --- | --- |
| `setup_and_streams` | Invalid arrays/streams create no nodes; exactly 16 real player children; 16 assigned WAV streams; format, rate, looping and Dummy play flags; idempotence |
| `token_mapping` | All eight engine/tire tokens map to the correct car/kind; exact director dB and pitch (within float32 tolerance); 16 global headroom |
| `admission_changes` | Five-voice budget; no unadmitted start; priority reversal remaps tokens on fixed player identities; empty and restored admission |
| `pause_mute` | Pause, repeat apply, unpause, mute, paused setup and resume; silent bounded dB and retained node identities |
| `atomic_refusals` | Invalid director update plus invalid/duplicate committed tokens and nonfinite/out-of-range values preserve a complete backend fingerprint |
| `steady_state` | 1000 changing updates with stable engine object/orphan counts, 16 player identities, 16 stream identities and playing voices |
| `teardown_reset` | Paused/muted teardown, zero children, freed instance IDs, retained caller director, repeated teardown and fresh re-setup |

The lab waits one scene frame and 50 ms after playback transitions because the
Dummy server exposes commands asynchronously under `--fixed-fps`. The steady
loop itself has no waits or introspection snapshots.

## Limits

These results do not establish audible output, timbre, mix balance, comfort,
speaker/hardware playback, bus routing, stereo placement, four-player
presentation, frame-time performance or M3 acceptance. Object-count stability is
an engine monitor observation, not a CPU allocation-profiler proof. Source peak
safety remains the director's stated assumption. Godot 4.7.2's Dummy backend can
print ObjectDB leak warnings at process exit after WAV playback; the existing
one-car playback lab reproduces that engine warning too. This lab separately
checks zero orphan nodes and stable object counts during steady playback.
