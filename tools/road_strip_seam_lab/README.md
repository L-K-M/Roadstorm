# Road-strip seam support laboratory

Gated regression check for the M2.1 road-strip seam support gap, built on the
measurement that first exposed it. It is not M2.1 acceptance and does not claim
a car falls through or that a car can cross a seam at speed.

Uses the committed banked-bend fixture
`tools/road_frame_lab/fixtures/road_frame_open_banked_bend.json` at 2 m spacing,
built through `RoadSourceDocument -> RoadArcSampler -> RoadTransportFrame ->
RoadStripBaker`. For each bake (`max_segments_per_chunk` 1 and 1024) it
instantiates the real `ConcavePolygonShape3D` chunks under separate `Node3D`
containers, adds one `CharacterBody3D` with the default
`GroundSupportProbe.Config` and matching `BoxShape3D`, and calls the real
`GroundSupportProbe.probe()` at exact interior frame-row poses across lateral
fractions plus a small forward-offset control. All queries are real Jolt rays.
The per-segment configuration also runs with the hull rolled onto the authored
bank, the pose a car would actually hold on that section.

Run from a private plain source archive with the publisher-pinned Godot editor:

```sh
godot --headless --path <private-project> --import --quit-after 1
godot --headless --fixed-fps 60 --path <private-project> \
  --script res://tools/road_strip_seam_lab/validate_road_strip_seam_lab.gd
godot --headless --fixed-fps 60 --path <private-project> --quit-after 1 \
  --script res://tools/road_strip_seam_lab/failure_probe.gd
```

The failure probe awaits physics frames before it reports, so it must not be
given `--quit-after 1`: under that flag it prints nothing and exits 0, which
would read as a pass. Run it without the flag and require a nonzero exit.

The measured outcomes are gated, not only reported. For every configuration the
run fails when a centre ray misses at an exact shared row or when a pose is
classified ungrounded, so the collision-only seam slivers in
`RoadStripBaker` are protected by a regression: the pre-remedy candidate
reported 26 centre misses and 11 ungrounded poses at one segment per chunk,
against zero of each with a single chunk. The per-segment configuration is
measured twice, once world-upright and once with the hull rolled onto the
authored bank, because the footprint spread that can refuse a pose depends on
that attitude.

`failure_probe.gd` is a seam-specific negative control rather than a bare
boolean. It bakes the same fixture at one segment per chunk and runs the real
probe twice: with the chunk collision stage, where every shared-row pose must
be supported, and with no collision stage at all, where every pose must miss.
The deliberate failing assertion at the end makes it exit 3.

On this fixture the car-rolled set is insensitive to the seam: the pre-remedy
baker already reported zero misses there, because a ray along the road normal
does not land on the shared edge the way an oblique world-down ray does. The
world-upright exact-row set is therefore the sensitive gate; the rolled set is
kept for breadth.

Limits: diagnostic baseline only; no car dynamics, no drivability claim, no
scene integration, no closed-loop seam. A measured center-miss gap is reported
as a baseline, not as "seam safe".
The gated numbers cover fixed sample poses on this fixture only; swept
traversal, tight curvature, rapid grade and closed-loop seams are not covered.
