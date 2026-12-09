# Roadstorm Geometric UI font candidate

This directory contains an original geometric UI typeface authored for
Roadstorm Racer!. It is a production candidate, not an approved visual or
release asset.

## Artifacts

- `roadstorm_ui_glyphs.json`: editable polygon and quadratic Bezier glyph
  recipes. Coordinates use a 1000 units-per-em grid.
- `roadstorm_ui.ttf`: deterministic TrueType output with 83 glyphs, including
  `.notdef` and 82 mapped characters.
- `roadstorm_ui_manifest.json`: generator/input/output hashes, fontTools
  version, metrics, glyph bounds, deterministic timestamp, seed state, and
  provenance limits.

The mapped inventory is A-Z, a-z, 0-9, space, period, comma, colon, semicolon,
hyphen, slash, parentheses, square brackets, vertical bar, percent, plus,
apostrophe, quotation mark, question mark, exclamation mark, underscore, and
degree sign. The underscore is an extra diagnostic/UI character; U+00B0
supports the HUD drift label. Revision 1.001 appended U+0022, `[`, `]` and `|`
after U+00B0, so earlier glyph IDs are unchanged; the brackets and bar cover
the Licenses error text and RaceWorld result strings.

## Design and metrics

The family/style are `Roadstorm Geometric UI` / `Regular`. The design uses a
1000 UPM grid, 800 ascender, -200 descender, 700 cap height, 500 x-height, and
640-unit advances for digits so HUD numerals remain tabular. Every non-space
outline is constrained inside its advance width. No randomness, system font,
font download, or named typeface copy is used.

Every outline must pass `tools/font_lab/validate_contours.py`: contours are
simple (no self-intersection, spike or jump across a counter), counters stay
empty, ink contours run clockwise as TrueType expects, and control boxes stay
inside the advance and vertical metrics. The generator refuses to write a font
that fails this gate.

Revision 1.001 (2026-12-03) repaired outlines that failed the gate or misread
at UI sizes: `m` (diagonal jump through a counter, read as "rn"), `G`
(detached self-crossing bar, read as "C-"), `S` and `s` (missing lower bowl),
`g`, `b` and `p` (bowls only touching their stems), `t` (hook pointing the
wrong way), `e`, `J`, `Q`, `1`, `3`, `6` and `9` (self-intersections, spikes or
a tail inside the counter), and `n`, `h` and `u` (shared arch with `m`), and
added `"`, `[`, `]` and `|`. It also corrected the generator, which had written counter-clockwise ink
contours despite documenting TrueType's clockwise convention. Advances are
unchanged except `G` (820 to 760, matching `C`).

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

The generation record with exact commands, hashes and coverage results
(`docs/evidence/original-ui-font-20261202.md`) is in the repository history
before commit `1427c33`.
