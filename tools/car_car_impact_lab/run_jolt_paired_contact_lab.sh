#!/bin/sh
# Isolated pinned-Jolt paired-contact validator. No Git or live-cache writes.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_DIR=${ROADSTORM_STAGE_DIR:-$PROJECT/work/tmp}
CAPTURE=""
TIMEOUT_S=180
OUTER_TIMEOUT_S=600
while [ $# -gt 0 ]; do
	case "$1" in
	--capture) CAPTURE=$2; shift 2 ;;
	--capture=*) CAPTURE=${1#*=}; shift ;;
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-dir) STAGE_DIR=$2; shift 2 ;;
	--timeout) TIMEOUT_S=$2; shift 2 ;;
	-h | --help)
		echo "Usage: run_jolt_paired_contact_lab.sh [--capture FILE] [--project DIR] [--godot BIN] [--lock FILE] [--stage-dir DIR] [--timeout SECONDS]"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
if [ -n "$CAPTURE" ]; then
	case "$CAPTURE" in
	/*) ;;
	*) mkdir -p "$(dirname -- "$CAPTURE")"; CAPTURE="$(CDPATH= cd -- "$(dirname -- "$CAPTURE")" && pwd)/$(basename -- "$CAPTURE")" ;;
	esac
fi
case "$TIMEOUT_S" in '' | *[!0-9]*) echo "--timeout must be positive" >&2; exit 2 ;; esac
[ "$TIMEOUT_S" -gt 0 ] || exit 2
[ -f "$PROJECT/project.godot" ] || { echo "not a project root: $PROJECT" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory" >&2; exit 2; }
mkdir -p "$STAGE_DIR"
stage=$(mktemp -d "$STAGE_DIR/jolt-paired-stage.XXXXXX") || exit 2
cleanup() { rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg_cache" "$stage/xdg_data" "$stage/xdg_config"
cp "$PROJECT/project.godot" "$stage/"
for path in src scenes assets; do cp -R "$PROJECT/$path" "$stage/$path" || exit 2; done
mkdir -p "$stage/tools"
cp -R "$PROJECT/tools/car_car_impact_lab" "$stage/tools/car_car_impact_lab" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} +
PINNED=$(sed -n 's/^version_string=//p' "$PROJECT/tools/toolchain/pin/engine.txt" | head -n 1)
run_godot() {
	log=$1; shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg_cache" \
		XDG_DATA_HOME="$stage/xdg_data" XDG_CONFIG_HOME="$stage/xdg_config" \
		timeout -k 5 "$TIMEOUT_S" /usr/bin/lockf -k -w -t 600 "$LOCK_FILE" \
		"$@" >>"$log" 2>&1
}
: >"$stage/version.log"
run_godot "$stage/version.log" "$GODOT_BIN" --version || exit 2
case "$(tail -n 1 "$stage/version.log")" in *"$PINNED"*) ;; *) echo "engine pin mismatch" >&2; exit 2 ;; esac
: >"$stage/import.log"
run_godot "$stage/import.log" "$GODOT_BIN" --headless --path "$stage" --import || {
	tail -n 40 "$stage/import.log"; exit 1;
}
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/import.log"; then exit 1; fi
: >"$stage/validator.log"
if [ -n "$CAPTURE" ]; then
	mkdir -p "$(dirname -- "$CAPTURE")"
	run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/car_car_impact_lab/validate_jolt_paired_contact_lab.gd -- "$CAPTURE"
else
	run_godot "$stage/validator.log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
		--script res://tools/car_car_impact_lab/validate_jolt_paired_contact_lab.gd
fi
rc=$?
if grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Parse Error' "$stage/validator.log"; then rc=1; fi
grep '^JOLT_PAIRED_SUMMARY ' "$stage/validator.log" | tail -n 1 | grep -q '"pass":true' || rc=1
grep -q '^CHECKS_TOTAL=.*CHECKS_FAILED=0$' "$stage/validator.log" || rc=1
tail -n 40 "$stage/validator.log"
if [ "$rc" -eq 0 ]; then echo "[jolt-paired] PASS"; else echo "[jolt-paired] FAIL" >&2; fi
exit "$rc"
