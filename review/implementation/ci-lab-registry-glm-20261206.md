<!-- GLM wrote this review to its console log instead of REVIEW.md; extracted verbatim from work/agents/ci-review-glm/run.log. -->
# Code review: tiered CI lab registry (job J14, `ci.sh labs`, `labs.list`)

## Scope verified

- `tools/ci/ci.sh` labs runner: `cmd_labs`, `ci_labs_select`, `ci_labs_env_push/pop`, `ci_labs_run_one`, `ci_labs_judge`, `ci_labs_proof`
- `tools/ci/labs.list` (214 entries: 109 fast, 81 extended, 11 quarantine, 13 desktop — counts confirmed by grep)
- `.github/workflows/ci.yml` (new `labs-extended` job, dispatch input, schedule gate), `tools/ci/README.md` labs section, worker logs under `work/agents/ci-registry/logs/`

## Findings

**1. Judge (pass/fail) — sound.** `ci_labs_judge` (ci.sh:1979) fails a run on any of: exit mismatch, engine-error lines in the log (expected-exit-0 entries only, deliberately, since a nonzero-exit probe may `push_error` on purpose), any Jolt physics warning, missing summary marker, and unaccepted warnings under `--strict-warnings`. Empty selection fails explicitly (ci.sh:1659). The runner proof has both a negative control (vacuous lab must fail) and a positive control (the same log must pass under its own marker), so a judge that fails everything also fails the command.

**2. Exit-code handling — correct, including signals.** 124 and >128 are classified `signal-or-timeout` and fail the run. `ci_run_godot` records `CI_LAST_EXIT` via `wait` (common.sh:453), and the watchdog/deferred-exit path is inherited unchanged from the existing runner.

**3. Isolation — adequate and honestly documented.** Each lab gets a private `TMPDIR`/`XDG_*` tree under `$CI_OUT/labs/<id>/`; the engine never writes the shared checkout. The macOS caveat (Godot ignores XDG, so local runs share `user://`) is stated in-source (ci.sh, labs block comment) and in the README, and the registry routes profile-dependent labs (`time_attack_race`, `career_race`) accordingly — quarantine/extended with documented evidence.

**4. Workflow — valid and correctly gated.** Push/PR runs execute everything they did before plus the fast-tier labs step; `checks`, `content-contracts`, `export-preparation` and `contract-suites` all carry `if: github.event_name != 'schedule'`, so a scheduled run executes only `labs-extended`. The quarantine leg cannot fail the workflow (`continue-on-error` per matrix leg), while the extended leg blocks. Job `timeout-minutes: 300` comfortably covers the extended tier (≈62 min locally, ×2.6 hosted worst case).

**5. README — accurate.** Tier table, judge contract, `desktop` being `--list`-only, and the macOS `user://` caveat all match the implementation.

**6. Minor (non-blocking).** `--tier fast fast` is accepted and deduplicates naturally via the per-line loop; harmless. `--registry` accepts any path, which is intended for local testing.

## Verdict

**VERDICT: PASS** — no important findings; the judge cannot pass a failing lab and the tiering matches the recorded evidence.
