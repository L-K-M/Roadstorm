# Tiered CI lab registry (J14)

Date: 2026-12-06. Base: main `bfe2ee8`. Owner of the change: the J14 worker
(rounds 1 to 3), integrated by the coordinator.

## What changed

- `tools/ci/ci.sh labs --tier <t[,t]> [--list] [--filter] [--registry]` runs
  laboratories listed in `tools/ci/labs.list`. `ci.sh test` still discovers
  only `tests/` and `tools/smoke/`; most gameplay labs live elsewhere and
  were not run by CI before.
- `tools/ci/labs.list` has 219 entries: fast 111, extended 84, quarantine 11
  (each with its recorded failing checks), desktop 13 (listed, not run). A
  comment section lists unregistered labs and why.
- A lab passes only with its registered exit code, no engine error lines
  (for expected exit 0), no Jolt physics warning, and a log line matching
  its summary marker. An actual exit of 124 or above 128 always fails, and
  the registry rejects such expected exits. An empty selection fails, in
  run and list mode.
- Every lab gets its own `user://` through an `override.cfg` written into
  the scratch project copy (`use_custom_user_dir`,
  `custom_user_dir_name=roadstorm-ci-labs/<run>/<lab>`), removed after the
  lab. A pre-run probe proves two labs see distinct directories that differ
  from the default, and nothing runs if it fails. HOME is never changed.
  `labs --in-place` is refused, so the real checkout never receives an
  override. Measured on macOS; the Linux path is unverified until a hosted
  run.
- The runner checks itself on every run: a zero-checks lab, an exit-3 lab,
  a summary-then-hang lab and an engine-error lab must each be judged FAIL,
  with positive controls.
- `.github/workflows/ci.yml`: the fast tier is a step in `checks` on every
  push and pull request. A nightly schedule and a manual `extended_labs`
  input run `labs-extended` (extended leg blocking, quarantine leg
  `continue-on-error`). The nightly also runs every other job, so nothing is
  skipped silently. `tools/release_package/run_tests.sh` joins
  `contract-suites` and now runs Python with `-I -B`.

## Runs

| Run | Tree | Result |
| --- | --- | --- |
| Fast tier, worker | fa16ebb + r2 | 111/111, 226 s |
| Whole extended tier as one run, worker | fa16ebb + r2 | 83/83, 3848 s |
| Deliberate-failure registry, worker | 1a547df + r3 | exit 1, every self-check case correct |
| `ci.sh all`, coordinator | bfe2ee8 + r3 | PASS, tooling self-test 281/281, 23 test checks |
| Fast tier, coordinator | bfe2ee8 + r3 | 111/111, runner proof passed |
| `grip_drift_full` (added at integration), coordinator | bfe2ee8 + r3 | PASS, 1006 s |
| `ci.sh validate` after the coordinator edits below | bfe2ee8 + r3 + edits | PASS, self-test 281/281 |
| `labs --in-place --list`, coordinator | same | exit 2, no `override.cfg` left |

No `roadstorm-ci-labs` directory was left after any coordinator run. The
quarantine and desktop tiers were not rerun after round 2.

Hosted time is an estimate: the fast tier adds about 6 to 9 minutes to
`checks`, and the nightly extended leg about 2 to 3 hours against its
300-minute limit. No hosted lab run exists yet.

## Reviews

- Round 1: StepFun requested changes
  (`review/implementation/ci-lab-registry-step-20261206.md`): local macOS
  lab runs could delete or overwrite a real saved profile; a registered
  timeout or signal exit could pass; the release suite wrote bytecode into
  the checkout. GLM passed round 1 and missed all three
  (`review/implementation/ci-lab-registry-glm-20261206.md`, extracted from
  its console log because it did not fill its report file).
- Round 2 fixed all three. `ci.sh all` then failed in the coordinator's
  check: the worker had added a schedule condition to export-preparation,
  which tooling self-test case 173 forbids (a skipped export job is a silent
  green). StepFun's recheck
  (`review/implementation/ci-lab-registry-step-r2-20261206.md`) found that
  `labs --in-place` could leave `override.cfg` in the real checkout.
- Round 3 fixed both; StepFun approved with three minors
  (`review/implementation/ci-lab-registry-step-r3-20261206.md`).

Coordinator edits at integration: registered `grip_drift_full` (extended,
2400 s limit); bounded self-test case 173 to the export-preparation job so it
no longer depends on job order (N3; a mutation with `if: always()` on that
job is still caught); narrowed the `--in-place` comment (N1); and reworded
the hosted slowdown as measured on the existing tests, not on labs. Not
done: a direct regression case for the project-copy-equals-checkout guard
(N2), warning-branch proof cases (optional M7).

## First hosted runs

- `1f449f2` (run 47689495679): the per-lab `user://` probe passed on hosted
  ubuntu-latest (each lab's directory sat inside its private XDG data
  directory), so the Linux path is now verified there. The fast tier failed
  1 of 111: `race_start` asserted that no two AI share a finish tick, and on
  Linux x86-64 two Canyon AI finished on tick 6491, which macOS arm64 does
  not reproduce. Shared ticks are legal: RaceState ranks them by laps, next
  gate, progress and participant ID, and `tools/race_state_lab` checks the
  tie groups. `fc80a0e` makes the lab record shared ticks instead of failing
  (413 checks locally).
- `fc80a0e` (run 47692693541): every job passed. The fast tier passed
  111/111 in 5 min 24 s on the hosted runner, and the whole
  "import, validate, test" job took 19 min 50 s. The nightly extended tier
  has not run on a hosted runner yet.
