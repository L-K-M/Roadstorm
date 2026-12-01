#!/bin/sh
# Bounded windowed GL Compatibility rendering capture. No dummy-renderer claim.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT_DIR=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
GODOT_BIN=${GODOT_BIN:-godot}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
OUT_DIR=""
SOURCE_ARCHIVE=""
KEEP_SCRATCH=0
LOCK_FILE=""
ERROR_RE='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
usage() {
	printf '%s\n' 'Usage: run_four_view_budget_lab.sh [--project DIR] [--archive DIR] [--godot BIN] [--timeout SECONDS] [--lock FILE] [--out DIR]' \
		'Stages private source, imports headlessly, then runs native windowed four-view, one-view control and deliberate failure probe.' \
		'--archive reads an existing plain source archive. Otherwise git archive HEAD is overlaid with the two owned paths.'
}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT_DIR=$2; shift 2 ;;
	--archive) SOURCE_ARCHIVE=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--out) OUT_DIR=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown option: $1" >&2; usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in ''|*[!0-9]*) echo 'timeout must be positive integer' >&2; exit 2;; esac
[ "$TIMEOUT" -gt 0 ] || exit 2
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then echo "Godot binary not executable: $GODOT_BIN" >&2; exit 2; fi
mkdir -p "$PROJECT_DIR/work/agents" || exit 2
STAGE=$(mktemp -d "$PROJECT_DIR/work/agents/four-view-stage.XXXXXX") || exit 2
CACHE=$(mktemp -d "$PROJECT_DIR/work/agents/four-view-cache.XXXXXX") || exit 2
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "[four-view-budget] stage kept: $STAGE"; return; fi
	rm -rf "$STAGE" "$CACHE"
}
trap cleanup EXIT HUP INT TERM
if [ -n "$SOURCE_ARCHIVE" ]; then
	[ -f "$SOURCE_ARCHIVE/project.godot" ] || { echo 'archive lacks project.godot' >&2; exit 2; }
	(cd "$SOURCE_ARCHIVE" && tar --exclude=.git --exclude=.godot --exclude=work -cf - .) | (cd "$STAGE" && tar -xf -) || exit 2
else
	[ -d "$PROJECT_DIR/.git" ] || { echo 'live mode needs Git; use --archive for plain source' >&2; exit 2; }
	git -C "$PROJECT_DIR" archive HEAD | (cd "$STAGE" && tar -xf -) || exit 2
	cp "$PROJECT_DIR/src/presentation/four_view_rig.gd" "$STAGE/src/presentation/four_view_rig.gd" || exit 2
	cp -R "$SCRIPT_DIR" "$STAGE/tools/four_view_budget_lab" || exit 2
fi
# Content and fixtures are required by the committed labs even in archive mode.
if [ -z "$SOURCE_ARCHIVE" ]; then
	for path in content fixtures schemas; do
		[ ! -d "$PROJECT_DIR/$path" ] || cp -R "$PROJECT_DIR/$path" "$STAGE/" || exit 2
	done
fi
if [ -z "$LOCK_FILE" ]; then
	if [ -d "$PROJECT_DIR/work/agents/coordinator" ]; then
		LOCK_FILE="$PROJECT_DIR/work/agents/coordinator/godot-test.lock"
	else LOCK_FILE="$CACHE/godot-test.lock"; fi
fi
mkdir -p "$CACHE/home" "$CACHE/tmp" "$CACHE/cache" "$CACHE/config" "$CACHE/data"
REVISION=$(git -C "$PROJECT_DIR" rev-parse HEAD 2>/dev/null || printf 'plain-source-archive')
export ROADSTORM_HARDWARE="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || uname -m); $(sysctl -n hw.memsize 2>/dev/null || echo unknown) bytes RAM; $(sw_vers 2>/dev/null | tr '\n' ' ')"
run_engine() {
	log=$1; shift
	env HOME="$CACHE/home" TMPDIR="$CACHE/tmp" XDG_CACHE_HOME="$CACHE/cache" \
		XDG_CONFIG_HOME="$CACHE/config" XDG_DATA_HOME="$CACHE/data" \
		timeout -k 5 "$TIMEOUT" sh -c '"$1" 9 || exit "$?"; shift; exec "$@"' sh \
		/usr/bin/lockf "$GODOT_BIN" "$@" 9>>"$LOCK_FILE" >>"$log" 2>&1
}
PIN=4.7.2.stable.official.ed1daf0bf
if [ -f "$STAGE/tools/toolchain/pin/engine.txt" ]; then
	PIN=$(awk -F= '/^version_string=/{print $2; exit}' "$STAGE/tools/toolchain/pin/engine.txt")
fi
"$GODOT_BIN" --version | grep -F "$PIN" >/dev/null || { echo "engine is not pinned $PIN" >&2; exit 2; }
echo "[four-view-budget] importing private source"
run_engine "$CACHE/import.log" --headless --path "$STAGE" --import || { tail -40 "$CACHE/import.log"; exit 1; }
if grep -nE "$ERROR_RE" "$CACHE/import.log"; then exit 1; fi
echo "[four-view-budget] structural rig check (no rendered frames)"
run_engine "$CACHE/rig.log" --headless --path "$STAGE" --script res://tools/four_view_budget_lab/validate_rig.gd
rig_status=$?
cat "$CACHE/rig.log"
if [ "$rig_status" -ne 0 ] || ! grep -q '"pass":true' "$CACHE/rig.log"; then exit 1; fi
status=0
for case_name in four_view one_view probe; do
	log="$CACHE/$case_name.log"
	args=""
	case "$case_name" in
		one_view) args="--case=one_view" ;;
		probe) args="--case=four_view --expect-failure" ;;
	esac
	echo "[four-view-budget] windowed case $case_name"
	# shellcheck disable=SC2086
	run_engine "$log" --path "$STAGE" --rendering-method gl_compatibility --resolution 1920x1080 --audio-driver Dummy \
		--script res://tools/four_view_budget_lab/four_view_budget_entry.gd -- --frames=120 $args --revision="$REVISION"
	code=$?
	cat "$log"
	if grep -nE "$ERROR_RE" "$log"; then status=1; fi
	if ! python3 "$SCRIPT_DIR/validate_result.py" "$case_name" "$log"; then status=1; fi
	if [ "$case_name" = probe ]; then
		[ "$code" -ne 0 ] || status=1
	else
		# A valid real measurement may exceed provisional budgets. The JSON
		# carries that outcome; do not relabel it as an engine failure.
		[ "$code" -le 1 ] || status=1
	fi
done
if [ -n "$OUT_DIR" ]; then
	mkdir -p "$OUT_DIR" || exit 2
	for case_name in four_view one_view probe import rig; do
		cp "$CACHE/$case_name.log" "$OUT_DIR/$case_name.log" || status=1
	done
	cp "$CACHE/import.log" "$OUT_DIR/import.log" 2>/dev/null || true
fi
exit "$status"
