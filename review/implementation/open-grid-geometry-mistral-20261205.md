# Open-grid geometry review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05.

Independent geometry review before the final normalization correction. Base commit: `08ec77a`. The reviewed source was a private candidate export.

## Review result: no concrete important defects found

I inspected all four areas read-only (no commands run, no edits). The open-grid candidate adds the approach mesh only for open tables; everything else matches git HEAD behavior.

### What I verified

**Mesh triangles (baker `course_scene_baker.gd:1036-1090`, validator `course_scene_instance.gd:454`)**
- Vertices are `[rear_left, rear_right, front_left, front_right]`; `add_quad(0, 1, 3, 2, up)` (line 1074) with `right × forward = +up` takes the `rhs.dot(normal) > 0` branch in `Builder.add_quad` (`course_generator_mesh.gd:327-341`), emitting indices `[0,3,1, 0,2,3]` — exactly what `_validated_open_grid_mesh` requires at line 454. I hand-computed both triangles' geometric normals as `-up`, matching `RoadStripBaker`'s documented convention (cross opposite up, clockwise front = road top). No overlap, no flipped triangles.
- Shoulder ribbon code is byte-identical in logic to HEAD (same `add_quad` calls, HEAD lines 987-988), so no regression there.

**Collision safety**
- Approach node owns `road` collision via a `scene_shape` `ConcavePolygonShape3D` built from the same mesh (`baker:688-690, 1269-1290`); the instance validator re-derives faces from the visible mesh and refuses any mismatch (`course_scene_instance.gd:455-457`, and again in `_attach_collision`). `backface_collision` defaults to false, same one-sided behavior as the strip chunks (which set it explicitly at `road_strip_baker.gd:1251`). The lab's downward-ray case targets a point 2 m behind frame 0, which lies inside the approach span (rear = min slot station − `OPEN_GRID_REAR_MARGIN_M` = −10.4 m with the lab's grid options).

**Nonflat frame geometry / bounds**
- The quad is built in frame-0's own pose (banked `right`/`up` included), at road elevation with no drop — consistent with the road surface. Bounds expand the flat mesh's vertices directly (`baker:1272-1274`), avoiding the zero-thickness AABB pitfall.

**Descriptor validation**
- `_validated_open_grid_mesh` re-derives rear station, seam, width, frame vectors, all four vertices, normals, index topology and the collision shape from authoritative `Progress`, and refuses closed descriptions carrying the node. The lab's tampered-width and swapped-index negative tests exercise exactly these paths.

**Changed closed-course behavior**
- None. `_build_open_grid_approach` returns `{}` when `progress.closed` (`baker:1040-1041`); collision policy falls back to `COLLISION_POLICY`. In `course_progress.gd` the only delta vs HEAD is the additive constant `OPEN_GRID_REAR_MARGIN_M` (line 130); `_check_gates_clear_of_grid` and all grid/closed logic are unchanged from HEAD.

**Lifetime / release**
- Success returns a detached, caller-owned root; refusal paths free allocated nodes via `_free_nodes`. No release blockers for baker-produced descriptions.

### Minor observations (not important)
- `OPEN_GRID_POLICY` (`course_scene_baker.gd:164`) is defined but never referenced.
- In `course_scene_instance.gd:180` (multi-root) and `:193` (nonfinite bounds), only `root` is freed and the remaining allocated nodes leak; both paths are unreachable for baker output because `_validate_tree` enforces exactly one root and the baker enforces finite bounds, but `SceneDescription.make` is public, so a hand-built description could trigger the leak.
- The `_build_shoulder_element` header comment says the frame up is "the triangle geometric normal"; the actual geometric normal is `-up` (the code and call-site comment are correct, and this text exists at HEAD too).

### Unverified risks
I could not execute anything, so runtime claims are inspection-only: the Jolt downward-ray hit, digest determinism across processes, and `CourseLook` binding behavior are asserted by the lab but not observed.
