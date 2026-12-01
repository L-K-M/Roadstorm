# Scoped recheck C (Mistral) of the corrected candidate — report

- **Reviewer (actual model/provider):** Mistral Vibe CLI session agent
  `5dd9a347-6a8a-abd1-841a-3d26a4ef0472`, model `mistral-large-4-0-3`
  (`model_name` `mistral-large-4-0`, `VIBE_ACTIVE_MODEL=mistral-large-4`,
  Mistral provider via Vibe), 2026-12-01, session 01:29-01:45 UTC
  (02:29-02:45 CET). One report only; no product source edited; no agents,
  chats, branches, worktrees or clones created; no Git mutations (this report
  is left untracked; all scratch lives under the ignored
  `work/tmp/review-recheck-da28be6a/`). The working tree was clean at recheck
  time (`git status --short` empty), but every execution below ran against a
  pure `git archive` of the corrected candidate, not the checkout.
- **Corrected candidate:** `50e792b53e0a71f719f5bf1d784de634e44c1ccb`
  ("Fix the M4.5, M4B.2 and M2.1 review findings").
- **Original reviewed candidate:**
  `3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d` (reviewed in
  `session-checkpoint-20261201-mistral-a480098e.md`).
- **Repository:** `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.
- **Files inspected** (via `git show 50e792b:<path>` and
  `git diff 3bfcb5b..50e792b`):
  - `src/learning/race_training_bridge.gd`
  - `src/race/race_simulation.gd`
  - `tools/learning_bridge_lab/README.md`,
    `tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
  - `tools/seeded_race_lab/{README.md,seeded_race_lab.gd,validate_seeded_race_lab.gd,failure_probe.gd}`
  - `tools/course_scene_baker_lab/{README.md,course_scene_baker_checks.gd,validate_course_scene_baker_lab.gd}`
  - `src/course/course_scene_baker.gd` (commit diff only)
  - Cross-reference: `docs/STATUS.md`, `docs/OPPONENT_AI.md`,
    `schemas/observation/observation_record.schema.json`, and the prior
    report `review/implementation/session-checkpoint-20261201-mistral-a480098e.md`.

## Commands actually run

Engine verified as the pinned `4.7.2.stable.official.ed1daf0bf`
(`godot --version`, `/opt/homebrew/bin/godot`; node v24.22.2). Frozen archive:
`git archive 50e792b | tar -x -C work/tmp/review-recheck-da28be6a/frozen`.
Every engine/client call ran with private `HOME`/`TMPDIR`/`XDG_*` under
`work/tmp/review-recheck-da28be6a/stage/`, serialized on
`work/agents/coordinator/godot-test.lock` via
`/usr/bin/lockf -k -w -t 900`, wrapped in `timeout -k 5 900`. Logs in
`work/tmp/review-recheck-da28be6a/logs/`.

1. `godot --headless --path <frozen> --import` — rc 0, zero
   SCRIPT/Parse/ERROR lines (`import.log`).
2. `godot --headless --fixed-fps 60 --path <frozen> --script res://tools/seeded_race_lab/validate_seeded_race_lab.gd -- --seeds=10`
   — rc 0, **11/11 cases, `CHECKS_TOTAL=86 CHECKS_FAILED=0`, pass:true**;
   batch 3 difficulties x 10 seeds: 30/30 completed, 0 deadlocks,
   `finish_rate` 1.0, 0 DNFs, `mechanical_pass:true` (`seeded_validator.log`).
3. Same engine line, `res://tools/seeded_race_lab/failure_probe.gd` —
   **rc 3**, `pass:false`, `CHECKS_FAILED=1` (`seeded_probe.log`).
4. `... --script res://tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
   — rc 0, **8 cases, 589 checks, 0 failures, pass:true**
   (`LEARNING_BRIDGE_SUMMARY {"pass":true,"cases":8,"checks":589,"failures":0}`),
   including the new `_case_delayed_traffic_history` rollover regression
   (`bridge_validator.log`).
5. Same engine line, `res://tools/learning_bridge_lab/failure_probe.gd` —
   **rc 73**, `pass:false`, `actual_ticks:12` (`bridge_probe.log`).
6. `node <frozen>/tools/learning_bridge_lab/protocol_client.js godot <frozen> 1000`
   — rc 0, **26 checks, pass:true**, replay digest
   `8fd4f9a26006df35cd2ba83f931b3330a8dc8c9795d5defafb8b1361f0ca2b4b`
   (identical to the digest recorded in `docs/STATUS.md` for this spike),
   1000 benchmark steps in 8.254 s (~121.2 decision steps/wall-s)
   (`bridge_client.log`).
7. `... --script res://tools/course_scene_baker_lab/validate_course_scene_baker_lab.gd`
   — rc 0, **4/4 cases, `CHECKS_TOTAL=1716 CHECKS_FAILED=0`, pass:true**;
   Riviera closed digest `7bbf67e6eed19a70...`, rebuild-equal per the
   determinism case (`baker_validator.log`).
8. Same engine line, `res://tools/course_scene_baker_lab/failure_probe.gd` —
   **rc 3**, `pass:false`, `CHECKS_FAILED=1` (`baker_probe.log`).
9. Review-only scratch probe `tools/review_probe_recheck.gd` written into the
   frozen scratch copy only (not part of the candidate): steps the bridge 17
   times and inspects `_traffic_history`, `_snapshot_at`, telemetry and reward
   components (`recheck_probe.log`).

**Counts vs the commit-message claims:** "simulation 11/86 with the
mechanical gate, bridge 8/589 plus 26 client checks, baker 4/1716" — all
reproduced exactly on the frozen candidate.

## Finding-by-finding recheck

### 1. [High] Bridge delayed traffic snapshot frozen — FIX CONFIRMED (reproduced as fixed)

At `3bfcb5b`, `_record_traffic` appended `_snapshot_at(tick)`, which returned an
existing history entry whenever the history was non-empty, so every entry
aliased one snapshot and the tick-0 entry held post-step state (prior probe:
`distinct_hist=1`, feature 55 exactly 0 at sampled tick 12).

At `50e792b`:
- `_record_traffic()` (`src/learning/race_training_bridge.gd:392-400`) appends
  `{"tick": simulation.state.race_ticks, "snapshot": _snapshot_now()}` per
  call, replacing a same-tick back entry, and pops the front beyond
  `TRAFFIC_HISTORY_TICKS = 180` (`:26`).
- Called once in `reset()` (`:126`) — the true tick-zero seed — and after
  each committed tick in `step()` (`:178`).
- `_snapshot_at(p_tick)` (`:403-416`) now indexes the ring by tick
  (`index = target - first_tick`) and returns `{}` when the tick is evicted or
  mismatched; `observation()` looks up `_snapshot_at(sampled_tick - age)`
  (`:210`) and reports `traffic_snapshot_tick` (`:298`).
- Lab regression `_case_delayed_traffic_history`
  (`tools/learning_bridge_lab/validate_learning_bridge_lab.gd:185-238`) runs
  17 steps to sampled tick 204 / target tick 192, past the 180-tick ring, and
  checks ring cap, ring offset, delayed-vs-current distinctness, telemetry
  agreement at the target tick, and the delayed-snapshot features. It passed
  inside the 589 checks.

Independent probe output on the frozen candidate (`recheck_probe.log`):
`reset hist_size=1 front_tick=0`, `tick0_is_prestep=true` (ego -6.5, equal to
the pre-step runtime); after each of 17 steps the history grows by exactly 12
(13, 25, ... 180) with `distinct == hist_size` at every step (no aliasing);
`tele_match=true` against `simulation.telemetry` at every resolved target
tick; `snap_changed=true` at every step; feature 55 is 0.0341 at sampled tick
12 and grows monotonically to 0.0206 at tick 204 (exactly 0 on the old
candidate); at step 1 the tick-0 entry is `unchanged_from_reset=true` and
`differs_from_tick12=true`. After rollover (sampled 204): `hist_size=180`,
`front_tick=25`, `back_tick=204`, `_snapshot_at(24)` returns empty (evicted),
`_snapshot_at(192)` resolves, `delayed_ne_current=true`. The only
`tele_match=false` is step 1's target tick 0, which has no telemetry record;
the tick-0 seed itself is verified directly above. The original defect no
longer reproduces.

### 2. [Low] `REWARD_COEFFICIENTS["proximity_contact"]` vs implemented zero — FIX CONFIRMED

`50e792b` sets `"proximity_contact": 0.0` (bridge `:39`, was `-1.0` at
`3bfcb5b:37`), removes the dead per-event decrement loop and the force-set
line from `reward_for`, and keeps the reported component explicit:
`components` initializes `"proximity_contact": 0.0` (`:312`). Runtime probe:
`coeff_proximity=0.0` and `prox_comp=0.0` in every step's
`reward_details.components`. Constant, code, class docstring and README now
agree.

### 3. [Low] Race-level termination enshrined in the lab — FIX CONFIRMED (documented, as claimed)

`tools/learning_bridge_lab/README.md:63-66` now states: "Termination is
currently race-level (`all_terminal` when the whole `RaceState` resolves), not
trainable-participant-level as `docs/OPPONENT_AI.md` describes; this spike
records that deviation rather than claiming participant-level termination."
The validator still asserts `termination_reason == "all_terminal"`
(`validate_learning_bridge_lab.gd:82`), now explicitly labeled as the recorded
deviation. The claimed fix was documentation, and it is present and accurate.

### 4. [Low] `run()` docstring override keying — FIX CONFIRMED

`src/race/race_simulation.gd:188-191` now reads "keyed by logical tick, then
by participant ID; ... A malformed override refuses atomically before the
countdown starts", matching the actual outer-tick / inner-participant keying.
The commit additionally validates the whole override map before the countdown
(`_validate_overrides`, `:213-243`), which the seeded lab's
`override_refusal_atomicity` case (14 checks) exercises; that case passed.

### 5. [Low] `_recover` left `position_m = Vector2.ZERO` — FIX CONFIRMED

`src/race/race_simulation.gd:395` now sets
`p_runtime.car.position_m = Vector2(p_runtime.lateral_m, p_runtime.station_m)`
(was `Vector2.ZERO` at `3bfcb5b:358`). Behavioral probe: after calling
`_recover` on the training runtime, `position_m=(0.0, 99.0)` with
`lateral=0.0`, `station=99.0`, `consistent=true`.

## Notes and limits

- All three labs pass on the exact corrected candidate with the pinned engine,
  and every deliberate failure probe still fails distinctively (rc 3 / 73 / 3),
  so the check gates bite.
- The baker Riviera digest changed from `543d82e5...` (at `3bfcb5b`) to
  `7bbf67e6...` (at `50e792b`), consistent with the baker changes in the same
  commit (out of this recheck's five-finding scope; the determinism case
  passed). The Node client replay digest is unchanged
  (`8fd4f9a2...`, matching `docs/STATUS.md`).
- Same bounded scope as the original review: headless engine only (no
  rendering, physics-server/collision queries or audio); seeded matrix at 10
  seeds, not the 100-seed M4.5 acceptance size; client run at 1000 steps, not
  10000. "Pass" here covers deterministic code paths and lab
  self-consistency, not gameplay.
- Findings 6-7 from the original review (frozen-source runner overlays; hardcoded
  `"style": "none"`) were informational and outside this recheck's five items;
  the tree was clean, and this recheck ran against a pure archive regardless.

## Verdict

**Pass.** All five claimed fixes were independently reproduced on the frozen
corrected candidate `50e792b` — the high-severity frozen traffic snapshot is
genuinely fixed (tick-tagged ring with a true tick-zero seed, per-committed-tick
appends, correct ring-offset lookup, and a lab regression that reaches past the
180-tick rollover), and the four low findings are fixed exactly as claimed.
The scoped labs re-run green with the claimed counts: seeded race 11/11 cases
/ 86/86 checks, bridge 8 cases / 589/589 checks plus 26/26 client checks,
baker 4/4 cases / 1716/1716 checks, and all failure probes distinctive
(rc 3 / 73 / 3).
