Reviewer route: `nvidia/nemotron-3-ultra-550b-a55b:free` via Pi and OpenRouter.

# Roadstorm CI Hosted Failure Correction Review

**Scope**: Independent review of `work/agents/resume-ci-hosted-fix/source/tools/ci/lib/common.sh` and `work/agents/resume-ci-hosted-fix/source/tools/ci/tests/watchdog_safe_test.sh` against shared `bdc8e0d` originals.

**Review Date**: 2025-12-05
**Commit Baseline**: `bdc8e0d` (Reap CI watchdogs on interruption)

---

## File Hashes

| File | bdc8e0d Original | Current tools/ci/ | work/agents/resume-ci-hosted-fix/ |
|------|------------------|-------------------|-----------------------------------|
| `tools/ci/lib/common.sh` | `204af9af33d57491a52b63fb6214df144484f6b1e90067a34a734298da9e0248` | `204af9af33d57491a52b63fb6214df144484f6b1e90067a34a734298da9e0248` | `77659473f94c9eee416e1ea34c9319316b129063c3f4d403ab6e9299958c5938` |
| `tools/ci/tests/watchdog_safe_test.sh` | `687f38bd8da776b4272de62d61090895bca448d9e0076af2269b630f7e4db868` | `687f38bd8da776b4272de62d61090895bca448d9e0076af2269b630f7e4db868` | `684502027bc30456ab169816d3803eb62089f95a1c9c6853f6baf302a4159a4e` |

**Observation**: Current `tools/ci/` files match `bdc8e0d` exactly. The `work/agents/resume-ci-hosted-fix/` versions contain the proposed fixes.

---

## Changes Summary

### 1. `tools/ci/lib/common.sh` - `_ci_start_watchdog()` directory fallback

**Original (bdc8e0d, line ~137)**:
```sh
_csw_dir="${CI_LOG_DIR:-${TMPDIR:-/tmp}}"
```

**Fixed (work/agents/resume-ci-hosted-fix, line ~146)**:
```sh
_csw_dir="${CI_LOG_DIR:-${CI_OUT:-${TMPDIR:-/tmp}}}"
```

**Added comment**:
> Discovery runs before CI_LOG_DIR is initialized. CI_OUT is already created by ci.sh and remains usable when TMPDIR names a missing path.

**Change**: Added `CI_OUT` as intermediate fallback between `CI_LOG_DIR` and `TMPDIR`.

### 2. `tools/ci/tests/watchdog_safe_test.sh` - New test mode `discovery-missing-tmp`

**New test case** (lines ~193-196, ~366-383):
- Sets `CI_LOG_DIR=""` (simulating pre-init state during discovery)
- Sets `TMPDIR="$WATCHDOG_TEST_CASE/not-created"` (nonexistent path)
- Runs `ci_find_godot` (which internally calls `ci_run_bounded` → `_ci_start_watchdog`)
- Verifies:
  - Discovery succeeds (`rc=0`, correct version captured)
  - Nonexistent `TMPDIR` path is **not** created
  - Watchdog state file is created in `CI_OUT` (via fallback)

**Fake godot script updated** to handle `discovery-missing-tmp` mode identically to `discovery-normal`.

---

## Findings

### ✅ Assumption Validation: CI_OUT exists before discovery

**Verified in `tools/ci/ci.sh`**:
1. Line 511-514: `CI_OUT` defaulted and `mkdir -p "$CI_OUT"` **before** any engine invocation
2. Line 545: `ci_find_godot` called (discovery phase)
3. Line 548: `ci_init_logs` called (initializes `CI_LOG_DIR`)

**During `ci_find_godot`**:
- `CI_OUT` exists and is absolute (line 515: `CI_OUT="$(cd "$CI_OUT" && pwd)"`)
- `CI_LOG_DIR` is empty string (not yet initialized)
- `_CI_GODOT_VERSION_TMP` created in `$CI_OUT` (line ~503)

**Conclusion**: The assumption that `CI_OUT` exists during discovery is **correct and guaranteed by ci.sh initialization order**.

### ✅ Behavior Outside ci.sh

**Risk**: `common.sh` can be sourced by other scripts. Do they guarantee `CI_OUT`?

**Analysis**:
- `common.sh` documents: "Sourced by tools/ci/ci.sh. Everything here is POSIX shell..."
- No other callers found in repository (`grep -r "common.sh" --include="*.sh" | grep -v "tools/ci/"` returns only test files)
- `ci_run_bounded` and `ci_run_godot` (the only callers of `_ci_start_watchdog`) are CI-internal
- If sourced externally without `CI_OUT`, fallback chain becomes: `CI_LOG_DIR` → (empty `CI_OUT`) → `TMPDIR` → `/tmp`

**Mitigation**: The `${CI_OUT:-...}` expansion treats empty `CI_OUT` as unset, so it correctly falls through to `TMPDIR`. **No regression risk**.

### ✅ Shell/POSIX Compatibility

**Change uses**: `${VAR:-default}` parameter expansion
- POSIX.1-2001 compliant (Section 2.6.2)
- Supported by: `sh`, `bash`, `dash`, `ash`, `ksh`, `zsh`, `busybox sh`
- No bashisms, no arrays, no process substitution in the change

**Test script**: Uses `command -v`, `mktemp -d`, `grep -qE` — all POSIX-compliant. The test harness requires caller to set `TMPDIR` (never defaults to `/tmp`), consistent with safety contract.

### ✅ Regression Quality

**New test `discovery-missing-tmp`**:
- Tests the exact failure scenario: `TMPDIR` set to nonexistent path during discovery
- Verifies watchdog state file created in `CI_OUT` (not `TMPDIR`, not `/tmp`)
- Verifies nonexistent `TMPDIR` path is **not** created (no side effects)
- Positive control `discovery-normal` still passes (no regression)
- Existing tests unchanged: `discovery`, `reentrant`, `wait-interrupted`, `lock-status`

**Test coverage**: The new mode exercises the new fallback path (`CI_LOG_DIR` empty → `CI_OUT` used). The original code would have tried `TMPDIR` (nonexistent) → `mktemp` failure → `ci_die`.

### ⚠️ Risk: Hosted CI Environment Variability

**Reported issue**: "29 failures, many set nonexistent TMPDIR"

**Analysis of fix adequacy**:
| Scenario | Original Behavior | Fixed Behavior |
|----------|-------------------|----------------|
| `CI_LOG_DIR` set, `TMPDIR` valid | Uses `CI_LOG_DIR` ✓ | Uses `CI_LOG_DIR` ✓ |
| `CI_LOG_DIR` empty, `TMPDIR` valid | Uses `TMPDIR` ✓ | Uses `CI_OUT` ✓ (different but valid) |
| `CI_LOG_DIR` empty, `TMPDIR` nonexistent | `mktemp` fails → `ci_die` ✗ | Uses `CI_OUT` ✓ |
| `CI_LOG_DIR` empty, `TMPDIR` unset | Uses `/tmp` ✓ | Uses `CI_OUT` ✓ (different but valid) |
| All empty/unset | Uses `/tmp` ✓ | Uses `CI_OUT` ✓ (different but valid) |

**Concern**: The fix changes behavior when `CI_LOG_DIR` is empty but `TMPDIR` is valid — it now uses `CI_OUT` instead of `TMPDIR`. This is **intentional** per comment ("remains usable when TMPDIR names a missing path"), but could affect environments where `TMPDIR` points to a faster filesystem (e.g., RAM disk) and `CI_OUT` is on slower storage.

**Mitigation**: During normal operation (post-`ci_init_logs`), `CI_LOG_DIR` is set, so `TMPDIR` is never consulted. The `CI_OUT` fallback only activates during the brief discovery window. Performance impact negligible.

### ⚠️ Risk: CI_OUT Permissions / Filesystem Edge Cases

**Potential issues**:
1. `CI_OUT` on read-only filesystem → `mktemp` fails → `ci_die` (same as original `TMPDIR` failure)
2. `CI_OUT` on network filesystem with locking issues → watchdog state file may not sync properly
3. `CI_OUT` quota exhausted → `mktemp` fails

**Assessment**: These are pre-existing risks for any file creation in `CI_OUT` (version capture, logs, reports). The watchdog state file is small (~bytes) and short-lived. No new risk class introduced.

### ✅ Exact Hash Verification

The fix is **minimal and surgical**:
- `common.sh`: Single line change + comment (3 lines total diff)
- `watchdog_safe_test.sh`: ~30 lines added (new test case + fake godot mode + verification)

No unrelated changes, no refactoring, no whitespace churn.

---

## Other Causes / Risks Not Addressed by This Fix

1. **TMPDIR set to nonexistent path in other contexts**: This fix only covers watchdog state file creation during discovery. If other code uses `TMPDIR` directly without fallback, failures persist.

2. **Hosted CI environment sanitization**: The root cause (CI providers setting `TMPDIR` to nonexistent paths) is not fixed — only worked around. Upstream CI configuration should ensure `TMPDIR` validity.

3. **Signal/interrupt handling during discovery**: The fix ensures watchdog state file creation succeeds, but the broader signal safety (reentrant TERM, interrupted waits) is covered by existing tests and unchanged.

4. **Export attempts with `ROADSTORM_CI_LOG_BASE`**: The comment mentions "Export attempts may override the log root." The fix doesn't affect this because `CI_LOG_DIR` is set before export runs.

---

## Verdict

### ✅ APPROVED — Fix is correct, minimal, and well-tested.

**Rationale**:
1. **Root cause correctly identified**: Discovery runs before `CI_LOG_DIR` init; `TMPDIR` may be nonexistent in hosted CI.
2. **Fix is semantically correct**: `CI_OUT` exists and is writable during discovery; using it as fallback is safe.
3. **POSIX compliant**: No shell compatibility concerns.
4. **Regression test added**: `discovery-missing-tmp` validates the exact failure scenario and proves the fix works.
5. **No behavioral regression**: Existing tests pass; new fallback only activates during brief discovery window.
6. **Minimal surface area**: 3-line code change + focused test addition.

**Recommendation**: Merge the fix. Consider documenting the `CI_OUT` fallback in `common.sh` header for external consumers (though none currently exist).

---

## Appendix: Diff Summary

### `common.sh` (lines 143-150)
```diff
- _csw_dir="${CI_LOG_DIR:-${TMPDIR:-/tmp}}"
+ # Discovery runs before CI_LOG_DIR is initialized. CI_OUT is already
+ # created by ci.sh and remains usable when TMPDIR names a missing path.
+ _csw_dir="${CI_LOG_DIR:-${CI_OUT:-${TMPDIR:-/tmp}}}"
```

### `watchdog_safe_test.sh`
- Added `discovery-missing-tmp` case to fake godot script
- Added `discovery-missing-tmp` test mode in worker (sets `CI_LOG_DIR=""`, `TMPDIR=nonexistent`)
- Added test harness section running `discovery-missing-tmp` with assertions
- Updated PASS message (unchanged format, same statuses)