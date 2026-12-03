# Car content expansion source evidence, 2026-12-03

Scope: nine additional fictional source recipes and a focused validation lab.
This is source-content evidence only. It is not M7 acceptance, visual approval,
measured handling validation or release readiness. All new recipes remain
`provisional`, their coefficients are unmeasured, and no final art or release
inclusion is claimed.

These nine files are extra candidate recipes. They are not the twelve-car
launch roster from `docs/GAME_DESIGN.md`, which already consists of the three
starters plus nine reward recipes. The lab's twelve-recipe count means the
three starters plus these nine candidates.

The shared checkout began at `3306d28`. Concurrent untracked course files and
the M4B plan were left untouched. No Git mutation, subagent or central
scene/asset-manifest edit was performed.

## Added recipes

Each file is directly under `content/cars/`. All use source schema `1.1.0`,
the existing rounded-box contact proxy, explicit dimensions/mass, a finite
three-point handling acceleration curve, standard Engine/Tires/Chassis upgrade
levels 0/1/2, and honest deferred `unknowns`. Role and stock/garage metadata live
in the existing open `presentation.garage` subtree. It records stock loaner
availability, stock 0/0/0 levels, upgrade levels and the absence of final art.
No schema extension was needed.

| Car ID | Display name | Role |
| --- | --- | --- |
| `car.sunvale_balanced` | Sunvale 240 | balanced |
| `car.kitsune_drift` | Kitsune Sidestep | drift |
| `car.aerion_gt` | Aerion GT | high-speed |
| `car.bramble_rally` | Bramble Trail | rally |
| `car.ironbellow_v8` | Ironbellow V8 | muscle |
| `car.vexar_exotic` | Vexar Strada | exotic |
| `car.solace_touring` | Solace Touring | balanced |
| `car.nightjar_rally` | Nightjar RX | rally |
| `car.solstice_exotic` | Solstice Concept | exotic |

The lab validates these nine together with the unchanged Comet, Slidewinder
and Sparrow starters: twelve total recipes, twelve unique IDs. Roles span all
six requested families without changing product scope or the central roster.

## Exact commands and results

Working directory: `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.

```sh
python3 tools/car_content_lab/run_validation.py --summary-out work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary.json
```

Result: exit 0, `CAR_CONTENT_LAB_PASS recipes=12 checks=496 negatives=9`.
The 496 Python/lab checks include 416 checks executed inside pinned Godot
`4.7.2.stable.official.ed1daf0bf`; the Godot summary was
`CHECKS_TOTAL=416 CHECKS_FAILED=0 MAPPED=12`. The committed handling mapper,
handling validator, car draft mapper and car validator all passed on all
twelve recipes. Every motor tuning field was present and finite.

```sh
cp work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary.json /tmp/car-content-summary-first.json
python3 tools/car_content_lab/run_validation.py --summary-out work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary-repeat.json
cmp /tmp/car-content-summary-first.json work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary-repeat.json
rm /tmp/car-content-summary-first.json
```

Both independent runs passed 496 checks with nine negative controls. `cmp`
exited 0, so the complete summaries, including hashes and diagnostics, were
byte-identical. Each new recipe also passed in-memory byte-for-byte
regeneration with its canonical content hash recomputed.

```sh
sh tools/car_recipe_schema/run_tests.sh
```

Result: exit 0, 98 tests, `OK`, in 0.446 seconds. Private log:
`/var/folders/f8/bxkwrb8s42sc84xfq33fylvh0000gn/T//car-recipe-tests.egWrhO/tests.log`.
The existing schema checker was not modified.

```sh
git diff --check
```

Result: exit 0, no output. The new files are untracked and were not staged.

## Validation and negative controls

`tools/car_content_lab/run_validation.py` uses the canonical checker for
strict JSON parsing, motor-ready schema conformance and canonical content
hashes. It adds cross-file identity and garage metadata checks, distinct
recipe fingerprints, finite numeric/envelope checks, curve ordering,
top-speed/drag reconciliation and deterministic regeneration. The drag check
retains the starter convention of deriving from the declared top-speed cap and
allows the starters' nine-decimal rounding.

Godot receives a disposable staged project with private XDG
cache/config/data/TMPDIR paths and bounded commands. It does not use a shared
`.godot/` cache. The staged sources are copied from the exact checkout.

Nine negative controls were rejected with their expected path diagnostics:

1. Duplicate car ID.
2. Duplicate curve speed.
3. Descending/negative curve speed.
4. Negative curve acceleration.
5. Non-JSON `NaN` literal.
6. Decimal overflow with no finite binary64 value.
7. Missing `handling.reverse_trigger_speed_m_s`.
8. Missing `presentation.garage.role`.
9. Stale content hash.

The Godot probe separately exercises actual mapper refusals for missing
handling metadata, `NAN`, an unordered curve and out-of-envelope dimensions.
Full diagnostics are recorded in the JSON summaries.

## Hashes

Canonical content hashes cover canonical JSON with `content_hash` removed.
File SHA-256 covers the exact bytes on disk.

| Recipe | Canonical content hash | File SHA-256 |
| --- | --- | --- |
| Comet | `383953a1efd31e18b073238df693123275260c4a2f7f85da6e1f98aa139fa4d6` | `cd7460f7dd961d6ad5c580508054e828f81e3eaeb6f56773e8c8073b39fc2423` |
| Slidewinder | `cb14912cd47f938435c6046cb072719d8cd64f0757c89b2f539d183ff96005a4` | `3178c71dd8d0caa7549d9ea1bf1d221d3cfc454879339741cac0257da4c1121b` |
| Sparrow | `f183d338490e00b04bd22272924a66e1d6d395bae6959cd62e3a7ed09dafd40d` | `a41edc143a5468a1e27509e1cae15a2b785ba9bd1442f054f42040ee4fd29d60` |
| Sunvale 240 | `0adb9889da9390c3c747a91204f7e0bddb4d8ef3ab562ed0762eca635773ac7d` | `3f0257c6cabda59017bd4670ddeb3f2e277d5497ffbf055cd85db96257a0827f` |
| Kitsune Sidestep | `6a5f88168b3f62f37fb2faaa7ac776e4e9ce5ca9a944d31a28bc1649a01124f8` | `eb4dfee2fe580f27d617703bdfe87d6f3d7d7337c625987c31e84096a7fba4be` |
| Aerion GT | `35b5766e06c576eb403f24184356d009babf718b80bf2cfc93c28ff34bec2cd4` | `f304fb5f730646eda30f284e45c1bf98dc98681124de1344edbbd58d783081a3` |
| Bramble Trail | `f4dc029c78ab0d1b4fb79e5dfe578a04516895302037f9e3c97a2212619762c0` | `8de19501c93edc0f68b844d2689527679f1145aa1163a30875766dbf7f963422` |
| Ironbellow V8 | `9f05777ddbf8aaa4bc12cbb14d376bd804b08a940aac3f3e436c1f92c7e44aa6` | `30fe617b7ebeb08266bcc4deddb34a966c6bb31da071c64c279b02f145f8ce51` |
| Vexar Strada | `7dc929924d7d488f6e2e8bdffaf7838f860c0de537a63e6a4c09f2da8822a120` | `e151fab522bbce49627460f0ee170a7cae9ee5cef4edd7b4e64f377baae745fa` |
| Solace Touring | `3b22a05af956750eeb76d1a86c243553374e3d1b8414154e175ddabada8119b8` | `3d45c77ee43be8db390786adfc7a62dc8fb880dc4bdf580e479b1416cfd5286d` |
| Nightjar RX | `023eb690a4a10a7325954c96e45c9b50320f4c23a9602837fecb2625c32759f3` | `b5cbec47a3bb4cbfe45990bcc877f2fc6517d66aafd2c32d250a04564090015a` |
| Solstice Concept | `b64f78b2e1aba083d8a7771a80fab707d7060627be345b888023950df2c1d9c5` | `193d34799ecc9f5ac97408855906d4084f2549bd50cf6550a302fbecbe69d4a6` |

Lab artifacts:

| Path | SHA-256 |
| --- | --- |
| `tools/car_content_lab/run_validation.py` | `91f745b0bd146a6ceef6d9bc4c220c61228c60d09a863f65393c541f5da76dda` |
| `tools/car_content_lab/validate_mapping.gd` | `e055b0613016402583e47cb157153f849d26368df72f640998d6d40d957efb27` |
| `tools/car_content_lab/lab_project.godot` | `6837133aac1b2b0687496c5f556d4785492a37c6e0bc14962c689910e61b7be6` |
| `tools/car_content_lab/README.md` | `0359399c0c2822991dbe1fcf85132c2e36c46bf5e1c25bcb58941ea48e5772ea` |
| `work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary.json` | `02082a4bfbdc7193ca0f1fbacf988be4ddd8e32195a00a008f898aab1cb6420c` |
| `work/agents/ad9c8924-c738-457f-8e2a-afaa2dcd6e80/lab-summary-repeat.json` | `02082a4bfbdc7193ca0f1fbacf988be4ddd8e32195a00a008f898aab1cb6420c` |

## Limitations

- No car was driven. Lap pace, drift competitiveness, surface behavior, contact
  response and handling calibration remain unmeasured.
- The typed mapper is a partial draft mapper. Presentation, engine top speed,
  upgrades and several handling families remain deferred there; source schema
  validation does not make them runtime-ready.
- No mesh, paint, icon, final art, export package, central scene or
  `assets/manifest.json` entry was generated or modified.
- No visual review, M7 acceptance, CI run, pull request or release approval is
  claimed. This evidence is limited to source content and the checks above.
