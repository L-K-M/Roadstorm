# Original UI font lab

This lab builds and checks the Roadstorm Geometric UI candidate without
importing the shared project or writing its `.godot/` cache.

## Files

- `generate_font.py`: interprets the committed JSON polygon/quadratic recipes,
  normalizes TrueType winding, validates required coverage and advance
  containment, and writes a deterministic TTF plus provenance manifest.
- `validate_contours.py`: contour-validity gate for every mapped glyph
  (self-intersection, counter-crossing jumps, counter integrity, TrueType
  orientation, out-of-advance outlines). The generator also runs it before
  writing a font.
- `validate_coverage.py`: best-effort lexical extraction of user-facing
  literals from `src/` and `scenes/`, followed by a font cmap coverage check.
- `font_lab.gd`: pinned-Godot `FontFile` load, metadata, metric, glyph
  resolution, fallback, and draw-call proof.
- `render_proof.py`: renders the actual TTF with Pillow into an ignored
  proof/contact sheet: a 96 px glyph-detail block, legibility pairs at 14 px
  and 18 px magnified 3x with nearest-neighbour sampling, and the full
  inventory at 32 px and 48 px (150%).
- `test_verification.py`: source-SHA provenance preservation, changed-font
  rejection, and explicit-provenance mismatch regressions.
- `test_contours.py`: contour-gate regressions, including the malformed `m`
  and `G` recipes from font revision 1.000, the generator refusing them, and
  synthetic failures for each check.
- `run_validation.sh`: isolated staging, bounded engine calls, shared-lock
  serialization by default, Python regressions, and deliberate failure controls.

## Run

```sh
tools/font_lab/run_validation.sh
```

Useful overrides:

```sh
tools/font_lab/run_validation.sh \
  --godot /path/to/pinned/Godot \
  --python /path/to/python-with-fontTools-4.69.1 \
  --job-dir /ignored/job/directory
```

Environment equivalents are `ROADSTORM_GODOT`, `ROADSTORM_PYTHON`,
`ROADSTORM_FONT_JOB_DIR`, and `ROADSTORM_GODOT_LOCK`. The default Godot pin is
`4.7.2.stable.official.ed1daf0bf`; the default Python is
`work/learning-venv/bin/python` with `fontTools==4.69.1`.

The runner requires all of the following:

1. The TTF and manifest match a deterministic rebuild using the manifest's
   recorded source SHA as provenance, not current checkout HEAD.
2. Required and extracted literal characters, including U+00B0, U+0022, `[`,
   `]` and `|`, are present in the cmap.
3. A synthetic scene containing `☃` fails coverage with exit 1.
4. Every mapped glyph passes the contour gate.
5. A font built from the revision 1.000 `m` and `G` recipes fails the contour
   gate with exit 1, naming exactly `G` and `m`.
6. Pinned Godot imports the isolated project and passes 19 `FontFile` checks.
7. A wrong expected glyph count (84) fails exactly one Godot check and exits 3.
8. The Python regressions in `test_verification.py` and `test_contours.py`
   pass.
9. Pillow renders the actual TTF proof sheet.

The runner prints checkout identity separately from the font's recorded source
SHA. Neither value is passed to deterministic verification. `--source-sha`
remains an explicit generation/provenance override.

## Coverage extraction limits

`validate_coverage.py` is deliberately small and auditable. It extracts:

- `text = "..."` properties from `.tscn` files;
- string constants whose names contain `LABEL`, `TEXT`, or `HINT`;
- direct `.text = "..."` literals;
- string literals passed to `_set_label_text(...)`;
- string literals passed to `_show_diagnostic(...)`.

Literal line feeds (U+000A) are reported as `ignored_line_breaks` rather than
required glyphs: the pinned TextServer consumes them as mandatory line breaks
and draws nothing for them, which was checked by rendering a multi-line Label
in this font with system fallback disabled.

It is not a GDScript parser. It does not resolve concatenation, `%` formatting
substitutions, translation, resource-backed strings, computed labels, or
input-derived text. An empty extraction fails loudly rather than passing
vacuously. Current runtime strings assembled from simulation values still need
separate review when those features are integrated.

## Contour validity

`validate_contours.py` flattens each quadratic segment into 16 straight edges
and fails a glyph on:

- `self_intersection`: two edges of one contour cross, touch or overlap, an
  edge doubles back (zero-width spike), an edge has zero length, or a contour
  has no area;
- `counter_crossing_jump`: a straight edge crosses two or more edges of its
  own contour, which is how the old `m` filled its counter;
- `counter_crossing`: another contour crosses a counter's boundary, or any ink
  lands inside a counter;
- `orientation`: the combined winding is negative somewhere (ink drawn
  counter-clockwise, or a counter outside all ink);
- `out_of_advance`: the control box leaves `0..advance` or the hhea vertical
  band, or the hmtx left side bearing differs from `xMin`;
- `empty_outline`: a mapped non-space character has no contours.

Separate ink contours may overlap; the report lists them as
`allowed_outer_overlaps`. Counter inking and orientation are sampled on
2-unit scanlines and ignore slivers under 1 unit, which arise where two
contours share an edge exactly. The gate proves geometric validity only: letter
identity, spacing and legibility still need visual review of the proof sheet.

```sh
work/learning-venv/bin/python tools/font_lab/validate_contours.py
work/learning-venv/bin/python tools/font_lab/validate_contours.py --json --characters mG
```

Exit codes: 0 pass, 1 findings, 2 unreadable font or internal error.

## Proof limits

The Godot lab disables `FontFile.allow_system_fallback`, checks that the
fallback list is empty, resolves every required character to a non-`.notdef`
glyph, and executes draw calls for representative HUD/menu strings. It does
not measure presented FPS, split-screen layout, contrast, glyph perception at
every HUD size, localization, or accessibility approval. The proof sheet is a
visual review input, not an approval record.
