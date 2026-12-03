# Export notice selection and package verification

Date: 2026-12-03

Scope: deterministic per-platform notice selection, external package staging,
hash/platform verification, and fail-closed handling of release-excluded asset
candidates. This record verifies a packaging boundary only. It is not M8.6/M9
acceptance, target-platform verification, signing/notarization evidence, or a
release-readiness claim.

## Inputs and selection

The selector reads the committed `licenses/notices/index.json` and verifies
every selected destination against its registered SHA-256. Each platform
selects all 23 index records for that platform, the shared engine Expat text,
and the project Unlicense/CC0 texts: 26 notice files per platform. No dependency
license text is rewritten.

| Input | Bytes | SHA-256 |
| --- | ---: | --- |
| `licenses/notices/index.json` | 47876 | `d64f653b9375f89c668179878fb18efa26fac6a5c306f7ee649ad9d513634e28` |
| `LICENSE` | 1211 | `6b0382b16279f26ff69014300541967a356a666eb0b91b422f6862f6b7dad17e` |
| `licenses/CC0-1.0-legalcode.txt` | 7048 | `a2010f343487d3f7618affe54f789f5487602331c0a8d03f49e9a7c547cf0499` |
| `licenses/GODOT-LICENSE-MIT.txt` | 1149 | `b0435e3b3e4e55238f05f4b306f30524a1b2e20147810d436eaa554fa6855c80` |
| `export_presets.cfg` | 10177 | `e9044dd5627e99a130ab3f33b31f20c21988aade5a0e3347f7f837499b58dae1` |

Generated deterministic manifests, each containing the complete 26-file source,
package-path, license and hash list:

| Manifest | Bytes | SHA-256 |
| --- | ---: | --- |
| `tools/export_notices/selection-macos.json` | 12032 | `77ad2053c3be76be68a78ff37966473e7b3ae331093ddd443925a29800540ba4` |
| `tools/export_notices/selection-windows_x86_64.json` | 12455 | `c2620b3e3086f70a84cbcff7eb41863ca30d5cec164bc58b86d040da0a3f1d3d` |
| `tools/export_notices/selection-linux_x86_64.json` | 12361 | `bd3d4de73192acc3f56d6d5b91bd93d4f1951de31d33f0050d1d7de144ab9555` |

The manifests include project Unlicense/CC0 and all committed engine component
and embedded font/mark notice records. The shared Expat entry maps the Godot,
Jolt, Brotli and DirectX-Headers records to the one unchanged engine notice.

## Exact packaging boundary

Godot's `all_resources` export packs recognised resources, not these text files.
After each export, `select.py stage` creates the selected files beside the
exported artifact using create-only writes and writes `NOTICE_SELECTION.json`.
The verified distribution root is therefore:

```text
package-<platform>/
  <exported artifact and sidecar .pck, when produced>
  LICENSE
  licenses/CC0-1.0-legalcode.txt
  licenses/GODOT-LICENSE-MIT.txt
  licenses/notices/<platform>/...
  NOTICE_SELECTION.json
```

For macOS the artifact is the exported `.zip`; its `.app` remains unchanged by
notice staging, so this step does not modify the signed bundle. For Windows and
Linux the executable and sidecar `.pck` remain unchanged. Verification reports
missing, extra, corrupt, wrong-platform and provenance failures separately.
Identical license bytes from different platform directories are intrinsically
indistinguishable by content hash; canonical package paths and the staged
selection manifest bind the selected platform.

## Candidate release exclusion

`pack_inventory.py` reads `<snapshot>/assets/manifest.json`. Every output of an
entry with `review.release_inclusion=false` fails the package gate when found as
a source path, `.import` metadata, or a conservative
`.godot/imported/<stem>-*` payload. Candidates are not relabelled or approved.

The real Linux, Windows and macOS exports all failed closed because candidate
font, car, engine-audio and music resources are present. Notice verification
passed 26/26 on each export. The inventory also reported 23 generated `.import`
entries differing from the frozen source snapshot; that is an existing
snapshot-comparison limitation exposed by this probe, not a notice failure.

## Commands and results

Focused deterministic and regression checks:

```sh
python3 tools/export_notices/select.py --root . write
python3 tools/export_notices/select.py --root . check
python3 tools/export_notices/reconcile.py --check --require-complete
python3 -m unittest discover -s tools/export_notices -p 'test_*.py' -v
python3 tools/export_smoke/tests/test_pack_inventory.py
sh tools/export_smoke/tests/test_common.sh
sh -n tools/export_smoke/run_export_smoke.sh
python3 -m py_compile tools/export_notices/select.py tools/export_smoke/lib/pack_inventory.py
```

Results: selection check passed; reconciliation passed with 25 component and
2 embedded font/mark notices present on each platform; 16 export-notice tests
passed; 18 package-inventory tests passed; 285 export-smoke shell checks passed;
shell syntax and Python compilation passed. Tests cover all three deterministic
manifests, all-platform staging, missing/corrupt/extra/wrong-platform controls,
stale manifests, external notice package checks, and candidate source/imported
payload exclusion.

A synthetic package probe with a valid 11-entry PCK and the real Linux notice
selection passed with 28 checksummed components (2 package artifacts plus 26
notices):

```sh
T="$(mktemp -d work/agents/1f42ca22-c236-4f4c-943b-6729ba0a58bb/package-probe.XXXXXX)"
# Build T/main and T/game.pck with test_pack_inventory.build_pck and LEGIT.
python3 tools/export_notices/select.py --root . stage \
  --platform linux_x86_64 \
  --manifest tools/export_notices/selection-linux_x86_64.json --output "$T"
python3 tools/export_smoke/lib/pack_inventory.py check \
  --platform Linux --main "$T/main" --pck "$T/game.pck" \
  --package-root "$T" \
  --notice-manifest tools/export_notices/selection-linux_x86_64.json --quiet
```

Result: `package_inventory=PASS components=28 pack_entries=11 md5_verified=11`.

Pinned-template export probe: source `c0048e2ca1ff00ba1c699e9ad317ad3be786657d`
was archived read-only, then only this task's owned notice/export files were
overlaid into the ignored snapshot. Godot reported
`4.7.2.stable.official.ed1daf0bf`. No native launch was run.

```sh
BASE="$PWD/work/agents/1f42ca22-c236-4f4c-943b-6729ba0a58bb/export-probe"
SNAP="$BASE/snapshot"
mkdir "$BASE/package-Linux"
timeout 120 /opt/homebrew/bin/godot --headless --path "$SNAP" \
  --export-release "Linux x86-64" \
  "$BASE/package-Linux/Roadstorm-Linux-x86_64"
python3 tools/export_notices/select.py --root "$SNAP" stage \
  --platform linux_x86_64 \
  --manifest "$SNAP/tools/export_notices/selection-linux_x86_64.json" \
  --output "$BASE/package-Linux"
python3 tools/export_smoke/lib/pack_inventory.py check \
  --platform Linux --main "$BASE/package-Linux/Roadstorm-Linux-x86_64" \
  --package-root "$BASE/package-Linux" \
  --notice-manifest "$SNAP/tools/export_notices/selection-linux_x86_64.json" \
  --snapshot "$SNAP" --report "$BASE/inventory-Linux-final.txt" \
  --json "$BASE/inventory-Linux-final.json" --quiet
```

The Windows and macOS commands used the same shape with preset `Windows x86-64`
or `macOS Apple Silicon`, platform key `windows_x86_64` or `macos`, and the
matching artifact name. All three exports succeeded and all three notice stages
passed 26/26. All three final package gates returned 1 because release-excluded
candidates were packaged. Artifact hashes:

| Platform artifact | Bytes | SHA-256 |
| --- | ---: | --- |
| Linux executable | 73519416 | `d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63` |
| Windows executable | 109128192 | `9133abb6bcc535d6c2f3e866e4c2c6e42cccffa6d4e27deb076e0012ac7a6b4b` |
| Windows/Linux/macOS PCK | 4849396 | `827d455230e7949de917b0faa40ea1a7041b7a669d85354dac29f172243f0db2` |
| macOS universal zip | 64429327 | `e92609a121a6aec007a692c72937a091ec86c98e9dc6d4c3953eb886753ef8d5` |

Raw logs, staged package roots and inventories are retained under
`work/agents/1f42ca22-c236-4f4c-943b-6729ba0a58bb/export-probe/` and are ignored
worker evidence, not release artifacts.

## Limitations

- The notice index is the selection authority; this does not prove a complete
  linker-symbol inventory or that every indexed component is linked.
- The real package gate intentionally fails while registered candidates remain
  `release_inclusion=false`. Their presence is not approval.
- Windows and Linux were cross-exported only. macOS was exported but not launched
  in this task. Signing, notarization and native target execution are unverified.
- The external notice boundary does not place texts inside the `.pck` and does
  not modify the macOS signed `.app`.
- No M8.6/M9 acceptance, gameplay, release-rights clearance or release readiness
  is claimed.
