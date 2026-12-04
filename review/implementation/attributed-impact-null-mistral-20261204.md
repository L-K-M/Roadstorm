# Attributed impact null-entry recheck

Reviewer: Mistral Vibe `mistral-large-4-0-3`

# Independent review: `attributed-impact.patch` SHA `26e4ca08…f846169`

All line references are to `work/agents/release-resume-attributed-impact/source/` (verified byte-identical to `base/` + patch, see Integrity below). Read-only throughout: no edits, no agents spawned, no Git mutations; my `/tmp` scratch copy was deleted. The prior `work/agents/resume-impact-review4-mistral/output.log` reviewed a different SHA (`a26e0ba2…`), so I re-derived everything against `26e4ca08…` and used that log only as the prior-findings baseline.

## Integrity

- `sha256sum` of the patch = `26e4ca08988457c8a070982ebff2edba35b76152f7e8f7f009be19ce3f846169` — matches the requested digest.
- `git apply --check` clean against `work/agents/.../base`; applied tree is byte-identical to `source/` (`diff -rq`: 0 "differ" lines; only engine-generated `.godot`/`.import`/`.uid` extras exist in `source/`). Patch touches exactly 10 files: 2 new evidence docs, `src/race/race_impact_feed.gd` and `tools/impact_feed_lab/validate_impact_feed_lab.gd` modified, `src/race/race_ordered_impact_adapter.gd` + 5 lab files new. No physics files touched — consistent with REPORT.md.
- **Finding P1 (minor, provenance):** `REPORT.md:9`, `SHA256SUMS:1`, `candidate-source.sha256` still record patch SHA `bebcad70…`, not `26e4ca08…`. `review5-workaround.log:1007` shows the patch was regenerated to `26e4ca08…` after a timing-doc edit, and the final runner was re-executed against a fresh base+patch archive (`evidence/review5-final-runner-output.log` shows `cases:15, checks:219, failed:0` plus failure-control `rc=1`), so the evidence covers the reviewed SHA — but the recorded hashes are stale and should be regenerated.

## 1. Null-entry handling across nested arrays — prior finding 1 resolved

Prior log flagged null array entries crashing the pre-fingerprint path at (old numbering) `race_impact_feed.gd:89,245,313` and `race_ordered_impact_adapter.gd:60,73,132-133`. In this SHA:

- `RaceOrderedImpactAdapter.structure_error` (`src/race/race_ordered_impact_adapter.gd:192-242`) checks, via indexed loops + `is_instance_valid`: car entries (`:195-198`), per-car `wall_witnesses` (`:199` → `_wall_entries_error:244-248`), `initial_plan.segments` (`:202`), `travel_plans`/`correction_plans` entries and their segments (`:205-212` → `_plan_entries_error:250-256`), `ordered_segments` (`:213-215`), `commit_result.wall_contacts` (`:216` → `_commit_entries_error:258-264`), top-level `wall_witnesses` (`:219-221`), `pair_witnesses` (`:222-224`), `response_witnesses` operations and their `samples` (`:225-231`), resolver `outcomes` and `contacts` (`:232-238`), `failures` (`:239-241`).
- It runs **before any candidate construction**: `accept` calls it at `race_impact_feed.gd:64-66` (binds a refusal, doesn't return null); `adapt` at `adapter:22-24`. Every previously flagged dereference (`feed:91-93`, `feed:248`, `feed:315-317`; `adapter:62-63`, `:76-78` with bounds check at `:72-75`, `:133-139` with size check at `:133`) is behind it. I found no remaining unguarded null-entry dereference on the `accept`/`adapt` paths. All witness arrays are typed (`race_motion_tick.gd:98,117-122`, `car_car_resolver.gd:286,447-448`), so null entries are the realistic malformed case and are covered.
- **Ordering fix confirmed:** same-tick retry classification precedes structural validation (`feed:60-63` before `:64-66`), so a malformed exact retry replays the bound refusal and a modified one conflicts instead of rebinding — matching `evidence/review5-order-before.log` (exactly the 5 "conflicting retry conflicts" failures) → `review5-order-after.log` (55 checks, 0 failed).
- Tests: `_null_array_entries` + `_null_entry_context` (`tools/attributed_impact_lab/validate_attributed_impact_lab.gd:513-586`) cover null pair witness, null car wall witness, null response operation, null response sample, null resolver outcome — each asserting refuse-without-publication, ledger digest unchanged, `_next_contact`/`_active`/`_ordered_active` preserved, refusal bound (`_last_tick`, `last_refusal()`), exact retry repeats refusal, conflicting retry returns exactly `"conflicting same-tick retry"`.
- Theoretical residual (not a defect): `structure_error` doesn't inspect `resolver_result.response_trace.operations`, but the only consumers are the fingerprint (`_trace_values`, null-safe, `feed:662-668`) and `adapt`, which refuses any non-null trace (`adapter:29-30`). No crash path.

## 2. Fingerprint indexed traversal — verified

`_fingerprint` (`race_impact_feed.gd:519-531`) uses `range(size())` indexing for `cars` and `pair_witnesses`, and every value helper is indexed and per-entry null-safe: `_car_values:534-557` (`["null_car"]`), `_plan_values:559-570`, `_segment_values:572-580`, `_outcome_values:582-594`, `_commit_values:595-607`, `_resolver_values:609-631` (null outcome/contact markers), `_pair_values:633-651` (null pair / null pair.contact), `_response_values:655-659`, `_trace_values:662-668`, `_operation_values:670-688` (null operation/sample markers), `_wall_values:692-703`, `_failure_values:705-716`. Top-level `wall_witnesses`, `response_witness_digest`, failures, resolver outcomes/contacts/trace are all included. Cosmetic note: null plan/outcome/commit/resolver/trace serialize as bare `null` while other nulls get marker arrays — deterministic under `var_to_bytes` either way.

## 3. Exact/conflicting retries — verified

`_retry` (`feed:451-461`): fingerprint mismatch → `_refuse(report, "conflicting same-tick retry")` (`:453`) without rebinding `_last_fingerprint`/`_last_refusals`; exact → replays `_last_refusals`/`_last_coalesced` and counts ledger events at the tick (`:455-460`). `_bind_refusal` (`:118-125`) only sets tick/fingerprint/refusals/reason — never ledger, identities, or sequence. Cosmetic: `_refuse` sets `_last_reason` on a conflicting retry even though the bound refusal stays the original, so `last_refusal()` can briefly report the conflict string; the returned report is correct and tests expect exactly that string (lab `:582`). Covered by `_same_tick_refusal_binding` (lab `:337`), `_non_ordered_refusal_binding` (`:424`), `_mixed_non_ordered_refusal` (`:455`), `_nullable_fingerprint` (`:484-511`), `_null_entry_context` (`:578-584`).

## 4. Fail-loud tests — verified

- Harness: `check()` (`tools/impact_feed_lab/validate_impact_feed_lab.gd:49-55`) prints `IMPACT_FEED_FAIL` and increments `failures`; both runners print `pass: failures == 0` and `get_tree().quit(0 if failures == 0 else 1)` (parent `:45-47`, lab `:69-78`). `--fail-case` forces a deliberate failure (parent `:54-55`); `evidence/review5-final-runner-output.log` records `ATTRIBUTED_IMPACT_FAILURE_CONTROL rc=1`.
- The patch's only existing-test hunk (patch lines `2009-2033`, `validate_impact_feed_lab.gd` `simultaneous_walls`) now expects fail-closed (`published.is_empty() and refused.size() == 1`) plus atomicity (`event_count() == 0 and _next_contact == 0`), matching the guards at `feed:99-100` and `feed:395-396`. Intentional and documented in the evidence doc.

## Carried-over residual (unchanged from prior log, theoretical)

Real-publish loops (`feed:426-443` non-ordered, `:210-227` ordered) don't roll back earlier real publishes if a later real `ledger.publish` fails after a successful probe preflight. Not reachable single-threaded: the probe is an exact replica rebuilt from `ledger.all_events()` (`feed:427-428`), and `Ledger.publish` refusal paths all return before mutating retained state (`src/simulation/impact_event.gd:657-717`).

## Limits

Static review only — I did not execute the Godot binary or any test, so the claimed counts (15 cases/219 checks/0 failed, 55/0 order-after, benchmarks) were not reproduced by me; however the checked-in evidence logs are internally consistent with the code paths I traced. The evidence doc's rationale sentence "typed-array iteration skips stored null object entries" (`docs/evidence/attributed-impact-adapter-20261204.md`) is not relied upon by the code (indexed traversal + `is_instance_valid`), so it's at worst an inaccurate comment; engine iteration semantics not verified statically.

**Verdict:** no important findings. Prior log's null-array-entry finding is verifiably fixed (structure guard + retry-before-structure ordering + 5-context tests); fingerprint traversal, exact/conflicting retry semantics, and fail-loud harness all check out against `26e4ca08…`. Only actionable item is P1: refresh the stale `bebcad70…` hash records in `REPORT.md`/`SHA256SUMS`/`candidate-source.sha256` to `26e4ca08…`.
