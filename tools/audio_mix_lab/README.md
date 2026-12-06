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
  audio pool. `get_unused_slot_count()` reports vehicle-budget streams not yet
  reserved.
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
`steady_state`, `teardown_reset`, `unsorted_tie_break`, `multi_listener_layouts`,
`multi_normalization_pan_mono`, `multi_smoothing_admission`, `multi_atomic_ties`,
`multi_steady_warmup`, `limited_transition_capture`.

The lab checks real component behavior, including identical repeated snapshots,
16 active voices and 16 global headroom, a five-voice pool's exact priority
ranking and eleven evictions, independently calculated near/far/behind/side/
extreme attenuation, listener rotation, pause/mute stability and restoration,
complete-output atomicity for malformed records, 16 simultaneous 1e6 gains
bounded to a 0.89 worst-case peak, 1000 steady updates with unchanged engine
object/orphan counts and voice identities, and teardown/re-setup. The deliberate
probe asserts the real 16-voice count is zero and deliberately asserts a real
multi-listener pan as 2.0; both assertions must fail with exit 3.

The J36 cases cover eight cars with four divergent listeners, 1..4 listeners,
slot swaps, independently calculated normalized gain and weighted pan, mono and
collinear-forward fallback, exact 0.125/0.25-second transitions, oversized steps,
new-admission fade-in and transition voice budgets, atomic malformed-input
refusal during a transition, listener and car admission ties, mode exclusivity,
20 warmup updates and 1000 changing steady multi updates without retained-object
or orphan growth. `limited_transition_capture` forces the limiter with a 3.6
unlimited source gain, advances to the independently calculated 0.625 audible
midpoint, then verifies another update and half-step start from that actual
limited midpoint rather than 3.6 or 0.89. It also checks interpolation beneath
pause/mute and token reactivation after slot reordering. The ten original cases
still contribute exactly 554 checks; the new case adds 34, for 917 total.

## J36 multi-listener contract

`MultiListenerMix` contains `listeners: Array[ListenerRecord]` and `mono: bool`.
Each listener has a unique nonnegative `listener_id`; the default `-1` is only
valid for the unchanged single-listener API. `setup_multi(mix, cars,
voice_budget=16)` accepts 1..4 listeners and exactly the same eight validated
cars as `setup`. `update_multi(mix, cars)` and
`advance_multi(delta_seconds)` require multi setup. Single and multi setup/update
are mutually exclusive until `teardown()`. Idempotent setup does not replace an
existing configuration. Invalid mixes, cars, budgets and negative/nonfinite
deltas are refused atomically without changing revision, targets or transition
time.

Listeners are visited in ascending `listener_id` order, never slot order. Each
car's engine/tire attenuation is the arithmetic mean of its per-listener
distance gain times orientation gain. This gives equal listener weights without
host privilege or fourfold loudness. Pan is the attenuation-weighted mean of
`dot(normalized_source_offset, normalized_right)`, where `right =
normalized_forward.cross(Vector3.UP)` and collinear forward uses
`Vector3.RIGHT`. Behind/side status does not add a separate pan term. Pan is
clamped to [-1,1]; mono forces voice and ambience pan to zero immediately while
retaining gains. Summed gains use the unchanged global 0.89 limiter and the same
priority, combined-gain, car-ID, engine-before-tire admission order. Eight cars
still use at most 16 audio voices within the global 32-voice budget.

The existing `get_snapshot()` keys and numeric single-listener behavior are
unchanged. `VoiceTarget.pan` defaults to zero. `get_multi_snapshot()` adds `pan`
to every target, plus `mode`, `mono`, sorted `listeners`, `transition_seconds`
and `ambience`. Ambience has `gain`, `pan`, `listener_id`, `position` and
`forward`, and consumes no voice. Because the API has no independent ambience
source position, relevance is evaluated over every car/listener pair and the
strongest pair supplies this single target. Maximum attenuation wins; exact ties
use lowest listener ID, then exact position and forward lexicographic values.
This is an explicit laboratory interpretation, not a new authored ambience
source or an audible-environment model.

Initial multi setup commits desired gains immediately. An accepted multi update
stores new desired gains/pans/ambience and starts interpolation from the current
committed values. `advance_multi(delta)` is the only clock: updates and wall time
do not advance it. Progress is clamped to 0.25 seconds; 0.125 gives the exact
linear midpoint, 0.25 settles, and oversized deltas do not overshoot. Listener
count, layout, car motion and mono changes use the same interpolation, except
mono pan is always zero. Each call rebuilds admission from desired targets.
Retained stream tokens interpolate by token; newly admitted tokens start at zero
and fade in, while evicted targets disappear immediately with no extra crossfade
voices. Committed gains are captured after global limiter scaling and before
pause/mute zeroing, so a later transition resumes from the actual audible gain.
Inactive tokens have their committed gain and pan cleared, and activity during
capture is keyed by stream token rather than reorderable slot. Repeating the same
desired state remains stable after settling. Pause and mute zero gains but leave
pan inspectable and preserve admitted objects and underlying interpolation state.

## Validation cases

Headless results do not prove audible quality, speaker output, mix balance,
timbre, stereo placement, four-player presentation, frame-time performance,
actual voice consumption by a backend, or M3 acceptance. There is no stream
allocation/start/stop in this component and therefore no resynthesis claim to
test. Backend integration, crossfades, bus routing, compressors, measured PCM
peaks, hardware listening and independent review remain open.
