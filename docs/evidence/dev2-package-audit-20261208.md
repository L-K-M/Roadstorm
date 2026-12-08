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

## Windows 11 desktop host

The published Windows x86-64 ZIP ran on Windows 11 Pro build 26100.
Its SHA-256 on the target was
`e7e033920fe6aab91f374c8acfd885f48d9a6f90c948fc5154170d82dd52cfa5`,
matching the GitHub asset and the verified dry run. Both the extracted
executable and its adjacent PCK matched the manifest hashes.

Python on the host was a Microsoft Store alias. A private PowerShell
runner performed the native boot, race-save, readback and offline
Licenses phases with the same expected counts and sealed profile
canary as the repository runner. The three phases passed 10, 5 and 5
checks. The two canary files retained their hashes with no new sibling.
The game's user directory was observed under the scratch `APPDATA`.
The pinned Windows engine resolves that data path from this variable.
[Godot Windows path implementation](https://github.com/godotengine/godot/blob/4.7.2-stable/platform/windows/os_windows.cpp#L2251-L2259).

A separate 40-frame launch reached the menu and exited 0 with OpenGL
3.3 Compatibility on the NVIDIA GeForce RTX 4090, driver 621.47. This
was Windows session 0 over SSH and reported that it could not request
the display timeout override. Evidence and the PowerShell harness are
in `work/agents/dev2-windows11-journey/`.

The same verified executable and PCK later reached the menu in the
logged-in Windows console session. A 960×540 OpenGL Compatibility window
on the RTX 4090 was visible. A synthetic click targeted to that window
opened Quick Race. A foreground client capture shows the Riviera grid,
cars, HUD and the countdown at 2. A normal close request exited 0.
The private APPDATA contained one game directory and no player profile.
Clean-up verified that the private task and directory were absent.

The menu capture SHA-256 is
`d050183c7b97f2322d312674656e78a04ab97ea5227486e53801347009d2bf8a`.
The race capture SHA-256 is
`ef6e5646f9a603c605511008d6d779371120e56977a6eafebea0bbc9954a8d0c`.
Both captures and the logs are in `work/agents/resume-windows-console/`.
A longer run captured the race in motion and the results overlay in
that same console session. Quick Race recorded seven AI times from
1:40.283 to 1:59.967. The player stayed idle and received a deadline
DNF with no completion awarded. The package again closed normally
with no player profile written. The running-race and results captures
have SHA-256 `901744492b95ea986d93ef9ad5ba7b2a96a4a997bb3941fec2228670bdb3c02c`
and `7a0780304071a259389dcd613e1c7061aea1fef2454181fc0f483b54960ff766`.
These console runs used synthetic menu input and Dummy audio. A
player-driven finish, physical input and sound remain open.

## macOS quarantine assessment

Downloaded the published macOS ZIP for `0.1.0-dev.2+4a4e8f09dd52`.
Its SHA-256 matched `SHA256SUMS`. Marked the downloaded ZIP with a
quarantine attribute, then extracted it with `ditto --qtn`, which
retained quarantine on the app. On macOS 27.0.1 ARM64, strict code-sign
verification passed for the universal bundle. Its signature is ad hoc
and has no team identifier. The Gatekeeper assessment
`spctl --assess --type execute --verbose=4` rejected it with exit 3.

A LaunchServices probe with `--version` created an app process from an
App Translocation path. The foreground catalog still reported Terminal.
The wrapper timed out after 25 seconds and the probe process was
terminated. The observed profile, backup and ghost bytes matched their
pre-probe snapshots. The final release still needs a quarantined
launch through the menu on a clean host. Raw results are in
`work/agents/dev2-macos-quarantine/`.
