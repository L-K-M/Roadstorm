# Metro landmarks lab

Runs actual `course.metro_sunset` solo Practice setup and the canonical scenery
pipeline with pinned Godot. It checks the four static authored landmarks,
material batching, absence of collision/animation, resolved bounds, grounded
structures, per-piece bridge and sign gantry corridor clearance, road-tangent
framing and unchanged road/progression. For the sign gantry it also checks,
per vertex, the authored 7.5 m clearance over the driving corridor (road plus
3 m), posts outside the corridor, the authored cull distance, two identical
builds, and refusal of a gantry whose posts would stand in the road envelope.
It prints fixed camera eye/up/forward bases for later Compatibility captures.
It does not render captures or open a GUI.

```sh
godot --headless --path <scratch-project> \
  --script res://tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd
```

Use an imported scratch copy, never a shared `.godot/` cache. Success is
`CHECKS_FAILED=0` and exit status 0. This is geometry/framing evidence, not
visual, gameplay or release acceptance.
