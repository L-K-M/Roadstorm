#!/bin/sh
# Pinned-Godot focused menu entry lab and real Compatibility render proof.
# Copies the live candidate into a private stage; never writes .godot or user://
# in the checkout. Artifacts persist under the ignored output directory.
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=${ROADSTORM_PROJECT:-$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)}
GODOT=${ROADSTORM_GODOT:-godot}
OUT=${ROADSTORM_RACE_ENTRY_ARTIFACTS:-$PROJECT/work/agents/54c43f16-e7a2-4b79-b875-75268f5689fc/race-entry}
TIMEOUT=${ROADSTORM_RACE_ENTRY_TIMEOUT:-120}
LOCK=${ROADSTORM_GODOT_LOCK:-$PROJECT/work/agents/coordinator/godot-test.lock}
KEEP=${KEEP_SCRATCH:-0}
while [ $# -gt 0 ]; do
	case "$1" in
	--project) PROJECT=$2; shift 2 ;;
	--godot) GODOT=$2; shift 2 ;;
	--output-dir) OUT=$2; shift 2 ;;
	--timeout) TIMEOUT=$2; shift 2 ;;
	--lock) LOCK=$2; shift 2 ;;
	--keep-scratch) KEEP=1; shift ;;
	-h|--help) echo "Usage: $0 [--project DIR] [--godot BIN] [--output-dir DIR] [--timeout SECONDS] [--lock FILE] [--keep-scratch]"; exit 0 ;;
	*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
case "$TIMEOUT" in ''|*[!0-9]*) echo 'timeout must be a positive integer' >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] && [ "$TIMEOUT" -le 120 ] || { echo 'timeout must be in 1..120' >&2; exit 2; }
[ -f "$PROJECT/project.godot" ] || { echo 'not a project root' >&2; exit 2; }
[ -x "$GODOT" ] || command -v "$GODOT" >/dev/null 2>&1 || { echo 'Godot not found' >&2; exit 2; }
PROJECT=$(CDPATH= cd -- "$PROJECT" && pwd) || exit 2
mkdir -p "$OUT" "$(dirname "$LOCK")" || exit 2
OUT=$(CDPATH= cd -- "$OUT" && pwd) || exit 2
STAGE=$(mktemp -d "$PROJECT/work/tmp/race-entry-stage.XXXXXX") || exit 2
cleanup() { [ "$KEEP" = 1 ] || rm -rf "$STAGE"; }
trap cleanup EXIT HUP INT TERM
if command -v rsync >/dev/null 2>&1; then
	rsync -a --exclude=.git --exclude=.godot --exclude=work --exclude=__pycache__ --exclude='*.pyc' "$PROJECT"/ "$STAGE"/ || exit 2
else
	(cd "$PROJECT" && tar --exclude=./.git --exclude=./.godot --exclude=./work --exclude=__pycache__ --exclude='*.pyc' -cf - .) | (cd "$STAGE" && tar -xf -) || exit 2
fi
mkdir -p "$STAGE/home" "$STAGE/tmp" "$STAGE/cache" "$STAGE/config" "$STAGE/data" || exit 2
export HOME="$STAGE/home" TMPDIR="$STAGE/tmp" XDG_CACHE_HOME="$STAGE/cache" XDG_CONFIG_HOME="$STAGE/config" XDG_DATA_HOME="$STAGE/data"
(
	cd "$STAGE" || exit 2
	shasum -a 256 scenes/main_menu.tscn src/boot/main_menu.gd scenes/race.tscn \
		src/presentation/race_world.gd tools/race_entry_lab/run_validation.sh \
		tools/race_entry_lab/race_entry_lab.gd tools/race_entry_lab/menu_render_proof.gd
) > "$OUT/input-sha256.txt" || exit 2
run_godot() {
	log=$1; shift
	: >"$log"
	/usr/bin/lockf -k -w -t 600 "$LOCK" timeout -k 5 "$TIMEOUT" "$@" >>"$log" 2>&1
}
error_re='^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'
version=$(run_godot "$OUT/version.log" "$GODOT" --version; tail -n 1 "$OUT/version.log")
case "$version" in *4.7.2.stable.official.ed1daf0bf*) ;; *) echo "not pinned engine: $version" >&2; exit 2 ;; esac
status=0
run_godot "$OUT/import.log" "$GODOT" --headless --path "$STAGE" --import || status=1
if grep -nE "$error_re" "$OUT/import.log"; then status=1; fi
if [ "$status" -eq 0 ]; then
	run_godot "$OUT/headless.log" "$GODOT" --headless --fixed-fps 60 --path "$STAGE" --script res://tools/race_entry_lab/race_entry_lab.gd || status=1
	grep '^RACE_ENTRY_RESULT .*"pass":true' "$OUT/headless.log" >/dev/null || status=1
	if grep -nE "$error_re" "$OUT/headless.log"; then status=1; fi
fi
if [ "$status" -eq 0 ]; then
	run_godot "$OUT/render.log" "$GODOT" --path "$STAGE" --rendering-method gl_compatibility --script res://tools/race_entry_lab/menu_render_proof.gd -- --output-dir="$OUT/render" || status=1
	grep '^RACE_ENTRY_RENDER_RESULT .*"status":"pass"' "$OUT/render.log" >/dev/null || status=1
	grep '"captures":3' "$OUT/render.log" >/dev/null || status=1
	if grep -nE "$error_re" "$OUT/render.log"; then status=1; fi
fi
if [ "$status" -eq 0 ]; then
	if run_godot "$OUT/render-negative.log" "$GODOT" --path "$STAGE" --rendering-method gl_compatibility --script res://tools/race_entry_lab/menu_render_proof.gd -- --output-dir="$OUT/render-negative" --expect-failure; then
		negative_rc=0
		status=1
	else
		negative_rc=$?
	fi
	# Expected refusal must be nonzero, while no engine error is acceptable.
	[ "$negative_rc" -ne 0 ] || status=1
	grep '^RACE_ENTRY_RENDER_RESULT .*"status":"defect"' "$OUT/render-negative.log" >/dev/null || status=1
	grep '"injected_defect":"race_entry_hidden"' "$OUT/render-negative.log" >/dev/null || status=1
	if grep -E "$error_re" "$OUT/render-negative.log" | grep -v 'race entry menu render: race_entry_hidden'; then status=1; fi
fi
grep -hE '^RACE_ENTRY_(RESULT|RENDER_RESULT) ' "$OUT/headless.log" "$OUT/render.log" "$OUT/render-negative.log" 2>/dev/null || true
printf 'race_entry_status=%s artifacts=%s scratch=%s\n' "$status" "$OUT" "$STAGE"
[ "$KEEP" = 1 ] || true
exit "$status"
