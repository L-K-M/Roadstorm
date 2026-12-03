# Targeted M4B v2 plan recheck (GLM 5.3)

- Reviewer route/model: GLM 5.3 (`zai-coding-plan/glm-5.3`), opencode interactive
  session, recheck task `c0f09626` (per the assigned report name). Review only:
  no training, no actor generation, no source edits, no Git mutation. No scratch
  files were written inside the repository; this report is the only file I wrote.
- Date: 2026-12-03 (UTC).
- Code SHA: HEAD `23e7c6e8acddf630d45d56cc41009911cde27e21`. `git diff --name-only
  5ac9b1e6177b5eac763948b8965eace76bd6e96d..HEAD` shows only `docs/STATUS.md` and
  `review/implementation/m4b-experiment-plan-v2-glm53-1b57de8d.md`, so the plan's
  declared base claim (learning paths unchanged, later commits add only
  course/Jolt labs and status/review records) still holds. The plan document
  itself is untracked and non-authorizing.
- Subject: `docs/evidence/m4b-experiment-plan-v2-20261203.md`, second revision,
  prompted by `review/implementation/m4b-experiment-plan-v2-stepfun-15235d5e.md`.
- Verdict: see Recommendation. This is a plan recheck; no M4B acceptance is
  claimed or assessed as met.

## Targeted corrections verified

All four corrections the recheck was asked to confirm are present in the
current text and grounded in code:

1. **Probe is short-run; projection basis and residual uncertainty are
   explicit.** Section 3.7 (plan line 67) now states the 512-decision probe
   "measures short-run v2 decision throughput and observed episode
   progress/termination behavior", "is not a full-episode timing sample and
   cannot measure the full episode-length distribution or terminal cleanup",
   and requires projecting the 756 evaluation rows "by applying the measured
   v2 rate to the historical full-episode row/decision counts" while recording
   "the residual full-episode timing uncertainty". Section 14 (lines 324-331)
   repeats the same basis and the 30-minute abort. This resolves StepFun
   finding 1 (C medium) exactly within the existing probe and caps: no fourth
   iteration, no unbudgeted evaluation campaign. The projection basis is real:
   per-episode decision counts exist in the committed style-eval summaries,
   and the 515 s/243-row historical rate is reproduced below. The 12.8-second
   probe duration (64 decisions x 12 ticks at 60 Hz) also matches the plan's
   own statement that the 600-second safety cap cannot trigger there.
2. **Expected end-to-end time is 40.7-41.1 minutes.** Plan line 333 states
   "**40.7-41.1 minutes** (5.7 + 1.0 + 7.3-7.7 + 26.7)". Reproduced
   independently: 5.7 + 1.0 + (440.43-464.19 s = 7.34-7.74 min) + 26.70 =
   40.74-41.14 min. This resolves StepFun finding 2 (C minor); the 72-minute
   hard ceiling is unchanged.
3. **Matched windows use deterministic action-prefix replay with digest
   equality, no mid-race `RaceSimulation` restore.** Plan line 263: T5 owns a
   deterministic prefix-replay fork that stores the episode's initial state
   and executed action prefix at each opportunity, restores the initial state
   in a fresh bridge, replays the prefix, requires the opportunity-tick state
   digest to match, and continues each policy from the reconstructed full
   state (traffic/executed history, intent planner state, paid dictionaries),
   "without adding a mid-race `RaceSimulation` restore API"; a bare
   initial-state restore without prefix replay is explicitly insufficient.
   T5's owned paths (line 294) include the bridge action-prefix
   capture/replay helper. Code ground: `race_simulation.gd:125-141`
   `restore_initial` is initial-only by contract ("never a mid-race state",
   planner/rules/runtime fields start empty), so the plan's mechanism is the
   compatible one and the unowned source change StepFun worried about
   (finding 3, H minor) is not required. Resolved.
4. **The production v2 demonstration prerequisite is explicitly deferred.**
   Plan lines 249-253: "The production prerequisite for at least 20,000 legal
   v2 demonstration transitions remains deferred and is not satisfied by this
   pilot", with the 24,300-record corpus's 8,100 training-split rows and
   incompatible v1 features/actions stated, and the tensor transfer labeled
   an experimental warm start, not v2 behavioral cloning. This matches
   `docs/OPPONENT_AI.md:88` ("at least 20,000 legal demonstration
   transitions") and resolves StepFun finding 4 (H minor) as an explicit
   deferral rather than silent satisfaction. Resolved.

## Prior findings remain resolved

The second revision touched only the header review list, the status line,
section 3.7, the section 10 tail, the section 11 matched-window paragraph,
and section 14. I re-verified all fourteen findings from
`m4b-experiment-plan-v2-glm53-1b57de8d.md` against the current text (line
numbers below are current):

| Prior GLM finding | Current text |
| --- | --- |
| 1. Off-line holdout rows on-corridor | Lines 235-243 place all nine `off_line_recovery` rows at signed `edge +/-0.8 m`; line 245 requires `off_corridor_edge_m` magnitude 0.8 and refuses on-corridor rows; lines 294 and 297 repeat it in T5 and the negative controls. |
| 2. Vacuous 600 s probe criterion | Line 63 removes it: the cap "cannot trigger in a 12.8-second probe and is not used as a probe criterion". `race_state.gd` default remains 600 s. |
| 3. Feature 54 rationale | Line 76: near-constant 0.067, 4,951/5,002 sampled records, replans every 12 ticks in both modes, 1.0 only transiently after recovery. |
| 4. Personality/station ownership | Lines 166-168 digest-derived stations; lines 177-180 T2 owns personality reset/transport and verifies realized values; line 210 applies holdout personality to every policy. |
| 5. Seeds not preregistered | Line 196: "1811 and 1812, in that order". |
| 6. Cluster semantics unpinned | Line 203: hard seed-selection failure; Classic context does not waive it. Line 283 preserves event rows. |
| 7. No v2 evaluation reserve | Lines 324-331 plus the corrected section 3.7 procedure (see correction 1). |
| 8. Matched-window state fork | Line 263 (see correction 3). |
| 9. Grouped notes | (a) -5.0 vs -3.0 delta stated at lines 139-142; (b) `lane_reversal` unavailable/zero at line 133; (c) base-SHA delta at lines 4-6; (d) `test_pilot.py` in required checks at line 297; (e) BC-pair omission justified at lines 267-269. |

The first-round findings from `m4b-experiment-plan-glm53-884e7297.md` also
remain addressed in the current text: delta scoping against `dde90a0`/
`e15763a` (sections 1 and the remaining-work list at line 29), 16,384
optimized decisions (lines 17, 41-51), fraction-based 300-decision rule with
reachable 90% finish gate (lines 150, 186-192), probe-gated BC transfer with
stop-before-training on failure (lines 62-65), the evaluation-only
re-baseline prerequisite with the corrected 15 Expert + 3 Racer cap split
(line 59), pass continuity covering both cars (line 127), versioned index 4
(line 75), and the fresh 9907 holdout with exact scenario table and loader
refusals (lines 210-247). Nothing in the second revision reopens any settled
issue.

## Checks performed

Read: the plan; all three prior reviews
(`884e7297`, `1b57de8d`, `15235d5e`); `src/race/race_simulation.gd`
(restore contract region); `docs/OPPONENT_AI.md` line 88.

Commands run (read-only):

```sh
git rev-parse HEAD; git log --oneline -5; git branch --show-current
git status --short
git diff --name-only 5ac9b1e6177b5eac763948b8965eace76bd6e96d..HEAD
git diff --name-only 1abd1328ee87fe55aab0ad2497de397f5deb0d3d..HEAD
rg -n "20,000|demonstration transitions" docs/OPPONENT_AI.md
cd tools/learning_pilot && python3 -m unittest test_intent_decode -v   # 6 tests OK
cd tools/learning_pilot && ../../work/learning-venv/bin/python -m unittest \
    test_styles test_ppo test_style_tactics test_pilot                 # 26 tests, 1 skip
python3 arithmetic spot checks (see below)
```

Arithmetic reproduced: 162 + 108 + 405 + 81 = 756 rows; 756/243 x 515 s =
26.70 min = 89.0% of the 30-minute cap; 16,384 decisions at 44.12-46.50
decisions/s = 352.34-371.35 s, x1.25 reserve = 440.43-464.19 s = 7.34-7.74
min; end-to-end 40.74-41.14 min; hard ceiling 40 + 2 + 30 = 72 min = 1.2
machine-hours; probe 8 x 64 = 512 decisions, 64 x 12 / 60 = 12.8 s; ledger
1,536 + 8,192 = 9,728 prior, + 16,384 + 512 = 26,624 cumulative; actor
parameters 3,268; holdout seeds 9907-10869 step 37, 27 unique, disjoint from
train 1101/1707/5505 and validation 2202/3303/6606; stage D cycle five
Expert, three Racer, one Rookie, each family three times.

Tests: `test_intent_decode` 6 OK; `test_styles`/`test_ppo`/
`test_style_tactics`/`test_pilot` 26 tests OK with one skip (same skip as
both prior reviews, not investigated). No tracked files changed; the test
runs left no repository noise.

## Remaining ranked findings

Both are trivial editorial notes with no effect on scope, budget, gates, or
authorization. Neither blocks launch, and per the review stopping rules they
do not warrant another revision cycle.

1. **C (trivial): stale directional reference in the new deferral
   paragraph.** Line 252 says "the tensor transfer below", but the transfer
   is specified in section 3.5 (line 64), above this paragraph; only a
   summary mention (section 15, line 342) appears below. Change "below" to
   "above" or cite section 3.5 at freeze time.
2. **C (trivial): the status line understates the revision count.** Line 11
   still reads "revised after GLM 5.3 review" although the document was
   revised a second time after the StepFun review; line 10 records that
   review, so the document's state is still accurately conveyed. Optional
   one-word update at freeze.

## Recommendation

**Approve** the plan document as reviewed, for the purpose of proceeding to
its own launch prerequisites (freeze, re-baseline, delta implementation and
section 12 checks, probe, projection, coordinator ledger, and separate
authorization before any training starts). Both confirmed StepFun defects
are corrected, both H items are resolved, and all prior findings remain
resolved; the two remaining notes are trivial editorial items that the
coordinator can fold into the freeze step. This approval is a plan review
only: it makes no M4B acceptance claim, no pilot-progress claim, and no
judgment on training outcomes, Jolt contacts, whole-course behavior, or
release readiness.

## Capability limits

- Static plan/code review plus read-only artifact references and the
  committed pure-Python suites (32 tests total, 31 passed, one skipped). I
  did not run the Godot bridge, inference, evaluation-regression, or export
  labs; any training, actor generation, or evaluation matrix; or
  matched-window tooling.
- No source, actor, manifest, or Git state was modified. The only file I
  wrote is this report.
- Single host and a shared checkout whose tracked learning/race code is
  unchanged from the plan's declared base `5ac9b1e`. Untracked files from
  other agents' active work (course catalog content and labs) are present
  but touch no path this plan owns.
- The skipped unit test was not investigated. Projection figures are
  arithmetic reproductions of the plan's stated inputs, not measurements.
- This recheck does not establish M4B acceptance, pilot success, or release
  readiness.
