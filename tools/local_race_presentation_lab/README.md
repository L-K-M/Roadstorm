# Local race presentation host (J47)

`src/presentation/local_race_presentation.gd` is a typed presentation-only
host around the committed `FourViewRig`, `CameraRig`, `SpeedHud` and
`RaceMinimap`. It does not edit or replace those components. It does not start
a race, advance `RaceWorld`, move a visual target, create a `World3D`, or claim
visual/performance approval.

## Integration API

```gdscript
var presentation := LocalRacePresentation.new()
add_child(presentation)

presentation.configure(config, DisplayServer.window_get_size(), {
    slot: camera_scale_3d,
})
presentation.bind_race_world(race_world)

# Bind one visual Node3D per joined local slot. Slots may be sparse.
presentation.set_seat_target(slot, visual_target)

# After each committed simulation update:
presentation.update_seat(slot, car_state, drift_cue, units)

# Once per rendered frame:
presentation.update(delta)

# Reset/rematch deterministic boundary:
presentation.snap()
```

`configure(config, window_size, camera_scales)` validates the actual
`LocalRaceConfig` before changing the current rig. Players are sorted by their
real slot and mapped to panel reading order. Missing camera-scale entries
default to `1.0`; unknown slots, nonfinite values and nonpositive scales are
refused atomically.

`bind_race_world(race_world)` assigns `race_world.get_world_3d()` to every panel
viewport. If `race_world.progress` is available, its committed samples also
feed the three-player spare map. `bind_world(world)` is available for focused
laboratories and non-RaceWorld embeds. The host never creates a world.

`resize(window_size)` validates a candidate `ViewportLayout` before mutating
anything. Invalid sizes retain the last valid plan and every panel, viewport,
camera, target, HUD and minimap instance. Valid resizes update the existing
components rather than rebuilding them.

Runtime per-seat setters are `set_seat_camera_mode()`, `set_seat_fov()`,
`set_seat_camera_scale()` and `set_seat_hud_scale()`. Invalid values are
refused without replacing the previous setting. `set_course()` validates and
retains committed `CourseProgress.ProgressSample` data atomically.

## Ownership and layout

- One `FourViewRig` child below the host.
- One `SubViewport`, `CameraRig` and `SpeedHud` per joined seat.
- Actual local slot identity is retained for sparse rosters such as `[1, 3]`.
- Per-seat camera mode, FOV, 3D scale and HUD scale are independent.
- All panel viewports share the bound `World3D`.
- Three players render exactly three viewports. The bottom-right spare
  quadrant contains one static course `RaceMinimap` on a main-viewport
  `CanvasLayer`; there is no fourth viewport.
- The existing `assets/fonts/roadstorm_ui.ttf` is used by both HUDs and map.
- `snapshot()` reports the active plan, slot mapping, viewport/world IDs,
  camera settings, target/HUD ownership and spare-map geometry.

## Headless validation

```sh
tools/local_race_presentation_lab/run_validation.sh \
    --log work/agents/<job-id>/local-presentation.log
```

The runner checks the pinned Godot version, stages a private source copy with
private Home/TMPDIR/XDG directories and a private `.godot` import cache, then
runs:

1. script parse/check-only;
2. the real headless contract validator;
3. the same validator with `--expect-failure`, which deliberately offsets a
   panel and substitutes a duplicate `World3D`. The geometry and shared-world
   detectors must report injected failures while all main checks remain zero.

Coverage includes actual validated `LocalRaceConfig` values for sparse 1/2/3/4
seat rosters, landscape and portrait geometry, independent camera targets and
settings, per-seat HUD ownership and values, existing-font use, one shared
world, the three-seat spare map with no fourth viewport, invalid resize and
input retention, and injected-defect negative proof.

The runner is headless only. It does not launch a GUI, capture pixels, measure
GPU cost, or establish gameplay, readability, controller, platform or release
readiness.
