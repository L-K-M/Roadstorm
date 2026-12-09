# Godot export notice copies

Separate copies of the notices that Godot `4.7.2.stable` export packages
need, one directory per platform.

## Scope and provenance

- Source: [`../GODOT-COPYRIGHT-INVENTORY.txt`](../GODOT-COPYRIGHT-INVENTORY.txt),
  SHA-256 `cb1980c88089573bcacd7221d777c689bb8bbd778799f24c27fca0fe5f774d6d`.
- Copies: 73 files for the 73 platform records: 27 on macOS and 23 per
  platform on Windows x86-64 and Linux x86-64. Each destination is named by
  platform, record kind, record identity and license expression.
- The macOS selection includes SDL (Zlib), Zstandard (BSD-3-clause),
  MiniUPnP (BSD-3-clause) and AccessKit (Expat); both Mach-O slices of the
  macOS export define the corresponding component symbols.
- [`index.json`](index.json) records every source inventory entry, source
  legal-text line range, destination path and SHA-256; where a copy also
  carries its inventory entry as an attribution prefix, the record adds
  `inventory_attribution_source` with that entry's line range and SHA-256.
- Each legal-text paragraph is copied verbatim. The two combined expressions,
  `BSD-3-clause and IJG` and `Unlicense or MIT-0`, contain both named paragraphs
  verbatim, separated by one blank line. No license text is paraphrased or
  truncated. The AccessKit copy includes its inventory attribution before
  the standalone Expat grant. The shared engine Expat file covers the
  existing shared selection records.

## Status

The reconciliation reported no missing component, font or mark notice for
macOS, Windows x86-64 or Linux x86-64. It worked from a bounded candidate
set and literal signatures, so it does not prove that every listed
component ships in every package.
