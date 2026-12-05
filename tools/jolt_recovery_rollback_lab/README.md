# Jolt pre-commit rollback

This real-Jolt lab injects later recovery and coordinated-motion failures. It
checks recovery preparation, held timers, ordinary planning and support state,
follower cache, and planning followed by recovery before motion commits. It
does not establish full tick atomicity after motion commit or measure performance.

From an imported private project copy, run the verified pinned Godot binary
with `--headless --fixed-fps 60 --path <copy> --script res://tools/jolt_recovery_rollback_lab/validate_rollback.gd`.
Inspect `RECOVERY_ROLLBACK_SUMMARY` and the engine log for errors.
