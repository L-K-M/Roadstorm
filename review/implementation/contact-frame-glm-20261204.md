# Wall contact-frame review

Reviewer: OpenCode `zai-coding-plan/glm-5.3-flash`

Review complete. Verified the SHA, that the patch applies to `base/` and byte-matches `source/`, and traced every touched semantic through the contract, physics, feed, and evidence logs.

## Verdict

**No incorrect findings. The `to_transform` change is correct against the documented contract; replan/yaw semantics are properly gated; the real-Jolt controls are genuine and honestly interpreted.**

## Contract correctness (frame)

- `ImpactEvent` normative frame (source/src/simulation/impact_event.gd:37-45): local point uses the tick-start sweep basis at the colliding substep's committed origin, before yaw finalization. `PathSegment.to_transform` is exactly that: tick-start basis at `cursor + motion * fraction` (source/src/race/race_world_physics.gd:193, 203), with `fraction < 1` on the contact segment; `from_transform` (the old value) was the substep-start pose, stale by the pre-contact travel.
- The adapter captures the identical frame (`simulated.origin + actual`, pre-yaw basis) at source/src/simulation/motor_body_adapter.gd:633-638, documented at 602-608 — the two engines agree.
- Region stays contract-consistent: `_event` derives both local point and region from the same passed frame (source/src/race/race_impact_feed.gd:478, 492; rule at impact_event.gd:52-54).

## Replan/yaw semantics

- Wall events are only built from the initial travel plan's contact segment; replanned/correction-phase witnesses are refused up front (`phase != PHASE_TRAVEL or segment_index >= 0`, source/src/race/race_impact_feed.gd:248-250), and `_matching_wall_segment` requires exact point/normal/collider/shape equality (300-311).
- Yaw never enters the frame: plan segments carry the tick-start basis; the proposed (yawed) basis is installed only at the accepted endpoint (race_world_physics.gd:185-186, 232-237). Resolver replan legs sweep to the wall-clamped endpoint and generate no duplicate wall witness (race_motion_tick.gd:425-465, 467-483), so the single-witness isolation gate (race_impact_feed.gd:241-243) holds — confirmed by the passing runs.

## Real-Jolt controls (low/side/rear)

- Physics is real Jolt (source/project.godot:31). `baseline-reproduced.log` shows exactly the 8 claimed failures (4 stale-frame assertions + front-raised/rear select+detach); `after-focused.log` shows 40 checks, 0 failures, no engine errors. Corrected local points in the after log match the REPORT table exactly (e.g. `(-0.200001, 0.175, -1.901213)`).
- The ~1.2e-3 m offset between witness faces and hull half-extents in `to_local` is consistent with Jolt's stop margin, supporting that these are measured, not fabricated, values.
- The lowered-front control asserts refusal (`NO_PART_AT_CONTACT`, local y 0.1749 < prepared bumper min y 0.2175) rather than claiming a fix — matching the REPORT's remaining-blocker disclosure. Manifest bounds re-derived and confirmed (front `[-0.51255, 0.2175, -1.985]`..`[0.51255, 0.667, -1.875]`; rear analogous). Test's `allowed_regions` match controller `REGIONS_BY_SLOT` (cosmetic_damage_controller.gd:21-31) and box formation matches controller 470-477.

## Minor observations (not defects)

1. No yaw-changing wall control exists: heading is `start == proposed` in every wall case, so the "before final yaw" property is verified by construction (code), not by test. A limit, not a bug.
2. The prepared case depends on the replanned leg to the clamped endpoint casting fully safe (no duplicate witness); a Jolt fraction < 1 there would trip the pre-existing single-witness gate. Pre-existing behavior shared by all wall cases, unchanged by this patch.
3. Test-only: `_prepared_regions` maps any slot string other than `front_bumper` to `REAR_BUMPER` — fine for the two-part Sparrow manifest, silent misbucket otherwise.

## Limits

Read-only: I did not execute Godot or rerun suites; I verified the preserved logs' internal consistency (hashes, failure counts, measured values), reproduced the patch-apply/byte-match claim in scratch, and confirmed Jolt is the configured physics engine. `HOME` untouched; no files edited; no agents; no Git mutations.
