# Course scene instance laboratory

Headless validation for `CourseSceneInstance` against the committed Riviera Run
description. The runner exports a plain frozen `git archive`, overlays only
`src/course/course_scene_instance.gd` and this directory, imports with private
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
with one MeshInstance3D per described instance; only LOD 0 is visible. Instance
transforms and variation metadata are preserved on those children. Road and
described concave shapes reuse the baker's resources. The
barrier post mesh is converted to one shape shared by per-instance collision
children. LOD selection, materials and physics registration are not implemented.

The checks cover one actual node per described node, names and roles, explicit
parents, local transforms, LOD and instance descriptors, road mesh reuse, finite
summary bounds, collision bodies and shapes for every owner, deterministic tree
digest/rebuild, copy safety, invalid descriptions, and the no-collision refusal.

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

This slice does not claim M2.1 acceptance. Materials, clearance validation,
physics registration, LOD selection policy and canonical regeneration hashes
remain separate work.
