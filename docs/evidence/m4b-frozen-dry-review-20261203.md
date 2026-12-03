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

## Post-drift and Engine source regression

The coordinator ran the frozen check-only route on exact
`7fcd4acd101373c1c7746a856b1a381a1cf05cb1` with eight decisions and
no optimizer. The 54-row midpoint matrix completed in 74.923777 s.
The run took 92.690661 s overall and returned `dry_run_passed`.
It verifies the current implementation path after the playable
drift and Engine changes. The independent reviews above concern
`7dcc76e`. The 512-decision probe, performance gate and training
authorization remain open.

- Source archive SHA-256
  `55270156d122d595224b06f6bf9d524b1b6913b2c75ccd1537f63f954c9100c7`.
- Matrix SHA-256
  `8db26291df4a42c3834c2834f581d0e8e80a203c93a5a31daf35ffd034c3ee55`.
- Logs and ledger under
  `work/agents/continuation-20261203/7fcd4ac-frozen-dry/run/`.
