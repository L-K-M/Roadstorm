# Cosmetic-part preparatory geometry integration

Base revision: `90ee1ae22160c5f2d532dffa7c2c50986f97eddd`. Prototype input revision: `1265fc598d7e331a67cd2f1abf19f71b678456f8`. Generator `0.2.0`, manifest schema `roadstorm.cosmetic_part_prep.v2`.

## Scope and paths

- Generator and tests: `tools/car_visual_lab/cosmetic_parts.py`, `test_cosmetic_parts.py`.
- Registry helper: `tools/car_visual_lab/register_cosmetic_assets.py`.
- Rerunnable acceptance: `tools/car_visual_lab/run_cosmetic_acceptance.sh`.
- Pinned-Godot checks/proofs: `tools/car_visual_lab/validate_cosmetic_import.gd`, `render_cosmetic_proof.gd`.
- Generated family: `assets/cars/cosmetic_prep/` (139 files: 114 OBJ meshes, 12 MTL files, 12 copied recipes and one family manifest).
- Asset records: `assets/manifest.json`, IDs `car.cosmetic_prep.<slug>` and `car.cosmetic_prep_family`.
- Source route: `opencode-stepfun`, model `stepfun-ai-step-plan/step-5-preview`, through OpenCode; task record `provenance/TASK_release-resume-assets.md`.

The twelve per-car records depend on the existing visual records. Every output has exactly one owner and a SHA-256 record. All cosmetic entries and the family manifest retain `release_inclusion: false`.

## Acceptance

```sh
tools/car_visual_lab/run_cosmetic_acceptance.sh --godot /path/to/pinned/Godot
python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes
python3 tools/car_visual_lab/register_cosmetic_assets.py --repo-root . --check
```

The acceptance entry runs all generator tests, checks the 13 registry records and route register, regenerates twice, compares both outputs and the committed family, validates geometry and original triangle budgets, validates all asset hashes, imports all 114 meshes in a private pinned-Godot project, checks normals/winding/counts/AABBs and renders 43 software proof images. It writes logs and proofs under `work/cosmetic_part_acceptance/run.*` without changing tracked assets.

Verified on 2026-12-04 with `run.mXmAP6`: 36/36 generator and registry tests passed; regeneration and committed-family diffs were empty; geometry validation reported 12 cars, 36 LODs, 114 checks and no budget overruns; asset manifest hash validation passed with 0 errors and 0 warnings; route register reported 0 unregistered routes and 0 findings; Godot imported 114 meshes and 42,500 triangles with 0 failures; 43 proof images rendered. The asset-manifest suite separately passed 212 tests with 14 platform skips, and the route-register suite passed 24 tests.

## Prerequisites and limitations

This is preparatory geometry, not gameplay cosmetic damage. Existing starter and reward visuals remain development candidates and are not approved or replaced by this work. Production impact publication, an authoritative cosmetic consumer, presentation direction, pooled debris/sparks, reset/new-grid integration, four-view readability/performance and perceptual approval remain prerequisites for M5.9/M7.8.

Only the convex wing blade detaches; lamps and supports remain on the body. New bumper shells and LOD2 simplifications need art review. Impact boxes are conservative local bounds. The `opencode-stepfun` route remains COMPATIBLE-WITH-CONDITIONS under the 2026-12-04 owner direction; account facts and final release-rights clearance are unverified. No gameplay completion or release inclusion is claimed.
