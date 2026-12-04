# Full Riviera Classic race matrix

Source `a565efff055d938a7f91e5e179f0d93a57f13410`, pinned Godot
4.7.2, Apple Silicon. Four isolated ranges covered seeds 1000 through
1099 exactly once for each of Rookie, Racer and Expert. Each range ran
the repository's full Riviera loop with eight Classic opponents and
the three starter tunes. The matrix ran a mechanical pass and a
standard-deadline pass for every seed and difficulty.

| Pass | Races | Starts and finishes | Recoveries | Deadlocks | Deadline DNFs |
| --- | ---: | ---: | ---: | ---: | ---: |
| Mechanical | 300 | 2,400 of 2,400 | 0 | 0 | 0 |
| Standard deadline | 300 | 2,400 of 2,400 | 0 | 0 | 0 |

Every shard finished its real runner and its deliberate failure probe
exited 3. The shard wrapper declines milestone acceptance for ranges
of 25. A private aggregate reused the checked-out lab's
`FullLoopLab.summarize` against all 100 records, after checking exact
input hashes, contiguous seed coverage, three difficulties per seed,
and both passes. Its mechanical and standard gates passed.
Combined JSON SHA-256 is
`b2ae66107c1f7b0ad34f70cfbec2592219dd960a88c6eb00a432d67f8871f345`.

This is the full Riviera kinematic matrix for the recorded source.
The lab observes proximity and ordered progress. The Jolt backend,
physical contact, rendered close-racing fairness and the integrated
M4 milestone remain outside its evidence.
