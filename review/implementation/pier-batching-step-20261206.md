# Review

Scope: read-only static and artifact review of `work/agents/pier-batching/fix.diff` and `work/agents/pb-integrate2/source/`. No Godot, builds, exports, network or agents were used. The isolated `project.godot` name change is ignored.

## Important findings

- **Important, misleading evidence: the disclosed Time Attack ghost side effect cannot occur.** A recovery changes `recovery_count`, so `TimeAttackRace.consume_committed_tick()` emits a reset crossing and the session becomes `invalid` (`src/modes/time_attack_race.gd:54-55`, `src/modes/time_attack_session.gd:101-105`). `_capture_ghost_tick()` then returns because it accepts only `running` or `completed` (`src/presentation/race_world.gd:2060-2062`), and it is called only after that transition (`src/presentation/race_world.gd:1375-1380`). No recovery-tick ghost sample is recorded, contrary to `docs/evidence/pier-batching-20261206.md:175-176`.

## Minor findings

- **Minor: compact-deck future tests would reject the correct banded path.** The implementation would apply bands and same-cell handovers to merged piers, but the new pier test requires empty bands/ranges (`tests/course/test_lod_visibility.gd:395-397,441-449`) and the lab requires `Bridge/Piers` to be unbanded (`tools/course_scene_instance_lab/course_scene_instance_checks.gd:386,403`). The evidence's “band checks would then cover it” claim (`docs/evidence/pier-batching-20261206.md:239-241`) needs that qualification.
- **Minor: the CI warning count is overstated.** The evidence says “all with 0 engine warnings” (`docs/evidence/pier-batching-20261206.md:211-214`), while the saved CI log records one accepted import warning for the nested `tools/tick_probe` project (`work/agents/pier-batching/logs/ci_all.log:7-8`). The test scan itself is warning-free.
- **Minor: recovery regression coverage is narrow.** The committed test exercises a manually invoked kinematic shortcut reset only (`tests/presentation/test_recovery_pose_snap.gd:52-69`). Jolt invalid-world recovery, stuck recovery and restart are supported by code inspection or job-local probes, not by that committed test.

## Part A assessment

- **Geometry and lighting are correct for the committed piers.** `_merged_cell_mesh()` bakes each descriptor transform, transforms normals by the basis cofactor matrix, repeats UVs and colours, offsets indices, and reverses winding for a negative determinant (`src/course/course_scene_instance.gd:961-1000`). Current pier bases are positive vertical scales (`src/course/generators/course_bridge_generator.gd:253-265`), so the mirror branch is not used. The source arrays contain positions, normals, UVs, indices and optional look colours, with no tangents or extra surfaces to lose (`src/course/course_scene_instance.gd:1072-1083`).
- **Material and shadows are preserved.** Each cell receives the same element `material_override` and retains the default shadow-casting setting (`src/course/course_scene_instance.gd:903-925`). The pier material is the same vertex-colour `StandardMaterial3D` used by individual instances (`src/course/course_look.gd:909-918`). The saved probes show no systematic lighting change; the remaining differences are float-rounding edge effects, not the MultiMesh normal error.
- **Culling is conservative.** `_scenery_cells()` unions every transformed pier mesh box (`src/course/course_scene_instance.gd:832-871`), and each merged node uses that union as `custom_aabb` (`src/course/course_scene_instance.gd:903-907`). The test checks every transformed vertex against the bounds (`tests/course/test_lod_visibility.gd:405-438`). I found no path that drops a visible pier at a frustum edge.
- **LOD semantics are preserved today.** The `LOD_HOLDS_UP` decision is unchanged, so current course-spanning decks leave piers unbanded (`src/course/course_scene_instance.gd:720-752`). A future compact deck would band merged cells and use the existing same-name `visibility_parent` handover (`src/course/course_scene_instance.gd:921-923`); only the tests need the minor update noted above.
- **Grouping is deterministic and individual mode is unchanged.** Cells use sorted 64 m bucket keys and descriptor order (`src/course/course_scene_instance.gd:838-870`), with no RNG. The individual path still creates one `MeshInstance3D` per pier (`src/course/course_scene_instance.gd:755-768`).
- **Digest evidence is appropriately narrow.** The stored summary digest covers description/node records, not the scenery report (`src/course/course_scene_instance.gd:267-303`), so it cannot prove batching parity by itself. The separate saved comparisons do cover non-pier render nodes, collision, reports and the race trace; their hashes match. The trace remains `7b75e0fd...f3392` (`work/agents/pier-batching/logs/final_checks.log:19-30`).

## Part B assessment

- **The snap covers every current teleport path.** `_snap_recovered_poses()` changes only presentation buffers after a committed tick (`src/presentation/race_world.gd:1365-1368,1823-1832`). Kinematic shortcut and stuck recovery increment `recovery_count` (`src/race/race_simulation.gd:673-691`); Jolt invalid-world recovery and Jolt rule recovery also increment it (`src/race/race_jolt_backend.gd:759-765,1023-1041`). Restart re-snapshots both buffers and clears the counts (`src/presentation/race_world.gd:1296-1310`).
- **Simulation, replay and HUD are unaffected.** The simulation step completes before the presentation snap, and HUD updates read runtime car state (`src/presentation/race_world.gd:1361-1368,1479-1485`). The chase camera follows the interpolated car node with engine interpolation off and smoothing disabled by default (`src/presentation/camera_rig.gd:24-28,100,362-369`), so the snap also prevents the camera sweep.
- **The ghost claim is the only important issue found.** Time Attack invalidates on recovery before ghost capture, so there is no ghost side effect to accept or reject.

## Tests and evidence

- The new tests can fail: the saved base runs report 19 LOD failures and one 239.467 m recovery-gap failure, while the patched runs report zero (`work/agents/pier-batching/logs/final_checks.log:1-18`).
- The saved four-view logs match the claimed 588→449, 608→440 and 663→506 draws (`work/agents/pier-batching/logs/measure_fourview.log:2-24`). The mask edge log matches 122 pier and 8 deck differing pixels (`work/agents/pier-batching/logs/edges.log:3-8`); `work/agents/pier-batching/measure/masks/compare.json` and `work/agents/pier-batching/measure/masks_noshadow/compare.json` also match the reported 1,487 shaded pier pixels and no-shadow MultiMesh totals.
- No Godot checks were rerun for this review; these are artifact and source inspections only.

Verdict: Changes required: correct the ghost-side-effect evidence; no important code defect was found in Part A or Part B.
