# Cosmetic part preparation review

Reviewer route and model: Mistral Large 4 via Vibe (mistral-large-4-0-3)

Candidate is the preparatory snapshot based on 90ee1ae. After these reviews, the coordinator preserved the existing manifest key order and adjusted the registry writer to do the same.

# Independent second review: release-resume-assets cosmetic part asset integration

**Candidate identity:** `work/agents/release-resume-assets/source-90ee1ae` (plain `git archive` export of `90ee1ae` plus changes), base `90ee1ae22160c5f2d532dffa7c2c50986f97eddd` (= current `main` HEAD). Changed-file inventory: `work/agents/release-resume-assets/integration-paths.txt` (152 paths). All checks ran in an isolated plain copy at `work/agents/release-resume-assets-integration-second-review/candidate` (390 MB, under gitignored `/work/`). I did not read other reviews, modify shared files, mutate Git (read-only `git show`/`ls-tree`/`apply --check` only; `git status` confirms no tracked modifications), create worktrees, or spawn agents.

**Verdict: PASS — no material defects found.** All claimed properties reproduced independently. Geometry/gameplay/visual approval remain open, as the candidate itself states (`release_inclusion: false` everywhere).

## 1. Baseline proof (source/assets unchanged)

Commands (from repo root, against the copy):
```
git ls-tree -r 90ee1ae --format='%(path)'            # 2679 base files
git show 90ee1ae:<path> | cmp -s - candidate/<path>   # per file
```
- 2676 base files outside the inventory: **byte-identical to the 90ee1ae blobs, 0 changed, 0 deletions**. `src/` is untouched; under `assets/` only `assets/manifest.json` differs (inventory-listed).
- All 152 inventory paths exist in the candidate: 149 new, 3 modified (`assets/manifest.json`, `provenance/PROVIDER_TERMS.md`, `provenance/routes.json`).
- `assets/manifest.json` compared semantically (JSON deep-compare): all 24 pre-existing entries unchanged, 13 added (`car.cosmetic_prep.<12 slugs>` + `car.cosmetic_prep_family`); only key order was re-serialized. Not material.
- File-count reconciliation: 2679 archived + 149 new + 593 untracked run-artifact files under `work/cosmetic_part_acceptance/` (incl. 13 `.pyc`) = 3421 non-pyc files — the snapshot carries acceptance-run debris not in the inventory. `/work/` is gitignored and the inventory defines the change set, so this is hygiene noise, not a defect.

## 2. All 139 output hashes

My own SHA-256 recomputation (not the registry's code) over every `hashes` entry of the 13 cosmetic records in `assets/manifest.json`: **139/139 match, 0 mismatches**; on-disk file set under `assets/cars/cosmetic_prep/` equals the recorded set exactly (139 files = 114 OBJ + 12 MTL + 12 recipes + `manifest.json`). Family-manifest internal hashes (body/part `sha256`, generator `sha256`) also all match. `tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes` → **PASS (0 errors, 0 warnings)**.

## 3. Generator and asset registry

- `python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py'` in the copy: **36 tests, OK** (21 cosmetic-part mutation/fail-closed/rollback tests + 4 registry + base generator tests).
- `register_cosmetic_assets.py --check` → "match 13 entries and 139 outputs", rc=0. It hard-fails unless exactly 139 unique outputs exist.
- `cosmetic_parts.py --validate` on the committed family: `{cars: 12, lods: 36, checks: 114, published_target_overruns: []}` — recomputes all geometry from recipes, checks hashes, convex closed 2-manifold parts, ≤200-triangle detached parts, strict LOD monotonicity, published ranges, exact output file set.
- Independent regeneration: two fresh runs → `diff -r` empty (deterministic) and **byte-identical to the committed `assets/cars/cosmetic_prep`** (`COMMITTED_MATCHES_REGEN`). This also proves the intact starter OBJs in the snapshot are unchanged (the generator fails if their hashes differ from regeneration).
- My own OBJ/MTL sweep: 0 problems — `mtllib` correct per car, `usemtl` ⊆ `newmtl`, all face indices in range, no empty meshes, copied `visual_recipe.json` byte-equal to `assets/cars/starter/<slug>/visual_recipe.json`, rear-wing parts only for slidewinder/arrowhead (matches recipes), total assembly triangles 42,500 across 36 LODs (matches the runner's expected constant), 114 meshes.

## 4. Source route attribution

- The 13 entries record `provider: opencode-stepfun`, `model: stepfun-ai-step-plan/step-5-preview`, `route: opencode`, agent `opencode-main-session`, date 2026-12-04 — matching the new `manifest_keys` in `provenance/routes.json` (role extended to `authoring`) and the `PROVIDER_TERMS.md` row.
- Consistency with base authorization: `provenance/OWNER_AUTHORITY.md` at 90ee1ae records the owner's 2026-12-04 direction (all 24 routes COMPATIBLE-WITH-CONDITIONS, StepFun acceptance extended to other harnesses), so the opencode-stepfun authoring attribution is within recorded owner direction. `provenance/tools/check_route_register.py --root .` on the candidate: **0 unregistered routes, 0 findings**; its suite: 24 tests OK.
- `input_revision: 1265fc5...` in the family manifest is explicitly labeled `declared_source_export_revision_not_git_verified`; I verified `git diff 1265fc5 90ee1ae -- assets/cars content tools/car_visual_lab` is empty, so all generator inputs are identical at both revisions and the claim is benign. The evidence doc and `TASK_release-resume-assets.md` state both revisions (prototype 1265fc5, integration base 90ee1ae) openly.

## 5. Acceptance runner (executed end-to-end in my copy)

```
sh tools/car_visual_lab/run_cosmetic_acceptance.sh --godot /opt/homebrew/bin/godot
```
`godot --headless --version` → exactly `4.7.2.stable.official.ed1daf0bf` (the pin). Result: **`COSMETIC_ACCEPTANCE_PASS`, rc=0** (run dir `.../candidate/work/cosmetic_part_acceptance/run.bwhVfj`):
- version pin grep OK; 36/36 unittest OK; registry check OK; route register 0/0
- determinism diff and committed-vs-regenerated diff both empty; validation 12 cars / 36 LODs / 114 checks / no overruns; manifest `--check-hashes` PASS
- pinned-Godot headless import + `validate_cosmetic_import.gd`: `COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500`; `render_cosmetic_proof.gd`: `COSMETIC_PROOF_IMAGES=43` (3 contact-sheet PNGs); `engine-errors.txt` empty (0 bytes)
- Corroborating suites: `tools/asset_manifest` 212 tests OK (skipped=14) and `provenance/tools` 24 tests OK — matching the evidence doc's claims exactly.

## Observations (non-material)

1. The snapshot contains 593 untracked acceptance-run artifacts + `__pycache__` under `work/` that are not in `integration-paths.txt`; harmless (gitignored) but a wholesale copy of the snapshot would carry them.
2. `work/agents/release-resume-assets/changes.patch` covers only 5 of the 152 paths (the new text tool files); `integration-paths.txt` + the snapshot are the authoritative change record.
3. `assets/manifest.json` was re-serialized with sorted keys (content-equal for all pre-existing entries) — a formatting-only diff on a shared file.

**Scope note:** this review covers the preparatory integration only. Per the candidate's own records, no gameplay integration, impact consumer, debris physics, performance, or perceptual/visual approval is claimed; M5.9/M7.8 remain open. My review artifacts (copy, regen outputs, check script) are under `work/agents/release-resume-assets-integration-second-review/`.
