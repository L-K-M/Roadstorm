Reviewer route: GLM 5.3 Flash via Mistral Vibe

# Independent review: career stale-token gate (final.diff) and wrong-token probe

Scope: `work/agents/resume-career-stale-review/final.diff` (only file touched: `src/presentation/race_world.gd`, `_begin_attempt`) and `work/agents/resume-career-stale/source/tools/career_wrong_token_probe.gd`. Static review only; no tests or probes were run (per instructions). `git apply --check` confirms the diff applies cleanly to the current main checkout. The prior agent's FINAL_REVIEW.md was not read.

## Verdict

Approve the gate logic. The saved cup/event/round validation exactly mirrors the `CareerCup` token contract, the stale refusal is now atomic, and legal Career retry and the noncareer path are preserved. Two deliverable/coverage notes below; nothing blocks the logic itself.

## Saved cup/event/round validation: correct

- Expected token is `cup_id : event-%012d(next_event_sequence) : round_index`, derived from the live saved profile. This matches `CareerCup.complete` (`src/progression/career_cup.gd:169-172`: supplied token, stored token, and `_expected_token` must all agree, round = `event_results.size()`) and `Cup.resume` (`career_cup.gd:81`). Any start that passes the gate also passes `complete()`'s token checks, and every stale combination the old check missed (wrong cup, wrong round, saved token diverged, profile advanced since bind) is now refused.
- `completed.size() != round_index` additionally enforces that the bound `round_index` (set by `CareerLaunch.bind` from `event_results.size()`, `career_launch.gd:141`) still matches the saved track.
- GDScript `or` short-circuits, so `completed.size()` is never evaluated when `completed` is null (missing cup or `cups` key) — the missing-cup case cannot crash.
- Residual gaps, both pre-existing and outside the stale-token scope: the gate does not check `schedule_revision`, cup `status == "active"`, or `_track_problem`, so a token-valid but schedule-changed or corrupt track still starts a race whose result is refused at `complete()` time ("round stays pending"). Also, `career_context["cup_id"|"round_index"|"pending_token"]` access would crash on missing keys; safe in practice because `validate_context` requires all keys and `_bind_career_context` (`race_world.gd:635-655`) refuses before the first `_begin_attempt`. Optional hardening: a missing or malformed track currently reports the "token is stale" message; a distinct message would aid diagnosis.

## Stale failure atomicity: fixed

- Baseline applied `START_RACE` to flow, replaced the simulation (freeing Jolt bodies and shutting the old backend down), and advanced `_solo_event_id` before the stale check, so a "refused" start left flow in RACING with `attempt_id` advanced. The diff moves all validation before `flow.apply_event`, `Simulation.restore_initial`, Jolt teardown, and the `_solo_event_id` assignment. On refusal the only mutation is `last_step_error` — the probe's flow-snapshot, attempt_id and simulation-identity assertions exercise exactly this.
- Residual (pre-existing, out of scope): failures after the gate (flow start refused, restore refused, style/Jolt attach refusals) still mutate flow before failing.

## Legal Career retry: preserved

- Retry of a pending round: a DNF or refused result leaves the profile and token unchanged, so the gate passes on `rematch()` (`race_world.gd:2708`), which only refuses when `_career_round_done()`. Retrying the same pending round is the intended path and still works.
- After a committed round, `next_event_sequence` advances and the bound token no longer matches; the gate refuses with the reload message, and `rematch()` already refuses earlier via `_career_round_done()`. Correct on both sides.

## Ordinary noncareer path: unchanged

- The gate is entirely inside `if _active_event.mode == "career"`. `next_event_id` is computed once up front and assigned at the same point as before (`_solo_event_id = next_event_id`); nothing between the top of `_begin_attempt` and that assignment mutates `next_event_sequence`, so quick race / practice / time attack / arcade rush behave identically. Practice restart (`_restart_practice`) and `rematch()` are untouched.

## Probe review (`career_wrong_token_probe.gd`)

Covers wrong cup, wrong event, wrong round, missing saved cup, and the matching start; assertions (deep flow snapshot equality, `attempt_id`, simulation identity, `_solo_event_id`) are the right invariants for atomicity, and the matching case verifies `attempt_id == 1`, RACING state, a new simulation, and the expected event id. Limitations:

1. Never runs a race to completion, so it does not prove `CareerCup.complete` accepts a result after the gate passes (covered by `career_race_lab`, not here).
2. No noncareer regression case, although the refactor touches the shared `_begin_attempt` path.
3. No retry case: does not drive `attempt_id > 0` (REMATCH) back through the gate.
4. The new stored-token clause (`track.pending_token != expected_token`) has no dedicated case; the missing-cup case conflates a missing track with a token mismatch, so clause-level attribution is not proven.
5. Staleness is induced by directly editing `career_context` / `_solo_profile` rather than a real trigger (e.g. a saved noncareer result advancing `next_event_sequence` between menu bind and start). It proves the gate's predicate, not the end-to-end real-world path.
6. It replaces `world.flow` with a probe-constructed `GameFlow` instead of the world's own `_initialize_flow` instance; acceptable for a gate probe but weaker.
7. Assertions for the later cases (wrong event/round, missing cup) omit the `_solo_event_id`-unchanged check that the first case has; the gate makes this unreachable, but the coverage is asymmetric.

## Deliverable gap

`final.diff` contains only `race_world.gd`. Both probes (`career_wrong_token_probe.gd`, `career_stale_start_probe.gd`, plus `.uid`) exist only under `work/agents/resume-career-stale/source/tools/` and are not part of the diff, so the regression coverage would not be merged with the fix. Action: either extend the diff to add the probes (repo convention checks tools probes into `tools/`) or record where they live permanently.

## What was and was not verified

Verified by reading: gate-to-`CareerCup` contract equivalence, atomicity of the refusal path, retry and noncareer preservation, clean application to main. Not verified: any runtime execution (probe pass, CI, smoke) — none was run, per instructions.
