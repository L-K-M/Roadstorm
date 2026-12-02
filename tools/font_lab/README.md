# Original UI font lab

This lab builds and checks the Roadstorm Geometric UI candidate without
importing the shared project or writing its `.godot/` cache.

## Files

- `generate_font.py`: interprets the committed JSON polygon/quadratic recipes,
  normalizes TrueType winding, validates required coverage and advance
  containment, and writes a deterministic TTF plus provenance manifest.
- `validate_coverage.py`: best-effort lexical extraction of user-facing
  literals from `src/` and `scenes/`, followed by a font cmap coverage check.
- `font_lab.gd`: pinned-Godot `FontFile` load, metadata, metric, glyph
  resolution, fallback, and draw-call proof.
- `render_proof.py`: renders the actual TTF with Pillow at 32 px and 48 px
  (150%) into an ignored proof/contact sheet.
- `test_verification.py`: source-SHA provenance preservation, changed-font
  rejection, and explicit-provenance mismatch regressions.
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
2. Required and extracted literal characters, including U+00B0, are present in
   the cmap.
3. A synthetic scene containing `☃` fails coverage with exit 1.
4. Pinned Godot imports the isolated project and passes 19 `FontFile` checks.
5. A wrong expected glyph count fails exactly one Godot check and exits 3.
6. Three Python verification regressions pass.
6. Pillow renders the actual TTF proof sheet at native and 150% sizes.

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

It is not a GDScript parser. It does not resolve concatenation, `%` formatting
substitutions, translation, resource-backed strings, computed labels, or
input-derived text. An empty extraction fails loudly rather than passing
vacuously. Current runtime strings assembled from simulation values still need
separate review when those features are integrated.

## Proof limits

The Godot lab disables `FontFile.allow_system_fallback`, checks that the
fallback list is empty, resolves every required character to a non-`.notdef`
glyph, and executes draw calls for representative HUD/menu strings. It does
not measure presented FPS, split-screen layout, contrast, glyph perception at
every HUD size, localization, or accessibility approval. The proof sheet is a
visual review input, not an approval record.
