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
