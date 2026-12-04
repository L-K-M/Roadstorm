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

## Committed-source recheck

# Scoped final review of committed 59f405f against base 90ee1ae

**Scope:** the committed diff `90ee1ae..59f405f` ("Prepare detachable car part
assets"), following the earlier integration review in `output.log`. Verified:
(1) the exact 139 committed asset hashes, (2) manifest/route registration,
(3) the runner and coordinator change with respect to existing manifest key
order and registry write behavior.

**Method:** immutable `git archive 59f405f` extracted to `final/` (read-only;
no shared files, Git, worktrees or agents touched; `git status --porcelain`
confirms no tracked modifications and `work/` is ignored). All checks ran
against `final/`; the Godot acceptance runner ran in a disposable copy
`final-run/`. Independent check script: `final_checks.py` (recomputes
SHA-256/SHA-1 itself, does not reuse the registry's code). `final/` was
re-diffed against a fresh `git archive 59f405f` after all checks: byte-identical
("FINAL STILL PRISTINE").

**Committed change shape** (`git diff --name-status 90ee1ae 59f405f`):
156 files = 152 added + 4 modified. The 139 additions under
`assets/cars/cosmetic_prep/`, 8 new files under `tools/car_visual_lab/`, 4
docs/provenance/review files. The 4 modified: `assets/manifest.json`,
`docs/STATUS.md`, `provenance/PROVIDER_TERMS.md`, `provenance/routes.json`.
Zero modifications under `tools/` (except additions), `src/`, `scenes/`,
`scripts/`, `fixtures/`, `schemas/`.

**Verdict: PASS.** All scoped properties verified on the committed source.
No material defects found. Geometry/gameplay/visual approval remains open by
the records' own `release_inclusion: false`.

## 1. Archive integrity and committed identity

- `git rev-parse 59f405f^{tree}` = `1305a96adf69dae18248f003f67a572a1067dab8`;
  `git ls-tree -r 59f405f` = 2831 files = files extracted in `final/`.
- Every one of the 2831 archived files re-hashed as a git blob
  (`sha1("blob <size>\0" + bytes)`) matches its `59f405f` tree oid: 0 mismatches.
- `final/` after all checks is byte-identical to a second fresh
  `git archive 59f405f` (`diff -r` empty).

## 2. The exact 139 asset hashes

- `assets/manifest.json` at 59f405f has 37 entries = 24 pre-existing + 13 new
  (`car.cosmetic_prep.<12 slugs>` + `car.cosmetic_prep_family`).
- The 13 records' `hashes` maps contain **139 unique paths**; the on-disk set
  under `assets/cars/cosmetic_prep/` equals the recorded set exactly
  (disk-only = none, recorded-only = none).
- Independent SHA-256 recomputation over the archived files:
  **139/139 match the recorded `sha256:` values, 0 mismatches**
  (`final_checks.py`, PASS).
- Composition: 114 OBJ + 12 MTL + 12 car recipes + 1 family `manifest.json`
  = 139.
- Family manifest internal hashes: 174 checked (per-car visual/handling
  recipes, every LOD body and part, every intact starter reference OBJ) — all
  match; `generator.sha256` matches the committed
  `tools/car_visual_lab/cosmetic_parts.py`.
- Repo tooling in the archive: `validate_manifest.py --root . assets/manifest.json --check-hashes`
  → **PASS (0 errors, 0 warnings)**; `register_cosmetic_assets.py --repo-root . --check`
  → "Cosmetic asset records match 13 entries and 139 outputs", rc=0 (the
  coordinator hard-fails unless exactly 139 unique outputs exist).
- The 139 files are byte-identical to the earlier-reviewed candidate copy
  (`diff -r candidate/assets/cars/cosmetic_prep final/assets/cars/cosmetic_prep`
  empty).

## 3. Manifest and route registration

- **Key order:** `git diff 90ee1ae 59f405f -- assets/manifest.json` has
  **0 removed lines, 1845 added lines**; SequenceMatcher over lines shows a
  single opcode `('insert', 2957, 2957, 2957, 4802)` — a pure append at the
  end of the `assets` array. All 24 pre-existing entries are byte-identical,
  in the same order, semantically unchanged.
- Base manifest bytes == `json.dumps(parsed, indent=2) + "\n"` — i.e. the
  coordinator's `canonical()` serialization reproduces the existing file
  format exactly (indent 2, trailing newline, no key sorting).
- `provenance/routes.json`: only the `opencode-stepfun` entry changed —
  `roles` extended to `["authoring", "review"]` and `manifest_keys` set to
  `[{provider: opencode-stepfun, model: stepfun-ai-step-plan/step-5-preview,
  route: opencode}]`; all other 25 routes semantically unchanged.
  `PROVIDER_TERMS.md` role cell updated to "authoring and review" with the
  task/evidence reference.
- Every cosmetic record's authoring triple `(opencode-stepfun,
  stepfun-ai-step-plan/step-5-preview, opencode)` is covered by that
  `manifest_keys` entry; all 13 records have `release_inclusion: false`.
- `provenance/tools/check_route_register.py --root final/` →
  **unregistered routes: 0, register findings: 0**, rc=0; its suite: 24 tests OK.

## 4. Runner and coordinator: key-order and write-behavior preservation

- Committed vs earlier-reviewed candidate: `run_cosmetic_acceptance.sh`,
  `cosmetic_parts.py`, both test files, both `.gd` scripts and
  `COSMETIC_PARTS.md` are **byte-identical**. `register_cosmetic_assets.py`
  differs by exactly one line: the candidate had
  `json.dumps(value, indent=2, sort_keys=True)`; committed 59f405f has
  `json.dumps(value, indent=2)` — **no `sort_keys`**, so the write path
  preserves the parsed document's key order at every level.
- `--write` code path: `manifest["assets"] = [non-cosmetic entries in original
  order] + expected` — appends new records after existing ones.
- Behavioral proof (run in a scratch copy): `register_cosmetic_assets.py
  --write` on the committed tree leaves the **first 2957 lines byte-identical
  to 90ee1ae's manifest** (all pre-existing content) and the result is
  deep-equal to the committed manifest; only key order *inside the newly
  added 13 records* normalizes (the committed block was appended with sorted
  record keys; re-write emits code order — semantically equal, `--check`
  passes either way). Pre-existing manifest key order is preserved at byte
  level, which is the property under review.
- Registry write format matches the existing on-disk format exactly:
  `canonical(json.loads(base_manifest_bytes)) == base_manifest_bytes`.
  `tools/asset_manifest` and `provenance/tools` contain no manifest-writing
  code; the coordinator is the writer and its format is byte-compatible with
  the existing file.

## 5. Checks executed in the archive

Read-only in `final/` (PYTHONDONTWRITEBYTECODE=1):

- `python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py'` →
  **36 tests, OK**
- `tools/asset_manifest` suite → **212 tests, OK (skipped=14)**
- `provenance/tools` suite → **24 tests, OK**
- `cosmetic_parts.py --repo-root . --output assets/cars/cosmetic_prep --validate`
  → `{"cars": 12, "checks": 114, "lods": 36, "published_target_overruns": []}`, rc=0
- `validate_manifest.py ... --check-hashes` → PASS (0/0); registry `--check` →
  match 13/139; route register → 0/0 (above)

End-to-end acceptance runner in disposable copy `final-run/`
(`sh tools/car_visual_lab/run_cosmetic_acceptance.sh --godot /opt/homebrew/bin/godot`,
run dir `final-run/work/cosmetic_part_acceptance/run.XwKKYW`):

```
COSMETIC_ACCEPTANCE_PASS   RUNNER_RC=0
version.log: 4.7.2.stable.official.ed1daf0bf            (the pinned engine)
python-tests.log: Ran 36 tests ... OK
registry-check.log: Cosmetic asset records match 13 entries and 139 outputs
route-register: unregistered routes: 0 / findings: 0
determinism.diff: 0 bytes   committed.diff: 0 bytes    (2 gens identical; regen == committed)
validation.json: cars 12 / lods 36 / checks 114 / overruns []
manifest.log: PASS (0 error(s), 0 warning(s))
godot-validator.log: COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500
godot-render.log:    COSMETIC_PROOF_IMAGES=43
engine-errors.txt: 0 bytes; 3 contact-sheet PNGs copied to proofs/
```

## Observations (non-material)

1. The 13 new manifest records' internal key order is alphabetical inside the
   appended block (leftover of the candidate's `sort_keys=True` write); the
   committed coordinator no longer sorts, and all pre-existing bytes are
   untouched. Formatting-only, semantically equal, `--check` passes.
2. The candidate-vs-commit delta for the tool files is exactly the one-line
   `sort_keys` removal in `register_cosmetic_assets.py`; everything else in
   the integration is byte-identical to the independently reviewed candidate.
3. Scope is preparatory only: no impact consumer, runtime assembly, debris,
   performance or perceptual approval is claimed; M5.9/M7.8 remain open per
   the records.

**Artifacts:** `final/` (immutable archive, verified pristine), `final-run/`
(acceptance-run evidence), `final_checks.py` (independent checks, all PASS).
