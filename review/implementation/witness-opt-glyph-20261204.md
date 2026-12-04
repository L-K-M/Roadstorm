Reviewer route: Command Code `stealth/glyph-cluster:free`.

# Independent review: ordered-response-witness capture optimization

- Reviewer: Glyph Cluster (model/origin not announced)
- Scope: `work/agents/release-resume-witness-opt-review-glyph` only (no shared edits, no git mutation, no HOME reassignment, no agents)
- Candidate patch: `../release-resume-contact-witness/ordered-response-witness-capture-optimization.patch`
- Patch SHA-256 (verified): `132e91a4698e2d99516a896d5d4eadc46310e7fbd23448eed55b8dc91445f3a1` (`shasum -a 256 ...`, 1092 lines)
- Report: `../release-resume-contact-witness/REPORT_CAPTURE_OPTIMIZATION.md`
- Base named by report: `186ac92aba82c85269b9857b8507a60661e203c8` (not re-executed against git here; patch header and code context match)
- Prior reports reviewed: `../release-resume-contact-witness/REPORT_REVIEW_FIXES.md`, `../release-resume-contact-witness-recheck-glm/REVIEW.md`, `../release-resume-contact-witness-recheck-glyph/REVIEW.md`

## Exact checks performed

- Verified patch hash/size: `shasum -a 256 work/agents/release-resume-contact-witness/ordered-response-witness-capture-optimization.patch` -> `132e91a...f3a1`, `wc -l` -> `1092`.
- Inspected patch content (`sed -n '1,320p'`, `320,640p`, `640,1092p`) covering all 8 files: `src/simulation/car_car_resolver.gd`, `src/race/race_motion_tick.gd`, and 6 `tools/contact_witness_lab/*` files.
- Inspected patched snapshot source: `snapshot/src/simulation/car_car_resolver.gd` (config, ResponseTrace/validation, Result.discard_response_trace/digest, resolve(), wall/island/world record paths, _record_pair, _refuse) and `snapshot/src/race/race_motion_tick.gd` (Result fields/refuse(), commit path, _refuse()).
- Confirmed config prefix present in snapshot: `grep -n "invalid config" .../car_car_resolver.gd` -> lines 756/759 show `"invalid config: null"` and `"invalid config: " + config_error`.
- Inspected focused lab controls: `snapshot/tools/contact_witness_lab/response_operation_probe.gd` (default_disabled asserts null trace + empty digest + baseline digest; trace_guards/refusal/rollback/detach assertions) and `snapshot/tools/contact_witness_lab/eight_car_benchmark.gd` (capture flag binding and evidence checks).
- Reviewed evidence logs (no Godot execution in this review): `evidence/response-operation-capture-optimization.log`, `evidence/resolver-capture-optimization.log`, `evidence/motion-tick-capture-optimization.log`, `evidence/heading-reuse-capture-optimization.log`, `evidence/negative-disabled.log`, `evidence/negative-detach.log`, `evidence/trace-parity-capture-default.log`, `evidence/trace-parity-capture-enabled.log`, `evidence/trace-parity-baseline.log`, `evidence/eight-car-benchmark-rotated-summary.json`.
- Recomputed benchmark sanity from summary JSON with Python (p50/mean/p99 values match report table).

## Findings

### 1. Important (report/evidence consistency): coordinator note reports a real earlier resolver failure, but final report/logs show it was fixed

`COORDINATOR_NOTES.md` records: latest `evidence/resolver-capture-optimization.log` had `checks_failed:9` / `pass:false` because `refusals_and_purity` lost the `"invalid config: "` prefix; it asked to restore it and recheck. The final snapshot/patch do restore the prefix (`car_car_resolver.gd:756-759`). The final resolver evidence log ends with `CAR_CAR_RESOLVER_LAB_RESULT ... "case":"refusals_and_purity","checks":62,"checks_failed":0,...,"pass":true}` and `CAR_CAR_RESOLVER_LAB_SUMMARY {"cases":16,"checks":56275,"checks_failed":0,...,"pass":true}` (`evidence/resolver-capture-optimization.log` lines around the final summary). This resolves the noted regression, but the report should have mentioned the transient failure/fix; as written it only states the final pass.

### 2. Minor (report accuracy): negative-control evidence file names in report do not match actual evidence files

`REPORT_CAPTURE_OPTIMIZATION.md` cites `evidence/benchmark-rotated-*.log`, `evidence/eight-car-benchmark-rotated-summary.json` (present) and describes two negative controls, but the named capture-optimization negative logs are not present under those names. Actual files are `evidence/negative-disabled.log` and `evidence/negative-detach.log` (plus older `negative-*.log`/import logs). The contents do support the claims:
- `negative-disabled.log`: exit 1, `failed:1`, only `disabled capture publishes no witness digest` (with `witness_digest:"unexpected-disabled-digest"`).
- `negative-detach.log`: exit 1, `failed:5`, exactly `successful tick detaches the uncommitted resolver trace` in multi_pair/mixed_chain/saturated_chain and replay (twice) = 5 failures, matching report.

Also parity evidence files are named `trace-parity-capture-default.log` / `trace-parity-capture-enabled.log` (not `*-optimization-*` as the report text might imply). Hashes are identical to baseline: all three SHA-256 `e145a986...9a9a`.

### 3. Minor (defense-only status): `REFUSED_RESPONSE_WITNESS` remains unused

`RaceMotionTick.Status` adds `REFUSED_RESPONSE_WITNESS` (`race_motion_tick.gd:31`), but no code path sets it. Resolver validation failure returns a refused resolver result (`"response witness validation failed: ..."`) and the tick maps resolver-not-ok to `REFUSED_RESOLVER`. This is consistent with the report's statement that the value is "compatibility enum value but is now explicitly defense-only/unreachable in the current internal pipeline." Still a small API/diagnostic ambiguity if future callers expect that status.

## Requested focus checks

### Capture-disabled null and empty semantics

- **Resolver:** `config.capture_response_witnesses` defaults false (`CarCarResolver.Config`). `resolve()` allocates `ResponseTrace` only when capture is enabled (`car_car_resolver.gd:760-761`), otherwise leaves `result.response_trace` null. Validation is only run when capture is enabled (`780-783`). `_refuse()` discards trace via `discard_response_trace()` which is null-safe (`466-468`, `2184-2186`).
- **Tick:** On success, commit/ownership transfer happens only when `resolver_config.capture_response_witnesses` is true (`race_motion_tick.gd:305-313`); otherwise it never touches response_witnesses/digest and they remain default empty array / empty string (`123-124`). `refuse()` clears witnesses/digest and discards resolver trace (`135-142`).
- **Evidence:** focused `default_disabled` case passes with `trace_allocated:false`, `witness_digest:""`, `response_witnesses.is_empty()`, and unchanged legacy digest `3c43e01e...` (`response-operation-capture-optimization.log`, 8 cases / 272 checks / 0 failed).
- **Benchmark binding:** `eight_car_benchmark.gd` checks capture mode outside timed region: capture mode requires non-empty witnesses and non-empty digest; default mode errors if resolver trace is allocated or digest non-empty (`66-76`). This directly guards the benchmark's capture-disabled/capture-enabled meaning.

Assessment: capture-disabled semantics are correctly null (resolver trace) / empty (published witnesses and digest) in code and exercised evidence.

### Post-commit ownership transfer, aliases/refusal/rollback, and validation

- **Ownership transfer:** on successful commit with capture enabled, tick moves `result.resolver_result.response_trace.operations` into a new committed `ResponseTrace`, sets `result.resolver_result.response_trace = null`, marks operations committed with tick index, then publishes operations and digest (`race_motion_tick.gd:305-313`). This avoids per-operation copies and detaches the resolver-owned trace.
- **Alias/refusal cleanup:** `ResponseTrace.discard(reason)` clears operations in place, marks incomplete, records reason (`car_car_resolver.gd:320-324`). `Result.refuse()` clears published witnesses/digest and discards attached resolver trace (`race_motion_tick.gd:135-142`); all internal tick refusals go through `_refuse()` -> `result.refuse()` (`562-564`). Resolver-side early refusals discard trace (`_refuse` at end of resolver). Existing alias-sensitive controls remain in passing focused lab (`refusal clears and invalidates aliased resolver trace`, rollback case).
- **Rollback:** commit-failure path still uses `_refuse()` after `_rollback()`, so published evidence is cleared and resolver trace discarded; focused `commit_rollback` case passes with `rolled_back:true`, no witnesses, and unchanged bodies/masks.
- **Validation:** resolver validates complete trace before returning success when capture enabled (`car_car_resolver.gd:780-783`). Tick removed duplicate validation but only after ownership transfer; no mutation occurs between resolver validation and transfer except moving the array reference / marking committed / assigning tick index. `ResponseTrace.validation_error()` still checks completeness, contiguity, stage/kind enums, metadata finiteness, committed/uncommitted tick rules, attributed identity/sample coherence, continuity against initial outcomes, and final-sample agreement (`328-406`). `digest()` includes committed/tick fields (`309-357`), so post-commit metadata is covered by published digest.
- **No-op omission:** pair/wall/world recorders skip only exact no-change samples (`pre == post` / both equal), preserving mutation order; island collapse records only if any member changed. Focused lab asserts "no-op velocity operations are omitted" and passing evidence shows reduced counts (multi_pair 6 ops, mixed_chain 34, saturated_chain 40, replay 3).

Assessment: ownership transfer and refusal/rollback semantics are coherent. The main residual risk is that the rollback control still does not inject failure after a partial native commit-loop body move (report states this).

### Legacy error diagnostics, negative-control evidence, benchmark source binding

- **Legacy diagnostics:** config validation errors retain the original `"invalid config: "` prefix (fixed in snapshot/patch). Resolver lab `refusals_and_purity` passes in final evidence (62 checks, 0 failed). I did not rerun Godot; this is based on code + provided final log.
- **Negative controls:** the two claimed controls are evidenced by `negative-disabled.log` and `negative-detach.log` with expected failure signatures/counts. The report's file names are inconsistent with the directory contents (minor).
- **Benchmark source binding:** benchmark uses `-- --capture=1` (`OS.get_cmdline_user_args()`), sets config capture flag, and actively asserts capture produced committed evidence / default produced none. Summary JSON shows rotated 5-round order, fresh process per variant/round, 20 warmup + 1000 timed ticks, 5000 samples/variant/scenario. Reported numbers match `eight-car-benchmark-rotated-summary.json` exactly.

## Residual risks / limits (non-blocking)

- Enabled capture remains materially slower (report: wall mean -8.5% vs predecessor but +22.9% vs pristine; cross mean -5.7% vs predecessor but +4.6% vs pristine; p99 mixed). Opt-in only; no global/frame-budget claim justified.
- Digest is still eager allocation for exact byte stability; no streaming hash.
- `REFUSED_RESPONSE_WITNESS` is unused/unreachable.
- Evidence naming in report is slightly stale/inconsistent with actual files.
- No runtime execution performed by this review; conclusions rely on code inspection and provided logs.
- Scope remains lab-only (two 8-car scenarios, no full race/four-view/cross-platform/perceptual/release evidence).

## Verdict

**Pass with minor report/evidence nits.** The inspected patch and provided evidence support the key claims: capture-disabled resolver trace is null and published digest/witnesses are empty; ownership transfer publishes committed evidence only after successful commit and detaches the working trace; refusal/rollback clear published evidence and invalidate/discard trace aliases; legacy config diagnostics are restored in final code/logs; negative controls are load-bearing (1 and 5 expected failures) though misnamed in the report; and the benchmark is bound to actual capture mode and shows the reported rotated results.
