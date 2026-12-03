#!/bin/sh
# Roadstorm Racer! - Jolt adapter profile laboratory runner (measurement only).
#
# Usage:
#   run_profile.sh [--project DIR] [--godot BIN] [--lock FILE] [--stage-dir DIR]
#                  [--timeout SECONDS] [--sha COMMIT] [--capture FILE]
#                  [--report FILE] [--quick] [--keep-scratch]
#
# Freezes tracked source with `git archive` (never the live checkout),
# overlays only this tools/jolt_profile_lab directory from the checkout, gives
# the engine private HOME/TMPDIR/XDG directories, verifies the pinned Godot
# build, imports, runs the profile matrix and the failure probe, and writes the
# JSON capture plus an optional Markdown report. Every engine call is bounded
# by `timeout -k 5` and serialized on the coordinator Godot lock, which also
# keeps other Godot runs off the CPU while timings are taken.
#
# Exit codes: 0 = every check passed; 1 = a check or phase failed;
# 2 = unsafe input or an unusable engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=1800
SHA=""
CAPTURE=""
REPORT=""
QUICK=""
KEEP_SCRATCH=0

usage() {
	sed -n '4,7p' "$0" | sed 's/^# //'
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--sha) SHA=$2; shift 2 ;;
	--capture) CAPTURE=$2; shift 2 ;;
	--report) REPORT=$2; shift 2 ;;
	--quick) QUICK="--quick"; shift ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help) usage; exit 0 ;;
	*) echo "run_profile: unknown option: $1" >&2; usage >&2; exit 2 ;;
	esac
done

case "$TIMEOUT_S" in '' | *[!0-9]*) echo "run_profile: --timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] && [ "$TIMEOUT_S" -le 3600 ] || { echo "run_profile: --timeout must be in 1..3600" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "run_profile: not a project root: $PROJECT" >&2; exit 2; }
[ -f "$SCRIPT_DIR/run_profile.gd" ] || { echo "run_profile: lab sources missing" >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "run_profile: Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi
mkdir -p "$(dirname -- "$LOCK_FILE")" && touch "$LOCK_FILE" 2>/dev/null || {
	echo "run_profile: cannot create lock file: $LOCK_FILE" >&2
	exit 2
}
[ -n "$SHA" ] || SHA=$(git -C "$PROJECT" rev-parse HEAD 2>/dev/null) || {
	echo "run_profile: cannot resolve HEAD of $PROJECT" >&2
	exit 2
}
git -C "$PROJECT" cat-file -e "$SHA^{commit}" 2>/dev/null || { echo "run_profile: not a commit: $SHA" >&2; exit 2; }

absolute() {
	case "$1" in
	/*) printf '%s\n' "$1" ;;
	*) mkdir -p "$(dirname -- "$1")" && printf '%s/%s\n' "$(CDPATH= cd -- "$(dirname -- "$1")" && pwd)" "$(basename -- "$1")" ;;
	esac
}
[ -z "$CAPTURE" ] || CAPTURE=$(absolute "$CAPTURE")
[ -z "$REPORT" ] || REPORT=$(absolute "$REPORT")

PINNED=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" 2>/dev/null | head -n 1)
[ -n "$PINNED" ] || PINNED="4.7.2.stable.official.ed1daf0bf"
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'

mkdir -p "$STAGE_DIR" || { echo "run_profile: cannot create stage base" >&2; exit 2; }
STAGE_DIR=$(CDPATH= cd -- "$STAGE_DIR" && pwd) || exit 2
stage=$(mktemp -d "$STAGE_DIR/jolt-profile-stage.XXXXXX") || { echo "run_profile: cannot create stage" >&2; exit 2; }
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ] && [ -n "$stage" ] && [ -d "$stage" ]; then rm -rf "$stage"; fi
}
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config" "$stage/src_tree" || exit 2

run_godot() {
	_log=$1
	shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
		XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
		timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 900 "$LOCK_FILE" "$@" >>"$_log" 2>&1
}

src="$stage/src_tree"
echo "[jolt-profile] frozen source $SHA"
git -C "$PROJECT" archive --format=tar "$SHA" | tar -x -C "$src" || { echo "run_profile: archive failed" >&2; exit 2; }
rm -rf "$src/tools/jolt_profile_lab"
cp -R "$SCRIPT_DIR" "$src/tools/" || { echo "run_profile: overlay failed" >&2; exit 2; }
find "$src" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
(cd "$SCRIPT_DIR" && find . -type f ! -name '*.uid' | sort | while IFS= read -r f; do shasum -a 256 "$f"; done) >"$stage/overlay_sha256.txt"
cat "$stage/overlay_sha256.txt"

: >"$stage/version.log"
run_godot "$stage/version.log" "$GODOT_BIN" --version || { echo "run_profile: engine --version failed" >&2; exit 2; }
case "$(tail -n 1 "$stage/version.log")" in
*"$PINNED"*) ;;
*) echo "run_profile: engine is not the pinned $PINNED" >&2; exit 2 ;;
esac
echo "[jolt-profile] engine $(tail -n 1 "$stage/version.log")"

: >"$stage/import.log"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$src" --import || {
	tail -n 40 "$stage/import.log" >&2
	exit 1
}
if grep -nE "$error_re" "$stage/import.log"; then exit 1; fi

status=0
capture_arg="$stage/capture.json"
echo "[jolt-profile] host load before: $(uptime | sed 's/.*load average[s]*: //')"
: >"$stage/profile.log"
run_godot "$stage/profile.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$src" \
	--script res://tools/jolt_profile_lab/run_profile.gd -- "$capture_arg" $QUICK || status=1
echo "[jolt-profile] host load after: $(uptime | sed 's/.*load average[s]*: //')"
if grep -nE "$error_re" "$stage/profile.log"; then status=1; fi
grep '^JOLT_PROFILE_SUMMARY ' "$stage/profile.log" | tail -n 1 | grep -q '"pass":true' || status=1
grep -q '^CHECKS_TOTAL=.* CHECKS_FAILED=0$' "$stage/profile.log" || status=1
grep -E '^(JOLT_PROFILE_MICRO|JOLT_PROFILE_FAILURES|CHECKS_TOTAL|CAPTURE_BYTES)' "$stage/profile.log"

: >"$stage/probe.log"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$src" \
	--script res://tools/jolt_profile_lab/failure_probe.gd || status=1
grep '^JOLT_PROFILE_FAILURE_PROBE ' "$stage/probe.log" | tail -n 1
grep '^JOLT_PROFILE_FAILURE_PROBE ' "$stage/probe.log" | tail -n 1 | grep -q '"pass":true' || status=1
if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi

if [ -f "$capture_arg" ]; then
	[ -z "$CAPTURE" ] || cp "$capture_arg" "$CAPTURE" || status=1
	if [ -n "$REPORT" ]; then
		python3 -I "$SCRIPT_DIR/summarize_profile.py" "$capture_arg" >"$REPORT" || status=1
	fi
else
	echo "run_profile: no capture was written" >&2
	status=1
fi
if [ "$status" -ne 0 ]; then
	tail -n 60 "$stage/profile.log"
	echo "[jolt-profile] FAIL (stage: $stage)" >&2
else
	echo "[jolt-profile] PASS"
fi
[ "$KEEP_SCRATCH" -eq 1 ] && echo "[jolt-profile] stage kept: $stage"
exit "$status"
