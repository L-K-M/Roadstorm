# Attributable multi-pair impact adapter

Base revision: `0c944e7b60c76f21ea552953a972809c565ca3bb`.
Engine: Godot `4.7.2.stable.official.ed1daf0bf`, Jolt Physics, headless, fixed 60 Hz.

## Scope

`RaceImpactFeed` now has a conservative multi-pair path backed by
`RaceOrderedImpactAdapter`. The adapter consumes only committed, opt-in ordered
response witnesses. It does not change resolver arithmetic, body commits,
production capture settings, physics masks, race state or presentation state.
Capture remains off by default and no production caller enables it.

This is coordinator-review evidence for a bounded adapter. It is not M1.8,
M5.9, milestone or release acceptance.

## Publication contract

The ordered path activates only when a committed result has more than one
`PairWitness`. The existing single-pair and wall paths remain in place.

A multi-pair tick publishes one pair-level `ImpactEvent` per primary-car
perspective. Pair order follows the first attributed operation sequence for
each pair; the canonical A perspective precedes B. Repeated operations are
aggregated only when each participant belongs to exactly one emitted pair and
no unattributed mutation overlaps the tick.

For each perspective:

- Severity is the stable norm of the first ordered pre-sample minus the last
  ordered post-sample for that participant.
- Post-contact velocity is the last ordered sample and must equal the committed
  resolver outcome.
- Imparted motion is the committed `ParticipantOutcome.imparted_motion_m`, used
  only because the participant has exactly one emitted contact.
- Contact point and normal come from the committed pair witness. The local
  point uses the primary car's committed final frame.
- Region uses the existing `RaceImpactFeed` policy applied to that committed
  point, frame, hull and normal. No wall collider or shape identity is created.
- Contact identity is assigned once and reused only for the same pair on the
  immediately following committed tick with the exact same contact point and
  normal. Sustained notifications coalesce without entering the ledger twice,
  which satisfies the cosmetic reducer's physical-contact idempotency contract.
  An observed clear tick ends the active identity. A missing tick or changed
  contact geometry refuses as ambiguous rather than claiming a separation epoch.

Every committed feed refusal binds the rejected tick and its complete
fingerprint. An exact retry repeats the refusal; a modified same-tick retry is
a conflicting retry. Refusal binding does not mutate the ledger, active contact
identities or the contact-id sequence. Contact IDs are allocated locally during
candidate construction and committed only after the complete ledger preflight
succeeds.

Same-tick retry classification precedes structural validation. Therefore an
exact malformed retry repeats its original refusal, while a modified malformed
retry reports a conflicting same-tick retry rather than allowing structural
validation to rebind the tick. Structural validation uses indexed traversal
because typed-array iteration skips stored null object entries. It refuses null
pair, wall, response-operation, response-sample, resolver-outcome,
resolver-contact, plan-segment, commit-contact, car and failure entries before
any candidate construction or fingerprint binding.

A non-ordered tick containing any refused candidate fails closed before
publication. This intentionally replaces the earlier partial-publication
behavior for malformed/independent wall negative controls. A valid-only wall
tick keeps its existing event semantics and coalescing.

Successful non-ordered commits clear ordered identity state, so ordered to
single-pair/wall to ordered transitions cannot inherit a false missing-tick
refusal. The non-ordered commit path also preflights its complete publication
batch before mutating the real ledger.

## Exact refusal limits

The ordered adapter refuses the complete multi-pair batch when any of the
following holds:

- Capture is absent, the digest is absent, the operation list is empty, or the
  list exceeds `CarCarResolver.MAX_RESPONSE_OPERATIONS` (`32768`).
- The committed resolver trace was not detached, trace validation fails, or the
  recomputed digest differs from `RaceMotionTick.Result.response_witness_digest`.
- Any operation is unattributed, has a non-pair source, uses an unsupported
  stage or kind, is not committed at the result tick, or lacks two canonical
  planar velocity samples.
- A pair lacks an attributed velocity operation, has inconsistent contact
  indices, or its operation point/normal disagrees with the pair witness.
- A participant appears in more than one emitted pair, has `contact_count != 1`,
  is world-clamped, or has a hull different from the feed hull.
- Any wall witness, wall constraint, world clamp, late overlap, island collapse,
  island fallback or unresolved inward pair is present.
- A pair normal is nonfinite, nonplanar or nonunit; a contact point or committed
  frame is nonfinite or degenerate; the contact point does not identify a hull
  surface in the reconstructed contact-time frame; or imparted motion is nonfinite.
- The complete ordered event batch exceeds the ledger's per-tick capacity. The
  default capacity is `64` events per tick and the default retention window is
  `8` ticks. Ordered publication preflights the complete batch in a temporary
  ledger before mutating the real ledger.

The resolver's existing participant and solver ceilings remain unchanged:
`16` participants, at most `120` pairs, `4` response iterations, `2` correction
passes, `0.25 m` correction per pass and `0.5 m` total correction. Shared-car
chains can commit physically but remain refused by this adapter because the
current witness does not attribute displacement per pair.

## Verification

The pinned runner `tools/attributed_impact_lab/run_attributed_impact_lab.sh`
uses a plain source snapshot, private scratch/cache directories and no `HOME`
reassignment. It checks engine logs for runtime and parse errors.

- New attributed-impact lab: `15` cases, `219` checks, `0` failed.
- Existing impact-feed lab: `9` cases, `71` checks, `0` failed.
- Existing ordered-witness lab: `8` cases, `273` checks, `0` failed.
- Existing motion-tick lab: `11` cases, `445` checks, `0` failed.
- Existing heading-reuse lab: `38` cases, `410` checks, `0` failed.
- Capture-disabled and capture-enabled `TRACE_PARITY` records match exactly.
- Deliberate `multi_pair` failure control exits `1` with `pass:false`.
- Canonical `scripts/build.sh -- --strict-warnings` passes import, validation,
  tooling self-tests, six discovered engine checks and both exit-code proofs.
  The project scan reports `520` scripts and `0` warnings.

The new lab covers real committed independent pairs, refusal and rollback,
fresh-world reversed-input replay, exact retry coalescing, witness-mutation
conflicts, distinct pair identities, single-pair payload compatibility,
capture on/off physics parity, shared-participant refusal, real wall overlap,
missing capture, missing samples, unattributed operations, nonfinite geometry,
velocity mismatch, atomic capacity refusal, same-tick refusal/retry binding,
consecutive sustained-contact identity and reducer contact coalescing,
ordered/single/wall mode transitions, contact-sequence preservation on capacity
refusal, non-ordered same-tick refusal binding and atomicity, mixed
valid/refused non-ordered candidates, null pair contacts, null witness
structure fingerprinting, top-level wall witness fingerprinting, stored null
array entries across pair/wall/response-sample/outcome contexts, same-tick
ordering for malformed retries, and the no-inferred-epoch limit across an
observed clear tick.

Hosted CI, full-race capture, cross-platform determinism, cosmetic consumption,
perceptual review and performance acceptance were not run or claimed.
