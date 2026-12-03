# M4B v2 pre-training recheck decision, candidate cdfa93f

Date: 2026-12-03. Coordinator: Claude Code session, model `claude-opus-5-5`
(run `ab3613a4-6630-4106-aa0d-0b17c834251e`).

Candidate `cdfa93f0baa99d11cbf2ae07bf5b9aed31b7f74d` (base `b0aa78e`) received two
independent reviews on separate private `git archive` snapshots:

- GPT-6.2 Sol through OpenAI Codex (Paseo agent `0270f48c-6374-4d78-9f65-bea2020cf0e5`):
  [`m4b-v2-recheck-gpt-6-2-sol-cdfa93f.md`](../../review/implementation/m4b-v2-recheck-gpt-6-2-sol-cdfa93f.md), **changes required**.
- Claude Opus 5.5 through Claude Code workflow subagents (run `wf_fd4086da-e61`; three
  review lenses, 37 findings surviving adversarial verification):
  [`m4b-v2-recheck-claude-opus-5-5-cdfa93f.md`](../../review/implementation/m4b-v2-recheck-claude-opus-5-5-cdfa93f.md), **changes required**.

Neither reviewer saw the other's report before submitting.

Route deviation: the GPT-6.2 Sol review used an OpenAI model as a subagent, contrary
to the owner's standing note of 2026-11-28 (recorded in
[`m012-checkpoint-candidate-90a753d-20261128.md`](m012-checkpoint-candidate-90a753d-20261128.md))
asking agents to stop using OpenAI models for subagents. The coordinator found the
note after dispatch. The report is kept as review evidence; later checkpoints use a
permitted non-OpenAI second reviewer instead. Both reproduced the
coordinator's suite counts, which therefore do not establish launch readiness: the
committed tests used doubles that hid the real reset, policy and matrix paths.

## Consolidated findings and disposition

All items below are accepted. Training, the probe and real matrices stay blocked
until every blocker and major is repaired, a real no-optimization end-to-end dry run
passes, and both reviewers recheck the corrected candidate.

| ID | Finding | Sol | Opus | Severity adopted |
| --- | --- | --- | --- | --- |
| R1 | Real `reset()` refuses: nested observation lacks `style_inputs` that `bridge_env.py` requires | 1 | not found | blocker (repair must prove a real reset on seeds 1811/1812 either way) |
| R2 | Probe unpacks two of three `PilotPolicy.forward()` outputs; real probe can never pass | 2 | B3 | blocker |
| R3 | Intent matrix compares int `personality_realized` with the personality name; every real matrix fails | 3 | B1 | blocker |
| R4 | No-progress reward pays the cumulative window value each decision; preregistered -0.20 window cap absent; control 4 asserts the wrong behavior | 8 | B2 | blocker |
| R5 | Validated checkpoint predates the final PPO update; exported `actor.json` is a different, unvalidated actor; exact-budget terminal transition aborts the seed | 4 | M1, m6 | blocker |
| R6 | `select_checkpoint` accepts failed matrices, foreign seeds and unmatched actor hashes; no selection CLI; holdout freeze not bound to a selection receipt; holdout output writes unchecked | 5 | M2 | blocker |
| R7 | No shared iteration ledger or absolute deadlines; probe timing/projection not recorded or consumed; evaluation runs extra Classic and replay rows beyond the budget; 30-minute evaluation cap not enforced | 6 | M4, m1 | major |
| R8 | Curriculum forwards PPO seeds 1811/1812 as scenario seeds instead of 1101/1707/5505; off-line ego placement overwritten in transport; v2 `episode_id` not unique | 7 | m8 | major |
| R9 | Clean-pass ranking uses zero-recovery finishes instead of actual clean passes; matched-window style gates pass on empty pair/style summaries | 9 | m5 | major |
| R10 | Online >10-recovery stop sees only completed episodes; full v2 reward component map and revision not validated at the transport boundary | 10 | m7 | major |
| R11 | Constant-policy negative controls fail only because of a 120-decision truncation; the real 27-row control is absent | 11 | M3 | major (see plan note) |
| R12 | Training and validation not bound to one frozen commit; launch procedure undocumented; default output overwrites tracked artifacts; exit codes conflate failures | 6 (part) | m2, m3, m4 | major |
| R13 | Prerequisite 2 re-baseline (162 rows) has no record at cdfa93f | - | m9 | missing evidence |

Plan note for R11: the plan's section 13.5 expects every constant policy to fail the
holdout finish or recovery gate. If full-length controls show that the shared
safety/follower layer lets some constant intents finish cleanly, the holdout finish
gate does not discriminate them. Any added discriminating gate must be recorded as a
preregistered amendment before any learned result is seen, not after.

## Next

One repair batch with disjoint ownership (bridge and transport; training
orchestration and selection; evaluation and holdout), each verified against the real
pinned-Godot bridge rather than doubles, followed by a real no-optimization dry run
and a scoped dual recheck of the corrected candidate.
