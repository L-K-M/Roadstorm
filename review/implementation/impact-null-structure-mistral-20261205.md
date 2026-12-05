# Impact feed structural refusal review

Reviewer route: Mistral Large 4 via Vibe (`mistral-large-4-0-3`).

Review complete. Both files verified against the requested SHAs, reviewed statically against the 910beb5 baseline, and exercised at runtime on scratch copies with the pinned engine (4.7.2.stable.official.ed1daf0bf) — no repo modifications, no network.

## Scope and identity

- Candidate `src/race/race_impact_feed.gd` = `73dcdac0...` and `tools/impact_feed_lab/validate_impact_feed_lab.gd` = `16f59a05...` — both match. Baseline = HEAD (910beb5) tracked versions (`26b13f98...`, `302ee236...`). The candidate tree differs from the main worktree only in these two files.

## What the candidate changes

1. `race_impact_feed.gd:118-132` — `_bind_refusal` now branches on `report != null`. The `report != null` branch (lines 122-125) is semantically identical to baseline lines 121-124. The new `else` branch (126-131) captures `refusal := _last_reason` (line 119), binds `_last_tick`/`_last_fingerprint` (120-121), sets `_last_refusals = [refusal]`, `_last_reason = refusal`, `_last_coalesced = 0`, and returns null.
2. Validator: adds case `null_structure_refusal` (CASES line 7, dispatch line 44, body lines 587-620) and a multiple-refusal control in `_simultaneous_walls` (lines 504-513).

## Findings

| # | Requirement | Location | Evidence | Verdict |
|---|---|---|---|---|
| 1 | Allocation-free null refusal | `race_impact_feed.gd:49-66, 118-132` | The only null-report `_bind_refusal` call site is line 66 (structure-error path, always preceded by `_refuse` which sets `_last_reason`); all other 13 call sites (100, 104, 112, 115, 199, 202, 216, 224, 229, 403, 415, 432, 440, 445) are unreachable with null report because `accept` allocates at lines 85-86 first. Null branch allocates no `Report`, returns null, binds refusal state. Runtime: baseline + new case reproduces `SCRIPT ERROR: Invalid access to property or key 'refused' on a base object of type 'Nil' at RaceImpactFeed._bind_refusal (race_impact_feed.gd:121)` with 5 failed checks; candidate returns null cleanly, `null_structure_initial_report_allocated:false` | Pass |
| 2 | Deterministic first refusal when multiple | `race_impact_feed.gd:125` (report path), `:130` (null path) | `report.refused[0]` in the non-null branch; null branch carries the single reason from line 66. Runtime: new `_simultaneous_walls` control (validator 504-513) — two malformed walls give `refused.size()==2` and `last_refusal()==refused[0]`; case failed:0 | Pass |
| 3 | Same-tick replay/conflicts | `race_impact_feed.gd:60-63, 458-469` | Same-tick replays go to `_retry` before structure checks; conflict path (`_refuse` at 460) does not overwrite `_last_fingerprint`/`_last_refusals`; replay (463-468) replays bound refusals and allocates a report only when `_last_refusals` non-empty (61-62). Runtime: `null_structure_refusal` case passes all 15 checks (replay, conflict, restored, later-clean-tick, backwards) | Pass |
| 4 | Order and atomic ledger | `race_impact_feed.gd:56-59, 399-456, 185-240` | Monotonic tick enforcement at 56-59; commit paths validate keys/capacity (414-432), probe-publish into a scratch ledger seeded from `ledger.all_events()` (433-440) before any real `ledger.publish` (441-446); `_active`/`_next_contact` only assigned after success (447-455). `Ledger.publish` validates before mutating (`src/simulation/impact_event.gd:657-716`). Runtime: `simultaneous_walls` mixed-refusal checks (`ledger.event_count()==0`, `_next_contact==0`), `refused_and_rolled_back`, `wall_retry_reset` ledger-digest checks all pass | Pass |

Runtime before/after on the pinned engine, scratch copies only: baseline feed + candidate validator `--case=null_structure_refusal` → rc=1, script error at `_bind_refusal` (baseline:121), 5/15 checks fail; candidate full validator → `IMPACT_FEED_SUMMARY {"cases":11,"checks":132,"failed":0,"pass":true}`, rc=0, zero script errors. Both candidate files also parse clean under `--check-only` after project import.

## Compatibility

- Signature `accept(result, allocate_report := true)` unchanged; the default-mode path is byte-for-byte semantically identical to baseline, so `tools/attributed_impact_lab/*` callers are unaffected.
- Production caller `src/race/race_jolt_backend.gd:463` (`accept(last_result, false)`) now gets a clean null + bound refusal state instead of a script error with stale `_last_refusals`; consumer `src/presentation/race_world.gd:1522-1524` already handles null report.

## Non-blocking observations

- `race_impact_feed.gd:441-445` (and 225-229): if the real ledger ever refused mid-publish, the ledger would be partially mutated before `_bind_refusal`. Unreachable in practice — the probe (433-440) runs the identical deterministic sequence on an identical seed — and unchanged from baseline; defense-in-depth only.
- `accept` clear fast-path (67-75) scans per-car `wall_witnesses` only, but `result.wall_witnesses` is the union of per-car witnesses (`race_motion_tick.gd:302`) and null top-level entries are caught earlier by `structure_error` (`race_ordered_impact_adapter.gd:219-221`). No practical hole.
- New test reads private members (`_last_tick`, `_last_refusals`, `_next_contact`, `_last_fingerprint`, validator 596-615), consistent with existing lab style (`_next_contact` in `simultaneous_walls`).

## Verdict

Approve. The candidate is a minimal, correct fix: it eliminates the null-report script error at `_bind_refusal` while preserving allocation-free null refusal, first-reason determinism, same-tick replay/conflict semantics, tick ordering, and ledger atomicity — all confirmed both by code trace and by executing the lab on scratch copies with the pinned engine (candidate: 132/132 checks pass across 11 cases; baseline error independently reproduced at baseline `race_impact_feed.gd:121`). No missed correctness or compatibility issue found.
