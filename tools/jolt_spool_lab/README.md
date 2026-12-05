# Serialized Jolt spool experiment

This laboratory-only JSONL adapter exercises `JoltTrainingHost` over a regular
file spool. It is not the learning pilot protocol and must not be used to train
or assess agents. It does not implement curriculum placement, reward/contact
parity or throughput measurement.

Use a disposable, already imported project snapshot and an existing private
scratch directory outside it. Set `TMPDIR` and XDG paths to private locations;
this lab leaves `HOME` unchanged. Run:

```sh
python3 tools/jolt_spool_lab/test_jolt_spool.py \
  --project /absolute/path/to/disposable/project \
  --scratch-parent /absolute/path/to/private/scratch \
  --godot /absolute/path/to/pinned/godot
```

The test checks queued reset, step, query, reset and shutdown requests against
real Riviera collision and eight production Jolt bodies. It verifies twelve
logical ticks per decision and no logical change during idle. A test-generated
variant removes the busy guard and must exhibit a later request overtaking a
pending setup. Another variant injects bridge configuration failure and checks
that a second reset is refused cleanly rather than dereferencing an absent
host. Temporary variants are exclusively created in the disposable snapshot
and removed after the run. Child termination uses an owned direct process
handle; engine descendants are not contained.
If the test process itself is killed before cleanup, its Godot child can remain;
there is also a narrow failure window if starting the output-reader thread
fails after the child is launched. The test does not claim containment for
those cases.
