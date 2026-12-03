#!/usr/bin/env bash
# Bounded pinned-engine validation using an isolated source snapshot.
set -euo pipefail
SCRIPT_DIR="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd -P)"
PROJECT="$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd -P)"
if [[ $# -ne 0 && ( $# -ne 1 || "$1" != --private-source ) ]]; then
  echo "usage: run_validation.sh [--private-source]" >&2
  exit 2
fi
GODOT="${GODOT_BIN:-${ROADSTORM_GODOT:-godot}}"
if [[ -n "${J24_PRIVATE_DIR:-}" ]]; then
  mkdir -p "$J24_PRIVATE_DIR"
fi
PRIVATE="$(mktemp -d "${J24_PRIVATE_DIR:-${TMPDIR:-/tmp}}/roadstorm-j24-runtime.XXXXXX")"
if [[ $# -eq 1 ]]; then
  git_root="$(git -C "$PROJECT" rev-parse --show-toplevel 2>/dev/null || true)"
  if [[ "$git_root" == "$PROJECT" ]]; then
    echo "--private-source requires an extracted snapshot, not a checkout" >&2
    exit 2
  fi
  ROOT="$PROJECT"
else
  ROOT="$PRIVATE/source"
  mkdir -p "$ROOT"
  trap 'rm -rf -- "$ROOT"' EXIT
  SHA="$(git -C "$PROJECT" rev-parse HEAD)"
  git -C "$PROJECT" archive "$SHA" | tar -xf - -C "$ROOT"
  printf '%s\n' "$SHA" > "$PRIVATE/source-sha.txt"
fi
mkdir -p "$PRIVATE"/{tmp,data,config,cache}
export HOME="$PRIVATE/cache" TMPDIR="$PRIVATE/tmp"
export XDG_DATA_HOME="$PRIVATE/data" XDG_CONFIG_HOME="$PRIVATE/config" XDG_CACHE_HOME="$PRIVATE/cache"
LOCK="$PRIVATE/godot.lock"
touch "$LOCK"
actual="$("$GODOT" --version)"
if [[ "$actual" != "4.7.2.stable.official.ed1daf0bf" ]]; then
  echo "Expected Godot 4.7.2.stable.official.ed1daf0bf, got $actual" >&2
  exit 2
fi
run_godot() {
  local log="$1"
  shift
  timeout -k 5 600 /usr/bin/lockf -k -w -t 600 "$LOCK" "$@" >"$log" 2>&1
}
run_godot "$PRIVATE/import.log" "$GODOT" --headless --path "$ROOT" --import
if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$PRIVATE/import.log"; then
  cat "$PRIVATE/import.log"; exit 1
fi
run_godot "$PRIVATE/lab.log" "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_backend_runtime_lab/runtime_lab.gd
cat "$PRIVATE/lab.log"
if grep -Eq '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|Parse Error|Failed to load script' "$PRIVATE/lab.log"; then
  exit 1
fi
if ! grep -q 'J24_RUNTIME_SUMMARY .*"pass":true' "$PRIVATE/lab.log"; then
  echo "missing passing runtime summary" >&2; exit 1
fi
set +e
run_godot "$PRIVATE/failure-control.log" "$GODOT" --headless --fixed-fps 60 --path "$ROOT" \
  --script res://tools/race_backend_runtime_lab/runtime_lab.gd -- --fail-case=deliberate
failure_rc=$?
set -e
if [[ "$failure_rc" -ne 1 ]] || ! grep -q 'J24_RUNTIME_SUMMARY .*"pass":false' "$PRIVATE/failure-control.log"; then
  cat "$PRIVATE/failure-control.log"; echo "failure control did not return 1 with pass:false" >&2; exit 1
fi
echo "J24_RUNTIME_FAILURE_CONTROL rc=$failure_rc (expected nonzero)"
run_godot "$PRIVATE/scan.log" "$GODOT" --headless --path "$ROOT" \
  --script res://tools/ci/scripts/scan_project.gd
cat "$PRIVATE/scan.log"
echo "J24_RUNTIME_VALIDATION_PASS private=$PRIVATE"
