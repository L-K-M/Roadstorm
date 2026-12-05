Reviewer route: GLM 5.3 Flash via Mistral Vibe

# Independent review: pending_result_reconcile

Reviewer: standalone review agent, 2026-12-06. Static reading only.
No tests were run, no Git operations were performed, no helpers were
spawned, and nothing under the candidate source was modified, per the
task constraints.

## Scope

- `work/agents/resume-pending-reconcile/source/src/save/pending_result_reconcile.gd`
  (183 lines)
- `work/agents/resume-pending-reconcile/source/tools/pending_result_reconcile_lab/pending_result_reconcile_checks.gd`
  (567 lines)

Supporting code read for verification (read only):

- `src/save/profile_store.gd` (validate_profile, serialize_profile,
  parse_profile, is_int, code constants)
- `src/save/profile_schema_v2.gd` (validate, seal, checksum_for,
  MAX_SAFE_INT, default_profile)
- `tools/pending_result_reconcile_lab/validate_pending_result_reconcile.gd`
  (headless runner)

Line references below are to the two reviewed files unless prefixed with
another path.

## Verdict

Sound for its stated scope as a pure, fail-closed decision layer. I found
no correctness defect in the decision logic, the frozen-record handling,
the canonical comparison, or the integrity ordering. The gaps are
documentation and consistency items, plus a few concrete test-coverage
holes. None of them block use; the doc header and the recovered-snapshot
inconsistency should be addressed before lease/event integration.

## Verified behavior (by reading, not execution)

- Integrity before canonicalization. `_canonical_v2_profile` calls
  `Store.validate_profile` before `Store.serialize_profile`
  (pending_result_reconcile.gd:144-149). This ordering is load-bearing:
  `Schema.validate` verifies the SHA-256 checksum against the raw input
  (profile_schema_v2.gd:196-198), while `serialize_profile` reseals
  unconditionally with an empty checksum placeholder
  (profile_store.gd:133-150). Reversing the order would accept any
  corrupted profile with a fresh checksum. The checks pin this ordering
  for baseline, candidate, and recovered inputs
  (checks:289-306, expecting CHECKSUM_MISMATCH, not a reseal).
- v1 migration is blocked at this boundary. The explicit
  `schema_version == 2` pre-check (pending_result_reconcile.gd:140-143)
  runs before `validate_profile`, which would otherwise silently migrate
  v1 (profile_store.gd:121-130). `_non_v2_refused` (checks:188-215)
  covers missing, string, boolean, null, float, and version-3 markers on
  both creation and reconciliation.
- Full-profile comparison. Equality is on the canonical serialized
  string: sorted keys at every depth, full precision, checksum derived
  deterministically from the sorted body (profile_schema_v2.gd:204-209).
  Nested and top-level key order are ignored (checks:307-315,
  407-418); array order remains part of identity (checks:347-364);
  container-field changes hold (checks:316-346). Because the checksum is
  a deterministic function of the body, string comparison of sealed
  canonical forms cannot produce a false match on a checksum-only
  difference.
- Immutable frozen record. Inputs are never retained by reference; the
  record stores only canonical strings, and every accessor returns a
  freshly parsed, deep-duplicated copy (pending_result_reconcile.gd:45-50,
  124-133, 153-159, 162-172). Caller mutation of inputs, of returned
  baseline/candidate copies, and of `result.recovered` cannot change later
  decisions (checks:146-187, 419-445).
- Fail-closed recovery proof. The default status, UNVERIFIED,
  INCOMPLETE, and CONFLICTED all HOLD with `ok=false`
  (pending_result_reconcile.gd:101-109), and the match's `_` catch-all
  absorbs any out-of-enum value. A transaction receipt alone does not
  count as proof (checks:121-129). ALREADY_APPLIED and RETRY require
  COMPLETE_WRITABLE plus exact canonical equality.
- One-shot creation. A second `create_from_trusted_derivation` returns
  RECORD_ALREADY_CREATED and cannot substitute a changed candidate;
  the original frozen pair survives (checks:130-145).
- Generation handling. Candidate must be exactly baseline + 1 at
  creation (pending_result_reconcile.gd:69-72). Lower, equal, and skipped
  generations refuse (checks:252-261); the MAX_SAFE_INT boundary refuses
  advance and still reconciles the maximum safe candidate
  (checks:365-376). The `int()` coercions at lines 69-70 and 116 are
  redundant because validation already guarantees ints, but harmless.
- Never authorizes. `Result.authorized` is false on every path;
  `_expect` asserts this on every expectation (checks:548-556), so
  ok=true decisions (RETRY, ALREADY_APPLIED) are advisory only.
- Runner quality. `validate_pending_result_reconcile.gd` rejects unknown
  arguments and propagates the summary pass/fail to the exit code. The
  harness has an `--intentional-failure` mode that proves the harness can
  detect failure, guarding against a vacuously green run.

## Findings

### F1. Derivation is trusted, not proven (design boundary, must be understood by integrators)

`create_from_trusted_derivation` checks identity match and the
generation + 1 transition but nothing that proves the candidate was
actually derived from the baseline: no receipt continuation check, no
credit or progression conservation. `_derivation_not_proven`
(checks:393-406) shows a schema-valid, generation-correct candidate with
no event receipts still yields ALREADY_APPLIED. This is deliberate and
honestly named, and `authorized=false` keeps the write gate elsewhere,
but the boundary must survive integration: whoever builds the lease or
event path on top of this class must supply the derivation proof, because
this layer will not catch a fabricated candidate. Keep the
`_derivation_not_proven` case when that integration lands.

### F2. No module-level documentation (minor)

`profile_store.gd` and `profile_schema_v2.gd` carry `##` header comments
stating scope and invariants; `pending_result_reconcile.gd` has none.
The HOLD/RETRY/ALREADY_APPLIED contract, the advisory nature of ok=true,
and the trusted-derivation boundary from F1 belong in such a header. As
written, the contract is only discoverable by reading the checks.

### F3. Recovered snapshot is dropped on recovery-proof holds (minor, undocumented inconsistency)

On HOLD_CURRENT_STALE, HOLD_CURRENT_NEWER, and HOLD_CURRENT_CONFLICTING
the result carries the recovered profile snapshot
(pending_result_reconcile.gd:118-121, 171), but on RECOVERY_NOT_PROVEN,
RECOVERY_INCOMPLETE, and RECOVERY_CONFLICTED it carries `{}`
(pending_result_reconcile.gd:105-109 via `_failure` at 175-176), even
though the recovered profile was already validated in the latter cases.
If the split is intentional (content-evidence holds expose the snapshot;
authorization refusals do not), document it; as written it looks
accidental. No check asserts either behavior.

### F4. Silent empty-dict fallback on impossible internal corruption (minor)

`_profile_from_canonical` (pending_result_reconcile.gd:153-159) pushes an
error and asserts, then returns `{}`. In release template builds the
assert strips, so `baseline()`/`candidate()` would silently return empty
dicts, the one path in the module that is not loud at the call site.
Reachable only through corruption of private state that is only ever set
from validated serialization, so acceptable as an internal invariant per
repo conventions, but it is the weakest failure mode in the file.

### F5. Mixed code vocabularies on one channel (minor)

`Result.code` carries both module codes (identity_mismatch,
invalid_transition, hold_current_*, and so on) and store codes
(invalid_schema, unsupported_version, checksum_mismatch, file_too_large).
A caller switching on codes must handle both families, and nothing
enumerates which codes are possible per decision. Low risk while there
is one consumer; will bite if a second caller appears.

### F6. Repeated parse-and-validate on accessors (minor, performance note)

`baseline()` and `candidate()` re-parse and re-validate (SHA-256 over up
to 1 MB) on every call, and `_result` calls both plus a deep duplicate of
the recovered profile on every reconcile (pending_result_reconcile.gd:162-172).
Irrelevant at current call frequency; worth remembering if this lands
inside a per-frame or per-event loop.

### F7. Checks coverage gaps (minor)

- No case passes an out-of-enum recovery status (for example 99) to
  exercise the `_` catch-all directly; GDScript permits passing a raw
  int where an enum is typed, and fail-closed behavior there is
  currently unverified.
- `_frozen_record` and `_immutable_inputs` snapshot-check results only on
  the ALREADY_APPLIED and RETRY paths. HOLD results also return baseline
  and candidate copies; their detachment is unasserted.
- No case asserts F3's behavior either way, so a future change could
  silently start or stop returning recovered snapshots on refusals.
- `_create` (checks:524-528) returns the record even when creation
  failed; downstream failures then pile onto the case. The creation
  failure is still recorded, so this is a diagnostics nit, not a
  false-success risk.

### F8. Single-threaded assumption unstated (minor)

The class is a plain RefCounted with no synchronization and no comment on
thread expectations. Fine if the save layer stays main-thread only; state
that assumption where the pending record is created, or document it in
the F2 header.

## Limits for future lease/event/durability integration

- The pending record itself is not persisted. The frozen baseline and
  candidate exist only as in-memory canonical strings; a crash loses
  them unless the caller durably records them first. The store's write
  path provides same-directory temp-and-rename atomic publication but
  explicitly not a power-loss durability guarantee
  (profile_store.gd:56-58).
- No locking. `profile_lock.gd` is separate; reconcile neither acquires
  nor verifies a lease. COMPLETE_WRITABLE is an unverified caller claim,
  so the decision quality is bounded by the caller's recovery proof.
- No time or expiry concept. HOLD_CURRENT_* decisions have no staleness
  timeout; a lease layer must add that.
- Writes still flow through `ProfileStore.save`, which enforces its own
  generation-regression check; the reconcile layer must remain the only
  place that interprets equality against the frozen pair, or the two
  generation checks can drift.
- One pending record per instance; there is no batch or multi-profile
  handling. Callers needing several concurrent reconciliations hold one
  instance each.

## What this review did not do

- Did not execute the checks or the lab runner, per task constraints.
  Every claim above is from reading code, including the dependencies
  listed under Scope. The checks themselves may reveal runtime behavior
  that differs from the code as read; nothing here should be reported
  as "tests pass".
- Did not inspect quarantine, snapshot_recovery, or profile_session
  paths beyond what the reviewed files reference.

## Recommendation

Accept the candidate for its stated scope as a pure decision layer.
Before lease or event integration: add the module header (F2, including
the F1 boundary and F8 threading assumption), resolve or document the F3
snapshot inconsistency, and add the three missing check cases in F7.
Nothing here warrants blocking on correctness.
