# Preparatory debris pool policy

The isolated controller accepts a complete visibility snapshot for one to four
cameras. Invalid, incomplete or stale data treats debris as visible. A fresh
snapshot permits recycling the oldest off-screen piece at the 24-piece cap;
if all are visible the new fragment is skipped. Off-screen pieces fade without
shortening their six-second lifetime. The caller must follow the documented
frame ordering and resample after new fragments appear.

Patch SHA-256: `6823d95faf23d408594cb7bb28472c187d634ca6b945969ced39f32b1747e865`.
The fresh applied patch passed 22 cases and 808 visual checks, plus 120 reducer
checks. Two independent scoped reviews checked freshness and invalid batches;
Mistral also reproduced the labs. The initial private baseline attempt used an
empty archive and an overridden HOME; it failed and was discarded. Corrected
runs inherited HOME.

There is no race-owned shared pool, camera sampling, pause wiring, integrated
four-view review or performance acceptance yet. This is a preparatory slice,
not milestone or release acceptance.
