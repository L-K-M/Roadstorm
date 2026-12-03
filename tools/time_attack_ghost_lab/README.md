# Time Attack ghost transform laboratory

This laboratory validates the pure ghost format and one-slot playback component
in a fresh minimal project under `work/tmp/`. The runner imports the
ghost scripts and lab, runs the validator and deliberate failure control, and
removes the project and cache.

Run:

```sh
tools/time_attack_ghost_lab/run_validation.sh
```

`ROADSTORM_GODOT` may override the pinned editor path. The runner requires
Godot `4.7.2.stable.official.ed1daf0bf` and bounds each engine call to 120
seconds. Exit 0 requires all validator checks to pass, no engine errors,
failure-probe exit 3 with one deliberate failed check, unchanged source hashes,
and verified private cleanup.

## Component API

```gdscript
var captured := TimeAttackGhost.capture(identity, start_frame, transforms)
var bytes: PackedByteArray = captured["bytes"]
var decoded := TimeAttackGhost.deserialize(bytes)

var playback := TimeAttackGhostPlayback.new()
var selected := playback.select_ghost(bytes, current_identity, 0)
var sampled := playback.sample_at_frame(frame_value, 0)
var pose: Transform3D = sampled["transform"]
```

`identity` contains exactly `mode`, `course_id`, `course_revision`, `car_id`,
`configuration`, `configuration_hash`, `assists`, `handling_revision`, and
`engine_revision`. This binds the course, car, stock/garage loadout,
configuration hash, assists, and all three compatibility revisions. `mode` is
`time_attack`; `configuration` is `stock` or `garage`.

`transforms` is an array of at least two and at most 6,000 committed
`Transform3D` values. Frames are consecutive from `start_frame`. Each sample
stores a finite bounded origin and a normalized orientation quaternion. Scale
and shear are rejected rather than silently changing the ghost pose.

Playback supports one ghost in slot 0. A valid ghost whose identity differs
from the current run is ignored and clears any prior selection, so stale data
cannot remain visible. Corrupt bytes are explicit refusals and leave the prior
selection unchanged. Sampling interpolates position and shortest-arc
orientation, clamps outside the captured interval, and reports `visible=false`
when no compatible ghost is selected.

## Persistence format

Schema `roadstorm.time_attack_ghost.v1` uses deterministic little-endian bytes:

| Field | Encoding |
| --- | --- |
| Magic | 8 ASCII bytes `RSTAGH01` |
| Version | unsigned 32-bit integer, currently 1 |
| Tick rate | unsigned 32-bit integer, currently 20 |
| Identity field count | unsigned 32-bit integer, currently 9 |
| Identity | fixed field order; each field is a 32-bit UTF-8 byte length followed by those bytes |
| Start frame | unsigned 32-bit integer |
| Frame count | unsigned 32-bit integer |
| Each sample | 32-bit frame, 64-bit microseconds, three 32-bit origin floats, four 32-bit quaternion floats |
| Digest | 32 SHA-256 bytes over every preceding byte |

Sample times use exact integer conversion:
`time_us = frame * 50_000`. Decoding requires consecutive frames,
matching times, exact lengths, canonical re-encoding, finite coordinates,
normalized orientations, and a matching digest. The digest detects accidental
corruption; it is not a tamper-proof competition claim.

Bounds are 6,000 frames, 1 MiB serialized bytes, frame numbers through
1,728,000 (24 hours at 20 Hz), identity fields through 200 UTF-8 bytes without
control characters, and coordinates within +/-1,000,000 metres.

## Scope limits

The components own no scene, physics body, collision query, race rule, timer,
reward, profile write, asset, network, or progression state. They do not use
`ProfileSession`. This slice does not wire ghost capture into a live Time Attack
session, select a persisted best, render a ghost, or claim gameplay, visual,
platform, or full-project CI verification.
