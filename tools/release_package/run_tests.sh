#!/bin/sh
# Roadstorm Racer! - release package assembler test runner.
#
# Ownership: tools/release_package/**.
#
# 1. Runs the standard-library suite (python3 -I -B) against the real assembler.
# 2. Checks the committed icon against its generator.
# 3. Deliberate-failure probes: runs the same suite against mutated copies of
#    assemble.py that (a) mark every archive distributable, (b) accept any
#    build stamp, unstamped working-tree builds included, (c) stop comparing
#    snapshot files with the committed archive, (d) call any blocked build a
#    development pre-release, (e) allow a development pre-release without a
#    SemVer pre-release version, (f) describe a development pre-release as
#    a distribution candidate in its README, and (g) skip the registry check
#    that refuses rejected or unapproved release-included assets. Each mutant
#    must fail the suite, and specifically the test named for its refusal
#    mode; a mutant that passes means the suite no longer guards that mode.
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
old = "status = distribution_status(ctx[\"blockers\"])"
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

# Development pre-release state (owner decision 2026-12-07): only open
# platform-verification and rights-audit gates may leave a build publishable
# as a pre-release, it needs a pre-release version, and it must say so.
probe prerelease-on-any-blocker test_open_publication_side_gate_keeps_not_for_distribution '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "    if all(blocker[\"id\"].startswith(\"gate:\") and blocker[\"id\"][len(\"gate:\"):] in PRERELEASE_OPEN_GATES\n"
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "    if True or all(blocker[\"id\"] in ()\n"))
'

probe prerelease-any-version test_prerelease_requires_a_prerelease_version '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "    if not ctx[\"identity\"][\"prerelease\"] and any("
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "    if False and any("))
'

probe prerelease-unlabelled test_publication_authorized_with_platform_and_rights_gates_open_is_a_development_prerelease '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "    if status == DEVELOPMENT_PRERELEASE:\n        return wrap(\"STATUS: DEVELOPMENT PRE-RELEASE."
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "    if False:\n        return wrap(\"STATUS: DEVELOPMENT PRE-RELEASE."))
'

# A registry entry marked for release without an approved review or a
# complete owner approval must be refused by the assembler itself.
probe registry-release-unchecked test_rejected_entry_marked_for_release_is_refused '
import sys
src = open(sys.argv[1], encoding="utf-8").read()
old = "    registry_problems = release_inclusion_problems(registry, source.has)\n"
assert src.count(old) == 1
open(sys.argv[2], "w", encoding="utf-8").write(src.replace(old, "    registry_problems = []\n"))
'

if [ "$result" -eq 0 ]; then
	printf '[release-package] RESULT: PASS\n'
else
	printf '[release-package] RESULT: FAIL\n'
fi
exit "$result"
