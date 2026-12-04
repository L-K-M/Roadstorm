# Alpine landmark laboratory

Scope: static visual-only scenery for the committed Alpine Switchback recipe.
It does not establish final art, readability, performance or milestone acceptance.

## Validation

Use the pinned Godot `4.7.2.stable.official.ed1daf0bf` editor in a frozen source
snapshot with its own `.godot/` cache. Do not run the importer in the shared
checkout. From the snapshot root:

```sh
godot --headless --editor --import --quit
godot --headless --script res://tools/alpine_landmarks_lab/validate_alpine_landmarks_lab.gd
godot --headless --script res://tools/alpine_cable_car_lab/validate_alpine_cable_car.gd
godot --headless --script res://tools/riviera_landmarks_lab/validate_riviera_landmarks_lab.gd
```

The Alpine check creates the real `scenes/race.tscn` RaceWorld in practice mode,
resolves the committed recipe with canonical 2 m corridor samples, checks the
three actual IDs and anchors, footprint/height bounds, overhead clearance,
one mesh and fewer material surfaces than primitives per landmark, absence of
collision, and unchanged body/shape identities, masks, transforms, gates and
grid station when a detached landmark root is added. The Riviera check guards
the existing entry path.

Recorded anchors: waterfall `550 m`, cable-car line `2036 m`, snow peaks and
viaduct frame `2378 m`. The latter is a distant authored arcade viaduct echo;
the road's actual deck and piers remain owned by `CourseSceneBaker` and its
32 m Alpine bridge override.

The cable-car proof advances the actual world's single owner through a
40-second cycle at 0.5-second samples, checks opposing travel on separate
cables, local and sampled road/shoulder clearance, authored footprints,
RaceWorld pause/resume propagation, collision absence, scene cost and detached
canonical rebuild/sample parity. The static 26-check proof is unchanged.

## Coordinator capture

Use the coordinator's normal renderer, not headless mode, with the frozen
project above. Open `scenes/race.tscn`, set `Presentation.selected_course_id`
to `course.alpine_switchback` (and a valid selected car), or configure a
practice `EventConfig` with `participant_count = 1` and
`finish_policy = "free_run"`. Once the RaceWorld has initialized:

```gdscript
await RenderingServer.frame_post_draw
var image := world.get_viewport().get_texture().get_image()
image.save_png("user://alpine_<station>m.png")
```

Place the existing chase camera using the coordinator's normal camera controls
and capture approaches to stations 550, 2036 and 2378 m, plus a rearward view
of the viaduct descent. The landmark root is
`world.course_root/AlpineAuthoredLandmarks`; its
`course_landmark_summary` metadata carries world positions and anchors.
No GUI renderer is used by these checks. They do not establish perceptual
quality or final performance.
