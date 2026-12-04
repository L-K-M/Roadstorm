#!/bin/sh
# Pinned-Godot headless main-menu profile lab in an isolated project and user://.
# Exit 0: pass case plus deliberate-failure control; 1: failed check; 2: setup.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
JOB_DIR=${ROADSTORM_JOB_DIR:-"$PROJECT/private/menu-save"}
PINNED_BIN="$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"
if [ ! -x "$PINNED_BIN" ]; then PINNED_BIN=/opt/homebrew/bin/godot; fi
GODOT=${ROADSTORM_GODOT:-"$PINNED_BIN"}
LOCK=${ROADSTORM_GODOT_LOCK:-"$JOB_DIR/godot-test.lock"}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
KEEP=${KEEP_SCRATCH:-0}
LOG=""
usage() { echo "Usage: tools/menu_save_lab/run_validation.sh [--project DIR] [--godot BIN] [--timeout SECONDS] [--lock FILE] [--log FILE]"; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--lock) LOCK=$2; shift 2 ;;
	--log) LOG=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in ''|*[!0-9]*) echo "timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] && [ "$TIMEOUT" -le 120 ] || { echo "timeout must be in 1..120" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project: $PROJECT" >&2; exit 2; }
for path in src/boot/main_menu.gd src/save/profile_store.gd src/save/profile_lock.gd src/save/profile_session.gd src/save/snapshot_recovery.gd scenes/main_menu.tscn tools/menu_save_lab assets/fonts/roadstorm_ui.ttf; do
	[ -e "$PROJECT/$path" ] || { echo "missing staged path: $path" >&2; exit 2; }
done
[ -x "$GODOT" ] || { echo "Godot not executable: $GODOT" >&2; exit 2; }
mkdir -p "$JOB_DIR" "$(dirname "$LOCK")" || exit 2
STAGE=$(mktemp -d "$JOB_DIR/menu-save-stage.XXXXXX") || exit 2
STAGE=$(CDPATH= cd -- "$STAGE" && pwd -P)
PID_FILE="$STAGE/godot.pid"
stop_child() {
	pid=$(cat "$PID_FILE" 2>/dev/null || true)
	if [ -n "$pid" ] && kill -0 "$pid" 2>/dev/null; then
		kill -TERM "$pid" 2>/dev/null || true
		sleep 1
		kill -KILL "$pid" 2>/dev/null || true
	fi
}
cleanup() {
	stop_child
	if [ "$KEEP" = 1 ]; then echo "[menu-save-lab] scratch retained: $STAGE"; else rm -rf "$STAGE"; fi
}
trap cleanup EXIT HUP INT TERM
run_godot() {
	out=$1
	shift
	: >"$PID_FILE"
	lockf -k -w -t 600 "$LOCK" sh -c 'echo $$ > "$1"; shift; exec "$@"' _ "$PID_FILE" "$@" >>"$out" 2>&1 &
	wrapper=$!
	(sleep "$TIMEOUT"; stop_child; kill -TERM "$wrapper" 2>/dev/null || true; sleep 1; kill -KILL "$wrapper" 2>/dev/null || true) >/dev/null 2>&1 &
	watch=$!
	wait "$wrapper" 2>/dev/null
	rc=$?
	kill "$watch" 2>/dev/null || true
	wait "$watch" 2>/dev/null || true
	stop_child
	return "$rc"
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
PINNED=4.7.2.stable.official.ed1daf0bf
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	pinned_file=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$pinned_file" ] && PINNED=$pinned_file
fi
cp "$PROJECT/project.godot" "$STAGE/" || exit 2
mkdir -p "$STAGE/tools" "$STAGE/cache" "$STAGE/config" "$STAGE/data" "$STAGE/home" "$STAGE/tmp" || exit 2
for path in src scenes assets content; do cp -R "$PROJECT/$path" "$STAGE/$path" || exit 2; done
cp -R "$PROJECT/tools/menu_save_lab" "$STAGE/tools/menu_save_lab" || exit 2
if [ -f "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	mkdir -p "$STAGE/tools/toolchain/pin"
	cp "$PROJECT/tools/toolchain/pin/engine.txt" "$STAGE/tools/toolchain/pin/" || exit 2
fi
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data"
echo "[menu-save-lab] isolated stage: $STAGE"
: >"$STAGE/version.log"
run_godot "$STAGE/version.log" "$GODOT" --version || { tail -n 20 "$STAGE/version.log" >&2; exit 2; }
actual=$(tail -n 1 "$STAGE/version.log")
case "$actual" in *"$PINNED"*) ;; *) echo "engine is not pinned $PINNED: $actual" >&2; exit 2 ;; esac
echo "[menu-save-lab] engine $actual"
: >"$STAGE/import.log"
run_godot "$STAGE/import.log" "$GODOT" --headless --path "$STAGE" --import || { tail -n 40 "$STAGE/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$STAGE/import.log"; then exit 1; fi
status=0
: >"$STAGE/runtime.log"
run_godot "$STAGE/runtime.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/profile_runtime_checks.gd
runtime_rc=$?
grep -E '^J40_RUNTIME_SUMMARY |FAIL:' "$STAGE/runtime.log" || true
if [ "$runtime_rc" -ne 0 ] || grep -nE "$error_re" "$STAGE/runtime.log" || ! grep -q '^J40_RUNTIME_SUMMARY .*"pass":true' "$STAGE/runtime.log"; then status=1; fi
: >"$STAGE/validator.log"
run_godot "$STAGE/validator.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/menu_profile_checks.gd
rc=$?
grep -E '^MENU_PROFILE_SUMMARY |FAIL:' "$STAGE/validator.log" || true
if [ "$rc" -ne 0 ] || grep -nE "$error_re" "$STAGE/validator.log" || ! grep -q '^MENU_PROFILE_SUMMARY .*"pass":true' "$STAGE/validator.log"; then status=1; fi
: >"$STAGE/local-profiles.log"
run_godot "$STAGE/local-profiles.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/local_profiles_checks.gd
profiles_rc=$?
grep -E '^LOCAL_PROFILES_SUMMARY |FAIL:' "$STAGE/local-profiles.log" || true
if [ "$profiles_rc" -ne 0 ] || grep -nE "$error_re" "$STAGE/local-profiles.log" || ! grep -q '^LOCAL_PROFILES_SUMMARY .*"pass":true' "$STAGE/local-profiles.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	: >"$STAGE/local-profiles-proof.log"
	run_godot "$STAGE/local-profiles-proof.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/local_profiles_checks.gd -- --intentional-failure
	profiles_proof_rc=$?
	if [ "$profiles_proof_rc" -eq 0 ] || ! grep -q '^LOCAL_PROFILES_SUMMARY .*"pass":false' "$STAGE/local-profiles-proof.log"; then
		echo "[menu-save-lab] local profile deliberate failure control failed" >&2
		status=1
	fi
	echo "[menu-save-lab] local profile deliberate failure rc=$profiles_proof_rc (nonzero expected)"
	: >"$STAGE/runtime-proof.log"
	run_godot "$STAGE/runtime-proof.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/profile_runtime_checks.gd -- --intentional-failure
	runtime_proof_rc=$?
	if [ "$runtime_proof_rc" -eq 0 ] || ! grep -q '^J40_RUNTIME_SUMMARY .*"pass":false' "$STAGE/runtime-proof.log" || ! grep -q 'deliberate failure control' "$STAGE/runtime-proof.log"; then
		echo "[menu-save-lab] J40 deliberate failure control failed" >&2
		status=1
	fi
	echo "[menu-save-lab] J40 deliberate failure rc=$runtime_proof_rc (nonzero expected)"
	: >"$STAGE/proof.log"
	run_godot "$STAGE/proof.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/menu_save_lab/menu_profile_checks.gd -- --intentional-failure
	proof_rc=$?
	if [ "$proof_rc" -eq 0 ] || ! grep -q '^MENU_PROFILE_SUMMARY .*"pass":false' "$STAGE/proof.log" || ! grep -q 'deliberate failure control' "$STAGE/proof.log"; then
		echo "[menu-save-lab] deliberate failure control failed" >&2
		status=1
	fi
	echo "[menu-save-lab] deliberate failure rc=$proof_rc (nonzero expected)"
else
	echo "[menu-save-lab] skipped failure control after validator failure" >&2
fi
# Exit checks and retained evidence must agree, including errors from children.
for scan_log in "$STAGE/runtime.log" "$STAGE/validator.log" "$STAGE/local-profiles.log" "$STAGE/runtime-proof.log" "$STAGE/local-profiles-proof.log" "$STAGE/proof.log"; do
	if [ -f "$scan_log" ] && grep -nE "$error_re" "$scan_log"; then status=1; fi
done
if [ -n "$LOG" ]; then
	cp "$STAGE/runtime.log" "$LOG" || status=1
	cat "$STAGE/validator.log" >>"$LOG" || status=1
	if [ -f "$STAGE/local-profiles.log" ]; then cat "$STAGE/local-profiles.log" >>"$LOG" || status=1; fi
	if [ -f "$STAGE/local-profiles-proof.log" ]; then cat "$STAGE/local-profiles-proof.log" >>"$LOG" || status=1; fi
	if [ -f "$STAGE/runtime-proof.log" ]; then cat "$STAGE/runtime-proof.log" >>"$LOG"; fi
	if [ -f "$STAGE/proof.log" ]; then cat "$STAGE/proof.log" >>"$LOG"; fi
fi
if [ "$status" -eq 0 ]; then echo "[menu-save-lab] PASS"; else echo "[menu-save-lab] FAIL" >&2; fi
exit "$status"
