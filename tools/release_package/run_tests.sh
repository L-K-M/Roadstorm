#!/bin/sh
# Roadstorm Racer! - release package assembler test runner.
#
# Ownership: tools/release_package/**.
#
# 1. Runs the standard-library suite (python3 -I -B) against the real assembler.
# 2. Checks the committed icon against its generator.
# 3. Deliberate-failure probes: runs the same suite against mutated copies of
#    assemble.py that (a) mark every archive distributable, (b) accept any
#    build stamp, unstamped working-tree builds included, and (c) stop
#    comparing snapshot files with the committed archive. Each mutant must
#    fail the suite, and specifically the test named for its refusal mode; a
#    mutant that passes means the suite no longer guards that mode.
#
# Usage: tools/release_package/run_tests.sh   (from any directory)
# Exit codes: 0 = suite passed and every probe was detected, 1 = otherwise.

set -u

HERE=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
ROOT=$(CDPATH= cd -- "$HERE/../.." && pwd)
PY=${PYTHON:-python3}
# -I isolates the interpreter (and so ignores PYTHONDONTWRITEBYTECODE); -B
# keeps it from writing __pycache__ into the checkout it imports from.
WORK=$(mktemp -d "${TMPDIR:-/tmp}/release-package-probe.XXXXXX") || exit 1
trap 'rm -rf "$WORK"' EXIT HUP INT TERM
result=0

printf '[release-package] suite: %s -I -B tools/release_package/test_assemble.py\n' "$PY"
if (cd "$ROOT" && "$PY" -I -B tools/release_package/test_assemble.py) >"$WORK/suite.log" 2>&1; then
	printf '[release-package] suite PASS (%s)\n' "$(grep -E '^Ran [0-9]+ tests' "$WORK/suite.log")"
else
	cat "$WORK/suite.log"
	printf '[release-package] suite FAIL\n'
	result=1
fi

if (cd "$ROOT" && "$PY" -I -B tools/release_package/icon.py --check assets/branding/roadstorm_icon.svg); then
	:
else
	result=1
fi

# probe <name> <test that must fail> <python replacement program>
probe() {
	_name=$1
	_expect=$2
	_mutant="$WORK/assemble-$_name.py"
	if ! "$PY" -I -B -c "$3" "$HERE/assemble.py" "$_mutant"; then
		printf '[release-package] probe %s: could not build the mutant (pattern missing)\n' "$_name"
		result=1
		return
	fi
	if (cd "$ROOT" && RELEASE_PACKAGE_ASSEMBLE="$_mutant" "$PY" -I -B tools/release_package/test_assemble.py) >"$WORK/probe-$_name.log" 2>&1; then
		printf '[release-package] probe %s NOT DETECTED: the suite passed a broken assembler\n' "$_name"
		result=1
	elif ! grep -Eq "^(FAIL|ERROR): $_expect " "$WORK/probe-$_name.log"; then
		printf '[release-package] probe %s NOT DETECTED by %s\n' "$_name" "$_expect"
		result=1
	else
		printf '[release-package] probe %s detected by %s (%s)\n' "$_name" "$_expect" "$(grep -E '^FAILED' "$WORK/probe-$_name.log" | tail -n 1)"
	fi
}

probe always-distributable test_smoke_build_is_labelled_not_for_distribution_with_blockers '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "status = NOT_FOR_DISTRIBUTION if ctx[\"blockers\"] else DISTRIBUTION_CANDIDATE"
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "status = DISTRIBUTION_CANDIDATE"))
'

# The mutant trusts any stamp (placeholder, commit and date checks all
# bypassed), so an unstamped package really assembles; the refusal test must
# fail on its exit code, not merely on a changed message.
probe accept-unstamped test_refuses_unstamped_working_tree_build '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "    stamp = parse_build_stamp(stamp_bytes)\n"
assert src.count(old) == 1
new = ("    stamp = {\"source_commit\": args.source_commit, \"source_commit_date\": \"2026-12-06T10:20:30+00:00\",\n"
       "             \"commit_time_utc\": _dt.datetime(2026, 12, 6, 10, 20, 30, tzinfo=_dt.timezone.utc)}\n")
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, new))
'

probe unbound-snapshot test_gates_closed_in_the_snapshot_after_the_smoke_run_are_refused '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "if data != self._tar.extractfile(self._members[relative]).read():"
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "if False:"))
'

if [ "$result" -eq 0 ]; then
	printf '[release-package] RESULT: PASS\n'
else
	printf '[release-package] RESULT: FAIL\n'
fi
exit "$result"
