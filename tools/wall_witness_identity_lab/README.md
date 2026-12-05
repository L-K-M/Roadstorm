# Wall witness identity lab

Run these scripts with the pinned Godot version against an imported, isolated
project copy. The first checks real Jolt wall witness binding; the second checks
how the impact feed coalesces contacts on one shape and distinguishes another.
The second fixture repositions the car between contacts and does not establish
continuous driving behavior.

```sh
godot --headless --fixed-fps 60 --path "$PROJECT_COPY" --script res://tools/wall_witness_identity_lab/validate_wall_witness_identity.gd
godot --headless --fixed-fps 60 --path "$PROJECT_COPY" --script res://tools/wall_witness_identity_lab/impact_shapes.gd
```

Bound each invocation with a timeout and require exit status zero, no engine
errors, and exactly one corresponding `WALL_IDENTITY_SUMMARY` or
`WALL_SHAPES_IMPACT_SUMMARY` line with `pass: true` and `failed: 0`.
