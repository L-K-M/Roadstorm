# Open-grid geometry-recheck review

Reviewer: Mistral Large 4 via `pi-mistral`, 2026-12-05.

Scoped static review of the final normalization fix; no commands were requested. Base commit: `08ec77a`. The reviewed source was a private candidate export.

## Verdict: fix is correct; no defects found in the reviewed scope

### What changed in `_validated_open_grid_mesh` (`course_scene_instance.gd`)

The validator now consumes the **baked descriptor axes verbatim**:

```gdscript
# The baker stores normalized axes and builds vertices from those exact
# values. Normalizing again can change float bits and reject its own mesh.
var forward: Vector3 = d["forward"]
var right: Vector3 = d["right"]
var up: Vector3 = d["up"]
```

- **Expected geometry is built from the descriptor's own `forward`/`right`**, not from re-normalized sample axes: `expected` uses `right`/`forward` from `d`, and `mesh.vertices() != expected` plus `mesh.normal(index) != up` are exact. Since the baker builds vertices from the same stored values, the exact comparison is now apples-to-apples and cannot false-reject on float rounding.
- **Re-normalization survives only as an approximate cross-check**: `forward.is_equal_approx(sample.forward.normalized())` (and right/up). This still rejects a descriptor whose axes disagree with authoritative progress beyond tolerance, without exact float comparison.
- Scalars (`sample_position`, `seam_station_s`, `rear_station_s`, `width_m`) are compared exactly against progress — safe, since the baker copies them unmodified, and a tampered value is caught (width tamper test confirms).
- **Tamper/topology rejection is intact**: fixed winding `PackedInt32Array([0, 3, 1, 0, 2, 3])`, vertex/triangle counts (4/2), finiteness, `length_squared() >= 0.5` sanity bound, mesh presence, and collision shape faces must exactly equal the mesh's indexed triangles (`_mesh_faces`). `_attach_collision` re-runs the same validator for the `scene_shape` path, so visible mesh and collision cannot diverge.

No exact comparison against a re-normalized value remains anywhere in the function — the only `.normalized()` calls feed `is_equal_approx`, never the expected-geometry construction.

### Test coverage in `_non_idempotent_frame` (`open_grid_geometry_checks.gd`)

- It is a genuine **before/after regression test**: seeded RNG (291) searches for a direction where `twice != twice.normalized()` — exactly the non-idempotent float32 case that broke the old validator — then injects it as the sample frame, rebuilds the approach via `Baker._build_open_grid_approach`, swaps in the baked descriptor/mesh/shape, and asserts `Instance._validated_open_grid_mesh` accepts it. Under the old re-normalizing validator this case fails; under the fix it passes. The search failing would itself fail loudly (`"fixture has a valid non-idempotent float32 direction"`).
- Negative coverage lives in `_validation`: tampered `width_m` is refused with `bad_mesh_reference` before tree creation, and an overlapping-triangle mesh (`[0,2,1,0,3,2]`) with a matching shape is refused by the exact winding check.

### Limitations (not defects)

- The non-idempotent case is validated by calling `_validated_open_grid_mesh` directly, not through a full `instantiate()`; the end-to-end path is covered separately by `_instance`/`_descriptor` on the unmodified fixture.
- The seeded random search is deterministic but probabilistic by construction; if the 10,000-candidate loop found nothing, the case fails rather than silently skipping — acceptable.
- No explicit test of tampered axes or tampered normals in the non-idempotent scenario, but both are implicitly guarded: axes must be `is_equal_approx` the progress-normalized frame, and normals/vertices are compared exactly against the descriptor and expected geometry, so any divergence is rejected.
- The `length_squared() >= 0.5` bound is a loose sanity check only; actual unit-ness is enforced by the `is_equal_approx` against normalized sample axes. Fine as designed.
