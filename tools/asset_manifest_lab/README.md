# Candidate asset registry lab

Focused standard-library checks for the 2026-12-03 candidate registration in
`assets/manifest.json`. This lab complements the full contract validator in
`tools/asset_manifest/`; it does not replace it and does not verify legal
adequacy or technical metadata.

## Run

```sh
tools/asset_manifest_lab/run_checks.sh
```

Or directly:

```sh
python3 tools/asset_manifest_lab/check_candidates.py --root .
python3 tools/asset_manifest/validate_manifest.py --root . assets/manifest.json --check-hashes
```

## What it proves

- Every entry carries the required contract field groups and authoring fields.
- Stable asset IDs are unique and match the project `stable_id` pattern.
- The engine-family entry covers exactly twelve WAVs and its manifest, records
  the known route/job, and cross-checks its common and per-loop fundamental, RMS,
  DC and peak values plus evidence counts against the committed family manifest
  and evidence record.
- Every recorded output path exists, has a `sha256:<64 hex>` record, and the
  digest matches the file on disk.
- No output path is claimed by two entries.
- `release_inclusion` is `false` for every candidate, and `review.status` is
  `pending`.
- Rights records resolve, first-party creative material is `CC0-1.0`, and the
  open items `OI-01`, `OI-02` and `OI-03` remain visible.

This focused lab does not verify legal adequacy, listening quality, loudness,
true peak or runtime behavior. The full contract validator and its test suite
remain required.
