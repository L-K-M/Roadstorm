# Original geometric UI font and coverage proof

Date: 2026-12-02  
Follow-up job: `bb968337-63fb-4927-a438-aba08e55208c`

Original job: `3e7670db-5597-4d7b-97f3-2eb438be9cdc`

Source revision at the final run: `b1b2857b15f35750c4bf7a676e37ae3affefb750`

## Scope and result

The Roadstorm Geometric UI Regular candidate is built from original explicit
polygon and quadratic Bezier recipes. No system font, downloaded font, external
font pack, or named typeface copy was used.

This follow-up adds the missing degree sign U+00B0 and decouples deterministic
verification from checkout HEAD. The font now has 79 TrueType glyphs:
`.notdef` plus 78 mapped characters. The mapped inventory is A-Z, a-z, 0-9,
space, period, comma, colon, semicolon, hyphen, slash, parentheses, percent,
plus, apostrophe, question mark, exclamation mark, underscore, and degree sign.

The degree sign is an original compact decagonal ring with a counter. It has a
300-unit advance and bounds `(190, 440)` to `(266, 720)`. The compact advance
allows the existing signed HUD stress text to fit at 125% scale. A comparison
against the prior manifest confirmed that every pre-existing glyph's recorded
bounds were preserved.

This is a production candidate only. No M5 acceptance, release-rights clearance,
or final visual approval is claimed.

## Artifact hashes

| Path | SHA-256 |
| --- | --- |
| `assets/fonts/README.md` | `0cb29d3e95479fb324aececa0c655b6b855747e0e6516d1a5c4a9639396765ab` |
| `assets/fonts/roadstorm_ui.ttf` | `dfcd9b5a2e11555b520f06ca3929c68d982aa960d116aef422971e062f8287bf` |
| `assets/fonts/roadstorm_ui_glyphs.json` | `5450d7bdac197deb17383ec11949c0ee76126aa1cedc200417388a85cb5e1c04` |
| `assets/fonts/roadstorm_ui_manifest.json` | `bbed051dd951f56c5b71071a8040d3511ba6ef57bae867bfe3576847d866cdd9` |
| `tools/font_lab/README.md` | `705c9cd5515b53e7a580be8a71779351a8df23316d477afed4c8c133b5aa17a6` |
| `tools/font_lab/generate_font.py` | `f7abf9e4229167912789c39458804f6f1f25dc2b92caf33486c923d82788da84` |
| `tools/font_lab/validate_coverage.py` | `5cfc0d94087529c7cfbbc72f1a9527446d4fae5d1ad5cca0db4b45a52347dac9` |
| `tools/font_lab/font_lab.gd` | `dfe57d2a09ff853651fe8927e64b199abff6bf4b3e2dfa18405ad4f7ba688e30` |
| `tools/font_lab/render_proof.py` | `e15c644e1aaa512b244d5dd133039afeaba1d8e9beca0b353e2da05584e7be16` |
| `tools/font_lab/run_validation.sh` | `28578204579cd9f084c3d7531bfd2ace76a52cb5d0a1a3d40d386982e3d80303` |
| `tools/font_lab/font_lab_project.godot` | `1873de50b132dd1d32537c513c234ba496c34a6889a20b676ecf402e3e378760` |
| `tools/font_lab/font_lab.tscn` | `3c30f446a610c868585c04f359ce4222cb33b34b1db917d88784d67821e1548a` |
| `tools/font_lab/test_verification.py` | `f1ec4924cd781ddd151859f1703b0b76f241f356b11d40cd01eaf7e5b9b9f66e` |

The TTF is 7,784 bytes. Its `head` timestamp remains the fixed Mac/OpenType
epoch value `3870492800` (2026-12-02 00:00:00 UTC). The manifest records
`seed: null` because no randomness is used. Metrics remain 1000 UPM, ascent
800, descent -200, cap height 700, and x-height 500.

The lab-only project file is named `font_lab_project.godot` rather than
`project.godot`, so the main Godot import does not treat `tools/font_lab/` as a
nested project. The runner still copies it to the isolated stage root as
`project.godot`.

## Provenance and deterministic verification

`repository_source_sha` is provenance, not a mutable deterministic input.
Generation without `--source-sha` records null. Generation with `--source-sha`
records that explicit identity. Verification without `--source-sha` reads and
preserves the existing manifest's recorded SHA before comparing rebuilt bytes.
An explicit `--source-sha` replaces the recorded value and is still checked
against the manifest, so an incorrect explicit identity fails.

Regeneration and implicit verification from the current checkout:

```sh
SOURCE_SHA=$(git rev-parse HEAD)
work/learning-venv/bin/python tools/font_lab/generate_font.py \
  --source-sha "$SOURCE_SHA"
work/learning-venv/bin/python tools/font_lab/generate_font.py --verify
```

The final generation reported:

```text
status: generated
font_sha256: dfcd9b5a2e11555b520f06ca3929c68d982aa960d116aef422971e062f8287bf
font_bytes: 7784
manifest_sha256: bbed051dd951f56c5b71071a8040d3511ba6ef57bae867bfe3576847d866cdd9
glyph_count: 79
cmap_character_count: 78
fonttools_version: 4.69.1
```

Three regressions in `test_verification.py` passed:

1. Generate with producing SHA `cca8423e610a3839f87545f6415f687ca041166b`,
   then verify from another directory without `--source-sha`. Verification
   preserves the producing SHA and leaves font and manifest bytes unchanged.
2. Flip one font byte and verify without a source SHA. Exit 1 reports
   `TTF differs from deterministic rebuild`.
3. Verify with an explicit wrong SHA. Exit 1 reports
   `manifest differs from deterministic rebuild`.

The tests use temporary directories. The full runner sets `TMPDIR` to its
job-local scratch directory.

## Complete font runner

```sh
tools/font_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --python work/learning-venv/bin/python \
  --job-dir work/agents/bb968337-63fb-4927-a438-aba08e55208c
```

Result: exit 0. Checkout identity `b1b2857b15f35750c4bf7a676e37ae3affefb750`
was reported separately from the recorded font source SHA of the same value.
The runner did not pass HEAD to deterministic verification.

Godot was `4.7.2.stable.official.ed1daf0bf`; fontTools was `4.69.1`. The runner
used only its ignored job directory for stages, caches, logs, temporary files,
and the proof sheet. Every engine call remained bounded by the existing lock
and timeout policy.

- Deterministic generator verification: pass.
- Python regressions: 3/3 pass.
- Literal coverage: pass, 78 required characters, 78 cmap characters, 34
  extracted literals from 5 files, no missing or unsupported characters.
- Snowman negative control: exit 1, identified U+2603.
- Godot FontFile lab: `FONT_LAB_PASS checks=19 failed=0`.
- Wrong-glyph-count control requested 80 glyphs: exit 3, exactly one failed
  inventory check.
- Pillow proof sheet: rendered.

Summary:

```text
work/agents/bb968337-63fb-4927-a438-aba08e55208c/font-lab-summary.json
work/agents/bb968337-63fb-4927-a438-aba08e55208c/font-lab-run/logs/
work/agents/bb968337-63fb-4927-a438-aba08e55208c/logs/font-runner.log
```

The coverage report SHA-256 is
`b303db8728f344f41df0761f1d59c9724d1d1ce1de37d1bf212e66106518c278`.

## HUD resolution and overflow evidence

The unmodified HUD lab was rerun against an isolated copy containing the new
font:

```sh
tools/hud_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --private-dir work/agents/bb968337-63fb-4927-a438-aba08e55208c/hud-scratch/private-5 \
  --log work/agents/bb968337-63fb-4927-a438-aba08e55208c/logs/hud-lab.log \
  --timeout 120
```

Normal result: exit 0, `CHECKS_TOTAL=414 CHECKS_FAILED=0`. The deliberate
failure case exited 1 with only its intentional failure among 415 checks. The
runtime degree-sign resolution check passed, and the previous
`SUSTAINED DRIFT -999°` 125% overflow was gone.

Three graphical captures at 100%, 125%, and 150% were regenerated with the
pinned engine. `HUD_PROOF_PASS scales=3` was reported. The 125% capture shows
the degree sign as an authored ring, not `.notdef`.

| Capture | SHA-256 |
| --- | --- |
| `speed-hud-100.png` | `03e7d8f6e2ba5423c68dcca013ebe41cc87faf77a30fc7eb751de111f938a667` |
| `speed-hud-125.png` | `eb885e524f772a3cacb0c4e3315d57203940d77c0b5ffccd440e1db516f25661` |
| `speed-hud-150.png` | `35ac3840cc17049322a63953ca53aac729ccbfceaa665ff1ab0364a6efbd385e` |

Artifacts are under
`work/agents/bb968337-63fb-4927-a438-aba08e55208c/speed-hud-proof/`, with the
renderer log at `logs/hud-proof.log`.

## Proof sheet and limits

The new actual-TTF proof sheet is:

```text
work/agents/bb968337-63fb-4927-a438-aba08e55208c/proof-sheet.png
```

SHA-256:
`240bc9883bff6a01a4581f990190d22a1097c4bdbc4677580f58d293a4d406c6`.
It is 1600 x 2654 pixels and includes the degree sign in punctuation and
`SUSTAINED DRIFT -999°` in HUD samples at 32 px and 48 px. The worker inspected
it for gross generation defects and confirmed the ring renders distinctly.
The earlier coordinator review applied to the prior 77-character candidate;
this new sheet and the new degree sign still require coordinator image review.

The font remains a 2D outline asset. Triangle, mesh, collision, LOD, and GPU
cost measurements are not applicable. No hinting programs or kerning tables
were added. Coverage extraction remains best-effort and does not resolve
runtime format substitutions; U+00B0 is now a required character and is also
checked directly by the FontFile and HUD labs.

Final visual approval, final-background contrast, four-player readability,
localization, accessibility, and release-rights acceptance remain open. No M5
acceptance claim is made.
