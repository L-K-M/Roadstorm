# Ranking-reuse development slice: evidence draft

The Jolt proposal loop reuses its unchanged pre-advance ranking for each
observation. Neighbor runtime values remain read at each observation, so a
mid-loop invalid-world recovery is still visible. Legacy callers retain their
own ranking read, and later ticks recompute after advancement.

The independently reviewed runtime files hash to `f849a8b12785afa6daf2a1a7b3f4ccbeca2d10e1b7e2b7ccad3bee4a0fd0c7f4` (backend) and
`5f3ff17e2522302619415ddabeb4180dd0cfd5e6c121f698bc1ce7b4f04b9985`
(simulation). Mistral and Nemotron reviews covered those exact bytes; the latter
incorrectly claimed there were no other observation callers and that the old
runner enforced printed hash comparisons. The Mistral review correctly identified
both legacy callers and the source-binding gap. The revised runner enforces its
four frozen source hashes against the stage and post-run copies; this is not an
atomic protection against a concurrent writer that changes and restores bytes.

The revised runner's real Jolt lab passed 21 checks and its uninstrumented
120-tick baseline/candidate traces match SHA-256
`723ebc5ae1fd3334c048371046d954ed271efe654358991e8d4a8a13b459b09a`,
including three observed orders and one recovery. The 18 fake-runner checks
passed on the installed Bash versions; five direct-child supervisor controls
also passed. The supervisor intentionally does not contain descendants started
by the engine, and the laboratory does not prove rendered gameplay or a 4 ms
release budget. The runner review's suggestion that setsid kills process groups
is wrong; setsid only isolates the session and no group signal is sent.

A four-run eight-car timing sequence alternated baseline, candidate, candidate,
baseline. Every run passed 54 functional checks. Baseline p99 values were
5.501 and 5.077 ms; candidate values were 5.249 and 5.542 ms. All exceeded
the 4 ms target. Shared-machine load varied and no speedup is established.

The final scoped Mistral runner review passed, but inferred that the Bash
3.2 and 5.3 logs were duplicates because their output was byte-identical.
The coordinator invoked the two different interpreters independently; their
deterministic output matched. A separate Nemotron final review reported
fabricated hashes and is excluded from the verdict.
