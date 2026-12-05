# Pending-result reconciliation laboratory

The in-memory `PendingResultReconcile` development component freezes a
validated v2 baseline and candidate, then compares a recovered profile with the
whole frozen profiles. A `HOLD` is unsuccessful. `RETRY` and
`ALREADY_APPLIED` are advisory comparisons; `authorized` remains false.

The caller must independently establish the candidate's derivation, profile
and event identity, a complete unambiguous recovery under a valid appropriate
lease, and the relevant publication and acknowledgement boundary. This
component provides none of those proofs, does not store pending data durably,
and is not wired into the game. It must not be used alone to retry or
acknowledge a save.

The shared checks run through `validate_pending_result_reconcile.gd` and the
CI-discovered `tests/presentation/test_pending_result_reconcile.gd`. The
`--intentional-failure` argument exercises a deliberate failed check and must
exit nonzero. Run direct engine checks in a private imported source snapshot;
engine script errors and missing or failed summary markers invalidate a run.
