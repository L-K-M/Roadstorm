# Scoped recheck: release-resume-learning-env (learning-env.patch)

Reviewer route: Command Code `stealth/glyph-cluster:free`.

## Scope / constraints

- Reviewed only `work/agents/release-resume-learning-env/` candidate artifacts (`learning-env.patch`, `REPORT.md`, `task.md`, `evidence/`, patched snapshot `patch-check-final-r2/`) and compared against prior reviews `work/agents/release-resume-learning-review-glyph/REVIEW.md` and `work/agents/release-resume-learning-review-mistral/REVIEW.md`.
- No shared-source edits, no `HOME` reassignment, no Git mutations, no subagents. This review is written only under `work/agents/release-resume-learning-recheck-glyph/`.

## Patch identity / reproduced checks

- `learning-env.patch` SHA-256: `7b4146ed7f03232ab2b48a2f7ec050984049d23e6496d84dd524dbdc83b9e514` (matches candidate report).
- Patch applies cleanly to current `HEAD` (`git apply --check` exit 0).
- `python3 -m py_compile` on patched `tools/learning_toolchain/audit_environment.py` and `test_audit_environment.py`: OK.
- Patched auditor tests: `python3 -m unittest discover -s .../patch-check-final-r2/tools/learning_toolchain -p 'test_audit_environment.py' -v` -> `Ran 11 tests ... OK`.
- Patched `verify.py` offline from the patched snapshot: `PASS: offline pin structure, 5 exact versions and HTTPS provenance` (exit 0).
- Candidate evidence hashes reproduced from files present: `source-186ac92.tar` `4292c2c1...a14cda92`, `environment-audit-final/audit.json` `39c3add8...19b2f73a`, `environment-audit-final/NOTICES.md` `97c2fa22...33f3430`.

Not independently rerun (candidate-reported): full venv audit command execution, `uv pip install --offline --dry-run --require-hashes`, `verify.py --remote` live PyPI check, existing 14/14 pilot/PPO tests, remote PyPI metadata audit pass. I did inspect the saved `audit.json`/`NOTICES.md`/`commands.md` and the patched code/tests.

## Comparison with prior reviews

Prior glyph/mistral findings are materially addressed in this candidate:

- The concrete hypothetical production matrix is removed. `docs/evidence/m4b-environment-prerequisites-20261204.md` now marks machine/probe/worker/thread/memory/seeds/per-seed caps/evaluation caps/hash bindings as `PLACEHOLDER`, requires a real final-backend throughput/machine probe, and states no fourth pilot iteration / no execution-ready preregistration.
- Entry evidence now names the previously missing OI-06/production gates: J24/J38 backend+bridge parity (12 logical ticks/nonterminal decision), starter-handling freeze, 20k+ legal v2 demos with disjoint splits, interpreter reconciliation/signature review/`environment.json` refresh, Gymnasium checker rebinding, bounded SB3/PPO smoke rebinding, notice reconciliation, constant/unsafe controls + no-optimization probe, and existing-plan independent technical reviews.
- `provenance/DEPENDENCIES.md` stale pin status/hash is fixed to `development_only_resolved_interpreter_reconciliation_required` / `244948d7...c6d8f67c`, matching patched `pin.json`.
- Auditor robustness nits reported by review are fixed and covered by tests: corrupt RECORD size is recorded (`invalid recorded size`) instead of raising; file/non-empty `--output` is rejected cleanly; missing source inputs are listed as a clean error.

## Findings

### 1. Low — worksheet overstates "no additional user approval" as a policy statement

The worksheet and pin/README/audit limitation text say the user's existing plan authorization covers training within declared caps and that the record "requests no additional user approval" / "this is a technical evidence gate, not an additional approval request". That is directionally consistent with the task instruction given for this recheck, but it is broader than the evidence supports as a standing project policy. The same document still correctly lists unresolved technical gates (OI-06 reconciliation, signature review where available, checker/smoke rebinding, backend/contact/handling verification, measurement-derived preregistration, independent technical reviews). Keep the "technical gates remain" wording dominant; avoid implying those gates can be skipped because training was generally authorized.

### 2. Low — audit evidence is honest but still not full OI-06 closure / production preregistration

The saved audit (`status=pass_with_limitations`, 25 packages, 0 failures, 10 warnings) supports the narrow claims: lock/install/RECORD hash checks passed (18,207 hashed entries, 25 unhashed RECORD rows, 0 missing/mismatched/unsafe), interpreter is 3.11.18 vs intended 3.11.9 (`pin_matches=false`), PyPI metadata matched for all 25 selected artifacts, notices were copied, and the four model artifacts bind checksums but carry stale/incomplete metadata warnings. It does not verify publisher signatures, wheel/interpreter bytes, or uv interpreter archive provenance; it also does not update stale `tools/learning_pilot/artifacts/environment.json` (it warns). The worksheet/report correctly leave OI-06 and M4B open and mark measurement-derived preregistration fields as placeholders. No misleading "closed/ready" claim found.

### 3. Low — dependency hash field remains machine-local evidence, not a portable environment proof

`pin.json` now records the local base-executable SHA-256 for CPython 3.11.18. This is useful for identifying the inspected environment but is not a publisher-authenticated interpreter artifact identity and will vary by installation. The file labels it as resolved-development evidence requiring reconciliation; this is acceptable if treated as local evidence only.

## Verdict

**No blocking regressions found in the revised candidate.** The prior medium preregistration/gate-list issue and the minor DEPENDENCIES/robustness issues are fixed. Remaining items are documented limitations/open OI-06 + production-prerequisite evidence, not claims of closure.
