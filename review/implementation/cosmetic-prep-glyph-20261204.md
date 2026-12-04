# Cosmetic part preparation review

Reviewer route and model: stealth/glyph-cluster:free

Candidate is the preparatory snapshot based on 90ee1ae. After these reviews, the coordinator preserved the existing manifest key order and adjusted the registry writer to do the same.

## Scope

Independent recheck of the revised cosmetic-part generator v2 in `work/agents/release-resume-assets/source-1265fc5` (input revision `1265fc598d7e331a67cd2f1abf19f71b678456f8`, per task/result). I inspected `tools/car_visual_lab/cosmetic_parts.py`, `test_cosmetic_parts.py`, `COSMETIC_PARTS.md`, `validate_cosmetic_import.gd`, `render_cosmetic_proof.gd`, `result.md`, and recorded evidence logs. I did not read other model reviews; I used only my assigned `work/agents/release-resume-assets-review/` dir for scratch/checks. No Git/shared files were modified; no agents/worktrees spawned.

## Checks run (isolated scratch under `work/agents/release-resume-assets-review/v2-scratch/`)

| Check | Command | Result |
|---|---|---|
| Cosmetic unit tests | `PYTHONPATH=.../source-1265fc5/tools/car_visual_lab python3 -m unittest discover -s .../tools/car_visual_lab -p 'test_cosmetic_parts.py' -v` | **24/24 passed** (`unittest.log`) |
| Full car_visual_lab tests | same with `-p 'test_*.py'` | **32/32 passed** (`unittest-all.log`) |
| Validate existing output | `python3 .../cosmetic_parts.py --repo-root .../source-1265fc5 --output .../assets/cars/cosmetic_prep --validate` | **`{"cars":12,"checks":114,"lods":36,"published_target_overruns":[]}`** (`validate.log`) |
| Determinism regeneration | Generated `regen-a`, `regen-b` into review scratch; `diff -ruN` | **empty diff, exit 0** (`determinism.diff`) |
| Focused manifest/geometry probes | ad-hoc Python (PYTHONPATH set) against source snapshot | **78 parts total; 12 cars/36 LODs; slots only front/rear bumper + optional rear wing; max detached part 24 tris; per-car LOD part counts match wing recipes (slidewinder/arrowhead=3, others=2); attachment round-trip sample matched; intact reference hashes match committed files when using `sha256:` prefix format** |

Recorded evidence inspected (not rerun by me): `evidence/python-tests.log` (32 passed), `evidence/validation.json` (12/36/114/0 overruns), `evidence/determinism.diff` (empty), `evidence/godot-validator.log` (`COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500`, Godot 4.7.2.stable.official.ed1daf0bf), `evidence/godot-render.log` (43 proof images). I did not rerun Godot import/render.

## Verification against requested focus areas

- **Atomic publish:** `generate()` writes to sibling staging dir, runs `_generate_staging` + `validate_output(staging)`, backs up existing output via temp dir rename, publishes with `os.replace`, restores backup on publish failure, removes staging/backup on paths, and rejects symlink/overlapping output locations (`validate_output_location`). Tests cover stale-file removal, generation-failure preservation, publish rollback, and unsafe output locations. Code/test inspection supports the claim; I did not inject failures beyond running the existing tests.
- **Malformed input handling:** `read_obj` validates field counts, numeric finiteness, ASCII digit face indices, material presence, in-range indices, unit normals, normal/winding alignment, and non-empty OBJ; raises `CosmeticGenerationError`. `main` catches expected errors, prints `cosmetic-part-generator:` to stderr, returns 2. Tests cover malformed OBJ cases and CLI exit contract.
- **78 single-convex parts:** Manifest probe confirms 78 emitted parts across 12 cars × 3 LODs, with only `front_bumper`/`rear_bumper` and optional `rear_wing`. `validate_output` enforces per-part `single_convex_component`: coordinate-welded manifold, single connected component, and every vertex inside every face inward half-space; also checks material/triangle/bounds/attachment/descriptor invariants. Max detached part is 24 triangles.
- **Attachment and reconstruction:** Attachments are translation-only (`[0,0,0]` rotation, `[1,1,1]` scale enforced). Validator independently compares each emitted local part to regenerated `recentered(expected_part, translation)` with `geometry_matches`, then reconstructs aggregate body + translated parts and compares to expected additive multiset (intact ± shells/transfers/simplifications) with 1e-5m tolerance. It also checks assembly counts/materials/hash and intact reference hash/count.
- **Deterministic output and unchanged limits:** Scratch regen A/B diff empty; recorded evidence determinism diff empty. Published ranges remain `LOD0 1500-3000, LOD1 600-1000, LOD2 150-300`; validator enforces them and reports no overruns. Detached limit `<=200` enforced. LOD2 simplifications (lamp/wheel-hub trim omission, triangular-prism shells) are recorded and validated.

## Findings

No concrete blocking or major defects found in the inspected v2 generator/tests/docs/evidence for the requested scope.

Minor/non-blocking notes:
- I did not rerun pinned Godot import/render; I relied on recorded `godot-validator.log`/`godot-render.log` and the Python-side checks.
- `validate_output` proves per-part local geometry against regenerated expected parts and aggregate reconstruction; it does not separately prove a part was not swapped in a way that still satisfies those regenerated expectations except through hashes/counts/slots/descriptors already checked. Given the hash and geometry checks present, this is not a concrete defect.
- The convex/manifold proof is explicitly scoped to generated convex detachable parts; arbitrary mesh intersection/boolean union is not claimed. That limitation is correctly documented.

## Verdict

**Integrable as preparatory cosmetic-part geometry/data, with documented limitations.** The v2 changes address the requested review areas: atomic publish behavior is guarded by code/tests, malformed OBJ/input fails closed with CLI exit 2, emitted parts are 78 single-convex detachable components with validated attachments/reconstruction, output is deterministic in reruns, and original/published triangle limits remain unchanged. This is not gameplay integration, runtime damage behavior, or visual approval; M5.9/M7.8 remain open.

## Additional review

## Scope

Static independent review of `work/agents/release-resume-assets/source-90ee1ae` against `work/agents/release-resume-assets/integration-base` (base `90ee1ae`), focused on preparatory cosmetic asset integration: manifest records, generated-file inventory/hashes as recorded, source routes, registry/acceptance tooling, atomic semantics, unrelated drift, and premature release approval.

I did **not** edit shared files, use Git, create worktrees, or spawn agents. I could not run bounded commands or write into `work/agents/release-resume-assets-integration-review/` because shell/file-write tools were permission-blocked in this session (`shell_command`/`write_file` returned permission errors). Verdict is therefore **static/code-review only**, with runtime/hash execution unverified.

## Findings

No blocking defects found in static review.

- **Residual risk (low): runtime acceptance not re-executed here.** The integration adds an acceptance entry (`tools/car_visual_lab/run_cosmetic_acceptance.sh`) that covers generator tests, registry check, route-register check, double regeneration/determinism, committed diff, geometry validation, asset-manifest hash validation, pinned-Godot import/validator/proof rendering, and engine-error grep (`run_cosmetic_acceptance.sh:65-92`). The evidence doc claims a passing run on 2026-12-04 (`docs/evidence/cosmetic-part-prep-integration-90ee1ae.md:27-28`), but I could not execute these commands in-session.

- **Residual risk (low): registry write path is not atomic.** `register_cosmetic_assets.py --write` rewrites `assets/manifest.json` via `write_bytes(canonical(...))` directly (`register_cosmetic_assets.py:189-193`), while the generator itself uses staged validate+rename publish semantics and rollback/cleanup behavior (`tools/car_visual_lab/test_cosmetic_parts.py:213-250` covers stale removal, failed-generation preservation, publish rollback). This is limited to an explicit registry maintenance command and is checked by `--check`/tests; not a generated-asset atomicity defect.

## Evidence reviewed

**Inventory/scope**
- `work/agents/release-resume-assets/integration-paths.txt`: 152 paths total; 139 under `assets/cars/cosmetic_prep/` (12 cars x 11 files + 2 winged cars x 3 extra wing OBJs + `manifest.json`), plus 13 integration/control files (`assets/manifest.json`, `provenance/PROVIDER_TERMS.md`, `provenance/routes.json`, evidence/task records, 8 `tools/car_visual_lab` cosmetic files).
- Cosmetic family layout matches listed files: per-car `visual_recipe.json`, `.mtl`, 3 LOD bodies, 3 LOD front bumpers, 3 LOD rear bumpers; `arrowhead` and `slidewinder` also have 3 LOD rear-wing OBJs (`integration-paths.txt:4-142`).

**Manifest records / release gating**
- Source `assets/manifest.json` has 37 asset entries vs base 24; new IDs are the 12 `car.cosmetic_prep.<slug>` entries + `car.cosmetic_prep_family` (`assets/manifest.json:2993,3133,3274,3411,3548,3685,3822,3959,4096,4233,4373,4514,4652`).
- All top-level asset review entries in source manifest are `release_inclusion: false` (24 pre-existing + 13 new); notes explicitly state no legal/visual/audio approval, M4B/M5 acceptance, or release readiness (`assets/manifest.json:67,168,...,2902,3044,...,4780,4803`).
- Each cosmetic car record is preparatory/pending: `category=cosmetic_car_part_prep`, `origin=llm_script_generated`, `reproducibility_class=canonical_deterministic`, `review.status=pending`, `reviewer=unknown`, `release_inclusion=false`, limitations include “Preparatory geometry only; release_inclusion remains false and no M5.9 or M7.8 acceptance is claimed” and unverified route/account/legal clearance (`assets/manifest.json:2955-3060`, pattern repeated for all 12).
- Family record covers 12 cars, 36 LODs, 114 meshes, `registered_output_count: 139`, depends on existing visual records only, `release_inclusion:false` (`assets/manifest.json:4612-4798`).
- `assets/cars/cosmetic_prep/manifest.json` marks every car `release_inclusion:false`, `status: preparatory_geometry_candidate`; every part record has `release_inclusion:false` (`assets/cars/cosmetic_prep/manifest.json:103,172,...,521-522,6400-6467` sampled across file).

**139 generated files / hashes / ownership**
- `register_cosmetic_assets.py` constructs expected per-car output paths from the cosmetic family manifest and hashes actual files with SHA-256; it adds `assets/cars/cosmetic_prep/manifest.json` as family-owned output and enforces exactly 139 unique paths (`register_cosmetic_assets.py:95-174`).
- Registry `--check` compares rebuilt expected entries to current cosmetic entries; `--write` replaces only cosmetic/family entries in `assets/manifest.json` (`register_cosmetic_assets.py:177-198`).
- `test_cosmetic_registry.py` asserts 13 entries own 139 unique outputs, output set equals files under `assets/cars/cosmetic_prep`, every recorded hash matches file digest, `release_inclusion` false, authoring route/model as recorded, dependencies exist and are not self-referential, family counts 139/114, and helper rebuild is identical (`test_cosmetic_registry.py:20-47`).
- I did not recompute the 139 file hashes because command execution was unavailable; static inspection found hash fields present for all cosmetic entries and registry/tests designed to enforce them.

**Source routes / provenance**
- `provenance/routes.json` diff is scoped to `opencode-stepfun`: base was `review`-only with empty `manifest_keys`; source adds `authoring` role and manifest key `provider=opencode-stepfun, model=stepfun-ai-step-plan/step-5-preview, route=opencode`. Status remains `COMPATIBLE-WITH-CONDITIONS` (`integration-base/provenance/routes.json:156-178`; `source-90ee1ae/provenance/routes.json:157-185`).
- Cosmetic manifest entries cite that same route/model/date/task and include limitations that route is COMPATIBLE-WITH-CONDITIONS with unverified account/legal facts (`assets/manifest.json:2955-3044` etc.).
- Task/evidence records are scoped and non-approving: “preparatory geometry, not gameplay cosmetic damage… All asset records retain `release_inclusion: false`; M5.9/M7.8 remain open.” (`provenance/TASK_release-resume-assets.md:1-12`; `docs/evidence/cosmetic-part-prep-integration-90ee1ae.md:1-33`).

**Atomic semantics / generation safety**
- Generator tests cover stale-file removal on success, failed-generation preservation, and publish-failure rollback (`test_cosmetic_parts.py:213-250`). `COSMETIC_PARTS.md` documents sibling staging dir, complete validation before publish, directory rename publish, failed publish restores backup, stale-file removal on success (`COSMETIC_PARTS.md:26-33`).
- Acceptance script uses isolated run dir under `work/cosmetic_part_acceptance`, stages a private Godot project, cleans stage on exit trap, and does not write tracked generated assets except by intentional generation/validation commands pointed at paths; it compares regenerated output to committed family before Godot checks (`run_cosmetic_acceptance.sh:33-92`).

**Unrelated drift / premature release approval**
- No unrelated asset IDs removed/changed by static manifest comparison target; changes are additive cosmetic entries/family + note text consistent with existing populated-manifest policy (`assets/manifest.json:4800-4815`).
- No `release_inclusion: true` found in source asset manifest or cosmetic prep manifest by static scan. No M5.9/M7.8 acceptance claim; docs repeatedly mark prerequisites/open gates.
- Integration-paths include only cosmetic-prep assets, related manifest/provenance/evidence, and cosmetic tooling/tests/docs; no gameplay/runtime integration files included.

## Commands / checks attempted

| Command | Result | Notes |
| --- | --- | --- |
| `ls/find/rg` via `shell_command` | Blocked | Permission error: tool requires `--yolo/--dangerously-skip-permissions`. |
| `python3` inventory/hash/manifest diff script via `shell_command` | Blocked | Same permission error. |
| `mkdir -p work/agents/release-resume-assets-integration-review` | Blocked | Same permission error. |
| `write_file` to review dir | Blocked | Same permission error. |
| Static reads: `read_file`, `read_directory`, `glob`, `grep` | Completed | Used to inspect integration paths, manifests, routes, evidence/task, registry/acceptance/tests/docs. |

## Scoped verdict

**Pass (static review, bounded).** The snapshot is scoped to preparatory cosmetic asset integration: 13 additive manifest records, 139 generated cosmetic-prep files with recorded hashes/owners, route registration updated narrowly for `opencode-stepfun`, registry/acceptance tooling present, and release-exclusion/M5.9-M7.8-open caveats are explicit throughout. I did not find premature release approval or unrelated drift in the reviewed files.

**Not verified here:** runtime execution of acceptance/registry/hash/route-register tests, pinned-Godot import/proof checks, and actual SHA-256 recomputation of the 139 generated files, due sandbox permission restrictions.

## Committed-source recheck

**Scope (static, no shell/git/write permissions):** Rechecked `59f405f` (“Prepare detachable car part assets”, base `90ee1ae`) against the earlier snapshot review (`work/agents/release-resume-assets-integration-review/output.log`). I could not run `git archive`/focused commands or write the requested report file because `shell_command` and `write_file` are permission-blocked in this session (`--yolo/--dangerously-skip-permissions` required). No Git/shared files edited, no worktrees, no agents spawned.

**Actual commands/actions**
- Blocked (permission error): `ls .../release-resume-assets-integration-review/`; `git show --name-status --oneline 59f405f`; `git diff --name-only 90ee1ae..59f405f`; `sed` on prior log; `find work -maxdepth 3`; requested `git archive` + focused checks in `work/agents/release-resume-assets-integration-review/final/`.
- Completed (read-only): read prior `output.log` and empty `final.log`; globbed review dir; globbed `assets/cars/cosmetic_prep/**/*` (139 files) and `tools/car_visual_lab/*`; read `provenance/routes.json` and `tools/car_visual_lab/register_cosmetic_assets.py`; grepped cosmetic entries in `assets/manifest.json`.

**Findings (vs earlier snapshot review)**
- **Exact committed file set:** Not re-verified via `git show/archive` (shell blocked). Workspace evidence is consistent with prior scoped inventory (152 paths total; 139 cosmetic-prep outputs incl. family manifest; 13 control/integration files). Current `assets/cars/cosmetic_prep/**/*` glob resolves to 139 files. No contradictory tracked drift visible in session status (only unrelated untracked `.commandcode/` and `tools/music_lab/*`).
- **139 outputs / hashes / route attribution:** `tools/car_visual_lab/register_cosmetic_assets.py` builds the expected inventory from the cosmetic family manifest, appends `assets/cars/cosmetic_prep/manifest.json`, enforces exactly 139 unique paths, and computes SHA-256 per output (`sha256:...`). `--check` fails on any mismatch; `--write` replaces only `car.cosmetic_prep.*`/`car.cosmetic_prep_family` entries. `assets/manifest.json` contains the 12 car entries + `car.cosmetic_prep_family` with `provider=opencode-stepfun`, `model=stepfun-ai-step-plan/step-5-preview`, `route=opencode`, `release_inclusion:false`, and family `registered_output_count: 139`. `provenance/routes.json` registers `opencode-stepfun` as `COMPATIBLE-WITH-CONDITIONS` with matching authoring manifest key (`provider/model/route`). Runtime hash recomputation was not executed here.
- **Manifest key order / registry write behavior:** Registry uses `json.dumps(..., indent=2)+"\n"` (no `sort_keys`), preserving loaded key/order structure; `--write` keeps non-cosmetic assets by filtering out only cosmetic/family IDs and appends rebuilt cosmetic entries (no unrelated resort). This preserves non-cosmetic manifest order/keys as represented, but the cosmetic block is appended and the write is direct `write_bytes` (non-atomic) — same residual noted before, not a generated-asset publish atomicity defect.

**Verdict:** **Pass (static, environment-limited).** No blocking inconsistency found with the earlier snapshot review: scoped cosmetic-prep integration, 139-output/hash/route contract, and `release_inclusion:false` posture remain coherent. **Unverified this session:** exact `59f405f` file list via git archive/diff, SHA-256 recomputation of all 139 outputs, and runtime registry/acceptance/pinned-Godot checks (shell blocked). Requested report could not be written to `work/agents/release-resume-assets-integration-review/final/REPORT.md` for the same permission reason.
