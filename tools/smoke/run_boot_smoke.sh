#!/bin/sh
# Roadstorm Racer! - boot smoke test runner (wrapper).
#
# Ownership: tools/smoke/**. This is the supported entry point for the M0
# headless boot smoke check (PLAN.md M0.2/M0.4, verification matrix T01).
#
# Why a wrapper: tools/smoke/boot_smoke.gd can only observe the engine from
# inside its own process. A runtime script error (an exception thrown from a
# script that still parses) prints SCRIPT ERROR / ERROR: lines but otherwise
# leaves the shell running, so the smoke check used to exit 0 while the log
# showed the error (Opus review finding 3). This wrapper therefore:
#   1. checks that the Godot binary is the exact pinned official build
#      (`godot --version` vs the version string recorded in
#      tools/toolchain/pin/engine.txt, mirrored below as a fallback);
#   2. imports a private project copy to build Godot's script-class cache;
#   3. runs the smoke check headless on that copy and requires its completion
#      marker, a zero exit and an engine log free of script errors;
#   4. requires the menu's stable ready marker (MENU_READY_MARKER below)
#      exactly once in the real engine log, after the boot handoff line.
#
# tools/smoke/fault_injection.sh proves the failing paths (parse error,
# runtime errors, detached script) on isolated snapshot copies.
#
# Usage:
#   tools/smoke/run_boot_smoke.sh                    run the check
#   tools/smoke/run_boot_smoke.sh --expect-failure   pass a user flag through
#   tools/smoke/run_boot_smoke.sh --project <dir>    check another checkout/snapshot
#   GODOT_BIN=/path/to/godot tools/smoke/run_boot_smoke.sh
#
# Arguments other than --project/--help are forwarded to the smoke script as
# user arguments (after godot's `--` separator).
#
# Exit codes: 0 = passed, 1 = a check failed, 2 = the wrapper could not run.
# Original project code under the Unlicense.

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
DEFAULT_PROJECT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"

PROJECT_DIR="${PROJECT_DIR:-$DEFAULT_PROJECT_DIR}"
GODOT_BIN="${GODOT_BIN:-}"

# Mirrored from tools/toolchain/pin/engine.txt (version_string=...). The pin
# file is owned by tools/toolchain/** and is only read here, never written.
PINNED_VERSION_STRING="4.7.2.stable.official.ed1daf0bf"

# Engine-reported script errors. A clean run of this check prints none of
# these; tools/smoke/fault_injection.sh verifies that on every case.
ERROR_PATTERN='SCRIPT ERROR|Failed to load script|Parse Error|^ERROR:|^USER ERROR:'

# The single line main_menu.gd::_ready prints as its last statement. The
# exported-package launch probe requires the same line
# (tools/export_smoke/lib/common.sh ES_MENU_READY_MARKER). The smoke flow
# enters the menu exactly once, so exactly one occurrence is expected.
MENU_READY_MARKER='[menu] main menu ready'
BOOT_HANDOFF_PREFIX='[boot] handing off to menu'

log() {
	echo "[run-boot-smoke] $*"
}

die() {
	# die <exit-code> <message...>
	code="$1"
	shift
	log "FAIL: $*" >&2
	exit "$code"
}

# --- argument handling ------------------------------------------------------
while [ $# -gt 0 ]; do
	case "$1" in
	--project)
		[ $# -ge 2 ] || die 2 "--project needs a directory argument"
		PROJECT_DIR="$2"
		shift 2
		;;
	--project=*)
		PROJECT_DIR="${1#--project=}"
		shift
		;;
	-h|--help)
		sed -n '2,32p' "$0" | sed 's/^# \{0,1\}//'
		exit 0
		;;
	*)
		# Everything else is a user argument for the smoke script.
		break
		;;
	esac
done

[ -n "$GODOT_BIN" ] || GODOT_BIN="$(command -v godot 2>/dev/null || true)"
[ -n "$GODOT_BIN" ] || die 2 "no Godot binary found; set GODOT_BIN"
[ -x "$GODOT_BIN" ] || [ "$GODOT_BIN" = "godot" ] || die 2 "'$GODOT_BIN' is not executable"
[ -d "$PROJECT_DIR" ] || die 2 "project directory '$PROJECT_DIR' does not exist"
[ -f "$PROJECT_DIR/project.godot" ] || die 2 "'$PROJECT_DIR' has no project.godot"
[ -f "$PROJECT_DIR/tools/smoke/boot_smoke.gd" ] || die 2 "'$PROJECT_DIR' has no tools/smoke/boot_smoke.gd"
# The import step shells out to the wrapper's own ci.sh; a missing entry
# point is an unusable wrapper (exit 2), not a failed check (exit 1).
[ -f "$DEFAULT_PROJECT_DIR/tools/ci/ci.sh" ] || die 2 "'$DEFAULT_PROJECT_DIR' has no tools/ci/ci.sh"

# --- 1. exact pinned official build check -----------------------------------
actual_version="$("$GODOT_BIN" --version 2>/dev/null)" || actual_version=""
[ -n "$actual_version" ] || die 2 "could not run '$GODOT_BIN --version'"

PIN_FILE="$PROJECT_DIR/tools/toolchain/pin/engine.txt"
if [ -f "$PIN_FILE" ]; then
	recorded="$(sed -n 's/^version_string=//p' "$PIN_FILE" | head -n 1)"
	[ -n "$recorded" ] && PINNED_VERSION_STRING="$recorded"
fi
if [ "$actual_version" != "$PINNED_VERSION_STRING" ]; then
	log "engine reports version '$actual_version'" >&2
	die 1 "engine is not the pinned build '$PINNED_VERSION_STRING'"
fi
log "engine is the pinned build: $PINNED_VERSION_STRING"

# --- 2. import an isolated copy, including on a cold checkout ---------------
mkdir -p "$DEFAULT_PROJECT_DIR/work" || die 2 "could not prepare scratch parent"
SCRATCH_DIR="$(mktemp -d "$DEFAULT_PROJECT_DIR/work/boot-smoke.XXXXXX")" || die 2 "could not create scratch directory"
trap 'rm -rf "$SCRATCH_DIR"' EXIT
mkdir -p "$SCRATCH_DIR/home" "$SCRATCH_DIR/tmp" || die 2 "could not prepare scratch directory"
run_isolated() {
	env HOME="$SCRATCH_DIR/home" TMPDIR="$SCRATCH_DIR/tmp" \
		XDG_CACHE_HOME="$SCRATCH_DIR/cache" XDG_CONFIG_HOME="$SCRATCH_DIR/config" \
		XDG_DATA_HOME="$SCRATCH_DIR/data" "$@"
}

log "importing a private project copy"
run_isolated env ROADSTORM_CI_COPY_BASE="$SCRATCH_DIR/project-copy" \
	ROADSTORM_CI_LOG_BASE="$SCRATCH_DIR/logs" \
	sh "$DEFAULT_PROJECT_DIR/tools/ci/ci.sh" --project "$PROJECT_DIR" \
	--godot "$GODOT_BIN" --out "$SCRATCH_DIR" import ||
	die 1 "headless import failed"

# --- 3. run the smoke check and verify the engine output -------------------
LOG_FILE="$SCRATCH_DIR/boot-smoke.log"
run_isolated "$GODOT_BIN" --headless --path "$SCRATCH_DIR/project-copy" \
	--script res://tools/smoke/boot_smoke.gd -- "$@" >"$LOG_FILE" 2>&1
status=$?
cat "$LOG_FILE"

if grep -Eq "$ERROR_PATTERN" "$LOG_FILE"; then
	log "the engine reported script errors:" >&2
	grep -En "$ERROR_PATTERN" "$LOG_FILE" >&2
	die 1 "engine output contains script errors (see above)"
fi

if [ "$status" -ne 0 ]; then
	die 1 "smoke check exited with status $status"
fi
grep -q '^\[boot-smoke\] PASS:' "$LOG_FILE" ||
	die 1 "engine exited before the boot check reported completion"

# The in-process check cannot read its own output, so the ready marker is
# asserted here against the captured engine log: present exactly once, as a
# whole line, and after the boot scene handed off to the menu.
marker_count="$(grep -Fxc "$MENU_READY_MARKER" "$LOG_FILE")"
[ "$marker_count" -eq 1 ] ||
	die 1 "menu ready marker '$MENU_READY_MARKER' appears $marker_count time(s) in the engine log, expected exactly 1"
handoff_line="$(grep -Fn "$BOOT_HANDOFF_PREFIX" "$LOG_FILE" | head -n 1 | cut -d: -f1)"
marker_line="$(grep -Fxn "$MENU_READY_MARKER" "$LOG_FILE" | head -n 1 | cut -d: -f1)"
[ -n "$handoff_line" ] ||
	die 1 "boot handoff line '$BOOT_HANDOFF_PREFIX' is missing from the engine log"
[ "$marker_line" -gt "$handoff_line" ] ||
	die 1 "menu ready marker (line $marker_line) precedes the boot handoff (line $handoff_line)"
log "menu ready marker found once, after the boot handoff (log line $marker_line)"

log "PASS: boot smoke check passed with no script errors in the engine output"
exit 0
