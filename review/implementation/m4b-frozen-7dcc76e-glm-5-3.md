# M4B frozen no-optimization dry-run review, candidate 7dcc76e

Reviewer model/provider: GLM 5.3 via Pi through the Z.ai coding plan (session
`01a23e12-f8c2-7176-a6f1-a4567a2ea464`, reasoning level high). Private plain
archive `work/agents/continuation-20261203/review-m4b-frozen-glm53/source`
(no `.git` of its own; all Git access was read-only against the shared root).

Candidate under review: `7dcc76e32080926433cf185db85e66f7a0a167aa`
("Bind learning runs to a verified source archive", tree
`18247a26f891e02edb35e7774ecf2e7dc23ae616`). Run under review:
`work/agents/continuation-20261203/7dcc76e-frozen-dry/run` (ledger
`roadstorm.m4b3.iteration_ledger.v1`, kind `check_only`,
`dry_run_passed`).

## Verdict

**Confirmed: the frozen no-optimization pipeline is ready for the separately
authorized 512-decision initialization probe.** The transport from exact
source to every dry-run module is verified end-to-end by bytes, the gate
semantics are as preregistered, and the coordinator's witnessed claims (8
check-only decisions, 0 optimizer state entries, 54 real midpoint rows with
742 checks, no overlay, stable hashes) all reproduce. Two qualifications:

1. This gate cannot and does not authorize the probe or anything beyond it.
   The experiment manifest itself records `probe_authorized: false`,
   `training_authorized: false`, and ITERATION3.md requires a separate
   explicit authorization for `launch`.
2. "Ready for the probe" means the machinery is sound. The probe's own
   outcome is unknown by design: the previous frozen probe attempt
   (m4b-v2-repair-integration-20261203.md) stopped at 424/512 decisions,
   exit 76, and docs/STATUS.md still lists the 512-decision probe and
   constant-control discrimination as refusing pre-training readiness. A
   legitimate probe gate failure remains possible (F2).

## What was verified (commands and outcomes)

Read-only transport chain, all reproduced from this machine:

- `git -C <shared-root> archive --format=tar 7dcc76e... > /tmp/review.tar`
  then `cmp` against `7dcc76e-frozen-dry/run/source.tar`: **byte-identical**
  (230,922,240 bytes; SHA-256 `d0ff76d23835f397644eda454e633829ab8ad522dad
  ca3819494ba3492616514`, equal to the ledger's `archive_sha256`).
- `git rev-parse 7dcc76e^{tree}` = `18247a26...` matches the ledger;
  `git ls-tree --full-tree -r 7dcc76e` = 2418 entries = ledger `file_count`.
- Independent re-extraction: tar extracted into a throwaway git repo at
  `/tmp/rs-scratch-review`, `git add -A && git commit` produced tree
  `18247a26f891e02edb35e7774ecf2e7dc23ae616` again (exact).
- `frozen_source.verify(ledger["source"])` (run from my private code copy,
  read-only): PASS. `bind_child(run/source, source.tar, sha, commit)`: PASS,
  file_count 2418. The extracted snapshot equals the archive; the only
  extra paths are below the allowed `work/` prefix (the child's private
  Godot lock), so **no overlay**.
- Matrix document records `source_overlay_dirty: []`,
  `source_tree_clean: true`, `source_archive_sha256` = the same archive
  hash: the 54 matrix rows ran from the same frozen bytes, not a working
  tree.
- Ledger-internal hashes recomputed and equal: `dry_run.json`
  `40dfda37...`, `dry-run.log` `77d51635...`, midpoint matrix
  `e1d2fc6b...`, experiment manifest file `34fe6a9e...` and canonical
  self-hash `4d63e4f8...`, validation manifest self-hash `3834fec9...` and
  file `592d05d9...` (the latter two also cross-checked against the matrix
  document and `VALIDATION_MANIFEST_SHA256`). **Stable hashes confirmed.**
- My private plain archive equals the frozen archive file-for-file
  (`tree_failures` clean except `__pycache__` created by my own imports).
- Dry-run document: `pass: true`, `failures: []`, exit 0,
  `consumed_decisions: 8` (surge 4 + switch 4), `optimized_decisions: 0`,
  `checks.optimizer_state_entries: 0`, `no_optimization: true`,
  `check_only: true`, `m4b_acceptance_claim: false`, export parity
  2.65e-06 <= 1e-4, 3 resets / 2 real episodes, no step terminated or
  truncated, per-step reward and decode revisions correct.
- Midpoint matrix: 54 rows (27 surge + 27 switch), `checks: 742`,
  `checks_failed: 0`, `pass: true`, `personality_valid` on all 54 rows
  (the R3 regression assertion), engine `4.7.2-stable (official)`, bridge
  protocol `roadstorm.training_bridge.v1`, 12 requests, network listener
  false.
- Deadlines: ledger `launch_unix` = run start, `dry_run_unix` = start +
  1200 s (DRY_RUN_MINUTES 20); child `--deadline-unix` = phase deadline -
  15 s (CHILD_SUMMARY_MARGIN_SECONDS); `run_phase` SIGTERMs at the phase
  deadline and SIGKILLs after a 15 s grace. Evaluation budget 600 s,
  charged 79.4 s.
- Harmless tests in a private scratch git checkout of the frozen tree
  (venv `work/learning-venv`, no Godot launched):
  `python -m unittest test_frozen_source test_curriculum test_intent_decode
  test_training_callbacks test_training_orchestration` -> 76 tests OK;
  `test_ppo test_pilot` -> 14 tests OK. Running the same suite from the
  non-git plain archive gives 3 environment-artifact failures (nested git
  discovery, missing `work/tmp`); they vanish in a real checkout (F6).

## Gate semantics (pre-training) as implemented

- Dry-run hard requirements: real resets until both style one-hots appear
  (obs[60:62]), scenario seeds within the committed train seeds and
  distinct from the run seed, per-step reward/decode revisions, both styles
  within 8 resets, optimizer state unchanged, BC transfer pinned to
  `131ecf06...`, export parity, and all 54 midpoint rows
  `personality_valid`. Untrained-actor matrix gate outcomes are recorded,
  not required to pass.
- Curriculum requires a passing v2 probe record from the same source commit
  with the pinned BC actor (`load_probe_record`), one Classic mode per
  final matrix, and a seed passes only at exactly 8,192 optimized decisions
  with a validated actor whose checkpoint still matches the live policy
  (`_verify_completed_seed`).
- Launch (`iteration3.py launch`) requires an explicit `--authorization`,
  imports check-only ledgers as consumption, enforces absolute deadlines,
  the 30-minute shared evaluation cap with `--prior-evaluation-seconds`,
  and records the section 9.2 operator decision before seed 1812. Selection
  is validation-only with hard gates, actor/checkpoint/matrix hash
  binding, and a written receipt.
- R1-R13 spot checks in code: R1 reset one-hot asserted; R2
  `policy_action` unpacks all three `forward()` outputs; R3 integer
  personality comparison enforced by the 54-row requirement; R4
  no-progress window capped at 10 x -0.02 = -0.20 in
  `race_training_bridge.gd`; R5/R6 checkpoint/selection binding present;
  R7 ledger, deadlines and budget enforced; R8 scenario-seed check in the
  dry run; R10 reward-component contract via staged fault tests; R12
  frozen binding plus documented procedure in ITERATION3.md; R13
  re-baseline document exists (162 rows, 275 s, seeds 2202/3303/6606).

## Ranked findings

1. **F1 (moderate; evidence staleness, not a probe blocker).** The 162-row
   re-baseline (R13, prerequisite 2) ran at `d508477` with bridge
   `8810afd0...` and simulation `8153f9e8...`. At `7dcc76e` those files
   hash `0d8e9221...` and `187bb375...`: `489e5ac` ("Correct race progress
   and repair the learning bridge") plus later race commits changed them.
   The re-baseline's finish/recovery rates and its 275 s are therefore not
   measured on the frozen bytes that the probe and any later launch would
   use. ITERATION3.md precondition 2 does not require a same-commit
   re-baseline, but the launch evaluation projection (1430.6 s + 275 s
   prior = 1705.5 s against the 1800 s cap, about 5% margin) rests partly
   on those numbers. Recommendation: refresh or explicitly re-validate the
   re-baseline at the frozen commit, or record the staleness as an
   accepted risk, before any launch decision.
2. **F2 (observation; expected probe risk).** The dry run proves only four
   decisions per style, none terminated, rewards positive. The probe gate
   (at least six of eight 64-decision episodes completed) remains unproven,
   and the last frozen probe attempt failed it (424/512, exit 76). The
   pipeline is ready; the probe may still legitimately fail, which is a
   probe outcome, not a pipeline defect.
3. **F3 (minor; projection margin).** The dry-run ledger's indicative
   projection uses the v1 historical rate 2.119 s/row while the measured
   in-process rate was 1.47 s/row, and it was computed with
   prior_evaluation_seconds 0.0. The real launch must add the re-baseline
   seconds. Conservative, but the margin is thin and the documented
   residual uncertainties (full-episode length, slower learned style,
   optimizer time unmeasured) all push the same direction.
4. **F4 (minor; naming).** In a check-only ledger, `deadlines.launch_unix`
   records the dry-run start. A reader could mistake it for a launch
   deadline; launch ledgers use `iteration_unix`. Cosmetic, no behavioral
   effect found.
5. **F5 (minor; hygiene, verified benign).** `run/source/work/agents/
   coordinator/godot-test.lock` persists in the frozen snapshot: the
   child's snapshot-private lock, allowed by the `work` extra prefix. The
   orchestrator separately holds the shared machine lock during the run,
   so the double-lock design holds; no cross-agent interference is
   possible from the private lock.
6. **F6 (informational; test environment).** The pure-Python suites assume
   ROOT is a real git checkout. From this plain archive three tests fail
   spuriously (nested git discovery and missing `work/tmp`); all 90 pass in
   a scratch checkout. Archive-based reviewers should reproduce in a git
   checkout before reporting failures.

## Constraints honored

No launch, probe, optimizer step, real holdout or training was run. The
other current reviewer was not read. No Git mutation: only `rev-parse`,
`archive`, `log`, `show`, `ls-tree`, `status` against the shared repo
(`GIT_OPTIONAL_LOCKS` unset but no writer invoked); the throwaway repo and
all scratch files lived under `/tmp` and were removed. Nothing was written
to the shared checkout; writes were `../review.md`, this directory's
private log, `__pycache__` in my own archive, and `/tmp`. No agents
spawned, no GUI, no installs, clones or distribution. Private log:
`../commands.log`.
