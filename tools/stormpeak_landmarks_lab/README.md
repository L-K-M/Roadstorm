# Stormpeak landmark laboratory

Scope: the five original static Stormpeak Finale silhouettes from the committed
`0.1.0` scenery recipe. This lab does not establish final art, gameplay feel,
performance or release acceptance.

The geometry is visual-only. It adds no collision, animation, audio, particles,
road changes or spectacle triggers. The recipe's spillway and turbine spectacles
remain unstaged by this work.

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
- one merged mesh per landmark, material batching, no collision or animation;
- a 2,376-triangle bank with 24 material surfaces;
- resolved footprint and height limits;
- grounded side-landmark supports and no adjacent road/shoulder intrusion;
- the tunnel portal's sampled corridor clearance;
- road-forward framing from the true transported forward tangent;
- unchanged road bodies, shapes, masks, gates and grid after a detached rebuild.

The log prints fixed camera targets for the dam, portal, storm vista, turbine
ridge and summit. These are numeric framing targets, not rendered screenshots.
