# Kinematic replay v2

The frozen `e9729b2` replay check ran a real eight-car race and failed at
capture. The simulation's initial-state record had gained finish policy,
seeded grid, requested slots and individual personalities. The recorder
still required the earlier key set and omitted the latest motor parameters.

The revised format records the route-local kinematic scope, both grid slot
maps, the finish policy and all resolved motor tuning fields. The replay
fixture resolves its starter cars through the same typed stock mapper as the
playable scene. The 45,000-tick execution limit covers the ordinary
38,700-tick runtime budget with countdown. A version 1 replay explicitly
requires its original simulation and replay source. The current code does
not reinterpret the historical format using the newer race rules.

Using pinned Godot 4.7.2 on macOS, the frozen base plus the replay overlay
passed 51 checks across ten cases. The failure probe exited 3 as required.
The seeded case on full Riviera captured a 30-tick countdown, 60 race ticks,
shuffled start slots and the wait-for-humans policy. It restored with the
same final digest. Bounds controls refused an excessive execution cap even
with a short recorded run. Identity controls detected changes to grip and
surge tuning.

The process-level CLI suite passed 122 checks. Repeated captures were
byte-identical. A new process reproduced final digest
`30faec34392e95b1d14f61042b2ec044811f651ebdc492be5a72d171eedc7353`.
The tests exercised malformed, oversized and incompatible records, parser
errors, bounded timeouts and preservation of existing output on refusal.
Replay evidence remains limited to a fresh kinematic simulation build.
