# Independent recheck: release-resume-learning-env revised patch

Reviewer route: Mistral Large 4 via Vibe (`mistral-large-4-0-3`).

- Reviewer directory: `work/agents/release-resume-learning-recheck-mistral/`
- Reviewed input: `work/agents/release-resume-learning-env/learning-env.patch`
- **Patch SHA-256 (recomputed): `7b4146ed7f03232ab2b48a2f7ec050984049d23e6496d84dd524dbdc83b9e514`** — matches the task and REPORT.md exactly.
- Original reviews compared against: `work/agents/release-resume-learning-review-glyph/REVIEW.md` (reviewed the earlier patch `7e80cab3...`) and `work/agents/release-resume-learning-review-mistral/REVIEW.md` (same earlier patch).
- Reviewed against shared HEAD `898b700ca0b87824e6f310ac099acf081d3a26c6` and the claimed input revision `186ac92aba82c85269b9857b8507a60661e203c8` (tree `3c596c156eaea25cf288d4e7b9a13e64d68579a4`).
- Scope kept: all writes confined to this directory (`scratch/` + this file + `recheck-commands.md`). Read-only use of the shared checkout (`git archive`/`git show`/`git rev-parse`/`git status`) and of the ignored `work/learning-venv`. No Git mutation, no worktree/branch, no agents, no paid services, no training. `git status --porcelain` was identical before and after (only the four pre-existing modified `provenance/` files). Full command log: `recheck-commands.md`.

## Verdict

All five scoped fix areas are verified as fixed, with the fixes reproduced by execution in this directory. No regressions and no inaccurate claims found. The revised patch resolves the actionable findings of both original reviews: glyph's medium finding (hypothetical seed/cap matrix presented as a ready preregistration, incomplete OI-06 gate list) and mistral's two minor findings (stale `DEPENDENCIES.md` pin row; unclean auditor failures on corrupt RECORD size, file-valued `--output`, missing `--source` inputs), while keeping the "no additional approval" framing accurate against the repo's own records.

## Patch identity and application

- `patch -p1 --dry-run` and apply both succeed on fresh `git archive` extractions of `186ac92` and of HEAD `898b700`; `git apply --check` also passes for HEAD. `git apply --stat`: 6 files, +1049/-19 — matches REPORT's "six files".
- Patched `186ac92` extraction is byte-identical (`diff -r` empty) to the agent's `source-186ac92/`.
- `source-186ac92.tar` SHA-256 `4292c2c16e03f0cc484e782ff5462b436f9ff1507fdf4c33fe3a7a70a14cda92` recomputed and matches REPORT/evidence doc; the tar is tree-identical to a fresh `git archive 186ac92` (2,838 files, matching the recorded `archive_files=2838 mismatches=0`).
- All six source-binding hashes in the new evidence doc match `git show 186ac92:<file>` (PLAN.md `27dffc14...`, docs/STATUS.md `cb1c1112...`, OPEN_ITEMS.md `493da67e...`, pin.json `7ef18e02...`, requirements.lock `e5ad78df...`, environment.json `ea287b09...`).

## Fix 1 — machine-measured preregistration (glyph finding 1): VERIFIED FIXED

- The hypothetical values are gone: grep over the whole patch finds no `2711/2712/2713`, no `500,000`, no `16 h` per-seed caps. The only allocation figures remaining are the existing plan caps (`<=48 machine-hours / 192 core-hours`, one diagnosed revision round), which restate `docs/OPPONENT_AI.md:98-100` exactly.
- The worksheet's "Measurement-derived placeholders" table marks all ten measurement-dependent fields `PLACEHOLDER` (machine ID/OS/CPU/memory; throughput probe recording decisions/s, ticks/s, peak RSS, episode timing; worker count from measured 1/2/4 within the four-worker ceiling; torch threads; trainer/Godot memory limits derived from measured peak RSS with enforcement to be implemented; three fresh seeds with disjointness proof; per-seed decision and wall caps derived from measured throughput; evaluation rows/wall; hash bindings), and states explicitly that the earlier hypothetical choices were removed because the existing plan requires them to come from measured throughput and the actual machine. This is exactly the preregistration `docs/OPPONENT_AI.md:100` requires ("preregister the actual machine, worker/thread/memory limits and three-seed matrix from measured throughput ... per-seed step/wall caps").
- The worksheet is labeled "not execution-ready" and "does not create a fourth pilot iteration"; selection/evaluation rules (validation-only, fresh final holdout after freeze, holdout demotion, M8.1 freeze) remain consistent with PLAN.md/OPPONENT_AI.md.

## Fix 2 — no additional approval: VERIFIED, CLAIMS ACCURATE

- pin.json `install_policy` and the evidence doc ("this record requests no additional user approval"; limitations: "technical evidence gaps, not requests for additional user approval") state that the user's existing plan authorization covers training within the declared caps and that the remaining items are technical evidence gates, not approval requests.
- Cross-checked against repo records: this does not drop any real gate — the worksheet's entry-evidence item 5 still requires "the existing plan's independent technical reviews ... for the frozen candidate" (AGENTS.md two independent checkpoint reviews; J38 "both pre-training reviews" in `docs/evidence/race-physics-backend-decision-20261203.md:46`), and the twelve-60 Hz-ticks-per-nonterminal-decision gate matches `docs/OPPONENT_AI.md:76`. No approval was invented and none was silently removed.

## Fix 3 — OI-06 prerequisites (glyph finding 1, gate-list completeness): VERIFIED FIXED

- Worksheet "Technical entry evidence" item 4 now enumerates: exact CPython 3.11.9 or a technically reviewed 3.11.18 reconciliation with the exact uv artifact URL/digest/signature status; publisher-signature review where available for direct and transitive artifacts (recording unavailable signatures explicitly); `environment.json` refresh that removes stale checker/smoke residue only by linking current evidence while keeping genuinely open items visible; rebinding of the Gymnasium checker and of a bounded SB3/PPO smoke to the final environment/lock/backend; and notice-text reconciliation for any distribution.
- This covers all five OI-06 close conditions in `provenance/OPEN_ITEMS.md` (line 43: publisher-signature review where available, interpreter decision, copied notices, three-seed preregistration, refreshed environment record) plus the checker/smoke rebinding. `pin.json` `resolved_environment` now records `gymnasium_checker`, `bounded_sb3_ppo_smoke`, `environment_record_refresh` and `notice_texts` statuses, and `DEPENDENCIES.md` D11/OI-06 prose was updated to match. Nothing is marked closed; OI-06 and M4B remain open, as claimed.

## Fix 4 — DEPENDENCIES pin hash (mistral finding 1): VERIFIED FIXED

- The patch updates `provenance/DEPENDENCIES.md:103` to the new status `development_only_resolved_interpreter_reconciliation_required` and SHA-256 `244948d76510e6bd934e7c57e87eb23d95d723a0209eb9d0398671f2c6d8f67c`.
- I applied the patch and recomputed: patched `tools/learning_toolchain/pin.json` SHA-256 = `244948d76510e6bd934e7c57e87eb23d95d723a0209eb9d0398671f2c6d8f67c` — exact match, on both the `186ac92` and HEAD extractions. The old hash `7ef18e02...` was confirmed as the pre-patch pin at both revisions, and the evidence doc records both old and new hashes. The stale-row finding is resolved.

## Fix 5 — malformed RECORD size and output/source handling (mistral finding 2): VERIFIED FIXED, ALL REPRODUCED CLEAN

- Corrupt RECORD size: direct repro with a RECORD row `payload.txt,sha256=...,not-an-int` now returns `mismatches: [{"reason": "invalid recorded size", "expected": "not-an-int"}]` with no `ValueError` (previously raised, per `review-fixes.log`). Covered by new test `test_record_verification_reports_invalid_size_without_raising`.
- File-valued `--output`: `--output <existing file>` now exits 1 with `--output must be a directory` (previously `NotADirectoryError` traceback); no output dir is created. Covered by `test_output_directory_guard_refuses_files_and_nonempty_directories`.
- Missing `--source` inputs: run against an empty source dir exits 1 with `missing source inputs:` followed by all ten relative paths (previously `FileNotFoundError` traceback). `main()` wraps `require_source_inputs` in `SystemExit`; covered by `test_source_input_guard_lists_missing_files`.
- The other `main()` guards were re-verified live: non-venv invocation -> "run this audit inside the isolated learning venv" rc=1; mismatched `--venv` -> rc=1 clean message; both create nothing.
- Test suite grew from 7 to 11 tests; I ran it on the patched tree with system Python 3.15.2: `Ran 11 tests ... OK`, matching REPORT's 11/11 claim. `py_compile` clean on both new files.

## Tests run in this directory (all under `scratch/`)

- `python3 -m unittest discover -s tools/learning_toolchain -p 'test_audit_environment.py'` on patched `186ac92`: 11/11 OK.
- `verify.py` (offline) on the patched pin: `PASS: offline pin structure, 5 exact versions and HTTPS provenance`, rc=0 — schema and 5-package inventory preserved, no regression in the only code consumer of `pin.json`.
- `verify.py --venv work/learning-venv` with the venv python: `FAIL: Python installed 3.11.18, expected 3.11.9`, rc=1 — the expected refusal, reproduced.
- Full offline audit against the real venv (`audit_environment.py --source . --venv work/learning-venv --output scratch/audit-run-offline`): `pass_with_limitations: 25 packages, 4 model artifacts, 0 failures, 10 warnings`, rc=0. RECORD totals exactly 18,207 checked / 25 unhashed / 0 missing / 0 mismatched / 0 unsafe; 39 notice files (38 package + CPython); interpreter 3.11.18, executable SHA-256 `2dbdd6e2...`, `pin_matches: false`; all four actors (bc/ppo/surge/switch) `checksum_matches` and `card_model_matches` true. Status, all 10 warning strings, `inputs_sha256` and per-package RECORD counts are identical to the agent's `evidence/environment-audit-final/audit.json` (whose SHA-256 `39c3add8...` matches REPORT.md).
- Full `--remote` audit into `scratch/audit-run-remote`: same status, 0 failures; all 25 packages' PyPI filename/URL/SHA-256 matched and none yanked — matches the REPORT claim.
- Existing non-training pilot tests on the patched HEAD tree with the venv python: `test_pilot.py` 8/8 OK, `test_ppo.py` 6/6 OK — 14/14, matching REPORT.

## Regressions and claim accuracy

- No regressions found. The patch touches only `tools/learning_toolchain/{pin.json,README.md,audit_environment.py,test_audit_environment.py}`, `provenance/DEPENDENCIES.md`, and the new `docs/evidence/m4b-environment-prerequisites-20261204.md`. `tools/ci/ci.sh` does not reference the learning toolchain; `fixtures/`, `schemas/`, `tools/export_smoke`, `tools/demonstration_lab` do not reference the pin status or old hash (the only hit is a stale `tools/ci/out/` scratch copy, not a contract). No Godot/scene/CI/export code is touched.
- REPORT.md quantitative claims all reproduced: patch SHA `7b4146ed...`, final audit SHA `39c3add8...`, tar SHA `4292c2c1...`, patched pin SHA `244948d7...`, 11/11 new tests, 14/14 pilot tests, 18,207/25 RECORD totals, 25 packages, 4 model bindings, 38+1 notice files, wheel filename/SHA-256 table matches `tools/learning_pilot/artifacts/environment.json`, and the stale `oi06_remaining` in `environment.json` is as described. REPORT's honesty labeling fix is present: external command results (lock dry-run, `verify.py`, PyPI) are explicitly marked as separate command results in `evidence/commands.md`, not auditor outputs.
- The auditor remains read-only and defensive: writes only under a new/empty `--output`, refuses non-venv/mismatched-venv, rejects absolute/escaping RECORD paths, `--remote` only GETs PyPI JSON metadata. No secrets, installs, or training anywhere in the patch.

## Residual minor notes (non-blocking, unchanged from the original reviews)

1. Glyph's low finding 3 stands by design: `pin.json` still carries the machine-specific `resolved_environment` block (local executable/license SHA-256). It is now clearly labeled, hash-recorded in `DEPENDENCIES.md`, and will stale as environments change — a maintenance note, not a defect.
2. Glyph's low finding 2 wording risk is mitigated (REPORT labels external command claims); the auditor still conservatively fails a distribution with no copied license text, and remote checks still authenticate registry JSON, not publisher signatures or wheel bytes. The patch discloses both.
3. The README edit drops one sentence ("A future operator must resolve platform-specific artifacts ... freeze the full transitive lock before installing"); equivalent guidance remains in pin.json's `install_policy`, `verify.py`'s own text, and the hash-locked `requirements.lock`. Doc-only nuance, not a defect.

## Limitations of this recheck

- Environment verification ran on this Mac's `work/learning-venv` (CPython 3.11.18, macOS arm64) only.
- Publisher signatures and the exact uv interpreter archive URL/digest remain unverified, as the patch itself states.
- Large scratch source trees were pruned after verification; audit outputs are kept in `scratch/audit-run-offline/` and `scratch/audit-run-remote/`, commands in `recheck-commands.md`.
