#!/bin/sh
# Pinned headless J40 lab. Stages a private project, import cache and user dirs.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT=${ROADSTORM_GODOT:-"$PROJECT/work/agents/coordinator/toolchain-m01/prefix/editor/Godot.app/Contents/MacOS/Godot"}
JOB_DIR=${ROADSTORM_JOB_DIR:-"${TMPDIR:-/tmp}/roadstorm-j40-recovery-$(id -u)"}
TIMEOUT=${ROADSTORM_TEST_TIMEOUT:-120}
KEEP=${KEEP_SCRATCH:-0}
LOG=""
usage() { echo "Usage: tools/save_recovery_lab/run_validation.sh [--project DIR] [--godot BIN] [--job-dir DIR] [--timeout SECONDS] [--log FILE]"; }
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT=$2; shift 2 ;;
	--job-dir) JOB_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--log) LOG=$2; shift 2 ;;
	-h|--help) usage; exit 0 ;;
	*) echo "unknown argument: $1" >&2; usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in ''|*[!0-9]*) echo "timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] || exit 2
[ -f "$PROJECT/project.godot" ] || { echo "not a project: $PROJECT" >&2; exit 2; }
[ -x "$GODOT" ] || { echo "Godot not executable: $GODOT" >&2; exit 2; }
for path in src/save/snapshot_recovery.gd src/save/profile_lock.gd src/save/profile_store.gd tools/save_recovery_lab scenes assets; do
	[ -e "$PROJECT/$path" ] || { echo "missing staged path: $path" >&2; exit 2; }
done
PINNED=4.7.2.stable.official.ed1daf0bf
if [ -r "$PROJECT/tools/toolchain/pin/engine.txt" ]; then
	pinned_file=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
	[ -n "$pinned_file" ] && PINNED=$pinned_file
fi
mkdir -p "$JOB_DIR/stages" || exit 2
STAGE=$(mktemp -d "$JOB_DIR/stages/recovery.XXXXXX") || exit 2
STAGE=$(CDPATH= cd -- "$STAGE" && pwd -P)
cleanup() {
	if [ "$KEEP" = 1 ]; then echo "[save-recovery] scratch retained: $STAGE"; else rm -rf "$STAGE"; fi
}
trap cleanup EXIT HUP INT TERM
run_godot() {
	out=$1
	shift
	timeout -k 5 "$TIMEOUT" "$@" >>"$out" 2>&1
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
cp "$PROJECT/project.godot" "$STAGE/" || exit 2
mkdir -p "$STAGE/tools" "$STAGE/cache" "$STAGE/config" "$STAGE/data" "$STAGE/tmp" || exit 2
for path in src scenes assets content; do cp -R "$PROJECT/$path" "$STAGE/$path" || exit 2; done
cp -R "$PROJECT/tools/save_recovery_lab" "$STAGE/tools/save_recovery_lab" || exit 2
export XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data" TMPDIR="$STAGE/tmp"
echo "[save-recovery] isolated stage: $STAGE"
: >"$STAGE/version.log"
run_godot "$STAGE/version.log" "$GODOT" --version || { tail -n 20 "$STAGE/version.log" >&2; exit 2; }
actual=$(tail -n 1 "$STAGE/version.log")
case "$actual" in *"$PINNED"*) ;; *) echo "engine is not pinned $PINNED: $actual" >&2; exit 2 ;; esac
echo "[save-recovery] engine $actual"
: >"$STAGE/import.log"
run_godot "$STAGE/import.log" "$GODOT" --headless --path "$STAGE" --editor --import --quit || { tail -n 40 "$STAGE/import.log" >&2; exit 1; }
if grep -nE "$error_re" "$STAGE/import.log"; then exit 1; fi
status=0
: >"$STAGE/validator.log"
run_godot "$STAGE/validator.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/save_recovery_lab/validate_save_recovery.gd
rc=$?
grep -E '^SAVE_RECOVERY_(CASE|SUMMARY) ' "$STAGE/validator.log" || true
if [ "$rc" -ne 0 ] || grep -nE "$error_re" "$STAGE/validator.log"; then status=1; fi
if ! grep -q '^SAVE_RECOVERY_SUMMARY .*"pass":true' "$STAGE/validator.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	: >"$STAGE/proof.log"
	run_godot "$STAGE/proof.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/save_recovery_lab/failure_probe.gd
	proof_rc=$?
	if [ "$proof_rc" -ne 3 ] || ! grep -q '^SAVE_RECOVERY_FAILURE_PROBE deliberate failure rc=3' "$STAGE/proof.log"; then
		echo "[save-recovery] deliberate failure proof failed" >&2; status=1
	fi
	echo "[save-recovery] deliberate failure rc=$proof_rc (nonzero expected)"
else
	echo "[save-recovery] skipped proof after validator failure" >&2
fi
if [ -n "$LOG" ]; then cp "$STAGE/validator.log" "$LOG" || status=1; fi
if [ "$status" -eq 0 ]; then echo "[save-recovery] PASS"; else echo "[save-recovery] FAIL" >&2; fi
exit "$status"
