#!/bin/sh
# Full closed-loop matrix over a private plain archive, never a clone/worktree.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-/Applications/Godot.app/Contents/MacOS/Godot}
SOURCE_SHA=${ROADSTORM_SOURCE_SHA:-$(git -C "$PROJECT" rev-parse HEAD)}
SIMULATION=${ROADSTORM_SIMULATION:-}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_ROOT=${ROADSTORM_SEEDED_RACE_STAGE:-$PROJECT/work/tmp}
SEEDS=1
SEED_START=1000
MODE=both
TIMEOUT=600
OUTPUT=""
LOG_FILE=""
KEEP_SCRATCH=0
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--source-sha) SOURCE_SHA=$2; shift 2 ;;
	--simulation) SIMULATION=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--seeds) SEEDS=$2; shift 2 ;;
	--seed-start) SEED_START=$2; shift 2 ;;
	--mode) MODE=$2; shift 2 ;;
	--route) [ "$2" = "full" ] || exit 2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--output) OUTPUT=$2; shift 2 ;;
	--log) LOG_FILE=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help)
		echo "Usage: $0 --source-sha SHA --simulation FILE [--seeds N] [--seed-start N] [--mode both|mechanical|deadline] [--output FILE] [--timeout SECONDS]"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
for value in "$SEEDS" "$SEED_START" "$TIMEOUT"; do
	case "$value" in '' | *[!0-9]*) echo "seeds, seed-start and timeout must be integers" >&2; exit 2 ;; esac
done
[ "$SEEDS" -ge 1 ] && [ "$TIMEOUT" -ge 1 ] || { echo "seeds/timeout must be positive" >&2; exit 2; }
case "$MODE" in both | mechanical | deadline) ;; *) echo "invalid --mode" >&2; exit 2 ;; esac
[ -f "$SIMULATION" ] || { echo "--simulation must name the exact candidate overlay" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory" >&2; exit 2; }
case "$SOURCE_SHA" in *[!0-9a-f]*) echo "invalid source SHA" >&2; exit 2 ;; esac
REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel) || exit 2
mkdir -p "$STAGE_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P) || exit 2
stage=$(mktemp -d "$STAGE_ROOT/seeded-full-loop.XXXXXX") || exit 2
cleanup() { [ "$KEEP_SCRATCH" -eq 1 ] || rm -rf "$stage"; }
trap cleanup EXIT HUP INT TERM
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg-cache" "$stage/xdg-config" "$stage/xdg-data" || exit 2
ARCHIVE=$stage/source.tar
git -C "$REPO_ROOT" archive --format=tar "$SOURCE_SHA" >"$ARCHIVE" || exit 2
tar -xf "$ARCHIVE" -C "$stage" || exit 2
rm -f "$ARCHIVE"
mkdir -p "$stage/src/race" "$stage/tools" || exit 2
cp "$SIMULATION" "$stage/src/race/race_simulation.gd" || exit 2
rm -rf "$stage/tools/seeded_race_lab"
cp -R "$SCRIPT_DIR" "$stage/tools/" || exit 2
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$SOURCE_SHA" >"$stage/frozen_source_sha.txt"
run_godot() {
	out=$1; shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg-cache" \
	XDG_DATA_HOME="$stage/xdg-data" XDG_CONFIG_HOME="$stage/xdg-config" \
	timeout -k 5 "$TIMEOUT" /usr/bin/lockf -k -w -t "$TIMEOUT" "$LOCK_FILE" "$@" >>"$out" 2>&1
}
version_log=$stage/version.log
run_godot "$version_log" "$GODOT_BIN" --version || { tail -n 10 "$version_log"; exit 2; }
case "$(tail -n 1 "$version_log")" in
*4.7.2.stable.official.ed1daf0bf*) ;;
*) echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf" >&2; exit 2 ;;
esac
import_log=$stage/import.log
run_godot "$import_log" "$GODOT_BIN" --headless --path "$stage" --import || { tail -n 40 "$import_log"; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$import_log"; then tail -n 40 "$import_log"; exit 1; fi
matrix_log=$stage/matrix.log
started=$(date +%s)
run_godot "$matrix_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/seeded_race_lab/full_loop_lab.gd -- \
	--source-sha="$SOURCE_SHA" --seeds="$SEEDS" --seed-start="$SEED_START" --mode="$MODE" --output="$stage/matrix.json"
matrix_rc=$?
elapsed=$(($(date +%s) - started))
status=$matrix_rc
grep '^FULL_LOOP_MATRIX ' "$matrix_log" | tail -n 1
grep '^FULL_LOOP_SEED ' "$matrix_log" | tail -n 1
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$matrix_log"; then tail -n 40 "$matrix_log"; status=1; fi
[ -f "$stage/matrix.json" ] || status=1
probe_log=$stage/failure_probe.log
run_godot "$probe_log" "$GODOT_BIN" --headless --fixed-fps 60 --path "$stage" \
	--script res://tools/seeded_race_lab/full_failure_probe.gd
probe_rc=$?
[ "$probe_rc" -eq 3 ] || status=1
grep -q '"pass":false' "$probe_log" || status=1
grep -q 'CHECKS_FAILED=1' "$probe_log" || status=1
if [ -n "$OUTPUT" ]; then cp "$stage/matrix.json" "$OUTPUT" || status=1; fi
if [ -n "$LOG_FILE" ]; then tail -c 2097152 "$matrix_log" >"$LOG_FILE"; fi
{
	echo "source_sha=$SOURCE_SHA"
	echo "engine=$GODOT_BIN"
	shasum -a 256 "$SIMULATION" "$SCRIPT_DIR/seeded_race_lab.gd" "$SCRIPT_DIR/full_loop_lab.gd" "$stage/content/courses/riviera_run.json"
	for name in sparrow comet slidewinder; do shasum -a 256 "$stage/content/cars/starter/$name.json"; done
	echo "matrix_rc=$matrix_rc probe_rc=$probe_rc runtime_seconds=$elapsed timeout=$TIMEOUT seeds=$SEEDS seed_start=$SEED_START mode=$MODE"
} >"$stage/receipt.txt"
while IFS= read -r receipt_line; do printf '%s\n' "$receipt_line"; done <"$stage/receipt.txt"
if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "scratch=$stage"; fi
echo "full_loop_status=$status source_sha=$SOURCE_SHA runtime_seconds=$elapsed"
exit "$status"
