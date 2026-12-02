# Roadstorm Geometric UI font candidate

This directory contains an original geometric UI typeface authored for
Roadstorm Racer!. It is a production candidate, not an approved visual or
release asset.

## Artifacts

- `roadstorm_ui_glyphs.json`: editable polygon and quadratic Bezier glyph
  recipes. Coordinates use a 1000 units-per-em grid.
- `roadstorm_ui.ttf`: deterministic TrueType output with 79 glyphs, including
  `.notdef` and 78 mapped characters.
- `roadstorm_ui_manifest.json`: generator/input/output hashes, fontTools
  version, metrics, glyph bounds, deterministic timestamp, seed state, and
  provenance limits.

The mapped inventory is A-Z, a-z, 0-9, space, period, comma, colon, semicolon,
hyphen, slash, parentheses, percent, plus, apostrophe, question mark,
exclamation mark, underscore, and degree sign. The underscore is an extra
diagnostic/UI character; U+00B0 supports the HUD drift label.

## Design and metrics

The family/style are `Roadstorm Geometric UI` / `Regular`. The design uses a
1000 UPM grid, 800 ascender, -200 descender, 700 cap height, 500 x-height, and
600-unit advances for digits so HUD numerals remain tabular. Every non-space
outline is constrained inside its advance width. No randomness, system font,
font download, or named typeface copy is used.

## Regenerate

From the repository root, using the committed learning environment:

```sh
SOURCE_SHA=$(git rev-parse HEAD)
work/learning-venv/bin/python tools/font_lab/generate_font.py \
  --source-sha "$SOURCE_SHA"
work/learning-venv/bin/python tools/font_lab/generate_font.py --verify
```

Run the complete isolated coverage, pinned-Godot, negative-control, and
proof-sheet lab with:

```sh
tools/font_lab/run_validation.sh
```

The runner writes logs and the proof sheet under the ignored job directory
`work/agents/3e7670db-5597-4d7b-97f3-2eb438be9cdc/`.

`repository_source_sha` is provenance, not a mutable deterministic input.
Regeneration may record the current checkout explicitly; verification without
`--source-sha` preserves the existing manifest's recorded SHA. An explicit
`--source-sha` still replaces that provenance and must match the manifest.

## Rights and review status

The glyph recipes and TTF are original project creative work intended for the
later CC0 dedication described in `licenses/README.md` and
`docs/ASSET_PRODUCTION.md`. The generator and lab code remain under the root
Unlicense. This record does not resolve third-party trademark or provider
rights questions and is not a visual approval.

See `docs/evidence/original-ui-font-20261202.md` for exact commands, hashes,
coverage results, proof-sheet path, and remaining perceptual/accessibility
limits.
