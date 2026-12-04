# Cosmetic-part preparation generator

This opt-in tool is bounded M5.9/M7.8 authoring preparation. It does not integrate cosmetic damage into the race. Input revision: `1265fc598d7e331a67cd2f1abf19f71b678456f8`. Generator `0.2.0` emits manifest schema `roadstorm.cosmetic_part_prep.v2`; output paths are output-root-relative.

## Approach

`cosmetic_parts.py` imports the existing deterministic generator rather than forking its body, cabin, wheel or material code. For each of the twelve recipes and each LOD it emits:

- a body mesh with only the convex wing blade partitioned out; lamps and wing supports stay on the body;
- separate closed front and rear bumper shells in part-local coordinates;
- a separate convex wing blade when the recipe enables one;
- an attachment translation, conservative local impact bounds, loose offset and LOD0 debris-mesh reference;
- hashes and reconstruction records in `assets/cars/cosmetic_prep/manifest.json`.

The intact monolithic OBJ files must exist and remain unchanged; their hashes are checked on every run. Assemblies equal the intact triangle/material multiset plus two new closed shells, with the wing blade transferred rather than duplicated. LOD2 uses twelve-triangle triangular-prism shells and omits the existing four lamp triangles and 48 wheel-hub trim triangles. This preserves the original published ranges without changing their values:

| LOD | Original and enforced range |
| --- | --- |
| 0 | 1500–3000 |
| 1 | 600–1000 |
| 2 | 150–300 |

All detached part meshes are at most 200 triangles. OBJ output remains triangle soup with unshared vertex indices. Every part is checked as a single closed, consistently oriented convex 2-manifold after exact coordinate welding: each undirected edge has two opposite directed incidences, every welded vertex link is one connected cycle, there is one connected component, and every vertex lies in every face's inward half-space. This is not an indexed-mesh manifold claim. The convex half-space proof establishes embeddedness for these generated parts without claiming a general triangle-intersection engine. Lamps and wing supports are not detachable components, eliminating the reviewed shell/lamp and blade/support intersections. Source OBJ normals must be finite unit vectors aligned with conventional counterclockwise face winding; Godot-imported meshes are separately checked for unit normals and clockwise winding. Reconstruction matching preserves material, winding, vertex order and duplicate multiplicity with a `1e-5 m` tolerance.

## Output safety and paths

Generation runs in a sibling staging directory, validates the complete file set, then publishes by directory rename. A failed generation or validation leaves an existing output untouched. A failed publish restores the backup. Successful replacement removes stale files. Validation rejects extra files, symlinks and unsafe paths. Output locations overlapping the repository root or `assets/cars/starter` are refused.

Manifest `path`, `body_path` and `debris_mesh` values use POSIX separators and are relative to `output_root`, not the repository. `intact_reference_path` remains repository-relative. Consumers must join output paths to the selected output directory. The declared input revision records the source export used for this prototype; the tool does not invoke Git to verify it.

Malformed OBJ numbers, field counts, material records and non-ASCII indices fail closed with `CosmeticGenerationError`; the CLI prints `cosmetic-part-generator:` and exits 2.

## Commands

Run from the source-export root:

```sh
python3 -m unittest discover -s tools/car_visual_lab -p 'test_*.py' -v
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output assets/cars/cosmetic_prep
python3 tools/car_visual_lab/cosmetic_parts.py --repo-root . --output assets/cars/cosmetic_prep --validate
```

`validate_cosmetic_import.gd` and `render_cosmetic_proof.gd` run against a private Godot project containing only the generated assets, `lab_project.godot`, `proof_renderer.gd` and those scripts. The exact commands and logs are recorded in `evidence/` and the task result.

## Evidence

- `evidence/python-tests.log`: original and new regression tests.
- `evidence/validation.json`: twelve cars, 36 LODs, reconstruction and original-budget validation.
- `evidence/determinism.diff`: empty diff between independent regenerations.
- `evidence/godot-validator.log`: pinned Godot import and triangle/AABB checks.
- `evidence/proofs/cosmetic_contact_sheet.png`: all twelve cars, LOD0/LOD2 side pairs in manifest order.
- `evidence/proofs/starter_views.png`: Comet, Slidewinder and Sparrow LOD0 front/side/rear/top.
- `evidence/proofs/isolated_parts.png`: starter bumper and wing meshes in local coordinates.

## Review controls

The independent reviews' supported findings are covered by regression tests: duplicate triangle multiplicity, tolerance boundaries, coordinate-welded bowtie rejection, single-component convexity, invalid normals, winding/normal disagreement, outward front/rear loose offsets, missing/open parts, attachment/budget/manifest mutations, malformed-OBJ exit status, stale-file removal, failed-generation preservation, publish rollback and unsafe output locations. Each emitted part is independently compared with regenerated local geometry before aggregate reconstruction. See `evidence/review-reproduction.log` and `evidence/second-review-reproduction.log`.

## Limits

The software proofs rasterize Godot-imported meshes with fixed lighting. They are not windowed engine screenshots, perceptual approval, dynamic-LOD tests or performance evidence. New bumper shells need art review. LOD2's triangular prism and omitted lamp/hub trim are explicit simplifications, not final art. Only the wing blade detaches; its supports remain on the body. The convex proof covers detachable parts, not arbitrary body geometry or a boolean union. Impact boxes are conservative local bounds rather than calibrated contact regions. There is no impact-event consumer, loose/detached animation, debris simulation, runtime node assembly, reset integration or gameplay change. M5.9 and M7.8 remain open.
