# M3.4/M3.5 bounded eight-car audio director laboratory

Headless technical evidence for `src/audio/audio_director.gd`. This is a pure
GDScript mix-target component, not a Godot audio player, a synthesis benchmark,
an audible-quality review or M3 acceptance.

## Run

```sh
tools/audio_mix_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --private-dir work/agents/<job-id>/private/audio_mix_lab \
  --log work/agents/<job-id>/logs/audio-mix-main.log \
  --timeout 180 --overall-timeout 300
```

The runner follows `tools/audio_playback_lab/run_validation.sh`: pinned engine
version check, isolated rsync/tar source stage excluding `.git`, `.godot` and
`work`, private XDG/TMP/cache/config/data directories, headless import, bounded
validator, engine-error gate, `CHECKS_FAILED=0` gate and a second bounded run of
`--case=intentional_failure`. Each engine call has a watchdog (default 180 s,
capped 180 s); the whole run shares a 300 s deadline (capped 300 s). Scratch is
removed unless `KEEP_SCRATCH=1`. The deliberate probe exits 3 after a distinctive
`AUDIO_MIX_FAILURE_PROOF` with `"pass":false`.

## Component contract

- `setup(listener, cars, voice_budget=16)` is explicit and idempotent. It
  validates exactly eight actual `ListenerRecord`/`CarMixRecord` instances,
  unique IDs 0..7, finite bounded positions, nonzero finite listener forward,
  speed within +/-1000 m/s, slip within +/-360 degrees, throttle in [0,1], and
  engine/tire input gains in [0, 1e6]. No caller record is retained or modified.
- `update(listener, cars)` validates every entry before committing anything.
  A refusal records `get_last_error()` and preserves all 32 voice targets,
  limiter state, revision and admission counters. The complete eight-car array
  is always required; silence is expressed with request flags false.
- Full participation admits eight engine and eight tire voices. The director
  never admits more than 16, retaining the documented global 32-voice ceiling
  and 16 voices for other audio. `get_total_voice_headroom()` is 16 at full
  participation; `get_reserved_other_headroom()` includes any unused configured
  audio pool. `get_unused_slot_count()` reports unused audio slots.
- Optional setup `voice_budget` in [1,16] permits deterministic eviction tests.
  Admission sorts by descending priority, descending attenuated source gain,
  ascending car ID, then engine before tire. Lower-ranked requests are evicted
  and counted. No voice is ever admitted above the configured budget.
- Distance gain is 1 through 10 m, linearly rolling to 0.02 at 80 m and beyond.
  Orientation is `clamp(0.5 + 0.5 * dot(normalized_offset, normalized_forward),
  0.35, 1.0)`: behind 0.35, side 0.5, front 1.0. Position components are bounded
  to +/-1e6 during distance math; finite input records outside that bound are
  refused, not silently clamped.
- Engine level is the committed synth's provisional 0.18 idle level with 0.35
  speed / 0.65 throttle weights. Engine pitch is the 55..240 Hz exponential map
  with 1.25x full-throttle lift. Tire intensity is zero while airborne or below
  3 m/s, with a 2..35 degree smoothstep and full speed reference at 30 m/s.
  These coefficients are provisional, not a frozen audio specification.
- The limiter assumes each admitted source peak is at most 1.0. It sums the
  admitted gains and, only when their sum exceeds 0.89, scales every source by
  the same downward-only factor `0.89 / sum`. No upward gain or hidden clipping
  is possible under the stated source-peak assumption. This is a conservative
  worst-case peak bound, not measured PCM, intersample-peak or perceptual proof.
- Pause and mute set all admitted gains to zero and volume_db to -80 while
  retaining the same 32 target objects, admission, stream tokens and accepted
  input revision. Neither allocates nor starts/stops backend streams.
- Updates use fixed preallocated arrays and scalar selection. They do not
  synthesize, allocate arrays/containers, touch the scene tree or call a
  backend. `get_snapshot()` is the explicitly allocating introspection API.
- `teardown()` clears setup, pause, mute, targets and counters while retaining
  fixed slot objects. Setup can run again. Stream tokens are stable for an
  unchanged priority order but are not playback handles; a backend must manage
  playheads/crossfades when admission changes.

## Validation cases

`deterministic_repeat`, `eight_car_voices`, `priority_eviction`,
`listener_attenuation`, `pause_mute`, `atomic_refusals`, `extreme_limiting`,
`steady_state`, `teardown_reset`, `unsorted_tie_break`.

The lab checks real component behavior, including identical repeated snapshots,
16 active voices and 16 global headroom, a five-voice pool's exact priority
ranking and eleven evictions, independently calculated near/far/behind/side/
extreme attenuation, listener rotation, pause/mute stability and restoration,
complete-output atomicity for malformed records, 16 simultaneous 1e6 gains
bounded to a 0.89 worst-case peak, 1000 steady updates with unchanged engine
object/orphan counts and voice identities, and teardown/re-setup. The deliberate
probe asserts the real 16-voice count is zero and must fail with exit 3.

## Limits

Headless results do not prove audible quality, speaker output, mix balance,
timbre, stereo placement, four-player presentation, frame-time performance,
actual voice consumption by a backend, or M3 acceptance. There is no stream
allocation/start/stop in this component and therefore no resynthesis claim to
test. Backend integration, crossfades, bus routing, compressors, measured PCM
peaks, hardware listening and independent review remain open.
