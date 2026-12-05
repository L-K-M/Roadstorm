#!/usr/bin/env bash
# Bounded, pinned, private-cache validation for the Jolt ranking-reuse lab.
#
# The caller must supply JOLT_RANKING_PRIVATE_DIR as an existing, writable
# directory outside this source tree. The runner creates one unique run
# directory below it with mktemp and never writes to the caller's directory.
set -euo pipefail
umask 077

EXPECTED_GODOT_VERSION='4.7.2.stable.official.ed1daf0bf'
GODOT_TIMEOUT_SECONDS="${JOLT_RANKING_GODOT_TIMEOUT_SECONDS:-600}"
GODOT="${GODOT_BIN:-godot}"
PYTHON="${PYTHON:-python3}"

usage() {
  cat >&2 <<'EOF'
usage: JOLT_RANKING_PRIVATE_DIR=/existing/private/parent \
         [GODOT_BIN=/path/to/Godot] run_validation.sh

JOLT_RANKING_PRIVATE_DIR is required. It must be an existing, writable,
non-symlink directory outside the source tree. The runner creates a unique
run directory below it and preserves that directory as evidence.
EOF
}

if [[ $# -ne 0 ]]; then
  usage
  exit 2
fi

SOURCE="$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd -P)"
if [[ ! -d "$SOURCE" ]]; then
  echo "error: source tree not found: $SOURCE" >&2
  exit 2
fi

for command_name in mktemp cp find shasum; do
  if ! command -v "$command_name" >/dev/null 2>&1; then
    echo "error: required command not found: $command_name" >&2
    exit 2
  fi
done
if ! command -v "$PYTHON" >/dev/null 2>&1; then
  echo "error: Python interpreter not found: $PYTHON" >&2
  exit 2
fi

parent="${JOLT_RANKING_PRIVATE_DIR:-}"
if [[ -z "$parent" ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR is required and must name an existing private parent directory" >&2
  exit 2
fi
if [[ "$parent" != /* ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR must be an absolute path: $parent" >&2
  exit 2
fi

# Reject a symlink in any path component, not only the final component.
current=""
IFS='/' read -r -a parent_parts <<< "$parent"
for part in "${parent_parts[@]}"; do
  [[ -z "$part" ]] && continue
  current="${current%/}/$part"
  if [[ -L "$current" ]]; then
    echo "error: JOLT_RANKING_PRIVATE_DIR contains a symlink component: $current" >&2
    exit 2
  fi
done

if [[ ! -e "$parent" ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR does not exist: $parent" >&2
  exit 2
fi
if [[ ! -d "$parent" ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR is not a directory: $parent" >&2
  exit 2
fi
if [[ ! -w "$parent" ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR is not writable: $parent" >&2
  exit 2
fi

parent_real="$(CDPATH= cd -- "$parent" && pwd -P)"
case "$parent_real" in
  /|/tmp|/private/tmp|/var/tmp|/private/var/tmp)
    echo "error: JOLT_RANKING_PRIVATE_DIR is an unsafe shared/root directory: $parent_real" >&2
    exit 2
    ;;
esac
if [[ "$parent_real" == "$SOURCE" || "$parent_real" == "$SOURCE"/* ]]; then
  echo "error: JOLT_RANKING_PRIVATE_DIR is inside the source tree: $parent_real" >&2
  exit 2
fi

# mktemp creates the directory atomically with O_EXCL. A caller cannot make
# the runner reuse or overwrite an existing directory.
PRIVATE="$(mktemp -d "$parent_real/jolt-ranking.XXXXXXXX")" || {
  echo "error: cannot create a unique private run directory below: $parent_real" >&2
  exit 2
}
if [[ -L "$PRIVATE" || ! -d "$PRIVATE" ]]; then
  echo "error: private run directory is not a real directory: $PRIVATE" >&2
  exit 2
fi
chmod 700 "$PRIVATE"
echo "JOLT_RANKING_RUN_DIR=$PRIVATE" >&2

mkdir -p "$PRIVATE"/{tmp,data,config,cache,logs,runtime}
export TMPDIR="$PRIVATE/tmp"
export XDG_DATA_HOME="$PRIVATE/data"
export XDG_CONFIG_HOME="$PRIVATE/config"
export XDG_CACHE_HOME="$PRIVATE/cache"
LOCK="$PRIVATE/godot-test.lock"
: > "$LOCK"

STAGE="$PRIVATE/stage"
INSTRUMENTED="$PRIVATE/instrumented"
BASELINE="$PRIVATE/baseline"
OWNED_DIRS=("$STAGE" "$INSTRUMENTED" "$BASELINE")
SUPERVISOR_PID=""
LAUNCH_CRITICAL=0
PENDING_SIGNAL=""
PENDING_SIGNAL_EXIT=0
SUCCESS=0

cleanup() {
  local owned
  exec 3>&-
  rm -f -- "$PRIVATE/control" || true
  for owned in "${OWNED_DIRS[@]}"; do
    if [[ -n "$owned" && -d "$owned" && "$owned" == "$PRIVATE"/* ]]; then
      rm -rf -- "$owned" || true
    fi
  done
}

on_signal() {
  local signal_name="$1"
  local exit_code="$2"
  trap '' TERM INT HUP
  # Request forwarding without signalling a PID from the shell at all.
  case "$signal_name" in
    TERM) printf 'T' >&3 || true ;;
    INT) printf 'I' >&3 || true ;;
    HUP) printf 'H' >&3 || true ;;
  esac
  if [[ -n "$SUPERVISOR_PID" ]]; then
    wait "$SUPERVISOR_PID" 2>/dev/null || true
    SUPERVISOR_PID=""
  fi
  cleanup
  exit "$exit_code"
}

defer_signal() {
  local signal_name="$1"
  local exit_code="$2"
  if [[ "$LAUNCH_CRITICAL" -eq 1 ]]; then
    # The async command has run, but $! may not have been stored yet. Keep the
    # first signal pending until the direct-child handle is available.
    if [[ -z "$PENDING_SIGNAL" ]]; then
      PENDING_SIGNAL="$signal_name"
      PENDING_SIGNAL_EXIT="$exit_code"
    fi
    return 0
  fi
  on_signal "$signal_name" "$exit_code"
}

finish_pending_signal() {
  if [[ -n "$PENDING_SIGNAL" ]]; then
    on_signal "$PENDING_SIGNAL" "$PENDING_SIGNAL_EXIT"
  fi
}

trap 'defer_signal TERM 143' TERM
trap 'defer_signal INT 130' INT
trap 'defer_signal HUP 129' HUP
trap 'if [[ "$SUCCESS" -eq 0 ]]; then cleanup; fi' EXIT

run_supervised() {
  rm -f -- "$PRIVATE/control"
  mkfifo "$PRIVATE/control"
  exec 3<>"$PRIVATE/control"
  # Do not let a trap observe the gap between starting the direct child and
  # storing $!. The pending-signal path below performs the normal FIFO
  # shutdown and wait as soon as the handle exists.
  LAUNCH_CRITICAL=1
  "$PYTHON" "$SOURCE/tools/jolt_ranking_reuse_lab/supervised_run.py" \
    --timeout "$GODOT_TIMEOUT_SECONDS" --lock "$LOCK" \
    --control-fd 3 "$@" &
  SUPERVISOR_PID=$!
  LAUNCH_CRITICAL=0
  finish_pending_signal
  if wait "$SUPERVISOR_PID"; then
    RUN_RC=0
  else
    RUN_RC=$?
  fi
  SUPERVISOR_PID=""
  exec 3>&-
  rm -f -- "$PRIVATE/control"
  return "$RUN_RC"
}

if [[ "$GODOT" == */* ]]; then
  if [[ ! -f "$GODOT" ]]; then
    echo "error: Godot executable not found: $GODOT" >&2
    exit 2
  fi
  if [[ ! -x "$GODOT" ]]; then
    echo "error: Godot executable is not executable: $GODOT" >&2
    exit 2
  fi
else
  if ! command -v "$GODOT" >/dev/null 2>&1; then
    echo "error: Godot executable not found on PATH: $GODOT" >&2
    exit 2
  fi
fi

version_stdout="$PRIVATE/version.stdout"
version_stderr="$PRIVATE/version.stderr"
set +e
run_supervised "$GODOT" --version >"$version_stdout" 2>"$version_stderr"
version_rc=$?
set -e
if [[ "$version_rc" -eq 124 || "$version_rc" -eq 137 ]]; then
  echo "error: '$GODOT --version' timed out after ${GODOT_TIMEOUT_SECONDS}s" >&2
  if [[ -s "$version_stderr" ]]; then
    cat "$version_stderr" >&2
  fi
  exit 2
fi
if [[ "$version_rc" -ne 0 ]]; then
  echo "error: '$GODOT --version' failed with exit $version_rc" >&2
  if [[ -s "$version_stderr" ]]; then
    cat "$version_stderr" >&2
  fi
  exit 2
fi
if ! "$PYTHON" - "$version_stdout" "$EXPECTED_GODOT_VERSION" <<'PY'
import pathlib
import sys

raw = pathlib.Path(sys.argv[1]).read_bytes()
expected = sys.argv[2].encode("ascii")
if raw not in (expected, expected + b"\n"):
    sys.stderr.write(
        "error: Godot version output is not exactly %r: %r\n"
        % (sys.argv[2], raw)
    )
    raise SystemExit(1)
PY
then
  echo "error: expected exactly Godot $EXPECTED_GODOT_VERSION" >&2
  exit 2
fi

sha256() {
  shasum -a 256 "$1" | awk '{print $1}'
}

# The source-binding contract is fail closed. These are the exact production
# files whose bytes must be identical at freeze, in the disposable stage, and
# again after every fake/real engine run. The two race scripts are the only
# files overlay.py is allowed to change, and only inside test-only copies.
PRODUCTION_RELS=(
  src/race/race_jolt_backend.gd
  src/race/race_simulation.gd
  tools/jolt_ranking_reuse_lab/jolt_ranking_reuse_lab.gd
  tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd
)
FROZEN_HASHES=()

source_binding_fail() {
  echo "SOURCE_BINDING_MISMATCH $*" >&2
  exit 1
}

freeze_source_binding() {
  local i rel path digest
  for i in "${!PRODUCTION_RELS[@]}"; do
    rel="${PRODUCTION_RELS[$i]}"
    path="$SOURCE/$rel"
    if [[ ! -f "$path" ]]; then
      source_binding_fail "phase=freeze reason=missing path=$rel"
    fi
    digest="$(sha256 "$path")" || source_binding_fail "phase=freeze reason=hash_failed path=$rel"
    FROZEN_HASHES[$i]="$digest"
    echo "SOURCE_SHA256 $rel=$digest"
  done
  echo "SOURCE_BINDING phase=freeze status=ok files=${#PRODUCTION_RELS[@]}"
}

verify_stage_binding() {
  local phase="$1"
  local label="STAGE"
  local i rel path digest
  if [[ "$phase" == "after" ]]; then
    label="STAGE_AFTER"
  fi
  for i in "${!PRODUCTION_RELS[@]}"; do
    rel="${PRODUCTION_RELS[$i]}"
    path="$STAGE/$rel"
    if [[ ! -f "$path" ]]; then
      source_binding_fail "phase=$phase reason=missing path=$rel"
    fi
    digest="$(sha256 "$path")" || source_binding_fail "phase=$phase reason=hash_failed path=$rel"
    echo "${label}_SHA256 $rel=$digest"
    if [[ "$digest" != "${FROZEN_HASHES[$i]}" ]]; then
      source_binding_fail "phase=$phase path=$rel frozen=${FROZEN_HASHES[$i]} actual=$digest"
    fi
  done
  echo "STAGE_BINDING phase=$phase status=ok files=${#PRODUCTION_RELS[@]}"
}

verify_overlay_binding() {
  local variant rel base path digest i
  echo "OVERLAY_POLICY test_only=true mutable=src/race/race_jolt_backend.gd,src/race/race_simulation.gd"
  for variant in instrumented baseline; do
    for i in "${!PRODUCTION_RELS[@]}"; do
      rel="${PRODUCTION_RELS[$i]}"
      path="$PRIVATE/$variant/$rel"
      if [[ ! -f "$path" ]]; then
        source_binding_fail "phase=overlay reason=missing variant=$variant path=$rel"
      fi
      digest="$(sha256 "$path")" || source_binding_fail "phase=overlay reason=hash_failed variant=$variant path=$rel"
      base="${rel##*/}"
      base="${base%.gd}"
      echo "OVERLAY_SHA256 ${variant}_${base}=$digest"
      case "$rel" in
        src/race/*)
          # Explicitly test-only: overlay.py may instrument these copies.
          ;;
        *)
          if [[ "$digest" != "${FROZEN_HASHES[$i]}" ]]; then
            source_binding_fail "phase=overlay path=$rel variant=$variant frozen=${FROZEN_HASHES[$i]} actual=$digest"
          fi
          ;;
      esac
    done
  done
  echo "OVERLAY_BINDING phase=overlay status=ok lab_scripts_equal_frozen=true"
}

verify_source_after_binding() {
  local i rel path digest
  for i in "${!PRODUCTION_RELS[@]}"; do
    rel="${PRODUCTION_RELS[$i]}"
    path="$SOURCE/$rel"
    if [[ ! -f "$path" ]]; then
      source_binding_fail "phase=after reason=missing path=$rel"
    fi
    digest="$(sha256 "$path")" || source_binding_fail "phase=after reason=hash_failed path=$rel"
    echo "SOURCE_AFTER_SHA256 $rel=$digest"
    if [[ "$digest" != "${FROZEN_HASHES[$i]}" ]]; then
      source_binding_fail "phase=after path=$rel frozen=${FROZEN_HASHES[$i]} actual=$digest"
    fi
  done
  echo "SOURCE_BINDING phase=after status=ok files=${#PRODUCTION_RELS[@]}"
}

freeze_source_binding

mkdir -p "$STAGE/tools"
for path in project.godot src scenes assets content tools/jolt_ranking_reuse_lab; do
  cp -R "$SOURCE/$path" "$STAGE/$path"
done
find "$STAGE" -type d -name .godot -prune -exec rm -rf {} +
verify_stage_binding stage

# Test-only overlays are disposable copies. The production stage remains byte
# exact and is used unchanged for the uninstrumented runtime comparison.
cp -R "$STAGE" "$INSTRUMENTED"
cp -R "$STAGE" "$BASELINE"
"$PYTHON" "$STAGE/tools/jolt_ranking_reuse_lab/overlay.py" instrumented \
  "$STAGE" "$INSTRUMENTED"
"$PYTHON" "$STAGE/tools/jolt_ranking_reuse_lab/overlay.py" baseline \
  "$STAGE" "$BASELINE"
verify_overlay_binding

if grep -Eq 'ranking_reuse_enabled|ranking_override|ranking_reverse|ranking_trace|tick_trace|command_by_id|p_trace' \
  "$SOURCE/src/race/race_jolt_backend.gd" "$SOURCE/src/race/race_simulation.gd"; then
  echo "production race files still contain ranking diagnostics" >&2
  exit 1
fi

run_godot() {
  local log="$1"
  shift
  local rc
  : > "$log"
  if run_supervised "$@" >"$log" 2>&1; then
    rc=0
  else
    rc=$?
  fi
  return "$rc"
}
check_no_errors() {
  local log="$1"
  if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$log"; then
    cat "$log"
    exit 1
  fi
}

run_godot "$PRIVATE/logs/import_instrumented.log" "$GODOT" --headless --path "$INSTRUMENTED" --editor --import --quit
check_no_errors "$PRIVATE/logs/import_instrumented.log"
set +e
run_godot "$PRIVATE/logs/lab.log" "$GODOT" --headless --fixed-fps 60 --path "$INSTRUMENTED" \
  --script res://tools/jolt_ranking_reuse_lab/jolt_ranking_reuse_lab.gd
rc=$?
set -e
cat "$PRIVATE/logs/lab.log"
check_no_errors "$PRIVATE/logs/lab.log"
if [[ "$rc" -ne 0 ]]; then
  echo "lab exited $rc" >&2; exit 1
fi
if ! grep -q 'JOLT_RANKING_SUMMARY .*"pass":true' "$PRIVATE/logs/lab.log"; then
  echo "missing passing ranking summary" >&2; exit 1
fi
if ! grep -q 'JOLT_RANKING_SUMMARY .*"failed":0' "$PRIVATE/logs/lab.log"; then
  echo "ranking summary reports failures" >&2; exit 1
fi
if ! grep -q 'JOLT_RANKING_SUMMARY .*"trace_parity":true' "$PRIVATE/logs/lab.log"; then
  echo "ranking summary lacks exact trace parity" >&2; exit 1
fi
if ! grep -q 'JOLT_RANKING_SUMMARY .*"invalid_world_recoveries":1' "$PRIVATE/logs/lab.log"; then
  echo "ranking summary lacks the real invalid-world recovery" >&2; exit 1
fi

run_godot "$PRIVATE/logs/import_candidate.log" "$GODOT" --headless --path "$STAGE" --editor --import --quit
check_no_errors "$PRIVATE/logs/import_candidate.log"
export JOLT_RUNTIME_TRACE_OUT="$PRIVATE/runtime/candidate.json"
run_godot "$PRIVATE/logs/runtime_candidate.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" \
  --script res://tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd
unset JOLT_RUNTIME_TRACE_OUT
cat "$PRIVATE/logs/runtime_candidate.log"
check_no_errors "$PRIVATE/logs/runtime_candidate.log"

run_godot "$PRIVATE/logs/import_baseline.log" "$GODOT" --headless --path "$BASELINE" --editor --import --quit
check_no_errors "$PRIVATE/logs/import_baseline.log"
export JOLT_RUNTIME_TRACE_OUT="$PRIVATE/runtime/baseline.json"
run_godot "$PRIVATE/logs/runtime_baseline.log" "$GODOT" --headless --fixed-fps 60 --path "$BASELINE" \
  --script res://tools/jolt_ranking_reuse_lab/runtime_trace_lab.gd
unset JOLT_RUNTIME_TRACE_OUT
cat "$PRIVATE/logs/runtime_baseline.log"
check_no_errors "$PRIVATE/logs/runtime_baseline.log"

if ! cmp -s "$PRIVATE/runtime/baseline.json" "$PRIVATE/runtime/candidate.json"; then
  echo "uninstrumented runtime traces differ" >&2
  diff -u "$PRIVATE/runtime/baseline.json" "$PRIVATE/runtime/candidate.json" | head -80 || true
  exit 1
fi
echo "RUNTIME_TRACE_SHA256 baseline=$(sha256 "$PRIVATE/runtime/baseline.json")"
echo "RUNTIME_TRACE_SHA256 candidate=$(sha256 "$PRIVATE/runtime/candidate.json")"
"$PYTHON" - "$PRIVATE/runtime/candidate.json" <<'PY'
import json, sys
with open(sys.argv[1], "r", encoding="utf-8") as handle:
    data = json.load(handle)
trace = data["trace"]
assert len(trace) == 120, len(trace)
assert data["invalid_world_recoveries"] >= 1, data["invalid_world_recoveries"]
assert any(record["invalid_recoveries"] for record in trace), "no recovery in runtime trace"
rankings = {json.dumps(record["ranking"]) for record in trace}
assert len(rankings) >= 2, len(rankings)
print("RUNTIME_TRACE_CHECKS ticks=120 rankings=%d recoveries=%d" % (
    len(rankings), data["invalid_world_recoveries"]))
PY

# Re-check the exact production bytes and the disposable stage after all runs.
verify_source_after_binding
verify_stage_binding after
SUCCESS=1
echo "JOLT_RANKING_VALIDATION_PASS private=$PRIVATE"