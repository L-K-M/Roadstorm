#!/bin/sh
# Roadstorm Racer! - pinned graphical main-menu visual lab.
#
# Ownership: tools/menu_visual_lab/**.
#
# Stages a private copy of the project (excluding .git, .godot and work),
# imports it headless, then renders the actual scenes/main_menu.tscn with the
# pinned graphical Godot at 100% and 150% UI scale in default and loaded-profile
# states. Geometry checks cover viewport clipping, visible sibling overlaps,
# undersized controls, LineEdit text fit for representative names and
# committed-font glyph coverage.
#
# The runner executes two bounded graphical cases:
#   * the normal pass case (exit 0, status pass);
#   * the deliberate-failure proof (`--expect-failure` shrinks DisplayName),
#     which must exit nonzero and report the injected text-overflow defect.
#
# Every engine call is serialized on a shared Godot test lock with lockf and
# bounded by a timeout capped at 120 seconds. Private HOME/TMPDIR/XDG caches
# live inside the run's scratch directory; the live checkout's .godot cache is
# never written. Captures and JSON reports persist under the output directory.
#
# Usage:
#   tools/menu_visual_lab/run_menu_visual_lab.sh [--project DIR]
#       [--godot BIN] [--timeout SECONDS] [--lock FILE] [--log FILE]
#       [--output-dir DIR] [--keep-scratch]
#
# Exit codes: 0 = both cases behaved as expected, 1 = a case failed,
# 2 = unsafe inputs or an unusable engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${ROADSTORM_GODOT:-}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
MAX_TIMEOUT=120
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-}
LOCKF_BIN=${LOCKF_BIN:-/usr/bin/lockf}
LOG_FILE=""
OUTPUT_BASE=""
KEEP_SCRATCH=0
STAGE=""
PRIVATE=""

usage() {
	cat <<'EOF'
Usage: run_menu_visual_lab.sh [--project DIR] [--godot BIN]
                              [--timeout SECONDS] [--lock FILE] [--log FILE]
                              [--output-dir DIR] [--keep-scratch]

Stages a private project copy, imports it, and runs the pinned graphical
main-menu visual lab pass case plus the --expect-failure proof. Every Godot
call is serialized on a shared lock (default <project>/work/agents/coordinator/
godot-test.lock) and bounded by a timeout capped at 120 seconds. Captures and
JSON reports are written under --output-dir (default
<project>/work/agents/menu-visual-lab).
EOF
}

die_usage() {
	echo "$1" >&2
	usage >&2
	exit 2
}

while [ $# -gt 0 ]; do
	case "$1" in
	--project)
		[ $# -ge 2 ] || die_usage "--project needs a value"
		PROJECT_DIR=$2; shift 2 ;;
	--project=*)
		PROJECT_DIR=${1#*=}; shift ;;
	--godot)
		[ $# -ge 2 ] || die_usage "--godot needs a value"
		GODOT_BIN=$2; shift 2 ;;
	--godot=*)
		GODOT_BIN=${1#*=}; shift ;;
	--timeout)
		[ $# -ge 2 ] || die_usage "--timeout needs a value"
		TIMEOUT=$2; shift 2 ;;
	--timeout=*)
		TIMEOUT=${1#*=}; shift ;;
	--lock)
		[ $# -ge 2 ] || die_usage "--lock needs a value"
		LOCK_FILE=$2; shift 2 ;;
	--lock=*)
		LOCK_FILE=${1#*=}; shift ;;
	--log)
		[ $# -ge 2 ] || die_usage "--log needs a value"
		LOG_FILE=$2; shift 2 ;;
	--log=*)
		LOG_FILE=${1#*=}; shift ;;
	--output-dir)
		[ $# -ge 2 ] || die_usage "--output-dir needs a value"
		OUTPUT_BASE=$2; shift 2 ;;
	--output-dir=*)
		OUTPUT_BASE=${1#*=}; shift ;;
	--keep-scratch)
		KEEP_SCRATCH=1; shift ;;
	-h | --help)
		usage; exit 0 ;;
	*)
		die_usage "unknown option: $1" ;;
	esac
done

case "$TIMEOUT" in
'' | *[!0-9]*) die_usage "--timeout must be a positive integer" ;;
esac
[ "$TIMEOUT" -gt 0 ] || die_usage "--timeout must be a positive integer"
if [ "$TIMEOUT" -gt "$MAX_TIMEOUT" ]; then
	echo "[menu-visual-lab] --timeout $TIMEOUT exceeds the $MAX_TIMEOUT s bound; using $MAX_TIMEOUT" >&2
	TIMEOUT=$MAX_TIMEOUT
fi

[ -f "$PROJECT_DIR/project.godot" ] || {
	echo "[menu-visual-lab] not a project root: $PROJECT_DIR" >&2
	exit 2
}
PROJECT_DIR=$(CDPATH= cd -- "$PROJECT_DIR" 2>/dev/null && pwd -P) || {
	echo "[menu-visual-lab] cannot resolve project root" >&2
	exit 2
}
for required in scenes/main_menu.tscn src/boot/main_menu.gd src/save/profile_store.gd \
	tools/menu_visual_lab assets/fonts/roadstorm_ui.ttf; do
	[ -e "$PROJECT_DIR/$required" ] || {
		echo "[menu-visual-lab] missing staged path: $PROJECT_DIR/$required" >&2
		exit 2
	}
done
[ -x "$LOCKF_BIN" ] || {
	echo "[menu-visual-lab] lockf not usable: $LOCKF_BIN" >&2
	exit 2
}
command -v timeout >/dev/null 2>&1 || {
	echo "[menu-visual-lab] timeout is required for bounded engine calls" >&2
	exit 2
}
if [ -z "$GODOT_BIN" ]; then
	GODOT_BIN="$PROJECT_DIR/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
fi
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "[menu-visual-lab] Godot binary not found: $GODOT_BIN" >&2
	exit 2
fi

PINNED_VERSION_STRING="4.7.2.stable.official.ed1daf0bf"
if [ -r "$PROJECT_DIR/tools/toolchain/pin/engine.txt" ]; then
	recorded=$(sed -n 's/^version_string=//p' "$PROJECT_DIR/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$recorded" ] && PINNED_VERSION_STRING="$recorded"
fi

ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'

if [ -z "$OUTPUT_BASE" ]; then
	OUTPUT_BASE="$PROJECT_DIR/work/agents/menu-visual-lab"
fi
PASS_OUT="$OUTPUT_BASE/proof"
FAIL_OUT="$OUTPUT_BASE/deliberate-failure"

SCRATCH_PARENT="$PROJECT_DIR/work/agents"
if [ ! -d "$SCRATCH_PARENT" ]; then
	SCRATCH_PARENT=${TMPDIR:-/tmp}
fi
mkdir -p "$SCRATCH_PARENT" "$OUTPUT_BASE" || exit 2
STAGE=$(mktemp -d "$SCRATCH_PARENT/menu-visual-stage.XXXXXX" 2>/dev/null) || {
	echo "[menu-visual-lab] cannot create staging directory" >&2
	exit 2
}
PRIVATE=$(mktemp -d "$SCRATCH_PARENT/menu-visual-private.XXXXXX" 2>/dev/null) || {
	echo "[menu-visual-lab] cannot create private cache directory" >&2
	rm -rf "$STAGE"
	exit 2
}

cleanup() {
	if [ "$KEEP_SCRATCH" -eq 1 ]; then
		echo "[menu-visual-lab] scratch kept at $STAGE"
		echo "[menu-visual-lab] private cache kept at $PRIVATE"
		return
	fi
	rm -rf "$STAGE" "$PRIVATE"
}
cancel() {
	trap - HUP INT TERM
	cleanup
	echo "[menu-visual-lab] cancelled after reaping bounded engine children" >&2
	exit 143
}
trap cleanup EXIT
trap cancel HUP INT TERM

if [ -z "$LOCK_FILE" ]; then
	if [ -d "$PROJECT_DIR/work/agents/coordinator" ]; then
		LOCK_FILE="$PROJECT_DIR/work/agents/coordinator/godot-test.lock"
	else
		LOCK_FILE="$PRIVATE/godot-test.lock"
	fi
fi
mkdir -p "$(dirname -- "$LOCK_FILE")" || {
	echo "[menu-visual-lab] cannot create lock directory: $(dirname -- "$LOCK_FILE")" >&2
	exit 2
}
echo "[menu-visual-lab] engine lock $LOCK_FILE"

echo "[menu-visual-lab] staging isolated project copy in $STAGE"
if command -v rsync >/dev/null 2>&1; then
	rsync -a \
		--exclude='.git' \
		--exclude='.godot' \
		--exclude='work' \
		--exclude='__pycache__' \
		--exclude='*.pyc' \
		"$PROJECT_DIR"/ "$STAGE"/ || { echo "[menu-visual-lab] rsync staging failed" >&2; exit 2; }
else
	( cd "$PROJECT_DIR" && tar --exclude=./.git --exclude=./.godot --exclude=./work \
		--exclude=__pycache__ --exclude='*.pyc' -cf - . ) | ( cd "$STAGE" && tar -xf - ) \
		|| { echo "[menu-visual-lab] tar staging failed" >&2; exit 2; }
fi

mkdir -p "$PRIVATE/home" "$PRIVATE/tmp" "$PRIVATE/cache" "$PRIVATE/config" "$PRIVATE/data" \
	"$PASS_OUT" "$FAIL_OUT"

SOURCE_SHA=$(git -C "$PROJECT_DIR" rev-parse HEAD 2>/dev/null || true)

run_engine() {
	# run_engine <log-file> <args...>
	_log=$1
	shift
	env \
		HOME="$PRIVATE/home" \
		TMPDIR="$PRIVATE/tmp" \
		XDG_CACHE_HOME="$PRIVATE/cache" \
		XDG_CONFIG_HOME="$PRIVATE/config" \
		XDG_DATA_HOME="$PRIVATE/data" \
		timeout -k 5 "$TIMEOUT" sh -c '
			"$1" 9 || exit "$?"
			shift
			exec "$@"
		' sh "$LOCKF_BIN" "$GODOT_BIN" "$@" 9>>"$LOCK_FILE" >>"$_log" 2>&1
}

VERSION_LOG="$PRIVATE/version.log"
: >"$VERSION_LOG"
run_engine "$VERSION_LOG" --version
version_status=$?
actual_version=$(tail -n 1 "$VERSION_LOG")
if [ "$version_status" -ne 0 ] || [ -z "$actual_version" ]; then
	echo "[menu-visual-lab] engine --version failed or timed out" >&2
	tail -n 20 "$VERSION_LOG" >&2
	exit 2
fi
case "$actual_version" in
*"$PINNED_VERSION_STRING"*) ;;
*)
	echo "[menu-visual-lab] engine is not the pinned $PINNED_VERSION_STRING (got: $actual_version)" >&2
	exit 2
	;;
esac
echo "[menu-visual-lab] engine $actual_version"

IMPORT_LOG="$PRIVATE/import.log"
: >"$IMPORT_LOG"
echo "[menu-visual-lab] importing staged project"
run_engine "$IMPORT_LOG" --headless --path "$STAGE" --import
import_status=$?
if [ "$import_status" -ne 0 ]; then
	echo "[menu-visual-lab] headless import failed (status $import_status)" >&2
	tail -n 40 "$IMPORT_LOG" >&2
	exit 1
fi
if grep -nE "$ERROR_RE" "$IMPORT_LOG"; then
	echo "[menu-visual-lab] import log reported engine errors" >&2
	exit 1
fi

status=0
PASS_LOG="$PRIVATE/pass.log"
FAIL_LOG="$PRIVATE/failure.log"
: >"$PASS_LOG"
: >"$FAIL_LOG"

echo "[menu-visual-lab] rendering pass case (default/loaded at 100%/150%)"
run_engine "$PASS_LOG" --path "$STAGE" \
	--script res://tools/menu_visual_lab/menu_visual_lab.gd \
	-- --output-dir="$PASS_OUT" --source-sha="$SOURCE_SHA"
pass_status=$?
cat "$PASS_LOG"
if grep -nE "$ERROR_RE" "$PASS_LOG"; then
	echo "[menu-visual-lab] pass log reported engine errors" >&2
	status=1
fi
if [ "$pass_status" -ne 0 ]; then
	echo "[menu-visual-lab] pass case exited $pass_status" >&2
	status=1
fi
if ! grep -q '^MENU_VISUAL_RESULT .*"status":"pass"' "$PASS_LOG"; then
	echo "[menu-visual-lab] pass case did not report status pass" >&2
	status=1
fi
if ! grep -q '"captures":4' "$PASS_LOG"; then
	echo "[menu-visual-lab] pass case did not report four captures" >&2
	status=1
fi
if [ ! -f "$PASS_OUT/menu-visual-lab.json" ]; then
	echo "[menu-visual-lab] pass report JSON missing" >&2
	status=1
fi

echo "[menu-visual-lab] rendering deliberate failure proof (--expect-failure)"
run_engine "$FAIL_LOG" --path "$STAGE" \
	--script res://tools/menu_visual_lab/menu_visual_lab.gd \
	-- --output-dir="$FAIL_OUT" --source-sha="$SOURCE_SHA" --expect-failure
failure_status=$?
cat "$FAIL_LOG"
if grep -nE "$ERROR_RE" "$FAIL_LOG"; then
	echo "[menu-visual-lab] failure log reported unexpected engine errors" >&2
	status=1
fi
if [ "$failure_status" -eq 0 ]; then
	echo "[menu-visual-lab] --expect-failure exited 0; injected defect was not detected" >&2
	status=1
fi
if ! grep -q '^MENU_VISUAL_RESULT .*"status":"defect"' "$FAIL_LOG"; then
	echo "[menu-visual-lab] failure case did not report status defect" >&2
	status=1
fi
if ! grep -q '"injected_defect":"display_name_shrink"' "$FAIL_LOG"; then
	echo "[menu-visual-lab] failure case did not report the injected defect" >&2
	status=1
fi
if [ ! -f "$FAIL_OUT/menu-visual-lab.json" ] \
	|| ! grep -q '"text_overflow"' "$FAIL_OUT/menu-visual-lab.json" \
	|| ! grep -q '"injected_defect": "display_name_shrink"' "$FAIL_OUT/menu-visual-lab.json"; then
	echo "[menu-visual-lab] failure report missing the injected text-overflow evidence" >&2
	status=1
fi

if [ -n "$LOG_FILE" ]; then
	mkdir -p "$(dirname -- "$LOG_FILE")" 2>/dev/null || true
	cat "$PASS_LOG" "$FAIL_LOG" >"$LOG_FILE" 2>/dev/null || status=1
fi

if [ "$status" -eq 0 ]; then
	echo "[menu-visual-lab] PASS (proof: $PASS_OUT; deliberate failure: $FAIL_OUT)"
else
	echo "[menu-visual-lab] FAIL" >&2
fi
exit "$status"
