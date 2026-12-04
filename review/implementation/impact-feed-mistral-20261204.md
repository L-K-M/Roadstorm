Reviewer route: Mistral Large 4 via Vibe (`mistral-large-4-0-3`).

# Perf-review: updated impact-feed patch 95b2ccc3 vs base 186ac92

Scope: independent recheck of `work/agents/release-resume-impact-feed/impact-feed.patch`
SHA-256 `95b2ccc35e5e9c3856d6427528f83f0b52893c077542922f89896a1f21b01e57` (verified
with `sha256sum`) against base `186ac92` (= `186ac92aba82c85269b9857b8507a60661e203c8`),
cross-checked against the prior `../recheck/RECHECK.md` (which covered the older patch
`2d8cdf20...`). All reproduction ran in fresh plain `git archive` extracts under
`work/agents/release-resume-impact-review-mistral/perf-review/` (git-ignored). No shared
files were edited (`git status` tracked files clean), no shared Git mutations (one scratch
`git init` inside perf-review only), no agents spawned, no worktrees created, and no other
model reports were read. Engine `godot 4.7.2.stable.official.ed1daf0bf` (pin check passes).

## Exact commands (R = repo root, PR = R/work/agents/release-resume-impact-review-mistral/perf-review, FEED = R/work/agents/release-resume-impact-feed)

```sh
sha256sum $FEED/impact-feed.patch                      # 95b2ccc3... (matches)
sha256sum -c $FEED/evidence/SHA256SUMS                 # from R: all 9 entries OK

# Fresh archives + apply
mkdir -p $PR/base-186ac92 $PR/applied
git -C $R archive 186ac92 | tar -x -C $PR/base-186ac92
git -C $R archive 186ac92 | tar -x -C $PR/applied
(cd $PR/base-186ac92 && git apply --check $FEED/impact-feed.patch); echo rc=$?   # 0
(cd $PR/applied && git apply $FEED/impact-feed.patch); echo rc=$?                # 0
diff -r -q $PR/applied $FEED/snapshot                                            # identical
(cd $PR/applied && find . -type f | sort | xargs sha256sum) > a.txt
(cd $FEED/snapshot && find . -type f | sort | xargs sha256sum) > b.txt; diff a.txt b.txt  # identical
# also textually applies to 59f405f (rc=0); declared base is 186ac92 and snapshot matches it

# Backend diff via scratch repo inside perf-review (delta vs prior recheck's applied tree)
cd $PR/base-186ac92 && git init -q . && git add -A && \
  git -c user.email=pr@local -c user.name=pr commit -qm base && \
  git apply $FEED/impact-feed.patch && git diff --stat   # backend +19/-0 only
git diff | grep -cE 'Motor|propose'                     # 2 = unchanged context lines only
diff -r -q -x .git $R/work/agents/release-resume-impact-review-mistral/recheck/base-186ac92 $PR/applied
# -> only race_impact_feed.gd, race_jolt_backend.gd, validate_impact_feed_lab.gd differ (the optimization)

# Candidate runner in the fresh applied copy
cd $PR/applied && ROADSTORM_PROJECT="$PWD" ROADSTORM_STAGE_DIR="$PWD" \
  sh tools/impact_feed_lab/run_impact_feed_lab.sh > $PR/runner.log 2>&1; echo rc=$?   # 0

# Own adversarial harness written into $PR/applied/tools/perf_review_adversarial/
for c in fp_wall_sweep fp_pair_sweep prod_mode rollback null_pair null_witness result_struct capacity_partial_epoch simul_same_wall mixed_overlap; do
  HOME=$PWD/.home TMPDIR=$PWD/.tmp XDG_CACHE_HOME=$PWD/.xdg timeout -k 5 120 godot --headless --fixed-fps 60 \
    --path $PWD --script res://tools/perf_review_adversarial/perf_review_adversarial_entry.gd -- --case=$c \
    > $PR/adv/$c.log 2>&1; echo "$c rc=$?"
done

# Independent 1500-tick benchmark reproduction (lab script copied into both fresh archives)
cp $FEED/benchmark/runtime_benchmark_lab.gd $PR/applied/tools/race_backend_runtime_lab/
cp $FEED/benchmark/runtime_benchmark_lab.gd $PR/base-186ac92/tools/race_backend_runtime_lab/
for v in applied base-186ac92; do
  (cd $PR/$v && HOME=$PWD/.home TMPDIR=$PWD/.tmp XDG_CACHE_HOME=$PWD/.xdg godot --headless --fixed-fps 60 --path $PWD --import)
  HOME=$PR/$v/.home TMPDIR=$PR/$v/.tmp XDG_CACHE_HOME=$PR/$v/.xdg timeout -k 5 400 godot --headless \
    --fixed-fps 60 --path $PR/$v --script res://tools/race_backend_runtime_lab/runtime_benchmark_lab.gd \
    -- --benchmark-output=$PR/bench-$v.json > $PR/bench-$v.log 2>&1; echo "$v rc=$?"
done

# Benchmark provenance checks
diff -r -q -x .git -x .godot -x .home -x .tmp -x .xdg -x '*.log' -x '*.import' -x '*.uid' \
  $FEED/benchmark/patched $PR/applied      # only +tools/race_backend_runtime_lab/runtime_benchmark_lab.gd
diff -r -q -x .git -x .godot -x .home -x .tmp -x .xdg -x '*.log' -x '*.import' -x '*.uid' \
  $FEED/benchmark/pristine $PR/base-186ac92 # same single extra file
diff -q $FEED/benchmark/runtime_benchmark_lab.gd $FEED/benchmark/patched/tools/race_backend_runtime_lab/runtime_benchmark_lab.gd  # identical harness in both variants

# Hygiene
git -C $R status --short | grep -v '^??'      # empty
sh -n $FEED/patch/tools/impact_feed_lab/run_impact_feed_lab.sh   # OK
```

## Results

### Patch identity / provenance: VERIFIED
- SHA-256 matches the requested `95b2ccc3...`; applies cleanly to a fresh
  `git archive 186ac92`; applied tree is byte-identical to `FEED/snapshot` (full
  per-file sha256 lists identical); all 9 `evidence/SHA256SUMS` entries verify from
  the repo root (6 patch files + patch + 2 benchmark files + summary.json).
- Backend diff is +19/-0, feed wiring only: import, two fields, shutdown nulling,
  `ImpactFeed.new` in `setup()`, post-commit `accept(last_result, false)` in `step()`,
  `reset_impact_feed()` from `_step_countdown()`. No `Motor`/`propose` changes — the
  186ac92 follower optimization is preserved.

### Delta vs the prior recheck's patch (2d8cdf20) — the "optimization"
Only 3 files differ: `race_impact_feed.gd`, `race_jolt_backend.gd`,
`validate_impact_feed_lab.gd`.
1. `accept(result, allocate_report := true)`; the backend calls `accept(last_result, false)`.
2. Clear-tick fast path: no witnesses anywhere -> skip candidate building and Report
   allocation, but still update `_active`/`_last_tick`/`_last_fingerprint`/refusals.
3. `_fingerprint`: `JSON.stringify(values)` -> `HashingContext` SHA-256 over
   `var_to_bytes(values)` (same field set, spot-verified by sweep below).
4. Null-safe `_refuse`/`_retry`; a production retry after a refused tick allocates a
   report to replay the stored refusals; otherwise retries return null.
5. Three new lab checks in `negative_controls` for the production path.

### Optimized fingerprint/retry: VERIFIED
- Candidate combined lab: 9 cases / 69 checks / 0 failed (was 66; +3 new prod-mode checks).
- My sweep on a committed wall result: 39 mutations (result status/ok/rolled_back/reason/
  counters/discrepancy/failures, resolver ok/iterations, every car field, initial-plan and
  segment fields, ordered segments, commit fields, every outcome field, every wall-witness
  field) — each refused the same-tick retry, ledger `state_digest()` and `published_count`
  unchanged (`ok`/`rolled_back`/`status` refuse earlier as "not committed", still
  fail-closed). Exact retry coalesces (coalesced=1); backwards tick and null refused.
  `adv/fp_wall_sweep.log`: 43 checks, 0 failed.
- Pair sweep: 16 mutations over contact fields, pair pre/post velocities, frames, car
  outcome — all "conflicting same-tick retry", digest unchanged; exact retry coalesces
  both perspectives (coalesced=2). `adv/fp_pair_sweep.log`: 19 checks, 0 failed.

### Production (allocate_report=false) path: VERIFIED
`adv/prod_mode.log` 13/13: clear tick returns null and publishes nothing; witness tick
publishes once (a report is allocated only because witnesses exist); exact same-tick retry
returns null with ledger unchanged; conflicting retry returns null with
`last_refusal() == "conflicting same-tick retry"`; retry after a refused witness tick
allocates a report replaying the stored refusals; mutated retry after refusal conflicts;
ledger never duplicates.

### Rollback: VERIFIED
`adv/rollback.log` 7/7: refused-probe tick and sabotage rolled-back tick both publish
nothing and are refused; both bodies restored; clean retry at the same tick publishes
exactly 2; witness-stripped same-tick retry conflicts without mutation; prod-mode refusal
returns null with reason set. Candidate `refused_and_rolled_back` passes in the combined run.

### Same-tick controls / attribution: VERIFIED
`adv/capacity_partial_epoch.log` 10/10, `adv/simul_same_wall.log` 3/3,
`adv/mixed_overlap.log` 4/4: capacity refusal is atomic (3 walls into capacity-2 ->
whole tick refused, ledger empty, no duplicate on retry); a partially-refused tick stores
its fingerprint (restored result replays the refusal, mutated result conflicts); two cars
on the same wall body publish 2 events with distinct contact ids; forged wall+pair overlap
on a pair participant refuses the pair and that car's wall while the disjoint third car's
wall still publishes; continuing wall contact coalesces across ticks and a missed
(clear) tick starts a new contact epoch (matches documented gap 4). Candidate cases
`simultaneous_walls`, `mixed_independent`, `multiple_pairs`, `fingerprint_controls`,
`wall_retry_reset`, `trace_isolation` all pass.

### Physics behavior / benchmark integrity: VERIFIED
- Runner on the fresh archive, exit 0: combined 9/69/0; motion-tick 11 cases/445/0;
  heading-reuse 38/410/0 (186ac92 regressions intact); race-enabled 14 checks/0 failed
  with `trace_sha256=9d88eded...`, `telemetry_sha256=37470c2d...`, 10 published / 0 refused
  before lifecycle; race-disabled 7/7 with identical trace and 0 published; lifecycle
  (real Jolt wall retained, restart clears ledger + `last_impact_report`, shutdown
  releases feed) passes; deliberate-failure control yields 14 expected failures,
  `"pass":false`, nonzero exit (runner-enforced). No ERROR/SCRIPT ERROR lines in any
  runner log. All of these match `FEED/evidence/*.log` byte-for-byte on the summary lines.
- Independent benchmark reproduction (fresh base vs fresh applied, identical
  `runtime_benchmark_lab.gd` in both): 1500 ticks, 8 cars each, both runs
  `trace_sha256=322ab1dd5aac5689e49200fec61f83ad80aa5413b31aec3fb2d6722158fea7ea`,
  `result_digest=1830fcd1...` — identical to `benchmark/results/summary.json`, which
  records `patch_sha256=95b2ccc3...`. 0 script errors, 54 checks pass in both.
- Benchmark methodology is sound: interleaved pristine/patched rounds, engine pin
  enforced, host load/process samples recorded per run, `benchmark/patched` ==
  base+patch+lab and `benchmark/pristine` == base+lab (verified by tree diff; the only
  extra file is the byte-identical harness), `pass` = trace identity only and the lab
  prints `performance_claim:false`. The 4.0 ms p99 gate fails on ALL runs including
  pristine (recorded: pristine p99 4.64-5.27 ms; mine: 4.90 vs 5.38) — host was loaded
  (loadavg ~5.4 with qemu/emulator running), so it is environmental, not
  patch-attributable; mean/p50 are within noise (recorded 3.77 vs 3.79 ms; mine 3.82
  vs 3.95 ms). Lineage: results-baseline recorded 2d8cdf20, results-optimized-pre-test-fix
  recorded 65b3476c, results/ records the current 95b2ccc3.

### Residual findings (all low, forge-only, fail-closed on publication)
- A2 reproduced (`adv/null_witness.log`): `car.wall_witnesses=[null]` -> two SCRIPT ERRORs
  (`phase` on Nil), report comes back clean (`is_clean()==true`) with nothing published —
  misreported as clean, never published.
- A1 changed vs prior recheck (`adv/null_pair.log`): null pair contact still emits SCRIPT
  ERRORs and publishes nothing, but the mutated same-tick retry now refuses with
  "conflicting same-tick retry" (fingerprint error leaves the stored fingerprint
  unequal to the errored null) instead of coalescing.
- A3 reproduced (`adv/result_struct.log`): the result-level `wall_witnesses` array
  structure is outside the retry fingerprint (append coalesces); shared witness object
  fields are fingerprinted and conflict. The feed never reads `result.wall_witnesses`.

## Limitations
- Single host, loaded during benchmark runs; the p99 gate fails environmentally on
  pristine too, so no perf claim is made either way (the patch makes none).
- Trace equality covers one 8-car/121-tick Riviera run plus one scripted 1500-tick
  benchmark per variant, not full-race or cross-platform determinism.
- Null-object forges (A1/A2) are not producible by RaceMotionTick; they only degrade
  refusal reporting, never publication.
- Cosmetic/4-player/perceptual acceptance (M1.8/M5.9 full) remains out of scope; the
  patch does not claim it.
- Prior documented gaps still hold: >1 pair witness per tick refuses; replanned/unmatched
  wall witnesses refuse; contact identity is not stable across missed witness ticks.

## Artifacts
- `$PR/base-186ac92/` (scratch git repo, base+patch for diff), `$PR/applied/`
  (186ac92+patch, runner logs, race JSONs, my `tools/perf_review_adversarial/`),
  `$PR/runner.log`, `$PR/adv/*.log`, `$PR/bench-{applied,base-186ac92}.{log,json}`,
  `$PR/applied-sha256.txt`, `$PR/snapshot-sha256.txt`.
