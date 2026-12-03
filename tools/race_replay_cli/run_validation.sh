#!/bin/sh
# Frozen-source production replay CLI integration runner. No live cache or Git writes.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT_BIN=${ROADSTORM_GODOT:-godot}
LOCK_FILE=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
STAGE_ROOT=${ROADSTORM_REPLAY_CLI_STAGE:-$PROJECT/work/tmp}
TIMEOUT=600
OUTPUT=""
KEEP_SCRATCH=0
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT_BIN=$2; shift 2 ;;
	--lock) LOCK_FILE=$2; shift 2 ;;
	--stage-root) STAGE_ROOT=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--output) OUTPUT=$2; shift 2 ;;
	--keep-scratch) KEEP_SCRATCH=1; shift ;;
	-h | --help)
		echo "Usage: run_validation.sh [--timeout SECONDS] [--output DIR] [--project DIR] [--godot BIN] [--lock FILE] [--stage-root DIR] [--keep-scratch]"
		exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in '' | *[!0-9]*) echo "--timeout must be a positive integer" >&2; exit 2 ;; esac
[ "$TIMEOUT" -ge 1 ] 2>/dev/null || { echo "--timeout must be a positive integer" >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo "not a project root" >&2; exit 2; }
[ -d "$(dirname -- "$LOCK_FILE")" ] || { echo "missing lock directory" >&2; exit 2; }
REPO_ROOT=$(git -C "$PROJECT" rev-parse --show-toplevel) || exit 2
SHA=$(git -C "$REPO_ROOT" rev-parse HEAD) || exit 2
mkdir -p "$STAGE_ROOT" || exit 2
STAGE_ROOT=$(CDPATH= cd -- "$STAGE_ROOT" && pwd -P) || exit 2
stage=$(mktemp -d "$STAGE_ROOT/race-replay-cli.XXXXXX") || exit 2
cleanup() {
	if [ "$KEEP_SCRATCH" -eq 0 ]; then rm -rf "$stage"; fi
}
trap cleanup EXIT HUP INT TERM
if [ -z "$OUTPUT" ]; then OUTPUT=$stage/evidence; fi
mkdir -p "$OUTPUT" || exit 2
OUTPUT=$(CDPATH= cd -- "$OUTPUT" && pwd -P) || exit 2
mkdir -p "$stage/home" "$stage/tmp" "$stage/xdg-cache" "$stage/xdg-config" "$stage/xdg-data" || exit 2
ARCHIVE=$stage/source.tar
git -C "$REPO_ROOT" archive --format=tar "$SHA" >"$ARCHIVE" || exit 2
tar -xf "$ARCHIVE" -C "$stage" || exit 2
rm -f "$ARCHIVE"
[ -f "$stage/project.godot" ] || { echo "frozen archive is empty" >&2; exit 2; }
mkdir -p "$stage/src/race" "$stage/tools" || exit 2
# Overlay only owned tooling and the committed replay implementation. Product
# simulation/actor code comes from the immutable source SHA.
cp "$PROJECT/src/race/race_replay.gd" "$stage/src/race/" || exit 2
for dir in race_replay_cli race_replay_lab seeded_race_lab; do
	rm -rf "$stage/tools/$dir"
	cp -R "$PROJECT/tools/$dir" "$stage/tools/" || exit 2
done
[ -f "$stage/tools/race_replay_cli/race_replay_cli.gd" ] || { echo "frozen stage is missing replay CLI" >&2; exit 2; }
find "$stage" -type d -name .godot -prune -exec rm -rf {} + 2>/dev/null
printf '%s\n' "$SHA" >"$stage/frozen_source_sha.txt"
run_stage() {
	out=$1; shift
	env HOME="$stage/home" TMPDIR="$stage/tmp" XDG_CACHE_HOME="$stage/xdg-cache" \
	XDG_DATA_HOME="$stage/xdg-data" XDG_CONFIG_HOME="$stage/xdg-config" "$@"
}
version_log=$stage/version.log
run_stage "$version_log" timeout -k 5 "$TIMEOUT" /usr/bin/lockf -k -w -t "$TIMEOUT" "$LOCK_FILE" "$GODOT_BIN" --version >"$version_log" 2>&1 || { tail -n 10 "$version_log"; exit 2; }
case "$(tail -n 1 "$version_log")" in
*4.7.2.stable.official.ed1daf0bf*) ;;
*) echo "engine is not pinned 4.7.2.stable.official.ed1daf0bf" >&2; exit 2 ;;
esac
import_log=$stage/import.log
run_stage "$import_log" timeout -k 5 "$TIMEOUT" /usr/bin/lockf -k -w -t "$TIMEOUT" "$LOCK_FILE" "$GODOT_BIN" --headless --path "$stage" --import >"$import_log" 2>&1 || { tail -n 40 "$import_log"; exit 1; }
if grep -Eq 'SCRIPT ERROR|Parse Error|Failed to load script|^ERROR:|^FATAL' "$import_log"; then
	tail -n 40 "$import_log"; exit 1
fi
cp "$version_log" "$OUTPUT/engine-version.log"
cp "$import_log" "$OUTPUT/import.log"
rm -f "$OUTPUT/summary.json"
run_stage "$OUTPUT/runner.log" timeout -k 5 "$TIMEOUT" /usr/bin/lockf -k -w -t "$TIMEOUT" "$LOCK_FILE" \
	python3 "$stage/tools/race_replay_cli/run_validation.py" --project "$stage" --godot "$GODOT_BIN" \
	--output "$OUTPUT" --timeout "$((TIMEOUT / 10))" >"$stage/runner.log" 2>&1
runner_rc=$?
mv "$stage/runner.log" "$OUTPUT/runner.log" || exit 2
cat "$OUTPUT/runner.log"
# Read both the runner exit status and the fresh machine-readable summary.
if [ "$runner_rc" -eq 0 ] && grep -q '"pass": true' "$OUTPUT/summary.json" 2>/dev/null && ! grep -Eq '^FAIL |SCRIPT ERROR|Parse Error|^ERROR:|^FATAL' "$OUTPUT/runner.log"; then
	status=0
else
	status=1
fi
grep '^RACE_REPLAY_CLI_SUMMARY ' "$OUTPUT/runner.log" | tail -n 1
printf '%s\n' "$SHA" >"$OUTPUT/source-sha.txt"
echo "race_replay_cli_status=$status source_sha=$SHA output=$OUTPUT timeout=$TIMEOUT"
if [ "$KEEP_SCRATCH" -eq 1 ]; then echo "scratch=$stage"; fi
exit "$status"
