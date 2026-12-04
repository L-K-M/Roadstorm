# Desktop development checkpoint at 1ac84ce

The package source is `1ac84cebfc155004c13808aec2242d6032a204cf`.
The pinned Godot 4.7.2 build verified all three inventories and all 73
required packed legal files per platform. The development ZIPs and their
checksums are in `work/agents/continuation-20261203/1ac84ce-native/preview-archives/`.

| Package | SHA-256 |
| --- | --- |
| macOS Universal | `0687f8afd1074ae87e702799303e8dc9d94f2c03d3ad24a9a551094305452fba` |
| Windows x86-64 | `61e178a1092331ae1df98c0a15142721df7c50d2b37863e0176635c089d52c71` |
| Linux x86-64 | `18d701dd30c21029e8ba2d815d9683a9f462e44c233a9414ba9a38ae126bdde0` |

The frozen export uses source tree `e48d7886a20b18fac30ba9ecead00f9aa9f1ee97`
and candidate digest
`388cb1af2aeb96db38f438130cdb1c2f4edd099e6846e0c0bda9b132b985fe49`.
The Mac executable passed headless and windowed launch on Apple Silicon.
The native Quick Race accepted keyboard throttle, displayed 9 km/h in an
eight-car field, and responded to Pause. Both HUD states had the ordinary
solo controls. The app was quit. The captures under
`native-quick-race-retest/` include pre-existing desktop alerts.
The Mac app uses an ad-hoc signature and is unnotarized. The exported Mac app also displayed all 74 offline notice cards. The
pinned developer binary exercised 266 license checks against the exact
packaged PCK, including its deliberate malformed-input controls. It
reported no failures. The native release binary has path overrides
disabled.

The previous `b124c16` build displayed a stray replacement button in solo,
and the engine reported a null call. The two registered drift tests caught
the runtime error in both strict local and hosted CI. The follow-up
regressions failed on that revision, then passed on the fixed source.
The six-circuit solo lab passed 54 checks and controller replacement
passed 57. The surrounding controls, deferred host, withdrawal and
two completed Garage Cup rounds passed 180, 35, 34 and 93 checks.
Controller events in these labs were synthetic.

Release-purpose Linux export refused 22 packed candidate assets at 117
paths. The two registered learned-pilot entries had no packed outputs.
The development packages are marked NOT_FOR_DISTRIBUTION in the export
directories. The Windows and Linux convenience archives also carry the
stamp and the selected external notices, and their contents were checked
against the original packages. The Mac download is the native app ZIP
and includes the packed notices.

The canonical local strict run passed import, validation, all six
registered tests and both deliberate failure probes. The manifest and
candidate registry checks passed for 24 entries and 78 unique paths.
[Hosted CI on the packaged source](https://github.com/L-K-M/Roadstorm/actions/runs/47268154551)
passed all six jobs. It includes separate native headless boots on
Windows Server 2025 and Ubuntu 24.04 using its own exported binaries and
sidecar packs. Both runners exercised the missing-PCK control. Windowed
play and physical input on Windows and Linux remain open.

The later repository commit records this evidence. Its diff is confined
to `docs/` and `review/`, which were excluded from all three exports.

Production Jolt still exceeds the 4.0 ms eight-car target in measured
trials. A qualified contact stream, detachable parts and presentation
integration remain prerequisites for cosmetic damage. Full Chassis effects,
Skyline and Storm Tour Career, accepted learned rivals, physical controllers,
reference-machine full laps, actual listening and mix approval, asset rights,
title disposition and public release stay open.

## Independent scope reviews

For the replacement feature, both candidate reviews on `b124c16`
passed their local-race scope. Their findings on repeated confirmation,
authority when all seats disconnect and refusal text were checked in
the follow-up. The coordinator also caught the solo error through the
packaged race. The original
[Beam](../../review/implementation/replacement-b124c16-beam-contributor.md)
and [GLM 5.4](../../review/implementation/replacement-b124c16-glm-5-4.md)
reports retain the evidence for the initial candidate.

The two separate rechecks on `1ac84ce` reproduced the replacement and
solo menu fixes.
[Reflection Beam Contributor via Command Code](../../review/implementation/replacement-1ac84ce-beam-contributor.md).
[GLM 5.4 via Pi and Z.ai](../../review/implementation/replacement-1ac84ce-glm-5-4.md).
The order of input routing before focused GUI handling was inspected in
source. Pairing tests used synthetic inputs and do not establish actual
gamepad or hot-plug behavior.

On `3108eec` both audio rechecks reproduced 133 Dummy-driver assertions
and the candidate registry validation. The narrowed correction tests an
actively playing menu stream before exercising the focus callbacks.
Both reviews leave actual listening and mix approval open.
[Reflection Beam Contributor via Command Code](../../review/implementation/music-3108eec-beam-contributor.md).
[GLM 5.4 via Pi and Z.ai](../../review/implementation/music-3108eec-glm-5-4.md).

GLM's supplementary probe left a stale Cancel button after it called the
adapter directly. The scene's production input path explicitly rebuilds
the menu after a successful claim. The recheck also recorded one
shutdown leak warning without attributing it to the replacement scope.
Both registered scene fixtures returned zero failures.
