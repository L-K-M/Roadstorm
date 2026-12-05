# Frame-driven learning transport lab

This development lab checks the kinematic JSONL transport against the pinned
Godot engine. It does not run training or attach a Jolt host. Use an isolated,
already imported project snapshot and an existing private scratch directory
outside that snapshot. Set `TMPDIR` and the XDG variables to private paths before
running; the test leaves `HOME` unchanged.

```sh
python3 tools/learning_transport_lab/test_polling.py \
  --project /absolute/path/to/disposable/project \
  --scratch-parent /absolute/path/to/private/scratch \
  --godot /absolute/path/to/pinned/godot
```

The test adds an exclusively created observer script to the disposable project,
then removes it. The observer records a real process frame and watches buffer
growth during a burst; its transport handler is otherwise unchanged. The test
checks idle state, 12-tick decisions, split and batched JSONL, split UTF-8,
line-size boundaries, orderly shutdown and unchanged source bytes. It sends
signals only to its own still-unreaped direct Godot child. It does not contain
engine descendants. The caller is responsible for the disposable project and
its import and for choosing private runtime paths.

A passing result does not establish Jolt transport correctness, training
throughput, reward/contact parity, or release readiness.
