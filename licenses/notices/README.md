# Godot export notice copies

These files close the separate-notice-copy residue reported by
`tools/export_notices/reconcile.py` for Godot `4.7.2.stable`.

## Scope and provenance

- Source: [`../GODOT-COPYRIGHT-INVENTORY.txt`](../GODOT-COPYRIGHT-INVENTORY.txt),
  SHA-256 `cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d`.
- Copies: 69 files for the 69 previously missing platform records, 23 per
  platform. Each destination is named by platform, record kind, record identity
  and license expression.
- [`index.json`](index.json) records every source inventory entry, source
  legal-text line range, destination path and SHA-256.
- Each legal-text paragraph is copied verbatim. The two combined expressions,
  `BSD-3-clause and IJG` and `Unlicense or MIT-0`, contain both named paragraphs
  verbatim, separated by one blank line. No license text is paraphrased or
  truncated.
- The existing [`../GODOT-LICENSE-MIT.txt`](../GODOT-LICENSE-MIT.txt) remains the
  separate Expat notice for the records that already had one.

## Closure status

The missing-copy residue is closed: the reconciliation reports zero missing
component/font/mark notice records on macOS, Windows x86-64 and Linux x86-64.

OI-04 and OI-10 are **not fully closed**. The reconciler uses a bounded candidate
set and literal/resource signatures; it does not prove that every candidate is
linked into or selected by a shipped package. Exact per-package component and
font/mark selection remains M8.6/T15 work, and the offline Licenses screen
remains M9.1 work. The source inventory itself is unchanged.
