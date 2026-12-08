# Desktop package checks on 4c4a56a

The pinned engine exported local smoke packages for macOS universal,
Windows x86-64 and Linux x86-64 from source `4c4a56a`. All three
package inventories verified 891 PCK entry hashes, required runtime
paths, packed legal texts and the platform notice selection.

| Package | Selected external notices | Verified packed entries |
| --- | ---: | ---: |
| macOS universal | 30 | 891 |
| Windows x86-64 | 26 | 891 |
| Linux x86-64 | 26 | 891 |

The macOS notice set includes the separately staged AccessKit notice.
The initial macOS inventory comparison mixed export caches across
platforms and reported 14 mismatched generated scene entries.
The clean retry exported and checked against the same isolated source
with a fresh generated scene cache.

The exported macOS executable contains both arm64 and x86-64 Mach-O
slices. A bounded scan found the pinned Open Sans SemiBold WOFF2 and
Godot logo PNG in both slices and in the Windows and Linux executables.
The macOS application icon matched the published dev.2 icon byte for
byte. The notice reconciliation passed all nine checks with
`--require-complete` and all 18 notice-tool unit tests passed. This
covers the currently declared notice set. Other embedded resource
formats and full linker/component attribution remain open.

Each package carries the smoke distribution stamp. The inventories,
selected notice hashes and artifact locations are under
`work/agents/resume-latest-smoke-packages/`.

## Native headless journeys

The macOS package running on arm64 and the Windows x86-64 package
both reached the menu, ran the scripted Riviera lap and saved its
result, then read the save back in a new process. Each passed 10
race-save, 5 readback and 4 Licenses checks. The offline screen loaded
78 documents and showed build `0.1.0-dev.2+4c4a56a989fe` on both hosts.

The macOS run used the canonical Python launcher on macOS 27.0.1.
Its private HOME contained the observed Godot user directory, and a
process sandbox denied access to the real profile directory. The
Windows 11 Pro build 26100 run used the equivalent PowerShell phases
with a private APPDATA and verified transfer hashes. Its temporary
directory was removed and checked afterward. Both runs preserved the
two sealed player-profile canaries byte for byte. The Linux check on
this source was limited to the package inventory. These smoke runs
leave final platform, physical input, audible playback and release
approval open.

On the same source, the canonical pinned-engine test command with
strict warnings passed all 55 checks. A fresh archive of the same
source passed all 121 fast lab rows and the deliberate-failure runner
checks. The fast run retained its default nonfatal warning policy.
The earlier full canonical `all` run at `993c376` passed 54 checks
and all 345 tooling self-test cases. The source and report locations
are under
`work/agents/resume-time-attack-strict-tests/` and
`work/agents/resume-seam-canonical-ci/`.

## Gameplay capture

On the same source, three 1600×900, 30 fps clips used the real
RaceWorld with the existing course meshes, HUD, audio and local
input path. The scripted driver ran solo on Riviera and Canyon
and drove four independently staggered slots on Metro. Each
clip advanced 384 committed ticks in 192 frames. The 19.2-second
preview decodes end to end with H.264 picture and AAC sound from
the actual game mix. The three screenshots are frames from the
same captures.

The preview's SHA-256 is
`4ac63bb147db8bb6e8ce8bc04e2fba1ac9840fa66730c3a5606db84e540b3cc1`.
The local media path, capture script, logs and hashes are under
`work/agents/resume-gameplay-capture/`. Final trailer approval,
physical controls and listening approval remain open.
