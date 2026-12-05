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

For the guarded asynchronous dispatch control, use the same imported snapshot,
scratch parent and Godot path with `test_async_dispatch.py`. It injects a
test-only handler that waits across process and physics frames. The normal
variant must preserve response order, a no-guard variant must overtake, and an
unawaited variant must emit the expected script error. Those variants are
exclusively created and removed inside the disposable project. This control
is not a Jolt-backed training session.

`test_jolt_dispatch.py` uses the same arguments to generate a test-only handler
that sets up eight real Jolt bodies. It checks queued reset/query/decision order
and requires a no-guard control to overtake. It does not connect the training
client to that handler or validate curriculum/reward parity.
