# Recovery anchor selector lab

Run the focused checks with the pinned Godot engine from an imported scratch
project:

```sh
godot --headless --path /path/to/scratch --script res://tools/recovery_anchor_planner_lab/validate_recovery_anchor_planner.gd
```

Require an exit status of zero, exactly one passing
`RECOVERY_ANCHOR_PLANNER_LAB_SUMMARY`, and no script or engine errors. The
selector accepts lap-expanded candidates and caller-supplied static-clear and
occupancy evidence; it does not query the world or recover a car. A valid
request with no safe unoccupied candidate returns `HOLD`. Invalid input returns
`INVALID`, and integer distances greater than 2^53 are refused before float
conversion. This lab does not prove the live recovery or immunity behavior.
