# Bounded interactive race telemetry

Every restored interactive race keeps the newest 600 diagnostic tick
records. The kinematic and optional Jolt recorders use the same bound.
The standalone simulation retains its full history for replay and
learning. The latest committed event remains available to Time Attack
and Arcade Rush.

A fixed-drive Local Cup run on the Apple M4 Max finished a three-lap
Riviera round and passed all 34 withdrawal and scene-transition checks
with and without this change. With the pinned engine and the same
private driver, `/usr/bin/time -l` measured maximum RSS of
1,956,298,752 bytes before and 421,511,168 bytes after, a 78% reduction
in this scenario. This is one paired measurement. The scene driver
already yielded periodically before the comparison.

The standalone and bounded comparison committed 1,100 ticks and passed
1,117 checks. The newest record, classification and current state
matched. The existing replay validator passed all 57 checks. A
separate real Jolt run passed 54 functional checks, retaining ticks
902 through 1501. Its measured 5.09 ms p99 remains above the 4.0 ms
production gate. The original stock Time Attack validator passed
36 checks on the worker's bounded snapshot, including a real flying
lap, saved personal best and ghost.
