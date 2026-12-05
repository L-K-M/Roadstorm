# Jolt recovery-hold regression

This focused real-Jolt lab checks a held racer's safe anchor, recovery after
external displacement, progress preservation, and refusal when anchor
validation fails. It does not measure race performance or establish release
readiness.

From an imported private project copy, run the verified pinned Godot binary
with `--headless --fixed-fps 60 --path <copy> --script res://tools/jolt_recovery_hold_lab/validate_hold.gd`.
Inspect the `J24_RUNTIME_SUMMARY` and the engine log for errors.
