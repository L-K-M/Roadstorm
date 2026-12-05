# Jolt decision diagnostic review

Reviewer route: `opencode/nemotron-3.5-super-vl-free`.

Read-only review complete. Both reviewed GDScript SHAs match the task exactly (c6b5cce…, 9bbbb5c1…). No edits, no network. Findings below; no claim of full training parity.

## Findings

### F1 (High) — Diagnostic published/refused/coalesced capture is unreachable with the production Jolt backend
- `src/learning/race_training_bridge.gd:472` binds `report := backend.last_impact_report`, then branches on `report.refused` (:478), `report.coalesced` (:479), `report.published` (:482); a null report yields `"no_contact"` (:473-476).
- `src/race/race_impact_feed.gd:63` binds `_last_report_tick`, and the Ledger still commits events, but `src/race/race_jolt_backend.gd:462-463` (unchanged dependency, not in the changed set) sets `last_impact_report = impact_feed.accept(last_result, false)`; `accept(..., allocate_report=false)` always returns null (`race_impact_feed.gd:58`). Assignments at :76/:105/:469 are also null. So `last_impact_report` is null after every production tick.
- Effect: with the real backend every running record is `"no_contact"`; `complete` (:579-580) can be true vacuously (no failures/refused/unavailable) even when contacts occurred. The published/refused/coalesced branches are dead code against production Jolt.
- Scope: real-Jolt opt-in decision diagnostic record capture. Default-off path unaffected.
- Verdict: The reviewed `_real_control` wall-positive assertions (`validate_decision_probe.gd:66-69`, `:90-98`) cannot pass against the reviewed production backend. Controlled tests pass only because `ControlledBackend`/`CountdownRunningBackend`/`FinishTransitionBackend` call `accept(result, true)` (`validate_decision_probe.gd:140,200,225,258`). This is the central gap between "controlled tests passed" and "real-Jolt integration delivers contact evidence."

### F2 (Medium) — Evidence SHA mismatch; recorded PASS does not cover reviewed code
- `tools/jolt_bridge_contact_probe/README.md:62-75` manifest lists `race_training_bridge.gd` = 88cd529e… and `race_impact_feed.gd` = 26b13f98…; reviewed SHAs are c6b5cce… / 9bbbb5c1… (verified). README:59-60 excludes course data, other dependencies, and the runner from the manifest.
- Scope: evidence provenance for the changed files.
- Verdict: The recorded "[jolt-contact-probe] PASS" (README:81) and initial result (README:83-122) are not attributable to the reviewed file versions; treat as out of scope.

### F3 (Medium — verified OK) — Countdown calls separated from the 12 running-tick record slots
- `race_training_bridge.gd:325` target = start_ticks + 12; `:331` loop; countdown does not advance the logical clock (`race_simulation.gd:405-406`, race_ticks=0 during countdown). `:536-543` countdown records increment `countdown_tick_count` only; `records` capped at DECISION_TICKS=12; beyond that `overflow_tick_count`.
- Verified by `_ordinary_countdown_running_records`: consumed_ticks=15 (3 countdown + 12 running), records.size()==12, countdown_tick_count==3, complete=true; `_countdown_crossing`: countdown_tick_count==3, records.size()==11 (synthetic double advance), complete=false.
- Verdict: Correctly implemented; no defect.

### F4 (Medium — verified OK) — Finished terminal commit retains one committed record with impact
- `race_training_bridge.gd:332` break on FINISHED; `:445-446` allows post-phase FINISHED in binding; `:459` requires committed result at motion_tick.
- Verified by `_finished_transition_keeps_impact`: records.size()==1, status="committed", attribution="published", result_tick==0, report_tick==0, complete=true, unavailable_tick_count==0.
- Verdict: Correct; no defect.

### F5 (Medium — verified OK) — Strict per-tick binding
- `race_training_bridge.gd:443` motion_tick = pre-step race_tick; `:445-446` requires race_ticks == motion_tick+1; `:459` requires result.tick_index == motion_tick, committed, not rolled_back; `:466` requires last_report_tick() == motion_tick; `:483` requires each event.tick_index == motion_tick.
- Verdict: Correct. Caveat: boundary `last_impact_report` reflects only the final tick (and is null with production backend per F1); earlier-tick events are ledger-only — documented README limitation (:138-141).

### F6 (Medium — verified OK, caveat) — Refused / coalesced / no-contact semantics
- `race_training_bridge.gd:497-511` precedence: capacity overflow → unavailable; refused non-empty → refused; published non-empty → published; coalesced>0 → coalesced; else no_contact. `record["refused"]` (:478) and `record["coalesced"]` (:479) always populated.
- Caveat: a report with both refusals and published events is attributed `"refused"` (published data retained but counted as refused in `_finish_decision_impact:571-572`). Coalesced-with-published is attributed `"published"`.
- Verified OK by `_controlled_cases` (:427-432, :457-460). Unreachable with production backend per F1.

### F7 (Medium — verified OK) — Stale / failed / rolled-back results
- `race_training_bridge.gd:459` rejects non-ok / non-COMMITTED / rolled_back / wrong-tick results → `"unavailable"`; `:344-348` failed tick → `"failed"` record with reason retained. Countdown-phase stale results excluded by pre-step phase check (:429-436 → `"countdown"`/`"not_running"`, unavailable, not a running record).
- Feed: `race_impact_feed.gd:64-65` rejects non-committed/rolled_back; `:68-69` rejects backwards ticks; `:70-73` same-tick retry fingerprint-conflict refusal.
- Verified OK by `_controlled_cases` (stale→unavailable :429, refused→refused :430, failed→failed :432-433).
- Verdict: Correct; no defect.

### F8 (Medium — verified OK) — Mutable aliases and capacity
- `race_training_bridge.gd:118` `decision_impact_diagnostic()` returns `_decision_impact.duplicate(true)` (deep copy); `:478` `report.refused.duplicate()`. Test :72-80 confirms mutating the returned copy does not affect retained storage or the feed ledger.
- `records` capped at 12 (:540-543, overflow tracked); published checked against `ledger.per_tick_capacity()` (:481, :497-500). `_traffic_history`/`_distance_window` bounded at 180 (:931-936); `_executed_history` pruned >180 ticks (:379-380). Ledger copies on publish/read (`impact_event.gd:705,729,739`), max_retained_ticks=8.
- Verdict: No aliasing escape; bounded capacity; no defect.

### F9 (Low) — `step_intent` path is effectively dead
- `race_training_bridge.gd:100` `action_decode_revision := ""` is never assigned in the file (only read at 258/275/710/891). `step_intent` (:275) requires `action_decode_revision == RoadstormerIntent.ACTION_REVISION`, always false → always `"unknown_action_contract"`. Raw `step` (:258) works when empty. The probe uses raw `step` (`contact_probe.gd:104`), so intent is unexercised.
- Verdict: `step_intent` cannot succeed unless an external host pre-sets `action_decode_revision`; no intent refused-semantics coverage in reviewed code. Tangential to the diagnostic.

### F10 (Low — verified OK statically) — Runner safety
- `tools/jolt_bridge_contact_probe/run_validation.sh`: scratch `mktemp -d` stage (:33), private TMPDIR/XDG (:61), `lockf`-guarded Godot (:62), per-invocation `timeout` (:62), Godot version pin (:58-69), no HOME override (:2), no network, no source edits, cleanup trap (:35/:49), error gating on logs (:66-83/:92-95).
- Verdict: Runner is safely scoped; no defect observed statically. Not executed (no engine/network access per instructions).

### F11 (Medium) — Test gap: real-backend positive assertions not satisfiable; ledger not read by diagnostic
- Restates F1 as a test gap: `_real_control` (:66-69, :90-98) requires non-null `last_impact_report`, which production never provides (F1). The diagnostic never reads ledger events directly — only `last_report_tick` binding (:466) and capacity (:481) — so earlier-tick retained ledger events (README's `boundary_omission_observed`) are invisible to diagnostic records.
- Controlled backends use `allocate_report=true` (:140,200,225,258), validating feed semantics but not the production integration.
- Verdict: The controlled suite does not establish that the real-Jolt diagnostic captures contact evidence; the "passed" claim for the real-Jolt positive case is not reproducible from reviewed code.

## Overall verdict
Countdown/running separation, terminal-commit capture, tick binding, refused/coalesced/no-contact precedence, stale/failed handling, aliasing, and capacity bounds are correctly implemented, and default-off is safe. However, the central diagnostic claim — per-tick running records carrying attributable published/refused/coalesced impact evidence from the real Jolt backend — is not supported by the reviewed code: the production backend always nulls `last_impact_report` (F1), so every running record is `"no_contact"` and `complete` can be true vacuously. Combined with the evidence SHA mismatch (F2), the recorded "PASS" does not establish the reviewed behavior.
