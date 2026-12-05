Reviewer route: Mistral Large 4 via Vibe (`mistral-large-4-0-3`).

> Coordinator note: the recovered branch never reads `frame`; this conclusion does not depend on the report's description of the default dictionary value.

# Static review: `work/agents/resume-lazy-frame/lazy-frame.patch` (SHA-256 `480b15a1…ffa65`, verified)

## What the patch does

Two-line change in `src/race/race_jolt_backend.gd` publication loop: `var frame := _frame_at_station(next_station)` → `var frame: Dictionary`, plus `frame = _frame_at_station(next_station)` added at the top of the `else` (fallback) branch. The `elif` (successful projection) branch already re-assigned `frame` after updating `next_station` in the baseline (baseline line 405), so the patch removes only the dead initial lookup.

## Branch-by-branch analysis

| Branch | `frame` state after patch | Verdict |
|---|---|---|
| Recovered (`recovered.has(id)`) | stays `null`; `result = null`, so the `if result != null` block that reads `frame["right"]/["forward"]` (line 426) is skipped; the recovery `else` sets velocity `Vector2.ZERO` and never touches `frame` | No uninitialized read possible: the if/elif/else is exhaustive, so `result != null` implies elif or else ran, both of which assign `frame` |
| Successful | assigned at the newly projected `next_station`, identical to the baseline's existing re-assignment | unchanged |
| Fallback | `next_station` is untouched in this branch, so `_frame_at_station(next_station)` equals the baseline's initial value exactly | equivalent |

- **Effects/side effects:** `_frame_at_station` and `race_simulation.gd:691 _route_pose_at` are pure (binary-search over committed progress samples, fresh Dictionary per call, no mutation). Eliminating the dead calls is provably behavior-neutral; the identical behavior digest (`ba1a11f0…96ec8`) in both accepted logs corroborates.
- **Exception behavior:** a null-`frame` read would raise a GDScript runtime error mid-tick; the accepted `candidate-2.log` contains no `ERROR:`/`SCRIPT ERROR:` markers and exercised 141 recovered records, so the null path never dereferences `frame`. No new failure mode vs baseline.
- **Arithmetic of claims:** baseline lookups 23,542 = 12,008 initial + 11,534 elif recomputes; candidate 11,867 = 11,534 + 333; removed 11,675 = 11,534 successful + 141 recovered. All consistent with the logs and the counters' placement in the retained instrumented trees.

## Source binding and evidence integrity (all verified read-only)

- `source/` equals `git archive 889900c` except exactly the two patch lines; `git apply --check` + apply of the patch onto pristine `889900c:src/race/race_jolt_backend.gd` yields SHA-256 `32fc41ac…c9587`, identical to `source/.../race_jolt_backend.gd` and to `evidence/source-hashes.txt`. Baseline file hash `ef8f0909…bd1ed` matches the `889900c` blob. `evidence/patch-check/` holds the pristine file. Engine binary hash `c7cccbf8…18ccf` and version `4.7.2.stable.official.ed1daf0bf` match the REPORT.
- `evidence/source-baseline` vs `evidence/source-candidate` differ only in the production change plus counters; the lab instrumentation in `tools/race_backend_runtime_lab/runtime_lab.gd` is byte-identical in both. Rejected runs (parse-error runs 1; `baseline-2` with `fallback:0`) are retained and honestly disclosed; accepted runs are `baseline-3`/`candidate-2`, both 54/54, no error markers, `eight_car_tick_budget_pass:false`, `performance_claim:false` in both.
- **Timing claims are sound:** no speedup claimed, p99 (8.16 vs 6.381 ms) explicitly excluded from comparison in `compare_ab.py` and disclaimed as contended; the 4 ms gate is reported as still unmet.

## Findings

1. **(Minor, evidence provenance)** The retained `evidence/instrument_ab.py` cannot regenerate the accepted `baseline-3` instrumentation: its else-branch replacement pattern (`…no crossing or forward gain is made.\n\t\t\tframe = _frame_at_station(next_station)`) matches 0 times in the pristine baseline (verified by simulation), so rerunning it reproduces the rejected `baseline-2` (`fallback:0`), not `baseline-3` (`fallback:333`, counter manually placed at the real `else` in `evidence/source-baseline` line 419). The accepted instrumented trees themselves are retained and diff-verified correct, so this does not undermine the result — but the script as retained is not the generator of the accepted baseline evidence.
2. **(Minor, test strength)** `compare_ab.py` iterates `base.keys() - {p99, publish_branches}`, so a metric key present only in the candidate log would go uncompared (both logs come from byte-identical lab code, so low risk); branch counts are hardcoded pins from this single scenario; the behavior digest is final per-car state plus the retained 600-record telemetry, not a per-tick trace — all disclosed in REPORT.md.
3. **(Informational)** The prior report's "concrete next change" (`resume-physics-phase-profile/REPORT.md:287`) matches the implemented change exactly; its call counts (23,526/11,667) differ slightly from this run's (23,542/11,675) — different measurement run, not an inconsistency in this patch's claims. `.uid` files in the evidence copies were regenerated by Godot import; generated artifacts only.

## Verdict

**No important defects.** The patch is correct and behavior-preserving: no uninitialized-`frame` read exists on any branch (structurally impossible on recovered, assigned before use elsewhere), no side effects are lost (`_frame_at_station` is pure), exception behavior is unchanged, source binding is exact end-to-end (patch → pristine 889900c → candidate hash), the A/B acceptance script is sound for a single-scenario comparison, and all timing claims are properly disclaimed with the 4 ms gate reported as still failing. The only notable weakness is the minor provenance gap in finding 1 (retained instrumentation script doesn't reproduce the accepted baseline counters), which does not affect the validity of the retained logs or the conclusion that the lazy-frame change eliminates 11,675 dead lookups with identical behavior.
