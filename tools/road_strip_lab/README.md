# Provisional driving-strip laboratory

`RoadStripBaker` consumes an accepted `RoadTransportFrame.FrameTable` and
builds chunked `ArrayMesh` driving surfaces with matching one-sided
`ConcavePolygonShape3D` collision. `bake_open_strip()` lays out an OPEN table
between every adjacent frame pair; `bake_closed_strip()` lays a closed table's
unique rows out once around the loop with the seam pair's closure row shared.
Each row has left/right vertices and UVs `(0 or 1, station_m)`. Segment
metadata owns `[s_i, s_{i+1})` and carries the preceding frame's section and
surface IDs. Adjacent chunks copy the shared row bit-exactly. Clockwise front
faces and explicit up normals make the road top visible to a
back-face-culling material and support a vehicle from above.

A bit-exact shared row is still the outer edge of two separate one-sided
concave shapes, and Jolt can miss a ray that lands exactly on that edge. The
baker can append a collision-only sliver quad beyond an interior chunk
boundary: a translated copy of the boundary row, extrapolated along the
chunk's adjacent validated segment by at most 1 mm and capped at 25% of the
shorter adjacent segment. The visible mesh, UVs, metadata and bake vertex and
triangle counts are unchanged; the shape's face soup keeps every visual
triangle as an exact prefix and adds the sliver faces after it. The lab
asserts that prefix, the bounded outward translation, the clockwise winding of
every sliver triangle, and support at the exact shared-row pose.

The main fixture uses three synthetic OPEN frames and chunk size one. It checks
two real mesh/shape chunks, 4 vertices and 2 triangles per chunk, vertex and
UV seams, ordered metadata, structured refusals, and downward Jolt rays with
`hit_back_faces=false` against the actual one-sided collision shapes,
including a ray on the exact shared boundary row.

The closed case builds the committed rounded non-planar closed fixture through
the real `RoadSourceDocument -> RoadArcSampler ->
RoadTransportFrame.build_closed_frame_table() -> RoadStripBaker.bake_closed_strip()`
path at 8 m spacing. It asserts the open baker still refuses the closed table
with `closed_loop_unsupported`, the closed baker refuses an open table with
`not_closed` and a closed table whose seam pair does not coincide with
`closure_mismatch`, and the closed bake reports one segment per unique row with
a cyclic shared-boundary count. At chunk size one every chunk is one segment, the
first and last chunks share the closure row bit-exactly, and every chunk
boundary including the closure boundary adds the same two collision-only
sliver quads (visual prefix, fresh translated boundary rows, millimetre band,
clockwise winding). The single-chunk control has no sliver. A real downward
Jolt ray on the closure row at three lateral fractions lands on the strip top
and reads a legal upward surface. The headless pinned-Godot 4.7.2 candidate
passed **9 cases/761 checks**; `failure_probe.gd` made one deliberate assertion
fail and exited **3**.

The collision-seam invariants the lab asserts are: the visual triangles are an
exact prefix of the collision face soup, one sliver quad per interior boundary,
finite clockwise non-degenerate sliver triangles, translated boundary rows, each
new vertex within the millimetre band and outward past its chunk boundary, and
each displacement within the 1 mm maximum and at or above the 0.1 mm floor.
Two asymmetric fixtures measure both sides of the seam. A 2 mm adjacent
chord caps both extensions at 0.5 mm. A 0.2 mm chord puts both extensions
below the floor and the bake leaves only the visual triangles. The expected
limits are independent of the baker constants.

Run from a private plain source archive with the publisher-pinned Godot editor:

```sh
godot --headless --path <private-project> --import
godot --headless --fixed-fps 60 --path <private-project> \
  --script res://tools/road_strip_lab/validate_road_strip_lab.gd
godot --headless --fixed-fps 60 --path <private-project> \
  --script res://tools/road_strip_lab/failure_probe.gd
```

Serialize engine calls on `work/agents/coordinator/godot-test.lock`, give each
call a 120-second watchdog, and inspect `SCRIPT ERROR`/`ERROR` and the
`ROAD_STRIP_LAB_SUMMARY` line. Godot can exit zero after a script error.

Separate private pipeline probes used the committed road-source, arc and frame
components with the OPEN straight, banked bend and rapid-grade fixtures; all
three baked with chunk size two and matching mesh/metadata vertex counts. A
before/after physical probe established the source correction: the old one
segment metadata said 3 vertices for a 4-vertex mesh, and its road-top
downward ray missed; the corrected source reports 4 and the one-sided ray
hits. Those ignored probes are evidence, not part of this tracked lab.

This is a driving strip only, open and closed. It has no shoulders, barriers,
material assignment, thickness, scene integration, course clearance or car
drivability test, and does not close M2.1. The closed case measures the
closure seam's collision support only; it is not a closed-course validation.
