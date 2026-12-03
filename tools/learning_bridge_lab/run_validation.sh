#!/bin/sh
# M4B.2 plain-source, isolated-cache lab runner. No Python or network required.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
TIMEOUT_S=${ROADSTORM_TEST_TIMEOUT:-600}
STEPS=${ROADSTORM_BRIDGE_STEPS:-10000}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}

usage() {
	printf '%s\n' 'Usage: run_validation.sh [--project DIR] [--godot BIN] [--steps 1..100000] [--stage-dir DIR] [--timeout SECONDS] [--log FILE]'
}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--steps) STEPS=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) usage >&2; exit 2 ;;
	esac
done
case "$STEPS" in ''|*[!0-9]*) usage >&2; exit 2 ;; esac
[ "$STEPS" -gt 0 ] && [ "$STEPS" -le 100000 ] || { usage >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
command -v node >/dev/null 2>&1 || { echo 'node is required for the Python-free client' >&2; exit 2; }
if [ ! -x "$GODOT_BIN" ] && ! command -v "$GODOT_BIN" >/dev/null 2>&1; then
	echo "Godot not found: $GODOT_BIN" >&2; exit 2
fi
[ -d "$(dirname -- "$LOCK_FILE")" ] || { mkdir -p "$(dirname -- "$LOCK_FILE")" || exit 2; }
mkdir -p "$STAGE_DIR" || exit 2
stage=$(mktemp -d "$STAGE_DIR/learning-bridge-lab-stage.XXXXXX") || exit 2
cleanup() { [ "${KEEP_SCRATCH:-0}" = 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
# A plain source tar deliberately excludes Git metadata and every import cache.
tar -cf - -C "$PROJECT" --exclude=./.git --exclude=./.godot --exclude=./work --exclude=./build . |
	(cd "$stage" && tar -xf -) || exit 2
rm -rf "$stage/tools/learning_bridge_lab"
cp -R "$SCRIPT_DIR" "$stage/tools/learning_bridge_lab" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config"
run_godot() {
	_out=$1; shift
	if [ "$(uname -s)" = Darwin ] && [ -x /usr/bin/lockf ]; then
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" "$@"
	else
		env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
			XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
			timeout -k 5 "$TIMEOUT_S" "$@"
	fi
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
version=$(run_godot "$stage/version.log" "$GODOT_BIN" --version 2>&1) || exit 2
printf '%s\n' "$version" | grep -q '4\.7\.2\.stable\.official\.ed1daf0bf' || {
	echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf: $version" >&2; exit 2; }
echo "[learning-bridge] engine $version"
echo "[learning-bridge] plain source archive $stage"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage" --import >>"$stage/import.log" 2>&1 || {
	echo 'import failed'; tail -n 40 "$stage/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$stage/import.log"; then echo 'import errors' >&2; exit 1; fi
status=0
run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/learning_bridge_lab/validate_learning_bridge_lab.gd >>"$stage/validator.log" 2>&1 || status=1
if grep -nE "$error_re" "$stage/validator.log"; then status=1; fi
grep '^LEARNING_BRIDGE_SUMMARY ' "$stage/validator.log" | grep -q '"pass":true' || status=1
tail -n 80 "$stage/validator.log"
run_godot "$stage/v2-validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/learning_bridge_lab/validate_m4b_v2.gd >>"$stage/v2-validator.log" 2>&1 || status=1
if grep -nE "$error_re" "$stage/v2-validator.log"; then status=1; fi
grep '^M4B_V2_SUMMARY ' "$stage/v2-validator.log" | grep -q '"pass":true' || status=1
tail -n 100 "$stage/v2-validator.log"
run_godot "$stage/client-run.log" node "$stage/tools/learning_bridge_lab/protocol_client.js" \
	"$GODOT_BIN" "$stage" "$STEPS" >>"$stage/client-run.log" 2>&1
client_rc=$?
[ "$client_rc" -eq 0 ] || status=1
echo "[learning-bridge] client rc=$client_rc"
if grep -nE "$error_re" "$stage/client-run.log"; then status=1; fi
grep '^LEARNING_BRIDGE_CLIENT_SUMMARY ' "$stage/client-run.log" | grep -q '"pass":true' || status=1
cat "$stage/client-run.log"
run_godot "$stage/probe.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/learning_bridge_lab/failure_probe.gd >>"$stage/probe.log" 2>&1
probe_rc=$?
if [ "$probe_rc" -ne 73 ] || ! grep '^LEARNING_BRIDGE_PROBE_RESULT ' "$stage/probe.log" | grep -q '"pass":false'; then
	echo "deliberate failure probe did not fail as expected (rc=$probe_rc, expected 73)" >&2; status=1
fi
if grep -nE "$error_re" "$stage/probe.log"; then status=1; fi
cat "$stage/probe.log"
if [ -n "${LOG_FILE:-}" ]; then
	cat "$stage/validator.log" "$stage/v2-validator.log" "$stage/client-run.log" "$stage/probe.log" >"$LOG_FILE" || status=1
fi
if [ "$status" -eq 0 ]; then echo '[learning-bridge] PASS'; else echo '[learning-bridge] FAIL' >&2; fi
[ "${KEEP_SCRATCH:-0}" = 1 ] && echo "scratch: $stage"
exit "$status"
