# Open-grid motion-recheck review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05.

Scoped recheck. Its cited 53-check logs are stale; the final-source runs passed 65 flat and 67 banked checks. Base commit: `08ec77a`. The reviewed source was a private candidate export.

## Verdict: both findings (D1, D2) are fixed in code and covered by passing regression checks. No remaining important correctness issues in scope.

### D1 — terminal fall speed stopped downward movement: FIXED
`race_jolt_backend.gd` airborne branch now reads:

```gdscript
item.support.air_velocity_world_m_s.y = maxf(-45.0, item.support.air_velocity_world_m_s.y - 18.0 * tick_duration_s)
displacement.y += item.support.air_velocity_world_m_s.y * tick_duration_s
```

The clamp direction is correct (`maxf(-45.0, …)` bounds the fall speed at -45 m/s instead of stopping it), and the resulting displacement is added to the proposed transform with no downward clamp in the airborne path (the grounded clearance clamp only runs under `if sensed.grounded`). Regression test in `open_jolt_validate.gd` raises the lead car 2.0 m, seeds air velocity at -45 m/s, steps one tick, and asserts `y` drops > 0.5 m. Both runner logs confirm: `flat.log` and `banked.log` each report `OPEN_JOLT_SUMMARY {"checks":53,"failed":0,"pass":true}`.

### D2 — stale cached support on route normal/threshold change at same pose: FIXED
`_sense()` now recomputes `max_support_distance_m` from the open-route sample at `item.projection_station_s` on every call and includes it in the cache key:

```gdscript
if item.cached_support != null and frame == item.support_transform and item.cached_support_distance_m == support_distance:
    return item.cached_support
```

This is sound, not just a patch: the probe's only route-dependent input is the scalar threshold — the rays query the static physics world, so at an unchanged pose and unchanged threshold the physical result is genuinely identical. The banked-only regression test mutates a route sample's `up`, moves the cursor to that station at the same body pose, and asserts the cached decision flips from grounded to airborne; it passes in `banked.log` (53/53).

### Residual gaps (minor, not correctness-blocking)
- The D2 cache-invalidation check executes only under `--banked`; the flat run exercises the airborne-gap check but not the cache mutation. Low risk, since the flat threshold is constant at 0.95.
- The D1 test is a single airborne tick at terminal speed; sustained multi-tick terminal fall is not directly asserted, though the clamp arithmetic (`-45 - 18*dt` → clamped back to `-45`) is trivially stable.
- Cache hit requires exact `Transform3D` equality on the pose; float drift only causes extra probes, not wrong results.

Scope note: I inspected only the two named files plus `ground_support_probe.gd` (for cache-key soundness) and the runner logs; I did not audit `race_motion_tick.gd` internals.
