# Observation speed lab

Run against a private imported project with the pinned engine:

```sh
godot --headless --fixed-fps 60 --path PROJECT \
  --script res://tools/observation_speed_lab/validate_speed.gd
```

The test compares ego and neighbor speed components with an independent
calculation, verifies one ego projection of each kind per observation, and
checks invalid velocities, empty traffic and the neighbor distance boundary.
It uses a race-scene subclass with audio disabled. Check its summary and log
for engine errors as well as the exit status. Broader trace and performance
evidence is recorded separately; this test alone does not establish race or
release acceptance.

The retained comparison overlays can be applied separately to private source
archives after import. From the root of each archive, run:

```sh
patch --dry-run -p1 < /absolute/path/to/OVERLAY.patch
patch -p1 < /absolute/path/to/OVERLAY.patch
JOLT_RUNTIME_TRACE_OUT=/absolute/path/to/trace.json \
  godot --headless --fixed-fps 60 --path PROJECT \
  --script res://tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd
```

Use the absolute path to `repeated-recovery.patch` or `completed-race.patch`
from this lab. Apply each to a separate copy of the baseline and candidate
archives, and compare the output files. Inspect the engine logs and summary as well as the exit
status. The comparison overlays are diagnostics, not release acceptance.
