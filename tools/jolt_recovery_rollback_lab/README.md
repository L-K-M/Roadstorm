# Jolt pre-commit recovery rollback

This real-Jolt lab injects a second recovery failure, a coordinated-motion
refusal after recovery preparation, and a refusal while a car is held. It
checks that recovery-specific state is restored before motion commits. It does
not establish full tick atomicity after motion commit or measure performance.

From an imported private project copy, run the verified pinned Godot binary
with `--headless --fixed-fps 60 --path <copy> --script res://tools/jolt_recovery_rollback_lab/validate_rollback.gd`.
Inspect `RECOVERY_ROLLBACK_SUMMARY` and the engine log for errors.
