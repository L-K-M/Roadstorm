# Independent reviews of the M4B frozen dry run

Mistral Large 4 via Vibe and GLM 5.3 via Pi independently checked the
frozen no-optimization run at `7dcc76e32080926433cf185db85e66f7a0a167aa`.
They matched the source archive, manifest and ledger hashes and confirmed
eight check-only decisions, zero optimizer updates and 742 passing checks
across 54 real evaluation rows. The acceptance scope is source binding
and dry-run integrity. [Mistral review](../../review/implementation/m4b-frozen-7dcc76e-mistral-large-4.md).
[GLM review](../../review/implementation/m4b-frozen-7dcc76e-glm-5-3.md).

Both reviews identified that the 162-row v1 reference evaluation used
earlier bridge and simulation bytes. The refreshed evaluation below uses the exact
`b5b2e9e` archive. The main race simulation has changed since the
frozen dry run and requires an affected-candidate recheck. The
512-decision probe has a separate authorization and performance gate.
The optional Jolt race backend still exceeds the 4 ms tick budget,
and the production backend decision remains open. These reviews
leave the M4B milestone open.

## Refreshed v1 reference evaluation

Exact source `b5b2e9ef3e972ab066775515079b26dd4a929b55` used no overlays.
The source archive SHA-256 was
`5ac2b613dd7448133f5cf0b36acd7bd14a8759166be5f5b8b64ed46867c735fc`.
Pinned Godot ran the same 162 historical evaluation rows in 212 seconds
under the 600 second cap. No optimizer or 512-decision process ran.

| Existing actor | Finishes | Caps | Rows with recovery | Maximum parity error |
| --- | ---: | ---: | ---: | ---: |
| Surge v1 | 81/81 | 0 | 0 | 2.461e-6 |
| Switch v1 | 81/81 | 0 | 81 | 3.088e-6 |

Switch recovered once in every episode. The previous result had 63 finishes
and 18 caps. The new run used the current bridge and simulation together.
It measures the existing raw-control actors and leaves the conditioned
v2 actor acceptance gate open.

Evidence lives under `work/agents/continuation-20261203/b5b2e9e-rebaseline/results/`.
The summary SHA-256 is
`46a7a48aec0358debb4007063a75b997be8a103bb14822b4447ceed072a6fe8e`.
The 21,756-sample parity report SHA-256 is
`85c69c5f558b777dab295b85e02b59de46827c1836c97f46b3b5e71e6795e0fb`.
