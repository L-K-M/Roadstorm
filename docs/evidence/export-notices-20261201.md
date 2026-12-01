# Per-build export notice reconciliation, 2026-12-01

## Scope and result

OI-04 remains **open**. This record reconciles the pinned Godot
`4.7.2.stable.official.ed1daf0bf` desktop templates at
`work/agents/coordinator/toolchain-m01/prefix/export_templates/4.7.2.stable/`.
No `.tpz` was present, extracted, or installed. ZIP members were streamed for
hashes and literal markers without writing extracted files. No Git state was
changed by this work item.

The checked-in result is:

- [`tools/export_notices/reconcile.py`](../../tools/export_notices/reconcile.py)
- [`tools/export_notices/test_reconcile.py`](../../tools/export_notices/test_reconcile.py)
- [`tools/export_notices/README.md`](../../tools/export_notices/README.md)
- per-platform manifests `macos.md`, `windows_x86_64.md`, and
  `linux_x86_64.md` under `tools/export_notices/`
- machine-readable [`summary.json`](../../tools/export_notices/summary.json)

The source inventory and export presets were not modified. The source inventory
SHA-256 is
`cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d`.

## Enumerated templates

| Platform | Exact template file | SHA-256 |
| --- | --- | --- |
| macOS | `macos.zip` | `88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792` |
| Windows x86-64 | `windows_release_x86_64.exe` | `d34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562` |
| Linux x86-64 | `linux_release.x86_64` | `d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63` |

The common metadata file is `version.txt`, containing `4.7.2.stable`; its
SHA-256 is in `summary.json`. Debug variants exist in the source directory but
are outside the release-template scope. The macOS ZIP contains exactly six
non-directory members, all recorded with exact name, size, and SHA-256 in the
JSON and macOS manifest:

- `macos_template.app/Contents/Info.plist`
- `macos_template.app/Contents/PkgInfo`
- `macos_template.app/Contents/Resources/PrivacyInfo.xcprivacy`
- `macos_template.app/Contents/Resources/icon.icns`
- `macos_template.app/Contents/MacOS/godot_macos_release.universal`
- `macos_template.app/Contents/MacOS/godot_macos_debug.universal`

The metadata members are inventoried, not extracted. No claim is made that the
icon is a Godot press-kit logo or that metadata independently requires a notice.

## Component and notice result

Each platform has 25 candidate component records. All 25 match an inventory
paragraph. Literal markers were observed for 24 candidates on each platform;
`dr_libs` had no selected marker. Presence of a string is not proof of linked
code, and absence of a string is not proof that code is absent.

| Platform | Separate notice present | Separate notice missing | Not applicable |
| --- | ---: | ---: | ---: |
| macOS | 4 | 21 | 0 |
| Windows x86-64 | 4 | 21 | 0 |
| Linux x86-64 | 4 | 21 | 0 |

The four present records per platform are Godot (`Expat`), Jolt (`Expat`),
Brotli (`Expat`), and DirectX Headers (`Expat`), using
`licenses/GODOT-LICENSE-MIT.txt`. This status means a source inventory paragraph,
license text, and separate copy exist; it does not by itself prove a complete
shipping notice bundle.

The 21 missing records per platform lack separate copied notice text under
`licenses/`, even though the inventory contains their source paragraph. This
includes engine-bundled font candidates Droid Sans (Apache-2.0), Inter
(OFL-1.1), JetBrains Mono (OFL-1.1), Noto Sans (OFL-1.1), Open Sans (OFL-1.1),
and Vazirmatn (OFL-1.1). Literal font-name markers were observed, so these are
not dismissed as absent. The JSON records the exact markers, source pattern,
license name, and notice status for every candidate. Compound license
expressions such as `BSD-3-clause and IJG` and `Unlicense or MIT-0` are retained
verbatim rather than reduced to an invented single license.

## Reproduction and verification

From a plain private source archive containing `tools/export_notices/`,
`licenses/`, and the three templates plus `version.txt`, with no `.godot/`
cache or engine executable, run:

```sh
python3 -m unittest discover -s tools/export_notices -p 'test_*.py' -v
python3 tools/export_notices/reconcile.py --check
python3 tools/export_notices/reconcile.py --probe-missing Expat
# Expected: exit 1, "PROBE detected missing notice for Expat: 12 component records"
python3 tools/export_notices/reconcile.py --check --require-complete
# Expected: exit 1, 63 component records lack a separate notice copy
```

Observed unit result: **5 test cases passed**. The reconciliation check passes
**6 checks**: three platform manifests, one JSON summary, version pin,
inventory coverage, and the deliberate missing-notice probe. The deliberate
probe detects all 12 Expat-dependent records (four per platform) and exits 1.
The stricter release-notice gate exits 1 with 63 missing component records.
Exact archive path and command output are recorded in the worker report.

This is a documented stdlib-only check because engine interaction is not needed
for file hashing, ZIP metadata reading, literal scanning, and notice parsing.
It does not validate an exported game package or a Licenses screen.

## OI-04 closure conditions and residue

OI-04 must not be marked closed until all of the following hold:

1. Build the actual M9.1 release packages with version/build identifiers and
   record hashes for every shipped path.
2. Establish the exact linked third-party component set per platform, replacing
   or supplementing the bounded 25-candidate literal scan. Resolve false
   positives and unverified absences with reproducible build metadata, symbol
   analysis, or a documented equivalent.
3. Confirm the selected macOS universal slice and exported resource set. Account
   separately for any debug template inclusion and for template metadata.
4. Resolve OI-10 by identifying engine-bundled font resources actually included
   in each package and copying the applicable Apache-2.0/OFL-1.1 notice texts.
5. Copy all applicable inventory legal texts into a deliberate release notice
   bundle and make `--check --require-complete` pass for that bundle. Do not
   treat the inventory's embedded legal texts as automatically shipped files.
6. Complete M8.6/T15 package-path accounting and M9.1 offline Licenses screen
   verification, including the engine MIT text, dependency texts, CC0 notice,
   and original-project statement.
7. Re-run the reconciliation against the final package inputs and preserve the
   resulting evidence with the release record.

OI-05 remains separately open for development tools. OI-10 remains open for
engine font/mark inclusion. No claim is made that the offline Licenses screen,
final package audit, platform launch verification, or release readiness is
complete.
