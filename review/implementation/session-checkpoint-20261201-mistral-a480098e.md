# Independent checkpoint review C (focused) — Mistral Large 4

- **Reviewer (actual model/provider):** Mistral Vibe CLI session agent
  `a480098e-46b2-4bd6-ba25-5815da945c86`, model `mistral-large-4`
  (`VIBE_ACTIVE_MODEL=mistral-large-4`, Mistral provider via Vibe), 2026-12-01
  (CET). One report only; no product source edited; no agents spawned; no
  branches/worktrees/clones created; no Git mutations (the working tree was
  left as found, including other agents' uncommitted changes).
- **Candidate SHA:** `3bfcb5bbf3b7aff20518a5de9a0b594ab5ba0f6d` (HEAD at review time).
- **Repository:** `/Volumes/PaseoData/TrueNAS/paseo-home/workspace/Roadstorm`.
- **Scope inspected (via `git show 3bfcb5b:<path>`):**
  - `src/race/race_simulation.gd`, `tools/seeded_race_lab/**` (M4.5)
  - `src/learning/race_training_bridge.gd`, `tools/learning_bridge_lab/**` (M4B.2)
  - `src/course/course_scene_baker.gd`, `tools/course_scene_baker_lab/**` (M2.1)
  - Cross-reference only: `schemas/observation/observation_record.schema.json`,
    `PLAN.md`, `docs/OPPONENT_AI.md`, `docs/STATUS.md`, `plan/IMPLEMENTATION.md`,
    and the interface consumers `src/race/race_state.gd` / `src/race/race_rules.gd`.
- **Note on the working tree:** at review time the checkout had uncommitted
  modifications to five scoped files (`src/race/race_simulation.gd`,
  `src/learning/race_training_bridge.gd`, three lab files) from other agents'
  active work. Per the task, everything below was reviewed and executed against
  the **committed** SHA only, using `git show` and a plain `git archive` of
  `3bfcb5b` staged under the ignored `work/tmp/review-a480098e/`.

## Commands actually run (all against the frozen `git archive` of 3bfcb5b)

Engine verified as the pinned `4.7.2.stable.official.ed1daf0bf` (`godot --version`).
Every engine/client call ran with private `HOME`/`TMPDIR`/`XDG_*` under
`work/tmp/review-a480098e/`, serialized on
`work/agents/coordinator/godot-test.lock` via `/usr/bin/lockf -k -w -t`, wrapped
in `timeout -k 5`. Logs kept in `work/tmp/review-a480098e/*.log`.

1. `git archive 3bfcb5b | tar -x -C work/tmp/review-a480098e/frozen`
2. `godot --headless --path <frozen> --import` — rc 0, zero SCRIPT/Parse/ERROR lines.
3. `godot --headless --fixed-fps 60 --path <frozen> --script res://tools/seeded_race_lab/validate_seeded_race_lab.gd -- --seeds=10`
   — rc 0, **7/7 cases, 40/40 checks**; batch: 3 difficulties x 10 seeds,
   30/30 completed, 0 deadlocks, finish_rate 1.0, 0 DNFs
   (`seeded_validator.log`).
4. Same engine line with `res://tools/seeded_race_lab/failure_probe.gd` —
   **rc 3**, `"pass":false`, `CHECKS_FAILED=1` (`seeded_probe.log`). This also
   confirms GDScript parses `not size == 7` as `not (size == 7)`, so the probe
   fails as designed.
5. `... --script res://tools/learning_bridge_lab/validate_learning_bridge_lab.gd`
   — rc 0, **7 cases, 64/64 checks** (`bridge_validator.log`), matching the
   README's claimed counts.
6. `... --script res://tools/learning_bridge_lab/failure_probe.gd` — **rc 73**,
   `"pass":false`, `actual_ticks:12` (`bridge_probe.log`).
7. `node <frozen>/tools/learning_bridge_lab/protocol_client.js godot <frozen> 1000`
   — rc 0, **26 checks**, `pass:true`, replay digest
   `8fd4f9a26006df35cd2ba83f931b3330a8dc8c9795d5defafb8b1361f0ca2b4b`
   (identical to the digest recorded in `docs/STATUS.md` for this spike),
   1000 benchmark steps in 8.25 s (~121 decision steps/wall-s)
   (`bridge_client.log`).
8. `... --script res://tools/course_scene_baker_lab/validate_course_scene_baker_lab.gd`
   — rc 0, **4/4 cases, 1704/1704 checks**; Riviera closed digest
   `543d82e5...` reproducible across rebuilds (`baker_validator.log`). The digest
   differs from the older `bdb8bd61...` in STATUS.md because commit `bac9b95`
   later exposed the strip digest in the scene description; expected.
9. `... --script res://tools/course_scene_baker_lab/failure_probe.gd` —
   **rc 3**, `"pass":false`, `CHECKS_FAILED=1` (`baker_probe.log`).
10. A review-only scratch probe (`work/tmp/review-a480098e/frozen/tools/review_probe.gd`,
    not part of the candidate) that steps a bridge six times and inspects
    `_traffic_history` — result below in finding 1 (`review_probe.log`).

## Capability limits

- Headless engine only: no rendering, no physics-server/collision queries, no
  audio, no hardware. All "pass" results are about pure/deterministic code paths
  and lab self-consistency, not gameplay.
- Seeded matrix run at 10 seeds, not the 100-seed M4.5 acceptance size; the
  client run used 1000 steps, not 10000.
- The coordinator lock was contended by other agents' concurrent Godot runs;
  my calls queued behind them. No shared `.godot` cache or Git state was touched.
- `course_scene_baker.gd` (1770 lines) was reviewed structurally at the entry
  point, option resolution, refusal codes, collision-owner validation and digest,
  backed by the full 1704-check lab run, not line-by-line.

## Ranked actionable findings

1. **[High] The bridge's delayed traffic snapshot is frozen after the first
   decision step, and the labs pass anyway.**
   `src/learning/race_training_bridge.gd:392-398` (`_record_traffic`) appends
   `_snapshot_at(tick)`, but `_snapshot_at` (`:401-408`) returns
   `_traffic_history[mini(target, size-1)]` — an **existing** entry — whenever
   the history is non-empty; `_snapshot_now()` (`:411-418`) is only reached while
   the history is empty. So after the first `step()`, every appended entry
   aliases the single snapshot taken then, and the entry stored under tick 0 is
   actually the post-step state (called after the 12 ticks commit). Empirical
   confirmation from the scratch probe: `distinct_hist=1` at every step,
   `snap_changed=false` from step 1 on, feature 55 (`history_forward_distance_3s`)
   is exactly 0 at sampled_tick 12 (proving the "tick 0" entry holds tick-12
   state), and neighbor feature 27 drifts monotonically (-0.004 -> -0.071 over 6
   steps) because ego advances against a frozen field. Consequence: neighbor
   features 27-50, occupancy 62-63 and traffic-derived history 55 are computed
   against one stale snapshot for the whole episode, while the reported
   `traffic_snapshot_tick`/`traffic_age_ticks` arithmetic stays consistent — so
   the validator's "traffic age arithmetic" check passes vacuously for this
   semantic. This contradicts the committed intent in `docs/OPPONENT_AI.md`
   ("Neighbor traffic and derived occupancy/history use the same delayed
   snapshot") and `schemas/observation/observation_record.schema.json`
   (`traffic_snapshot_tick` = "60 Hz tick of the delayed traffic snapshot").
   Fix: record a real per-tick snapshot (`_snapshot_now()` per committed tick)
   and look it up by tick; add a lab check that the snapshot digest actually
   changes across steps.
2. **[Low] `REWARD_COEFFICIENTS` is documentation-only and contradicts the
   implemented reward for contact.** `src/learning/race_training_bridge.gd:32-42`
   declares `"proximity_contact": -1.0`, but `reward_for` decrements it per
   proximity event (`:333`, dead) and then force-sets it to `0.0` (`:338`). The
   README and class docstring do disclose that proximity pays zero in this
   spike, so this is a misleading constant plus dead code, not a reward bug —
   but the constant should match behavior or be removed.
3. **[Low] Episode termination is race-level, not trainable-participant-level.**
   `step()` sets `terminal` on `simulation.state.is_finished` (`:180`) and the
   lab asserts `termination_reason == "all_terminal"`
   (`tools/learning_bridge_lab/validate_learning_bridge_lab.gd:80`).
   `docs/OPPONENT_AI.md` ("Training approach") specifies terminating on the
   trainable participant's valid finish or withdrawal. In the 8-car fixture the
   episode keeps stepping after the training car has finished/DNFed until the
   whole race state resolves. Defensible for a same-slice spike, but it is a
   plan-alignment deviation that the lab enshrines rather than flags; either
   terminate on the participant's own terminal status or record the deviation.
4. **[Low] `RaceSimulation.run()` docstring misdescribes the override keying.**
   `src/race/race_simulation.gd:188-189` says overrides are "keyed by participant
   ID", but `:199` keys the outer dictionary by tick (`p_overrides.get(tick, {})`)
   and only the inner level by participant ID (`:228`). Behavior is consistent
   (the bridge calls `_step_tick` with the inner level directly); the doc is
   wrong.
5. **[Low] `_recover` leaves `car.position_m = Vector2.ZERO`**
   (`src/race/race_simulation.gd:358`) while the convention elsewhere is
   `Vector2(lateral, station)` (build `:110`, step `:272`). Currently harmless —
   `RaceRules` prefers `lateral_offset_m` when present (`race_rules.gd:666-667`)
   and otherwise never reads `position_m` — but the post-recovery car state is
   internally inconsistent for any digest/consumer that does read it.
6. **[Low/Info] "Frozen-source" runners overlay working-tree files.**
   `tools/seeded_race_lab/run_validation.sh` archives HEAD but then copies
   `$PROJECT/src/race/race_simulation.gd` from the working tree; the baker
   runner likewise overlays owned paths from the checkout; the bridge runner
   tars the whole working tree. With a dirty owned file these runners would
   test a mix while recording HEAD as the source SHA. (This review bypassed the
   issue by running against a pure `git archive` of the candidate.)
7. **[Info] Bridge hardcodes `"style": "none"`** (`race_training_bridge.gd:290`).
   Correct for a Classic-only spike per OPPONENT_AI.md ("Classic-only
   observations use style inputs 0/0"); demonstration-time Surge/Switch labels
   remain open M4B work, as the README states.

## What checked out

- All three labs pass on the exact candidate with the pinned engine, and every
  deliberate failure probe fails distinctively (rc 3 / 73 / 3), so the check
  gates bite.
- Determinism: same-seed digest equality, `restore_initial` replay digest
  equality, baker rebuild digest equality, client replay digest identical to the
  recorded evidence digest.
- Schema consistency: the bridge observation's top-level keys are all declared
  in `schemas/observation/observation_record.schema.json`
  (`additionalProperties: false`); feature indices 0-63 match `feature_layout`
  (ego 0-11, road-ahead 12-26 at 20/50/100 m, neighbors 27-50, history 51-56,
  difficulty one-hot 57-59, style 60-61, occupancy 62-63); traffic ages
  18/12/7 and sampling 5 Hz / 12 ticks / 0.2 s match OPPONENT_AI.md; unavailable
  sensors are explicit zeros, not invented values.
- Reward revision `roadstorm.reward.m4b2_spike.v1` is reported per step with all
  six implemented components; contact/lane-reversal/style components are
  explicitly reported unavailable rather than silently zero-paid (but see
  finding 2 for the constant mismatch).
- No misleading evidence claims: both lab READMEs and `docs/STATUS.md`
  explicitly state M4.5 acceptance (100 seeds/difficulty, contacts, replay
  tooling), M2.1 acceptance, and M4B acceptance are **not** claimed; the M4B.3
  pin is marked development-only and not installed.
- Refusal paths are real: bad course/participants/tuning/options, empty
  `collision_owners`, malformed actions (atomic, state digest unchanged), and
  post-terminal steps all refuse with stable codes, verified by the labs.

## Verdict

**Changes required.** The labs and contracts are in good shape, but finding 1
is a concrete correctness defect in a scoped source file
(`race_training_bridge.gd` traffic-snapshot handling) that directly contradicts
the committed observation schema intent and OPPONENT_AI.md, and the current lab
suite passes while it is present (vacuous for that semantic). Findings 2-5 are
low-cost follow-ups; 6-7 are informational.
