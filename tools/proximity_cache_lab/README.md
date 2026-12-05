# Proximity cache lab

Focused deterministic regression for `RaceSimulation._proximity_pairs()`. It
checks exact ranking-based pair order, inclusive contact boundaries, proximity
counters, `drift_contact`, kinematic fallback, and changed runtime or Jolt
cursor values across separate calls. A counting subclass verifies one `_traffic_distance()` call per ranked
participant when at least two racers are present, and none for zero or one.

The Jolt case uses the production `RaceJoltBackend` and `CarBody` types with
manually assigned `projection_station_s` values. It does not run a physics step
or claim real-Jolt integration behavior.

## Invocation

From the checkout root, with the pinned Godot 4.7.2 binary:

```sh
godot --headless --path <checkout> --script tools/proximity_cache_lab/validate_proximity_cache.gd
```

This lab makes no performance or speedup claim.
