Reviewer route: StepFun Step 5 via OpenCode

# Scoped read-only recheck: revised pending result reconciliation core

Date: 2026-12-05

## Verdict

**PASS for continued development as an unused, advisory, in-memory decision core. NOT APPROVED for live retry authorization, save acknowledgement, or pending-result integration.**

The revision resolves the prior `HOLD` success ambiguity, makes the non-authorizing nature of every result explicit, expands the requested checksum/canonical/container coverage, and fails loudly on an internal canonical parse invariant. The real integration blockers remain: `COMPLETE_WRITABLE` is still a caller-supplied enum rather than lease-bound recovery proof, creation still trusts an unverified event derivation, and the pending record is still process-local with no durable event identity.

No tests, Godot commands, linters, typecheckers, helpers, or project scripts were executed. `HOME`, `home`, and `CODEX_HOME` were not overridden. No external directories or quarantine were accessed. This report is the only file written.

## Candidate identity

All code references below are relative to `work/agents/resume-pending-reconcile/source/`.

- `src/save/pending_result_reconcile.gd`: SHA-256 `fb72b63830550d4a64294792406975af76fd9e4d78a48694e312ce6cc006f064`
- `tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd`: SHA-256 `c352f096574f11c25a6691d715633ef7beb6d289537cdc2fa020641f704aa4b3`
- `tests/presentation/test_pending_result_reconcile.gd`: SHA-256 `9bf035bc13a79ab29445b12bc5c7d07ad9223f77a766af7574bce4e459afe4cc`
- `tools/pending_result_reconcile_lab/validate_pending_result_reconcile.gd`: same wrapper content as the presentation test
- Same-source dependencies are unchanged from the prior review: `profile_store.gd` `477e2c9c...`, `profile_schema_v2.gd` `ca00a6e2...`, `profile_session.gd` `ca86afad...`, `snapshot_recovery.gd` `cef13a69...`

## Prior findings disposition

| Prior finding | Status | Recheck basis |
| --- | --- | --- |
| 1. `COMPLETE_WRITABLE` is not recovery proof or a live lease | **Open blocker before integration** | The API still accepts the bare enum at `src/save/pending_result_reconcile.gd:90-109`. No lease, slot, conflict, or recovery-result validation was added. |
| 2. `HOLD` returns `ok=true` without authorization semantics | **Resolved for this core** | All hold paths now return `ok=false`; every result sets `authorized=false`; advisory messages mark `RETRY` and `ALREADY_APPLIED` as non-authorizing. |
| 3. No durable pending record or event identity | **Open blocker before integration** | State is still only `_baseline_canonical`, `_candidate_canonical`, identity, and generations in memory (`:45-50`). No persistence or event ID exists. |
| 4. Trusted derivation is unchecked | **Open by design, now explicit** | Creation still checks only v2 validity, identity, and generation. `_derivation_not_proven()` demonstrates an arbitrary valid candidate can produce `ALREADY_APPLIED`, but the result remains unauthorized. |
| 5. Checksum and full-canonical coverage gaps | **Resolved in test source** | Creation checksum negatives, recursive key order, all major containers, array order, version markers, generation limits, and volume normalization are now covered. |
| 6. No runner or CI registration | **Mostly resolved** | `tests/presentation/test_pending_result_reconcile.gd` is under the canonical `tests/**` discovery root and is a valid `SceneTree` wrapper. The suite-specific `--intentional-failure` mode is still not invoked by CI. |
| 7. Silent canonical parse failure | **Resolved** | `_profile_from_canonical()` now calls `push_error()` and `assert(false)` before returning `{}` (`src/save/pending_result_reconcile.gd:153-158`). |

## Confirmations

### HOLD failure semantics

Every `HOLD` path now fails closed:

- record-not-created, invalid recovered schema/version, identity mismatch, and recovery-proof failures go through `_failure()` (`src/save/pending_result_reconcile.gd:90-109`, `:175-176`);
- stale, newer, and same-generation conflicting current profiles call `_result(false, HOLD, ...)` (`:116-121`);
- the only `_result(true, ...)` calls are `ALREADY_APPLIED` and `RETRY` (`:111-114`).

The checks assert `ok=false` for all hold cases, including receipt-only conflicts, changed candidates, stale/newer currents, identity mismatch, invalid values, and checksum corruption (`tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd:99-127`, `:188-249`, `:262-304`, `:316-362`, `:515-521`). No remaining source path returns `ok=true` with `decision=HOLD`.

### Advisory authorization

`Result.authorized` defaults to false and `_result()` always assigns false (`src/save/pending_result_reconcile.gd:35-43`, `:162-171`). No source path sets it true. `RETRY` and `ALREADY_APPLIED` messages explicitly begin with `advisory:` (`:111-114`).

The shared `_expect()` asserts `not result.authorized` for every checked result (`tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd:548-556`). `_derivation_not_proven()` additionally checks that an already-applied decision without event binding remains unauthorized (`:393-404`).

This is sufficient for an unused development core: `ok=true` means an advisory decision was computed, not that a live action is permitted. Integration code must not treat `ok`, `RETRY`, or `ALREADY_APPLIED` as authorization.

### Checksum and container coverage

The production ordering remains correct: v2 is gated explicitly, `Store.validate_profile()` verifies the supplied checksum, and only then does `Store.serialize_profile()` canonicalize/reseal (`src/save/pending_result_reconcile.gd:136-150`).

The revised checks now discriminate the important regression cases:

- stale baseline checksum after a credits mutation: `CHECKSUM_MISMATCH` (`tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd:289-295`);
- corrupt candidate checksum: `CHECKSUM_MISMATCH` (`:296-299`);
- corrupt recovered checksum: `CHECKSUM_MISMATCH` (`:300-304`);
- validly resealed changes to `cups`, `records`, `ghost_index`, `upgrades`, `unlocked_car_ids`, `applied_transaction_ids`, `control_presets`, and `slot_preferences` all produce `HOLD_CURRENT_CONFLICTING` with `ok=false` (`:316-344`, `:515-521`);
- the fixture is schema-validated before each hold expectation, so these are canonical-identity tests rather than invalid-schema tests.

Together with existing cases for identity, display name, generation, settings, progress, credits, schema version, and checksum, the suite now exercises every v2 field either as an equality dimension or a refusal dimension.

### Canonical invariants

The revised source and tests preserve the intended canonical semantics:

- full `ProfileStore.serialize_profile()` string equality, not field-subset comparison (`src/save/pending_result_reconcile.gd:111-121`);
- recursive object-key order is ignored (`tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd:307-313`, `:489-502`);
- array order remains significant (`:347-362`);
- Schema's integer-to-float volume normalization and resulting checksum reseal are explicitly documented by test (`:377-390`);
- v1, missing, string, boolean, null, float, and unsupported integer version markers are refused (`:188-213`);
- lower, same, skipped, maximum, and maximum-minus-one generation boundaries are covered (`:252-259`, `:365-374`);
- frozen canonical strings, detached deep copies, input immutability, and candidate-substitution refusal remain covered (`:130-185`, `:419-443`);
- an internal canonical parse failure now logs and asserts instead of silently returning an empty profile (`src/save/pending_result_reconcile.gd:153-158`).

### Test discovery

`tools/ci/ci.sh:1378-1402` discovers every `.gd` file under `tests/` and `tools/smoke/`. `tests/presentation/test_pending_result_reconcile.gd` is therefore discoverable without a bespoke runner. It preloads the shared checks, handles unknown arguments with exit 2, runs the suite, and exits nonzero when `summary["pass"]` is false (`tests/presentation/test_pending_result_reconcile.gd:1-16`). The older lab validator delegates to the same checks, so there is one source of test behavior.

The generic CI exit-code proof still runs, but CI does not invoke this suite's own `--intentional-failure` flag. That is a residual evidence gap, not a correctness blocker for the unused core.

## Remaining real-lease, event, and durability blockers

### 1. No lease-bound recovery proof

`reconcile(recovered, recovery_status)` still trusts `RecoveryStatus.COMPLETE_WRITABLE` (`src/save/pending_result_reconcile.gd:90-109`). It does not prove that the dictionary came from `ProfileStore`, that primary/temp/backup were examined, that the selected snapshot was highest and unambiguous, that no conflict marker remains, or that a matching lease is live.

This remains material because `ProfileStore.load()` can return a valid backup with `ok=true` while requiring explicit recovery acceptance, `SnapshotRecovery.recover()` can return an older snapshot with `ok=true, writable=false`, and `ProfileSession.load()` releases its lease before returning. The new `authorized=false` output correctly prevents this core from granting permission, but it does not validate the caller's recovery claim.

**Before live use:** require a proof object produced under a matching lease and bind it to profile identity/path, selected slot, generation, canonical digest, pending-record/event ID, writability, conflicts, and lease token. Revalidate under the lease used for publication or acknowledgement.

### 2. No event-bound derivation

Creation still accepts any valid v2 candidate with the same identity and generation baseline plus one (`src/save/pending_result_reconcile.gd:53-72`). The new `_derivation_not_proven()` case confirms that removing the receipt, resetting the sequence, reducing credits, and resealing still yields `ALREADY_APPLIED`; only `authorized=false` prevents that decision from being a permission.

**Before live use:** bind the pending record to the pre-GO event-instance ID and immutable result, and verify the candidate delta and receipt/sequence transition in the progression service.

### 3. No durable pending record or restart recovery

The candidate still has no pending-record schema, event ID, profile slot/path binding, serialization, restart load, or immutable lifecycle history. A process exit after a failed save still loses the frozen baseline/candidate and the ability to distinguish retry from already-applied state.

**Before live use:** persist and validate a versioned pending record with canonical baseline/candidate bytes or digests, generations, event identity, provenance, and lifecycle state. Add restart, interrupted publication, duplicate retry, and post-publication/pre-acknowledgement integration coverage.

### 4. No production usage

A source search finds `PendingResultReconcile` only in its own definition and the two test paths. There is no call from `ProfileSession`, `SnapshotRecovery`, race publication, menu flow, or another production service. This matches the requested scope of an unused development core and means none of the live blockers is currently reachable through gameplay.

## Residual validation limits

- The revised tests were inspected but not executed, so no runtime, import, typecheck, lint, CI, or platform result is claimed.
- The suite-specific deliberate-failure mode is not automatically exercised by canonical CI.
- There are no real-filesystem, real-lease, multi-slot recovery, restart, or durability tests for this core because those integrations do not exist yet.
- `authorized` is an advisory output field, not an enforcement mechanism or capability. Future integration must enforce permission at the lease-bound service boundary.

## Final scoped conclusion

The revised candidate is coherent and fail-closed **as a pure advisory comparator**. Prior local API and coverage findings are addressed. Keep it unused until the recovery-proof, event-derivation, and durable pending-record layers exist and are tested with the real `ProfileSession`/`SnapshotRecovery` lifecycle.
