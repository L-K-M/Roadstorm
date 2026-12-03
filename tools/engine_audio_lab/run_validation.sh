#!/bin/sh
# Roadstorm engine-family loop candidate runner. No Git or shared cache writes.
# Stages only this lab and the committed engine WAVs in a fresh directory under work/.
# Usage: tools/engine_audio_lab/run_validation.sh [--private-dir FRESH_DIR]
#        [--log FILE] [--timeout SECONDS] [--overall-timeout SECONDS]
set -u
SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$SCRIPT_DIR/../.." && pwd)
PRIVATE=""
LOG=""
TIMEOUT=120
OVERALL=300
usage() {
	printf '%s\n' 'Usage: run_validation.sh [--private-dir FRESH_DIR] [--log FILE] [--timeout SECONDS] [--overall-timeout SECONDS]'
}
while [ $# -gt 0 ]; do
	case "$1" in
		--private-dir) [ $# -ge 2 ] || exit 2; PRIVATE=$2; shift 2 ;;
		--log) [ $# -ge 2 ] || exit 2; LOG=$2; shift 2 ;;
		--timeout) [ $# -ge 2 ] || exit 2; TIMEOUT=$2; shift 2 ;;
		--overall-timeout) [ $# -ge 2 ] || exit 2; OVERALL=$2; shift 2 ;;
		-h|--help) usage; exit 0 ;;
		*) usage >&2; exit 2 ;;
	esac
done
case "$TIMEOUT:$OVERALL" in *[!0-9:]*|:*|*:) echo 'FAIL: timeouts must be positive integers' >&2; exit 2 ;; esac
[ "$TIMEOUT" -gt 0 ] && [ "$OVERALL" -gt 0 ] || exit 2
if [ -z "$PRIVATE" ]; then
	mkdir -p "$ROOT/work" || exit 2
	PRIVATE=$(mktemp -d "$ROOT/work/engine-audio-lab-XXXXXX") || exit 2
else
	case "$PRIVATE" in /*) ;; *) PRIVATE="$ROOT/$PRIVATE" ;; esac
	if [ -e "$PRIVATE" ]; then echo "FAIL: private directory already exists: $PRIVATE" >&2; exit 2; fi
	mkdir -p "$(dirname -- "$PRIVATE")" || exit 2
	mkdir "$PRIVATE" || exit 2
fi
# Only ignored work/ is accepted, so the runner cannot overwrite live assets.
case "$(CDPATH= cd -- "$PRIVATE" && pwd -P)" in
	"$ROOT/work"/*) ;;
	*) echo 'FAIL: --private-dir must be a fresh path under work/' >&2; exit 2 ;;
esac
if [ -n "$LOG" ]; then
	case "$LOG" in /*) ;; *) LOG="$ROOT/$LOG" ;; esac
	case "$LOG" in "$ROOT/work/"*) ;; *) echo 'FAIL: --log must be under work/' >&2; exit 2 ;; esac
	mkdir -p "$(dirname -- "$LOG")" || exit 2
	: >"$LOG" || exit 2
else
	LOG="$PRIVATE/runner.log"
	: >"$LOG"
fi
# Portable outer watchdog. Every Python child also has its own subprocess timeout.
(
	sleep "$OVERALL"
	echo 'FAIL: overall timeout' >>"$LOG"
	kill -TERM $$ 2>/dev/null
) >/dev/null 2>&1 &
WATCH=$!
trap 'kill "$WATCH" 2>/dev/null || true' EXIT HUP INT TERM
run_step() {
	name=$1
	shift
	printf '\n[engine-audio-lab] %s\n' "$name" >>"$LOG"
	(cd "$PRIVATE" && python3 - "$TIMEOUT" "$@" <<'PY'
import subprocess
import sys
limit = float(sys.argv[1])
try:
    result = subprocess.run(sys.argv[2:], timeout=limit, capture_output=True, text=True)
except subprocess.TimeoutExpired:
    print('FAIL: step timeout')
    raise SystemExit(124)
print(result.stdout, end='')
print(result.stderr, end='', file=sys.stderr)
raise SystemExit(result.returncode)
PY
	) >>"$LOG" 2>&1
}
mkdir -p "$PRIVATE/tools/engine_audio_lab" "$PRIVATE/assets/audio/engines" \
	"$PRIVATE/committed/audio/engines" "$PRIVATE/repeat/audio/engines" || exit 2
cp "$ROOT"/tools/engine_audio_lab/*.py "$ROOT"/tools/engine_audio_lab/*.json \
	"$ROOT"/tools/engine_audio_lab/*.md "$ROOT"/tools/engine_audio_lab/*.sh \
	"$PRIVATE/tools/engine_audio_lab/" || exit 2
if [ ! -d "$ROOT/assets/audio/engines" ]; then
	echo 'FAIL: committed engine asset directory is missing' >&2
	exit 2
fi
cp "$ROOT"/assets/audio/engines/* "$PRIVATE/committed/audio/engines/" || exit 2
STATUS=0
run_step render python3 tools/engine_audio_lab/render_engine_loops.py \
	--repeat-dir repeat/audio/engines || STATUS=1
for path in "$PRIVATE"/committed/audio/engines/*; do
	name=$(basename "$path")
	if [ ! -f "$PRIVATE/assets/audio/engines/$name" ]; then
		echo "[engine-audio-lab] FAIL: missing rendered $name" >>"$LOG"
		STATUS=1
	elif ! cmp -s "$path" "$PRIVATE/assets/audio/engines/$name"; then
		echo "[engine-audio-lab] FAIL: rendered $name differs from committed" >>"$LOG"
		STATUS=1
	fi
done
run_step technical_check python3 tools/engine_audio_lab/check_engine_loops.py --case all || STATUS=1
run_step deliberate_failure python3 tools/engine_audio_lab/check_engine_loops.py --case intentional_failure || STATUS=1
# A green failure probe would have exited zero, but require its explicit proof too.
if ! grep -q 'INTENTIONAL_FAILURE_PROOF .*"pass": true' "$LOG"; then
	echo '[engine-audio-lab] FAIL: missing deliberate-failure proof' >>"$LOG"
	STATUS=1
fi
if ! grep -q 'CHECKS_TOTAL=1 CHECKS_FAILED=0' "$LOG"; then
	echo '[engine-audio-lab] FAIL: technical check did not pass' >>"$LOG"
	STATUS=1
fi
if [ "$STATUS" -eq 0 ]; then
	printf '\n[engine-audio-lab] PASS (isolated project: %s)\n' "$PRIVATE" >>"$LOG"
else
	printf '\n[engine-audio-lab] FAIL (isolated project: %s)\n' "$PRIVATE" >>"$LOG"
fi
tail -n 120 "$LOG"
exit "$STATUS"
