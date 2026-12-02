# Original geometric UI font and coverage proof

Date: 2026-12-02  
Job: `3e7670db-5597-4d7b-97f3-2eb438be9cdc`  
Source revision at the recorded run: `cca8423e610a3839f87545f6415f687ca041166b`

## Scope and result

Created an original geometric UI typeface candidate named **Roadstorm Geometric
UI Regular** from explicit polygon and quadratic Bezier recipes. The committed
artifacts are a deterministic TrueType font, editable glyph JSON, a provenance
manifest, and documentation. No system font, downloaded font, external font
pack, or named typeface copy was used.

The font has 78 TrueType glyphs: `.notdef` plus 77 mapped characters. The mapped
inventory is A-Z, a-z, 0-9, space, period, comma, colon, semicolon, hyphen,
slash, parentheses, percent, plus, apostrophe, question mark, exclamation mark,
and underscore. The underscore is an additional diagnostic/UI character.

This is a production candidate only. No M5 acceptance, release-rights clearance,
or visual approval is claimed.

## Artifact hashes

| Path | SHA-256 |
| --- | --- |
| `assets/fonts/README.md` | `685658b6523caf1e2b8251580ebd02710ebbb5669a76150869a52a9dbe9475d5` |
| `assets/fonts/roadstorm_ui.ttf` | `f976a079c977a6df9d44bb08ef77eb4613b0c404ed6c593bc6718f14719b2a50` |
| `assets/fonts/roadstorm_ui_glyphs.json` | `c742f890440541a4254cfdfb5bd5255baa60858ef08ed84a9f3b02c306d7df28` |
| `assets/fonts/roadstorm_ui_manifest.json` | `3c5441929dd5236fb967c5e3051b31b10eba7e3c13301bd430037b06b82dae7a` |
| `tools/font_lab/README.md` | `2ce07530cfe430c62cfeceb5491aac3e185c049e0c61a5d3ed439b764565bce1` |
| `tools/font_lab/generate_font.py` | `1adb79c73c294da04b6dab66e2b474a58ca9ba2a64a8e510d48d80281f438695` |
| `tools/font_lab/validate_coverage.py` | `609e2bb8a8b0142063690ab66b1bba2c4b4a3451ec31a7055fedaa9cb930225f` |
| `tools/font_lab/font_lab.gd` | `48a7de075627c849ab6de02c3d8e45a78259c7df13cceb9c20659cac94b9cc98` |
| `tools/font_lab/font_lab.tscn` | `9a0ad2f10c47923d2cf7cffe1e21a330c896969a173f5129ffaa62467dbd8ec4` |
| `tools/font_lab/project.godot` | `1873de50b132dd1d32537c513c234ba496c34a6889a20b676ecf402e3e378760` |
| `tools/font_lab/render_proof.py` | `66c7cc9b64b9f23249aad4b12185d1d0f6e718a90c8df92129f3ee4bcb51acf8` |
| `tools/font_lab/run_validation.sh` | `ab13bf4dae71180eaeb592cd70b58d611abdffa6c09280dc6d92c455022dca47` |

The TTF is 7,700 bytes. Its `head` timestamp is the fixed Mac/OpenType epoch
value `3870492800` (2026-12-02 00:00:00 UTC). The manifest records `seed: null`
because no randomness is used.

## Toolchain and exact commands

The committed learning environment supplied `fontTools==4.69.1`. The pinned
engine was Godot `4.7.2.stable.official.ed1daf0bf`. Pillow `13.0.0` was used
only to rasterize the proof sheet from the actual TTF.

Regeneration and deterministic verification:

```sh
SOURCE_SHA=$(git rev-parse HEAD)
work/learning-venv/bin/python tools/font_lab/generate_font.py \
  --source-sha "$SOURCE_SHA"
work/learning-venv/bin/python tools/font_lab/generate_font.py \
  --source-sha "$SOURCE_SHA" --verify
```

The final generation command reported:

```text
status: generated
font_sha256: f976a079c977a6df9d44bb08ef77eb4613b0c404ed6c593bc6718f14719b2a50
font_bytes: 7700
manifest_sha256: 3c5441929dd5236fb967c5e3051b31b10eba7e3c13301bd430037b06b82dae7a
glyph_count: 78
cmap_character_count: 77
fonttools_version: 4.69.1
```

Complete isolated validation:

```sh
ROADSTORM_GODOT_LOCK="$PWD/work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc/godot-test.lock" \
  tools/font_lab/run_validation.sh
```

A job-local lock was used for this recorded run because the shared Godot test
lock was held by an unrelated learning-evaluation process. The runner defaults
to the shared lock and accepts `ROADSTORM_GODOT_LOCK` for isolated use. Every
engine call remained bounded: up to 600 seconds waiting for the lock and 120
seconds for the engine child, with a 5-second kill grace.

The runner staged only `assets/fonts/roadstorm_ui.ttf`, its manifest, and the
lab project into:

```text
work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc/font-lab-run/stage
```

It used private `HOME`, `TMPDIR`, and XDG directories under the same ignored
job directory. It did not import or write the shared project `.godot/` cache.

## Font structure and metrics

`fontTools` reload reported:

```text
tables: GlyphOrder head hhea maxp OS/2 hmtx cmap loca glyf name post
glyphs: 78
cmap characters: 77
units per em: 1000
hhea ascent/descent/lineGap: 800 / -200 / 0
OS/2 typo ascent/descent: 800 / -200
OS/2 cap height / x-height: 700 / 500
head created / modified: 3870492800 / 3870492800
```

The generator rejects missing required recipes, degenerate contours, non-space
glyphs without outlines, outlines outside their advance width, and any
non-null seed. It normalizes clockwise outer contours and counterclockwise
holes. Digit advances are all 600 units. The provenance manifest records each
glyph's bounds.

## Literal coverage

Command:

```sh
work/learning-venv/bin/python tools/font_lab/validate_coverage.py \
  --root . --font assets/fonts/roadstorm_ui.ttf --json
```

Result: **pass**.

```text
required characters: 77
font cmap characters: 77
extracted literals: 34
extracted files: 5
extracted unique characters: 53
missing required: 0
unsupported extracted characters: 0
```

Extracted files:

```text
scenes/main_menu.tscn
scenes/ui/speed_hud.tscn
src/boot/game.gd
src/presentation/speed_hud.gd
src/race/classic_calibration.gd
```

The negative control staged a scene containing `☃`. Coverage returned exit 1,
reported `status: fail`, and identified `U+2603` as unsupported. This proves the
validator fails loudly instead of passing vacuously.

### Extraction limits

The extractor is a deliberately small lexical pass, not a GDScript parser. It
covers scene `text` properties, UI-named constants containing `LABEL`, `TEXT`,
or `HINT`, direct `.text` literals, `_set_label_text(...)` literals, and
`_show_diagnostic(...)` literals. It does not resolve concatenation, `%`
formatting substitutions, translation, resource-backed strings, computed
labels, or input-derived text. Runtime strings assembled from simulation values
remain outside this proof until their UI integration is reviewed.

## Pinned-Godot FontFile proof

The isolated project imported successfully under Godot
`4.7.2.stable.official.ed1daf0bf`. The normal lab passed **19 checks, 0
failed**:

- TTF loads directly as `FontFile`.
- Family/style metadata is `Roadstorm Geometric UI` / `Regular`.
- Supported-character count is 77.
- Ascent, descent, and line height are 800, 200, and 1000 at size 1000.
- `allow_system_fallback` is disabled and the fallback list is empty.
- Digits have equal tabular advances.
- Every required character resolves to a non-`.notdef` glyph.
- The resolved authored inventory, including `.notdef`, is 78 glyphs.
- Representative HUD/menu strings execute `FontFile` draw calls.

Normal marker:

```text
FONT_LAB_PASS checks=19 failed=0
```

The deliberate wrong-expectation control requested 79 glyphs. It ran the same
19 checks, failed exactly the resolved-inventory check, and exited 3:

```text
FONT_LAB_FAIL checks=19 failed=1
```

No script or engine error remained in the normal log.

## Proof sheet

The actual TTF was rasterized with Pillow into:

```text
work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc/proof-sheet.png
```

Proof-sheet SHA-256:

```text
d753de5020b66d84b02262316a01657e46a7fa58533c48a46aa8eb7de977ba9f
```

Metadata:

```text
work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc/proof-sheet.json
```

The sheet is 1600 x 2462 pixels and contains uppercase, lowercase, digits,
punctuation, representative HUD strings, menu strings, and the TTF hash at
32 px and 48 px (150%). The worker opened the rendered sheet for gross
generation-defect inspection only. Coordinator image review and visual
approval remain separate and are not claimed here.

### Coordinator proof-sheet review

The coordinator independently inspected `proof-sheet.png` and
`glyph-inspection.png` with image-viewing capability after the worker completed
the artifact. At 32 px and 48 px, the alphabet, digits, punctuation and
representative HUD/menu strings are legible, glyphs are visually distinct, and
no obvious glyph collision or clipping appears in the supplied strings. The
geometric silhouette is consistent across the inventory.

This is a limited static proof-sheet review only. It does not approve final
background contrast, 125% scaling, four-player layouts, long runtime strings,
localization, controller glyphs, hinting/kerning quality, or in-game motion
readability. Those gates remain open.

## Triangle and geometry limits

This artifact is a 2D outline font. Triangle counts, mesh budgets, LODs,
collision shapes, Jolt geometry, normals, and scene-geometry metrics are not
applicable to the TTF or glyph recipes. The Godot lab proves resource loading,
metrics, cmap resolution, fallback configuration, and draw-call execution; it
does not measure rasterized triangle count, GPU cost, or presented FPS.

## Remaining perceptual and accessibility gaps

- No coordinator or human visual approval has been recorded.
- The proof covers 32 px and 48 px only. Native HUD sizes, 125% scaling,
  four-player split-screen, long localized strings, and contrast on final
  backgrounds remain unverified.
- The font has no authored TrueType hinting programs or OpenType kerning/feature
  tables. It relies on engine/rasterizer autohinting and metric spacing.
- The coverage extractor is best-effort and does not replace runtime string
  auditing as UI features are added.
- The candidate covers the current authored Latin UI inventory, not general
  Unicode, localization scripts, accessibility icons, or controller glyphs.
- CC0 is the intended treatment for the original glyph creative material, but
  this evidence file is not a release-rights acceptance or trademark clearance.

No M5 acceptance claim is made.
