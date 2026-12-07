# J24 route projection and gate laboratory

This headless laboratory checks `src/race/race_route_motion.gd` against the real
Riviera course and a synthetic nearby hairpin/overpass. It does not run a GUI,
physics body, race coordinator, learning path or gameplay benchmark.

## Coordinator API

```gdscript
var config := RaceRouteMotion.Config.new()
config.runoff_m = 2.0          # required declared corridor extension
config.min_height_m = -0.75    # required declared gate height limits
config.max_height_m = 2.5
# Optional exact replacement for road half-width + runoff, keyed by gate index:
# config.limits_by_gate_index[7] = 9.0

var route := RaceRouteMotion.new(progress, config)
var projection := route.project(previous_station_s, accepted_world_position)
var result := route.sweep(
    previous_station_s,
    accepted_segments,          # Array[RaceRouteMotion.AcceptedSegment]
    participant.lap_index,
    participant.next_gate_index
)
```

`AcceptedSegment.make(from, to, motion_kind, start_time_us, end_time_us)` records
one committed world-space path segment. Only `MotionKind.TRAVEL` may emit a
crossing. Corrections, teleports and resets can update local projection
continuity but never earn a gate. Segment times are optional; when supplied,
the signed-plane fraction is converted to an absolute microsecond crossing
time without allocating or inventing segment timing.

`RouteProjection` returns branch-continuous `station_s`, wrapped
`canonical_station_s`, signed `lateral_m` and `height_m`, plus search diagnostics.
`TickResult` returns typed `GateCrossing` values and fails closed on invalid or
over-envelope input. The coordinator must commit these only after accepted Jolt
motion and must still apply RaceState's ordering/lap rules.

## Bounds and cross-sections

The reviewed tick envelope is at most 4 m. The default local station search,
projection distance and accepted-segment cap are each 4 m. A wider recovery
query is intentionally absent. Closed-loop stations remain unwrapped across the
seam, so a forward finish crossing is reported at `lap_length_m`, not station
zero.

`CourseProgress.Gate` authors road width but no exact runoff/height profile.
Therefore `Config.runoff_m`, `min_height_m` and `max_height_m` are mandatory.
The normal span is `gate.width_m / 2 + runoff_m`; an explicit per-gate entry in
`limits_by_gate_index` replaces that half-width when an exact profile exists.
Missing limits are refused rather than silently treated as a centreline gate.

## Gate planes and the station check

A crossing is the forward crossing of the gate's plane inside that
cross-section, by a segment whose projected stations reach the gate's station.
`CourseProgress` poses a gate at its nearest frame; a gate between frames gets
its plane interpolated at its own station, where RaceState, RaceRules and the
kinematic backend place it. The station check allows
`(half-width + vertical reach) * sin(angle between the plane normal and the
adjacent chords)` plus 1 mm for single-precision rounding, the most a point of
the cross-section on the plane can project away from the gate's station, and
accepts a segment whose station does not advance (outside a bend, every point
between two chord normals projects onto the shared sample). The
`off_frame_gate_station_plane` and `bend_gate_wedge_and_tilted_plane` cases
cover the three ways a legal crossing used to be refused; all three left Jolt
cars resetting for a missed gate (2026-12-07 Jolt defects evidence).

## Validation

Run from a private `git archive` snapshot with the pinned Godot 4.7.2 binary and
private cache directories:

```sh
GODOT_BIN=/absolute/path/to/Godot tools/race_route_lab/run_validation.sh
```

The runner verifies the engine version and SHA-256, imports and scans the private
snapshot, and rejects engine errors. The deliberate nonzero control is:

```sh
Godot --headless --fixed-fps 60 --path "$SNAPSHOT" \
  --script res://tools/race_route_lab/route_lab_entry.gd -- \
  --fail-case=riviera_forward_and_time
# expected exit 1 with deliberate failure control in the log
```
