# Development and runtime dependency inventory

Initial M0.3 inventory, prepared 2026-11-26 from input revision
`0ea596a4fa85ade19375e130313f020ed6010619`. This record separates
**distribution/runtime dependencies** from **available host development tools**
and from **candidate but unadopted components**. Version strings below are
observed on this machine; formal pin approval and a checksum manifest belong to
M0.1, which was still in progress at preparation time. Reconciled 2026-11-27 by
job `42e44973-c074-4141-aac7-9e7f0524a9e1` (StepFun 5 Preview through Pi):
tracked project scripts and a committed toolchain pin now exist, so the tool
inventory, the FFmpeg role, and OI-09 below are updated to match; a pin record
exists and formal M0.1 sign-off of it remains open. Reconciled 2026-12-03 by
job J30 (Claude Code, `claude-opus-5-5`, owner's personal Claude account, from
source `d508477`): the learning toolchain (D11) and the font tooling (D12)
are now recorded as adopted development-only stacks, D8 points to D11, and
the stale OI-09 gap below is corrected to match
[`OPEN_ITEMS.md`](OPEN_ITEMS.md).

Creative assets/models are tracked separately: the baseline has no external
creative inputs yet. An empty initial `assets/manifest.json` registry exists
(`registry_status: "empty"`, prepared 2026-11-26, created by the manifest
tooling job `6058a51e-ae48-4329-8fb0-52c3c36eddad`); it holds no assets and is
populated when the asset pipeline lands (M2.6+). See
[`../licenses/README.md`](../licenses/README.md) for
the license scope and extracted Godot notices.

## Runtime / distribution dependencies

| ID | Component | Observed version / source | Role | License | Notice status |
| --- | --- | --- | --- | --- | --- |
| D1 | Godot Engine 4.7.2 Standard (editor) | `4.7.2.stable.official.ed1daf0bf`; commit `ed1daf0bf001b61586d9930840f2f1394092c079` (`refs/tags/4.7.2-stable`); `/Applications/Godot.app/Contents/MacOS/Godot`, universal x86_64 + arm64 | Runtime/editor; project pin target per PLAN M0.1 | MIT/Expat plus bundled component licenses | Extracted: `../licenses/GODOT-LICENSE-MIT.txt`, `../licenses/GODOT-COPYRIGHT-INVENTORY.txt`; per-build reconciliation open |
| D2 | Godot export templates 4.7.2.stable | Local export-template directory `.../export_templates/4.7.2.stable/`; `version.txt` = `4.7.2.stable`; macOS `.zip`, Windows `windows_release_x86_64.exe`, Linux `linux_release.x86_64`, plus debug variants | Native export templates for required desktop targets | Same engine/component terms as D1 | Source notices apply; actual shipped template contents must be reconciled per package at M8.6/T15 |

Evidence for D1/D2:

```text
godot --version                     -> 4.7.2.stable.official.ed1daf0bf
git ls-remote ... refs/tags/4.7.2-stable
                                    -> ed1daf0bf001b61586d9930840f2f1394092c079
cat export_templates/.../version.txt-> 4.7.2.stable

sha256 /Applications/Godot.app/Contents/MacOS/Godot
  c7cccbf8fb143e34e02fd6521e09be2c2b974f0d5db080b19071c9c570718ccf
sha256 .../macos.zip
  88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792
sha256 .../windows_release_x86_64.exe
  d34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562
sha256 .../linux_release.x86_64
  d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63
```

The installed editor binary was also searched for embedded notice data from
the inventory. `rg -a -l` matched the Godot MIT copyright line (`Copyright (c)
2014-present Godot Engine contributors (see AUTHORS.md)`), the Jolt physics
copyright (`2021, Jorrit Rouwe`), and the Inter font copyright (`The Inter
Project Authors`). This corroborates that the extracted notices correspond to
components in the installed runtime; it does not replace the per-build/package
reconciliation in OI-04.

D3 — Built-in Jolt Physics 3D backend: part of Godot 4.7.2, no separate binary or
pin. Source inventory entry `thirdparty/jolt_physics/*`: copyright `2021, Jorrit
Rouwe`, license `Expat` (MIT). Covered by D1's extracted inventory; no separate
notice file is currently stored.

D4 — Python 3.15.2: observed at `/opt/homebrew/opt/python@3.15/bin/python3.15`,
built with Apple Clang 21.0.0. Now used by tracked project scripts (for example
`tools/asset_manifest/manifest_validator.py`, `tools/asset_manifest/validate_manifest.py`,
`tools/tick_probe/compare_modes.py`, and the schema/fixture validators and tests), so it
is an adopted development tool rather than only an available host tool; it is
not a redistributed binary and has no separate version pin here. License: Python Software Foundation License Agreement
plus additional bundled-component licenses. Local notice:
`/opt/homebrew/opt/python@3.15/Frameworks/Python.framework/Versions/3.15/lib/python3.15/LICENSE.txt`,
SHA-256 `b0e25a78cffb43f4d92de8b61ccfa1f1f98ecbc22330b54b5251e7b6ba010231`.
Notice copy into `licenses/` is pending; include if any relevant Python
code/binary is redistributed.

## Available host development tools (not adopted project dependencies)

| ID | Component | Observed version | Role | License classification | Notice status |
| --- | --- | --- | --- | --- | --- |
| D5 | Git (Apple Git) | `2.54.0` | Version control | GPL-2.0 for the Git project; verify build-specific terms | No local notice text found; needed only if Git code/binaries are redistributed |
| D6 | FFmpeg | `9.0.2_1` Homebrew build, configuration includes `--enable-gpl` and `--enable-version3` | Optional audio/video tool; referenced only as an optional (skipped-if-absent) test dependency by `tools/ci/tests/run_tests.sh` (`ffmpeg`/`ffprobe` synthesize a probe video); not a build or redistribution dependency and not pinned | Build appears GPL-3.0-or-later with additional LGPL component notices; effective terms depend on enabled libraries | Local notices: `COPYING.GPLv3` SHA-256 `8ceb4b9ee5adedde47b31e975c1d90c73ad27b6b165a1dcd80c7c545eb65b903`, `COPYING.LGPLv3` SHA-256 `da7eabb7bafdf7d3ae5e9f223aa5bdc1eece45ac569dc21b3b037520b4464768`; do not ship without re-verifying configuration |
| D7 | macOS / Apple toolchain | macOS `27.0.1`; Apple clang `21.0.0` | Host OS and compiler for development/testing | Proprietary Apple terms | Not redistributed; target-platform claims need real per-OS tests |

## Candidate / not adopted

| ID | Component | Status |
| --- | --- | --- |
| D8 | Learned-opponent training stack | **Adopted for development only since 2026-12-01; see D11.** The entry that said "not adopted or pinned" is superseded. Compute caps and preregistration live in `docs/OPPONENT_AI.md` and the M4B plans; OI-06 stays open. |
| D9 | Blender or other optional content tools | **Not adopted.** TECHNICAL_DESIGN permits an original scripted Blender tool only if it solves a measured production problem; its version/license would then enter this inventory. |
| D10 | External creative packs/fonts/samples/datasets (Kenney, Poly Haven, Freesound are candidate examples only) | **None selected or downloaded.** Baseline policy accepts only verified item-level CC0 creative input; whether any non-CC0 external input can ever be admitted via an explicit scope decision is an unresolved policy question (OI-07), not settled here. Any future input needs provenance and rights records before inclusion. |

## Adopted development-only Python stacks

Neither stack is a game, CI or export dependency, and no package code or
binary is redistributed. Learned weights and generated fonts are project
outputs; they do not embed these libraries.

### D11: Learning toolchain (M4B)

| Record | Content | SHA-256 |
| --- | --- | --- |
| `tools/learning_toolchain/pin.json` | Intended pin with resolved-development evidence (`development_only_resolved_interpreter_reconciliation_required`): Python 3.11.9 (PSF-2.0), PyTorch 2.5.1 (BSD-3-Clause), Stable Baselines3 2.4.0 (MIT), Gymnasium 0.29.1 (MIT), NumPy 1.26.4 (BSD-3-Clause); records actual CPython 3.11.18 and the 25-package lock without claiming an exact interpreter match | `244948d76510e6bd934e7c57e87eb23d95d723a0209eb9d0398671f2c6d8f67c` |
| `tools/learning_pilot/requirements.in` | The four direct package pins from `pin.json` | `60d86dc4a0e33e188dfa1ed65718561317bf738f7f8a853880ba450db4c1c13f` |
| `tools/learning_pilot/requirements.lock` | `uv pip compile --generate-hashes` resolution: 25 packages with artifact SHA-256 values | `e5ad78df6135c4191d419ba8dfc5d9392516e994eb5c5a1a0dcce1919c199464` |
| `tools/learning_pilot/artifacts/environment.json` | Installed versions, official artifact URLs and SHA-256 values, wheel tags, license expressions, bundled license-file hashes; interpreter CPython 3.11.18 on macOS 27.0.1 arm64; index `https://pypi.org/simple` | `ea287b09b2e4cac03552cd2f857d887662ff01d4869200c8b460559db10e1f24` |

Install location: the ignored `work/learning-venv`, created on 2026-12-01 with
`uv` from a `uv`-managed CPython 3.11.18 ([evidence](../docs/evidence/learning-pilot-20261201.md)).
On 2026-12-03 the venv's installed distributions (read with
`importlib.metadata`, without importing the packages) matched the 25 entries
of `environment.json` exactly. The host `uv` is 0.13.7 (Homebrew) on
2026-12-03; the `uv` version used for the 2026-12-01 install is not recorded.

Resolved packages and the license expressions recorded in `environment.json`
(entries marked "text" carry a full license text in that file instead of an
expression):

| Package | Version | Recorded license | Role |
| --- | --- | --- | --- |
| torch | 2.5.1 | BSD-3-Clause | direct |
| stable_baselines3 | 2.4.0 | MIT | direct |
| gymnasium | 0.29.1 | MIT License | direct |
| numpy | 1.26.4 | text | direct |
| cloudpickle | 3.1.3 | BSD-3-Clause | transitive |
| contourpy | 1.3.3 | text | transitive |
| cycler | 0.12.1 | text | transitive |
| Farama-Notifications | 0.0.6 | see bundled license files | transitive |
| filelock | 4.3.2 | MIT | transitive |
| fonttools | 4.69.1 | MIT | transitive (via matplotlib); also used directly by D12 |
| fsspec | 2026.9.0 | BSD-3-Clause | transitive |
| Jinja2 | 3.1.6 | see bundled license files | transitive |
| kiwisolver | 1.5.1 | text | transitive |
| MarkupSafe | 3.0.4 | BSD-3-Clause | transitive |
| matplotlib | 3.11.2 | text | transitive |
| mpmath | 1.3.0 | BSD | transitive |
| networkx | 3.6.1 | BSD-3-Clause | transitive |
| packaging | 26.4 | Apache-2.0 OR BSD-2-Clause | transitive |
| pandas | 3.0.6 | text | transitive |
| pillow | 13.0.0 | MIT-CMU | transitive (via matplotlib); also used directly by D12 |
| pyparsing | 3.3.3 | MIT | transitive |
| python-dateutil | 4.0.0 | BSD-3-Clause | transitive |
| sympy | 1.13.1 | BSD | transitive |
| typing_extensions | 4.16.0 | PSF-2.0 | transitive |
| tzdata | 2026.6 | Apache-2.0 | transitive |

These are the packages' own metadata as recorded, not a license review. The
2026-12-04 audit copied 38 package notice files plus the CPython license into
the ignored agent evidence directory, but they are not yet copied into
`licenses/` or reconciled against a distribution package. Open items for this
stack are OI-06 in [`OPEN_ITEMS.md`](OPEN_ITEMS.md): publisher-signature review
where available, exact interpreter reconciliation between 3.11.9 and 3.11.18,
a refreshed environment record, distribution notice reconciliation, and a
measurement-derived production preregistration. Historical Gymnasium checker
and bounded SB3/PPO smoke evidence exists, but both must be rebound after the
interpreter, package-lock and production-backend reconciliation.

### D12: Font tooling (M5 UI font)

`tools/font_lab/generate_font.py`, `validate_coverage.py` and
`render_proof.py` import **fontTools 4.69.1** (MIT; wheel
`fonttools-4.69.1-cp311-cp311-macosx_10_9_universal2.whl`, SHA-256
`1b7a214d39cd38e9904c4302ef3f3987c72c1a36577d91c04efa718cb61252b2`; bundled
`LICENSE` SHA-256 `6787208f83f659ccbc2223b2fde952ffa6f7e8aca62f1a8a2bf5bc51bb1b2383`
and `LICENSE.external` SHA-256
`94a83aaee0729a0f302d34acc4acecbd9d58366f262429075fe557e4a54b2e69`, all from
`environment.json`). `render_proof.py` also imports **Pillow 13.0.0**
(MIT-CMU). The font lab README names `work/learning-venv/bin/python` with
`fontTools==4.69.1` as the default interpreter, and the asset manifest
records `fonttools: 4.69.1` for `font.roadstorm_geometric_ui_regular`.

Gap: neither package is pinned for the font lab itself. Both arrive only as
transitive matplotlib dependencies of the learning lock (D11), so a change to
the learning stack could silently change the font toolchain. A dedicated pin
or lock for the font tooling is a follow-up for the font-lab owner. The
generated TTF contains glyph outlines and tables written by fontTools, not
fontTools code.

## Engine-bundled fonts/data

The extracted Godot inventory identifies bundled font data that may remain in
exports even when the game uses an original UI font:

- Apache-2.0: `thirdparty/fonts/DroidSans*.woff2`.
- OFL-1.1: `Inter*.woff2`, `JetBrainsMono_Regular.woff2`, `NotoSans*.woff2`,
  `OpenSans*.woff2`, `Vazirmatn*.woff2`.

An original UI font does not remove engine-bundled font data. Applicable font
notices must ship if those resources are exported. This is part of the open
per-build reconciliation item below.

## Open gaps

- **OI-09 (closed):** the pinned-runtime record in
  `tools/toolchain/pin/engine.txt` and `checksums.txt` was approved by the
  owner-authorized `PLAN.md` M0.1 pin and the coordinator's dated
  [scoped technical decision](../docs/evidence/m01-pin-decision-20261127.md);
  see [`OPEN_ITEMS.md`](OPEN_ITEMS.md). The earlier statement here that formal
  M0.1 sign-off remained open was stale.
- **OI-04:** Exact third-party component list per exported template/platform is
  not reconciled against `GODOT-COPYRIGHT-INVENTORY.txt`. Source-tree inventory
  can include platform-specific components not present in a given build.
- **OI-05:** Development-tool notice texts are recorded by location/hash but not
  copied into `licenses/` because none of those tools is currently being
  redistributed. Copy them if redistribution becomes relevant.
- **OI-06:** The training stack is pinned and hash-locked for development
  (D11), but publisher-signature review where available, exact interpreter
  reconciliation, environment-record refresh, distribution notice
  reconciliation and measurement-derived production preregistration remain
  open. Historical Gymnasium checker and bounded SB3/PPO smoke evidence must be
  rebound after environment/backend changes. D12 has no font-lab pin of its own.
- **No external creative input** has been accepted, so no creative-input terms
  are currently unknown. That changes if any external input is proposed; intake
  must happen before inclusion.
