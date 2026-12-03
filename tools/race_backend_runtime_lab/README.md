# RaceWorld Jolt runtime lab

The lab opts into `RaceWorld.BackendMode.JOLT` on the real race scene.
The eight-car Riviera grid uses course collision bodies and the shared race
tick for driver commands, ground support, static and car contacts, ordered
gates, recovery, rules and telemetry. Regular races still start in kinematic
mode. The kinematic replay format refuses Jolt captures.

```sh
ROADSTORM_GODOT=/path/to/godot J24_PRIVATE_DIR=work/jolt-runtime \
  tools/race_backend_runtime_lab/run_validation.sh
```

The runner archives the current commit before import, records its SHA, and
keeps the logs under the given output directory. Use `--private-source` on
an already extracted development snapshot to test a candidate overlay.
Import, the deliberate failure control and scan are bounded, and the engine
version must match the pin.

The witness measures 1,500 sequential eight-car ticks on one staged
Riviera start. Its wall and injected overlap checks verify that recovery
earns no forward progress and that the scene keeps advancing. Separate
checks cover airborne control and rematch. The reported p99 measures
synchronous `advance_fixed_tick()` calls, including audio and presentation
work. The output reports the 4 ms budget separately from functional
checks. Full-course, seed-matrix and rendered-frame timings require
separate evidence.
