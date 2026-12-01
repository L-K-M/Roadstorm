# OI-10 engine-bundled font and mark notice evidence

Date: 2026-12-01. Scope: the pinned Godot
`4.7.2.stable.official.ed1daf0bf` desktop export templates and their committed
OI-04 reconciliation. This record does **not** close OI-10.

## Inputs and method

Inputs were `licenses/GODOT-COPYRIGHT-INVENTORY.txt`, `licenses/`, the committed
[`tools/export_notices`](../../tools/export_notices/README.md) reconciliation,
and these read-only template files under
`work/agents/coordinator/toolchain-m01/prefix/export_templates/4.7.2.stable/`:

| Template | Bytes | SHA-256 |
| --- | ---: | --- |
| `macos.zip` | 123597580 | `88df5e2e6fee99088699be66e6d42e4da4fb0c5619d054297d755a49558a4792` |
| `windows_release_x86_64.exe` | 109268480 | `d34d36f3be1a6c49c56525ae86469b92e4f417ddf0b43cf00dd80c385c4b0562` |
| `linux_release.x86_64` | 73519416 | `d9f79ab89b5ae369aeed11c6052d402e8218cd503bf85b4a235f9c30c46a7c63` |

The `.tpz` was not extracted or installed. ZIP members and raw binaries were
read in place. `reconcile.py` streams hashes and OI-04 literal markers, then
scans bounded WOFF2 and PNG signatures in memory. It does not decompress,
extract, execute, or write template resources. ZIP central-directory names,
sizes and hashes remain in the manifests.

The Open Sans family identification was established by a separate offline
WOFF2 name-table read after in-memory Brotli decompression on 2026-12-01. That
one-time metadata inspection is not repeated by the standard-library
reconciler, which verifies the complete WOFF2 stream hash instead. The pinned
stream is 64100 bytes, has 17 tables, and SHA-256
`55809808749613ed9ef9ad4f61424a14d2aa265d74369ad43403b9761aa6bac4`.
Its identified family is `Open Sans SemiBold`; the inventory's corresponding
entry is `thirdparty/fonts/OpenSans*.woff2`, copyright 2020 The Open Sans
Project Authors, OFL-1.1.

The Godot logo identity is pinned to a 128x128, 3770-byte PNG with SHA-256
`bc626acf7b04ab704d55911d955f83959ee5921c5f3914d89c5bc1d8332159f7`.
The inventory entry is `misc/logo/*`, copyright 2017 Andrea Calabró,
CC-BY-4.0. The macOS `icon.icns` member is additionally matched by its
67500-byte whole-member SHA-256
`779ff524928785811d6d4c61f47a26491160b1092db9b610e85fcdfd9b2d2b2a`.
Other PNG signatures are counted but not asserted to be copyrightable marks.

## Per-platform observations

`embedded` means a pinned resource hash was observed. `not_observed` means no
pinned hash matched; it is not proof of absence.

| Asset | Kind | Inventory license | macOS | Windows x86_64 | Linux x86_64 |
| --- | --- | --- | --- | --- | --- |
| Open Sans SemiBold | font | OFL-1.1 | embedded | embedded | embedded |
| Droid Sans | font | Apache-2.0 | not_observed | not_observed | not_observed |
| Inter | font | OFL-1.1 | not_observed | not_observed | not_observed |
| JetBrains Mono | font | OFL-1.1 | not_observed | not_observed | not_observed |
| Noto Sans | font | OFL-1.1 | not_observed | not_observed | not_observed |
| Vazirmatn | font | OFL-1.1 | not_observed | not_observed | not_observed |
| Godot Engine logo | mark | CC-BY-4.0 | embedded | embedded | embedded |

There are 21 font/mark rows: 6 embedded and 15 not observed. Resource signature
counts are:

| Platform | WOFF2 streams | PNG streams | Embedded evidence offsets |
| --- | ---: | ---: | --- |
| macOS | 4 | 16 | WOFF2: 73276368, 156232224, 82614032, 171799120; logo PNG: 71463504, 154419933, 80800736, 169985277 |
| Windows x86_64 | 1 | 5 | WOFF2: 104339232; logo PNG: 104405408 |
| Linux x86_64 | 1 | 4 | WOFF2: 61578432; logo PNG: 57263808 |

The macOS archive contains both `godot_macos_release.universal` and
`godot_macos_debug.universal`, hence repeated offsets. This evidence does not
establish which architecture slice an export selects. No Windows PE group-icon
name was asserted: the literal `GODOT_ICON` marker was absent, while the pinned
logo PNG was present. That negative marker is not a claim that all icon
resources are absent.

## Notice reconciliation and OI-04 cross-reference

Every candidate has a matching inventory paragraph and embedded legal text.
Only `licenses/GODOT-LICENSE-MIT.txt` and `licenses/CC0-1.0-legalcode.txt` are
separate notice copies currently present. No
`licenses/GODOT-INVENTORY-OFL-1.1.txt`, Apache-2.0 copy, or
`licenses/GODOT-INVENTORY-CC-BY-4.0.txt` exists.

| Embedded asset | OI-04 component | Required notice status per platform | Required action |
| --- | --- | --- | --- |
| Open Sans SemiBold | `open_sans` | missing (3 rows) | Add `licenses/GODOT-INVENTORY-OFL-1.1.txt` with applicable copyright and OFL-1.1 text, and package it. |
| Godot Engine logo | none | missing (3 rows) | Add `licenses/GODOT-INVENTORY-CC-BY-4.0.txt` with Andrea Calabró attribution, CC-BY-4.0 text and source/change information, and package it. Suggested attribution is recorded in each JSON row. |

The OI-04 rows `droid_sans`, `inter`, `jetbrains_mono`, `noto_sans`, `open_sans`
and `vazirmatn` each show literal marker matches and `missing` notice status on
all three platforms. Their markers are consistent with names in the engine's
embedded copyright inventory table. They do not establish that the actual font
streams ship. In particular, OI-04's `open_sans` row alone cannot distinguish
inventory text from font data; the new pinned WOFF2 row supplies that
additional evidence. The logo has no dedicated OI-04 component row.

The unobserved font candidates remain `not_applicable` in the new font/mark
notice count because shipment has not been established. No notice waiver is
granted: each row records the action
`unresolved: verify actual exported contents before waiving notice`. Apache-2.0
and OFL-1.1 copy steps remain relevant if further inspection establishes
shipment.

## Verification and failure probes

Commands run from the repository root:

```sh
python3 -m unittest discover -s tools/export_notices -p 'test_*.py' -v
python3 tools/export_notices/reconcile.py --write
python3 tools/export_notices/reconcile.py --check
python3 tools/export_notices/reconcile.py --check --require-complete
python3 tools/export_notices/reconcile.py --probe-missing OFL-1.1
python3 tools/export_notices/reconcile.py --probe-missing CC-BY-4.0
python3 tools/export_notices/reconcile.py --probe-missing Expat
```

Results (the standalone probes inject a simulated notice in memory before
omitting it, so each demonstrates a present-to-missing transition without
changing `licenses/`):

- 9 unit cases passed, including four new font/mark cases.
- `--check` passed 9 checks: version pin, three generated manifests, JSON
  summary, inventory coverage, and three deliberate missing-notice probes.
- Component counts on each platform: 4 present, 21 missing, 0 not applicable.
- Font/mark counts on each platform: 0 present, 2 missing, 5 not applicable.
- OFL-1.1 probe: `PROBE detected missing notice for OFL-1.1: 3 font/mark
  records (3 simulated present-to-missing)`, exit 1 as required.
- CC-BY-4.0 probe: `PROBE detected missing notice for CC-BY-4.0: 3 font/mark
  records (3 simulated present-to-missing)`, exit 1 as required.
- Existing Expat probe: `PROBE detected missing notice for Expat: 12 component
  records (12 simulated present-to-missing)`, exit 1 as required.
- `--check --require-complete` exited 1 with `release notice gate: 69
  component/font/mark records lack a separate notice copy` (63 existing OI-04
  component rows plus 6 embedded font/mark rows). This is expected, not a
  regression in the reproducibility check.

## Closure conditions and residue

OI-10 remains open. Closure requires all of the following:

1. Copy the applicable Open Sans/OFL-1.1 and Godot logo/CC-BY-4.0 notices into
   `licenses/`; include the logo attribution, license link/source and modification
   statement. Re-run the probes and `--require-complete` after unrelated OI-04
   component notice gaps are also resolved.
2. At M8.6/T15, audit the actual exported packages, not only templates: confirm
   which embedded fonts/marks and icon variants are present per platform and
   exported configuration, then apply each applicable notice.
3. Resolve the five unobserved font candidates by stronger resource evidence or
   an explicit package-content finding. The present signature set is bounded and
   cannot prove their absence.
4. Verify the final offline Licenses screen and packaged notice files contain
   the same notices shown in the manifests.
5. Reconcile actual macOS slice selection and any platform-specific icons or
   derived logo assets. This record does not establish them.

The reconciliation remains reproducible against the hashes above. A successful
`--check` verifies generation and failure detection, not release readiness or
legal sufficiency. No legal review was performed.
