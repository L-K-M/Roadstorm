# Development pre-release package inventory

Compared the three released `0.1.0-dev.2+4a4e8f09dd52` archives to the
[release manifest](https://github.com/L-K-M/Roadstorm/releases/download/v0.1.0-dev.2/release-manifest.json)
and to the notice inputs at source `4a4e8f09dd52`.

- All 113 archive members match the manifest by path, size and SHA-256.
  The totals are 41 for macOS, 36 for Windows and 36 for Linux. All
  78 selected notice copies match their pinned source bytes, 26 per archive,
  including the 69 platform notice records.
- The macOS package really contains both arm64 and x86-64 Mach-O slices.
  The executable in each slice and both other executables contain a
  WOFF2 stream with the pinned Open Sans SemiBold hash
  `55809808749613ed9ef9ad4f61424a14d2aa265d74369ad43403b9761aa6bac4`
  and a PNG with the pinned Godot logo hash
  `bc626acf7b04ab704d55911d955f83959ee5921c5f3914d89c5bc1d8332159f7`.
- The macOS packaged icon has SHA-256
  `80c2104cf67b0e7c53298f0bf5b8b20f2b159c98a7970a1175f4858044e46fd5`.
  Four of its raster icon sizes, 32, 64, 128 and 256 px, match PNG
  streams in the Windows executable by SHA-256.
- The packed Licenses check passed on the hosted package journeys and
  in the local macOS and SteamOS checks. It opened and checked 74
  documents per run.

The member and stream hashes come from ZIP reads and the bounded resource
scanners in `tools/export_notices/reconcile.py`, run separately over each
Mach-O slice. The exact offsets and digests are under the ignored
`work/agents/dev2-rights-audit/` job directory. An independent StepFun
inventory check confirmed notice selection and ZIP member hashes.

M8.6/T15, OI-04 and OI-10 remain open. The literal matches and bounded
signature scans establish the listed resources in these packages.
The exact linked third-party component set, any font resources stored
in other formats, and complete shipped-asset provenance still need
reconciliation against the final release packages.
