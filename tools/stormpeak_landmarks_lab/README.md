# Stormpeak landmark laboratory

The lab covers the five Stormpeak Finale landmarks from the committed
`0.1.0` scenery recipe.

The geometry is visual-only. It adds no collision, audio, particles or road
changes. The authored turbine ridge now stages the `stormpeak_finale.sp.turbines`
continuous spectacle: static supports and three cached pivots that share a single three-blade mesh.
Its 5.0 s authored period is used by one `StormpeakTurbineAnimation` process
owner. The spillway spectacle remains unstaged.

## Validation

Use pinned Godot `4.7.2.stable.official.ed1daf0bf` in a frozen source snapshot
with a private `.godot/` cache and private XDG data/config/cache directories:

```sh
godot --headless --editor --import --quit --path <snapshot>
godot --headless --path <snapshot> \
  --script res://tools/stormpeak_landmarks_lab/validate_stormpeak_landmarks_lab.gd
```

The check creates the real `scenes/race.tscn` RaceWorld in solo Practice,
resolves the recipe with canonical 2 m samples, and verifies:

- all five authored IDs and canonical anchors;
- one merged static mesh per landmark plus three batched rotor meshes;
- one turbine process owner, three pivots, fixed phases and the authored 5 s period;
- a 2,544-triangle bank with 23 total static and animated material surfaces;
- resolved footprint and height limits;
- grounded side-landmark supports and no adjacent road/shoulder intrusion;
- the tunnel portal's sampled corridor clearance;
- road-forward framing from the true transported forward tangent;
- unchanged road bodies, shapes, masks, gates and grid after a detached rebuild.

The log prints fixed camera targets for the dam, portal, storm vista, turbine
ridge and summit. These are numeric framing targets, not rendered screenshots.

Run the focused rotation proof against the same imported snapshot:

```sh
godot --headless --path <snapshot> \
  --script res://tools/stormpeak_landmarks_lab/validate_stormpeak_turbine_animation.gd
```

It checks the real Practice scene, 300 deterministic turn frames, split-delta
integration, RaceWorld pause/resume, 360 swept one-degree poses, authored
footprint/height limits and sampled centre/road/shoulder clearance.
