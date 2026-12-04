# Metro landmarks lab

Runs actual `course.metro_sunset` solo Practice setup and the canonical scenery
pipeline with pinned Godot. It checks the three static authored landmarks,
material batching, absence of collision/animation, resolved bounds, grounded
structures, per-piece bridge corridor clearance, road-tangent framing and
unchanged road/progression. It prints fixed camera eye/up/forward bases for
later Compatibility captures. It does not render captures or open a GUI.

```sh
godot --headless --path <scratch-project> \
  --script res://tools/metro_landmarks_lab/validate_metro_landmarks_lab.gd
```

Use an imported scratch copy, never a shared `.godot/` cache. Success is
`CHECKS_FAILED=0` and exit status 0. This is geometry/framing evidence, not
visual, gameplay or release acceptance.
