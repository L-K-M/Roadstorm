# Course drift zones lab

Bounded prerequisite for live style scoring. `src/course/course_drift_zones.gd`
resolves a separate versioned policy against an already validated
`RoadSourceDocument` and `RoadArcSampler.Table`. It does not mutate either.

`CourseDriftZones.resolve(road, table, config)` returns typed read-only `Zone`
records and a policy with `lookup(station) -> Zone` (or `null`). Station spans
use the table's authoritative ordered `span_tables` section mapping. Lookup is
inclusive at `start_s`, exclusive at `end_s`, and wraps modulo closed-course
length. Nonfinite stations return `null`; untagged sections never fall back to
an inferred bend.

Configuration names stable road section IDs and fractions within each section,
not copied stations. Resolution rejects unknown keys/sections, duplicate turn
IDs, overlapping zones, stale course/revision identities, malformed or nonfinite fractions and
signs, wrong-direction turns, sampled opposite-sign segments, turns below 8
degrees, and spans below 10 m. The minimum heading and distance match
`docs/GAME_DESIGN.md`.

Run:

```sh
tools/course_drift_zones_lab/run_validation.sh
```

The runner verifies Godot `4.7.2.stable.official.ed1daf0bf`, stages a private
frozen copy with private cache, log and temporary paths, imports it with a 60-second
watchdog, runs the validator with a 60-second watchdog, rejects engine errors,
and removes the copy. It uses no shared cache or lock, GUI, install, source
fetch, training or Git mutation. `ROADSTORM_GODOT` may override the engine path;
its version must still match the committed pin.

The validator prints every section's sampled signed heading delta, four Riviera
zone records, and half-open/wrap/untagged checks. It also deliberately rejects
unknown keys, straight sections, mixed/opposite turn requests, wrong signs,
fractional signs, out-of-range and nonfinite fractions, stale revisions,
duplicate IDs, non-object config, and unknown section IDs. A reduced policy
proves omitted bends remain untagged. The committed Riviera road source is
loaded unchanged and its revision/span count are checked.

Sampling uses 0.5 m uniform tables and sums wrapped heading increments from
`forward_tangent` in canonical increasing-station direction. The signed heading
convention is `atan2(tangent.x, -tangent.z)`. Right is positive, like the motor steer command.
