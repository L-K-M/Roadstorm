# Jolt gate timing and macOS component notices

## Committed gate timing

The opt-in Jolt backend exposes timing witnesses for accepted RaceState
gates. It publishes after the successful state advance, using the event's
pre-increment race tick. The accessor returns a copy of the latest witnesses.
Refused ticks and relocations clear the previous result.

A complete straight translation across cast substeps uses cumulative
accepted distance to place the gate crossing within the tick. Partial travel,
car or wall contact, clamping, positional corrections and prediction/commit
discrepancy leave a crossing untimed. A yaw-only correction with no
translation keeps timing available. Any pair contact in the shared tick
withholds timing for that tick. Time Attack and Arcade Rush still use the
kinematic timing path, with their existing record identities and references.

The real Riviera fixture crosses the gate on running tick 7 at 60 Hz.
Its two cast substeps travel 0.300708 m and the accepted witness is at
123,318 µs, inside [116,667, 133,333] µs. The base control failed the
missing-witness checks. The candidate passed all 16 checks, including
clearing the witness after a refused step. The recovery rollback and
postcommit suites passed 44 and 56 checks, and the postcommit retry
comparisons retained their expected digests.

## macOS notice selection

Both slices of the published dev.2 macOS executable define `_SDL_Init`,
`_ZSTD_decompress` and `_upnpDiscover`. The corresponding verbatim pinned
license paragraphs are now indexed and staged for macOS. The index grows to
72 records. macOS stages 29 component notices, and Windows and Linux stage
26 each with the new index hash. The SDL license retains its trailing blank
line from the pinned text. The offline screen passed 276 checks and accounts
for 77 cards. The Python notice, pack inventory and release assembly suites
passed 16, 31 and 70 tests, respectively.

The shipped dev.2 archives are unchanged. AccessKit has a positive macOS
symbol but needs its own notice reconciliation. Exact linked component and
font accounting for all final packages remains pending.

## Review and verification

The checkpoint combines `candidate.diff` SHA-256
`2b5bb316a2f1c7d26debcbbb95b7566f628f49ac8582cdb15195d147b3766a96`
and `license-lab.diff` SHA-256
`2dee98150970f2ffeb47ac0b2ab6f6029a0c006f575c36596b201ccfc122df98`
on base `d7e83ee`. The independent reviewers passed both patches. The
coordinator reran the affected checks on `5f92149` with both exact patches
and pinned Godot 4.7.2 in a private profile. Changes between the two bases
were evidence files. The final timing test exited cleanly without the
ObjectDB warning from the initial fixture. The final implementation checks
for a single complete straight plan and avoids direction comparisons on
rounded substep endpoints. The 16 Python notice checks are the combined
selection and reconciliation count.

The timing author used StepFun Step 5 via Pi. The notice author used NVIDIA
Nemotron 3.5 Super via OpenRouter and Pi. The coordinator updated the offline
reader fixture and independently checked the macOS symbols. The incomplete
review attempts were excluded. [Nemotron 3 Ultra review](../../review/implementation/jolt-timing-notices-nemotron-3-ultra-20261208.md), [Mistral Medium 3.5 review](../../review/implementation/jolt-timing-notices-mistral-medium-20261208.md).

The provenance audit attributes both new reports. Its findings on the
previous corpus are identical before and after this checkpoint at 176,
so the live-checkout provenance test remains red on those earlier items.
