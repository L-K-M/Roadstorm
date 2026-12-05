# Jolt host difficulty lab

This development lab verifies optional difficulty selection and invalid-input
preservation on a real Riviera eight-body `JoltTrainingHost`. It does not run
training, compare rewards or establish curriculum placement parity. Use an
isolated, already imported source snapshot and private `TMPDIR`/XDG directories.
Run the pinned Godot binary from the snapshot:

```sh
godot --headless --fixed-fps 60 --path /absolute/disposable/project \
  --script res://tools/jolt_host_difficulty_lab/validate_difficulty.gd
```

The single `JOLT_HOST_SUMMARY` must report `pass:true` and `failed:0`, with no
unexpected engine or script errors. It covers all three difficulty names,
legacy omitted-difficulty behavior, both asynchronous and non-awaiting invalid
requests, preservation of a ready host and one twelve-tick decision. The lab
inherits the host fixture's real Riviera build and failure reporting. No result
claims a training or release gate.
