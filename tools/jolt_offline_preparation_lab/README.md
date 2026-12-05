# Explicit off-line Jolt preparation lab

This development lab checks the host's explicit off-line recovery preparation
policy with real Riviera collision and eight Jolt bodies. The policy is limited
to the trainable car, exactly 0.8 m beyond either side of the conservative
corridor. Other cars remain inside; the default policy still refuses off-line
placement, and later public relocation/recovery remains clamped.

Use an isolated, imported source snapshot and private `TMPDIR`/XDG paths with
the pinned Godot engine:

```sh
godot --headless --fixed-fps 60 --path /absolute/disposable/project \
  --script res://tools/jolt_offline_preparation_lab/validate_offline.gd
```

The `JOLT_HOST_SUMMARY` must report `pass:true`, `failed:0` and no engine or
script errors. The lab tests three stations, both sides, 12-tick decisions,
repeat reset, explicit policy switches, invalid or foreign placements, and
clamped public recovery. A reset that omits a policy retains the current one;
a switch without the required callback is refused before teardown. Its
planar-anchor tolerance is not route-coordinate parity: Jolt projection can
write slightly different route coordinates after a tick. This is a narrow
preparation result, not full-course, curriculum, reward/contact, performance,
training or release acceptance.
