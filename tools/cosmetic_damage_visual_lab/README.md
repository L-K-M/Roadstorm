# Cosmetic damage visual controller lab

This is an isolated preparatory slice. It does not modify `RaceWorld`, the race simulation, generated assets, shared manifests, or project settings.

## Run

```sh
tools/cosmetic_damage_visual_lab/run_validation.sh --godot /path/to/pinned/Godot
tools/cosmetic_damage_visual_lab/run_validation.sh --godot /path/to/pinned/Godot --render
```

The runner requires Godot `4.7.2.stable.official.ed1daf0bf`. It creates a private imported project under `work/cosmetic_damage_visual_lab/run.*`, runs the focused controller lab and the existing reducer regression lab, and fails on engine errors. `--render` additionally runs the graphical SubViewport proof and writes nine PNGs plus a JSON report.
 The graphical run may briefly open a window and then quits.

## Controller contract

`src/presentation/cosmetic_damage_controller.gd` configures a car from its existing intact `MeshInstance3D` and the generated cosmetic-part manifest. It creates per-car copies of the generated body and part meshes, copies the intact body paint without mutating shared resources, and configures `CosmeticDamageState` with car-local impact bounds derived from each attachment transform.

The intact mesh remains visible and unchanged until the reducer reports a non-intact condition. The first loose or detached state hides the intact mesh and shows the preparatory body/part partition. The assembly follows the intact car's transform every frame and synchronizes immediately on event consumption or reset. Loose parts use the generated local offset. Detached parts hide their attached node and create one visual-only debris node under the controller, preserving the part world transform and committed post-contact velocity. Per-car and full visual reset restore the original intact mesh, attachment transforms, and visibility while earlier debris remains world-space and expires on its original six-second clock. `clear_debris()` is the explicit immediate-clear operation for world teardown or a hard visual reset; it does not repair parts.

The controller consumes only `ImpactEvent` values through the existing reducer. It creates no physics bodies, collision shapes, simulation state, race RNG, audio, or sparks.

Each debris record has a stable serial in `snapshot()`. The race-owned caller supplies explicit all-camera visibility with `update_debris_visibility(camera_count, visibility_by_serial)`. `camera_count` is the active view count from one through four. The dictionary must be a complete snapshot of the current debris serials with no missing or extra keys. Each value is an array with exactly one boolean per active camera. A piece is visible when any camera reports true. The controller performs no camera or frustum queries.

The update is batch-atomic. Invalid camera counts, non-dictionary roots, missing or extra serials, wrong array lengths, and non-boolean values return `false`, set `visibility_error()`, and mark every record invalid and conservatively visible. No valid entry in a rejected batch can apply off-screen state. New debris starts in the missing state and counts as visible.

A valid all-false sample starts a one-second off-screen fade. Re-entry into any view cancels that fade and restores opacity immediately. The off-screen fade never extends or shortens the six-second lifetime. Freshness is consumed by each valid `advance_visuals(delta_seconds)` call. If the next advance omits an update, all records become stale and conservatively visible before aging, so stale false state cannot continue fading. At the 24-record cap, only a fresh sample can make the oldest inserted off-screen record eligible for recycling; if every record is visible, stale, or conservatively treated as visible, the new fragment is skipped while the car remains detached.

The supported frame order is:

1. Call `update_debris_visibility()` with a complete snapshot of the existing debris before consuming events that may spawn at capacity.
2. Consume committed events. Unchanged records keep their fresh sample; new records start missing and conservatively visible.
3. If any debris spawned, call `update_debris_visibility()` again with the complete post-event snapshot before advancing if the new records should participate in off-screen fading. `debris_visibility_is_current()` reports whether the unchanged-record sample is still current, and `debris_visibility_requires_resample()` reports whether new serials still need a sample.
4. Call `advance_visuals(delta_seconds)` once. An omitted update is safe but disables off-screen fading and recycling for that advance.

A fresh pre-event sample remains usable for unchanged records, so multiple same-frame events can recycle distinct fresh off-screen records. Reset and redetach keep earlier debris and its clock. Reset alone does not change the serial set; a redetach that spawns debris follows the same post-event resample rule. Recycling an older record cannot clear a newer part reference.

Live integration should call `set_process(false)` and drive transform sync, visibility update, event consumption, and `advance_visuals()` in the documented order, or enforce an equivalent order explicitly. The default `_process()` advance is intentionally conservative when no fresh update precedes it.

## Coverage

- Real Comet, Slidewinder, and Sparrow generated body/part assets.
- Genuine committed `ImpactEvent.Builder` records.
- Loose, direct detach, accumulated cooldown suppression, exact replay, same-contact coalescing, conflicting ID refusal, and repeated grinding.
- Independent primary-car perspectives for one car-car contact and unknown-car refusal.
- absent-wing refusal without an arbitrary bumper fallback.
- Per-car and full reset with active debris preserved, identity-window clearing, independent debris clocks, exactly one new fragment after a future detachment, explicit teardown clearing, debris motion, six-second lifetime, and final fade.
- Explicit one-to-four-camera visibility aggregation, complete atomic batches, clear failure codes, per-frame freshness, omitted-frame invalidation, camera-count changes, re-entry, all-visible skip, fresh oldest-off-screen recycling, event spawn/reset ordering, stable serial order, reset/redetach reference identity, off-screen expiry, and nonfinite controls.
- Missing manifest/body/part/wing, malformed manifest, unsafe path, unsupported attachment rotation, inverted impact bounds, and invalid mesh-surface controls.
- Null, uncommitted, invalid-normal, and unmatched-contact event controls.
- Intact mesh preservation, per-car mesh ownership, selected non-default paint, moving-car transform synchronization, world-space debris, attachment/global transform checks, and absence of physics nodes.
- Optional real-renderer PNG evidence with matched close-up intact/loose/detached views, matched wing intact/detached/reset-with-active-debris/after-expiry views, and separate four-car intact/damaged scale views.

## Remaining integration and visual gaps

- All generated cosmetic assets remain `release_inclusion: false` and preparatory.
- The damaged-state swap can visibly pop because the generated partition adds bumper shells and has LOD differences. Intact art itself is not replaced or edited.
- Only the convex wing blade detaches; lamps and supports remain on the body.
- No loose rattle, sparks, scrape audio, static road/terrain shape queries, race-owned multi-controller pool, pause handling, four-view validation, or performance evidence is implemented here.
- The 24-record cap and visibility policy apply to one preparatory controller. Race wiring, active-camera production, camera frustum queries, and four-view visual approval remain future integration work.
- Debris uses a bounded visual-only flat-ground approximation, not authoritative physics.
- The coordinator must still publish and route committed impact events, invoke visual reset at grid/recovery boundaries without clearing earlier debris, wire effects settings, and perform integrated visual/audio/performance review.
- Live integration must call `sync_to_car_transforms()` explicitly in the same frame after `RaceWorld._update_presentation()` finishes writing interpolated car poses. Controller `_process()` ordering alone is not a same-frame guarantee.
- No milestone acceptance, visual approval, release inclusion, or release readiness is claimed.
