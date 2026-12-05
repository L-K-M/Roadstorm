# Jolt decision diagnostic scoped recheck

Reviewer route: GLM 5.3 Flash via Vibe (`zai-glm-5-3-flash`).

Recheck complete. Scratch snapshot and logs removed; no source edits, no network.

## Snapshot identity

- HEAD `910beb5` "Verify selected learning wheel archives"; worktree matches except unrelated files outside this scope (music_lab, evidence docs, provenance).
- Bridge SHA `7af1af67...` = `src/learning/race_training_bridge.gd` (verified by `shasum -a 256`, and independently reprinted in the contact probe run's `source_sha256`).
- Feed SHA `d4b982f8...` = `src/race/race_impact_feed.gd` (same two ways).

## Finding 1: diagnostic null-report handling — PASS

`src/learning/race_training_bridge.gd:466-489`. The diagnostic only reaches the null-report branch after `last_report_tick() == motion_tick` and a matching committed result, so stale feeds cannot reach it. Then:

- null report + empty `last_refusal()` → `attribution: "no_contact"` (the production feed allocates no report on clean ticks, since `race_jolt_backend.gd:463` calls `accept(last_result, false)`).
- null report + nonempty `last_refusal()` → `attribution: "refused"` with `reason` and `refused: [refusal]`; `refused` attribution increments `refusal_tick_count` in `_finish_decision_impact()` (line 586), and `complete` requires `refused == 0`, so the decision is incomplete.

Both directions are regression-covered: `_production_refused_retry()` in `tools/jolt_bridge_contact_probe/validate_decision_probe.gd` asserts the null refused tick (`refused` attribution, single-string `refused` array, tick binding, `complete == false`), and the real no-wall control asserts clean ticks are explicit `no_contact`. No findings.

## Finding 2: `Feed._bind_refusal` null-report contract — PASS

`src/race/race_impact_feed.gd:149-165`. Verified statically against all call sites:

- **Report null, no engine error.** The null branch never dereferences `report`; it binds from the `_last_reason` captured at entry. The only paths reaching `_bind_refusal` with a null report are `accept()` early refusals where `_refuse` just set a nonempty reason, so the null branch always captures exactly one reason and appends it to `_last_refusals`. `accept()` allocates a report (`accept: line 96`) before any multi-reason path (ordered pairs, wall candidates), so a null report can never carry multiple reasons into `_bind_refusal`.
- **First of multiple reasons.** With a non-null report, `_last_reason = report.refused[0]`; covered by `validate_impact_feed_lab.gd:596` ("last refusal remains the first reported reason" after two malformed walls) and `_wall_values`/`_fingerprint` handle null entries safely.
- **Same-tick replay and conflict.** `_retry` replays `_last_refusals.duplicate()` in order on a fingerprint match (lab lines 599, 611), and on conflict refuses with "conflicting same-tick retry" without overwriting the bound refusal list or fingerprint (lab lines 606-608). The null-report conflict is covered by `_production_refused_retry()` (null returned, `last_refusal` set, `last_report_tick` still 0). The null-report clean replay path (`_retry` returns null with `_last_refusals` cleared only via clean ticks) is consistent: a later clean tick clears `_last_reason`/`_last_refusals` (lab lines 615-617), so no stale refusal leaks into the diagnostic.
- **Ordering.** Refusal order is preserved by `duplicate()` on replay and by car iteration order in `_wall_candidates`; ledger and contact sequence untouched on refusal (lab atomicity checks, lines 597, 607, 612).

## Finding 3: named regression tests — PASS (executed)

- `tools/jolt_bridge_contact_probe/validate_decision_probe.gd` (SHA `2cd31557...`): ran via `run_validation.sh` on pinned Godot `4.7.2.stable.official.ed1daf0bf`. Wall control PASS, no-wall negative control PASS (the 2 listed failures are the deliberate negative-control expectations), decision probe `DECISION_IMPACT_SUMMARY 255 checks, 0 failed`. The real `Feed.accept(...,false)` regression lives in the wall-mode real control: the boundary tick returns a non-null sustained-coalesced report (published empty, `coalesced > 0`) and the earlier wall event at tick 144 is attributed to its own motion tick, not the boundary result.
- `tools/impact_feed_lab/validate_impact_feed_lab.gd` (SHA `16f59a05...`): ran from an isolated scratch snapshot against the same pinned binary. All 11 cases, 132 checks, 0 failed, including `simultaneous_walls` (two real walls publish with distinct contact IDs; mixed valid+malformed walls fail closed atomically; two malformed walls yield two ordered refusals) and `null_structure_refusal` (production `accept(...,false)` structural refusal, replay, conflict, restore, later-tick clearing, backwards refusal). A deliberate failure control confirms the harness detects real failures. Countdown/terminal capture integration (`_countdown_crossing`, `_ordinary_countdown_running_records`, `_finished_transition_keeps_impact`, `_controlled_cases`, `_default_compatibility`) all passed inside the 255-check decision run.

## Verdict

**APPROVED for the scoped recheck.** Both focus changes behave as specified, both named validation suites pass on the frozen snapshot with the pinned engine, and the production `accept(..., false)` path is exercised end-to-end with no engine errors, correct first-reason preservation, ordered same-tick replay/conflict handling, and correct refused/incomplete vs no_contact diagnostics. Scope limits: this covers the impact-feed/decision-diagnostic surface only. I did not run the full `tools/ci/ci.sh` suite or export smoke, and this verdict makes no claim of full gameplay, training, or release parity; the suites themselves report `full_m1_8_acceptance: false`, `full_m5_9_acceptance: false`, and `parity_claim: false`.
