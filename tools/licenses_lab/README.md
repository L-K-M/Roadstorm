# Offline Licenses lab

Owned by `tools/licenses_lab/**`. The lab validates the real
`scenes/licenses.tscn` and its main-menu entry without editing `licenses/`,
export packaging, or the checkout's `.godot/` cache.

```sh
tools/licenses_lab/run_validation.sh \
  --log work/agents/<job>/licenses-lab.log \
  --output-dir work/agents/<job>/render-proof
```

The runner stages an isolated project copy, imports it, and runs three bounded
engine cases under the shared Godot lock:

1. `licenses_checks.gd`: 73 indexed notices, five project notice cards (78
   total), every registered SHA-256 and full rendered text, malformed index,
   wrong inventory hash/count, non-committed path, injected missing/corrupt/
   oversized notices, production UTF-8/NUL/size decoding, keyboard navigation,
   main-menu entry and Back to Menu.
2. `licenses_render.gd`: real Compatibility renderer captures at 100%, 125%
   and 150%, each at the top and bottom of the scroll content.
3. The render script with `--expect-failure`: widens Back to Menu to force
   clipping/overlap. It must report `heading_width` and exit nonzero.

Outputs are `proof/licenses-lab.json`, six PNGs, and the corresponding
`deliberate-failure/` artifacts. `--lock FILE` selects a private lock when the
shared coordinator lock is busy. `--godot`, `--project`, `--timeout`,
`--keep-scratch` and `--help` are also supported.

The screen reads only committed license documents plus the committed UI font.
It disables system font fallback. Unsupported glyphs are replaced with readable
`(U+XXXX)` escapes and disclosed per notice; this is a display policy, not a
claim of verbatim glyph rendering or legal sufficiency. A missing, oversized,
corrupt or hash-mismatched registered notice gets a visible error card and is
never silently dropped. The headless case runs with `--verbose`, and its complete\nlog is gated for engine errors, including ObjectDB, CanvasItem RID and resource\nshutdown leaks. The lab is layout/behavior evidence, not M9 acceptance,
legal review, physical-display verification, or exported-package proof.
