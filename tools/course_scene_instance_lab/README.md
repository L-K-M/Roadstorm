# Course scene instance laboratory

Headless validation for `CourseSceneInstance` against the committed Riviera Run
description. The runner exports a plain frozen `git archive`, overlays only
`src/course/course_scene_instance.gd`, `src/course/course_look.gd`, the
`content/courses/palettes/*.json` documents and this directory, imports with private
cache/home/tmp directories, and runs the validator and deliberate failure probe
under the shared coordinator lock. It never mutates Git or the live `.godot/`.

`CourseSceneInstance.instantiate(description)` returns a detached `Node3D` root
and a deterministic summary, or a structured refusal with no root. The caller
must free the root. Neither the component nor this lab adds it to `SceneTree`,
so no physics server registration or rendering occurs.

Description names are logical paths such as `Road/Chunk_000`. Because `/` is not
a valid Godot node-name character, each node uses its final component under the
explicitly described parent. The complete identifier remains in
`course_description_name` metadata. Mesh nodes contain one render group per LOD,
with one MeshInstance3D per described instance. Compact repeated elements
(trees, barrier posts) show every LOD. Each render node starts at its
`CourseSceneInstance.lod_bands()` band, a nearer LOD hands over to the same
instance at the next LOD through `visibility_parent`, and the last LOD culls at
the element's last switch distance. Course-spanning elements keep only LOD 0
visible, with no range, and so do bridge piers while the deck they hold up is
unbanded (`LOD_HOLDS_UP`, `summary.lod_visibility`). Instance
transforms and variation metadata are preserved on those children.
`instantiate_with_scenery_multimeshes` (RaceWorld's path) groups trees, barrier
posts and signs into deterministic spatial MultiMesh cells and merges bridge
piers into one mesh per cell of the same kind (reported as `merged_groups`);
pier cells carry no range while the deck is unbanded, and the
`scenery_multimeshes` case checks each cell's band and pier counts. Road and
described concave shapes reuse the baker's resources. The
barrier post mesh is converted to one shape shared by per-instance collision
children. Physics registration is not implemented.

`instantiate(description, look)` applies a `CourseLook` (see
`tools/course_look_lab/README.md`): it sets `material_override` on every
MeshInstance3D and adds a per-vertex colour array to generator element meshes,
and nothing else. `instantiate_with_look(description, course_id)` loads the
look (the `default` palette for an empty id) and also returns detached
`environment` and `sun` nodes. Without a look the tree is exactly as before.

The checks cover one actual node per described node, names and roles, explicit
parents, local transforms, LOD and instance descriptors, road mesh reuse, finite
summary bounds, collision bodies and shapes for every owner, deterministic tree
digest/rebuild, copy safety, invalid descriptions, and the no-collision refusal.
The `look_application` case proves that applying the Riviera look keeps the
summary digest, tree, transforms, vertex/normal/UV/index arrays and collision
faces identical, reuses the baker's road meshes, materials every mesh instance,
leaves plain instantiation unmaterialed and colourless, falls back to the
default palette without a course id, and refuses a mismatched course id or a
non-look argument with stable codes (`bad_look` 5, `look_refused` 6).

Run:

```sh
sh tools/course_scene_instance_lab/run_validation.sh \
  --project . --godot godot \
  --lock work/agents/coordinator/godot-test.lock \
  --work-root work/course_scene_instance_lab \
  --lock-wait 300 --outer-timeout 120
```

Optional outputs: `--log FILE`, `--summary-out FILE`, `--evidence-out FILE`,
`--keep-scratch`. `--source-sha COMMIT` pins the archived source; otherwise HEAD
is archived read-only. Exit 0 requires all cases/checks to pass, probe rc 3 with
`pass:false`, and scratch cleanup. Exit 1 is a validation/output/cleanup failure;
exit 2 is an input, engine, pin or archive failure.

This slice does not claim M2.1 acceptance. Clearance validation, physics
registration and canonical regeneration hashes remain
separate work; the real-renderer material gate lives in `tools/course_look_lab`.
`tests/course/test_lod_visibility.gd` covers the LOD bands.
