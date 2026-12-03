# Independent reviews of the M4B frozen dry run

Mistral Large 4 via Vibe and GLM 5.3 via Pi independently checked the
frozen no-optimization run at `7dcc76e32080926433cf185db85e66f7a0a167aa`.
They matched the source archive, manifest and ledger hashes and confirmed
eight check-only decisions, zero optimizer updates and 742 passing checks
across 54 real evaluation rows. The acceptance scope is source binding
and dry-run integrity. [Mistral review](../../review/implementation/m4b-frozen-7dcc76e-mistral-large-4.md).
[GLM review](../../review/implementation/m4b-frozen-7dcc76e-glm-5-3.md).

Both reviews identified that the 162-row v1 reference evaluation used
earlier bridge and simulation bytes. A fresh evaluation on
`b5b2e9e` is in progress. The main race simulation has changed since the
frozen dry run and requires an affected-candidate recheck. The
512-decision probe has a separate authorization and performance gate.
The optional Jolt race backend still exceeds the 4 ms tick budget,
and the production backend decision remains open. These reviews
leave the M4B milestone open.
