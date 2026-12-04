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

## Coverage

- Real Comet, Slidewinder, and Sparrow generated body/part assets.
- Genuine committed `ImpactEvent.Builder` records.
- Loose, direct detach, accumulated cooldown suppression, exact replay, same-contact coalescing, conflicting ID refusal, and repeated grinding.
- Independent primary-car perspectives for one car-car contact and unknown-car refusal.
- absent-wing refusal without an arbitrary bumper fallback.
- Per-car and full reset with active debris preserved, identity-window clearing, independent debris clocks, exactly one new fragment after a future detachment, explicit teardown clearing, debris motion, six-second lifetime, and final fade.
- Missing manifest/body/part/wing, malformed manifest, unsafe path, unsupported attachment rotation, inverted impact bounds, and invalid mesh-surface controls.
- Null, uncommitted, invalid-normal, and unmatched-contact event controls.
- Intact mesh preservation, per-car mesh ownership, selected non-default paint, moving-car transform synchronization, world-space debris, attachment/global transform checks, and absence of physics nodes.
- Optional real-renderer PNG evidence with matched close-up intact/loose/detached views, matched wing intact/detached/reset-with-active-debris/after-expiry views, and separate four-car intact/damaged scale views.

## Remaining integration and visual gaps

- All generated cosmetic assets remain `release_inclusion: false` and preparatory.
- The damaged-state swap can visibly pop because the generated partition adds bumper shells and has LOD differences. Intact art itself is not replaced or edited.
- Only the convex wing blade detaches; lamps and supports remain on the body.
- No loose rattle, sparks, scrape audio, static road/terrain shape queries, global cross-controller pool saturation, pause handling, four-view validation, or performance evidence is implemented here.
- At `MAX_DEBRIS`, the controller always skips the new fragment. It does not track camera visibility, recycle the oldest off-screen piece, or fade pieces that leave all views. The full design pool behavior is not implemented.
- Debris uses a bounded visual-only flat-ground approximation, not authoritative physics.
- The coordinator must still publish and route committed impact events, invoke visual reset at grid/recovery boundaries without clearing earlier debris, wire effects settings, and perform integrated visual/audio/performance review.
- Live integration must call `sync_to_car_transforms()` explicitly in the same frame after `RaceWorld._update_presentation()` finishes writing interpolated car poses. Controller `_process()` ordering alone is not a same-frame guarantee.
- No milestone acceptance, visual approval, release inclusion, or release readiness is claimed.
