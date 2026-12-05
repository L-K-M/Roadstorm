# Static-contact backoff lab

On a private imported Godot 4.7.2 project copy, run:

```sh
godot --headless --fixed-fps 60 --path PROJECT \
  --script res://tools/static_clip_lab/validate_static_clip.gd
```

The real-Jolt wall fixture exercises clear and blocked body sweeps, matching
collider and shape, missing witnesses, ambiguous overlap, hull mismatch,
non-mutation on refusal and insufficient clearance. The non-monotonic overlap
case uses a synthetic overlap oracle with a real Jolt wall; its negative control
disables the full-path guard. A 520-tick playable race checks that near-zero
clearance retains recovery and does not leave the human car stuck.

Set `ROADSTORM_STATIC_CLIP_REGRESSION=1` when running the separate
`race_backend_runtime_lab/runtime_lab.gd` to enable a 1,500-tick scripted
macOS witness for the later clear-start wall contact. These checks do
not establish continuous rotational collision, hardware portability, all wall
contacts, or the eight-car performance target. Check the summary and engine
log, not only the exit code.
