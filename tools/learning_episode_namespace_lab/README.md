# Episode namespace lab

This focused, offline bridge lab checks optional deterministic episode
namespaces, reset uniqueness, invalid inputs, and legacy identifiers. It does
not run training or establish Jolt backend parity.

From an imported private project copy, run the pinned Godot binary with
`--headless --path <copy> --script res://tools/learning_episode_namespace_lab/validate_namespace.gd`.
Check the `NAMESPACE_SUMMARY` and the log for engine errors.
