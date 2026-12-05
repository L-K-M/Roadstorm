# DriveLab preset and input lab

These focused labs exercise the DriveLab-based Tutorial and legacy Practice
host. The current main-menu Practice button uses a separate RaceWorld path.
Run against an isolated, imported project copy with the pinned Godot version.

The headless scripts are `practice_preset_lab.gd`, `pause_input_probe.gd`,
`rear_alias_probe.gd`, `physical_key_probe.gd`, `zero_binding_probe.gd`,
`pause_held_probe.gd`, `gui_focus_probe.gd`, `gui_dispatch_extra.gd` and
`focus_pause_probe.gd`. For example:

```sh
godot --headless --path "$PROJECT_COPY" --script res://tools/practice_preset_lab/gui_focus_probe.gd
```

Bound each run with a timeout and require exit zero, no script or engine
errors, and exactly one `PRACTICE_PRESET_RESULT` line with `pass=true` and
`checks_failed=0`. Headless input and focus events are synthetic. The existing
Dummy-audio shutdown warning can occur after the result and is not a clean
shutdown claim.

`macos_label_probe.gd` needs a macOS display server and verifies the layout
label helper against Godot's mapping. `macos_focus_probe.gd` opens a window,
waits for `OS_FOCUS_READY`, and expects the operator to activate another app
within eight seconds. It then brings its window forward and sends a synthetic
Escape event to resume. Inspect the single `OS_FOCUS_RESULT` and exit status;
this probe does not simulate physical keypresses or evaluate audible output.
`default_parity_probe.gd` is a comparison tool: compare its output from an
unchanged baseline and a candidate rather than treating either output alone as
a parity proof.
