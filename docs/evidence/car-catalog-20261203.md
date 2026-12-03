# Twelve-car launch source catalog validation

Date: 2026-12-03. Scope: source identity, declared design order, roles, exact
recipe hashes and strict parsing only. This is not handling, visual, M7, export,
platform or release acceptance.

## Result

PASS. The catalog contains exactly the twelve launch recipes in the task's
declared order: three starters, then rewards_a, rewards_b and rewards_c in the
listed path order. The nine provisional top-level recipes are neither members
nor modified. Every entry is provisional with `release_included: false`.

The committed Python validator passed 17 cases. The committed GDScript loader,
imported and executed by pinned Godot, passed 17 cases plus seven API checks
(24 checks total), with zero failures. Both accepted the committed catalog and
rejected every negative control with its required finding.

## Role provenance

`docs/GAME_DESIGN.md` lines 164-176 provide the launch table. Its Unlock column
explicitly labels Sparrow, Comet and Slidewinder as Starter. None of the twelve
recipes has `presentation.garage`, so no recipe role metadata was available or
invented. The reward roles below classify the table's explicit Silhouette and
character text using the existing catalog role vocabulary. These are documented
design classifications, not claims about measured handling.

| Order | Car ID | Display name | Role | Design basis |
| --- | --- | --- | --- | --- |
| 1 | car.sparrow | Sparrow | starter | Starter; compact hatch |
| 2 | car.balanced_starter | Comet | starter | Starter; balanced roadster |
| 3 | car.slidewinder | Slidewinder | starter | Starter; sports coupe |
| 4 | car.trailbox | Trailbox | rally | Boxy rally hatch |
| 5 | car.longshot | Longshot | muscle | Broad muscle coupe |
| 6 | car.meridian | Meridian | exotic | Long grand tourer, fast sweepers |
| 7 | car.prism | Prism | exotic | Low exotic wedge |
| 8 | car.rook | Rook | rally | Rally sedan |
| 9 | car.sandhammer | Sandhammer | muscle | Low racing pickup, weighty |
| 10 | car.arrowhead | Arrowhead | exotic | Prototype-inspired closed coupe |
| 11 | car.thunderbrick | Thunderbrick | balanced | Eccentric compact racing van, agile |
| 12 | car.vortex | Vortex | exotic | Rounded mid-engine coupe |

The loader enforces these launch roles and also checks recipe garage metadata
when present. The design document does not define a separate Meridian or
Thunderbrick role taxonomy; the choices above preserve the existing role
vocabulary and are recorded here for review.

## Exact source hashes

| Source path | SHA-256 |
| --- | --- |
| content/cars/starter/sparrow.json | a41edc143a5468a1e27509e1cae15a2b785ba9bd1442f054f42040ee4fd29d60 |
| content/cars/starter/comet.json | cd7460f7dd961d6ad5c580508054e828f81e3eaeb6f56773e8c8073b39fc2423 |
| content/cars/starter/slidewinder.json | 3178c71dd8d0caa7549d9ea1bf1d221d3cfc454879339741cac0257da4c1121b |
| content/cars/rewards_a/trailbox.json | 833f22e25fc6d574aa1f6450bdaa8a5d6473b1ac6a88018db433e99024100d09 |
| content/cars/rewards_a/longshot.json | 4a434e947ee7f94e67ae3111439850fb414a6f9d769494e507db3d7ba1cd5d70 |
| content/cars/rewards_a/meridian.json | edc27b7fe65e89b407bf2c5fb103cf6a4dfcb3b10c5de31e248be9700f674e3f |
| content/cars/rewards_b/prism.json | fccca5e3bfb484db2f8e96508ec27b55911296e0a636ebbc822c169a2bdfdc19 |
| content/cars/rewards_b/rook.json | 102b79056dac9c473b48dcda695bd0f5d1200ec0a3c0dfaf6378336812629a55 |
| content/cars/rewards_b/sandhammer.json | dd49f0cb76a2bac94865097503070cbf98c9bb701b8de8463fac53b1050d4433 |
| content/cars/rewards_c/arrowhead.json | 5b9ac5cafd0e1b93e72163690fbb91fd38a607ff0abd0d827dbfb4099f12efa7 |
| content/cars/rewards_c/thunderbrick.json | 9949bbaed5ff43a8248ed08d7d0279246389313300203b7f41cdf37f5134b56b |
| content/cars/rewards_c/vortex.json | d80ec74a4005660633cfbebe999f87f7d30d8c2f1e774b5c7ec20a2792db132e |

All source recipes declare revision `0.1.0`, schema `1.1.0` and status
`provisional`; the loader verifies these against each entry.

Validated artifact hashes:

| Artifact | SHA-256 |
| --- | --- |
| content/cars/catalog.json | 240a14706a507739416796bd13239e1ba59d777a4982e5490b90d887935d741f |
| src/data/car_catalog.gd | 31ef7a81c9011b640bb7ad006835060d7fd834b438c3c50339c93f60637e572d |
| tools/car_catalog_lab/run_validation.py | ac4baff40dabfc33c7f4df31cddd9ffc85b64407e3070898edf3fb0fc97d5a9f |
| tools/car_catalog_lab/validate_catalog.py | f31c40b4272e0e38cd8ae50768a5c4b4ce2d2a24451cd459ec267c34addeaf23 |
| tools/car_catalog_lab/validate_loader.gd | a9b0b406cb7d2c6b70462d3c54b98d15c8b7776448edf593c6116e3a69976579 |
| tools/car_catalog_lab/lab_project.godot | 422de9c682258e9096817e64af977ce14ac9112a54a2956ce1ed50ba0cb91938 |

## Commands and environment

Run from the repository root. Python was 3.15.2. The final end-to-end command
was:

```sh
PYTHONDONTWRITEBYTECODE=1 python3 tools/car_catalog_lab/run_validation.py \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --timeout 120 --summary-out work/agents/car-launch-catalog-coordinator-summary.json
```

Result: `CAR_CATALOG_LAB_PASS python=17 godot=24 entries=12`.

The runner copied the committed loader, lab scripts and twelve actual source
files into a disposable `/var/folders/.../car-catalog-lab-*/source` stage. It
set `TMPDIR`, `XDG_CACHE_HOME`, `XDG_CONFIG_HOME` and `XDG_DATA_HOME` to a private
stage cache, and checked the engine version against
`tools/toolchain/pin/engine.txt`. The exact generated engine invocations were:

```sh
/Applications/Godot.app/Contents/MacOS/Godot --version
/Applications/Godot.app/Contents/MacOS/Godot --headless --editor --path /var/folders/f8/bxkwrb8s42sc84xfq33fylvh0000gn/T/car-catalog-lab-i17xkxrw/source --import
/Applications/Godot.app/Contents/MacOS/Godot --headless --fixed-fps 60 --path /var/folders/f8/bxkwrb8s42sc84xfq33fylvh0000gn/T/car-catalog-lab-i17xkxrw/source --script res://tools/car_catalog_lab/validate_loader.gd -- --manifest=/var/folders/f8/bxkwrb8s42sc84xfq33fylvh0000gn/T/car-catalog-lab-i17xkxrw/cases.json --result=/var/folders/f8/bxkwrb8s42sc84xfq33fylvh0000gn/T/car-catalog-lab-i17xkxrw/loader-result.json
```

The stage was removed by `TemporaryDirectory` after success. The coordinator
summary is `work/agents/car-launch-catalog-coordinator-summary.json`; it records
17 Python cases, 24 GDScript checks, twelve source files and zero failures. The
durable evidence is this document and the validation code.

## Negative controls

All controls passed in both validators unless noted:

| Control | Required finding |
| --- | --- |
| Reversed entry order | catalog-order |
| Duplicate car ID | duplicate-id |
| Stale file SHA-256 | stale-hash |
| Path traversal / noncanonical path | source-path |
| Missing entry | catalog-cohort |
| Unknown status | status |
| Provisional with release included | release-included |
| Duplicate source path | duplicate-path |
| Extra entry field | entry-fields |
| Missing entry field | entry-fields |
| Nonfinite NaN in catalog | invalid-json |
| Nonfinite 1e999 in catalog | invalid-json |
| Duplicate JSON key | invalid-json |
| Unknown role | role |
| Wrong launch role | role |
| NaN recipe with matching updated hash | source-invalid |

Python reports all applicable findings; Godot returns the first required
finding. The reversed-order Python case also reports source-path mismatches,
which is expected because paths must follow declared order. The NaN recipe
control alters only the private staged Sparrow bytes, updates the staged hash,
and verifies that strict parsing rejects the source independently of hashing.

## Limitations

- Godot prints `WARNING: Exponent too high` while converting the deliberate
  `1e999` control in its number parser. The loader still rejects it as
  nonfinite and the overall check passes. This warning is expected test output,
  not evidence of accepted invalid content.
- Validation uses a minimal private Godot project and copied source bytes. It
  does not import the full game project or touch the shared `.godot/` cache.
- No handling simulation, rendering, screenshots, gameplay, M7, upgrade,
  packaging, platform launch or release criteria were tested.
- Reward roles are design-text classifications because the recipes have no
  garage role metadata. No recipe or central manifest was modified.
- No Git mutation, staging, commit, push, agent spawn or art generation was
  performed by this task.
