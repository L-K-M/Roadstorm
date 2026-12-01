# Export notice reconciliation

`reconcile.py` is a Python-standard-library tool for Godot
`4.7.2.stable.official.ed1daf0bf` desktop templates. It does not invoke Godot,
extract archives, install templates, or modify source notices.

Inputs are read from these checkout-relative paths:

- `work/agents/coordinator/toolchain-m01/prefix/export_templates/4.7.2.stable/version.txt`
- the same directory's `macos.zip`, `windows_release_x86_64.exe`, and
  `linux_release.x86_64`
- `licenses/GODOT-COPYRIGHT-INVENTORY.txt` and `licenses/`

Outputs are `macos.md`, `windows_x86_64.md`, `linux_x86_64.md`, and
`summary.json`. Regenerate with:

```sh
python3 tools/export_notices/reconcile.py --write
python3 tools/export_notices/reconcile.py --check
python3 -m unittest discover -s tools/export_notices -p 'test_*.py' -v
```

`--check` verifies the version pin, three generated manifests, generated JSON,
inventory paragraph coverage, and a deliberate missing-notice probe. It is a
reconciliation/reproducibility check, not release approval. Add
`--require-complete` to fail while any candidate lacks a separate notice copy:

```sh
python3 tools/export_notices/reconcile.py --check --require-complete
```

The standalone deliberate failure probe is:

```sh
python3 tools/export_notices/reconcile.py --probe-missing Expat
# Expected exit 1 and: PROBE detected missing notice for Expat: 12 component records
```

## Status meanings

- `present`: the candidate's inventory paragraph matches, its license name has
  legal text in the inventory, and a separate notice copy exists under
  `licenses/`. Currently only the engine MIT/Expat text qualifies.
- `missing`: applicable candidate without the complete separate notice chain.
  This includes both absent inventory coverage and absent copied notice text;
  the JSON distinguishes `inventory_status`, `inventory_legal_text_status`,
  `notice_source`, and `notice_status`.
- `not_applicable`: platform-gated candidate with no literal marker evidence.
  This is a conservative classification, not proof of absence.

The license inventory covers source-tree patterns. Its embedded legal texts are
evidence of source coverage, not automatically a packaged notice. The release
process must deliberately copy the applicable texts and audit the actual export.

## Method and limits

ZIP central-directory entries are streamed for SHA-256; they are never written
to disk. Raw binaries are hashed and streamed for literal component markers.
The macOS archive includes release and debug universal executables, both scanned.
The JSON records all six non-directory members with exact names, sizes, and
SHA-256 values. Metadata members are `Info.plist`, `PkgInfo`,
`PrivacyInfo.xcprivacy`, and `icon.icns`; they are not separately asserted to
be copyrightable or covered by the Godot logo entry.

The component list is an explicit 25-entry candidate set, not a linker-symbol
inventory. A marker match establishes presence of a literal string only. Generic
markers can be false positives, and a missing marker cannot establish absence.
Embedded fonts and codecs are not extracted, so their internal resource names
cannot be enumerated. Platform gates only apply to candidates without observed
markers. This residue prevents OI-04 closure.
