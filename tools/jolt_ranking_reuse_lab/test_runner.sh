#!/usr/bin/env bash
# Bounded fake-engine regression tests for run_validation.sh.
#
# These tests never invoke the real Godot binary. They exercise the runner's
# private-directory, version, and signal/cleanup safety gates with a small fake
# engine and a minimal source snapshot. The test root is task-private; this
# script does not use /tmp and does not set HOME or CODEX_HOME.
set -uo pipefail
umask 077

SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
SOURCE="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)"
if [[ ! -f "$SOURCE/project.godot" ]]; then
  echo "error: project source not found: $SOURCE" >&2
  exit 2
fi
RUNNER_UNDER_TEST="${JOLT_RANKING_RUNNER:-$SCRIPT_DIR/run_validation.sh}"
if [[ ! -f "$RUNNER_UNDER_TEST" ]]; then
  echo "error: runner under test not found: $RUNNER_UNDER_TEST" >&2
  exit 2
fi
RUNNER_UNDER_TEST="$(CDPATH= cd -- "$(dirname -- "$RUNNER_UNDER_TEST")" && pwd -P)/$(basename -- "$RUNNER_UNDER_TEST")"
EXPECTED_VERSION='4.7.2.stable.official.ed1daf0bf'
PROBE_TIMEOUT="${JOLT_RANKING_FAKE_PROBE_TIMEOUT:-6}"
VERSION_TIMEOUT_SECONDS="${JOLT_RANKING_FAKE_VERSION_TIMEOUT:-1}"

TEST_PARENT="${JOLT_RANKING_TEST_PARENT:-}"
if [[ "$TEST_PARENT" != /* || ! -d "$TEST_PARENT" || -L "$TEST_PARENT" || ! -w "$TEST_PARENT" ]]; then
  echo "error: JOLT_RANKING_TEST_PARENT must name an existing writable absolute directory" >&2
  exit 2
fi
TEST_PARENT="$(CDPATH= cd -- "$TEST_PARENT" && pwd -P)"
case "$TEST_PARENT" in
  /|/tmp|/private/tmp|/var/tmp|/private/var/tmp|"$SOURCE"|"$SOURCE"/*)
    echo "error: unsafe test parent: $TEST_PARENT" >&2
    exit 2
    ;;
esac
ROOT="$(mktemp -d "$TEST_PARENT/jolt-ranking-fake-tests.XXXXXXXX")" || {
  echo "error: cannot create private test root below: $TEST_PARENT" >&2
  exit 2
}
chmod 700 "$ROOT"
mkdir -p "$ROOT"/{tmp,data,config,cache}
export TMPDIR="$ROOT/tmp"
export XDG_DATA_HOME="$ROOT/data"
export XDG_CONFIG_HOME="$ROOT/config"
export XDG_CACHE_HOME="$ROOT/cache"

PASS=0
FAIL=0
KEEP_TEST_ROOT="${KEEP_TEST_ROOT:-0}"

cleanup_root() {
  if [[ "$KEEP_TEST_ROOT" == 1 ]]; then
    echo "TEST_ROOT_KEPT=$ROOT" >&2
    return
  fi
  chmod -R u+rwX "$ROOT" 2>/dev/null || true
  rm -rf -- "$ROOT" || true
}
trap cleanup_root EXIT

pass() {
  PASS=$((PASS + 1))
  printf 'PASS: %s\n' "$*"
}

fail() {
  FAIL=$((FAIL + 1))
  printf 'FAIL: %s\n' "$*" >&2
}

sha256() {
  shasum -a 256 "$1" | awk '{print $1}'
}

# Guard the real checkout: the fake tests may mutate only their own scratch
# copies. These hashes are captured before any scenario and rechecked at exit.
ACTUAL_SOURCE_RELS=(
  src/race/race_jolt_backend.gd
  src/race/race_simulation.gd
  tools/jolt_ranking_reuse_lab/jolt_ranking_reuse_lab.gd
  tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd
)
ACTUAL_SOURCE_HASHES=()
for rel in "${ACTUAL_SOURCE_RELS[@]}"; do
  if [[ ! -f "$SOURCE/$rel" ]]; then
    echo "error: actual source file not found: $SOURCE/$rel" >&2
    exit 2
  fi
  ACTUAL_SOURCE_HASHES+=("$(sha256 "$SOURCE/$rel")")
done

mtime_ns() {
  python3 -c 'import os, sys; print(os.stat(sys.argv[1]).st_mtime_ns)' "$1"
}

# PID files are evidence only. Cleanup never signals them; fake hangs
# self-expire within two seconds.

probe_runner() {
  # subprocess.run kills only its direct, unreaped child on probe timeout;
  # unlike external timeout(1), it never signals a process group.
  python3 - "$PROBE_TIMEOUT" "$@" <<'PY'
import subprocess
import sys
try:
    raise SystemExit(subprocess.run(sys.argv[2:], timeout=float(sys.argv[1])).returncode)
except subprocess.TimeoutExpired:
    raise SystemExit(124)
PY
}

wait_done_marker() {
  local marker="$1"
  local i
  for i in {1..50}; do
    [[ -e "$marker" ]] && return 0
    sleep 0.1
  done
  return 1
}

make_fake_source() {
  local dest="$1"
  mkdir -p "$dest"/{src/race,scenes,assets,content,tools/jolt_ranking_reuse_lab}
  cp "$SOURCE/project.godot" "$dest/project.godot"
  cp "$SOURCE/src/race/race_jolt_backend.gd" "$dest/src/race/race_jolt_backend.gd"
  cp "$SOURCE/src/race/race_simulation.gd" "$dest/src/race/race_simulation.gd"
  cp "$SOURCE/tools/jolt_ranking_reuse_lab/overlay.py" \
    "$dest/tools/jolt_ranking_reuse_lab/overlay.py"
  cp "$SOURCE/tools/jolt_ranking_reuse_lab/jolt_ranking_reuse_lab.gd" \
    "$dest/tools/jolt_ranking_reuse_lab/jolt_ranking_reuse_lab.gd"
  cp "$SOURCE/tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd" \
    "$dest/tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd"
  cp "$RUNNER_UNDER_TEST" "$dest/tools/jolt_ranking_reuse_lab/run_validation.sh"
  cp "$SCRIPT_DIR/supervised_run.py" "$dest/tools/jolt_ranking_reuse_lab/supervised_run.py"
  cp "$SCRIPT_DIR/launch_race_supervisor.py" "$dest/tools/jolt_ranking_reuse_lab/launch_race_supervisor.py"
  chmod 755 "$dest/tools/jolt_ranking_reuse_lab/run_validation.sh"
}

make_fake_engine() {
  local dest="$1"
  cp "$SCRIPT_DIR/fake_engine.sh" "$dest"
  chmod 755 "$dest"
}

# Build a legacy-equivalent runner from the fixed runner by replacing only the
# new fail-closed binding functions with the old print-only behavior. This lets
# the regression test demonstrate that the old runner wrongly reported success
# on a mutated source/stage without keeping a second production runner.
make_legacy_runner() {
  local dest="$1"
  cp "$RUNNER_UNDER_TEST" "$dest"
  chmod 755 "$dest"
  python3 - "$dest" <<'PY'
import pathlib
import re
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")


def replace_func(name, body):
    global text
    pattern = re.compile(r"^" + re.escape(name) + r"\(\) \{\n.*?^\}\n", re.M | re.S)
    text, count = pattern.subn(name + "() {\n" + body + "}\n", text, count=1)
    if count != 1:
        raise SystemExit("legacy fixture: function not found: " + name)


replace_func(
    "freeze_source_binding",
    '''  local rel
  for rel in "${PRODUCTION_RELS[@]}"; do
    echo "PRODUCTION_SHA256 $(basename "$rel" .gd)=$(sha256 "$SOURCE/$rel")"
  done
''',
)
replace_func("verify_stage_binding", "  :\n")
replace_func(
    "verify_overlay_binding",
    '''  local variant rel base
  for variant in instrumented baseline; do
    for rel in "${PRODUCTION_RELS[@]}"; do
      base="${rel##*/}"
      base="${base%.gd}"
      echo "OVERLAY_SHA256 ${variant}_${base}=$(sha256 "$PRIVATE/$variant/$rel")"
    done
  done
''',
)
replace_func(
    "verify_source_after_binding",
    '''  local rel
  for rel in "${PRODUCTION_RELS[@]}"; do
    echo "PRODUCTION_AFTER_SHA256 $(basename "$rel" .gd)=$(sha256 "$SOURCE/$rel")"
  done
''',
)

path.write_text(text, encoding="utf-8")
PY
}

# Build two disposable launch-race fixtures. Both pause after the async launch
# and before $! is assigned. The test owns the runner as a direct child, sends
# one signal only while that pause is active, and then releases the assignment.
make_launch_race_runner() {
  local dest="$1"
  local mode="$2"
  cp "$RUNNER_UNDER_TEST" "$dest"
  chmod 755 "$dest"
  python3 - "$dest" "$mode" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
mode = sys.argv[2]
text = path.read_text(encoding="utf-8")
old = r'''  LAUNCH_CRITICAL=1
  "$PYTHON" "$SOURCE/tools/jolt_ranking_reuse_lab/supervised_run.py" \
    --timeout "$GODOT_TIMEOUT_SECONDS" --lock "$LOCK" \
    --control-fd 3 "$@" &
  SUPERVISOR_PID=$!
  LAUNCH_CRITICAL=0
  finish_pending_signal
'''
command = r'''  "$PYTHON" "$SOURCE/tools/jolt_ranking_reuse_lab/supervised_run.py" \
    --timeout "$GODOT_TIMEOUT_SECONDS" --lock "$LOCK" \
    --control-fd 3 "$@" &
'''
hook = r'''  if [[ -n "${JOLT_RANKING_TEST_RACE_FIFO:-}" ]]; then
    exec 4<>"$JOLT_RANKING_TEST_RACE_FIFO"
    : > "$JOLT_RANKING_TEST_RACE_READY"
    IFS= read -r -u 4 _ || true
    exec 4>&-
  fi
'''
if mode == "prior":
    new = command + hook + '''  SUPERVISOR_PID=$!
'''
elif mode == "fixed":
    new = '''  LAUNCH_CRITICAL=1
''' + command + hook + '''  SUPERVISOR_PID=$!
  LAUNCH_CRITICAL=0
  finish_pending_signal
'''
else:
    raise SystemExit("unknown launch-race fixture mode: " + mode)
if text.count(old) != 1:
    raise SystemExit("launch-race fixture: fixed launch block not found exactly once")
text = text.replace(old, new, 1)

trap_needle = "defer_signal() {\n"
trap_marker = r'''defer_signal() {
  if [[ -n "${JOLT_RANKING_TEST_TRAP_MARKER:-}" ]]; then
    : > "$JOLT_RANKING_TEST_TRAP_MARKER"
  fi
'''
if text.count(trap_needle) != 1:
    raise SystemExit("launch-race fixture: defer_signal not found exactly once")
text = text.replace(trap_needle, trap_marker, 1)
path.write_text(text, encoding="utf-8")
PY
}

run_runner() {
  local parent="$1"
  local fake="$2"
  local fake_source="$3"
  local out="$4"
  shift 4
  JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    "$@" >"$out" 2>&1
}

test_existing_sentinel_unchanged() {
  local root="$ROOT/sentinel"
  local parent="$root/parent"
  local sentinel="$parent/godot-test.lock"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$parent" "$root/bin"
  printf 'sentinel-content\n' > "$sentinel"
  local before_hash before_mtime rc
  before_hash="$(sha256 "$sentinel")"
  before_mtime="$(mtime_ns "$sentinel")"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  run_runner "$parent" "$fake" "$fake_source" "$out"
  rc=$?
  if [[ "$rc" -ne 0 ]]; then
    fail "existing sentinel: runner exited $rc"
    return
  fi
  if [[ "$(sha256 "$sentinel")" != "$before_hash" ]]; then
    fail "existing sentinel: content changed"
    return
  fi
  if [[ "$(mtime_ns "$sentinel")" != "$before_mtime" ]]; then
    fail "existing sentinel: mtime changed"
    return
  fi
  if ! grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "existing sentinel: missing pass marker"
    return
  fi
  pass "existing sentinel unchanged"
}

test_symlink_parent_rejected() {
  local root="$ROOT/symlink"
  local real="$root/real-parent"
  local link="$root/link-parent"
  local sentinel="$real/godot-test.lock"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$real" "$root/bin"
  printf 'sentinel-content\n' > "$sentinel"
  ln -s "$real" "$link"
  local before_hash before_mtime rc
  before_hash="$(sha256 "$sentinel")"
  before_mtime="$(mtime_ns "$sentinel")"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  run_runner "$link" "$fake" "$fake_source" "$out"
  rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "symlink parent: runner accepted a symlink"
    return
  fi
  if ! grep -qi 'symlink' "$out"; then
    fail "symlink parent: missing symlink rejection"
    return
  fi
  if [[ "$(sha256 "$sentinel")" != "$before_hash" || "$(mtime_ns "$sentinel")" != "$before_mtime" ]]; then
    fail "symlink parent: sentinel changed"
    return
  fi
  pass "symlink parent rejected without writes"
}

test_source_parent_rejected() {
  local root="$ROOT/source-parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  local parent
  for parent in "$fake_source" "$fake_source/tools"; do
    run_runner "$parent" "$fake" "$fake_source" "$out"
    local rc=$?
    if [[ "$rc" -eq 0 ]]; then
      fail "source parent: runner accepted $parent"
      return
    fi
    if ! grep -qi 'source tree' "$out"; then
      fail "source parent: missing source-tree rejection for $parent"
      return
    fi
  done
  local unwanted
  for unwanted in stage instrumented baseline godot-test.lock tmp data config cache logs runtime; do
    if [[ -e "$fake_source/$unwanted" || -e "$fake_source/tools/$unwanted" ]]; then
      fail "source parent: runner wrote $unwanted into source"
      return
    fi
  done
  pass "source-tree parents rejected without writes"
}

test_file_parent_rejected() {
  local root="$ROOT/file-parent"
  local parent="$root/not-a-directory"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$root/bin"
  printf 'file\n' > "$parent"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  run_runner "$parent" "$fake" "$fake_source" "$out"
  local rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "file parent: runner accepted a file"
    return
  fi
  if ! grep -q 'JOLT_RANKING_PRIVATE_DIR is not a directory' "$out"; then
    fail "file parent: missing clear file rejection"
    return
  fi
  pass "file parent rejected"
}

test_missing_private_parent() {
  local root="$ROOT/missing-parent"
  local base="$root/notask"
  local fake_source="$base/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  GODOT_BIN="$fake" probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$out" 2>&1
  local rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "missing private parent: runner accepted an unset JOLT_RANKING_PRIVATE_DIR"
    return
  fi
  if ! grep -q 'JOLT_RANKING_PRIVATE_DIR is required' "$out"; then
    fail "missing private parent: missing required-variable error"
    return
  fi
  pass "missing private parent rejected"
}

test_version_rejected() {
  local label="$1"
  local raw="$2"
  local root="$ROOT/version-$label"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  FAKE_GODOT_VERSION="$raw" \
    JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" >"$out" 2>&1
  local rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "version $label: runner accepted invalid version output"
    return
  fi
  if ! grep -q 'expected exactly Godot' "$out"; then
    fail "version $label: missing exact-version error"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "version $label: runner continued after invalid version"
    return
  fi
  pass "version $label rejected"
}

test_version_nonzero_rejected() {
  local root="$ROOT/version-nonzero"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  FAKE_GODOT_VERSION_RC=7 \
    JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" >"$out" 2>&1
  local rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "version nonzero: runner accepted a nonzero version exit"
    return
  fi
  if ! grep -q "failed with exit 7" "$out"; then
    fail "version nonzero: missing nonzero-exit error"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "version nonzero: runner continued after nonzero version"
    return
  fi
  pass "version nonzero rejected"
}

test_version_timeout() {
  local root="$ROOT/version-timeout"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  local start="$root/version-started"
  local child_file="$root/version-child.pid"
  local term_file="$root/version-term.marker"
  local done_file="$root/version-child-done.marker"
  local sentinel="$parent/godot-test.lock"
  local unrelated="$root/unrelated/keep.txt"
  mkdir -p "$parent" "$root/bin" "$root/unrelated"
  printf 'sentinel-content\n' > "$sentinel"
  printf 'unrelated-keep\n' > "$unrelated"
  local before_hash before_mtime
  before_hash="$(sha256 "$sentinel")"
  before_mtime="$(mtime_ns "$sentinel")"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"

  set +e
  JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    JOLT_RANKING_GODOT_TIMEOUT_SECONDS="$VERSION_TIMEOUT_SECONDS" \
    FAKE_GODOT_VERSION_HANG=1 \
    FAKE_GODOT_HANG_START_FILE="$start" \
    FAKE_GODOT_HANG_PID_FILE="$child_file" \
    FAKE_GODOT_TERM_FILE="$term_file" \
    FAKE_GODOT_CHILD_DONE_FILE="$done_file" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$out" 2>&1
  local rc=$?
  set +e

  if [[ ! -s "$child_file" || ! -e "$term_file" ]]; then
    fail "version timeout: fake engine identity/TERM evidence missing"
    return
  fi
  if ! wait_done_marker "$done_file"; then
    fail "version timeout: fake descendant did not self-expire"
    return
  fi

  if [[ "$rc" -eq 124 || "$rc" -eq 137 ]]; then
    fail "version timeout: runner did not enforce its own version timeout"
    return
  fi
  if [[ "$rc" -eq 0 ]]; then
    fail "version timeout: runner accepted a hanging version probe"
    return
  fi
  if ! grep -q 'timed out after' "$out"; then
    fail "version timeout: missing timeout error"
    return
  fi
  local run_dir
  run_dir="$(sed -n 's/^JOLT_RANKING_RUN_DIR=//p' "$out" | head -1)"
  if [[ -z "$run_dir" || ! -f "$run_dir/version.stdout" || ! -f "$run_dir/version.stderr" ]]; then
    fail "version timeout: runner did not preserve version evidence"
    return
  fi
  if [[ -d "$run_dir/stage" || -d "$run_dir/instrumented" || -d "$run_dir/baseline" ]]; then
    fail "version timeout: runner left owned stage directories behind"
    return
  fi
  if [[ "$(sha256 "$sentinel")" != "$before_hash" || "$(mtime_ns "$sentinel")" != "$before_mtime" ]]; then
    fail "version timeout: sentinel changed"
    return
  fi
  if [[ "$(cat "$unrelated")" != "unrelated-keep" ]]; then
    fail "version timeout: unrelated file changed"
    return
  fi
  pass "version timeout killed child and preserved unrelated files"
}

test_version_term_cleanup() {
  local root="$ROOT/version-term"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  local start="$root/version-started"
  local child_file="$root/version-child.pid"
  local term_file="$root/version-term.marker"
  local done_file="$root/version-child-done.marker"
  local sentinel="$parent/godot-test.lock"
  local unrelated="$root/unrelated/keep.txt"
  mkdir -p "$parent" "$root/bin" "$root/unrelated"
  printf 'sentinel-content\n' > "$sentinel"
  printf 'unrelated-keep\n' > "$unrelated"
  local before_hash before_mtime
  before_hash="$(sha256 "$sentinel")"
  before_mtime="$(mtime_ns "$sentinel")"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"

  if ! JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    JOLT_RANKING_GODOT_TIMEOUT_SECONDS="$VERSION_TIMEOUT_SECONDS" \
    FAKE_GODOT_VERSION_HANG=1 \
    FAKE_GODOT_HANG_START_FILE="$start" \
    FAKE_GODOT_HANG_PID_FILE="$child_file" \
    FAKE_GODOT_TERM_FILE="$term_file" \
    FAKE_GODOT_CHILD_DONE_FILE="$done_file" \
    python3 "$SCRIPT_DIR/signal_case_driver.py" \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" "$start" "$out"; then
    fail "version TERM: pinned driver failed"
    return
  fi
  if [[ ! -s "$child_file" || ! -e "$term_file" ]]; then
    fail "version TERM: fake engine identity/TERM evidence missing"
    return
  fi
  if ! wait_done_marker "$done_file"; then
    fail "version TERM: fake descendant did not self-expire"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "version TERM: runner reported success after TERM"
    return
  fi
  local run_dir
  run_dir="$(sed -n 's/^JOLT_RANKING_RUN_DIR=//p' "$out" | head -1)"
  if [[ -z "$run_dir" || ! -f "$run_dir/version.stdout" || ! -f "$run_dir/version.stderr" ]]; then
    fail "version TERM: runner did not preserve version evidence"
    return
  fi
  if [[ -d "$run_dir/stage" || -d "$run_dir/instrumented" || -d "$run_dir/baseline" ]]; then
    fail "version TERM: runner left owned stage directories behind"
    return
  fi
  if [[ "$(sha256 "$sentinel")" != "$before_hash" || "$(mtime_ns "$sentinel")" != "$before_mtime" ]]; then
    fail "version TERM: sentinel changed"
    return
  fi
  if [[ "$(cat "$unrelated")" != "unrelated-keep" ]]; then
    fail "version TERM: unrelated file changed"
    return
  fi
  pass "version TERM killed child and preserved unrelated files"
}

test_missing_godot() {
  local root="$ROOT/missing-godot"
  local parent="$root/parent"
  local fake_source="$root/source"
  local missing="$root/bin/does-not-exist"
  local out="$root/out.log"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  run_runner "$parent" "$missing" "$fake_source" "$out"
  local rc=$?
  if [[ "$rc" -eq 0 ]]; then
    fail "missing Godot: runner accepted a missing executable"
    return
  fi
  if ! grep -q 'Godot executable not found' "$out"; then
    fail "missing Godot: missing clear executable error"
    return
  fi
  pass "missing Godot executable rejected"
}

test_signal_cleanup() {
  local root="$ROOT/signal"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/out.log"
  local start="$root/started"
  local child_file="$root/child.pid"
  local term_file="$root/term.marker"
  local done_file="$root/child-done.marker"
  local lab_marker="$root/lab-started"
  local parent_keep="$parent/keep.txt"
  local unrelated_keep="$root/unrelated/keep.txt"
  mkdir -p "$parent" "$root/bin" "$root/unrelated"
  printf 'parent-keep\n' > "$parent_keep"
  printf 'unrelated-keep\n' > "$unrelated_keep"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"

  if ! JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    FAKE_GODOT_SIGNAL_TEST=1 \
    FAKE_GODOT_START_FILE="$start" \
    FAKE_GODOT_CHILD_PID_FILE="$child_file" \
    FAKE_GODOT_TERM_FILE="$term_file" \
    FAKE_GODOT_CHILD_DONE_FILE="$done_file" \
    FAKE_GODOT_LAB_MARKER="$lab_marker" \
    python3 "$SCRIPT_DIR/signal_case_driver.py" \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" "$start" "$out"; then
    fail "signal: pinned driver failed"
    return
  fi
  if [[ ! -s "$child_file" || ! -e "$term_file" ]]; then
    fail "signal: fake engine identity/TERM evidence missing"
    return
  fi
  if ! wait_done_marker "$done_file"; then
    fail "signal: fake descendant did not self-expire"
    return
  fi
  if [[ -e "$lab_marker" ]]; then
    fail "signal: runner continued to the lab stage"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "signal: runner reported success after TERM"
    return
  fi
  local run_dir
  run_dir="$(sed -n 's/^JOLT_RANKING_RUN_DIR=//p' "$out" | head -1)"
  if [[ -z "$run_dir" || ! -f "$run_dir/version.stdout" || ! -f "$run_dir/logs/import_instrumented.log" ]]; then
    fail "signal: runner did not preserve run evidence"
    return
  fi
  if [[ -d "$run_dir/stage" || -d "$run_dir/instrumented" || -d "$run_dir/baseline" ]]; then
    fail "signal: runner left owned stage directories behind"
    return
  fi
  if [[ "$(cat "$parent_keep")" != "parent-keep" || "$(cat "$unrelated_keep")" != "unrelated-keep" ]]; then
    fail "signal: unrelated files changed"
    return
  fi
  pass "signal termination killed child and preserved unrelated files"
}

run_launch_race_case() {
  local mode="$1"
  local signal_name="$2"
  local signal_token="$3"
  local expected_rc="$4"
  local root="$ROOT/launch-race-$mode-$signal_name"
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local runner="$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh"
  local out="$root/out.log"
  local fifo="$root/inject.fifo"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  cp "$SCRIPT_DIR/launch_race_supervisor.py" \
    "$fake_source/tools/jolt_ranking_reuse_lab/supervised_run.py"
  make_launch_race_runner "$runner" "$mode"
  mkfifo "$fifo"

  # The Python driver owns the runner through Popen. It never converts that
  # handle to a shell PID: send_signal polls the pinned child before signalling,
  # and abort paths release markers or use the same pinned Popen handle.
  if ! JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    JOLT_RANKING_TEST_RACE_FIFO="$fifo" \
    JOLT_RANKING_TEST_RACE_READY="$root/launch-ready" \
    JOLT_RANKING_TEST_TRAP_MARKER="$root/trap-ran" \
    JOLT_RANKING_TEST_RACE_ROOT="$root" \
    python3 "$SCRIPT_DIR/launch_race_driver.py" \
      "$mode" "$signal_name" "$signal_token" "$expected_rc" \
      "$root" "$runner" "$out" "$fifo"; then
    fail "launch race $mode $signal_name: pinned-driver regression failed"
  fi
}

test_launch_interruption_race() {
  local mode signal_name signal_token expected_rc
  local failures_before="$FAIL"
  for mode in prior fixed; do
    for signal_name in HUP INT TERM; do
      case "$signal_name" in
        HUP) signal_token=H; expected_rc=129 ;;
        INT) signal_token=I; expected_rc=130 ;;
        TERM) signal_token=T; expected_rc=143 ;;
      esac
      run_launch_race_case "$mode" "$signal_name" "$signal_token" "$expected_rc"
    done
  done
  if [[ "$FAIL" -eq "$failures_before" ]]; then
    pass "launch-interruption race: prior fails wait assertion; fixed preserves FIFO shutdown and wait"
  fi
}

test_source_mutation_rejected() {
  local root
  root="$(mktemp -d "$ROOT/source-mutation.XXXXXXXX")" || {
    fail "source mutation: cannot create scratch project"
    return
  }
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/fixed.log"
  local legacy_out="$root/legacy.log"
  local source_file="$fake_source/src/race/race_jolt_backend.gd"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  local before after rc legacy_rc
  before="$(sha256 "$source_file")"

  FAKE_GODOT_MUTATE_SOURCE_FILE="$source_file" \
    JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$out" 2>&1
  rc=$?
  after="$(sha256 "$source_file")"

  if [[ "$rc" -eq 0 ]]; then
    fail "source mutation: fixed runner accepted a mutated source"
    return
  fi
  if ! grep -q 'SOURCE_BINDING_MISMATCH phase=after' "$out"; then
    fail "source mutation: fixed runner lacked explicit binding failure"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "source mutation: fixed runner reported success"
    return
  fi
  if [[ "$before" == "$after" ]]; then
    fail "source mutation: synthetic source was not mutated"
    return
  fi

  # The legacy-equivalent runner prints hashes but does not compare them.
  make_legacy_runner "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh"
  JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$legacy_out" 2>&1
  legacy_rc=$?
  if [[ "$legacy_rc" -ne 0 ]]; then
    fail "source mutation: legacy runner did not reproduce the old false success (exit $legacy_rc)"
    return
  fi
  if ! grep -q 'JOLT_RANKING_VALIDATION_PASS' "$legacy_out"; then
    fail "source mutation: legacy runner did not report success"
    return
  fi
  if grep -q 'SOURCE_BINDING_MISMATCH' "$legacy_out"; then
    fail "source mutation: legacy runner unexpectedly detected the mutation"
    return
  fi
  pass "source mutation rejected by fixed runner; legacy runner wrongly passed"
}

test_stage_mutation_rejected() {
  local root
  root="$(mktemp -d "$ROOT/stage-mutation.XXXXXXXX")" || {
    fail "stage mutation: cannot create scratch project"
    return
  }
  local parent="$root/parent"
  local fake_source="$root/source"
  local fake="$root/bin/fake-godot"
  local out="$root/fixed.log"
  local legacy_out="$root/legacy.log"
  mkdir -p "$parent" "$root/bin"
  make_fake_source "$fake_source"
  make_fake_engine "$fake"
  local rc legacy_rc

  FAKE_GODOT_MUTATE_STAGE=1 \
    JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$out" 2>&1
  rc=$?

  if [[ "$rc" -eq 0 ]]; then
    fail "stage mutation: fixed runner accepted a mutated stage"
    return
  fi
  if ! grep -q 'SOURCE_BINDING_MISMATCH phase=after' "$out"; then
    fail "stage mutation: fixed runner lacked explicit binding failure"
    return
  fi
  if grep -q 'JOLT_RANKING_VALIDATION_PASS' "$out"; then
    fail "stage mutation: fixed runner reported success"
    return
  fi

  make_legacy_runner "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh"
  JOLT_RANKING_PRIVATE_DIR="$parent" GODOT_BIN="$fake" \
    probe_runner \
    "$fake_source/tools/jolt_ranking_reuse_lab/run_validation.sh" \
    >"$legacy_out" 2>&1
  legacy_rc=$?
  if [[ "$legacy_rc" -ne 0 ]]; then
    fail "stage mutation: legacy runner did not reproduce the old false success (exit $legacy_rc)"
    return
  fi
  if ! grep -q 'JOLT_RANKING_VALIDATION_PASS' "$legacy_out"; then
    fail "stage mutation: legacy runner did not report success"
    return
  fi
  if grep -q 'SOURCE_BINDING_MISMATCH' "$legacy_out"; then
    fail "stage mutation: legacy runner unexpectedly detected the mutation"
    return
  fi
  pass "stage mutation rejected by fixed runner; legacy runner wrongly passed"
}

test_existing_sentinel_unchanged
test_symlink_parent_rejected
test_source_parent_rejected
test_file_parent_rejected
test_missing_private_parent
test_version_rejected incorrect "4.7.1.stable.official.deadbeef"
test_version_rejected leading-space " $EXPECTED_VERSION"
test_version_rejected trailing-space "$EXPECTED_VERSION "
test_version_rejected multiline "$EXPECTED_VERSION"$'\n''extra'
test_version_rejected trailing-blank-lines "$EXPECTED_VERSION"$'\n\n'
test_version_nonzero_rejected
test_version_timeout
test_version_term_cleanup
test_missing_godot
test_signal_cleanup
test_launch_interruption_race
test_source_mutation_rejected
test_stage_mutation_rejected

verify_actual_source_unchanged() {
  local i rel digest
  for i in "${!ACTUAL_SOURCE_RELS[@]}"; do
    rel="${ACTUAL_SOURCE_RELS[$i]}"
    digest="$(sha256 "$SOURCE/$rel")"
    if [[ "$digest" != "${ACTUAL_SOURCE_HASHES[$i]}" ]]; then
      fail "actual source changed: $rel"
      return
    fi
  done
}
verify_actual_source_unchanged

printf '\nJOLT_RANKING_FAKE_TESTS pass=%d fail=%d\n' "$PASS" "$FAIL"
if [[ "$FAIL" -ne 0 ]]; then
  exit 1
fi
