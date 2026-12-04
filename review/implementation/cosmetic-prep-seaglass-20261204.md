# Cosmetic part preparation review

Reviewer route and model: opencode/seaglass-alpha-free

Candidate is the preparatory snapshot based on 90ee1ae. After these reviews, the coordinator preserved the existing manifest key order and adjusted the registry writer to do the same.

# Independent review: `cosmetic_parts.py` cosmetic-part generator and its tests

## Scope, snapshot, method, constraints

- **Artifact under review (read-only):** `work/agents/release-resume-assets/source-1265fc5/tools/car_visual_lab/cosmetic_parts.py` (648 lines), `SCHEMA_VERSION = "roadstorm.cosmetic_part_prep.v1"`, `OUTPUT_PREFIX = assets/cars/cosmetic_prep`, `DETACHED_TRIANGLE_LIMIT = 200`, version `0.1.0`, input revision `1265fc598d7e331a67cd2f1abf19f71b678456f8`, `release_inclusion: false`, `status: preparatory_geometry_candidate`.
- **Its base engine:** `.../tools/car_visual_lab/generate.py` (`MeshBuilder`, `add_loft`, `add_wheel`, `add_wing`, `add_lights_and_trim`, `add_signature_details`, `generate_mesh`, `validate_recipe`, `obj_text`, `mtl_text`, `canonical_json`, `sha256_*`, `read_json`, `GenerationError`, `MATERIAL_ORDER = body/glass/tire/trim`, `TARGETS = {0:(1500,3000), 1:(600,1000), 2:(150,300)}`).
- **Tests reviewed:** `.../tools/car_visual_lab/test_cosmetic_parts.py` (14 tests, `CosmeticPartTests`), `.../test_generator.py` (9 tests, `GeneratorTests`), `.../COSMETIC_PARTS.md`, `.../run_validation.sh`, `.../obj_contract.gd`, `.../validate_cosmetic_import.gd`, `.../lab_project.godot`. The snapshot also already contains committed `assets/cars/cosmetic_prep/`.
- **Doc contract quoted:** `COSMETIC_PARTS.md`. Core promises verified below: closed, consistently oriented 2-manifold after exact coordinate welding; finite; non-degenerate; unit normals aligned with CCW winding; material subset; original `TARGETS` ranges not widened; assembly = intact multiset + two new closed bumper shells (+ wing transfer; LOD2 omits 4 lamp + 48 wheel-hub trim); per-part `triangle_count <= 200`; attachment round trip `local + translation == source`; `rotation=0 scale=1`; conservative `impact_region_local == local_bounds`; strictly monotonic LODs; byte-deterministic; intact `assets/cars/starter` unchanged + hash-checked; `release_inclusion=false`; no gameplay integration; M5.9/M7.8 open. It does **not** claim non-self-intersection, single-component connectivity, atomic output, `output_root`-relative paths, output cleaning, or full manifest re-verification.
- **Independence / hygiene:** I did **not** read `work/agents/release-resume-assets/result.md` or any other review. I did **not** mutate Git, create worktrees, spawn agents, or edit anything outside `work/agents/release-resume-assets-second-review`. All work ran on a **scratch copy** inside my dir (`scratch/src`); `PYTHONDONTWRITEBYTECODE=1`; `TMPDIR` inside my dir; outputs written only inside my dir. The snapshot was not modified (the pre-existing `__pycache__` in the snapshot was not used). Nothing is claimed that I did not run.
- **Environment:** Python `3.15.2`; Godot `4.7.2.stable.official.ed1daf0bf` (pinned; `validate_cosmetic_import.gd` requires exactly this and exits 2 otherwise). Standard-library-only tool.

## Verdict (one paragraph)

For the documented use — **preparatory, non-release, `release_inclusion=false` M5.9/M7.8 authoring** — the core safety properties **hold and are verified**: geometry is finite and non-degenerate; winding/normals agree; materials are the four recipe slots restricted to `body`+`trim` on parts; every emitted part is a closed, consistently oriented (outward, positive-volume) 2-manifold; attachment coordinates reconstruct source space to ~5e-7 m; per-part `triangle_count <= 200`; assembly stays within `TARGETS`; strictly monotonic LODs; additive reconstruction of intact + shells (+wing transfer; LOD2 simplifications); **byte-for-byte deterministic rebuild**; intact `assets/cars/starter` unchanged + SHA-256 checked; committed `assets/cars/cosmetic_prep` == fresh regeneration; pinned-Godot import + validator passes (114 checks, 0 failures, 42500 triangles); `schema`/slots/budget/hash/mutation tests are meaningful. **However, I found verified defects/safety gaps** (below). **No unsafe output is currently produced and validation is fail-closed**, but these are actionable. The strongest are **F1** (`read_obj`/`validate_output` not fail-closed to `CosmeticGenerationError`; `main` misses `ValueError`/`IndexError`/`OSError`, contract `return 2` broken), **F2** (no geometric **non-self-intersection** check; **some emitted LOD0 parts are self-intersecting** although they pass every topological check; `mounting_surface` unaffected but material can overlap), **F4** (hardcoded `OUTPUT_PREFIX` vs `--output`; emitted `part["path"]`/`body_path`/`debris_mesh` not `output_root`-relative), and **F5** (non-atomic output; output not cleaned; stale files persist; partial output on error). **Overall verdict: ACCEPT-WITH-RESERVATIONS for preparatory integration; do not treat emitted parts as proven non-self-intersecting or as runtime/release-ready.**

## Commands run (exact; on scratch copies inside my dir)

```sh
SRC=work/agents/release-resume-assets/source-1265fc5
MY=work/agents/release-resume-assets-second-review
mkdir -p "$MY/scratch/tmp"
cp -R "$SRC" "$MY/scratch/src"            # scratch copy; snapshot untouched
rm -rf "$MY/scratch/src/tools/car_visual_lab/__pycache__" "$MY/scratch/src/work"

# --- tests (23 total) ---  (workdir = "$MY/scratch/src")
env PYTHONDONTWRITEBYTECODE=1 TMPDIR="$MY/scratch/tmp" \
  python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v
# => Ran 23 tests in ~4.97s ; OK   (14 CosmeticPartTests + 9 GeneratorTests)

# --- generator: run twice, diff; rebuild same dir; validate; diff committed ---  (workdir = "$MY/scratch/src", repo-root .)
env PYTHONDONTWRITEBYTECODE=1 python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/out-a"
env PYTHONDONTWRITEBYTECODE=1 python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/out-b"
diff -r "$MY/scratch/out-a" "$MY/scratch/out-b"                 # => identical
cp -R "$MY/scratch/out-b" "$MY/scratch/out-b-keep"
env PYTHONDONTWRITEBYTECODE=1 python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/out-a"
diff -r "$MY/scratch/out-a" "$MY/scratch/out-b-keep"            # => identical (rebuild same dir)
diff -r "$MY/scratch/src/assets/cars/cosmetic_prep" "$MY/scratch/out-a"  # => identical (committed==regen)
env PYTHONDONTWRITEBYTECODE=1 python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/out-a" --validate
# => { "cars": 12, "checks": 114, "lods": 36, "published_target_overruns": [] } ; exit 0

# --- stale-file / non-atomic probe (scratch only) ---
touch "$MY/scratch/out-a/STALE.txt"
env PYTHONDONTWRITEBYTECODE=1 python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/out-a" >/dev/null 2>&1
test -e "$MY/scratch/out-a/STALE.txt" && echo "STALE FILE NOT REMOVED"   # => printed

# --- pinned Godot import + validator (private stage inside my dir) ---
ST=$MY/scratch/godot-stage; mkdir -p "$ST/assets/cars" "$ST/tools/car_visual_lab"
cp "$MY/scratch/src/tools/car_visual_lab/lab_project.godot" "$ST/project.godot"
cp "$MY/scratch/src/tools/car_visual_lab/validate_cosmetic_import.gd" "$ST/tools/car_visual_lab/"
cp -R "$MY/scratch/out-b-keep" "$ST/assets/cars/cosmetic_prep"
godot --headless --path "$ST" --import
godot --headless --path "$ST" --script res://tools/car_visual_lab/validate_cosmetic_import.gd
# => Godot v4.7.2.stable.official.ed1daf0bf
# => COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500 ; exit=0

# --- repo's own lab runner (base generator, scratch, private cache) ---
# "$MY/scratch/src/tools/car_visual_lab/run_validation.sh" --godot "$(command -v godot)" \
#   --project "$MY/scratch/src" --work-root "$MY/scratch/src/work/car_visual_lab"   # requires git-free scratch; see note

# --- malformed-OBJ robustness probes (scratch copies; my independent tests) ---
#  (a) garbage numeric token in `v`  -> ValueError, exit=1, traceback   [F1]
#  (b) bare `usemtl`                 -> IndexError                      [F1]
#  (c) missing slug.mtl              -> FileNotFoundError               [F1]
# --- `--output` mismatch probe (scratch) ---
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/weird-out"   # emitted part["path"] unchanged [F4]

# --- independent analysis (my own checker: scratch/analyze.py) + convex-containment self-intersection test ---
python3 "$MY/scratch/analyze.py" "$MY/scratch/out-a"                                          # scratch/analysis.json
# 78 parts; see F2/F3 numbers; plus separate convex-shell + point-inside test (see F2 evidence)
```

The exact `cd`/`workdir` used was `$MY/scratch/src`; repo-root passed as `.`. `PYTHONDONTWRITEBYTECODE=1` prevented `__pycache__` writes. `tempfile.TemporaryDirectory()` in tests used `$TMPDIR` inside my dir. Nothing wrote to the snapshot or anywhere outside `$MY`. (The repository `run_validation.sh` additionally requires a Godot binary, a `project/work` root, and its own scratch; it validates the base `assets/cars/starter` generator, not `cosmetic_parts.py`, and in my scratch it is not part of `test_*.py`; I verified the cosmetic tool directly instead. No engine self-intersection check exists.)

## What was verified (numbers from my runs on snapshot `source-1265fc5`)

### Geometry
- **Finite:** every emitted part vertex/normal finite; `read_obj` rejects nonfinite (`math.isfinite`, `cosmetic_parts.py:370`,`375`); `MeshBuilder.add_triangle` rejects nonfinite generated points (`generate.py:106-108`); `read_obj` `nan`/`inf`/`1e9999` rejected. Independent scan: `finite=true` for all 78 parts. (Caveat F1 for non-numeric tokens.)
- **Non-degenerate:** `MeshBuilder.add_triangle` `length <= 1e-10` rejects (`generate.py:100-103`); `read_obj` `cross_length <= 1e-10` rejects (`:401-402`); serialized `%.6f` re-parse re-checks. Independent scan: `degenerate=0` for all 78.
- **Winding vs normals:** `add_triangle` stores `cross/|cross|`; `read_obj` requires `alignment >= 1.0 - 1e-6` for **all three** stored normals vs geometric normal (`:403-407`); `vn` must be unit (`abs(Σv²-1) <= 1e-6`, `:375`); `%.8f` normal serialization (`generate.py:560`); `test_winding_normal_mismatch_is_rejected`, `test_invalid_normal_is_rejected`. Independent scan: `winding_bad=0`, `normal_bad=0`. Pinned Godot re-checks unit normals (`<=0.002`, `validate_cosmetic_import.gd:62`) + winding vs normals incl. Godot's winding reversal (`:72-75`), and `obj_contract.gd` for source (`:86-87`).
- **Outward orientation per component:** independent signed-volume scan — **every connected component has signed volume > 0** (`min component volume ~5.8e-4`); combined with edge-pairing this gives consistently outward closed components. (Caveat F2 self-intersection.)
- **Coordinate frame / dimensions:** `validate_recipe` requires `forward=-Z, up=+Y, origin=ground_projection_of_axle_midpoint` (`generate.py:599-605`), `recipe.dimensions == handling.dimensions` (`length_m,width_m,height_m,wheelbase_m`,`:606-611`), material order `MATERIAL_ORDER`, LOD keys `"0/1/2"`. `coordinate_frame` copied to car (`cosmetic_parts.py:304`) and re-emitted. Car `asset_id`, `display_name`. `car_id` match. `handling_recipe`/`visual_recipe` path + SHA-256 re-verified in `validate_output` (`:532-535`). `base.generate_mesh` produces wheels on `±wheelbase/2`, `wheel_center_y=radius`, `ground=0`; part-local recentering does not change source-space reconstruction. (Note: `cosmetic_parts` itself does **not** re-run `validate_recipe` in `validate_output`, and `read_json` doesn't `finite_number`-check `style`, but malformed recipes fail downstream in `add_triangle`/reconstruction/`intact source changed`.)
- **`%.6f` OBJ / `%.8f` normal serialization** (`generate.py:559-560`); faces `f a//a b//b c//c`, triangle-only, `usemtl`, `mtllib`, `o`, `MATERIAL_ORDER`, unshared per-triangle vertices ("triangle soup").
- **`local` = `recentered(part, pivot)`, `pivot = bbox center of part`, `local_bounds = local.bounds()`, `impact_region_local = local.bounds()`.**

### Material
- **Only `body`,`glass`,`tire`,`trim`** (`MATERIAL_ORDER`, `generate.py:25`,`add_triangle:91-92` `GenerationError` unknown material; `validate_recipe:612-613`). **Parts use only `body`+`trim`** (`test...mesh["materials"] <= {"body","trim"}`; verified). `read_obj` materials `- mtl_materials` rejected (`:548-549`,`572-573`); `mtl` parsed `newmtl`, ≤4 (`obj_contract.gd:5`,`97`); `material_triangle_counts` per part `Counter(material)` vs emitted (`:578-580`); `material_counts` filters zero (`:127-128`); sum checks (`:142-143`); `material_counts == ...`. MTL `Kd color_linear Ks 0.12 Ns d=1 illum=2` (`generate.py:570-589`), materials from recipe; `slug.mtl` written; `visual_recipe.json` copied byte-for-byte.
- **`assembly.material_triangle_counts` includes zero `glass:0,tire:0`** style keys (`validate_assembly` `:139-144`, `Counter.update`); parts' filtered. Not unsafe. (F7 not re-verified.)

### Topology
- **`coordinate_welded_manifold`** (`:483-520`) on serialized part + `read_obj`; exact-coordinate welding; each undirected edge count 2; opposite directed incidences `(a,b)` & `(b,a)` each 1; per-vertex link single connected cycle (`len==2` neighbors, BFS `len(seen)==len(link)`); non-empty. **"closed, consistently oriented 2-manifold after exact coordinate welding" — not indexed-mesh manifold** (`COSMETIC_PARTS.md`).
- `subtract_mesh` exact `face_key=(v_a,v_b,v_c,material)` multiset removal + `remaining[key] < count` guard (`:30-45`); `append_mesh` (`:48-50`); `recentered` (`:53-60`); `add_loft` convex ring + caps (`generate.py:217-250`); `add_box`; `add_wheel`; `add_wing`.
- **Verified independently:** all **78 parts** (12 cars × 3 LODs × {front_bumper,rear_bumper[,rear_wing]}): `undirected_all_2`, `directed_edges_ok`, `vertex_link_ok`, no coincident triangles, all-positive component volumes, `num_components ∈ {1,3,4}`, `max triangles=60`. **See F2/F3 caveats.**
- **Additive reconstruction:** `part_meshes == intact + 2 bumper_shells [+ wing] [- lamp_trim,wheel_trim at LOD2]` (`:260-269`); `validate_assembly(..., base.TARGETS[lod])` (`:270`,`:131-144`); `validate_output` independently rebuilds `expected` from `generate_mesh` + `bumper_shell` + `add_wing`, re-adds translated parts, `geometry_matches(..., 1e-5)`, `count == assembly.triangle_count`, `low<=count<=high`, strictly monotonic, `published_target_overruns==[]`.
- **LOD2:** triangular-prism 12-tri shells; `lod2_simplifications.lamp_triangles_omitted=4`, `wheel_hub_triangles_omitted=48`; `add_wheel` LOD2 filled disc + `trim` hub; `add_wing` LOD2 supports unless `supports_at_lod2`. `new_shell_triangle_count=12/...`; `shell_count` stable re-run (`:271-272`).
- **Parts `triangle_count`** vs re-parsed `len(faces)` + `<=200` (`:574`); per-part `material_triangle_counts`; `local_bounds`; `impact_region_local==local_bounds`; `sha256`.

### Attachment coordinates
- `attachment = {translation_m: pivot, rotation_degrees:[0,0,0], scale:[1,1,1]}` (`:230`,`:253`); `local + translation == source` **verified `max deviation ~4.99e-7 m`**; `validate_output` `geometry_matches(parsed_local, mesh_geometry(recentered(expected_part, translation)))` + re-translated re-assembly (`:583-604`); `test_attachment_mutation_is_rejected` (`+0.01` → `per-part geometry mismatch`).
- `pivot = ((min+max)/2 per axis)` of **whole part incl. appended lamps/supports**, not necessarily mounting-cap center. `local_bounds`/`impact_region_local` symmetric. `mounting_surface` string `closed_rear_cap`/`closed_front_cap`/`existing_closed_supports`; `loose_offset_m` front `[0,0,-.012]`, rear `[0,0,+.012]`, wing `[0,.006,0]`; `test...outward front/rear`; `debris_mesh` = LOD0 part; `damage_lods`; `part_id` `car.X.slot`; `slot`.
- **`impact_region_local` == `local_bounds`, conservative bounds, not calibrated contact regions** (`COSMETIC_PARTS.md`, manifest `limitations`).

### Triangle budgets
- `DETACHED_TRIANGLE_LIMIT=200` (`:18`,`:273-274`,`:574`); `base.TARGETS` (`generate.py:26-30`); `validate_assembly` `low<=count<=high`; `validate_output` `count` + `published_overruns`; no widening; `test_twelve...` + `test_budget_mutation_is_rejected`. `published_target_triangle_range`.
- **Measured assembly** (triangles, LOD0/LOD1/LOD2, all within `TARGETS`; strictly monotonic; `published_target_overruns=[]`; Godot `42500` total = 114 meshes): Comet `2316/880/256`; Sparrow `2316/880/256`; Slidewinder `2352/916/268` (+wing); Rook `2352/916/256`; Sandhammer `2352/916/256`; Prism `2352/916/256`; Vortex `2352/916/256`; Meridian `2340/904/256`; Trailbox `2412/976/272`; Longshot `2424/988/268`; Arrowhead `2388/952/260` (+wing); Thunderbrick `2352/916/256`. **Per-part max `60` ≤ 200.** (e.g. comet LOD0 front_bumper `60`=24 body+36 trim; rear `48`; slidewinder rear_wing `36`=12+24.) `material_triangle_counts`.

### Deterministic rebuild
- No RNG, no timestamps, no `PYTHONHASHSEED`-sensitive iteration on outputs (sorted `canonical_json`, `sorted(repr)` `canonical_geometry_hash`, `Counter`, fixed `MATERIAL_ORDER`, fixed `car_specs`, stable order); `canonical_json(indent=2, sort_keys=True, +\n)`; `obj_text` fixed formatting/order; `generated_date` not used here; `GENERATED_DATE` constant in base.
- **Two independent `generate()` runs → byte-identical** (`diff -r`, `test_byte_determinism_and_intact_preservation`, file list + bytes). **Rebuild into same (non-dirty) dir → identical.** `test_starter_bytes_preserved`. `intact` re-derived == committed + SHA-256 (`:180-183`,`:281-283`; `test...intact...`); `intact source changed` raise. **Committed `assets/cars/cosmetic_prep` == fresh regeneration** (`diff -r`). `generator.sha256`, `base_generator_sha256`, `assembly_geometry_sha256`, part/body/recipe/handling/intact SHA-256. `canonical_json`.
- **Caveats F5** (not cleaned/atomic) and **F4** (hardcoded `OUTPUT_PREFIX`) and **F11** (`input_revision` not verified). Determinism verified on this platform/Python; **not verified cross-platform** (see Limits).

### Limits for preparatory integration (stated + verified)
- `schema_version`, `status=preparatory_geometry_candidate`, `release_inclusion=false` (car + part + review), `origin=llm_script_generated`, `provenance`, `review.visual=software_proof_only_pending_review`, `reconstruction_contract`, `limitations`. `COSMETIC_PARTS.md`.
- **"No impact-event consumption, presentation director, debris physics, runtime nodes or gameplay integration."; no loose/detached animation/reset; no impact-event consumer; `impact_region_local` conservative; `mounting_surface` nominal; `loose_offset_m` nominal; debris=LOD0; `mounting`/`loose` not engine-applied; `M5.9`/`M7.8` open; `release_inclusion=false`.** Software proofs not engine screenshots/perf/visual approval. New bumper shells need art review; LOD2 simplifications.
- **No output consumer in repo:** `grep` shows nothing reads `assets/cars/cosmetic_prep` for gameplay; `validate_cosmetic_import.gd` is a prep check.

## Findings — actionable verified important defects

File paths relative to `work/agents/release-resume-assets/source-1265fc5/`. "Verified" = I reproduced on snapshot in scratch.

### F1 — `read_obj` / `validate_output` not fail-closed to `CosmeticGenerationError`; `main` misses `ValueError`/`IndexError`/`OSError`; contract `return 2` broken (Verified; important robustness/correctness; **not fail-open**)
`read_obj` (`tools/car_visual_lab/cosmetic_parts.py:352-414`) wraps only `path.read_text` `OSError`→`CosmeticGenerationError` (`:362-363`) and checks `math.isfinite`, but:
- **`:369`** `point = tuple(float(value) for value in fields[1:4])` → **`ValueError`** on non-numeric `v` token. Verified `v foo 0 0` → `ValueError: could not convert string to float: 'foo'`. (Same for `inf`/`nan` strings are `float`-parsed then `isfinite`-rejected, but `foo` → `ValueError`.) Also `len(point)!=3` after slicing `fields[1:4]` (`:370`) is **unreachable**; **extra `v` fields ignored** (OBJ `w`, `v x y z w`); `len(normal)!=3` after `fields[1:4]` unreachable + extra `vn` fields ignored.
- **`:374`** `normal = tuple(float(value) ...)` → `ValueError`.
- **`:379`** `material = fields[1]` (`usemtl`) → **`IndexError`** on bare `usemtl`. Verified. (`usemtl` extra tokens ignored.)
- **`:388-391`** `parts[0].isdigit() or not parts[1].isdigit()` then `int(parts[0])-1`/`int(parts[1])-1`. `str.isdigit()` returns **`True` for non-ASCII digits `int()` rejects** (e.g. `'²'.isdigit()==True`, `int('²')`→`ValueError`). Verified. (Generated OBJ is ASCII, but `read_obj` is also used by `validate_output`.)
- `main` **`:637`** `except (base.GenerationError, CosmeticGenerationError)` only. **`:633`** `--validate` path and `:636` `generate` path. **`ValueError`, `IndexError`, `OSError`, `FileNotFoundError`, `UnicodeDecodeError`, `TypeError`, `KeyError`, `json.JSONDecodeError`** (some JSON wrapped by `base.read_json`,`generation`...) propagate → **traceback, `SystemExit(1)`, not `cosmetic-part-generator: ...`, not `return 2`.** `COSMETIC_PARTS.md` documents `cosmetic-part-generator:` + `return 2`. Verified garbage-token `--validate` → `ValueError`, **exit=1**.
- **`validate_output` `:546`** `mtl_path.read_text()` **no `OSError` guard** → `FileNotFoundError`. `base.sha256_file` (`generate.py:41-42`, used `:532,534,535,552,555,570,571,581...`) `read_bytes()` no guard. `read_obj` `OSError` wraps OBJ only (`:362`). `read_json` wraps `OSError`/`JSONDecodeError` (`generate.py:49-56`).
- **`read_obj` `:388`** accepts `parts[0]=="0"` then `index=-1`... `if not 0<=index` rejects `0`. `parts[1]` `"0"`→`normal_index=-1` reject. (fine).
**Action:** wrap conversion in `try/except ValueError`, check `len(fields)>=4`, `len(parts[1])...`, `if len(fields)<2` before `fields[1]`, `str.isascii()`/regex, `int` try; wrap `mtl.read_text`/`read_bytes` `OSError`→`CosmeticGenerationError`; broaden `main` `except (base.GenerationError, CosmeticGenerationError, ValueError, OSError, KeyError, TypeError)` → `return 2`. **Safety note:** it still raises (no invalid output accepted) and `validate_output` won't return success on malformed input; impact is error-contract/robustness, not output corruption. Not a contract string violation in current valid outputs.

### F2 — No geometric non-self-intersection check; **some emitted LOD0 parts are self-intersecting**; `coordinate_welded_manifold` + `read_obj` + pinned Godot verify topology/normals only (Verified; important geometry-safety gap; **not a violation of the stated topological contract**, but `mounting_surface`/material-overlap safe)
- `coordinate_welded_manifold` `:483-520` checks edge-pairing + per-vertex link cycle; **not** global connectivity, **not** embeddedness, **not** self-intersection, **not** outward volume, **not** coplanar overlap. `read_obj` `:401-407`. `validate_output` `:576`. `append_mesh` `:48-50` + lamp transfer `:203-214`. `generate.py add_wing :440-462`. Godot `validate_cosmetic_import.gd:72-79`. `obj_contract.gd`.
- **Appended lamp trim boxes / wing supports are separate components appended in source space; they are not guaranteed inside the shell and can poke through it.**
- **Definitive independent check (shell is convex; appended component is a closed box; box has both inside & outside vertices ⇒ surfaces cross):**
  - `comet_front_bumper_lod0.obj`: convex shell; appended trim lamp components → inside=2/outside=6 and inside=2/outside=6 (+1 fully inside); `coordinate_welded_manifold==True`, `validate_output` passes, Godot passes.
  - `comet_rear_bumper_lod0.obj`: convex shell; two appended rear-lamp components → inside=4/outside=4 each; `coordinate_welded_manifold==True`.
  - `arrowhead_front_bumper_lod0.obj`: convex shell; appended lamp components → inside=2/outside=6, +1 inside; `coordinate_welded_manifold==True`.
  - `slidewinder_front_bumper_lod0.obj`: appended components fully inside convex shell (not self-intersecting). `slidewinder_rear_wing_lod0.obj`: supports touch blade bottom (`y==height-thickness`) but do not overlap blade volume; `coordinate_welded_manifold==True`.
  - **No coincident triangles** anywhere; **no component is inside-out**; **all 78 parts closed + edge-paired + linked + outward**.
- `COSMETIC_PARTS.md` promises "closed, consistently oriented 2-manifold" (topological) — **that still holds**; it does **not** promise non-self-intersection. But `mounting_surface: closed_*_cap` / `existing_closed_supports`, `impact_region_local`, and integration-readiness intuitions assume material doesn't overlap; `local_bounds` unaffected.
**Action:** add an embeddedness check (triangle-triangle intersection + coplanar overlap excluding shared-vertex adjacency + no component-inside-component + no component poking through another) and either (a) don't append lamp trim / wing supports that can intersect the shell, or (b) emit separate components explicitly + verify containment, or (c) document that parts are *closed 2-manifold* but **not necessarily non-self-intersecting** and re-examine `mounting_surface`.

### F3 — `coordinate_welded_manifold` does not verify single-component connectivity (Verified; **not a contract violation**, safety-gap clarification)
- `:483-520`. Per-vertex links single-cycle + edge-pairing per component; **no whole-mesh `len(components)==1`.** Emitted parts are **multi-component**: LOD0 bumper = shell + appended lamp boxes; rear_wing = blade + 2 supports; `num_components ∈ {1,3,4}`. All components closed/outward; reconstruction still exact. `COSMETIC_PARTS.md` says "closed, consistently oriented 2-manifold", which a disjoint union satisfies. But `mounting_surface` + "part" semantics + `validate_cosmetic_import` (checks per-surface, not global) don't establish connectedness.
**Action:** if "single closed component" is intended for integration, require `num_components==1`; else document multi-component. (Interacts with F2.)

### F4 — Emitted `part["path"]`, `body_path`, `debris_mesh`, `body_sha256` paths hardcoded under `OUTPUT_PREFIX`, not `output_root`-relative; `--output` accepts anything (Verified; important integration correctness; currently compensated by `validate_output`)
- `OUTPUT_PREFIX = Path("assets/cars/cosmetic_prep")` `:17`. `part["path"] = str(OUTPUT_PREFIX/slug/name)` `:224`,`:247`. `debris_mesh = str(OUTPUT_PREFIX/slug/slug_slot_lod0.obj)` `:233`,`:256`. `body_path = str(OUTPUT_PREFIX/slug/...)` `:280`. `part["sha256"]=sha256_file(local_path)` `:225`,`:248`. `intact_reference_path` repo `assets/cars/starter` `:282`.
- `main` `:629-630` `--output` → `args.output.resolve()`, default `repo_root/assets/cars/cosmetic_prep`. **No `OUTPUT_PREFIX` recompute; no guard `output_root` relative; no guard output != repo `assets/cars/starter` / repo root.** Files written to `output_root`, but `part["path"]`/`body_path`/`debris_mesh` always `assets/cars/cosmetic_prep/...`.
- **`validate_output` does NOT read `repo_root/part["path"]`; it uses `output_root / Path(...).relative_to(OUTPUT_PREFIX)`** (`:547`,`:555`,`:568`) + `Path(...).relative_to(OUTPUT_PREFIX)`. So `--validate` on `--output X` works. **But `part["path"].relative_to(OUTPUT_PREFIX)` throws `ValueError`** if path lacks prefix, and a consumer using `repo_root/part["path"]` reads the wrong location. Verified `--output scratch/weird-out` → emitted `part["path"]=assets/cars/cosmetic_prep/comet/comet_front_bumper_lod0.obj`, actual file in `scratch/weird-out/...`, `repo_root/part["path"]` resolves to committed `assets/cars/cosmetic_prep` (or nothing). `debris_mesh` unchanged.
- `COSMETIC_PARTS.md` documents `--output assets/cars/cosmetic_prep`; default matches.
**Action:** make `part["path"]`/`body_path`/`debris_mesh` relative to `output_root`, or always emit `output_root == repo_root/OUTPUT_PREFIX` + validate `part["path"]` resolves; reject `--output` overlapping `assets/cars/starter`. (At least document that paths assume `--output repo_root/assets/cars/cosmetic_prep`.)

### F5 — Non-atomic output; output directory not cleaned; stale files persist; partial output on error; no rollback (Verified; data-integrity/robustness; not output-corruption on success)
- `car_dir.mkdir(parents=True, exist_ok=True)` `:170`. `write_bytes`/`write_text` direct (not temp+rename, no fsync, no backup). `output_root.mkdir(...exist_ok=True)` `:345`. `manifest` written last `:346-348`; `written` list built `:163,174,200,220,243,348` **but not checked/removed/rolled back**. `visual_recipe.json` copied `:171`, `slug.mtl` `:173`, body `:199`, parts `:219,242`, `manifest.json` `:347`.
- **`CosmeticGenerationError` raised AFTER earlier cars/LODs/files already written:** `intact source changed` `:183`, `additive reconstruction failed` `:269`, `unstable bumper shell generation` `:272`, `detached part exceeds triangle limit` `:274`, `non-monotonic assembly LODs` `:277`, `inconsistent part slots` `:298`, `additive reconstruction failed`... `main` `return 2`. **No cleanup.** If `output==repo_root/assets/cars/cosmetic_prep`, partial artifacts remain (no manifest on first-run failure; stale manifest preserved on rebuild failure!).
- **Stale files in `output_root` are not removed.** Verified `touch out-a/STALE.txt`, rebuild → `STALE.txt` remains. `validate_output` only checks manifest-listed files; **extra files not rejected.** Rebuild-into-same-dir byte-identical **only because the tool overwrites every emitted file and adds none; a dirty output dir isn't reset.** `test_byte_determinism` + `run_validation.sh` use fresh `mktemp` + `diff -r`. `COSMETIC_PARTS.md`'s `evidence/determinism.diff empty` uses independent regenerations.
**Action:** generate into a temp dir + atomic `os.replace`, or `shutil.rmtree(output_root)`/clean emitted set first; verify emitted file set == `written`; reject extra files in `validate_output`; on failure leave output untouched.

### F6 — `assert_bounds_equal` `1e-6` vs `%.6f` + full-precision `local_bounds`; `geometry_matches` `1e-5`: zero margin (Verified fragile; **currently passes**, not a current failure)
- `assert_bounds_equal` `:476-480` `abs(value-target) > 1e-6`. `local_bounds = local.bounds()` full precision `:228`,`:251`. OBJ `%.6f` (`generate.py:559`). `read_obj` re-parse. `parsed_bounds` `:429-431`. `geometry_matches(..., tolerance=1e-5)` `:434`, `:598`,`:606`. `read_obj` `vn` `1e-6`, `alignment 1e-6`, `cross 1e-10`.
- **Measured across all 78 parts:** `max_bounds_diff ≈ 9.99e-7 < 1e-6` (strict `>`; `size` `0.384376 vs 0.384375`, diff `~1e-6`; `%.6f` + `max-min` ⇒ `|Δsize| <= 1e-6`; **no headroom; equality passes**). `max_reconstruction_deviation ≈ 4.99e-7 < 1e-5`. `local_bounds`==`impact_region_local`.
**Action:** make `assert_bounds_equal` tolerance `>=1e-5` (match `geometry_matches`) or emit `local_bounds` rounded to serialization precision; keep `1e-6` only if `%.6f` guaranteed + inequality audited. Not currently failing.

### F7 — `validate_output` does not re-verify several manifest fields (Verified; mutation-completeness gap; not output-corruption)
- Checks `schema_version`+12, `part_slots`, slot order, recipe/handling hashes, intact hash, body hash, part sha256, `triangle_count`, `material_triangle_counts`, `local_bounds`, `impact_region_local`, `attachment`, `sha256`, `coordinate_welded_manifold`, reconstruction, `assembly.triangle_count`, `TARGETS`, monotonic, `lod2...`.
- **Not checked:** `assembly_geometry_sha256` (`canonical_geometry_hash` `:122-124`,`:291`), `assembly.material_triangle_counts`, `assembly` vs reconstructed counts beyond `triangle_count`, `intact_triangle_count`, `new_shell_triangle_count`, `lod2_simplifications`, `mounting_surface`, `loose_offset_m`, `debris_mesh`, `part_id`, `slot` (slot order checked but id not), `path` consistency, `release_inclusion`, `status`, `schema` per part, `published_target_triangle_range`, `body_sha256`... `body_sha256` checked `:555`. `test_*` don't cover.
**Action:** recompute/verify `canonical_geometry_hash`, `assembly.material_triangle_counts`, `lod2_simplifications`, `intact_triangle_count`, `new_shell_triangle_count`, `mounting_surface`, `loose_offset_m`, `debris_mesh`, `part_id`, `release_inclusion`.

### F8 — `assembly.material_triangle_counts` includes zero-count keys; parts filter; inconsistent (Verified; minor)
- `validate_assembly` `:139-144` `counts_by_material.update(mesh.material_triangles)` (`mesh.material_triangles` has all 4 incl. `0`); `dict(sorted(...))`. `material_counts` `:127-128` filters `if count`. e.g. assembly `{"body":1064,"glass":40,"tire":960,"trim":252}`, part `{"body":24,"trim":36}`. `sum==triangle_count`. `canonical_json`. `test sum`.
**Action:** filter `>0` for symmetry. Not unsafe.

### F9 — `rounded_points` dead code (Verified; minor)
- `cosmetic_parts.py:417-418`, no callers.

### F10 — `read_obj` robustness details (Verified; minor; part of F1)
- `except OSError` only around `read_text` `:362`; not `UnicodeDecodeError` (subclass of `ValueError`, **not** `OSError`! `Path.read_text` `UnicodeDecodeError` → uncaught, F1).
- `float` `ValueError` (`:369`,`:374`). `int` `ValueError` (`:390`,`:391`,`:388 isdigit` unicode). `IndexError` `:379`.
- `len(point)!=3` `:370`, `len(normal)!=3` `:375` unreachable after `fields[1:4]`. extra fields ignored. `usemtl` no token `:379`. `material` `None` `:382`. `if not vertices or not faces` `:412`. `empty OBJ`.
- `edges` `Counter` built `:410-411` + returned `:414` **but never used** (`coordinate_welded_manifold` re-computes `:497-504`). `face_normals` returned, `parsed`... `face_normals` not used by `validate_output`.

### F11 — `input_revision` hardcoded; no check actual repo revision; `intact source changed` only compares committed files (Verified; provenance/limit; not output-corruption)
- `input_revision = "1265fc598d7e331a67cd2f1abf19f71b678456f8"` `:320`. `COSMETIC_PARTS.md` input revision. No git inspection. `intact source changed` `:183` `if committed.exists() and sha != intact_hash`. **`if committed does not exist`, no check.** If `repo_root` at another revision but `assets/cars/starter` regenerated committed... `intact source changed` may still... `intact_hash` computed vs `committed`. And `base.validate_recipe`. `handling`/`recipe` hashes output. But `input_revision` still says `1265fc...`.
**Action:** verify `input_revision` against `git rev-parse HEAD` (or drop); `raise` if `committed` missing.

## What I did NOT verify (honest limits)
- **Non-self-intersection is not checked by the tool;** my independent checker found the F2 cases; I did not run a full robust CGAL-grade tri-tri on every triangle pair beyond my own (imperfect) checker + a **rigorous convex-shell containment test** for the appended components + no-coincident + edge-pairing + outward-volume. My standalone `tri_tri`/SAT exploration produced false positives; **I only report F2 where independently confirmed by convex containment**, not from my buggy custom tri-tri. F2 "some emitted parts self-intersect" rests on convex-shell + inside/outside + closed-box, which is sound; **whether any *shell-internal* crossing exists in non-appended components is not fully proven** (not claimed by tool; not found).
- **Cross-platform byte-identity** (Windows `\` in `Path`, `str(OUTPUT_PREFIX/...)`, `str(Path(...))`, `json` newlines `\n`, `%` formatting, `repr`, `round`, `float`, `sorted`) — not run on Windows/Linux; code mostly portable but `part["path"]`/`body_path`/`debris_mesh` use `str(Path)` (see F4); `OUTPUT_PREFIX` matching `relative_to` would break if produced on one platform & read on another. Only verified on darwin/Python 3.15.2.
- **Cross-Python-version byte-identity** — not run across Python versions; `repr(float)`, `json` spacing, `round` stable in CPython; `dict`/`Counter` insertion + sorted; not guaranteed across 3.x vs other impls.
- **No Godot self-intersection / boolean / physics check;** `validate_cosmetic_import.gd` checks import + per-triangle + AABB + counts, **not** embeddedness; `obj_contract.gd` source checks; no `run_validation.sh` cosmetic variant; `render_cosmetic_proof.gd`/`proof_renderer.gd` are software raster proofs (not run; no visual approval). `COSMETIC_PARTS.md` evidence files not used as truth; I regenerated.
- **`run_validation.sh`** (base `generate.py`, requires Godot + `project/work`, `diff -r` vs committed `assets/cars/starter`, `failure_probe` rc=3, engine-error grep, `CHECKS_TOTAL...CHECKS_FAILED=0`, proof manifest) — not run end-to-end in scratch here; cosmetic tool verified directly.
- **`obj_contract.gd` `_valid_float`/`is_valid_int`** uses Godot; `is_valid_int` for `²`? not run on adversarial input.
- **No `mypy`/`ruff`/`pylint`;** `python3 -m py_compile` not separately asserted beyond successful `unittest discover`. No type-check/lint config for this tool in snapshot. (`generate.py`/`cosmetic_parts.py` typed; not verified.)
- **`json` `NaN`/`Infinity` acceptance** by `json.loads` + `read_json` no `finite_number` on all numeric recipe fields — `add_triangle` finite + reconstruction + `intact source changed` ultimately reject; **not exhaustively fuzzed.**
- **`geometry_matches` greedy order-dependent matching** within tolerance; not adversarially analyzed; `test_*` cover multiplicity/tolerance. `read_obj` `1e-6`/`1e-5`/`1e-10`.
- **`Counter` `-0.0` vs `0.0`** merge in `face_key`; `repr` in `canonical_geometry_hash` uses retained key; deterministic in practice; not exhaustively proven.
- **`add_signature_details`** only `car.trailbox`/`car.longshot`; appended trim; reconstruction verifies. `accents`.
- **`add_wing` `supports_at_lod2`, `wing.enabled`, `wing`...** recipes; `test_wing_presence...`.
- **Impact-event/debris/runtime** — out of scope; doc says none.
- **`release_inclusion=false`, `status`, `visual`** not machine-enforced beyond presence. `validate_output` doesn't re-verify `release_inclusion` (F7).

## Non-defects explicitly confirmed
- `MeshBuilder.add_triangle` rejects unknown material + nonfinite + degenerate (`generate.py:91-110`). `subtract_mesh` `remaining<count` guard. `validate_recipe`. `base.read_json`. `CosmeticGenerationError`/`GenerationError`. `--repo-root`. `read_only` intact; **no writes to `assets/cars/starter`; no handling/scene/collision modification** (`generate.py` doc; `cosmetic_parts` writes only `output_root`).
- **No `random`, no `time`, no `os.urandom`, no `PYTHONHASHSEED` reliance, no `set` iteration into outputs, no absolute paths, no `__file__` in outputs except `generator.sha256` of source.** `tempfile` only in tests.
- `read_obj` `OSError`→`CosmeticGenerationError`, `empty OBJ`, `nonfinite`, `invalid unit normal`, `invalid face`, `invalid face index`, `face index out of range`, `degenerate face`, `normal/winding mismatch`. `test_nonfinite`, `test_missing`, `test_invalid_normal`, `test_winding`, `test_open`, `test_slot`, `test_budget`, `test_attachment`, `test_bowtie`.
- `validate_output` `test_*` mutation tests. `published_target_overruns`.

## Summary of verdicts
- **Geometry safety:** verified finite, non-degenerate, CCW/outward unit normals, closed + oriented 2-manifold, exact reconstruction ~5e-7 m; **gap F2 (self-intersection unchecked + occurs), F6 (1e-6 boundary).**
- **Material safety:** verified 4-slot `MATERIAL_ORDER`, recipe-derived `slug.mtl`, `body`+`trim` parts, counts, defined-`usemtl`, `MAX_MATERIALS=4`, no unknown; **F8 minor.**
- **Topology safety:** verified; **F2 self-intersection, F3 not connectivity.**
- **Attachment safety:** verified `local+translation==source`, `rotation0/scale1`, conservative `impact_region==local_bounds`, `mounting_surface`, `loose_offset`, `debris`, `part_id`; **F4 hardcoded paths; F7 not re-verified; `mounting_surface` vs F2.**
- **Triangle budgets:** verified `200`, `TARGETS`, monotonic, `published_overruns==[]`, counts==re-parsed.
- **Tests:** 23 pass; meaningful invariants + mutation/negative; **F1/F10 untested malformed-OBJ; F2/F3/F7 untested; F5 untested stale/atomic; `rounded_points` F9.**
- **Deterministic rebuild:** verified byte-identical; **F5 not cleaned/atomic; F4; F11.**
- **Limits for preparatory integration:** hold; **not release-ready; `release_inclusion=false`.**

## Actionable recommendations (priority)
1. **F1** `read_obj` fail-closed + `main` catch `ValueError/IndexError/OSError/...` + `return 2` + wrap `mtl`/`sha256` reads + `isascii`.
2. **F2/F3** add embeddedness + connectedness verification; fix appended lamp/support protrusion or document multi-component + no self-intersection.
3. **F4** `output_root`-relative paths or enforce `output_root==repo_root/OUTPUT_PREFIX`; reject overlap.
4. **F5** atomic temp+`os.replace`, clean output, verify emitted set, no partial on error.
5. **F6** widen `assert_bounds_equal` to `1e-5` / round `local_bounds`.
6. **F7/F8/F10/F11** complete manifest re-verification; filter zero materials; unicode-safe; verify `input_revision`; remove `rounded_points`.

(Report written by independent review; no other review read; no Git/worktree/agent use; no edits outside `work/agents/release-resume-assets-second-review`; snapshot `source-1265fc5` unmodified.)

## Additional review

# Recheck of independent findings against **updated** `cosmetic_parts.py` (v2)

Scope: recheck every finding **F1–F11** recorded in `work/agents/release-resume-assets-second-review/result.md` (my independent review of **v1**, 648-line `cosmetic_parts.py`, schema `roadstorm.cosmetic_part_prep.v1`, `DETACHED_TRIANGLE_LIMIT=200`, `OUTPUT_PREFIX`) against the **updated** snapshot `work/agents/release-resume-assets/source-1265fc5/tools/car_visual_lab/cosmetic_parts.py` (**850 lines**, schema **`roadstorm.cosmetic_part_prep.v2`**, generator **`0.2.0`**, `COSMETIC_PARTS.md` updated, `test_cosmetic_parts.py` updated to 24 + `test_generator.py` 8 = 32 tests, `validate_cosmetic_import.gd` updated, committed `assets/cars/cosmetic_prep` updated). Constraints honored: no other review read; no Git mutations; no worktrees; no agents; **nothing edited outside `work/agents/release-resume-assets-second-review`**; **all scratch/output inside my assigned scratch dir** (`scratch/`); snapshot untouched; `PYTHONDONTWRITEBYTECODE=1`; `TMPDIR` inside my dir.

This is a scoped **recheck**, not a new full review. I re-read the updated source in full, re-ran the updated tests, regenerated, re-validated, re-run pinned Godot, diffed committed-vs-regen and run-twice, re-ran my independent convex/topology analysis, and **reproduced the fixes with explicit negative controls** (`scratch/negative_controls.py`, independent of the repo's own tests).

## Commands (exact; on scratch copy `scratch/src2`; workdir `scratch/src2`; nothing outside my dir)

```sh
MY=work/agents/release-resume-assets-second-review
cp -R work/agents/release-resume-assets/source-1265fc5 "$MY/scratch/src2"; rm -rf "$MY/scratch/src2/tools/car_visual_lab/__pycache__" "$MY/scratch/src2/work"

# updated tests (32)
env PYTHONDONTWRITEBYTECODE=1 TMPDIR="$MY/scratch/tmp2" python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v
# => Ran 32 tests ; OK   (24 CosmeticPartTests + 8 GeneratorTests)

# generate + validate
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/v2-a"
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/v2-a" --validate
# => {"cars":12,"checks":114,"lods":36,"published_target_overruns":[]} ; exit 0

# determinism + committed
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output "$MY/scratch/v2-b" >/dev/null
diff -r "$MY/scratch/v2-a" "$MY/scratch/v2-b"                 # => identical
diff -r "$MY/scratch/src2/assets/cars/cosmetic_prep" "$MY/scratch/v2-a"   # => COMMITTED_EQ_REGEN

# pinned Godot (private stage in my dir)
godot --headless --path "$MY/scratch/godot-stage2" --import
godot --headless --path "$MY/scratch/godot-stage2" --script res://tools/car_visual_lab/validate_cosmetic_import.gd
# => Godot v4.7.2.stable.official.ed1daf0bf ; COSMETIC_IMPORT_CHECKS=114 FAILURES=0 MESHES=114 TRIANGLES=42500 ; exit=0

# independent analysis + negative controls (my own code, scratch)
python3 "$MY/scratch/analyze.py" "$MY/scratch/v2-a"           # 78 parts; single component; outward; closed
python3 "$MY/scratch/negative_controls.py"                    # negative controls; see results
```

Pinned Godot `4.7.2.stable.official.ed1daf0bf`; Python `3.15.2`; updated repo tests use `unittest`. (My `analyze.py` has a known-imperfect custom tri-tri; **I rely only on its reliable checks** + rigorous **convex-shell containment** + the tool's `single_convex_component`.)

## Verdict (scoped)

**The updated v2 generator addresses my verified findings and is materially safer, still scoped to preparatory, `release_inclusion=false` use.**

- **F1 (malformed inputs / error contract) — RESOLVED.** Fail-closed `CosmeticGenerationError`, `read_text`/`read_bytes`, `ValueError→CP`, field-count, `isascii`, `usemtl`, missing/non-regular/symlink, `main` `return 2`, `validate_output` wraps. **Reproduced with negative controls** + `test_malformed_obj_controls_fail_closed`, `test_validate_main_returns_two_for_malformed_obj`.
- **F2 (geometry intersections / self-intersection unchecked + occurred on v1) — RESOLVED for emitted parts.** v1 appended lamp/wing-support components that could poke through shells; **v2 removes appended components entirely** (lamps + wing supports stay on body; only **convex wing blade** + **convex bumper shells** detach) **and adds `single_convex_component`** = `coordinate_welded_manifold` + `welded_component_count==1` + **convex inward-half-space**; `read_obj` normals/winding; Godot. **Verified 78 parts single convex closed outward, `materials=={'body'}`, no coincident, no self-intersection (v1 self-intersecting `comet_*_bumper_lod0`/`arrowhead_*`/`rear_wing` no longer emitted).** `COSMETIC_PARTS.md` **now explicitly scopes**: convex proof establishes embeddedness for generated parts, **no general triangle-intersection engine**, convex proof doesn't cover arbitrary body. **Reproduced with geometry negative controls.**
- **F3 (no global connectivity) — RESOLVED.** `welded_component_count==1`. **Reproduced.**
- **F4 (hardcoded `OUTPUT_PREFIX` vs `--output`; not output-root-relative) — RESOLVED.** `OUTPUT_PREFIX` removed; `part["path"]`/`body_path`/`debris_mesh` **output-root-relative POSIX**; `path_base="output_root"`; `intact_reference_path` repo-relative; `output_path` safe; `validate_output_location`; `--output` arbitrary output dir; `debris_mesh`. `validate_cosmetic_import.gd` resolves `res://assets/cars/cosmetic_prep/`+rel. **Reproduced.**
- **F5 (non-atomic; no cleaning; stale; partial-on-error) — RESOLVED.** sibling **staging**; **`validate_output(staging)`**; publish **directory `os.replace`**; **backup + restore**; cleanup; stale removal; reject extra/symlink; output-location guards. **Reproduced with `mock` negative controls** + `test_stale_files_are_removed_on_success`, `test_generation_failure_preserves_existing_output`, `test_publish_failure_rolls_back_existing_output`, `test_extra_output_file_is_rejected`.
- **F6 (`assert_bounds_equal` 1e-6 zero margin) — RESOLVED.** `1e-6 → 1e-5`. Measured `max local_bounds vs serialized ~3e-16`. `geometry_matches` `1e-5`.
- **F7 (incomplete manifest re-verification) — MOSTLY RESOLVED.** `_validate_output` now re-checks schema v2, `path_base`, `input_revision_verification`, `review.release_inclusion`, generator+base SHA, `validate_recipe`, recipe/handling hashes, `status`, `release_inclusion`, `part_slots`, `body_path`, `body_sha256`, `intact_reference_path`+`intact_reference_sha256`+`intact_triangle_count`, `new_shell_triangle_count`, `published_target_triangle_range`, `lod2_simplifications`, `part_id`, `part.release_inclusion`, `debris_mesh`, `material_triangle_counts`, `local_bounds`, `impact_region_local`, `attachment`(rot/scale + translation round-trip + reconstruction), `mounting_surface`, `loose_offset_m`, `assembly.triangle_count`, `assembly.material_triangle_counts`, `assembly_geometry_sha256`, `TARGETS`, monotonic, **complete file set + no symlinks**. **Remaining minor:** `part["path"]` content-verified but not string-matched to `slug/slot_lodN`; `attachment.translation_m` len/finite not pre-checked but `add_triangle`/`geometry_matches`+wrap reject; `coordinate_frame` `car` re-emitted + `validate_recipe`, `car.coordinate_frame` in manifest not separately diffed; per-part `schema`. **Not unsafe.**
- **F8 (`material_triangle_counts` zero keys) — RESOLVED.** filter `if count`; compared vs re-`Counter`.
- **F9 (`rounded_points` dead) — RESOLVED.** removed.
- **F10 (read_obj robustness + unused `edges`/`face_normals`) — RESOLVED.** `read_text`/`read_bytes`; `len==4`; `ValueError→CP`; `isascii`; `usemtl len==2`; `edges`/`face_normals` removed.
- **F11 (`input_revision` hardcoded, no git verify; `if committed exists`) — PARTIALLY RESOLVED / documented.** `input_revision` still hardcoded `1265fc...`; **`input_revision_verification="declared_source_export_revision_not_git_verified"`**; `COSMETIC_PARTS.md` "does not invoke Git to verify it"; **`if not committed.is_file(): raise`** (intact must exist); `sha256_file(committed)!=intact_hash` raise.

### `test_cosmetic_parts.py` (updated, 24) + `test_generator.py` (8) = 32, all pass
New/updated tests: `test_malformed_obj_controls_fail_closed`, `test_validate_main_returns_two_for_malformed_obj`, `test_output_paths_are_output_relative`, `test_stale_files_are_removed_on_success`, `test_generation_failure_preserves_existing_output`, `test_publish_failure_rolls_back_existing_output`, `test_extra_output_file_is_rejected`, `test_unsafe_output_location_is_rejected`, `test_manifest_release_and_hash_mutations_are_rejected`, `single_convex_component`/`welded_component_count`, `mesh["materials"]=={"body"}`, `"single closed convex"`, `test_open_part_surface_is_rejected`, `test_budget...`, etc.

## Finding-by-finding recheck table

| Finding (v1 `result.md`) | v2 status | Evidence / updated lines | Negative control / reproduction |
|---|---|---|---|
| **F1** `read_obj`/`validate_output` not fail-closed `CosmeticGenerationError`; `main` misses `ValueError/IndexError/OSError`; `return 2` | **Resolved** | `read_text`/`read_bytes` `:27-42`; `read_obj :427-495`; `v len!=4 :438`, `ValueError→CP :442`, `vn len!=4 :448`+`:452`, `usemtl len==2 :458`, `isascii+isdigit :469`, `int→CP :471-475`, `material None :463`, `empty :493`; `output_path :655-666`; `validate_output :815-821`; `main :839-841`; `generate :202-210` | `v foo 0 0`, `v 0 0`, `v 0 0 0 1`, `vn foo`, `vn…`, bare `usemtl`, `usemtl a b`, `f …1//²`, `f …١`, `nan`,`inf`,zero `vn`, missing part, missing mtl, extra, symlink, unsafe `..`, absolute, schema, `path_base`, release, `assembly_geometry_sha256` → **CP**; `main --validate` **rc=2 + `cosmetic-part-generator:`**; repo `test_malformed_obj_controls_fail_closed`, `test_validate_main_returns_two_for_malformed_obj` |
| **F2** no non-self-intersection; self-intersecting parts (v1 appended lamps/supports); convex not checked | **Resolved for emitted** + **scoped honestly** | appended `selected_lights`/`append_mesh(part,…)` **removed** `:285-308`; `wing_blade` convex `:117-127` (no supports); `if lod==2` lamps `:276-279`; `mounting_surface body_retained_closed_supports :326`; `single_convex_component :637-652`; `coordinate_welded_manifold :560-597`; `welded_component_count :600-634`; `read_obj :485-491`; `validate_output :763-764`; `MeshBuilder.add_triangle generate.py:91-110`; `obj_contract.gd`; `validate_cosmetic_import.gd:52-79`; `COSMETIC_PARTS.md` "convex half-space proof establishes embeddedness … no general triangle-intersection engine"; `limitations` "No arbitrary-mesh triangle-intersection proof is claimed." | 78 parts `single_convex_component==True`, `component_counts=[1]`, all-positive volume, no coincident, no appended comps; **v1 `comet_front_bumper_lod0`, `comet_rear_bumper_lod0`, `arrowhead_front_bumper_lod0`, `slidewinder_rear_wing_lod0` no longer self-intersecting**; negative: outward tetra→True, inverted→False, `coordinate_welded_manifold==True`+2-nested→`welded_component_count==2`→single_convex False, **non-convex closed corner-pulled cube**→`coordinate_welded_manifold==True`,`welded_component_count==1`,`single_convex_component==False`, repo `test_welded_manifold_rejects_bowtie_vertex`, `test_open_part_surface_is_rejected`; pinned Godot `114/0/42500`. **Still NOT a general arbitrary-mesh intersection proof; body not convex-checked; not a boolean union** (documented). |
| **F3** `coordinate_welded_manifold` no connectivity | **Resolved** | `welded_component_count :600-634`; `single_convex_component :637-652`; test `welded_component_count==1` | `coordinate_welded_manifold==True`+`welded_component_count==2`→`single_convex_component==False`; `test...` |
| **F4** `OUTPUT_PREFIX` hardcoded; `part["path"]`/`body_path`/`debris_mesh` not output-relative; `--output` arbitrary | **Resolved** | `OUTPUT_PREFIX` removed; `path_base="output_root" :394`,`:679`; `part["path"] :296`,`:319`; `debris_mesh :305`,`:328`; `body_path :352`; `.as_posix()`; `intact_reference_path :354`; `output_path :655-666`; `:714-717`,`:750-751`,`:810`; `validate_output_location :213-225`,`:833`; `main :831`; `test_output_paths_are_output_relative`,`test_unsafe_output_location_is_rejected`; `COSMETIC_PARTS.md` | `--output alt`→`part.path` still `slug/name`, file in alt, not `repo_root/part.path`, `validate_output(alt)` OK; `output_path` rejects `..`,absolute,missing,symlink; `validate_output_location` rejects repo, ancestor, `assets`,`assets/cars`,`starter`,`starter child`; output symlink; **`OUTPUT_PREFIX` absent**; Godot `res://…+rel`; committed==regen. (`intact_reference_path` stays repo-relative; consumers join `output_root`.) |
| **F5** non-atomic; no clean; stale; partial | **Resolved** | `generate :180-210`; `tempfile.mkdtemp` sibling `:183`,`:189`; `os.replace(output_root,backup) :191`,`os.replace(staging,output_root) :193`, restore `:194-198`,`:205-207`; `shutil.rmtree` `:200`,`:204`; `validate_output(staging) :187`; `validate_output_location`; `_validate_output` file-set `:809-811`; `test_stale…`,`test_generation_failure_preserves…`,`test_publish_failure_rolls_back…`,`test_extra…`; `COSMETIC_PARTS.md` "Output safety" | `mock._generate_staging` raise→output byte-identical + no `.staging-*`/`.backup-*`; `mock.os.replace` publish-fail→output byte-identical + sentinel + no leftovers; stale removed; extra rejected; rebuild-same-dir identical; **note** writes still not per-file atomic *within* staging (fine; staging+rename); on `--validate` no writes. |
| **F6** `assert_bounds_equal` `1e-6` zero margin vs `%.6f` | **Resolved** | `assert_bounds_equal :553-557` `1e-6→1e-5`; `local_bounds` `:300`,`:323`,`:324`; `generate.py:559` `%.6f`; `geometry_matches :511` `1e-5` | measured `max local_bounds vs serialized ~3e-16` (v1 was ~9.99e-7); `1e-5`. |
| **F7** `validate_output` incomplete | **Mostly resolved** (minor residuals) | `_validate_output :674-812` (see list) | mutations: schema v1, `path_base`, release, `assembly_geometry_sha256`, `mounting_surface`, `debris`, `part_id`, `loose`, `lod2`, `new_shell`, `published_range`, `intact_*`, `assembly.material`, `generator hash`, `body_path`, `status`, `part.release`, extra/missing/symlink → rejected; `test_manifest_release_and_hash_mutations_are_rejected`. **Residual minor** noted above. |
| **F8** `material_triangle_counts` zeros | **Resolved** | `validate_assembly :177` `if count`; `:796` `dict(Counter(...))`; `material_counts :161`; filtered; part `materials=={'body'}` | `material keys parts ['body']`; `assembly.material` checked; `sum`; `canonical_json`. |
| **F9** `rounded_points` dead | **Resolved** | removed | `hasattr`… no longer present. |
| **F10** `read_obj` minor + unused fields | **Resolved** | `read_text`; `len==4`; `ValueError→CP`; `isascii`; `usemtl`; `edges`/`face_normals` removed; returns `vertices/normals/faces/materials` | controls; repo `test_nonfinite`,`test_invalid_normal`,`test_winding`,… |
| **F11** `input_revision` unverified + `if committed exists` | **Partially resolved + documented** | `input_revision :392`; `input_revision_verification :393`; `COSMETIC_PARTS.md`; `if not committed.is_file(): raise :263-264`; `sha256_file(committed)!=intact_hash :265-266` | `input_revision`==`1265fc…`; `input_revision_verification`==`declared_source_export_revision_not_git_verified`; removing committed intact → `intact source missing`; changing committed → `intact source changed`; `validate_output` `intact reference missing or mislabeled`. **Not Git-verified.** |

### `result.md` v1 caveats re-evaluated
- **`result.md` "limitations not claimed" re `self-intersection`**: v1 doc didn't claim it; v2 now **checks convexity + single component** AND stops emitting self-intersecting parts AND **documents** residual (no arbitrary-mesh tri-tri; body not convex; not boolean union).
- **`result.md` v1 self-intersection evidence (F2)**: was verified on v1; v1 no longer current.
- **triangle counts**: identical numbers v1/v2 (`2316/880/256`, `2352/916/268`, …) because v1 added/removed symmetric totals; **but v2 parts differ**: no appended lamps; rear_wing `12` not `36`; `max part triangles 24`; `materials=={'body'}`; `mounting_surface body_retained_closed_supports`.

## Geometry / material / topology / attachment / budget verified on v2 (numbers)
- **Geometry:** `generate.py` unchanged base; finite; non-degenerate `1e-10`; CCW/outward unit `vn` `1e-6` + `alignment 1e-6`; `%.6f`/`%.8f`; `MeshBuilder.add_triangle`; frame `forward -Z up +Y origin ground_projection_of_axle_midpoint`; `validate_recipe`; `wing_blade` positive; `bevel`.
- **Parts:** `bumper_shell` convex `add_loft` (6-pt LOD0/1, 3-pt LOD2) + 2 caps; `wing_blade` convex `add_box`; `recentered`; `pivot` bbox; `attachment {translation, rot0, scale1}`; `local+translation==source ~5e-7/3e-16`; `geometry_matches 1e-5`; `local_bounds`==`impact_region_local`; `mounting_surface`; `loose_offset`; `debris_mesh`; `part_id`; **single convex body component**.
- **Body:** `intact - blade [-lamp_trim(LOD2)][-wheel_trim(LOD2)]`; lamps + wing supports retained; additive reconstruction `intact+2 shells[+blade]-…`; `mesh_geometry`; `canonical_geometry_hash`==`counter_geometry_hash`.
- **Material:** `MATERIAL_ORDER body/glass/tire/trim`; `validate_recipe`; `slug.mtl` `Kd/Ks/Ns/d/illum`; `mtl_text`==emitted; `mtllib`; **parts `body` only**; `material_triangle_counts`; undefined rejected; `MAX_MATERIALS`. `glass`/`tire` only on body.
- **Budget:** `DETACHED_TRIANGLE_LIMIT=200`; `base.TARGETS`; `validate_assembly`; `_validate_output`; `published_target_triangle_range`; monotonic; `published_overruns=[]`; `triangle_count==len(faces)`; **measured part max `24`, assembly `2316/880/256` … `2424/988/268`, `TARGETS` met, `42500` total Godot.** LOD2 `lamp_triangles_omitted=4`,`wheel_hub_triangles_omitted=48`.
- **Determinism:** no RNG/time/env; `canonical_json`; sorted; `%`; `POSIX`; `sha256`; `canonical_geometry_hash`; `repr`. two runs byte-identical; rebuild same dir; committed==regen; `test_byte_determinism…`. **Atomic publish.** (cross-platform/cross-Python not re-run on v2; see below.)
- **`CosmeticGenerationError`/`GenerationError`; `main return 2`; broad catch.**

## `scratch/negative_controls.py` results (independent; my 3 "FAIL"s were my own test-construction bugs, NOT tool defects; verified separately)
45 checks, **42 PASS**; my 3 test bugs: (a) my `nan` insert added a field (tool rejected `invalid vertex field count`, still fail-closed; repo `test_nonfinite_vertex_is_rejected` covers `nonfinite vertex`); (b) my symlink check expected message `"symlink"` but tool rejected `output file set mismatch` (still rejected; `any(is_symlink...)`); (c) my `notched_cube` was a tetrahedron (always convex). **Independently re-verified**: symlink rejected; non-convex closed single-component corner-pulled cube `coordinate_welded_manifold==True && welded_component_count==1 && single_convex_component==False`; parts `materials=={'body'}`; body has body/glass/tire/trim.

## Remaining verified minor residuals (not important defects; not output corruption)
- **F7 residual:** `part["path"]` content-verified + safe + in file-set but not string-matched to `slug/slug_slot_lodN`; `attachment.translation_m` len/finite relies on `add_triangle`/`geometry_matches`+wrap; `car.coordinate_frame` re-emitted + `validate_recipe`, not separately diffed vs `car['coordinate_frame']`.
- **F11:** `input_revision` hardcoded + `input_revision_verification=...not_git_verified`; no Git.
- **`read_obj`** still `1e-6` unit/alignment; `single_convex_component` `1e-6`; `add_triangle` `1e-10`.
- **`geometry_matches`** greedy order-dependent within `1e-5`.
- **`Counter` `-0.0`/`0.0`** merge; `repr` retained-first; deterministic.
- **`assert_bounds_equal`** `1e-5`.
- **cross-platform `Path`/`.as_posix()`**: `part["path"]` etc `.as_posix()`; `intact_reference_path` `str(Path)`. On Windows `str(Path)` for `handling_rel`/`recipe_rel` `assets/cars/starter...`. `handling_recipe.path`... uses `str(handling_rel)`. `intact_rel.as_posix()`. `intact_reference_path` `str(Path(...))`. Could differ `\`. Not run on Windows.
- **cross-Python** `repr(float)`, `json`, `round`, `sorted` not re-run across versions.
- **`json` `NaN`/`Infinity`** `json.loads` + `read_json` no global `finite_number`; downstream `add_triangle` finite + `validate_recipe` + reconstruction reject; not exhaustively fuzzed.

## Honest limits (unchanged + updated)
- `single_convex_component`/`coordinate_welded_manifold` = topological + convexity on **generated** parts; **no general triangle-intersection engine; body not convex; not a boolean union; `1e-6` slack.** `COSMETIC_PARTS.md`.
- Software Godot proofs; `validate_cosmetic_import`; `obj_contract`; not engine screenshots/perf/visual; `M5.9`/`M7.8` open; `release_inclusion=false`; `status=preparatory_geometry_candidate`; `visual=software_proof_only_pending_review`; new shells need art; LOD2 simplifications; conservative `impact_region`; `mounting_surface`/`loose_offset` nominal; `debris=LOD0`; no impact consumer/runtime/physics/reset.
- `input_revision_verification`.
- updated repo `evidence/` not used as truth; regenerated.
- `run_validation.sh` base-lab not run on v2 here; cosmetic verified directly.
- no mypy/ruff.

## Final verdict
**ACCEPT-WITH-RESERVATIONS (updated; reservations reduced).** On the updated `source-1265fc5` v2: **F1,F2,F3,F4,F5,F6,F8,F9,F10 resolved; F7 mostly resolved (minor residual); F11 partially resolved + documented; my v1 self-intersection finding no longer applies.** 32/32 tests pass; `--validate` 12/36/114 + `published_overruns=[]`; pinned Godot `114/0/42500`; committed==regen; deterministic; atomic; fail-closed; **78 single-convex-closed-outward `body`-only parts; `max part 24 ≤ 200`; `TARGETS`; attachment round-trip; `release_inclusion=false`.** **Residual minors** above. **No verified important defect remains** in my rechecked set on v2. **Preparatory integration only; not runtime/release-ready.**

(Recheck; no other review read; no Git/worktree/agent; no edits outside `work/agents/release-resume-assets-second-review`; snapshot unmodified.)
