# Candidate creative-asset and model registry evidence

Date: 2026-12-03

Scope: populate `assets/manifest.json` with the existing candidate artifacts for
the original UI font, the three starter-car visual/LOD families, the race-theme
WAV/score, the four engine-family loop families, and the Surge/Switch
learned-style actor/model-card families. This
record is provenance registration only. It claims no release approval, rights
clearance, M4B acceptance, M5 acceptance or release readiness. No Git or agent
mutation was performed.

## Registered entries

| Stable ID | Category | Output paths | Candidate source |
| --- | --- | --- | --- |
| `font.roadstorm_geometric_ui_regular` | `ui_font` | `assets/fonts/roadstorm_ui.ttf`, `assets/fonts/roadstorm_ui_manifest.json` | `docs/evidence/original-ui-font-20261202.md` |
| `car.comet_starter_visual` | `starter_car_visual` | Comet LOD0/LOD1/LOD2 OBJ and `comet.mtl` | `docs/evidence/starter-car-visuals-20261202.md` |
| `car.slidewinder_starter_visual` | `starter_car_visual` | Slidewinder LOD0/LOD1/LOD2 OBJ and `slidewinder.mtl` | `docs/evidence/starter-car-visuals-20261202.md` |
| `car.sparrow_starter_visual` | `starter_car_visual` | Sparrow LOD0/LOD1/LOD2 OBJ and `sparrow.mtl` | `docs/evidence/starter-car-visuals-20261202.md` |
| `music.race_theme_candidate_01` | `race_theme_music` | `assets/audio/race_theme_candidate.wav` | `docs/evidence/original-race-theme-20261203.md` |
| `audio.engine_family_loops_candidate_01` | `vehicle_engine_audio` | Twelve idle/load/coast WAVs across four families and `engine_family_manifest.json` | `docs/evidence/engine-family-loops-20261203.md` |
| `model.style_surge_ppo` | `learned_opponent_model` | Surge `actor.json`, `model_card.json`, `summary.json` | `docs/evidence/learning-styles-20261202.md` |
| `model.style_switch_ppo` | `learned_opponent_model` | Switch `actor.json`, `model_card.json`, `summary.json` | `docs/evidence/learning-styles-20261202.md` |

Each entry records the recipe or generator source, the exact regeneration
command, technical metrics taken from the nested family manifest or evidence,
the intended `CC0-1.0` scope, a link to `provenance/OWNER_AUTHORITY.md`, review
limitations, lineage and `release_inclusion: false`. The nested family
manifests remain the detailed per-family records; the asset manifest exposes the
stable IDs, output paths and SHA-256 values.

## Exact commands and results

Run from the checkout root:

```sh
tools/asset_manifest_lab/run_checks.sh
```

Result:

```text
checked 8 entries, 34 unique output paths
candidate registry checks: PASS
manifest: assets/manifest.json
root:     .

asset manifest validation: PASS (0 error(s), 0 warning(s))
```

The focused checker is `tools/asset_manifest_lab/check_candidates.py`. It
verifies the required contract field groups, unique stable IDs, output/hash
completeness and on-disk SHA-256 matching, single ownership of each output
path, first-party `CC0-1.0`, resolvable rights records, visible
`OI-01`/`OI-02`/`OI-03` references, and `release_inclusion: false` /
`status: pending` for every entry.

The full contract validator was also run directly:

```sh
python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes
```

Result: `PASS (0 error(s), 0 warning(s))`.

## Follow-up review correction

The independent `54e31e2` review found stale recorded music hashes and prose
that still described the pre-engine seven-entry registry. The race-theme
`technical.source_sha256` now matches the nested manifest's five source hashes,
and `technical.manifest_content_sha256` matches the nested content hash
`3d33a8ac...`. The focused checker recomputes that content hash and rejects
source/content mismatches; two deliberate in-memory mutations were detected.
The current registry result is eight entries and 34 unique output paths.

The recorded hashes were checked against the working tree with:

```sh
shasum -a 256 assets/fonts/roadstorm_ui.ttf \
  assets/fonts/roadstorm_ui_glyphs.json \
  assets/fonts/roadstorm_ui_manifest.json \
  assets/cars/starter/manifest.json \
  assets/cars/starter/comet/* \
  assets/cars/starter/slidewinder/* \
  assets/cars/starter/sparrow/* \
  assets/audio/race_theme_candidate.wav \
  assets/audio/race_theme_manifest.json \
  tools/learning_pilot/artifacts/styles/surge/* \
  tools/learning_pilot/artifacts/styles/switch/* \
  tools/learning_pilot/styles.json
```

All recorded output hashes matched. Source and nested-manifest hashes are
recorded in each entry's `technical` group so they remain discoverable without
being misrepresented as shipped outputs.

## Populated-registry test repair

The first populated registry broke Windows manifest tests that still required an
empty shipped manifest and staged only that manifest into bare fixture roots.
The tests now validate the populated registry against the real checkout, stage
all referenced files for guard controls, and retain an explicit empty-registry
fixture. Local verification passes 212 tests with 14 expected Windows-only
skips plus `--check-hashes`; hosted Windows execution remains to be rerun.
Registry-hashed JSON, OBJ and MTL files are explicitly marked `eol=lf` so
Windows checkouts preserve the recorded bytes instead of converting them to
CRLF.

## Unresolved provenance and review limits

- **Rights are not cleared.** `OI-01` remains open. The known authoring route is
  `pi-stepfun` / `step-5-preview`; its release-rights disposition remains
  unresolved under `OI-03`. No LongCat route produced these candidates.
  Entries use the first-party `not_applicable` service-terms sentinel because
  no generation service produced these creative outputs directly; this is not a
  provider-terms verification.
- **No release inclusion.** Every entry sets `release_inclusion: false` and
  `review.status: pending`. No M5 or M4B acceptance is claimed.
- **Font:** production candidate only; independent coordinator image review,
  final visual approval, localization, accessibility and release-rights
  acceptance remain open.
- **Starter cars:** visual mesh candidates only; no collision, contact proxy,
  handling, physics or scene integration. The coordinator review covers only
  static software proofs; final in-engine review remains open.
- **Race theme:** no capable independent listener or human has approved the
  file. An isolated pinned-Godot import and loop-configuration lab passed
  (47 checks, 0 failed); audible seam quality, the default compressed-import
  decoder, in-game mix and LUFS/true-peak measurement remain unverified. The
  nested manifest now records `bits_per_sample: 16`, matching the actual
  16-bit PCM WAV.
- **Learned actors:** bounded PPO pilot. Surge finished 81/81 held-out
  episodes; Switch finished 63/81 and is retained as failed evidence, not an
  acceptable learned rival. No desirable tactical style, integrated-runtime
  proof or M4B acceptance is established.
- **Unknown facts stay unknown.** Reviewer, approval revision and final rights
  conclusions remain unknown; no missing fact was invented to satisfy a field.

## Engine-family registration update

The engine-family candidate adds one stable entry, `audio.engine_family_loops_candidate_01`,
covering four families (`light_high_rev`, `rally_raspy`, `muscle_low`,
`exotic_smooth`), three variants each (`idle`, `load`, `coast`), and the
engine-family manifest. The entry records all 13 output paths and SHA-256
values, recipe/generator, exact regeneration command, Python version, seed,
common and per-loop technical metrics, source hashes, and the known authoring
route `opencode` / `deepseek-v4.1-flash-free`, job
`ff26a92c-b073-4cdf-bc35-ed55f5f8fbfc`.

The final focused run reports 8 entries and 34 unique output paths, with
engine-family counts of 4 families, 12 WAVs, 1 manifest, 1/1 technical checks
and 9/9 deliberate-failure probes. The focused checker now cross-checks the
engine entry's output set, route/job, regeneration details, technical values,
family-manifest content hash and evidence counts. The full asset-manifest suite
passed 212 tests with 198 passed, 14 reviewed Windows skips, 0 failed and 0
errors. The full contract validator with `--check-hashes` passed with 0 errors
and 0 warnings; all 13 engine-family output hashes matched.

The first validator run rejected an extra `authoring.job_id` field. The job is
recorded in the required `authoring.agent` value instead. No engine assets or
engine lab files were changed.

Engine-family review remains `pending` with `release_inclusion: false`. Rights
remain open: OI-01, OI-02 and OI-03 remain visible. The `opencode` /
`deepseek-v4.1-flash-free` route has no row or captured terms in
`provenance/PROVIDER_TERMS.md`; its provider-term and output-dedication status
must be resolved before release inclusion. No release-rights clearance is
claimed.

No listening approval, Godot import/decoder, runtime loop or seek, compressed
encoding, four-player mix, gain staging, loudness, true-peak or M5 acceptance is
claimed. Numerical seam checks do not establish audible continuity. Two
diagnostic nearest-centroid misclassifications remain: light idle is nearest
the exotic centroid, and rally load is nearest the light centroid.
Byte-identical regeneration was demonstrated only on the tested macOS/Python
host.
