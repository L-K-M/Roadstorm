Reviewer route: Mistral Vibe `zai-glm-5-3-flash`.

# Independent review: capture-off allocation fix and enabled-path optimization

- Reviewer: independent review (GLM route). Scope: this directory only.
- No shared-source or Git changes, no worktrees, no agents spawned. `HOME` was
  never reassigned in any command; only `TMPDIR` and the four `XDG_*`
  directories were redirected inside this review directory.
- Patch under review:
  `../release-resume-contact-witness/ordered-response-witness-capture-optimization.patch`
- Patch SHA-256 (recomputed):
  `132e91a4698e2d99516a896d5d4eadc46310e7fbd23448eed55b8dc91445f3a1` (matches the
  report and the SHA the optimizer's log printed after regenerating the patch)
- Report under review: `../release-resume-contact-witness/REPORT_CAPTURE_OPTIMIZATION.md`
- Predecessor patch:
  `ordered-response-witness-review-fixes.patch`, SHA-256 (recomputed)
  `8b52a7670dec76602a95e0d8be37d81f62b4bf043553cc2cb44c730ef5472021` (matches)
- Base: `186ac92` (`Reduce repeated Jolt follower work`), extracted from the
  candidate's `source.tar`
- Engine: Godot `4.7.2.stable.official.ed1daf0bf`, Jolt Physics, headless,
  fixed 60 Hz
- Recheck inputs re-read:
  `../release-resume-contact-witness-recheck-glyph/REVIEW.md` and
  `../release-resume-contact-witness-recheck-glm/REVIEW.md`

## Verdict

**PASS with minor documentation findings.** Every checked claim in
`REPORT_CAPTURE_OPTIMIZATION.md` reproduced exactly under independent
execution on a fresh extraction of the exact final patch, including both
negative controls. Two prose statistics are off by 0.1 percentage point, and
the cited benchmark measurements were taken one edit before the final patch
source (a behaviorally unreachable line); both are precision findings, not
validity failures.

## What I ran (all inside this directory)

```sh
tar -xf ../release-resume-contact-witness/source.tar -C tree-final
patch --batch -p1 -d tree-final < ../release-resume-contact-witness/ordered-response-witness-capture-optimization.patch
# import, then in tree-final (env TMPDIR/XDG_* redirected, HOME untouched):
#   response_operation_probe_entry.gd            -> op-probe-final.log
#   trace_parity_probe_entry.gd                  -> parity-final-default.log
#   trace_parity_probe_entry.gd -- --capture=1   -> parity-final-enabled.log
#   race_motion_tick_lab_entry.gd                -> motion-tick-final.log
#   heading_reuse_lab_entry.gd                   -> heading-reuse-final.log
#   validate_car_car_resolver_lab.gd             -> resolver-final.log
# Two mutated trees (neg-disabled, neg-detach) built from the exact final patch.
# tree-pred = base + predecessor patch, tree-base = pristine base, for diffs.
```

## Results

| Claim | Report | My rerun | Match |
| --- | --- | --- | --- |
| Patch SHA-256 | `132e91a4...` | recomputed, identical | yes |
| Applies cleanly to plain `186ac92`; eight paths; two tracked files differ from base | yes | clean apply; `diff -rq tree-base tree-final` shows exactly `src/simulation/car_car_resolver.gd`, `src/race/race_motion_tick.gd` plus the six new `tools/contact_witness_lab/` files | yes |
| Focused lab 8 cases / 272 checks / 0 failed | yes | exit 0, `cases:8 checks:272 failed:0`, zero error lines (`op-probe-final.log`) | yes |
| Parity: pristine = default = enabled, payload SHA `978b016f...668b96` | yes | raw `TRACE_PARITY` lines byte-identical to the candidate's pristine-baseline log in both my default and `--capture=1` runs, same SHA | yes |
| Motion-tick lab 11/445/0 | yes | exit 0, same summary | yes |
| Heading-reuse lab 38/410/0 | yes | exit 0, same summary | yes |
| Resolver lab 16/56,275/0 | yes | exit 0, `checks_failed:0`, zero error lines | yes |
| Negative control: forced disabled digest exits 1 with exactly `disabled capture publishes no witness digest` | yes | exit 1, failed:1, errors:0, exactly that check (`neg-disabled.log`) | yes |
| Negative control: detach replaced by `pass` exits 1 with five failures | yes | exit 1, failed:5, errors:0, all five are `successful tick detaches the uncommitted resolver trace` in multi_pair, mixed_chain, saturated_chain and replay x2 (`neg-detach.log`) | yes |
| Benchmark table (4 variants x 2 scenarios, p50/mean/p99) | table | recomputed from all 20 raw `benchmark-rotated-*.log` files: every value matches to the reported precision; 5,000 samples per variant; nearest-rank percentiles reproduce exactly | yes |
| Legacy resolver digest identical across all variants per scenario | yes | recomputed: exactly one digest per scenario across all 20 logs (`668681c3...` wall_chain, `00e8bac5...` cross_pile) | yes |

## Detailed checks

### Disabled-null semantics

Verified in code and at runtime:

- `CarCarResolver.Result.response_trace` is typed `ResponseTrace = null`
  (`car_car_resolver.gd:464`); allocated only after config validation and only
  when `config.capture_response_witnesses` is true (`:760-761`).
- `discard_response_trace()` is null-guarded (`:466-468`).
- The island snapshot dictionary `before` is allocated only under capture
  (`:1470-1473`); the predecessor allocated it unconditionally per island.
- `RaceMotionTick` publishes `response_witnesses`/`response_witness_digest`
  only under capture (`race_motion_tick.gd:305-313`); disabled success leaves
  the `[]` / `""` defaults. The `default_disabled` lab case asserts the null
  resolver trace, empty published operations, empty digest, and the unchanged
  baseline legacy digest (`3c43e01e...`) — all pass in my rerun.
- The benchmark's default mode fails the process if the resolver allocates a
  trace or any digest is published; enabled mode fails if committed evidence
  or a digest is missing. Both checks sit outside the timed region.

### Refusal paths

Every tick refusal site routes through `_refuse` -> `Result.refuse()`
(`race_motion_tick.gd:557-559`), which clears published witnesses, resets the
digest, and discards the attached resolver trace only when non-null
(`:135-143`). Enumerated sites: five `REFUSED_INVALID_INPUT`, one
`REFUSED_STATIC_PLAN`, `REFUSED_RESOLVER`, `REFUSED_PROBE`, one
`REFUSED_FINAL_PLAN`, and three `FAILED_COMMIT` rollback sites. The resolver's
`_refuse` discards its trace before returning (`car_car_resolver.gd:2179-2185`),
so a resolver refusal followed by the tick's own discard is idempotent. The
zero-active-cars early commit path never runs the resolver; with capture on it
publishes `[]` / `""`, same as the predecessor. Lab coverage: late-probe
refusal, synthetic alias cleanup, metadata tamper, operation bound, and
post-resolve `FAILED_COMMIT` rollback controls all pass in my rerun.

`REFUSED_RESPONSE_WITNESS` is now never returned. A resolver-side witness
validation failure surfaces as `REFUSED_RESOLVER` with reason
`"response witness validation failed: ..."`. The report discloses the enum as
defense-only; no production or lab code matches on it, so nothing breaks.

### Transactional alias/ownership transfer after commit

The publish block (`race_motion_tick.gd:305-313`) moves the operations array
out of the resolver's working trace, nulls `resolver_result.response_trace`,
marks every operation committed with the tick index, publishes the array, and
computes the digest over the marked state. The operations are the resolver's
own objects; no other reference to them survives (`_record_pair`/`_add_sample`
create fresh objects; the resolver holds them only in the trace). The detached
trace is null from then on, so the existing refusal/rollback discard becomes a
null-safe no-op after successful commit, and before commit it still mutates
the working trace in place so aliases observe cleared, incomplete state (the
synthetic-alias lab control proves this). `ResponseOperation.copy()` remains
only as dead-but-tested infrastructure for direct resolver callers; it is no
longer on the tick path.

One deliberate reduction, correctly disclosed: the resolver validates the full
trace while operations are still uncommitted (`tick_index == -1`), and the
complementary committed-state invariants (`committed` implies
`tick_index >= 0`, and vice versa) are enforced only by the lab's
`validation_error` reconstructions, not re-checked in production after the
commit-marking mutation. The mutation is deterministic and internal, so I
judge this acceptable, but the published state itself is never production-
validated; `REFUSED_RESPONSE_WITNESS` cannot catch a future regression here.

### Single validation and digest integrity

The predecessor's tick-side `validation_error` pass (identical inputs, no
intervening mutation) is removed; only the resolver validates, once, after
`_emit` and before `ok = true`. Between that validation and publication only
the committed/tick marking runs. The witness digest covers committed flags and
tick indices and is computed after marking, so it authenticates exactly the
published state. Tamper checks (sample value, point, impulse, stage, kind) all
fail closed in my rerun; replay is bit-identical. The legacy `Result.digest()`
is untouched (comment change only) and matched across every variant and
scenario in the rotated benchmark logs.

### Unchanged physics and diagnostics

Diffed `tree-base` vs `tree-final` and `tree-pred` vs `tree-final`: all
velocity-mutation statements, iteration order, caps, clamps, and island
collapse logic are unchanged. The hot-path additions with capture off are
reads of `vx`/`vz` into Vector3 value types plus the early `return
absf(change)` in `_apply_wall_impulse`, which returns the same value the
original end-of-function return produced. `WorkContact.source_index` is set
once after contact sorting and feeds only evidence metadata. Diagnostics
(`probe_calls`, `probe_faults`, `prediction_commit_discrepancy_m`, wall/pair
witnesses) are unchanged. Runtime confirmation: byte-identical `TRACE_PARITY`
output in default and enabled modes versus the pristine baseline log, and
identical legacy digests across all benchmark variants.

### Benchmark-source binding and pre/post-edit distinction

Reconstructed the full edit timeline from `optimization.log` (the log records
every edit and command in order):

1. Snapshot edits (null trace, gated publish, ownership transfer) came first.
2. An edit accidentally dropped the `"invalid config: "` prefix on the
   resolver's config refusal. The first resolver-lab run in this session
   failed 9 checks because the lab driver requires
   `reason.begins_with("invalid config")` (driver line 1072).
3. The benchmark's dictionary-typing checks in `eight_car_benchmark.gd` (the
   `result.get(...)` null-safe reads) were fixed before the interleaved run at
   13:38 and the rotated run at 13:44; the earlier 13:11-13:15 benchmark
   generation predates that fix and is not cited by the report.
4. The cited rotated benchmark (20 processes, 13:44-13:46) ran on `snapshot/`
   **before** the prefix restoration (resolver rerun 13:47) and before the
   patch was regenerated.
5. The final negative controls and all final lab runs came after patch
   regeneration and used the exact final patch; the log prints the patch SHA
   `132e91a4...` at that point.

So the cited benchmark's "final default"/"final enabled" production source
differed from the final patch by exactly the one refusal-string line. The
benchmark never constructs an invalid config (all ticks must commit or the
process aborts; the digest-stability check confirms identical legacy digests
in every process), so the line is unreachable in that scenario and the
measurements are behaviorally unaffected. But the report's method wording
("final default, and final enabled") does not distinguish that the rotated
benchmark predates the last production edit; only the lab suites and negative
controls were rerun against the byte-exact final source. I also verified the
benchmark script copied into all benchmark trees equals the final patch's
script (byte-compared via the patch-verify step in the log and the identical
script content in the applied trees), so script binding is exact.

### p99

I did not infer p99 success, consistent with the report. Wall-chain enabled
p99 rises 8.1% (2549 -> 2756 us) in this sample; the report presents the
cross-pile p99 drop (-14.3%) and the wall-chain rise without claiming p99
improvement anywhere, and explicitly declines to claim the lower default
means as an improvement because pristine baseline mean/p99 carry large
outliers. With 5,000 samples per variant the nearest-rank p99 rests on the
50th-largest observation and is dominated by tail noise; no confidence
intervals are given anywhere. The honest reading is: enabled-capture mean and
p50 improvements (8.5%/9.8% wall chain, 5.7%/5.7% cross pile) are supported;
p99 is unresolved.

### Numeric precision findings (minor)

1. "Final enabled p50 remains 29.4% ... above pristine": 1927/1490 is +29.3%.
2. "... and 12.1% above pristine": 3721/3321 is +12.0%.

Both appear rounded from the earlier interleaved generation rather than the
cited rotated data; the table values themselves are exact.

## Remaining limitations (confirmed accurate)

The report's own limitations are accurate and I add none: capture stays
opt-in with no production caller; digest allocation is unchanged to preserve
exact bytes; the benchmark covers two local eight-car lab arrangements only;
the rollback control still induces failure before the native commit loop
moves an earlier body; wall collider/shape identity and imparted displacement
remain unavailable; M1.8/M5.9 and release acceptance are outside this patch.

## Production-readiness assessment

Acceptable as an opt-in diagnostic improvement on top of the predecessor.
Default-path cost is small and honestly reported (not claimed as an
improvement); enabled-capture cost is materially reduced but still 29%/12%
above pristine at p50 and remains opt-in. Evidence equivalence is demonstrated
by byte-identical parity, identical legacy digests, and bit-identical witness
replay digests. The two findings above are documentation precision, not code
defects.

## Artifacts in this directory

- `tree-base/`, `tree-pred/`, `tree-final/` — pristine, predecessor-patched,
  and final-patched extractions (`.godot` caches removed after runs)
- `neg-disabled/`, `neg-detach/` — mutated control trees from the exact final
  patch
- `op-probe-final.log`, `parity-final-default.log`,
  `parity-final-enabled.log`, `motion-tick-final.log`,
  `heading-reuse-final.log`, `resolver-final.log` — my reruns
- `neg-disabled.log`, `neg-detach.log`, `import-*.log` — my control runs
