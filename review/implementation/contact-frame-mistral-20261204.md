# Wall contact-frame review

Reviewer: Mistral Vibe `mistral-large-4-0-3`

# Independent review: wall-contact frame patch

**Verdict: no concrete defects found.** The one-line production change is consistent with the normative contract, the patch is byte-integral against its base, and I reproduced both the failing-before and passing-after behavior myself with the pinned engine. Limits and notes are listed at the end.

## 1. Payload integrity

- `contact-frame.patch` SHA-256 = `c90583bcf398aa55aed7d44faff8a2903b08d9550b12f7a56093ff6d2bd226ad` — matches the stated hash and `SHA256SUMS`.
- Patch touches exactly two files: `src/race/race_impact_feed.gd` (one line) and `tools/impact_feed_lab/validate_impact_feed_lab.gd` (new case + one updated assertion).
- `git apply --check` passes on `base/`; applying it there makes the tree byte-identical to `source/` (excluding engine-generated `.godot`/`*.import` artifacts); `verify/` is also byte-identical to `source/`. The `SHA256SUMS` hashes for the two patched files match `source/`.
- All patch-relevant files in `base/` are byte-identical to current `main` @ `2a50610`, so the patch applies to the current checkout.

## 2. PathSegment accepted endpoint vs actual collision

`race_world_physics.gd:193-204` (`Session.plan()`): `from_transform` = tick-start basis at the substep-start cursor; `to_transform` = same tick-start basis at `cursor + motion * fraction`; `contact` iff `fraction < 1.0`. So for a contact segment, `to_transform` is the accepted collision endpoint. `_bind_contact` (`race_world_physics.gd:401-431`) recovers the witness point with a `test_move` probe centered on `to_transform` — i.e., the witness is captured in the `to_transform` frame, so expressing it in `to_transform` is self-consistent. In `commit_plans` the body is moved by `collision.get_travel()`, which can differ from `motion * fraction`, but the discrepancy is gated at `MAX_COMMIT_DISCREPANCY_M = 1e-3` (`race_world_physics.gd:21`, gate at ~333-340) with full rollback beyond it. The old `from_transform` was stale by the pre-contact travel of the colliding substep (measured: 0.1389 m in the front case).

## 3. ImpactEvent frame contract and replan/yaw semantics

- `src/simulation/impact_event.gd` (authority contract, ~lines 36-45): wall-path `contact_point_local_m` uses "the tick-start sweep basis at the colliding substep's committed origin, before the tick's yaw is finalized". `segment.to_transform` is exactly that frame (tick-start basis, accepted endpoint), so the patched `race_impact_feed.gd:288` satisfies the contract; the reference adapter path captures the analogous frame at `motor_body_adapter.gd:638` (`Transform3D(simulated.basis, simulated.origin + actual)`), and `wall_impact_producer.gd:35`/`207` and `drive_lab_driver.gd:4533-4538` consume it the same way.
- Replan/yaw: `race_motion_tick.gd` plans the initial sweep with the tick-start basis only; the resolver-corrected travel is replanned in `_plan_final_phases` (`:348-420`) and the final yaw is installed as a separate correction phase with `final_basis` (`:401`). The feed accepts only initial-plan witnesses (`race_impact_feed.gd:248-249` refuses `phase != PHASE_TRAVEL or segment_index >= 0` as "replanned wall witness"), and `_matching_wall_segment` (`:313-326`) matches by witness point/normal/collider/shape — so the event frame is always the pre-yaw collision frame, as the contract requires. The car-car path is separate and uses the committed final frame (`_pair` test checks `car.final_transform`), untouched by the patch.

## 4. Payload and tests

- Production change: `race_impact_feed.gd:288` `segment.from_transform` → `segment.to_transform`. World point, projected normal, severity (`stable_norm(pre - velocity)`), zero imparted motion, region derivation, and commit gating are unchanged — verified by reading `_wall_candidates` (`:235-310`) and `_event` (`:464-496`).
- New test `prepared_wall_contact_frame` (`validate_impact_feed_lab.gd:184-274`) drives four real-Jolt contacts — `front_raised`, `front_lowered`, `side_right`, `rear` — plus a synthetic wrong-point control (`:370-389`). I checked the geometry by hand against the Sparrow manifest (`assets/cars/cosmetic_prep/manifest.json`, `lods[0].parts`: front box local x ±0.51255, y [0.2175, 0.66725], z [-1.985, -1.875]; rear box y [0.232, 0.725], z [1.875, 1.985]) and the reducer's selection rule (`cosmetic_damage_state.gd:691-699` `allows_region` + `contains_point`, `:167-175`): raised front lands inside the front box (accept/detach), lowered front at y=0.175 stays below 0.2175 (`NO_PART_AT_CONTACT`), side at x=0.9012 is outside both boxes with region RIGHT, rear at z=1.9012 selects only the rear bumper. The test builds regions from the manifest with the same formula the controller uses (`cosmetic_damage_controller.gd:467-473`). All expectations are correct.

## 5. Independent execution (read-only, scratch copies in /tmp, since cleaned)

Engine `/opt/homebrew/bin/godot --version` = `4.7.2.stable.official.ed1daf0bf`, matching the pin.

- Patched `source/`: `IMPACT_FEED_SUMMARY {"cases":10,"checks":111,"failed":0,"pass":true,"physics":"Jolt Physics"}`, `CHECKS_TOTAL=111 CHECKS_FAILED=0`, RC=0, zero engine errors. Measured `to_local`/`from_local` values match the report table (e.g. front_raised to_local z = -1.901213 vs from_local -2.040085).
- `before/` (base + test overlay on the old `from_transform` impl): 111 checks, 9 failures, RC=1, zero engine errors — the 8 new-case failures the agent's focused log shows, plus the updated `wall_retry_reset` assertion at line 156, which is expected in a full-suite run.

## 6. Limits and notes (not defects)

- `to_transform` is the *predicted* accepted endpoint (`cast_motion` fraction); the actual committed origin can differ by up to 1 mm (`MAX_COMMIT_DISCREPANCY_M`), beyond which commit rolls back. The contract's "committed origin" is therefore approximated within a gated 1e-3 m on the race path — same order as the adapter path's own test_move diagnostics.
- The wall witness point is recovered via a `test_move` probe, not from the committed `move_and_collide` collision (`race_world_physics.gd:401-431` comment) — pre-existing, unchanged by the patch.
- The lab expresses manifest impact boxes directly in the hull-local impact frame; the manifest declares asset origin `ground_projection_of_axle_midpoint` while the impact frame is the hull box center, and `race_jolt_backend.gd:211-213` publishes no hull→asset transform. So the test proves reducer behavior given manifest boxes in the impact frame, not live in-scene cosmetic damage — the report discloses this and does not claim it.
- The lowered-front contact remains `no_part_at_contact` after the correction (y 0.175 < 0.2175); the patch fixes the frame, not that height mismatch.
- Test-side: the new case picks the "first contact segment" while production matches by witness identity — equivalent here because the feed refuses multiple witnesses anyway; latent fragility only.
- Provenance nit: `REPORT.md` says "Base commit: 2a50610", but the `base/` clone's HEAD is `ab109e3` (2a50610 + an unrelated cosmetic-presentation commit that also sits uncommitted in the main working tree). No patch-relevant file differs from 2a50610, so this does not affect the patch.

No edits, agents, or Git mutations were made; all execution was on scratch copies under /tmp, since removed.
