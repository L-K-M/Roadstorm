#!/bin/sh
# Roadstorm Racer! - headless build-identifier check for the Licenses screen.
#
# Ownership: tools/release_package/**.
#
# Copies --project into a private scratch directory (an existing .godot import
# cache is copied too, so a frozen export snapshot does not need a full
# re-import), imports it headlessly, then runs build_identity_checks.gd twice:
#   * the pass case, which must exit 0 with no engine/script error lines;
#   * the deliberate-failure probe (--probe-failure), which must exit nonzero
#     and print the altered-footer FAIL line.
# The source project is never written. TMPDIR and XDG directories point into
# the scratch directory; HOME is never changed.
#
# Usage:
#   run_build_identity_check.sh --project DIR [--expect stamped|unstamped]
#       [--expect-commit SHA] [--godot BIN] [--timeout SECONDS] [--lock FILE]
#       [--work DIR]
#
# --lock wraps every engine call in /usr/bin/lockf on FILE so runs serialize
# with other Godot jobs on a shared host. --work must not exist; it defaults to
# a fresh mktemp directory.
#
# Exit codes: 0 = both cases behaved as expected, 1 = a case failed,
# 2 = bad arguments or unusable engine.

set -u

SCRIPT_DIR=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
PROJECT=""
EXPECT=""
EXPECT_COMMIT=""
GODOT_BIN=${GODOT_BIN:-/opt/homebrew/bin/godot}
TIMEOUT=300
LOCK=""
WORK=""

die() { printf '[build-identity] %s\n' "$2" >&2; exit "$1"; }

while [ $# -gt 0 ]; do
	case "$1" in
	--project) [ $# -ge 2 ] || die 2 "--project needs a directory"; PROJECT=$2; shift 2 ;;
	--expect) [ $# -ge 2 ] || die 2 "--expect needs stamped|unstamped"; EXPECT=$2; shift 2 ;;
	--expect-commit) [ $# -ge 2 ] || die 2 "--expect-commit needs a SHA"; EXPECT_COMMIT=$2; shift 2 ;;
	--godot) [ $# -ge 2 ] || die 2 "--godot needs a binary"; GODOT_BIN=$2; shift 2 ;;
	--timeout) [ $# -ge 2 ] || die 2 "--timeout needs seconds"; TIMEOUT=$2; shift 2 ;;
	--lock) [ $# -ge 2 ] || die 2 "--lock needs a file"; LOCK=$2; shift 2 ;;
	--work) [ $# -ge 2 ] || die 2 "--work needs a directory"; WORK=$2; shift 2 ;;
	-h|--help) sed -n '2,26p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
	*) die 2 "unknown argument: $1" ;;
	esac
done

[ -n "$PROJECT" ] && [ -f "$PROJECT/project.godot" ] || die 2 "--project must contain project.godot"
case "$EXPECT" in ""|stamped|unstamped) : ;; *) die 2 "--expect needs stamped|unstamped" ;; esac
[ -x "$GODOT_BIN" ] || die 2 "engine not executable: $GODOT_BIN"
case "$TIMEOUT" in ''|*[!0-9]*) die 2 "--timeout must be whole seconds" ;; esac

if [ -z "$WORK" ]; then
	WORK=$(mktemp -d "${TMPDIR:-/tmp}/build-identity.XXXXXX") || die 2 "cannot create a work directory"
else
	[ -e "$WORK" ] && die 2 "--work already exists: $WORK"
	mkdir -p "$WORK" || die 2 "cannot create $WORK"
fi
STAGE="$WORK/project"
mkdir -p "$STAGE" "$WORK/tmp" "$WORK/cache" "$WORK/data" "$WORK/config" || die 2 "cannot create scratch directories"
# Copy everything except VCS metadata and private work trees.
(cd "$PROJECT" && tar -cf - --exclude ./.git --exclude ./work .) | (cd "$STAGE" && tar -xf -) \
	|| die 2 "cannot stage the project copy"

run_engine() {
	_log=$1; shift
	if [ -n "$LOCK" ]; then
		/usr/bin/lockf -t "$TIMEOUT" "$LOCK" timeout -k 5 "$TIMEOUT" env TMPDIR="$WORK/tmp" \
			XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$WORK/data" XDG_CONFIG_HOME="$WORK/config" \
			"$GODOT_BIN" --headless --path "$STAGE" "$@" >"$_log" 2>&1
	else
		timeout -k 5 "$TIMEOUT" env TMPDIR="$WORK/tmp" \
			XDG_CACHE_HOME="$WORK/cache" XDG_DATA_HOME="$WORK/data" XDG_CONFIG_HOME="$WORK/config" \
			"$GODOT_BIN" --headless --path "$STAGE" "$@" >"$_log" 2>&1
	fi
}

has_engine_errors() {
	grep -E 'SCRIPT ERROR|Parse Error|^ERROR:' "$1" >/dev/null 2>&1
}

run_engine "$WORK/import.log" --import
status=$?
if [ "$status" -ne 0 ] || has_engine_errors "$WORK/import.log"; then
	printf '[build-identity] FAIL import (exit %s; see %s)\n' "$status" "$WORK/import.log" >&2
	exit 1
fi

set -- --script res://tools/release_package/build_identity_checks.gd --
[ -n "$EXPECT" ] && set -- "$@" --expect "$EXPECT"
[ -n "$EXPECT_COMMIT" ] && set -- "$@" --expect-commit "$EXPECT_COMMIT"

run_engine "$WORK/pass.log" "$@"
pass_status=$?
cat "$WORK/pass.log"
result=0
if [ "$pass_status" -ne 0 ] || has_engine_errors "$WORK/pass.log" || ! grep -q '^\[build-identity\] summary checks=[0-9]* failed=0$' "$WORK/pass.log"; then
	printf '[build-identity] FAIL pass case (exit %s)\n' "$pass_status" >&2
	result=1
fi

run_engine "$WORK/probe.log" "$@" --probe-failure
probe_status=$?
if [ "$probe_status" -eq 0 ] || ! grep -q 'FAIL footer_matches_project_stamp' "$WORK/probe.log"; then
	printf '[build-identity] FAIL deliberate-failure probe was not detected (exit %s)\n' "$probe_status" >&2
	result=1
else
	printf '[build-identity] probe detected (exit %s): footer_matches_project_stamp failed as intended\n' "$probe_status"
fi

printf '[build-identity] work=%s result=%s\n' "$WORK" "$([ "$result" -eq 0 ] && echo PASS || echo FAIL)"
exit "$result"
