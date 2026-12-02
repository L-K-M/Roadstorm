# Recovery and held-out traffic arrangement repair

## Scope and source identity

This repair is limited to `src/race/race_simulation.gd`,
`tools/learning_eval_lab/**` and this evidence file. No Git mutation, branch,
worktree, agent or policy-artifact change was made. The uncommitted style pilot
under `tools/learning_pilot/` was preserved.

The initial diagnosis used committed source
`1f59aa11e861b2083425b1c5f4f5106be6d9b919`. The final subset and full runs
archived committed source `35d7f17a92ab8566b8f8aee67a7b85eaf82a0dc6` and
overlaid the owned working files. Both used pinned Godot
`4.7.2.stable.official.ed1daf0bf`. The final frozen source archive SHA-256 was
`6aef3c602ec0286f9de295b9ac65f57eae7159577c0e6c263255eb6cbe7aab77`.
The held-out corpus SHA-256 was
`9b87baafff6b074be33e87fd890cc452a0fc757c52c547d20a57381612caa4b1`.
All Godot runs used the coordinator lock and bounded `timeout`; logs, archived
old source and scratch are under this worker's ignored job directory.

## Changes

- `tools/learning_eval_lab/learning_eval_lab.gd`: one deterministic
  `_place_participant` helper places ego and every traffic car. It sets station,
  distance, position, velocity, valid progress and participant lap progress;
  resets the cursor to gate 1; advances it past every gate at or before the
  placed station; and records exactly gates `0` through `next_gate_index - 1` in
  accepted history. Traffic distances and stations are unchanged. Missed-gate
  rules remain enabled.
- `src/race/race_simulation.gd`: a reset or stuck participant is included in the
  normal `state.advance_tick()` input with its recovered runtime station and no
  accepted gates. After the atomic state commit, an internal assertion checks
  participant/runtime station equality for every committed participant. The
  existing 99 m recovery station policy and anchor behavior are unchanged.
- `tools/learning_eval_lab/learning_eval_lab.gd`: executable non-null Classic
  safety substitutions are executed and counted as `safety_interventions`, with
  the last intervention label retained. They are not clean accepted plans and
  are not refusals. Null planner commands, policy refusals and bridge step
  errors still fail the episode. This matches production simulation behavior,
  which executes the planner's non-null emergency command.
- `tools/learning_eval_lab/validate_learning_eval_lab.gd`: focused arrangement,
  genuine missed-gate recovery, per-tick progress postcondition and emergency
  command execution regressions; initial replay checks gate coherence for all
  81 scenarios. The completion, error, refusal and decision-guard gates remain.
- `tools/learning_eval_lab/run_validation.sh`: overlays the owned simulation
  file and supports `--regressions-only`. The coordinator's `shift` fix for that
  new option is present and was exercised successfully.
- `tools/learning_eval_lab/README.md`: documents the repaired semantics and
  replaces the superseded all-zero proximity result.

## Old-source failure evidence

The archived source retained the original simulation and, for the combined
negative control, the original arrangement implementation. The new regression
validator was copied over it so only product behavior differed.

```sh
JOB=$PWD/work/agents/e5e2f03a-0528-4deb-b93f-dd23a0ba0bc1
mkdir -p "$JOB/old-source"
git archive HEAD | tar -x -C "$JOB/old-source"
rm -rf "$JOB/old-source/tools/learning_eval_lab"
cp -R tools/learning_eval_lab "$JOB/old-source/tools/learning_eval_lab"
```

With new placement but original recovery, the isolated old simulation produced
29 failures in 202 recovery checks: 12 recoveries in the first decision, 24 in
the second, participant progress stuck at 320 m while runtime recovered near
99 m, and inconsistent progress telemetry. Log:
`regressions-old-recovery-only.log`.

For the combined negative control, the original committed lab was restored:

```sh
git show HEAD:tools/learning_eval_lab/learning_eval_lab.gd \
  > "$JOB/old-source/tools/learning_eval_lab/learning_eval_lab.gd"
```

The same bounded locked import and regression invocation then exited 1 with
4,681 failed checks in 5,788: 4,482 arrangement failures and 197 recovery
failures. Seed-2202 traffic still pointed at the 100 m gate from stations of
198 m and higher, accepted history was incomplete, and traffic teleported
backwards. The safety regression also failed to observe interventions under the
old evaluator. Log: `regressions-old-all.log`.

The old-source import and script commands used private HOME/TMPDIR/XDG paths,
`timeout -k 5 120` for import, `timeout -k 5 180` for the regression script, and
`/usr/bin/lockf -k -w -t 600` on the coordinator lock. The exact commands and
outputs are retained in `old-import.log`, `regressions-old-recovery-only.log`
and `regressions-old-all.log`.

## New-source checks

Final focused rerun after the case-report cleanup: exit 0, 8 evaluation wall
seconds, 4/4 cases, 5,788/5,788 checks, zero failures, expected probe exit 74.
Logs: `regressions-final.stdout` and `regressions-final.log`.

Focused regressions after repair passed 30/30 cases and 78,094/78,094 checks,
with zero failures and expected deliberate-probe exit 74
(`regressions-new.log`). This run preceded a cosmetic correction that moved the
arrangement case report outside its scenario loop; it did not change assertions.

Seed-2202 subset, all three policies, 27 episodes per policy:

```sh
tools/learning_eval_lab/run_validation.sh --seeds 2202 --timeout 600 \
  --stage-dir "$PWD/work/agents/e5e2f03a-0528-4deb-b93f-dd23a0ba0bc1/scratch" \
  --log "$PWD/work/agents/e5e2f03a-0528-4deb-b93f-dd23a0ba0bc1/subset-new.log"
```

Result: exit 0, 123 evaluation wall seconds, 11/11 cases, 8,684/8,684 checks,
zero failures. Every one of the 81 policy-episodes finished; truncations,
unfinished episodes, errors and refusals were all zero. Classic executed eight
safety substitutions across seven episodes. Proximity ticks were Classic 6,047,
PPO 4,374 and BC 2,178. Logs: `subset-new.stdout` and `subset-new.log`.

Complete committed-actor lab, all held-out seeds and all three policies:

```sh
tools/learning_eval_lab/run_validation.sh --timeout 1200 \
  --stage-dir "$PWD/work/agents/e5e2f03a-0528-4deb-b93f-dd23a0ba0bc1/scratch" \
  --log "$PWD/work/agents/e5e2f03a-0528-4deb-b93f-dd23a0ba0bc1/full-new.log"
```

Result: exit 0, 355 evaluation wall seconds, 11/11 cases, 10,142/10,142 checks,
zero failures. All 243 policy-episodes finished, plus three deterministic
repeats. There were zero truncations, zero unfinished episodes, zero errors and
zero refusals. Logs: `full-new.stdout` and `full-new.log`.

| Policy | Finished | Truncated | Errors | Refusals | Safety intervention episodes | Mean interventions | Proximity episodes | Proximity ticks |
| --- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| Classic | 81/81 | 0 | 0 | 0 | 19 | 0.271605 | 81 | 18,561 |
| PPO | 81/81 | 0 | 0 | 0 | 0 | 0 | 81 | 13,827 |
| BC | 81/81 | 0 | 0 | 0 | 0 | 0 | 63 | 5,916 |

The deliberate failure probe loaded the valid PPO actor, predicted
successfully, rejected a zeroed actor checksum with `actor tensor checksum
mismatch`, and rejected a 63-feature observation with
`invalid_observation: feature_count must be 64`. It printed `"pass":true` and
exited 74 as required.

`git diff --check` passed. The full lab also completed without script errors,
so the new postcondition assertion held throughout all committed-actor runs.

## Remaining defects and limits

- This is a completion/error/refusal and proximity measurement, not style
  quality, gameplay readiness, M4 acceptance or M4B acceptance.
- Safety substitutions remain visible interventions. Their underlying planner
  causes were not repaired or judged safe in a broader driving sense.
- Ego recovery counts in the full lab remain nonzero (means: Classic 0.234568,
  PPO 1.481481, BC 1.814815). Recovery now commits correctly, but this repair
  does not eliminate legitimate resets or stuck recovery.
- Tactical realized-pass counting and reset-discontinuity handling remain owned
  by the separate style-pilot worker and were not changed here.
- The postcondition is a debug assertion, not a release-build runtime recovery
  mechanism. The regression suite separately verifies committed telemetry.
- No Jolt physical-contact measurement or platform gameplay verification was
  performed. Proximity is the lab's route-local channel only.
