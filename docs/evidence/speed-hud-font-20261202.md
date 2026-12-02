# Speed HUD original-font application evidence

Date: 2026-12-02  
Job: `e73bade9-6201-4e08-ba82-d16357919f8b`  
Source revision during the final run: `b1b2857b15f35750c4bf7a676e37ae3affefb750`  
Scope: the standalone Speed HUD only. The original job made no race-scene wiring, project theme change, Git mutation, font edit or generator edit. The font follow-up is recorded at the end of this document.

## Result

All six Speed HUD labels now explicitly reference the committed
`assets/fonts/roadstorm_ui.ttf`. Startup disables `FontFile.allow_system_fallback`
and clears its fallback list. Existing text, colors, layout constants and update
behavior are unchanged.

The original pinned-Godot HUD lab ran 414 checks and failed 2 because the
then-committed font inventory lacked the degree sign `°` (U+00B0). The missing
glyph rendered `.notdef` tofu and made the signed
`SUSTAINED DRIFT -999°` stress string 377 px wide in a 370 px label at 125%.
The font follow-up added U+00B0; its final rerun passed all 414 checks. See the
follow-up section below for exact evidence.

The separate lexical font-coverage validator passed, but its extractor does not
resolve the runtime `%s %d°` format string. The HUD lab therefore adds the
missing runtime-character check and fails loudly.

No M5.5 or M5 acceptance is claimed. Visual approval remains a separate
coordinator review.

## Changed files

| Path | Change |
| --- | --- |
| `scenes/ui/speed_hud.tscn` | Direct TTF resource and explicit font override on every label |
| `src/presentation/speed_hud.gd` | Disable system fallback and clear fallback fonts at startup |
| `tools/hud_lab/validate_speed_hud.gd` | Font identity/fallback/character checks, 125% layout checks, representative runtime text fit checks |
| `tools/hud_lab/render_speed_hud_proof.gd` | New deterministic actual-scene renderer at all three scales |
| `tools/hud_lab/README.md` | Document font checks and rendered-proof command |
| `docs/evidence/speed-hud-font-20261202.md` | This evidence record |

## Artifact hashes

SHA-256 values for the final owned source files and font:

| Path | SHA-256 |
| --- | --- |
| `assets/fonts/roadstorm_ui.ttf` | `dfcd9b5a2e11555b520f06ca3929c68d982aa960d116aef422971e062f8287bf` |
| `scenes/ui/speed_hud.tscn` | `9550df906b0073ef709d787c0b2ab6ae9d2b0a32711c1ea6593d4e743c8e0617` |
| `src/presentation/speed_hud.gd` | `bce48bc4cba28a99763bbbeb69671d9342243312607224d9c12de3193b43fb97` |
| `tools/hud_lab/validate_speed_hud.gd` | `12e4d30d64645074a652438fb73b21cef2f243731ea8a5f6af48cb09f1e3d2f0` |
| `tools/hud_lab/render_speed_hud_proof.gd` | `ca365c3b660c7865babc0d8661ee9ff29d5dbeda21399b080fad55b460b05865` |
| `tools/hud_lab/README.md` | `e6c7438b31e0448a136ae35e71498562f99a66173d89d2546bebe1d297051258` |

The original job used font SHA-256
`f976a079c977a6df9d44bb08ef77eb4613b0c404ed6c593bc6718f14719b2a50`.
The table now records the font follow-up hash; the HUD source hashes above are
unchanged. The font and generator were read-only for the original HUD job.

## Exact commands and results

### Pinned-Godot HUD lab

```sh
mkdir -p work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs \
  work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/scratch-hud-lab

tools/hud_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --private-dir work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/scratch-hud-lab/private \
  --log work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/hud-lab-run-2.log \
  --timeout 120
```

Engine: `4.7.2.stable.official.ed1daf0bf`. The runner staged an isolated copy,
imported resources, and bounded every engine invocation with `timeout 120`.

Normal case: exit 1, `CHECKS_TOTAL=414 CHECKS_FAILED=2`.

```text
typography.required_characters_resolve (missing=° (U+00B0))
layout_125.drift_label_text_fits_2945227766 (text='SUSTAINED DRIFT -999°' size=(377.0, 32.0) rect=(370.0, 42.5))
```

The deliberate-failure control also exited nonzero as expected and reported
`CHECKS_TOTAL=415 CHECKS_FAILED=3`, including its intentional failure. The
wrapper correctly reported the overall run as failed because the normal case did
not pass.

Logs:

```text
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/hud-lab-run-2.log
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/scratch-hud-lab/private
```

### Font coverage validator

```sh
work/learning-venv/bin/python tools/font_lab/validate_coverage.py \
  --root . --font assets/fonts/roadstorm_ui.ttf --json \
  > work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/font-coverage.json
```

Result: exit 0, `status: pass`, 77 required characters, 77 font cmap characters,
34 extracted literals, 53 extracted unique characters, no missing required or
unsupported extracted characters.

This pass is narrower than the HUD requirement. The extractor does not resolve
the `%s %d°` runtime format in `_drift_text()`, so it does not see U+00B0.

### Deterministic rendered proof

The proof used the imported isolated project from the HUD lab and the pinned
graphical engine:

```sh
env \
  HOME="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/render-home" \
  TMPDIR="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/render-tmp" \
  XDG_CACHE_HOME="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/render-cache" \
  XDG_CONFIG_HOME="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/render-config" \
  XDG_DATA_HOME="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/render-data" \
  timeout 120 \
  work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --path work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/scratch-hud-lab/private \
  --script res://tools/hud_lab/render_speed_hud_proof.gd -- \
  --output-dir="$PWD/work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/speed-hud-proof"
```

Result: exit 0, `HUD_PROOF_PASS scales=3`. Renderer: `gl_compatibility` through
OpenGL 4.1 Metal on the Apple M4 Max. Each capture is 960x540 and waits for
`RenderingServer.frame_post_draw`. The representative state uses the public
`update()` path and makes all labels visible.

| Capture | SHA-256 |
| --- | --- |
| `speed-hud-100.png` | `ff54e085edb5f98d3ee593dc8d767dc3f5813568cb997731d973b4d4ae94e6d1` |
| `speed-hud-125.png` | `1f1db55ffd4215654d1fc3192231c9b4d978c97e719c72d8590d9850e801d395` |
| `speed-hud-150.png` | `94dc2af476d33fe8263a1fb141eaab63c14ee60a3908a00de48bfe9113c1b339` |

A second capture run produced identical PNG hashes. The metadata and logs are:

```text
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/speed-hud-proof/speed-hud-proof.json
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/render-proof-final.log
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/proof-before-rerun.sha256
work/agents/e73bade9-6201-4e08-ba82-d16357919f8b/logs/proof-after-rerun.sha256
```

The images show `.notdef` tofu after `25` in the drift label. This is direct
evidence of the missing U+00B0 blocker, not a visual approval.

## Font follow-up and resolution

Job `bb968337-63fb-4927-a438-aba08e55208c` added an original U+00B0 recipe,
regenerated the font, and reran the unchanged HUD lab from source revision
`b1b2857b15f35750c4bf7a676e37ae3affefb750`:

```sh
tools/hud_lab/run_validation.sh \
  --godot work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot \
  --private-dir work/agents/bb968337-63fb-4927-a438-aba08e55208c/hud-scratch/private-5 \
  --log work/agents/bb968337-63fb-4927-a438-aba08e55208c/logs/hud-lab.log \
  --timeout 120
```

Normal result: exit 0, `CHECKS_TOTAL=414 CHECKS_FAILED=0`. The deliberate
failure case exited 1 with only its intentional failure among 415 checks. The
runtime degree-sign check passed and the prior 125% drift-label overflow was
gone. Graphical captures at all three scales passed with `HUD_PROOF_PASS
scales=3`; the 125% image shows an authored ring instead of tofu.

| Follow-up capture | SHA-256 |
| --- | --- |
| `speed-hud-100.png` | `03e7d8f6e2ba5423c68dcca013ebe41cc87faf77a30fc7eb751de111f938a667` |
| `speed-hud-125.png` | `eb885e524f772a3cacb0c4e3315d57203940d77c0b5ffccd440e1db516f25661` |
| `speed-hud-150.png` | `35ac3840cc17049322a63953ca53aac729ccbfceaa665ff1ab0364a6efbd385e` |

Artifacts are under
`work/agents/bb968337-63fb-4927-a438-aba08e55208c/speed-hud-proof/`. Full font
regeneration, provenance, coverage, negative-control, and proof evidence is in
`docs/evidence/original-ui-font-20261202.md`.

### Coordinator follow-up review

The coordinator inspected the regenerated font proof sheet and the 125% HUD
capture. U+00B0 now renders as a clean authored ring, the drift label no longer
shows tofu, and the representative HUD remains legible with all labels inside
the panel. This is a limited static review of the corrected candidate; final
contrast, four-player, localization and accessibility review remain open.

## Limitations

- HUD source and scene files were not changed by the font follow-up.
- The proof is static and standalone. It does not cover race integration,
  animation, split-screen, four-player performance, final backgrounds, contrast,
  localization, controller glyphs or accessibility acceptance.
- No visual approval or M5 acceptance is claimed.
- Unrelated untracked `assets/cars/` and `tools/car_visual_lab/` were not touched.
