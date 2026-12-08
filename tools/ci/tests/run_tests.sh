#!/bin/sh
# Roadstorm Racer! - self-tests for the tools/ci shell layer.
#
# Ownership: tools/ci/** only (PLAN.md "How agents execute the plan").
#
# What this covers, and why it is worth having: `ci.sh validate` proves the
# project is sound, and `ci.sh test` proves the engine checks fail correctly,
# but nothing proved that the TOOLING's own logic works -- the pin parser, the
# digest comparison, the viewport override and the argument validation. Those
# are exactly the places where a silent no-op would let a bad artifact through
# (PLAN.md M0.1: "Verify before installation") or report a capture at the wrong
# resolution as a success (PLAN.md M0.6, machine-inventory finding 9).
#
# Design rules:
#   * Hermetic. No network and no display. The base suite uses no engine and
#     does not read the checkout's Git index; the tracked-output cases create
#     their own throwaway Git repository/index in the private temporary
#     directory, and the export end-to-end cases run only when a matching Godot
#     and the pinned templates are installed. Everything runs in a private
#     temporary directory that is removed on exit.
#   * Each case states what it expects, so a case that silently stops checking
#     is a failure rather than a pass.
#   * Both directions are covered: a check that must PASS is shown passing, and
#     an injected defect is shown failing. A suite that only ever sees the happy
#     path proves nothing (PLAN.md M0.4).
#
# Usage:
#   tools/ci/tests/run_tests.sh
#   TOOLS_CI_DIR=/path/to/tools/ci tools/ci/tests/run_tests.sh
#
# Exit codes: 0 = every case behaved as expected, 1 = a case misbehaved,
# 2 = the harness could not run.
# Original project code under the Unlicense.

set -u

TESTS_DIR="$(cd "$(dirname "$0")" && pwd)"
TOOLS_CI_DIR="${TOOLS_CI_DIR:-$(cd "$TESTS_DIR/.." && pwd)}"
PROJECT_DIR="${PROJECT_DIR:-$(cd "$TOOLS_CI_DIR/../.." && pwd)}"

CI_SH="$TOOLS_CI_DIR/ci.sh"
COMMON_SH="$TOOLS_CI_DIR/lib/common.sh"
PIN_FILE="$TOOLS_CI_DIR/pin/engine.txt"

CASES_RUN=0
CASES_OK=0

log() { printf '[ci-selftest] %s\n' "$*"; }
die() {
	_code="$1"
	shift
	log "FAIL: $*" >&2
	exit "$_code"
}

[ -f "$CI_SH" ] || die 2 "missing entry point: $CI_SH"
[ -f "$COMMON_SH" ] || die 2 "missing helpers: $COMMON_SH"
[ -f "$PIN_FILE" ] || die 2 "missing engine pin: $PIN_FILE"

if command -v shasum >/dev/null 2>&1; then
	SHA512_CMD="shasum -a 512"
elif command -v sha512sum >/dev/null 2>&1; then
	SHA512_CMD="sha512sum"
else
	die 2 "no sha512 utility on PATH (need shasum or sha512sum)"
fi

WORK_DIR="$(mktemp -d "${TMPDIR:-/tmp}/roadstorm-ci-selftest.XXXXXX" 2>/dev/null)" ||
	die 2 "could not create a temporary working directory"
trap 'rm -rf "$WORK_DIR"' EXIT INT TERM

# Normalise the working directory to a clean absolute path. A TMPDIR that ends
# in a slash (macOS sets TMPDIR=/var/folders/.../T/, so the template above
# yields a path containing "//") makes the pinned engine fail to resolve its
# user-data path: measured, the import then exits with
#   "ERROR: Could not create ObjectDB Snapshots directory:
#     user://private/var/.../<project copy>"
# which would fail the engine-backed cases for a reason that has nothing to do
# with the tooling. `cd` + `pwd` collapses the duplicate separators and resolves
# the /var -> /private/var symlink; the same normalisation is why
# scripts/runtime_error_gate.sh does it too.
WORK_DIR="$(cd "$WORK_DIR" 2>/dev/null && pwd)" ||
	die 2 "could not resolve the temporary working directory to an absolute path"
[ -d "$WORK_DIR" ] || die 2 "temporary working directory disappeared: $WORK_DIR"

log "tooling: $TOOLS_CI_DIR"
log "project: $PROJECT_DIR"
log "workdir: $WORK_DIR"

# Every ci.sh invocation names the project explicitly, so this suite also runs
# against a relocated copy of the tooling (which is how the injected-defect
# cases below were checked) instead of depending on where it was invoked from.
ci() {
	sh "$CI_SH" --project "$PROJECT_DIR" "$@"
}

# hex_is <value> <length> : true when the value is exactly <length> lowercase
# hexadecimal characters. Counting with wc rather than a `?` glob keeps the
# expectation readable and independent of how many characters were typed.
hex_is() {
	[ "$(printf '%s' "$1" | wc -c | tr -d ' ')" = "$2" ] || return 1
	case "$1" in
		*[!0-9a-f]*) return 1 ;;
	esac
	return 0
}

# ---------------------------------------------------------------------------
# Case runner
# ---------------------------------------------------------------------------
# expect_case <description> <expected-exit> <command...>
expect_case() {
	_desc="$1"
	_expected="$2"
	shift 2
	CASES_RUN=$((CASES_RUN + 1))
	_output="$("$@" 2>&1)"
	_status=$?
	_ok=no
	if [ "$_expected" = "nonzero" ]; then
		[ "$_status" -ne 0 ] && _ok=yes
	else
		[ "$_status" -eq "$_expected" ] && _ok=yes
	fi
	if [ "$_ok" = "yes" ]; then
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: $_desc"
	log "  expected exit $_expected, observed $_status -> $_ok"
	if [ "$_ok" = "no" ]; then
		printf '%s\n' "$_output" | sed 's/^/  | /' >&2
	fi
	return 0
}

# expect_contains <description> <expected-exit> <needle> <command...>
expect_contains() {
	_desc="$1"
	_expected="$2"
	_needle="$3"
	shift 3
	CASES_RUN=$((CASES_RUN + 1))
	_output="$("$@" 2>&1)"
	_status=$?
	_ok=no
	if [ "$_status" -eq "$_expected" ] && printf '%s\n' "$_output" | grep -qF -- "$_needle"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: $_desc"
	log "  exit $_status (expected $_expected), looking for '$_needle' -> $_ok"
	if [ "$_ok" = "no" ]; then
		printf '%s\n' "$_output" | sed 's/^/  | /' >&2
	fi
	return 0
}

# ---------------------------------------------------------------------------
# 1. The documented command surface (a command that disappears or renames
#    breaks the workflow silently otherwise).
# ---------------------------------------------------------------------------
expect_case "ci.sh help exits 0" 0 ci --help
expect_case "ci.sh commands exits 0" 0 ci commands
expect_contains "help documents verify-engine" 0 "verify-engine" ci --help
expect_contains "help documents install-templates" 0 "install-templates" ci --help
expect_contains "help documents pin" 0 "pin" ci commands
expect_case "ci.sh with an unknown command exits 2" 2 ci definitely-not-a-command

# ---------------------------------------------------------------------------
# 2. The pin is readable and populated.
# ---------------------------------------------------------------------------
PIN_SHA512="$(ci pin --field release_archive_sha512 2>/dev/null)"
PIN_SHA256="$(ci pin --field release_archive_sha256 2>/dev/null)"
PIN_URL="$(ci pin --field release_archive_url 2>/dev/null)"
PIN_TAG="$(ci pin --field tag 2>/dev/null)"

CASES_RUN=$((CASES_RUN + 1))
if hex_is "$PIN_SHA512" 128; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: release_archive_sha512 is 128 lowercase hex chars -> $_ok"
[ "$_ok" = "yes" ] || log "  value: '$PIN_SHA512'" >&2

CASES_RUN=$((CASES_RUN + 1))
if hex_is "$PIN_SHA256" 64; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: release_archive_sha256 is 64 lowercase hex chars -> $_ok"
[ "$_ok" = "yes" ] || log "  value: '$PIN_SHA256'" >&2

CASES_RUN=$((CASES_RUN + 1))
case "$PIN_URL" in
	https://github.com/godotengine/godot/releases/download/*)
		log "case $CASES_RUN: release_archive_url is the official GitHub release asset -> yes"
		CASES_OK=$((CASES_OK + 1))
		;;
	*) log "case $CASES_RUN: release_archive_url is the official GitHub release asset -> no"; log "  value: '$PIN_URL'" >&2 ;;
esac

CASES_RUN=$((CASES_RUN + 1))
case "$PIN_TAG" in
	4.7.2-stable)
		log "case $CASES_RUN: pinned release tag is 4.7.2-stable -> yes"
		CASES_OK=$((CASES_OK + 1))
		;;
	*) log "case $CASES_RUN: pinned release tag is 4.7.2-stable -> no"; log "  value: '$PIN_TAG'" >&2 ;;
esac

expect_case "pin --field with an unknown name exits 2" 2 ci pin --field not-a-field

# ---------------------------------------------------------------------------
# 3. Digest comparison: the pass path, the injected-mismatch path and the
#    unrecorded-pin path. Exercised through the shared helper so the same code
#    `ci.sh verify-engine` uses is the code under test.
# ---------------------------------------------------------------------------
. "$COMMON_SH" >/dev/null 2>&1 || die 2 "could not source $COMMON_SH"

# The warning allow-list is looked up relative to $CI_TOOLS_DIR, which ci.sh sets
# before it sources common.sh. This suite sources common.sh directly, so set it
# here too: without it the allow-list cases below would test a tooling directory
# that does not exist and report the benign warning as unexpected.
CI_TOOLS_DIR="$TOOLS_CI_DIR"

STUB="$WORK_DIR/artifact.bin"
printf 'roadstorm ci self-test artifact\n' >"$STUB"
STUB_SHA512="$($SHA512_CMD "$STUB" | awk '{print $1}')"
STUB_SHA256="$(ci_sha256 "$STUB")"

[ -n "$STUB_SHA512" ] || die 2 "could not digest the test artifact"

if ci_verify_digest "self-test pass path" "$STUB" "$STUB_SHA512" sha512 >/dev/null 2>&1; then
	_ok=yes
else
	_ok=no
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: a matching digest is accepted -> $_ok"
[ "$_ok" = "yes" ] && CASES_OK=$((CASES_OK + 1))

# Injected defect: one hex character changed. A comparison that ignores its
# input would still pass, so this is the case that proves it compares.
BAD_SHA512="$(printf '%s' "$STUB_SHA512" | sed 's/^./0/; s/^0$/f/')"
if [ "$BAD_SHA512" = "$STUB_SHA512" ]; then
	BAD_SHA512="f${STUB_SHA512#?}"
fi
if ci_verify_digest "self-test mismatch path" "$STUB" "$BAD_SHA512" sha512 >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: an injected digest mismatch is rejected -> $_ok"
[ "$_ok" = "yes" ] && CASES_OK=$((CASES_OK + 1))

# An unrecorded pin must refuse, never wave the artifact through.
if ci_verify_digest "self-test empty pin" "$STUB" "" sha512 >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: an empty pinned digest is refused -> $_ok"
[ "$_ok" = "yes" ] && CASES_OK=$((CASES_OK + 1))

# A file that cannot be read must fail rather than silently pass.
if ci_verify_digest "self-test missing file" "$WORK_DIR/does-not-exist.bin" "$STUB_SHA512" sha512 >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: an unreadable artifact is refused -> $_ok"
[ "$_ok" = "yes" ] && CASES_OK=$((CASES_OK + 1))

# ---------------------------------------------------------------------------
# 4. `ci.sh verify-engine` against the real pin.
#    The tiny stub cannot match the pinned release archive, so the only correct
#    outcome is a nonzero exit. If the pin were empty, or the comparison were
#    skipped, this case would pass with exit 0 and fail here.
# ---------------------------------------------------------------------------
expect_case "verify-engine refuses an artifact that is not the pinned archive" nonzero \
	ci verify-engine --archive "$STUB"
expect_case "verify-engine refuses a binary that is not the pinned editor" nonzero \
	ci verify-engine --binary "$STUB"
expect_case "verify-engine refuses a missing archive" nonzero \
	ci verify-engine --archive "$WORK_DIR/absent.zip"
expect_case "verify-engine with no options exits 2" 2 ci verify-engine
expect_contains "verify-engine reports a mismatch explicitly" 1 "MISMATCH" \
	ci verify-engine --archive "$STUB"
expect_contains "verify-engine says not to extract on mismatch" 1 "DO NOT extract" \
	ci verify-engine --archive "$STUB"

# ---------------------------------------------------------------------------
# 4b. Exclusive report publication: the preset-specific report rename must be
#     create-only at the EXACT destination. link(2) (through Python os.link) is
#     the publication primitive, so a regular file, dangling symlink,
#     directory or symlink-to-directory occupant is preserved exactly and the
#     caller keeps its prior report pointer instead of losing it.
# ---------------------------------------------------------------------------
PUB_DIR="$WORK_DIR/report-publish"
rm -rf "$PUB_DIR"; mkdir -p "$PUB_DIR"
printf 'attempt body\n' >"$PUB_DIR/source.txt"
_inode() { ls -i "$1" 2>/dev/null | awk '{print $1}'; }

# run_bounded_tree <seconds> <command...> : hard-bounded command execution for
# regression probes that must never hang the suite (for example a FIFO the
# tooling might open). Prefers coreutils timeout, which signals the child's
# whole process group on expiry; falls back to ci_run_bounded when neither
# timeout nor gtimeout exists (best effort: the direct child is killed).
run_bounded_tree() {
	_rbt_limit="$1"
	shift
	if command -v timeout >/dev/null 2>&1; then
		timeout "$_rbt_limit" "$@"
	elif command -v gtimeout >/dev/null 2>&1; then
		gtimeout "$_rbt_limit" "$@"
	else
		ci_run_bounded "$_rbt_limit" "$@"
	fi
}

# Positive control first: without it the negative cases below would also pass
# when the helper is missing or always fails (the vacuity the reviews found).
_pub_pos=no
_ok=no
rm -f "$PUB_DIR/final-new.txt"
if ci_publish_report_exclusive "$PUB_DIR/source.txt" "$PUB_DIR/final-new.txt" &&
	[ -f "$PUB_DIR/final-new.txt" ] &&
	[ "$(_inode "$PUB_DIR/source.txt")" = "$(_inode "$PUB_DIR/final-new.txt")" ]; then
	_pub_pos=yes
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: publishing at a free exact destination shares one inode -> $_ok"

# A pre-existing regular file at the final name survives byte-exact.
printf 'foreign bytes\n' >"$PUB_DIR/final-regular.txt"
_ok=no
if [ "$_pub_pos" = "yes" ] &&
	! ci_publish_report_exclusive "$PUB_DIR/source.txt" "$PUB_DIR/final-regular.txt" &&
	[ "$(cat "$PUB_DIR/final-regular.txt")" = "foreign bytes" ] &&
	[ "$(cat "$PUB_DIR/source.txt")" = "attempt body" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: publishing onto an existing regular report preserves it -> $_ok"

# A dangling symlink at the final name survives link-exact.
ln -s "$PUB_DIR/absent-target" "$PUB_DIR/final-dangling.txt"
_ok=no
if [ "$_pub_pos" = "yes" ] &&
	! ci_publish_report_exclusive "$PUB_DIR/source.txt" "$PUB_DIR/final-dangling.txt" &&
	[ -L "$PUB_DIR/final-dangling.txt" ] && [ ! -e "$PUB_DIR/final-dangling.txt" ] &&
	[ "$(readlink "$PUB_DIR/final-dangling.txt")" = "$PUB_DIR/absent-target" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: publishing onto a dangling symlink preserves it -> $_ok"

# A directory occupant must be refused WITHOUT descending into it: two-operand
# ln would create source-basename INSIDE the directory and exit 0.
rm -rf "$PUB_DIR/final-dir.txt"; mkdir -p "$PUB_DIR/final-dir.txt"
_ok=no
if [ "$_pub_pos" = "yes" ] &&
	! ci_publish_report_exclusive "$PUB_DIR/source.txt" "$PUB_DIR/final-dir.txt" &&
	[ -d "$PUB_DIR/final-dir.txt" ] &&
	[ -z "$(ls -A "$PUB_DIR/final-dir.txt" 2>/dev/null)" ] &&
	[ "$(cat "$PUB_DIR/source.txt")" = "attempt body" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: publishing onto a directory refuses it without linking inside -> $_ok"

# A symlink to a directory must also be refused, without writing through it.
rm -rf "$PUB_DIR/target-dir"; mkdir -p "$PUB_DIR/target-dir"
ln -s target-dir "$PUB_DIR/final-symdir.txt"
_ok=no
if [ "$_pub_pos" = "yes" ] &&
	! ci_publish_report_exclusive "$PUB_DIR/source.txt" "$PUB_DIR/final-symdir.txt" &&
	[ -L "$PUB_DIR/final-symdir.txt" ] && [ -d "$PUB_DIR/final-symdir.txt" ] &&
	[ -z "$(ls -A "$PUB_DIR/target-dir" 2>/dev/null)" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: publishing onto a symlink to a directory refuses it without writing through -> $_ok"

# Success leaves one inode behind both names, so either handoff pointer sees
# later verdict lines.
_ok=no
if [ "$_pub_pos" = "yes" ]; then
	printf 'verdict=PASS\n' >>"$PUB_DIR/final-new.txt"
	if grep -q '^verdict=PASS$' "$PUB_DIR/source.txt"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: a published report stays coherent through both names -> $_ok"

# Attempt binding must require the exact header line, not a substring or
# comment that merely contains it.
HDR_MATCH="$WORK_DIR/report-header-match"
rm -rf "$HDR_MATCH"; mkdir -p "$HDR_MATCH"
printf 'attempt-id: hdr-test-1\ncommand: pin\n' >"$HDR_MATCH/proper.txt"
printf '# attempt-id: hdr-test-1\n' >"$HDR_MATCH/comment.txt"
printf 'xx attempt-id: hdr-test-1\n' >"$HDR_MATCH/prefix.txt"
printf 'attempt-id: hdr-test-1 extra\n' >"$HDR_MATCH/suffix.txt"
printf 'command: pin\nattempt-id: hdr-test-1\n' >"$HDR_MATCH/later.txt"
_ok=no
if ci_report_has_attempt_header "$HDR_MATCH/proper.txt" "hdr-test-1" &&
	! ci_report_has_attempt_header "$HDR_MATCH/comment.txt" "hdr-test-1" &&
	! ci_report_has_attempt_header "$HDR_MATCH/prefix.txt" "hdr-test-1" &&
	! ci_report_has_attempt_header "$HDR_MATCH/suffix.txt" "hdr-test-1" &&
	! ci_report_has_attempt_header "$HDR_MATCH/later.txt" "hdr-test-1" &&
	! ci_report_has_attempt_header "$HDR_MATCH/proper.txt" "other-id" &&
	! ci_report_has_attempt_header "$HDR_MATCH/proper.txt" "bad/id"; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: attempt binding requires the exact bounded header line -> $_ok"

# The held descriptor, not a numeric comparison alone, is the authority:
# unlinking the original body and creating a replacement must not make the
# replacement acceptable even though inode numbers are allocator-dependent.
FD_BIND="$WORK_DIR/fd-binding"
rm -rf "$FD_BIND"; mkdir -p "$FD_BIND"
printf 'original body\n' >"$FD_BIND/src"
(
	. "$COMMON_SH" >/dev/null 2>&1
	exec 7<"$FD_BIND/src"
	rm -f "$FD_BIND/src"
	printf 'replacement body\n' >"$FD_BIND/dst"
	_fd_src_id="$(ci_report_identity_fd 7)"
	_fd_dst_id="$(ci_report_identity "$FD_BIND/dst")"
	CI_REPORT="$FD_BIND/dst"
	CI_REPORT_FD=7
	CI_REPORT_IDENTITY="$_fd_dst_id"
	CI_REPORT_REQUIRE_BOUND=1
	ci_report "export result=fail reason=should-not-land" >/dev/null 2>&1
	echo "rc=$?"
) >"$FD_BIND/probe.out" 2>&1
_fd_probe="$(sed -n '$p' "$FD_BIND/probe.out" 2>/dev/null)"
_ok=no
if [ "$_fd_probe" = "rc=1" ] &&
	[ "$(cat "$FD_BIND/dst")" = "replacement body" ] &&
	! grep -q 'should-not-land' "$FD_BIND/dst" 2>/dev/null; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: a held descriptor rejects an unlink-and-recreate replacement -> $_ok"
[ "$_ok" = "yes" ] || { echo "  probe=$_fd_probe dst=$(cat "$FD_BIND/dst" 2>/dev/null)" >&2; }

# A symlink whose target is a second hard link of the authentic report inode
# must NOT satisfy ci_report_matches_bound_fd: the helper must use one no-follow
# lstat and require a regular file in that same result. os.stat would follow the
# symlink and accept it. A second name for the inode is still accepted.
SYMID="$WORK_DIR/symlink-identity"
rm -rf "$SYMID"; mkdir -p "$SYMID"
printf 'attempt body\n' >"$SYMID/a"
ln "$SYMID/a" "$SYMID/b"
ln -s "$SYMID/b" "$SYMID/link"
mkfifo "$SYMID/fifo" 2>/dev/null || true
_si_out="$(
	. "$COMMON_SH" >/dev/null 2>&1
	exec 7<"$SYMID/a"
	_si_reg=reject; ci_report_matches_bound_fd "$SYMID/a" && _si_reg=ok
	_si_hard=reject; ci_report_matches_bound_fd "$SYMID/b" && _si_hard=ok
	_si_link=ok; ci_report_matches_bound_fd "$SYMID/link" || _si_link=reject
	_si_fifo=ok; ci_report_matches_bound_fd "$SYMID/fifo" || _si_fifo=reject
	printf 'reg=%s hard=%s link=%s fifo=%s\n' "$_si_reg" "$_si_hard" "$_si_link" "$_si_fifo"
)"
_ok=no
if [ "$_si_out" = "reg=ok hard=ok link=reject fifo=reject" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: a symlink to the authentic report inode fails the bound-identity check -> $_ok"
[ "$_ok" = "yes" ] || { echo "  probe=$_si_out" >&2; }

# The exact-first-line attempt check has a descriptor form so bound export
# paths never open the pathname (where a substituted FIFO would block). It must
# require the whole line, exactly as the path form does.
HDR_FD="$WORK_DIR/header-fd"
rm -rf "$HDR_FD"; mkdir -p "$HDR_FD"
printf 'attempt-id: hdrfd1\ncommand: pin\n' >"$HDR_FD/ok"
printf 'attempt-id: other\ncommand: pin\n' >"$HDR_FD/bad"
printf 'comment attempt-id: hdrfd1\n' >"$HDR_FD/comment"
_hf_out="$(
	. "$COMMON_SH" >/dev/null 2>&1
	exec 7<"$HDR_FD/ok"
	_hf_match=reject; ci_report_has_attempt_header_fd 7 hdrfd1 && _hf_match=ok
	_hf_wrong=ok; ci_report_has_attempt_header_fd 7 other || _hf_wrong=reject
	_hf_alphabet=ok; ci_report_has_attempt_header_fd 7 'bad/id' || _hf_alphabet=reject
	printf 'match=%s wrong=%s alphabet=%s\n' "$_hf_match" "$_hf_wrong" "$_hf_alphabet"
)"
_ok=no
if [ "$_hf_out" = "match=ok wrong=reject alphabet=reject" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: the attempt header is read through the held descriptor -> $_ok"
[ "$_ok" = "yes" ] || { echo "  probe=$_hf_out" >&2; }

# The report body must be written completely before it is linked. Force the
# FIRST printf (the attempt-id line) to fail while later printfs succeed: a
# compound-group status would mask the first failure and publish a partial
# header.
BODY_W="$WORK_DIR/report-body-write"
rm -rf "$BODY_W"; mkdir -p "$BODY_W"
BODY_PROBE="$WORK_DIR/body-write-probe.sh"
cat >"$BODY_PROBE" <<'EOF'
#!/bin/sh
. "$COMMON_SH" >/dev/null 2>&1
CI_OUT="$BODY_W"
CI_RUN_NAME=bodytest
CI_PROJECT="$PROJECT_DIR"
ROADSTORM_SOURCE_SHA=""
printf() {
	case "$1" in
		'attempt-id:'*) [ -f "$BODY_W/first-failed" ] || { : >"$BODY_W/first-failed"; return 1; } ;;
	esac
	command printf "$@"
}
ci_init_report >/dev/null 2>&1
echo "rc=$?"
EOF
chmod +x "$BODY_PROBE"
COMMON_SH="$COMMON_SH" BODY_W="$BODY_W" PROJECT_DIR="$PROJECT_DIR" sh "$BODY_PROBE" >/dev/null 2>&1
_body_rc=$?
_ok=no
if [ "$_body_rc" -eq 2 ] && [ -f "$BODY_W/first-failed" ] &&
	! ls "$BODY_W/reports/"*.txt >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
CASES_RUN=$((CASES_RUN + 1))
log "case $CASES_RUN: a partial report body is never linked or published -> $_ok"
[ "$_ok" = "yes" ] || { echo "  body_rc=$_body_rc" >&2; }

# ---------------------------------------------------------------------------
# 5. Viewport helpers: the capture-resolution fix depends on them.
# ---------------------------------------------------------------------------
VP_OK="$WORK_DIR/viewport-ok.godot"
printf '[display]\nwindow/size/viewport_width=1920\nwindow/size/viewport_height=1080\nwindow/size/resizable=true\n' >"$VP_OK"
VP_MISSING="$WORK_DIR/viewport-missing.godot"
printf '[application]\nconfig/name="no viewport here"\n' >"$VP_MISSING"

_vp_read="$(ci_project_viewport_size "$VP_OK" 2>/dev/null)"
CASES_RUN=$((CASES_RUN + 1))
if [ "$_vp_read" = "1920x1080" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
	log "case $CASES_RUN: viewport size is read from project.godot -> yes ($_vp_read)"
else
	_ok=no
	log "case $CASES_RUN: viewport size is read from project.godot -> no ('$_vp_read')" >&2
fi

CASES_RUN=$((CASES_RUN + 1))
if ci_set_project_viewport_size "$VP_OK" 960 540 >/dev/null 2>&1 &&
	[ "$(ci_project_viewport_size "$VP_OK" 2>/dev/null)" = "960x540" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
	log "case $CASES_RUN: viewport size is rewritten in place -> yes"
else
	_ok=no
	log "case $CASES_RUN: viewport size is rewritten in place -> no" >&2
fi

# The rewrite must not disturb the rest of the file.
CASES_RUN=$((CASES_RUN + 1))
if grep -q '^window/size/resizable=true$' "$VP_OK" && grep -q '^\[display\]$' "$VP_OK"; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
	log "case $CASES_RUN: the rest of project.godot survives the rewrite -> yes"
else
	_ok=no
	log "case $CASES_RUN: the rest of project.godot survives the rewrite -> no" >&2
fi

# A project.godot with no viewport keys must be refused, not silently accepted.
CASES_RUN=$((CASES_RUN + 1))
if ci_set_project_viewport_size "$VP_MISSING" 640 360 >/dev/null 2>&1; then
	_ok=no
	CASES_OK=$((CASES_OK + 1))
	log "case $CASES_RUN: a project.godot without viewport keys is refused -> no" >&2
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
	log "case $CASES_RUN: a project.godot without viewport keys is refused -> yes"
fi

# ---------------------------------------------------------------------------
# 6. The recorded-resolution probe: it decides whether a capture's size is
#    verified or merely reported as unverified, so a silent no-op here is
#    exactly the defect the machine inventory recorded (finding 9).
# ---------------------------------------------------------------------------
CASES_RUN=$((CASES_RUN + 1))
if ci_probe_video_size "$WORK_DIR/absent.avi" >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: ci_probe_video_size reports nothing for a missing file -> $_ok"

: >"$WORK_DIR/empty.avi"
CASES_RUN=$((CASES_RUN + 1))
if ci_probe_video_size "$WORK_DIR/empty.avi" >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: ci_probe_video_size reports nothing for an empty file -> $_ok"

# The positive case needs a real video. One is synthesised locally when ffmpeg is
# present; without it the case is reported as skipped rather than assumed.
if command -v ffmpeg >/dev/null 2>&1 && command -v ffprobe >/dev/null 2>&1; then
	if ffmpeg -v error -f lavfi -i "testsrc=size=320x240:rate=10:duration=1" \
		-c:v mjpeg "$WORK_DIR/synthetic.avi" >/dev/null 2>&1 && [ -s "$WORK_DIR/synthetic.avi" ]; then
		_probed="$(ci_probe_video_size "$WORK_DIR/synthetic.avi" 2>/dev/null)"
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_probed" = "320x240" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: ci_probe_video_size reads a synthetic 320x240 video -> $_ok ('$_probed')"
	else
		log "note: ffmpeg could not synthesise a test video; the positive probe case was skipped"
	fi
else
	log "note: ffmpeg/ffprobe unavailable; the positive probe case was skipped"
fi

# ---------------------------------------------------------------------------
# 7. Bounded execution: a hung engine must not hang the tooling.
# ---------------------------------------------------------------------------
# Hermetic watchdog lifecycle regression. It uses only private marker files and
# pinned direct-child PIDs: interruption of the former command-substitution
# discovery path, real watchdog/sleep waits, writer-owned lock inheritance and
# exact exit-status preservation. It never uses the quarantined legacy test.
expect_case "watchdog interruption, child reaping, locks and statuses" 0 \
	env TMPDIR="$WORK_DIR" sh "$TESTS_DIR/watchdog_safe_test.sh"

CASES_RUN=$((CASES_RUN + 1))
_start="$(date +%s 2>/dev/null || echo 0)"
ci_run_bounded 1 sh -c 'sleep 30' >/dev/null 2>&1
_status=$?
_end="$(date +%s 2>/dev/null || echo 0)"
_elapsed=$((_end - _start))
# A nonzero status is expected (the process is killed), and the whole thing must
# take about a second rather than the 30 seconds the child asked for.
if [ "$_status" -ne 0 ] && [ "$_elapsed" -le 5 ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: ci_run_bounded kills a hung process (exit $_status after ${_elapsed}s) -> $_ok"

# ---------------------------------------------------------------------------
# 8. Argument validation, including the unbounded-probe guards.
# ---------------------------------------------------------------------------
for _good in 640x360 960x540 1x1 1920x1080; do
	CASES_RUN=$((CASES_RUN + 1))
	if ci_is_wxh "$_good"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: ci_is_wxh accepts '$_good' -> $_ok"
done
for _bad in "" "640" "640x" "x360" "640x360x720" "axb" "0x360" "640x0" "00x00" "640 x 360"; do
	CASES_RUN=$((CASES_RUN + 1))
	if ci_is_wxh "$_bad"; then
		_ok=no
	else
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: ci_is_wxh rejects '$_bad' -> $_ok"
done
for _good in 1 6 60 300; do
	CASES_RUN=$((CASES_RUN + 1))
	if ci_is_positive_int "$_good"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: ci_is_positive_int accepts '$_good' -> $_ok"
done
for _bad in "" "0" "00" "-1" "1.5" "6x" "abc"; do
	CASES_RUN=$((CASES_RUN + 1))
	if ci_is_positive_int "$_bad"; then
		_ok=no
	else
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: ci_is_positive_int rejects '$_bad' -> $_ok"
done

# `labs` writes a per-lab override.cfg into the project it runs, so it must
# refuse --in-place before writing anything (an interrupted run would leave
# the file in the real checkout). The refusal needs no engine.
_labs_had_override=0
[ -e "$PROJECT_DIR/override.cfg" ] && _labs_had_override=1
expect_contains "labs refuses --in-place" 2 "--in-place is refused" ci --in-place labs --tier fast --list
CASES_RUN=$((CASES_RUN + 1))
if [ "$_labs_had_override" -eq 1 ] || [ ! -e "$PROJECT_DIR/override.cfg" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a refused labs --in-place leaves no override.cfg in the project -> $_ok"

# ---------------------------------------------------------------------------
# 9. The engine log gates. Opus recheck finding N1 is that `ci.sh test` judged
#    a check only on its exit status, so a runtime error (missing dictionary
#    key, push_error()) passed while the supported smoke wrapper failed. The
#    gate that closes it is ci_log_error_lines / ci_log_gate, and the warning
#    surfacing behind R7' is ci_log_warning_*. They are exercised here on
#    synthetic logs, because the shapes were measured against the pinned engine
#    and a regression in the pattern would silently reopen the hole.
# ---------------------------------------------------------------------------
ERR_LOG="$WORK_DIR/engine-errors.log"
CLEAN_LOG="$WORK_DIR/engine-clean.log"
WARN_LOG="$WORK_DIR/engine-warning.log"
ACCEPTED_WARN_LOG="$WORK_DIR/engine-accepted-warning.log"

{
	printf '%s\n' 'Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org'
	printf '%s\n' '[boot-smoke] engine 4.7.2-stable (official)'
	printf '%s\n' 'ERROR: Node not found: "NoSuchNode" (relative to "/root/Game").'
	printf '%s\n' 'SCRIPT ERROR: Invalid access to property or key '\''missing_key'\'' on a base object of type '\''null instance'\''.'
	printf '%s\n' 'ERROR: Failed to load script "res://src/boot/game.gd" with error "Parse error".'
	printf '%s\n' '   at: load (modules/gdscript/gdscript_resource_format.cpp:46)'
} >"$ERR_LOG"
{
	printf '%s\n' 'Godot Engine v4.7.2.stable.official.ed1daf0bf - https://godotengine.org'
	printf '%s\n' '[boot-smoke] engine 4.7.2-stable (official)'
	printf '%s\n' '[boot-smoke] PASS: M0 shell boots, hands off and loads the placeholder race scene'
} >"$CLEAN_LOG"
{
	printf '%s\n' '[game] placeholder race scene (no track, cars or simulation yet)'
	printf '%s\n' 'WARNING: Jolt Physics job system exceeded the maximum number of jobs'
	printf '%s\n' '     at: push_warning (core/variant/variant_utility.cpp:1033)'
} >"$WARN_LOG"
{
	printf '%s\n' 'WARNING: Detected another project.godot at res://tools/tick_probe. The folder will be ignored.'
	printf '%s\n' '     at: _should_skip_directory (editor/file_system/editor_file_system.cpp:3497)'
} >"$ACCEPTED_WARN_LOG"

# A clean log must have no error lines, and a mid-line mention of "ERROR" in
# ordinary output must not count as one.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_error_count "$CLEAN_LOG")" = "0" ] &&
	[ "$(ci_log_warning_count "$CLEAN_LOG")" = "0" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a clean engine log has no error or warning lines -> $_ok"

# The three error shapes measured against the pinned engine, including the
# push_error() line that used to pass CI.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_error_count "$ERR_LOG")" = "3" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: engine error lines are counted (3 in the synthetic log) -> $_ok"

# Parity with the supported wrapper. tools/smoke/run_boot_smoke.sh documents the
# shapes it fails on; ci_log_error_lines must count every one of them, or the
# committed CI would be weaker than the wrapper again (finding N1). Each shape
# is checked on its own so a narrowed pattern names the shape it stopped
# catching.
check_error_shape() {
	_line="$1"
	_shape_log="$WORK_DIR/error-shape.log"
	printf '%s\n' "$_line" >"$_shape_log"
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$(ci_log_error_count "$_shape_log")" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: engine error shape is counted: $_line -> $_ok"
}

check_error_shape 'ERROR: Node not found: "NoSuchNode" (relative to "/root/Game").'
check_error_shape "SCRIPT ERROR: Invalid access to property or key 'missing_key' on a base object of type 'null instance'."
check_error_shape 'ERROR: Failed to load script "res://src/boot/game.gd" with error "Parse error".'
check_error_shape 'Failed to load script "res://src/boot/game.gd" with error "Parse error".'
check_error_shape 'Parse Error: Unexpected identifier "this" in class body.'
check_error_shape 'USER ERROR: a script pushed an error'

# A warning line is not an error line, and neither is ordinary output.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_error_count "$WARN_LOG")" = "0" ] &&
	[ "$(ci_log_error_count "$ACCEPTED_WARN_LOG")" = "0" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: warning lines are not counted as engine errors -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if printf '%s\n' '[check] no ERROR here' | grep -qE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error'; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: a mid-line mention of ERROR is not an engine error -> $_ok"

# ci_log_gate must fail on an error log and pass on a clean one.
CASES_RUN=$((CASES_RUN + 1))
if ci_log_gate "$CLEAN_LOG" >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: ci_log_gate accepts a clean log -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if ci_log_gate "$ERR_LOG" >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: ci_log_gate rejects a log with engine errors -> $_ok"

# Warnings: counted, split into accepted and unexpected, and fatal only in
# strict mode. A warning the project accepted in tools/ci/warnings.allow must
# not fail a strict run, and an unaccepted one must.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_warning_count "$WARN_LOG")" = "1" ] &&
	[ "$(ci_log_unexpected_warning_count "$WARN_LOG")" = "1" ] &&
	[ "$(ci_log_unexpected_warning_count "$ACCEPTED_WARN_LOG")" = "0" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: warnings are counted and split by tools/ci/warnings.allow -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
_gate_out="$(ci_log_warning_gate "$WARN_LOG" 'self-test' 2>&1)"
_gate_rc=$?
if [ "$_gate_rc" -eq 0 ] && printf '%s\n' "$_gate_out" | grep -qF 'WARNING: Jolt Physics job system'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: an unexpected warning is surfaced and is not fatal by default -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
_gate_out="$(CI_STRICT_WARNINGS=1 ci_log_warning_gate "$WARN_LOG" 'self-test' 2>&1)"
_gate_rc=$?
if [ "$_gate_rc" -ne 0 ] && printf '%s\n' "$_gate_out" | grep -qF 'WARNING: Jolt Physics job system'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: an unexpected warning fails the run with --strict-warnings -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
_gate_out="$(CI_STRICT_WARNINGS=1 ci_log_warning_gate "$ACCEPTED_WARN_LOG" 'self-test' 2>&1)"
_gate_rc=$?
if [ "$_gate_rc" -eq 0 ] && printf '%s\n' "$_gate_out" | grep -qF 'accepted in warnings.allow'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: an accepted warning still passes with --strict-warnings -> $_ok"

# The allow-list must be present and must not be empty: without it, strict
# warnings would fail every run for the benign nested-project warning.
CASES_RUN=$((CASES_RUN + 1))
if [ -f "$TOOLS_CI_DIR/$CI_WARNINGS_ALLOW" ] &&
	grep -qE '^[^#[:space:]]' "$TOOLS_CI_DIR/$CI_WARNINGS_ALLOW" 2>/dev/null; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: $CI_WARNINGS_ALLOW exists and lists at least one accepted warning -> $_ok"

# ---------------------------------------------------------------------------
# 9a. Per-lab engine error allowances (labs.list `ERRORS:<file>`). A lab that
#     provokes a product error on purpose may name exactly those lines and
#     their counts; every other error line, a missing allowed line and a
#     wrong count must still fail, and script or parse errors are never
#     allowable. Validation and judge are exercised on synthetic files and
#     logs here; the engine-backed proof runs in `ci.sh labs`.
# ---------------------------------------------------------------------------
ALLOW_DIR="$WORK_DIR/allowances"
mkdir -p "$ALLOW_DIR"

# allowance_valid <description> <expected 0|1> <entry lines...>
allowance_valid() {
	_av_desc="$1"
	_av_want="$2"
	shift 2
	_av_file="$ALLOW_DIR/case-$CASES_RUN.allow"
	printf '%s\n' "# synthetic allowance" "$@" >"$_av_file"
	CASES_RUN=$((CASES_RUN + 1))
	ci_error_allowance_validate "$_av_file" >/dev/null
	_av_rc=$?
	if [ "$_av_rc" -eq "$_av_want" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: error allowance $_av_desc (validator exit $_av_rc, expected $_av_want) -> $_ok"
}

allowance_valid "with a literal and an anchored pattern is accepted" 0 \
	'1|ERROR: labs judge probe: deliberate allowed error A' \
	'2|^ERROR: labs judge probe: deliberate allowed error B [0-9]+$'
allowance_valid "with only comments is refused" 1
allowance_valid "with a zero count is refused" 1 '0|ERROR: lab refusal'
allowance_valid "with a non-numeric count is refused" 1 'once|ERROR: lab refusal'
allowance_valid "without a count is refused" 1 'ERROR: lab refusal'
allowance_valid "for a warning line is refused" 1 '1|WARNING: lab refusal'
allowance_valid "for a SCRIPT ERROR line is refused" 1 "1|SCRIPT ERROR: Invalid access to property or key 'x' on a base object of type 'null instance'."
allowance_valid "for a failed script load (parse error) is refused" 1 '1|ERROR: Failed to load script "res://a.gd" with error "Parse error".'
allowance_valid "for a pattern naming a parse error is refused" 1 '1|^ERROR: Parse Error: .*$'
allowance_valid "with a pattern that has no literal text is refused" 1 '1|^ERROR: .*$'
allowance_valid "with an unanchored pattern is refused" 1 '1|^ERROR: lab refusal'
allowance_valid "with an escaped final anchor is refused" 1 '1|^ERROR: lab refusal\$'
allowance_valid "with an alternating pattern is refused" 1 '1|^ERROR: lab refusal (a|b)$'
allowance_valid "with an invalid pattern is refused" 1 '1|^ERROR: lab refusal (a$'
allowance_valid "with a duplicate entry is refused" 1 '1|ERROR: lab refusal' '2|ERROR: lab refusal'
allowance_valid "with a CRLF line ending is refused" 1 "$(printf '1|ERROR: lab refusal\r')"
allowance_valid "with a trailing blank is refused" 1 '1|ERROR: lab refusal '
allowance_valid "with a trailing tab is refused" 1 "$(printf '1|ERROR: lab refusal\t')"

# Every committed allowance must validate on its own as well as through the
# registry, so a broken file is named here directly.
for _allow in "$TOOLS_CI_DIR"/lab_errors/*.allow; do
	[ -f "$_allow" ] || continue
	CASES_RUN=$((CASES_RUN + 1))
	if ci_error_allowance_validate "$_allow" >/dev/null; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: committed allowance $(basename "$_allow") is well formed -> $_ok"
done

ALLOW_FILE="$ALLOW_DIR/judge.allow"
printf '%s\n' '# two deliberate lines' \
	'1|ERROR: labs judge probe: deliberate allowed error A' \
	'1|^ERROR: labs judge probe: deliberate allowed error B [0-9]+$' >"$ALLOW_FILE"
ALLOW_LINE_A='ERROR: labs judge probe: deliberate allowed error A'
ALLOW_LINE_B='ERROR: labs judge probe: deliberate allowed error B 42'

# allowance_judged <description> <expected reason or ""> <allowance> <log lines...>
allowance_judged() {
	_aj_desc="$1"
	_aj_want="$2"
	_aj_allow="$3"
	shift 3
	_aj_log="$WORK_DIR/allow-judge-$CASES_RUN.log"
	printf '%s\n' 'CHECKS_TOTAL=1 CHECKS_FAILED=0' "$@" '   at: push_error (core/variant/variant_utility.cpp:1023)' >"$_aj_log"
	CASES_RUN=$((CASES_RUN + 1))
	_aj_reason=""
	ci_log_error_allowance_judge "$_aj_log" "$_aj_allow" || _aj_reason="$CI_ALLOW_REASON"
	if [ "$_aj_reason" = "$_aj_want" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: allowance judge: $_aj_desc (got '${_aj_reason:-pass}', expected '${_aj_want:-pass}') -> $_ok"
}

allowance_judged "both allowed lines once each pass" "" "$ALLOW_FILE" "$ALLOW_LINE_A" "$ALLOW_LINE_B"
allowance_judged "an unexpected additional error line fails" engine-errors "$ALLOW_FILE" "$ALLOW_LINE_A" "$ALLOW_LINE_B" 'ERROR: something else broke'
allowance_judged "an allowed line that does not appear fails" error-allowance "$ALLOW_FILE" "$ALLOW_LINE_A"
allowance_judged "an allowed line printed twice fails" error-allowance "$ALLOW_FILE" "$ALLOW_LINE_A" "$ALLOW_LINE_A" "$ALLOW_LINE_B"
allowance_judged "a log with no error lines fails its allowance" error-allowance "$ALLOW_FILE"
allowance_judged "a literal entry does not cover a longer line" engine-errors "$ALLOW_FILE" "$ALLOW_LINE_A and more" "$ALLOW_LINE_B"
# The judge itself never covers script errors, parse errors or failed loads,
# even through an allowance that skipped validation.
printf '%s\n' "1|SCRIPT ERROR: Invalid access to property or key 'x' on a base object of type 'null instance'." \
	'1|^ERROR: Fail.*$' >"$ALLOW_DIR/unvalidated.allow"
allowance_judged "script errors and failed script loads are never covered" engine-errors "$ALLOW_DIR/unvalidated.allow" \
	"SCRIPT ERROR: Invalid access to property or key 'x' on a base object of type 'null instance'." \
	'ERROR: Failed to load script "res://a.gd" with error "Parse error".'

# Registry validation names a bad ERRORS: token and --list prints the entries.
# Listing needs no engine; the registry and its output stay in WORK_DIR.
ALLOW_REG="$WORK_DIR/allow-registry.list"
allowance_registry() {
	printf '%s\n' "$1" >"$ALLOW_REG"
	ci --out "$WORK_DIR/labs-out" labs --tier extended --list --registry "$ALLOW_REG"
}
_allow_row() {
	printf 'allowprobe|extended|120|%s|tools/ci/scripts/labs_judge_probe.gd|--mode=allowed-errors %s|^CHECKS_TOTAL=1 CHECKS_FAILED=0$\n' "$1" "$2"
}
expect_contains "registry refuses an absolute allowance path" 1 "must name a project-relative allowance file" \
	allowance_registry "$(_allow_row 0 "ERRORS:$ALLOW_FILE")"
expect_contains "registry refuses a missing allowance file" 1 "does not exist" \
	allowance_registry "$(_allow_row 0 'ERRORS:tools/ci/lab_errors/no_such_lab.allow')"
expect_contains "registry refuses an allowance on a nonzero expected exit" 1 "needs expected exit 0" \
	allowance_registry "$(_allow_row 3 'ERRORS:tools/ci/lab_errors/race_world_audio.allow')"
expect_contains "registry refuses two allowances on one entry" 1 "at most one ERRORS: allowance" \
	allowance_registry "$(_allow_row 0 'ERRORS:tools/ci/lab_errors/race_world_audio.allow ERRORS:tools/ci/lab_errors/race_world_course_selection.allow')"
expect_contains "--list prints an entry's allowed error lines and counts" 0 \
	"1 x ERROR: RaceWorld setup failed: audio setup failed: profile volumes must be finite numbers in [0, 1]" \
	allowance_registry "$(_allow_row 0 'ERRORS:tools/ci/lab_errors/race_world_audio.allow')"

# The ERRORS: path is checked physically, not only lexically: a symlink, or a
# symlinked directory on the way, must not reach a file outside the project.
# A throwaway project in WORK_DIR holds the links, never the checkout.
PFI_DIR="$WORK_DIR/allow-inside"
PFI_PROJ="$PFI_DIR/project"
mkdir -p "$PFI_PROJ/tools/ci/lab_errors" "$PFI_PROJ/tools/ci/scripts" "$PFI_DIR/outside"
printf '%s\n' 'config_version=5' >"$PFI_PROJ/project.godot"
cp "$TOOLS_CI_DIR/scripts/labs_judge_probe.gd" "$PFI_PROJ/tools/ci/scripts/"
cp "$ALLOW_FILE" "$PFI_PROJ/tools/ci/lab_errors/inside.allow"
cp "$ALLOW_FILE" "$PFI_DIR/outside/outside.allow"
ln -s ../../../../outside/outside.allow "$PFI_PROJ/tools/ci/lab_errors/link-out.allow"
ln -s inside.allow "$PFI_PROJ/tools/ci/lab_errors/link-in.allow"
ln -s ../outside "$PFI_PROJ/out-dir"
ln -s tools/ci "$PFI_PROJ/in-dir"

# project_file_inside <description> <expected 0|1> <relative path>
project_file_inside() {
	CASES_RUN=$((CASES_RUN + 1))
	ci_project_file_inside "$PFI_PROJ" "$3"
	_pfi_rc=$?
	if [ "$_pfi_rc" -eq "$2" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: allowance path $1 (exit $_pfi_rc, expected $2) -> $_ok"
}
project_file_inside "to a regular file inside the project is accepted" 0 tools/ci/lab_errors/inside.allow
project_file_inside "through a symlinked directory that stays inside is accepted" 0 in-dir/lab_errors/inside.allow
project_file_inside "that is a symlink leaving the project is refused" 1 tools/ci/lab_errors/link-out.allow
project_file_inside "that is a symlink, even to a file inside, is refused" 1 tools/ci/lab_errors/link-in.allow
project_file_inside "through a symlinked directory leaving the project is refused" 1 out-dir/outside.allow
expect_contains "registry refuses an allowance symlinked outside the project" 1 "must be a regular file inside the project" \
	sh -c 'printf "%s\n" "$1" >"$2" && sh "$3" --project "$4" --out "$5" labs --tier extended --list --registry "$2"' sh \
	"$(_allow_row 0 'ERRORS:tools/ci/lab_errors/link-out.allow')" "$PFI_DIR/registry.list" "$CI_SH" "$PFI_PROJ" "$WORK_DIR/labs-out"

# Lab sharding (`labs --shard k/n`, the hosted extended tier's matrix). On the
# REAL registry, the n shards of a tier must partition it exactly: every row
# in one shard, none lost or duplicated, the same split on every call, and
# --filter applied after the split. Listing needs no engine.
SHARD_DIR="$WORK_DIR/shards"
mkdir -p "$SHARD_DIR"
# shard_ids <out-file> <labs args...> : the ids `labs --list` prints, sorted.
shard_ids() {
	_si_out="$1"
	shift
	ci --out "$WORK_DIR/labs-out" --no-color labs --list "$@" 2>&1 |
		sed -n 's/^    [a-z]*  \([a-z0-9_]*\)  (timeout .*/\1/p' | LC_ALL=C sort >"$_si_out"
}
shard_partition() {
	_sp_tiers="$1"
	_sp_n="$2"
	shift 2
	shard_ids "$SHARD_DIR/whole.txt" --tier "$_sp_tiers" "$@"
	: >"$SHARD_DIR/union.txt"
	_sp_k=1
	_sp_empty=0
	while [ "$_sp_k" -le "$_sp_n" ]; do
		shard_ids "$SHARD_DIR/part-$_sp_k.txt" --tier "$_sp_tiers" --shard "$_sp_k/$_sp_n" "$@"
		# A filtered shard may legitimately select nothing.
		[ -s "$SHARD_DIR/part-$_sp_k.txt" ] || [ $# -gt 0 ] || _sp_empty=$((_sp_empty + 1))
		cat "$SHARD_DIR/part-$_sp_k.txt" >>"$SHARD_DIR/union.txt"
		_sp_k=$((_sp_k + 1))
	done
	LC_ALL=C sort "$SHARD_DIR/union.txt" -o "$SHARD_DIR/union.txt"
	CASES_RUN=$((CASES_RUN + 1))
	if [ -s "$SHARD_DIR/whole.txt" ] && [ "$_sp_empty" -eq 0 ] &&
		[ -z "$(uniq -d "$SHARD_DIR/union.txt")" ] &&
		cmp -s "$SHARD_DIR/whole.txt" "$SHARD_DIR/union.txt"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: labs --tier $_sp_tiers${1:+ $*} in $_sp_n shards: $(ci_count_lines <"$SHARD_DIR/union.txt") of $(ci_count_lines <"$SHARD_DIR/whole.txt") row(s), each exactly once -> $_ok"
	[ "$_ok" = "yes" ] || diff "$SHARD_DIR/whole.txt" "$SHARD_DIR/union.txt" | sed 's/^/  | /' >&2
}
shard_partition extended 5
shard_partition extended 3
shard_partition fast,extended 4
shard_partition extended 5 --filter race

# Determinism: the same shard twice is the same list.
shard_ids "$SHARD_DIR/again-a.txt" --tier extended --shard 2/5
shard_ids "$SHARD_DIR/again-b.txt" --tier extended --shard 2/5
CASES_RUN=$((CASES_RUN + 1))
if [ -s "$SHARD_DIR/again-a.txt" ] && cmp -s "$SHARD_DIR/again-a.txt" "$SHARD_DIR/again-b.txt"; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a shard lists the same labs on every call -> $_ok"

for _bad_shard in 0/5 6/5 2 /5 2/ a/b 1/0 01/5 1/5/2; do
	expect_contains "labs refuses --shard $_bad_shard" 2 "--shard must be <k>/<n>" \
		ci --out "$WORK_DIR/labs-out" labs --tier extended --list --shard "$_bad_shard"
done

# The workflow's extended legs must name every shard 1/n..n/n of one n,
# once each, so the matrix runs the whole tier.
WF_SHARDS="$(grep -oE 'tier: extended, shard: [0-9]+/[0-9]+' "$PROJECT_DIR/.github/workflows/ci.yml" 2>/dev/null |
	sed 's/.*shard: //' | LC_ALL=C sort -t/ -k1,1n)"
_wf_n="$(printf '%s\n' "$WF_SHARDS" | head -n 1 | sed 's|.*/||')"
_wf_want=""
_wf_k=1
while [ -n "$_wf_n" ] && [ "$_wf_k" -le "$_wf_n" ]; do
	_wf_want="${_wf_want:+$_wf_want
}$_wf_k/$_wf_n"
	_wf_k=$((_wf_k + 1))
done
CASES_RUN=$((CASES_RUN + 1))
if [ -n "$_wf_n" ] && [ "$_wf_n" -ge 2 ] && [ "$WF_SHARDS" = "$_wf_want" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the labs-extended matrix runs extended shards 1..$_wf_n of $_wf_n exactly once -> $_ok"
[ "$_ok" = "yes" ] || printf '%s\n' "$WF_SHARDS" | sed 's/^/  | /' >&2

# The `validate` self-test step prints only the `-> no` lines, so it must keep
# the full output (with each failing case's captured command output) on every
# run, name it in its verdict, and keep it out of ci_prune_logs's reach. A
# stub suite stands in for this one, which cannot run itself.
ST_DIR="$WORK_DIR/selftest-log"
mkdir -p "$ST_DIR/tools/tests" "$ST_DIR/logs"
cat >"$ST_DIR/tools/tests/run_tests.sh" <<'EOF'
#!/bin/sh
printf '[ci-selftest] case 1: stub case\n'
printf '[ci-selftest]   expected exit 0, observed 1 -> no\n'
printf '  | stub-only detail of the failing case\n' >&2
printf '[ci-selftest] summary: 0/1 cases behaved as expected\n'
exit "$STUB_SELFTEST_EXIT"
EOF
# st_run <attempt-id> <stub-exit> : ci_tooling_selftest against the stub, then
# 25 newer top-level logs and the prune every ci.sh command ends with.
st_run() {
	(
		CI_TOOLS_DIR="$ST_DIR/tools" CI_PROJECT="$ST_DIR" CI_LOG_DIR="$ST_DIR/logs" CI_RUN_NAME=validate
		CI_ATTEMPT_ID="$1" CI_REPORT="" GODOT_BIN=""
		STUB_SELFTEST_EXIT="$2"
		export STUB_SELFTEST_EXIT
		ci_tooling_selftest
		printf 'rc=%s\n' "$?"
		_st_i=0
		while [ "$_st_i" -lt 25 ]; do
			: >"$CI_LOG_DIR/validate-$_st_i-newer.log"
			_st_i=$((_st_i + 1))
		done
		ci_prune_logs
	) 2>&1
}
for _st_case in fail:1 pass:0; do
	_st_id="stub-${_st_case%%:*}"
	_st_out="$(st_run "$_st_id" "${_st_case#*:}")"
	_st_log="$ST_DIR/logs/tooling-selftest/validate-$_st_id.log"
	CASES_RUN=$((CASES_RUN + 1))
	_ok=no
	case "$_st_out" in
		*"rc=${_st_case#*:}"*"full output: logs/tooling-selftest/validate-$_st_id.log"* | \
			*"full output: logs/tooling-selftest/validate-$_st_id.log"*"rc=${_st_case#*:}"*)
			if grep -q 'stub-only detail of the failing case' "$_st_log" 2>/dev/null; then
				_ok=yes
				CASES_OK=$((CASES_OK + 1))
			fi
			;;
	esac
	log "case $CASES_RUN: a ${_st_case%%:*}ing self-test step keeps its full output past the log prune and names it -> $_ok"
	[ "$_ok" = "yes" ] || printf '%s\n' "$_st_out" | sed 's/^/  | /' >&2
done

# ---------------------------------------------------------------------------
# 9b. The shared Jolt classifier, the tracked-output sentinel and relative
#     --out canonicalisation. These three are the independently reproduced
#     hosted-run 45921573623 causes: a substring match on "jolt" failed the
#     job for res://tools/jolt_inventory (C2); the self-check counted its own
#     tracked .gitignore as forbidden build output (C1); and a relative export
#     --out landed in the scratch project copy (M1).
# ---------------------------------------------------------------------------
JOLT_TRUE_LOG="$WORK_DIR/jolt-true.log"
{
	printf '%s\n' 'WARNING: Jolt Physics job system exceeded the maximum number of jobs. This should not happen. Please report this. Waiting for jobs to become available...'
	printf '%s\n' 'WARNING: Jolt Physics manifold cache exceeded capacity and contacts were ignored. Consider increasing maximum number of contact constraints in project settings.'
	printf '%s\n' 'WARNING: Jolt Physics body pair cache exceeded capacity and contacts were ignored. Consider increasing maximum number of body pairs in project settings.'
	printf '%s\n' 'WARNING: Jolt Physics contact constraint buffer exceeded capacity and contacts were ignored. Consider increasing maximum number of contact constraints in project settings.'
	printf '%s\n' 'WARNING: Jolt Physics temporary memory allocator exceeded capacity of 64 MiB. Falling back to slower general-purpose allocator.'
} >"$JOLT_TRUE_LOG"

CASES_RUN=$((CASES_RUN + 1))
_jolt_classified=0
while IFS= read -r _jolt_line; do
	ci_is_jolt_physics_warning "$_jolt_line" && _jolt_classified=$((_jolt_classified + 1))
done <"$JOLT_TRUE_LOG"
if [ "$_jolt_classified" = "5" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: all five pinned-engine Jolt physics warnings are classified -> $_ok"

# R7: tools/ci/warnings.allow accepts the exact job-system wait message
# (docs/evidence/ci-reliability-20261207.md). The other four stay fatal, and
# the accepted one is still counted on its own.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_jolt_warning_count "$JOLT_TRUE_LOG" 2>/dev/null)" = "4" ] &&
	[ "$(ci_log_jolt_job_wait_count "$JOLT_TRUE_LOG" 2>/dev/null)" = "1" ] &&
	[ "$(ci_log_warning_count "$JOLT_TRUE_LOG" 2>/dev/null)" = "5" ] &&
	! ci_log_jolt_warning_lines "$JOLT_TRUE_LOG" | grep -q 'job system'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the job-system wait is accepted and counted, the other four Jolt warnings stay fatal -> $_ok"

# The acceptance is the exact engine message, not the shape: a line that only
# starts like it (or was edited) is still an unaccepted, fatal Jolt warning.
JOLT_NEAR_LOG="$WORK_DIR/jolt-near.log"
printf '%s\n' 'WARNING: Jolt Physics job system exceeded the maximum number of jobs. This should not happen. Please report this.' >"$JOLT_NEAR_LOG"
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_log_jolt_warning_count "$JOLT_NEAR_LOG" 2>/dev/null)" = "1" ] &&
	[ "$(ci_log_jolt_job_wait_count "$JOLT_NEAR_LOG" 2>/dev/null)" = "1" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a job-system line that is not the exact engine message is not accepted -> $_ok"

# Real-path false positive: the nested project's warning contains "jolt" but is
# not a physics message. Both the raw helper and the shared line filter must
# reject it.
JOLT_FALSE_LINE='WARNING: Detected another project.godot at res://tools/jolt_inventory. The folder will be ignored.'
JOLT_FALSE_LOG="$WORK_DIR/jolt-false.log"
printf '%s\n' "$JOLT_FALSE_LINE" >"$JOLT_FALSE_LOG"
CASES_RUN=$((CASES_RUN + 1))
if ci_is_jolt_physics_warning "$JOLT_FALSE_LINE"; then
	_ok=no
elif [ "$(ci_log_jolt_warning_count "$JOLT_FALSE_LOG" 2>/dev/null)" != "0" ]; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: a nested-project warning naming res://tools/jolt_inventory is NOT a Jolt physics warning -> $_ok"

# A line-number-prefixed real warning (the shape ci_log_* actually filters)
# must still be recognised.
CASES_RUN=$((CASES_RUN + 1))
if ci_is_jolt_physics_warning "17:WARNING: Jolt Physics manifold cache exceeded capacity and contacts were ignored."; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a line-number-prefixed Jolt physics warning is recognised -> $_ok"

# An ordinary unexpected warning containing "jolt" nowhere near a physics
# message is not fatal, either.
CASES_RUN=$((CASES_RUN + 1))
if ci_is_jolt_physics_warning 'WARNING: something about JoltFish asset import'; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: an unrelated warning mentioning Jolt is not fatal -> $_ok"

# The tracked-output check: isolated temporary Git repository/index. Only the
# exact "<out>/.gitignore" sentinel may be exempt; a real tracked build file,
# and even another dotfile, must still fail.
GITCHECK="$WORK_DIR/git-tracked-output"
if command -v git >/dev/null 2>&1; then
	rm -rf "$GITCHECK"
	mkdir -p "$GITCHECK/tools/ci/out"
	(
		cd "$GITCHECK" || exit 1
		git init -q
		printf '*\n!.gitignore\n' >tools/ci/out/.gitignore
		git add tools/ci/out/.gitignore
	) || die 2 "could not create the isolated Git index for the tracked-output case"

	CASES_RUN=$((CASES_RUN + 1))
	if [ "$(ci_tracked_output_paths "$GITCHECK" tools/ci/out 2>/dev/null | ci_count_lines)" = "0" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the out directory's own .gitignore sentinel is exempt -> $_ok"

	(
		cd "$GITCHECK" || exit 1
		printf 'engine log\n' >tools/ci/out/run.log
		# The sentinel's `*` rule ignores this file, exactly as it would in the
		# real tree; -f stages it anyway, which is what makes it a TRACKED build
		# output the check must reject.
		git add -f tools/ci/out/run.log
	) || die 2 "could not stage a build log in the isolated Git index"
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$(ci_tracked_output_paths "$GITCHECK" tools/ci/out 2>/dev/null | ci_count_lines)" = "1" ] &&
		[ "$(ci_tracked_output_paths "$GITCHECK" tools/ci/out 2>/dev/null)" = "tools/ci/out/run.log" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a tracked build log under the out directory is still rejected -> $_ok"

	# Another dotfile is not the sentinel and must not inherit the exemption.
	(
		cd "$GITCHECK" || exit 1
		printf 'notes\n' >tools/ci/out/other.gitignore
		git add -f tools/ci/out/other.gitignore
	) || die 2 "could not stage another dotfile in the isolated Git index"
	CASES_RUN=$((CASES_RUN + 1))
	if printf '%s\n' "$(ci_tracked_output_paths "$GITCHECK" tools/ci/out 2>/dev/null)" |
		grep -qxF 'tools/ci/out/other.gitignore'; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a non-sentinel dotfile does not inherit the exemption -> $_ok"

	# Sol 8c6c928: a truncated/unreadable index makes git ls-files exit 128.
	# The helper must propagate that status, never report an empty list as
	# clean. This is the same corruption shape the reviewer used in a throwaway
	# repository; nothing outside this suite's private directory is touched.
	printf 'invalid Git index\n' >"$GITCHECK/.git/index"
	CASES_RUN=$((CASES_RUN + 1))
	if ci_tracked_output_paths "$GITCHECK" tools/ci/out >/dev/null 2>&1; then
		_ok=no
	else
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: a truncated/unreadable Git index fails closed, not clean -> $_ok"
else
	log "note: git is not installed; the tracked-output sentinel cases were skipped"
fi

# Relative/absolute --out canonicalisation: resolve against the caller's
# directory with FILESYSTEM semantics (".." after a symlink follows the
# target's parent), never lexical collapsing.
ABS_CWD="$WORK_DIR/abs-cwd"
mkdir -p "$ABS_CWD/build" "$ABS_CWD/pkg"
_abs_base="$(cd "$ABS_CWD" && pwd -P)"
CASES_RUN=$((CASES_RUN + 1))
_abs_got="$(cd "$ABS_CWD" && ci_abs_path './build/../pkg/app.zip' 2>/dev/null)"
if [ "$_abs_got" = "$_abs_base/pkg/app.zip" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a relative --out resolves against the caller and drops ./ and ../ -> $_ok"
[ "$_ok" = "yes" ] || log "  expected '$_abs_base/pkg/app.zip', got '$_abs_got'" >&2

CASES_RUN=$((CASES_RUN + 1))
_abs_got="$(cd "$ABS_CWD" && ci_abs_path 'deep/new/dir/app.zip' 2>/dev/null)"
if [ "$_abs_got" = "$_abs_base/deep/new/dir/app.zip" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a relative --out through directories that do not exist yet is made absolute -> $_ok"
[ "$_ok" = "yes" ] || log "  expected '$_abs_base/deep/new/dir/app.zip', got '$_abs_got'" >&2

ABS_REAL="$WORK_DIR/abs-real"
ABS_LINK="$WORK_DIR/abs-link"
mkdir -p "$ABS_REAL"
rm -f "$ABS_LINK"
ln -s "$ABS_REAL" "$ABS_LINK" 2>/dev/null || true
if [ -L "$ABS_LINK" ]; then
	_abs_real="$(cd "$ABS_REAL" && pwd -P)"
	CASES_RUN=$((CASES_RUN + 1))
	_abs_got="$(cd "$ABS_CWD" && ci_abs_path "$ABS_LINK/file.zip" 2>/dev/null)"
	if [ "$_abs_got" = "$_abs_real/file.zip" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an absolute --out through a symlinked parent follows filesystem semantics -> $_ok"
	[ "$_ok" = "yes" ] || log "  expected '$_abs_real/file.zip', got '$_abs_got'" >&2
else
	log "note: symlinks are unavailable; the symlinked-parent --out case was skipped"
fi

# Sol recheck at 245ee1d: `via -> elsewhere/inner`, input `via/../package`
# from `caller`. Opening that path reaches `elsewhere/package`; lexically
# collapsing ".." wrote to `caller/package` instead.
PATH_CALLER="$WORK_DIR/pathcaller"
PATH_ELSE="$WORK_DIR/pathelsewhere"
rm -rf "$PATH_CALLER" "$PATH_ELSE"
mkdir -p "$PATH_CALLER" "$PATH_ELSE/inner"
ln -s "$PATH_ELSE/inner" "$PATH_CALLER/via" 2>/dev/null || true
if [ -L "$PATH_CALLER/via" ]; then
	_else_base="$(cd "$PATH_ELSE" && pwd -P)"
	CASES_RUN=$((CASES_RUN + 1))
	_abs_got="$(cd "$PATH_CALLER" && ci_abs_path 'via/../package.zip' 2>/dev/null)"
	if [ "$_abs_got" = "$_else_base/package.zip" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: '..' after a symlinked component follows the target's parent (Sol 245ee1d) -> $_ok"
	[ "$_ok" = "yes" ] || log "  expected '$_else_base/package.zip', got '$_abs_got'" >&2
else
	log "note: symlinks are unavailable; the symlink+parent-traversal case was skipped"
fi

# Preset slugs name per-preset logs/reports without spaces or slashes.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_slug 'macOS Apple Silicon')" = "macos-apple-silicon" ] &&
	[ "$(ci_preset_slug 'Windows x86-64')" = "windows-x86-64" ] &&
	[ "$(ci_preset_slug 'Linux x86-64')" = "linux-x86-64" ] &&
	[ "$(ci_preset_slug 'A/B C')" = "a-b-c" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: preset names map to safe distinct log/report slugs -> $_ok"

# The scratch project copy must not inherit a previously built ./build tree
# (F2): earlier presets' packages would otherwise land in later presets'
# inputs and in tools/ci/out/project-copy, bloating the upload.
COPY_SRC="$WORK_DIR/copy-src"
COPY_DST="$WORK_DIR/copy-dst"
rm -rf "$COPY_SRC" "$COPY_DST"
mkdir -p "$COPY_SRC/build" "$COPY_SRC/assets"
printf 'config_version=5\n' >"$COPY_SRC/project.godot"
printf 'stale package\n' >"$COPY_SRC/build/stale-package.bin"
printf 'shipped asset\n' >"$COPY_SRC/assets/keep.txt"
CI_OUT_REL_PATTERN=""
ci_copy_project "$COPY_SRC" "$COPY_DST"
CASES_RUN=$((CASES_RUN + 1))
if [ -f "$COPY_DST/project.godot" ] &&
	[ -f "$COPY_DST/assets/keep.txt" ] &&
	[ ! -e "$COPY_DST/build/stale-package.bin" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the scratch copy excludes ./build but preserves project resources -> $_ok"

# R1: report files get a unique per-attempt id (mktemp-derived random suffix),
# so two invocations started in
# the same UTC second -- export --check, --list-presets and the first preset
# build all run within one second on a fast runner -- cannot truncate each
# other's evidence.
COLL_OUT="$WORK_DIR/report-collision"
rm -rf "$COLL_OUT"
mkdir -p "$COLL_OUT/reports"
(
	CI_OUT="$COLL_OUT"
	CI_RUN_NAME=export-check
	export CI_OUT CI_RUN_NAME
	. "$COMMON_SH" >/dev/null 2>&1
	ci_init_report
	printf '%s\n' "$CI_REPORT" >"$COLL_OUT/name-a"
) &
_coll_a=$!
(
	CI_OUT="$COLL_OUT"
	CI_RUN_NAME=export-check
	export CI_OUT CI_RUN_NAME
	. "$COMMON_SH" >/dev/null 2>&1
	ci_init_report
	printf '%s\n' "$CI_REPORT" >"$COLL_OUT/name-b"
) &
_coll_b=$!
wait "$_coll_a" "$_coll_b" 2>/dev/null
_coll_r1="$(cat "$COLL_OUT/name-a" 2>/dev/null)"
_coll_r2="$(cat "$COLL_OUT/name-b" 2>/dev/null)"
CASES_RUN=$((CASES_RUN + 1))
if [ -n "$_coll_r1" ] && [ -n "$_coll_r2" ] &&
	[ "$_coll_r1" != "$_coll_r2" ] && [ -s "$_coll_r1" ] && [ -s "$_coll_r2" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: two report inits in the same process window leave distinct non-empty reports -> $_ok"
[ "$_ok" = "yes" ] || log "  a='$_coll_r1' b='$_coll_r2'" >&2

# Same-process repeat: the existence probe must pick a fresh name instead of
# opening (and emptying) the report just written.
(
	CI_OUT="$COLL_OUT"
	CI_RUN_NAME=repeat
	export CI_OUT CI_RUN_NAME
	. "$COMMON_SH" >/dev/null 2>&1
	ci_init_report
	printf '%s\n' "$CI_REPORT" >"$COLL_OUT/name-c"
	ci_init_report
	printf '%s\n' "$CI_REPORT" >"$COLL_OUT/name-d"
) >/dev/null 2>&1
_coll_r3="$(cat "$COLL_OUT/name-c" 2>/dev/null)"
_coll_r4="$(cat "$COLL_OUT/name-d" 2>/dev/null)"
CASES_RUN=$((CASES_RUN + 1))
if [ -n "$_coll_r3" ] && [ -n "$_coll_r4" ] &&
	[ "$_coll_r3" != "$_coll_r4" ] && [ -s "$_coll_r3" ] && [ -s "$_coll_r4" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a repeated report init never truncates the first report -> $_ok"


# ---------------------------------------------------------------------------
# 10. The export-preset platform mapping and coverage.
#     `ci.sh export --check` requires a preset for every native target in
#     docs/TECHNICAL_DESIGN.md, but the requirement names are the plan's
#     ("Windows") while Godot writes its own values in export_presets.cfg
#     ("Windows Desktop"). Comparing the names directly reported a covered
#     platform as missing -- the false "preset platform missing: Windows" this
#     mapping fixes. The cases below pin the mapping down in both directions:
#     the three real presets must pass, and a missing, mis-valued or unrelated
#     platform must fail. Template verification is re-checked end to end so the
#     preset fix cannot have quietly weakened it.
# ---------------------------------------------------------------------------
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_platform_for macOS 2>/dev/null)" = "macOS" ] &&
	[ "$(ci_preset_platform_for Windows 2>/dev/null)" = "Windows Desktop" ] &&
	[ "$(ci_preset_platform_for Linux 2>/dev/null)" = "Linux" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: requirement names map to the Godot preset platform values -> $_ok"

# The naive value must not resolve to itself: a preset written with
# platform="Windows" is not a Windows preset in Godot, and mapping "Windows"
# to "Windows" is exactly the comparison that produced the false failure.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_platform_for Windows 2>/dev/null)" = "Windows" ]; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: the mapping does not equate 'Windows' with 'Windows Desktop' -> $_ok"

# An unknown requirement must fail rather than print an empty line that a
# caller could mistake for "covered".
CASES_RUN=$((CASES_RUN + 1))
if ci_preset_platform_for Android >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: an unknown requirement is refused by the mapping -> $_ok"

# The committed export_presets.cfg: the actual three presets, parsed. This ties
# the test to the real artifact, so a platform value edited to something Godot
# does not write fails here.
REAL_CFG="$PROJECT_DIR/export_presets.cfg"
CASES_RUN=$((CASES_RUN + 1))
_real_table=""
if [ -f "$REAL_CFG" ]; then
	_real_table="$(ci_preset_table "$REAL_CFG" 2>/dev/null)"
fi
if [ "$(printf '%s\n' "$_real_table" | grep -c .)" = "3" ] &&
	printf '%s\n' "$_real_table" | cut -f2 | grep -qxF 'macOS Apple Silicon' &&
	printf '%s\n' "$_real_table" | cut -f2 | grep -qxF 'Windows x86-64' &&
	printf '%s\n' "$_real_table" | cut -f2 | grep -qxF 'Linux x86-64' &&
	printf '%s\n' "$_real_table" | cut -f3 | grep -qxF 'macOS' &&
	printf '%s\n' "$_real_table" | cut -f3 | grep -qxF 'Windows Desktop' &&
	printf '%s\n' "$_real_table" | cut -f3 | grep -qxF 'Linux'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the committed export_presets.cfg declares the three actual presets -> $_ok"
[ "$_ok" = "yes" ] || log "  table: $(printf '%s\n' "$_real_table" | tr '\n' ';')" >&2

# Coverage passes for the real presets, and says so per target.
CASES_RUN=$((CASES_RUN + 1))
_cov_out="$(ci_preset_platform_coverage "$REAL_CFG" 2>&1)"
_cov_rc=$?
if [ "$_cov_rc" -eq 0 ] &&
	printf '%s\n' "$_cov_out" | grep -qF 'preset platform covered: macOS (platform="macOS")' &&
	printf '%s\n' "$_cov_out" | grep -qF 'preset platform covered: Windows (platform="Windows Desktop")' &&
	printf '%s\n' "$_cov_out" | grep -qF 'preset platform covered: Linux (platform="Linux")'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: platform coverage passes for the actual presets -> $_ok"
[ "$_ok" = "yes" ] || printf '%s\n' "$_cov_out" | sed 's/^/  | /' >&2

# Synthetic tampered presets. Each states the requirement it must fail on, so
# a check that starts waving a bad platform through fails here.
CFG_DIR="$WORK_DIR/presets"
mkdir -p "$CFG_DIR"

cat >"$CFG_DIR/wrong-windows.cfg" <<'EOF'
[preset.0]

name="macOS Apple Silicon"
platform="macOS"
runnable=true

[preset.1]

name="Windows x86-64"
platform="Windows"
runnable=true

[preset.2]

name="Linux x86-64"
platform="Linux"
runnable=true
EOF
cat >"$CFG_DIR/no-linux.cfg" <<'EOF'
[preset.0]

name="macOS Apple Silicon"
platform="macOS"
runnable=true

[preset.1]

name="Windows x86-64"
platform="Windows Desktop"
runnable=true
EOF
cat >"$CFG_DIR/no-platform.cfg" <<'EOF'
[preset.0]

name="macOS Apple Silicon"
platform="macOS"
runnable=true

[preset.1]

name="Windows x86-64"
runnable=true

[preset.2]

name="Linux x86-64"
platform="Linux"
runnable=true
EOF
cat >"$CFG_DIR/other-platform.cfg" <<'EOF'
[preset.0]

name="macOS Apple Silicon"
platform="macOS"
runnable=true

[preset.1]

name="Web"
platform="Web"
runnable=true

[preset.2]

name="Linux x86-64"
platform="Linux"
runnable=true
EOF
cat >"$CFG_DIR/no-presets.cfg" <<'EOF'
[application]

config/name="not a preset section"
EOF

# coverage_fails <description> <cfg> <requirement that must be reported missing>
coverage_fails() {
	_desc="$1"
	_cfg="$2"
	_want="$3"
	CASES_RUN=$((CASES_RUN + 1))
	_out="$(ci_preset_platform_coverage "$_cfg" 2>&1)"
	_rc=$?
	if [ "$_rc" -ne 0 ] && printf '%s\n' "$_out" | grep -qF "preset platform missing: $_want"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: $_desc -> $_ok"
	[ "$_ok" = "yes" ] || printf '%s\n' "$_out" | sed 's/^/  | /' >&2
}

coverage_fails "a preset with platform=\"Windows\" does not cover Windows" \
	"$CFG_DIR/wrong-windows.cfg" Windows
coverage_fails "a missing Linux preset fails coverage" "$CFG_DIR/no-linux.cfg" Linux
coverage_fails "a preset with no platform= line fails coverage" "$CFG_DIR/no-platform.cfg" Windows
coverage_fails "an unrelated platform does not satisfy a required target" \
	"$CFG_DIR/other-platform.cfg" Windows
coverage_fails "a file with no [preset.N] sections fails coverage" "$CFG_DIR/no-presets.cfg" macOS
coverage_fails "a missing export_presets.cfg fails coverage" "$CFG_DIR/absent.cfg" macOS

# ---------------------------------------------------------------------------
# 11. `ci.sh export --check` end to end, on synthetic project copies.
#     Gated on the pinned editor being installed (the ffmpeg-gated probe case
#     above is the precedent): without it the command exits 2 at engine
#     discovery and proves nothing either way.
#
#     The template half of the check is driven by a sandbox HOME whose ENGINE
#     template directory (ci_templates_engine_dir) holds the tree under test.
#     That is deliberate (Opus recheck finding E1): the engine reads templates
#     from its own user-data directory and does NOT read $GODOT_TEMPLATES_DIR,
#     so a check that looked at the variable passed trees the engine then
#     refused to export. The last group of cases proves that regression: a
#     COMPLETE template tree in $GODOT_TEMPLATES_DIR must not turn a red check
#     green while the engine's own directory is empty.
# ---------------------------------------------------------------------------
ci_at() {
	_dir="$1"
	shift
	sh "$CI_SH" --project "$_dir" "$@"
}

# ci_at_home <home> <project> [args...] : run ci.sh against a project with an
# isolated HOME (so the engine template directory is a sandbox) and with
# GODOT_TEMPLATES_DIR unset, which is the state a clean runner is in.
ci_at_home() {
	_ch_home="$1"
	_ch_proj="$2"
	shift 2
	(
		HOME="$_ch_home"
		export HOME
		unset GODOT_TEMPLATES_DIR
		sh "$CI_SH" --project "$_ch_proj" "$@"
	)
}

# ci_at_home_tpl <home> <templates-dir> <project> [args...] : the same, but with
# GODOT_TEMPLATES_DIR pointing at <templates-dir>.
ci_at_home_tpl() {
	_ch_home="$1"
	_ch_tpl="$2"
	_ch_proj="$3"
	shift 3
	(
		HOME="$_ch_home"
		export HOME
		GODOT_TEMPLATES_DIR="$_ch_tpl"
		export GODOT_TEMPLATES_DIR
		sh "$CI_SH" --project "$_ch_proj" "$@"
	)
}

# ci_rel_at_home <cwd> <home> <project> [args...] : like ci_at_home, but runs
# from a caller-specified working directory. This is how the workflow invokes
# the export (a relative build/<name> path), so it is the only way to prove the
# --out value is resolved against the CALLER rather than Godot's --path scratch
# project copy.
ci_rel_at_home() {
	_crh_cwd="$1"
	_crh_home="$2"
	_crh_proj="$3"
	shift 3
	(
		cd "$_crh_cwd" || exit 2
		HOME="$_crh_home"
		export HOME
		unset GODOT_TEMPLATES_DIR
		sh "$CI_SH" --project "$_crh_proj" "$@"
	)
}

# seed_templates <templates-root> : version.txt plus a complete, NON-EMPTY
# template tree for the three required targets at the architectures the
# committed presets declare (macos.zip, windows_release_x86_64.exe,
# linux_release.x86_64). Non-empty matters: a zero-byte template is corrupt and
# the check must refuse it, which is one of the cases below.
#
# The version directory is REMOVED first, so a file left over by an earlier
# case cannot make a later case pass for the wrong reason -- and every file is
# written fresh inside this suite's private temporary directory, never through
# a link to an installed template tree.
seed_templates() {
	_st_root="$1"
	case "$_st_root" in
		"$WORK_DIR"/*) : ;;
		*) die 2 "seed_templates refuses to write outside the suite's temporary directory: $_st_root" ;;
	esac
	rm -rf "$_st_root/$TVER"
	mkdir -p "$_st_root/$TVER"
	printf '%s\n' "$TVER" >"$_st_root/$TVER/version.txt"
	for _st_f in macos.zip windows_release_x86_64.exe linux_release.x86_64; do
		printf 'synthetic export template payload for %s\n' "$_st_f" >"$_st_root/$TVER/$_st_f"
	done
}

# preset_arch <cfg> <preset-index> <architecture> : rewrite one preset's
# binary_format/architecture, leaving the other presets alone.
preset_arch() {
	_pa_cfg="$1"
	_pa_idx="$2"
	_pa_arch="$3"
	awk -v idx="$_pa_idx" -v arch="$_pa_arch" '
		/^\[/ { inopts = ($0 == "[" idx ".options]") }
		inopts && /^binary_format\/architecture=/ { print "binary_format/architecture=\"" arch "\""; next }
		{ print }
	' "$_pa_cfg"
}

# preset_no_arch <cfg> <preset-index> : drop one preset's
# binary_format/architecture line entirely.
preset_no_arch() {
	_pna_cfg="$1"
	_pna_idx="$2"
	awk -v idx="$_pna_idx" '
		/^\[/ { inopts = ($0 == "[" idx ".options]") }
		inopts && /^binary_format\/architecture=/ { next }
		{ print }
	' "$_pna_cfg"
}

_e2e_bin="${GODOT_BIN:-}"
if [ -z "$_e2e_bin" ]; then
	for _cand in "$(command -v godot 2>/dev/null)" "$(command -v godot4 2>/dev/null)" \
		"$(command -v Godot 2>/dev/null)" "/Applications/Godot.app/Contents/MacOS/Godot" \
		"/opt/homebrew/bin/godot" "/usr/local/bin/godot" "/usr/bin/godot"; do
		if [ -n "$_cand" ] && [ -x "$_cand" ]; then
			_e2e_bin="$_cand"
			break
		fi
	done
fi
_e2e_version=""
[ -n "$_e2e_bin" ] && [ -x "$_e2e_bin" ] && _e2e_version="$("$_e2e_bin" --version 2>/dev/null | head -n 1)"
_e2e_pin="$(ci pin --field version 2>/dev/null)"
TVERSION="$_e2e_pin"
TVER="$_e2e_pin.stable"

if [ -n "$_e2e_version" ] && [ -n "$_e2e_pin" ]; then
	case "$_e2e_version" in
		"$_e2e_pin".*) _e2e=yes ;;
		*) _e2e=no ;;
	esac
else
	_e2e=no
fi

if [ "$_e2e" = "yes" ]; then
	SPROJ="$WORK_DIR/synthetic-project"
	mkdir -p "$SPROJ"
	# Minimal but REAL content: an engine refuses to export a project with no
	# files at all ("Must select at least one file to export"), so the export
	# cases below need a scene and a script of their own. Everything is synthetic
	# and lives in this suite's temporary directory.
	{
		printf 'config_version=5\n\n'
		printf '[application]\n\n'
		printf 'config/name="synthetic export project"\n'
		printf 'run/main_scene="res://scenes/boot.tscn"\n'
		# macOS universal/arm64 exports require ETC2 ASTC import support; without
		# this setting the engine refuses the preset before any path is written.
		printf '\n[rendering]\n\n'
		printf 'textures/vram_compression/import_etc2_astc=true\n'
	} >"$SPROJ/project.godot"
	# The committed pack-inventory policy (E4) requires the three boot scenes
	# and scripts, plus .godot/exported and remap/gdc entries, so the synthetic
	# project mirrors that minimal runtime shape instead of an arbitrary file.
	mkdir -p "$SPROJ/scenes" "$SPROJ/src/boot"
	for _fx in boot game main_menu; do
		printf 'extends Node\n' >"$SPROJ/src/boot/$_fx.gd"
		printf '[gd_scene load_steps=2 format=3]\n\n[ext_resource type="Script" path="res://src/boot/%s.gd" id="1"]\n\n[node name="%s" type="Node"]\nscript = ExtResource("1")\n' \
			"$_fx" "$_fx" >"$SPROJ/scenes/$_fx.tscn"
	done

	# The engine's own template directory, under an isolated HOME.
	SANDBOX_HOME="$WORK_DIR/sandbox-home"
	mkdir -p "$SANDBOX_HOME"
	ENGINE_DIR="$(HOME="$SANDBOX_HOME"; export HOME; ci_templates_engine_dir)"
	[ -n "$ENGINE_DIR" ] || die 2 "could not derive the engine template directory"

	# The happy path: the real presets, a complete template tree where the
	# engine reads it.
	seed_templates "$ENGINE_DIR"
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	expect_case "export --check passes a project with the three actual presets" 0 \
		ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# Tampered: the Windows preset's platform value changed to the naive
	# "Windows". Must fail, and name the requirement it could not cover.
	sed 's/^platform="Windows Desktop"$/platform="Windows"/' "$REAL_CFG" >"$SPROJ/export_presets.cfg"
	expect_contains "export --check fails a preset with platform=\"Windows\"" 1 \
		"preset platform missing: Windows" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# Missing: no Linux preset at all.
	cat >"$SPROJ/export_presets.cfg" <<'EOF'
[preset.0]

name="macOS Apple Silicon"
platform="macOS"
runnable=true

[preset.1]

name="Windows x86-64"
platform="Windows Desktop"
runnable=true
EOF
	expect_contains "export --check fails when the Linux preset is missing" 1 \
		"preset platform missing: Linux" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# No presets at all must fail explicitly, not silently pass.
	rm -f "$SPROJ/export_presets.cfg"
	expect_contains "export --check fails when export_presets.cfg is absent" 1 \
		"no export_presets.cfg" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# --- Templates: the architecture each preset declares (Opus recheck E2) ---
	# Every case below sets up BOTH inputs from scratch -- the committed presets
	# and a freshly seeded template tree -- so a leftover from an earlier case
	# cannot make a later one pass (or fail) for the wrong reason. A check that
	# accepted any architecture would pass the first one; one that looked at
	# $GODOT_TEMPLATES_DIR instead of the engine directory would pass the last.

	# Only the 32-bit Windows template is installed while the preset declares
	# x86_64: the presence check must fail and name the file it needed.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	rm -f "$ENGINE_DIR/$TVER/windows_release_x86_64.exe"
	printf 'synthetic export template payload for windows_release_x86_32.exe\n' \
		>"$ENGINE_DIR/$TVER/windows_release_x86_32.exe"
	expect_contains "export --check fails when only the 32-bit Windows template is installed" 1 \
		"none of [windows_release_x86_64.exe" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# The reverse substitution: the preset asks for x86_32, only x86_64 is there.
	seed_templates "$ENGINE_DIR"
	preset_arch "$REAL_CFG" preset.1 x86_32 >"$SPROJ/export_presets.cfg"
	expect_contains "export --check fails a Windows preset that declares x86_32" 1 \
		"none of [windows_release_x86_32.exe" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# The same substitution on the Linux target.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	preset_arch "$REAL_CFG" preset.2 x86_32 >"$SPROJ/export_presets.cfg"
	expect_contains "export --check fails a Linux preset that declares x86_32" 1 \
		"none of [linux_release.x86_32" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# A corrupt (zero-byte) template is refused rather than counted as present.
	# The file is REMOVED and re-created as a new, empty, regular file inside this
	# suite's private temporary directory: a truncation must never be able to
	# follow a link into an installed template tree, so nothing is ever written
	# through an existing path.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	rm -f "$ENGINE_DIR/$TVER/linux_release.x86_64"
	: >"$ENGINE_DIR/$TVER/linux_release.x86_64"
	if [ -L "$ENGINE_DIR/$TVER/linux_release.x86_64" ]; then
		die 2 "refusing to write through a symlinked template path"
	fi
	expect_contains "export --check fails a corrupt (empty) template" 1 \
		"none of [linux_release.x86_64" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# A version.txt that does not report the pinned version is refused.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	printf '4.7.1.stable\n' >"$ENGINE_DIR/$TVER/version.txt"
	expect_contains "export --check fails when version.txt reports another version" 1 \
		"version.txt reports" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# A preset that declares no architecture cannot have its required template
	# determined, and must fail instead of defaulting silently.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	preset_no_arch "$REAL_CFG" preset.1 >"$SPROJ/export_presets.cfg"
	expect_contains "export --check fails a preset that declares no architecture" 1 \
		"declares no binary_format/architecture" ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check

	# --- The engine's directory is the one that counts (Opus recheck E1) ---
	# A COMPLETE template tree in $GODOT_TEMPLATES_DIR, with the engine's own
	# directory empty, must still fail -- and must say why. Before the fix this
	# was a green check followed by "No export template found at the expected
	# path" from the engine itself.
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	seed_templates "$ENGINE_DIR"
	ENV_TPL="$WORK_DIR/env-templates"
	seed_templates "$ENV_TPL"
	rm -rf "$ENGINE_DIR"
	expect_contains "export --check fails when only GODOT_TEMPLATES_DIR has templates" 1 \
		"NOT read by the engine" ci_at_home_tpl "$SANDBOX_HOME" "$ENV_TPL" "$SPROJ" export --check

	# ... and with the engine directory populated again the same tree passes,
	# which is what keeps the case above from being a blanket failure.
	seed_templates "$ENGINE_DIR"
	cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
	expect_case "export --check passes again once the engine directory has templates" 0 \
		ci_at_home "$SANDBOX_HOME" "$SPROJ" export --check
else
	log "note: no installed Godot matches pin '$_e2e_pin'; the end-to-end export --check cases were skipped"
fi

# ---------------------------------------------------------------------------
# 12. The export-template file mapping and the preset field reader (E2).
#     The required template file is derived from the preset's
#     binary_format/architecture, so these cases pin the mapping down in both
#     directions: the right file for a declared architecture, and a refusal for
#     an architecture Godot does not accept. A mapping that accepted any
#     architecture is what let a 32-bit-only tree pass.
# ---------------------------------------------------------------------------
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_template_files_for Windows x86_64 release 2>/dev/null | head -n 1)" = "windows_release_x86_64.exe" ] &&
	[ "$(ci_template_files_for Windows x86_32 release 2>/dev/null | head -n 1)" = "windows_release_x86_32.exe" ] &&
	[ "$(ci_template_files_for Windows arm64 release 2>/dev/null | head -n 1)" = "windows_release_arm64.exe" ] &&
	[ "$(ci_template_files_for Linux x86_64 release 2>/dev/null)" = "linux_release.x86_64" ] &&
	[ "$(ci_template_files_for Linux x86_32 release 2>/dev/null)" = "linux_release.x86_32" ] &&
	[ "$(ci_template_files_for Linux arm64 release 2>/dev/null)" = "linux_release.arm64" ] &&
	[ "$(ci_template_files_for Linux arm32 release 2>/dev/null)" = "linux_release.arm32" ] &&
	[ "$(ci_template_files_for macOS universal release 2>/dev/null)" = "macos.zip" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the required template file follows the preset architecture -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_template_files_for Windows x86_64 debug 2>/dev/null | head -n 1)" = "windows_debug_x86_64.exe" ] &&
	[ "$(ci_template_files_for Linux x86_64 debug 2>/dev/null)" = "linux_debug.x86_64" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the export mode selects the debug or release template -> $_ok"

# The Windows console-wrapper variant is an accepted alternative, not the
# primary file: Godot selects it when the preset enables the console wrapper.
CASES_RUN=$((CASES_RUN + 1))
if ci_template_files_for Windows x86_64 release 2>/dev/null | grep -qxF 'windows_release_x86_64_console.exe'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the Windows console-wrapper template is an accepted alternative -> $_ok"

for _bad_arch in x86_128 arm "" riscv; do
	CASES_RUN=$((CASES_RUN + 1))
	if ci_template_files_for Windows "$_bad_arch" release >/dev/null 2>&1; then
		_ok=no
	else
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	fi
	log "case $CASES_RUN: an architecture Godot does not accept is refused ('$_bad_arch') -> $_ok"
done

CASES_RUN=$((CASES_RUN + 1))
if ci_template_files_for Android x86_64 release >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: an unknown platform is refused by the template mapping -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if ci_template_files_for Linux x86_64 something >/dev/null 2>&1; then
	_ok=no
else
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
fi
log "case $CASES_RUN: an unknown export mode is refused by the template mapping -> $_ok"

# The accepted architecture lists, per platform.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_template_architectures macOS)" = "universal arm64 x86_64" ] &&
	[ "$(ci_template_architectures Windows)" = "x86_64 x86_32 arm64" ] &&
	[ "$(ci_template_architectures Linux)" = "x86_64 x86_32 arm64 arm32" ] &&
	! ci_template_architectures Web >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the accepted architectures are listed per platform -> $_ok"

# The preset field reader against the committed presets: the architectures and
# the Linux embed_pck=false that decides whether a sidecar .pck is required.
CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_architecture "$REAL_CFG" preset.0 2>/dev/null)" = "universal" ] &&
	[ "$(ci_preset_architecture "$REAL_CFG" preset.1 2>/dev/null)" = "x86_64" ] &&
	[ "$(ci_preset_architecture "$REAL_CFG" preset.2 2>/dev/null)" = "x86_64" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the committed presets declare the architectures they export -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_field "$REAL_CFG" preset.2 binary_format/embed_pck 2>/dev/null)" = "false" ] &&
	! ci_preset_field "$REAL_CFG" preset.1 binary_format/embed_pck >/dev/null 2>&1 &&
	! ci_preset_field "$REAL_CFG" preset.0 not/a/real/key >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the preset field reader reads a key and refuses an absent one -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_index_for "$REAL_CFG" 'Linux x86-64' 2>/dev/null)" = "preset.2" ] &&
	! ci_preset_index_for "$REAL_CFG" 'No Such Preset' >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a preset name resolves to its preset.N index -> $_ok"

# The macOS preset must use Godot's built-in ad-hoc signer (codesign=1), not
# Xcode codesign (codesign=3). Verified against the pinned engine source
# (platform/macos/export/export_plugin.cpp at ed1daf0bf): mode 3 requires
# /usr/bin/codesign or /bin/codesign and fails preset validation on the hosted
# Linux runner, while mode 1 is implemented in editor/export/codesign.cpp,
# which has no MACOS_ENABLED guard, so it cross-exports. Notarization must
# remain disabled: the package is ad-hoc signed and UNNOTARIZED.
CASES_RUN=$((CASES_RUN + 1))
_cs_idx="$(ci_preset_index_for "$REAL_CFG" 'macOS Apple Silicon' 2>/dev/null)"
if [ "$_cs_idx" = "preset.0" ] &&
	[ "$(ci_preset_field "$REAL_CFG" "$_cs_idx" codesign/codesign 2>/dev/null)" = "1" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the macOS preset uses built-in ad-hoc signing (codesign=1), not Xcode codesign -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if [ "$(ci_preset_field "$REAL_CFG" "$_cs_idx" notarization/notarization 2>/dev/null)" = "0" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the macOS preset remains accurately unnotarized (notarization=0) -> $_ok"

# ---------------------------------------------------------------------------
# 13. `ci.sh verify-templates`: the publisher digest before extraction, and an
#     installed tree afterwards (M0.1, Opus recheck finding E1). The committed
#     pin cannot match a synthetic archive, so the PASS path is exercised
#     against a copy of the tooling whose pin records the stub's digest -- the
#     same shape as the mismatch path, with the expectation changed.
# ---------------------------------------------------------------------------
TPL_URL="$(ci pin --field templates_url 2>/dev/null)"
TPL_SHA512="$(ci pin --field templates_archive_sha512 2>/dev/null)"

CASES_RUN=$((CASES_RUN + 1))
if hex_is "$TPL_SHA512" 128; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: templates_archive_sha512 is 128 lowercase hex chars -> $_ok"
[ "$_ok" = "yes" ] || log "  value: '$TPL_SHA512'" >&2

CASES_RUN=$((CASES_RUN + 1))
case "$TPL_URL" in
	https://github.com/godotengine/godot/releases/download/*)
		log "case $CASES_RUN: templates_url is the official GitHub release asset -> yes"
		CASES_OK=$((CASES_OK + 1))
		;;
	*)
		log "case $CASES_RUN: templates_url is the official GitHub release asset -> no"
		log "  value: '$TPL_URL'" >&2
		;;
esac

TPL_STUB="$WORK_DIR/templates.tpz"
printf 'roadstorm ci self-test export templates archive\n' >"$TPL_STUB"
TPL_STUB_SHA512="$($SHA512_CMD "$TPL_STUB" | awk '{print $1}')"
[ -n "$TPL_STUB_SHA512" ] || die 2 "could not digest the template test artifact"

# The committed pin must refuse anything that is not the pinned archive, and
# must say so before anything is extracted.
expect_case "verify-templates refuses an artifact that is not the pinned archive" nonzero \
	ci verify-templates --archive "$TPL_STUB"
expect_contains "verify-templates reports a mismatch explicitly" 1 "MISMATCH" \
	ci verify-templates --archive "$TPL_STUB"
expect_contains "verify-templates says not to extract on mismatch" 1 "DO NOT extract" \
	ci verify-templates --archive "$TPL_STUB"
expect_case "verify-templates refuses a missing archive" nonzero \
	ci verify-templates --archive "$WORK_DIR/absent.tpz"
expect_case "verify-templates with no options exits 2" 2 ci verify-templates
expect_case "verify-templates with an unknown option exits 2" 2 ci verify-templates --nope

# make_tools_copy <dir> <templates_archive_sha512 value> : a copy of the
# tooling whose pin records the given template digest, so the PASS path and the
# unrecorded-pin path can be exercised without touching the real pin.
make_tools_copy() {
	_mtc_dir="$1"
	_mtc_value="$2"
	rm -rf "$_mtc_dir"
	mkdir -p "$_mtc_dir"
	( cd "$TOOLS_CI_DIR" && tar -cf - --exclude=./out . ) | ( cd "$_mtc_dir" && tar -xf - ) ||
		die 2 "could not copy the tooling to $_mtc_dir"
	sed "s|^templates_archive_sha512=.*|templates_archive_sha512=$_mtc_value|" \
		"$_mtc_dir/pin/engine.txt" >"$_mtc_dir/pin/engine.txt.tmp" ||
		die 2 "could not rewrite the copied pin"
	mv "$_mtc_dir/pin/engine.txt.tmp" "$_mtc_dir/pin/engine.txt"
}

ci_copy_at() {
	_cca_dir="$1"
	shift
	sh "$_cca_dir/ci.sh" --project "$PROJECT_DIR" "$@"
}

TOOLS_PASS="$WORK_DIR/tools-ci-tpl-pass"
make_tools_copy "$TOOLS_PASS" "$TPL_STUB_SHA512"
expect_case "verify-templates accepts an archive that matches the recorded digest" 0 \
	ci_copy_at "$TOOLS_PASS" verify-templates --archive "$TPL_STUB"
expect_contains "verify-templates says the archive may be extracted" 0 "may be extracted" \
	ci_copy_at "$TOOLS_PASS" verify-templates --archive "$TPL_STUB"

# An unrecorded digest must refuse, never wave the artifact through: the pin
# records what the publisher published, and "not recorded" is not a match.
TOOLS_BLANK="$WORK_DIR/tools-ci-tpl-blank"
make_tools_copy "$TOOLS_BLANK" ""
expect_contains "verify-templates refuses an unrecorded template digest" 1 \
	"no pinned digest recorded" ci_copy_at "$TOOLS_BLANK" verify-templates --archive "$TPL_STUB"

# --dir : an installed tree is verified for its version and for the templates
# this project's presets require.
DIR_TREE="$WORK_DIR/dir-templates"
BAD_TREE="$WORK_DIR/bad-dir-templates"
seed_templates "$DIR_TREE"
seed_templates "$BAD_TREE"
printf '4.7.1.stable\n' >"$BAD_TREE/$TVER/version.txt"

expect_case "verify-templates accepts a complete installed tree" 0 \
	ci_copy_at "$TOOLS_PASS" verify-templates --dir "$DIR_TREE" --mode release
expect_contains "verify-templates fails a tree with the wrong version.txt" 1 "version.txt reports" \
	ci_copy_at "$TOOLS_PASS" verify-templates --dir "$BAD_TREE" --mode release
expect_case "verify-templates refuses a missing tree" nonzero \
	ci_copy_at "$TOOLS_PASS" verify-templates --dir "$WORK_DIR/absent-templates"

# A tree that has the right version but none of the required templates: the
# version check alone must not pass it.
EMPTY_TREE="$WORK_DIR/empty-tree"
mkdir -p "$EMPTY_TREE/$TVER"
printf '%s\n' "$TVER" >"$EMPTY_TREE/$TVER/version.txt"
expect_contains "verify-templates refuses a tree with no required template" 1 \
	"none of [macos.zip" ci_copy_at "$TOOLS_PASS" verify-templates --dir "$EMPTY_TREE" --mode release

# --- install-templates: the publisher's actual .tpz layout -----------------
# The official Godot release packages templates/* at the archive root
# (godot-build-scripts build-release.sh runs `zip ... templates/*` from the
# parent of ${templatesdir}), so there is NO <version>.stable directory inside
# the .tpz. Build a synthetic archive with that layout and exercise the ACTUAL
# install operation end to end against a synthetic destination under this
# suite's private temporary directory -- never the host's installed templates.
if command -v zip >/dev/null 2>&1; then
	TPL_PUB_SRC="$WORK_DIR/publisher-layout"
	rm -rf "$TPL_PUB_SRC"
	mkdir -p "$TPL_PUB_SRC/templates"
	printf '%s\n' "$TVER" >"$TPL_PUB_SRC/templates/version.txt"
	for _tpl_f in macos.zip windows_release_x86_64.exe linux_release.x86_64; do
		printf 'synthetic export template payload for %s\n' "$_tpl_f" \
			>"$TPL_PUB_SRC/templates/$_tpl_f"
	done
	TPL_PUB="$WORK_DIR/publisher-layout.tpz"
	( cd "$TPL_PUB_SRC" && zip -q -r "$TPL_PUB" templates ) ||
		die 2 "could not build the synthetic publisher-layout template archive"
	TPL_PUB_SHA512="$($SHA512_CMD "$TPL_PUB" | awk '{print $1}')"
	[ -n "$TPL_PUB_SHA512" ] || die 2 "could not digest the synthetic publisher-layout archive"

	TOOLS_INSTALL="$WORK_DIR/tools-ci-tpl-install"
	make_tools_copy "$TOOLS_INSTALL" "$TPL_PUB_SHA512"

	INSTALL_DEST="$WORK_DIR/install-dest"
	rm -rf "$INSTALL_DEST"
	mkdir -p "$INSTALL_DEST"
	expect_case "install-templates installs an archive laid out like the publisher's .tpz" 0 \
		ci_copy_at "$TOOLS_INSTALL" --out "$WORK_DIR/install-out" install-templates \
		--archive "$TPL_PUB" --dest "$INSTALL_DEST" --mode release

	CASES_RUN=$((CASES_RUN + 1))
	if [ "$(head -n 1 "$INSTALL_DEST/$TVER/version.txt" 2>/dev/null)" = "$TVER" ] &&
		[ -s "$INSTALL_DEST/$TVER/macos.zip" ] &&
		[ -s "$INSTALL_DEST/$TVER/windows_release_x86_64.exe" ] &&
		[ -s "$INSTALL_DEST/$TVER/linux_release.x86_64" ] &&
		[ ! -e "$INSTALL_DEST/$TVER/templates" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: install-templates places templates/* at <dest>/<version>.stable -> $_ok"

	expect_case "verify-templates accepts the tree install-templates produced" 0 \
		ci_copy_at "$TOOLS_PASS" verify-templates --dir "$INSTALL_DEST" --mode release

	# A payload whose version.txt names another version must be refused BEFORE
	# anything is placed in the destination.
	TPL_BADVER_SRC="$WORK_DIR/bad-version-layout"
	rm -rf "$TPL_BADVER_SRC"
	mkdir -p "$TPL_BADVER_SRC/templates"
	printf '4.7.1.stable\n' >"$TPL_BADVER_SRC/templates/version.txt"
	for _tpl_f in macos.zip windows_release_x86_64.exe linux_release.x86_64; do
		printf 'synthetic export template payload for %s\n' "$_tpl_f" \
			>"$TPL_BADVER_SRC/templates/$_tpl_f"
	done
	TPL_BADVER="$WORK_DIR/bad-version-layout.tpz"
	( cd "$TPL_BADVER_SRC" && zip -q -r "$TPL_BADVER" templates ) ||
		die 2 "could not build the wrong-version template archive"
	TPL_BADVER_SHA512="$($SHA512_CMD "$TPL_BADVER" | awk '{print $1}')"
	TOOLS_BADVER="$WORK_DIR/tools-ci-tpl-badver"
	make_tools_copy "$TOOLS_BADVER" "$TPL_BADVER_SHA512"
	BADVER_DEST="$WORK_DIR/install-badver"
	rm -rf "$BADVER_DEST"
	mkdir -p "$BADVER_DEST"
	expect_case "install-templates refuses a payload whose version.txt is wrong" nonzero \
		ci_copy_at "$TOOLS_BADVER" --out "$WORK_DIR/install-badver-out" install-templates \
		--archive "$TPL_BADVER" --dest "$BADVER_DEST" --mode release
	CASES_RUN=$((CASES_RUN + 1))
	if [ -z "$(ls -A "$BADVER_DEST" 2>/dev/null)" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a refused install leaves the destination empty -> $_ok"

	# An EXISTING installed tree must be preserved: the command refuses to
	# replace it rather than deleting it. Build a synthetic pre-existing tree
	# and prove two different failures (a valid archive against an existing
	# target, and a wrong-version payload) leave every byte of it alone.
	install_dest_manifest() {
		( cd "$1" && find . -type f | sort | while IFS= read -r _idm_f; do
			printf '%s ' "$_idm_f"
			$SHA512_CMD "$_idm_f" 2>/dev/null | awk '{print $1}'
		done )
	}
	EXIST_DEST="$WORK_DIR/install-existing"
	rm -rf "$EXIST_DEST"
	mkdir -p "$EXIST_DEST/$TVER"
	printf '%s\n' "$TVER" >"$EXIST_DEST/$TVER/version.txt"
	for _tpl_f in macos.zip windows_release_x86_64.exe linux_release.x86_64; do
		printf 'pre-existing synthetic payload for %s\n' "$_tpl_f" \
			>"$EXIST_DEST/$TVER/$_tpl_f"
	done
	printf 'preserve-me\n' >"$EXIST_DEST/$TVER/marker.txt"
	EXIST_BEFORE="$(install_dest_manifest "$EXIST_DEST")"

	expect_case "install-templates refuses to replace an existing target" nonzero \
		ci_copy_at "$TOOLS_INSTALL" --out "$WORK_DIR/install-existing-out" install-templates \
		--archive "$TPL_PUB" --dest "$EXIST_DEST" --mode release
	expect_contains "the refusal names the existing target" 1 \
		"already exists" ci_copy_at "$TOOLS_INSTALL" --out "$WORK_DIR/install-existing-out" \
		install-templates --archive "$TPL_PUB" --dest "$EXIST_DEST" --mode release
	# A different failure (wrong version) must also leave the existing tree
	# untouched, not just the destination-policy refusal.
	expect_case "a wrong-version install leaves an existing target untouched" nonzero \
		ci_copy_at "$TOOLS_BADVER" --out "$WORK_DIR/install-existing-badver-out" \
		install-templates --archive "$TPL_BADVER" --dest "$EXIST_DEST" --mode release
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$EXIST_BEFORE" = "$(install_dest_manifest "$EXIST_DEST")" ] &&
		[ "$(cat "$EXIST_DEST/$TVER/marker.txt" 2>/dev/null)" = "preserve-me" ] &&
		[ "$(find "$EXIST_DEST" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an existing target survives every failed install -> $_ok"

	# The archive must match the pinned digest before extraction (M0.1).
	TAMPER_DEST="$WORK_DIR/install-tampered"
	rm -rf "$TAMPER_DEST"
	mkdir -p "$TAMPER_DEST"
	expect_case "install-templates refuses an archive that fails the pinned digest" nonzero \
		ci_copy_at "$TOOLS_INSTALL" --out "$WORK_DIR/install-tampered-out" install-templates \
		--archive "$TPL_STUB" --dest "$TAMPER_DEST" --mode release
	CASES_RUN=$((CASES_RUN + 1))
	if [ -z "$(ls -A "$TAMPER_DEST" 2>/dev/null)" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a digest-refused install leaves the destination empty -> $_ok"

	expect_case "install-templates requires --archive and --dest" 2 \
		ci_copy_at "$TOOLS_INSTALL" install-templates --archive "$TPL_PUB"
else
	log "note: zip is not installed; the install-templates publisher-layout regression was skipped"
fi

# ---------------------------------------------------------------------------
# 14. The workflow's warning watch. The policy lives in
#     tools/ci/scripts/warning_watch.sh, on top of the same classification code
#     `ci.sh` uses, so the workflow and the tooling cannot disagree about which
#     warnings are fatal (Opus recheck W2) and the summary is produced even
#     when an earlier step failed (Sol recheck finding 5, W1).
# ---------------------------------------------------------------------------
WW="$TOOLS_CI_DIR/scripts/warning_watch.sh"
WW_LOGS="$WORK_DIR/ww-logs"
mkdir -p "$WW_LOGS"
WW_SUMMARY="$WORK_DIR/ww-summary.md"

[ -x "$WW" ] || die 2 "missing or non-executable warning watch: $WW"

expect_case "warning_watch exits 0 when there are no captured logs" 0 sh "$WW" "$WORK_DIR/ww-absent"

: >"$WW_LOGS/clean.log"
expect_case "warning_watch exits 0 on a log with no warnings" 0 sh "$WW" "$WW_LOGS"

printf 'WARNING: plain unexpected warning\n' >"$WW_LOGS/plain.log"
expect_contains "warning_watch surfaces a plain warning without failing" 0 \
	"WARNING: plain unexpected warning" sh "$WW" "$WW_LOGS"

printf 'WARNING: Detected another project.godot at res://tools/tick_probe. The folder will be ignored.\n' \
	>"$WW_LOGS/accepted.log"
expect_contains "warning_watch labels an accepted warning" 0 "[accepted]" sh "$WW" "$WW_LOGS"

printf 'WARNING: Jolt Physics manifold cache exceeded capacity and contacts were ignored. Consider increasing maximum number of contact constraints in project settings.\n' \
	>"$WW_LOGS/jolt.log"
expect_contains "warning_watch fails on a Jolt physics warning" 1 \
	"Jolt Physics manifold cache exceeded" sh "$WW" "$WW_LOGS"
expect_contains "warning_watch prints every warning line, not only the fatal one" 1 \
	"WARNING: plain unexpected warning" sh "$WW" "$WW_LOGS"

rm -f "$WW_LOGS/jolt.log"

# The accepted job-system wait (R7) is printed and labelled, not fatal.
printf 'WARNING: Jolt Physics job system exceeded the maximum number of jobs. This should not happen. Please report this. Waiting for jobs to become available...\n' \
	>"$WW_LOGS/jolt-wait.log"
expect_contains "warning_watch labels the accepted Jolt job-system wait and passes" 0 \
	"Waiting for jobs to become available... [accepted]" sh "$WW" "$WW_LOGS"

rm -f "$WW_LOGS/jolt-wait.log"

# The run summary is written when the environment asks for one, which is what
# makes the step useful after a failure.
: >"$WW_SUMMARY"
GITHUB_STEP_SUMMARY="$WW_SUMMARY" sh "$WW" "$WW_LOGS" >/dev/null 2>&1
CASES_RUN=$((CASES_RUN + 1))
if grep -q '### Engine warnings' "$WW_SUMMARY" &&
	grep -qF 'WARNING: plain unexpected warning' "$WW_SUMMARY"; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: warning_watch writes the markdown run summary -> $_ok"
[ "$_ok" = "yes" ] || sed 's/^/  | /' "$WW_SUMMARY" >&2

# ---------------------------------------------------------------------------
# 15. The workflow file itself. Sol recheck finding 1 is that the committed
#     workflow was INVALID: `hashFiles` is a step-level function and actionlint
#     rejects it in a job-level `if`, which failed the whole workflow including
#     the checks job. The regression case is the absence of that expression; the
#     lint case runs when actionlint is installed (it is not on GitHub runners,
#     so it is reported as skipped there rather than assumed).
# ---------------------------------------------------------------------------
WORKFLOW="$PROJECT_DIR/.github/workflows/ci.yml"

CASES_RUN=$((CASES_RUN + 1))
if [ -f "$WORKFLOW" ] &&
	! grep -nE '^[[:space:]]*if:.*hashFiles' "$WORKFLOW" >/dev/null 2>&1; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: no job-level if: uses the step-level hashFiles function -> $_ok"
[ "$_ok" = "yes" ] || grep -nE '^[[:space:]]*if:.*hashFiles' "$WORKFLOW" >&2

# The export job must always run: a skipped job is a silent green, and the
# presets being absent is a failure `ci.sh export --check` reports explicitly.
CASES_RUN=$((CASES_RUN + 1))
if [ -f "$WORKFLOW" ] &&
	grep -q 'name: export preparation' "$WORKFLOW" &&
	! awk '/^  export-preparation:/{f=1; next} f && /^  [A-Za-z0-9_-]+:/{exit} f && /^    if:/{print; exit}' "$WORKFLOW" | grep -q .; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the export-preparation job carries no job-level condition -> $_ok"

# The warning watch step must run even when an earlier step failed, or the
# summary is skipped exactly when it matters (Sol recheck finding 5).
CASES_RUN=$((CASES_RUN + 1))
if [ -f "$WORKFLOW" ] &&
	grep -A3 'Warning watch - surface engine warnings' "$WORKFLOW" | grep -q 'if: always()'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the warning watch step runs with if: always() -> $_ok"

# The export job must install templates with the command that handles the
# publisher's templates/* layout; searching the archive for a <version>.stable
# directory fails on the official .tpz (coordinator follow-up).
CASES_RUN=$((CASES_RUN + 1))
if [ -f "$WORKFLOW" ] &&
	grep -q 'install-templates --archive' "$WORKFLOW" &&
	! grep -q 'find .* -name "$tver"' "$WORKFLOW"; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the export job installs via install-templates, not a version-directory search -> $_ok"

# The export-logs artifact must be scoped to actual evidence. Uploading all of
# tools/ci/out/ carried the scratch project copy (~100 MB with earlier preset
# packages) into the artifact (Sol/Opus F2).
CASES_RUN=$((CASES_RUN + 1))
_up_block=""
if [ -f "$WORKFLOW" ]; then
	_up_block="$(awk '/name: Upload export logs and reports/{f=1} f{print} f && /name: Upload built packages/{exit}' "$WORKFLOW")"
fi
if [ -n "$_up_block" ] &&
	printf '%s\n' "$_up_block" | grep -q 'tools/ci/out/logs/' &&
	printf '%s\n' "$_up_block" | grep -q 'tools/ci/out/reports/' &&
	! printf '%s\n' "$_up_block" | grep -q 'path:[[:space:]]*tools/ci/out/[[:space:]]*$' &&
	! printf '%s\n' "$_up_block" | grep -q 'project-copy'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the export-logs artifact uploads only logs/ and reports/, not the scratch copy -> $_ok"
[ "$_ok" = "yes" ] || printf '%s\n' "$_up_block" | sed 's/^/  | /' >&2

# A failed or inventory-rejected build must never be uploaded as a successful
# package set. The package upload therefore runs only when every prior step
# succeeded; failure evidence still uploads via the always() logs step.
CASES_RUN=$((CASES_RUN + 1))
_pkg_block=""
if [ -f "$WORKFLOW" ]; then
	_pkg_block="$(awk '/^      - name: Upload built packages/{f=1} f && /^      - name:/ && $0 !~ /Upload built packages/{exit} f && /^  [A-Za-z_-]+:$/ {exit} f{print}' "$WORKFLOW")"
fi
if [ -n "$_pkg_block" ] && printf '%s\n' "$_pkg_block" | grep -q 'if: success()'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the package upload is skipped unless all prior steps succeeded -> $_ok"
[ "$_ok" = "yes" ] || printf '%s\n' "$_pkg_block" | sed 's/^/  | /' >&2

# M0.5: the contract suites must run from the checked-out candidate in a
# headless standard-library job. It must need no editor/templates, run every
# suite listed below and every `required` suite script in contracts.list, and
# fail explicitly on a missing or failing suite.
_contract_block=""
if [ -f "$WORKFLOW" ]; then
	_contract_block="$(awk '/^  contract-suites:/{f=1} f && /^  [A-Za-z_-]+:$/ && $0 !~ /contract-suites:/{exit} f{print}' "$WORKFLOW")"
fi

CASES_RUN=$((CASES_RUN + 1))
if [ -n "$_contract_block" ] &&
	printf '%s\n' "$_contract_block" | grep -q '^  contract-suites:' &&
	printf '%s\n' "$_contract_block" | grep -q 'runs-on: ubuntu-latest' &&
	! printf '%s\n' "$_contract_block" | grep -q 'ci.sh' &&
	! printf '%s\n' "$_contract_block" | grep -q 'install-templates'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the contract-suites job is headless and needs no editor/templates -> $_ok"

# The suite scripts the job's loop names: lines holding only a path to a .sh
# file (and the loop's line continuation), so a path in a comment or a message
# does not count as a run suite.
_suite_lines="$(printf '%s\n' "$_contract_block" |
	sed -n 's/^[[:space:]]*\([A-Za-z0-9_./-]*\.sh\)[[:space:]]*\\\{0,1\}$/\1/p')"

CASES_RUN=$((CASES_RUN + 1))
_missing_suite=no
for _need_suite in schemas/handling/run_tests.sh schemas/course/run_tests.sh \
	tools/car_recipe_schema/run_tests.sh tools/course_catalog_lab/run_tests.sh \
	tools/car_catalog_lab/run_tests.sh tools/course_content_lab/run_tests.sh \
	fixtures/observation/run_tests.sh fixtures/intent/run_tests.sh fixtures/scenario/run_tests.sh \
	tools/python_pin/tests/test_verify.sh tools/release_package/run_tests.sh; do
	if ! printf '%s\n' "$_suite_lines" | grep -qxF -- "$_need_suite"; then
		_missing_suite=yes
		printf '  | contract-suites does not run %s\n' "$_need_suite" >&2
	fi
done
if [ "$_missing_suite" = "no" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the contract-suites job runs all eleven listed suites -> $_ok"

# Every suite script contracts.list marks `required` runs there too. A list
# with no required suite script means the inventory moved or broke: fail.
CASES_RUN=$((CASES_RUN + 1))
_required_suites=""
if [ -f "$TOOLS_CI_DIR/contracts.list" ]; then
	_required_suites="$(awk -F'|' '$1 == "required" && $2 ~ /\.sh$/ {print $2}' "$TOOLS_CI_DIR/contracts.list")"
fi
_missing_suite=no
[ -n "$_required_suites" ] || _missing_suite=yes
for _need_suite in $_required_suites; do
	if ! printf '%s\n' "$_suite_lines" | grep -qxF -- "$_need_suite"; then
		_missing_suite=yes
		printf '  | contract-suites does not run required %s\n' "$_need_suite" >&2
	fi
done
if [ "$_missing_suite" = "no" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the contract-suites job runs every required suite script in contracts.list -> $_ok"

CASES_RUN=$((CASES_RUN + 1))
if printf '%s\n' "$_contract_block" | grep -q 'required contract suite is missing' &&
	printf '%s\n' "$_contract_block" | grep -q 'failed=1' &&
	printf '%s\n' "$_contract_block" | grep -q 'exit 1' &&
	printf '%s\n' "$_contract_block" | grep -q 'bash is unavailable' &&
	printf '%s\n' "$_contract_block" | grep -q 'python3 is unavailable'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the contract-suites job fails closed on missing/failing suites and checks bash+python3 -> $_ok"

# Every build/check invocation in the export job must bind its evidence to the
# exact source revision (R3): export --check and each preset export.
CASES_RUN=$((CASES_RUN + 1))
_exp_block=""
if [ -f "$WORKFLOW" ]; then
	_exp_block="$(awk '/^  export-preparation:/{f=1} f && /^  [A-Za-z_-]+:$/ && $0 !~ /export-preparation:/{exit} f{print}' "$WORKFLOW")"
fi
_src_count=0
if [ -n "$_exp_block" ]; then
	_src_count="$(printf '%s\n' "$_exp_block" | grep -Fc -- '--source-sha "${{ github.sha }}"')"
fi
if [ "$_src_count" -ge 2 ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: every export-job check/build call records the source SHA ($_src_count) -> $_ok"
[ "$_ok" = "yes" ] || printf '%s\n' "$_exp_block" | sed 's/^/  | /' >&2

# F1: the export job must actually run the tooling self-test with the
# verified templates and fail when the template-dependent failure-path cases
# would skip; otherwise hosted CI cannot evidence them.
CASES_RUN=$((CASES_RUN + 1))
if printf '%s\n' "$_exp_block" | grep -q 'tools/ci/tests/run_tests.sh' &&
	printf '%s\n' "$_exp_block" | grep -q 'the pinned export templates are not installed on this host' &&
	printf '%s\n' "$_exp_block" | grep -q 'no installed Godot matches pin' &&
	printf '%s\n' "$_exp_block" | grep -q 'required export failure-path case did not pass'; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: the export job runs the self-test and fails if required cases skip -> $_ok"

if command -v actionlint >/dev/null 2>&1; then
	expect_case "actionlint accepts the committed workflow" 0 actionlint "$WORKFLOW"
else
	log "note: actionlint is not installed; the workflow lint case was skipped"
fi

# ---------------------------------------------------------------------------
# 16. A package is more than its main file (Opus recheck finding E3). The Linux
#     preset declares binary_format/embed_pck=false, so the export must write a
#     sidecar .pck next to the output and the tooling must report its digest:
#     the main Linux binary IS the pinned stock template, so its digest
#     identifies no game content at all. Engine-backed and needs the pinned
#     templates installed where the engine reads them, so the case is skipped
#     (and reported as skipped) on a host without them -- a GitHub checks runner
#     has none.
# ---------------------------------------------------------------------------
if [ "$_e2e" = "yes" ]; then
	_real_edir="$(ci_templates_engine_dir 2>/dev/null || true)"
	if [ -n "$_real_edir" ] &&
		[ -s "$_real_edir/$TVER/macos.zip" ] &&
		[ -s "$_real_edir/$TVER/windows_release_x86_64.exe" ] &&
		[ -s "$_real_edir/$TVER/linux_release.x86_64" ]; then
		REALHOME="$WORK_DIR/realhome"
		mkdir -p "$REALHOME"
		_rdir="$(HOME="$REALHOME"; export HOME; ci_templates_engine_dir)"
		mkdir -p "$_rdir/$TVER"
		# The engine needs REAL template binaries to export, so this case copies
		# the three files it needs out of the host's installed tree into the
		# sandbox. They are COPIES, never links: nothing the suite writes can
		# reach an installed template through this path, and the originals are
		# only ever read.
		cp "$_real_edir/$TVER/version.txt" "$_rdir/$TVER/version.txt"
		for _rt in macos.zip windows_release_x86_64.exe linux_release.x86_64; do
			cp "$_real_edir/$TVER/$_rt" "$_rdir/$TVER/$_rt" ||
				die 2 "could not copy the installed template $_rt into the sandbox"
		done
		cp "$REAL_CFG" "$SPROJ/export_presets.cfg"
		PKG="$WORK_DIR/pkg"
		mkdir -p "$PKG"
		# ci_abs_path resolves existing prefixes physically, so the report names
		# the real path even when TMPDIR itself is a symlink (macOS /var).
		_pkg_dir="$(cd "$PKG" && pwd -P)"
		expect_case "export builds the Linux preset with the pinned templates" 0 \
			ci_at_home "$REALHOME" "$SPROJ" --source-sha "deadbeefcafe1234" \
			export --export "Linux x86-64" --out "$PKG/linux"
		# The report the run wrote must carry the sidecar's path and digest: the
		# main Linux binary is the pinned stock template, so its digest alone
		# says nothing about the game content that was packaged.
		expect_contains "export reports the sidecar .pck path and digest (E3)" 0 \
			"pck=$_pkg_dir/linux.pck" grep -h "export result=pass" \
			"$SPROJ/tools/ci/out/reports/"export-*.txt
		CASES_RUN=$((CASES_RUN + 1))
		if [ -s "$PKG/linux.pck" ] &&
			grep -qh "pck_sha256=[0-9a-f]\{64\}" "$SPROJ/tools/ci/out/reports/"export-*.txt; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: the Linux package's sidecar .pck exists, is non-empty and is hashed -> $_ok"

	# The inventory report filename carries both the supplied source SHA and
	# the same attempt id as this run's report, so a downloaded artifact names
	# its source revision and exact attempt (R3, Sol 675ec1c finding 2).
		_e3_rep="$(ls -1t "$SPROJ/tools/ci/out/reports/"export-linux-x86-64-*.txt 2>/dev/null | head -n 1)"
		_e3_attempt=""
		if [ -n "$_e3_rep" ]; then
			_e3_attempt="${_e3_rep##*/}"
			_e3_attempt="${_e3_attempt#export-linux-x86-64-}"
			_e3_attempt="${_e3_attempt%.txt}"
		fi
		CASES_RUN=$((CASES_RUN + 1))
		if [ -n "$_e3_attempt" ] &&
			[ -s "$SPROJ/tools/ci/out/reports/export-package-inventory-linux-x86-64-deadbeefcafe-${_e3_attempt}.txt" ] &&
			grep -q '^verdict=PASS' "$SPROJ/tools/ci/out/reports/export-package-inventory-linux-x86-64-deadbeefcafe-${_e3_attempt}.txt"; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: the inventory report carries the source SHA and the same attempt id -> $_ok"

	# Relative --out for every preset, from a caller-specified working
	# directory, exactly as the workflow invokes it. Before canonicalisation,
	# Godot resolved the relative path against --path (the scratch project),
	# so the wrapper reported "export produced no output" while the package sat
	# in tools/ci/out/project-copy/. Each preset gets its own caller directory
	# and its own output name; the checks below run immediately after that
	# preset's export, before the next run replaces the scratch copy.
	while IFS='|' read -r _rp_name _rp_ext; do
		[ -n "$_rp_name" ] || continue
		_rp_cwd="$WORK_DIR/relcwd-$(printf '%s' "$_rp_name" | tr ' ' '-')"
		rm -rf "$_rp_cwd"
		mkdir -p "$_rp_cwd"
		_rp_out="build/${_rp_name}${_rp_ext:+.$_rp_ext}"
		expect_case "relative --out exports preset '$_rp_name'" 0 \
			ci_rel_at_home "$_rp_cwd" "$REALHOME" "$SPROJ" export --export "$_rp_name" --out "$_rp_out"
		_rp_expected="$_rp_cwd/build/${_rp_name}${_rp_ext:+.$_rp_ext}"
		CASES_RUN=$((CASES_RUN + 1))
		if [ -s "$_rp_expected" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: preset '$_rp_name' wrote its package at the caller-relative path -> $_ok"
		[ "$_ok" = "yes" ] || log "  expected a non-empty file at '$_rp_expected'" >&2

		CASES_RUN=$((CASES_RUN + 1))
		if [ ! -e "$SPROJ/tools/ci/out/project-copy/$_rp_out" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: preset '$_rp_name' did NOT write into the scratch project copy -> $_ok"

		# F1: per-preset engine logs must survive, not be overwritten by the
		# next invocation's identical export-2-export.log name.
		_rp_slug="$(ci_preset_slug "$_rp_name")"
		_rp_log="$(ls -1t "$SPROJ/tools/ci/out/logs/"*/export-${_rp_slug}-2-export.log 2>/dev/null | head -n 1)"
		CASES_RUN=$((CASES_RUN + 1))
		if [ -n "$_rp_log" ] && [ -s "$_rp_log" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: preset '$_rp_name' kept its own engine export log -> $_ok"

		# F3/Sol 2: the inventory report carries the same per-attempt token as
		# this run's report, so it cannot be associated with another attempt.
		_rp_rep="$(ls -1t "$SPROJ/tools/ci/out/reports/"export-${_rp_slug}-*.txt 2>/dev/null | head -n 1)"
		_rp_attempt=""
		if [ -n "$_rp_rep" ]; then
			_rp_attempt="${_rp_rep##*/}"
			_rp_attempt="${_rp_attempt#export-${_rp_slug}-}"
			_rp_attempt="${_rp_attempt%.txt}"
		fi
		CASES_RUN=$((CASES_RUN + 1))
		if [ -n "$_rp_attempt" ] &&
			[ -s "$SPROJ/tools/ci/out/reports/export-package-inventory-${_rp_slug}-${_rp_attempt}.txt" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: preset '$_rp_name' produced an inventory report carrying its own attempt id -> $_ok"

		# The per-run report must carry the same preset slug as the logs.
		_rp_report_found=no
		for _rp_f in "$SPROJ/tools/ci/out/reports/export-${_rp_slug}"-*.txt; do
			if [ -s "$_rp_f" ]; then
				_rp_report_found=yes
				break
			fi
		done
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_rp_report_found" = "yes" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
			fi
		log "case $CASES_RUN: preset '$_rp_name' kept its own named run report -> $_ok"
	done <<EOF
macOS Apple Silicon|zip
Windows x86-64|exe
Linux x86-64|
EOF

	# R2: a pre-existing output or sidecar must be REFUSED, never silently
	# reused by a later engine run that writes nothing, and never deleted or
	# overwritten by ci.sh. Both files stay byte-identical.
	REFUSE_CWD="$WORK_DIR/refuse-cwd"
	rm -rf "$REFUSE_CWD"
	mkdir -p "$REFUSE_CWD/build"
	printf 'STALE MAIN\n' >"$REFUSE_CWD/build/stale-package"
	printf 'STALE PCK\n' >"$REFUSE_CWD/build/stale-package.pck"
	REFUSE_LOG="$WORK_DIR/refuse-export.log"
	ci_rel_at_home "$REFUSE_CWD" "$REALHOME" "$SPROJ" --godot "$_e2e_bin" \
		export --export "Linux x86-64" --out "build/stale-package" \
		>"$REFUSE_LOG" 2>&1
	_refuse_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_refuse_rc" -ne 0 ] &&
		grep -q "refusing to overwrite existing output" "$REFUSE_LOG" &&
		! grep -q "export result=pass" "$REFUSE_LOG" &&
		[ "$(cat "$REFUSE_CWD/build/stale-package")" = "STALE MAIN" ] &&
		[ "$(cat "$REFUSE_CWD/build/stale-package.pck")" = "STALE PCK" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an existing main+sidecar target is refused and left byte-identical -> $_ok"
	[ "$_ok" = "yes" ] || sed 's/^/  | /' "$REFUSE_LOG" >&2

	# A leftover sidecar alone must also refuse: otherwise an engine run that
	# wrote no main file could still be validated against old pack bytes.
	rm -f "$REFUSE_CWD/build/stale-package"
	REFUSE_LOG2="$WORK_DIR/refuse-export-2.log"
	ci_rel_at_home "$REFUSE_CWD" "$REALHOME" "$SPROJ" --godot "$_e2e_bin" \
		export --export "Linux x86-64" --out "build/stale-package" \
		>"$REFUSE_LOG2" 2>&1
	_refuse_rc2=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_refuse_rc2" -ne 0 ] &&
		grep -q "refusing to overwrite existing output" "$REFUSE_LOG2" &&
		[ "$(cat "$REFUSE_CWD/build/stale-package.pck")" = "STALE PCK" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a pre-existing sidecar alone is refused, not treated as the package -> $_ok"

	# A dangling symlink at the target is an existing path too: ci.sh must
	# never write through a link.
	ln -s "$REFUSE_CWD/does-not-exist" "$REFUSE_CWD/build/broken-package"
	REFUSE_LOG3="$WORK_DIR/refuse-export-3.log"
	ci_rel_at_home "$REFUSE_CWD" "$REALHOME" "$SPROJ" --godot "$_e2e_bin" \
		export --export "Linux x86-64" --out "build/broken-package" \
		>"$REFUSE_LOG3" 2>&1
	_refuse_rc3=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_refuse_rc3" -ne 0 ] &&
		grep -q "refusing to overwrite existing output" "$REFUSE_LOG3" &&
		[ ! -e "$REFUSE_CWD/build/broken-package" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a dangling symlink target is refused and never written through -> $_ok"

	# End-to-end Sol 245ee1d reproduction: `via -> elsewhere/inner` and a
	# caller-relative --out of `via/../package`. Filesystem semantics put the
	# package in elsewhere/, not beside the symlink.
	SYM_CWD="$WORK_DIR/symcwd"
	SYM_ELSE="$WORK_DIR/symelsewhere"
	rm -rf "$SYM_CWD" "$SYM_ELSE"
	mkdir -p "$SYM_CWD" "$SYM_ELSE/inner"
	ln -s "$SYM_ELSE/inner" "$SYM_CWD/via"
	if [ -L "$SYM_CWD/via" ]; then
		expect_case "a symlink+'..' --out exports at the filesystem-resolved path" 0 \
			ci_rel_at_home "$SYM_CWD" "$REALHOME" "$SPROJ" export --export "Linux x86-64" --out "via/../package"
		_sym_else_real="$(cd "$SYM_ELSE" && pwd -P)"
		CASES_RUN=$((CASES_RUN + 1))
		if [ -s "$_sym_else_real/package" ] && [ ! -e "$SYM_CWD/package" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: the exported package is at the resolved target parent, not the symlink parent -> $_ok"
		[ "$_ok" = "yes" ] || log "  expected '$_sym_else_real/package', found no such file or found '$SYM_CWD/package'" >&2
	else
		log "note: symlinks are unavailable; the end-to-end symlink+'..' export case was skipped"
	fi

	# Sol 675ec1c finding 1: two invocations with independent CI scratch roots
	# and the SAME package destination must never claim each other's bytes. A
	# takes the destination lock and its engine shim writes nothing; B overlaps
	# A's preflight, blocks, then exports successfully after A releases.
	CONC="$WORK_DIR/concurrent"
	rm -rf "$CONC"
	mkdir -p "$CONC/out-a" "$CONC/out-b"
	SHARED="$CONC/shared-package"
	SHIM_NOOP="$CONC/godot-noop-export"
	cat >"$SHIM_NOOP" <<EOF
#!/bin/sh
_real="$_e2e_bin"
# IMPORTANT: do not delegate export calls. This attempt must write nothing,
# which is the zero-write engine failure the lock has to survive.
case " \$* " in
	*" --export-"*)
		touch "$CONC/ready-a"
		while [ ! -e "$CONC/done-a" ]; do
			sleep 0.2 2>/dev/null || sleep 1
		done
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$SHIM_NOOP"
	rm -f "$CONC/ready-a" "$CONC/done-a"

	# Give each concurrent attempt its own copied-template HOME (copies inside
	# this suite's private directory; installed templates are only read), so
	# independent attempts never share an engine user-data path.
	_conc_tdir="$(HOME="$REALHOME"; export HOME; ci_templates_engine_dir)/$TVER"
	for _conc_h in a b c na nb sa sb la lb ia ib ic is; do
		_conc_home="$CONC/home-$_conc_h"
		mkdir -p "$_conc_home"
		_conc_dir="$(HOME="$_conc_home"; export HOME; ci_templates_engine_dir)"
		mkdir -p "$_conc_dir/$TVER"
		cp "$_conc_tdir/version.txt" "$_conc_tdir/macos.zip" \
			"$_conc_tdir/windows_release_x86_64.exe" "$_conc_tdir/linux_release.x86_64" \
			"$_conc_dir/$TVER/" 2>/dev/null
		# Godot writes transient `tmpproject.binary` into $TMPDIR during export;
		# give every concurrent attempt its own subtree.
		mkdir -p "$CONC/tmp-$_conc_h"
	done

	( export TMPDIR="$CONC/tmp-a"; ci_rel_at_home "$CONC" "$CONC/home-a" "$SPROJ" --godot "$SHIM_NOOP" --out "$CONC/out-a" \
		export --export "Linux x86-64" --out "$SHARED" ) >"$CONC/a.log" 2>&1 &
	_conc_a=$!
	_conc_waited=0
	# Test-coordination liveness only (waiting for the shim marker); lock
	# ownership is decided atomically inside ci.sh, never from a PID probe.
	while [ ! -e "$CONC/ready-a" ]; do
		kill -0 "$_conc_a" 2>/dev/null || break
		_conc_waited=$((_conc_waited + 1))
		[ "$_conc_waited" -ge 300 ] && break
		sleep 0.2 2>/dev/null || sleep 1
	done

	( export TMPDIR="$CONC/tmp-b"; ci_rel_at_home "$CONC" "$CONC/home-b" "$SPROJ" --godot "$_e2e_bin" --out "$CONC/out-b" \
		export --export "Linux x86-64" --out "$SHARED" ) >"$CONC/b.log" 2>&1 &
	_conc_b=$!
	sleep 2 2>/dev/null || sleep 2
	CASES_RUN=$((CASES_RUN + 1))
	if kill -0 "$_conc_b" 2>/dev/null && [ ! -e "$SHARED" ] && [ ! -e "$SHARED.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the overlapping invocation waits instead of claiming the destination -> $_ok"

	: >"$CONC/done-a"
	wait "$_conc_a" 2>/dev/null; _conc_a_rc=$?
	wait "$_conc_b" 2>/dev/null; _conc_b_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_conc_a_rc" -ne 0 ] && [ "$_conc_b_rc" -eq 0 ] &&
		grep -q "export produced no output" "$CONC/a.log" &&
		! grep -q "export: PASS\|export result=pass" "$CONC/a.log" &&
		[ -s "$SHARED" ] && [ -s "$SHARED.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the zero-write attempt fails and the blocked attempt delivers the package -> $_ok"
	[ "$_ok" = "yes" ] || { sed 's/^/  | A: /' "$CONC/a.log" >&2; sed 's/^/  | B: /' "$CONC/b.log" >&2; }

	# B's report must name exactly the bytes actually at the shared destination.
	_conc_b_rep="$(ls -1t "$CONC/out-b/reports/"export-linux-x86-64-*.txt 2>/dev/null | head -n 1)"
	_conc_main_sha="$(ci_sha256 "$SHARED")"
	_conc_pck_sha="$(ci_sha256 "$SHARED.pck")"
	CASES_RUN=$((CASES_RUN + 1))
	if [ -n "$_conc_b_rep" ] &&
		grep -q "sha256=$_conc_main_sha" "$_conc_b_rep" &&
		grep -q "pck_sha256=$_conc_pck_sha" "$_conc_b_rep"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the successful concurrent attempt's report matches the delivered digests -> $_ok"

	# The failed attempt must not leave any PASS inventory of its own. Lock
	# files persist as inert regular files; advisory locks are already released,
	# so re-exporting the same destination after clearing its outputs succeeds.
	CASES_RUN=$((CASES_RUN + 1))
	if [ -f "$SHARED.ci-lock" ] && [ -f "$SHARED.pck.ci-lock" ] &&
		[ "$(grep -l '^verdict=PASS' "$CONC/out-a/reports/"export-package-inventory-*.txt 2>/dev/null | wc -l | tr -d ' ')" = "0" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: failed attempt leaves no PASS; persistent lock files remain -> $_ok"
	[ "$_ok" = "yes" ] || {
		ls -la "$SHARED.ci-lock" "$SHARED.pck.ci-lock" 2>&1 | sed 's/^/  | /' >&2
		ls -1 "$CONC/out-a/reports/"export-package-inventory-*.txt 2>/dev/null | sed 's/^/  | /' >&2
	}

	rm -f "$SHARED" "$SHARED.pck"
	( export TMPDIR="$CONC/tmp-c"; ci_rel_at_home "$CONC" "$CONC/home-c" "$SPROJ" --godot "$_e2e_bin" --out "$CONC/out-c" \
		export --export "Linux x86-64" --out "$SHARED" ) >"$CONC/c.log" 2>&1
	_conc_c_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_conc_c_rc" -eq 0 ] && [ -s "$SHARED" ] && [ -s "$SHARED.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: stale persistent lock files do not block a later export -> $_ok"

	# Non-overlapping destinations must both succeed concurrently; locking is
	# keyed per destination and does not serialize unrelated paths. Godot itself
	# writes a fixed per-user temp file (`NSTemporaryDirectory()/tmpproject.binary`)
	# during every export, so the test serializes only the ENGINE export call
	# through a private slot; both ci.sh processes and their destination locks
	# otherwise run concurrently and independently.
	ENGINE_SLOT_WRAP="$CONC/godot-engine-slot"
	cat >"$ENGINE_SLOT_WRAP" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		while ! mkdir "$CONC/engine-slot" 2>/dev/null; do
			sleep 0.2 2>/dev/null || sleep 1
		done
		"\$_real" "\$@"
		_rc=\$?
		rmdir "$CONC/engine-slot" 2>/dev/null
		exit "\$_rc"
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$ENGINE_SLOT_WRAP"
	rm -rf "$CONC/engine-slot"
	CONC_NA="$CONC/none-a"
	CONC_NB="$CONC/none-b"
	rm -rf "$CONC_NA" "$CONC_NB"
	mkdir -p "$CONC_NA" "$CONC_NB"
	( export TMPDIR="$CONC/tmp-na"; ci_rel_at_home "$CONC_NA" "$CONC/home-na" "$SPROJ" --godot "$ENGINE_SLOT_WRAP" --out "$CONC_NA/out" \
		export --export "Linux x86-64" --out "$CONC_NA/package-one" ) >"$CONC/na.log" 2>&1 &
	_conc_na=$!
	( export TMPDIR="$CONC/tmp-nb"; ci_rel_at_home "$CONC_NB" "$CONC/home-nb" "$SPROJ" --godot "$ENGINE_SLOT_WRAP" --out "$CONC_NB/out" \
		export --export "Linux x86-64" --out "$CONC_NB/package-two" ) >"$CONC/nb.log" 2>&1 &
	_conc_nb=$!
	wait "$_conc_na" 2>/dev/null; _conc_na_rc=$?
	wait "$_conc_nb" 2>/dev/null; _conc_nb_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_conc_na_rc" -eq 0 ] && [ "$_conc_nb_rc" -eq 0 ] &&
		[ -s "$CONC_NA/package-one" ] && [ -s "$CONC_NA/package-one.pck" ] &&
		[ -s "$CONC_NB/package-two" ] && [ -s "$CONC_NB/package-two.pck" ] &&
		[ -f "$CONC_NA/package-one.ci-lock" ] && [ -f "$CONC_NB/package-two.ci-lock" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: two nonoverlapping concurrent exports both succeed -> $_ok"
	[ "$_ok" = "yes" ] || {
		sed 's/^/  | NA: /' "$CONC/na.log" >&2
		sed 's/^/  | NB: /' "$CONC/nb.log" >&2
	}

	# Engine export lock (docs/evidence/ci-reliability-20261207.md). The engine
	# stages every export in its own temp directory, which honours neither
	# TMPDIR nor HOME (ci_engine_temp_dir), so ci.sh serializes the engine call
	# on one lock file there. The lock path must not move with TMPDIR, or two
	# runs with private TMPDIRs would each lock their own file.
	CASES_RUN=$((CASES_RUN + 1))
	_el_a="$(TMPDIR="$CONC/tmp-na"; export TMPDIR; ci_engine_export_lock_path 2>/dev/null)"
	_el_b="$(TMPDIR="$CONC/tmp-nb"; export TMPDIR; ci_engine_export_lock_path 2>/dev/null)"
	if [ -n "$_el_a" ] && [ "$_el_a" = "$_el_b" ] &&
		[ "$_el_a" = "$(ci_engine_temp_dir)/$CI_ENGINE_EXPORT_LOCK_NAME" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the engine export lock is one path in the engine temp directory, whatever TMPDIR says -> $_ok"
	[ "$_ok" = "yes" ] || log "  got '$_el_a' and '$_el_b'" >&2

	# The engine runs while ci.sh holds that lock. A private lock path keeps the
	# probe deterministic: another run's export cannot make it look held.
	case "$(command -v flock lockf 2>/dev/null | head -n 1)" in
		*/flock)
			_el_probe='flock -n "$CI_EXPORT_ENGINE_LOCK" true'
			_el_hold='flock -x -w 5'
			;;
		*)
			_el_probe='lockf -k -s -t 0 "$CI_EXPORT_ENGINE_LOCK" true'
			_el_hold='lockf -k -s -t 5'
			;;
	esac
	EL_GODOT="$CONC/godot-engine-lock-probe"
	cat >"$EL_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		if $_el_probe; then
			echo free >"$CONC/engine-lock-state"
		else
			echo held >"$CONC/engine-lock-state"
		fi
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$EL_GODOT"
	rm -rf "$CONC/el-cwd" "$CONC/engine-lock-state"
	mkdir -p "$CONC/el-cwd"
	( export TMPDIR="$CONC/tmp-na" CI_EXPORT_ENGINE_LOCK="$CONC/el-private.ci-lock"
		ci_rel_at_home "$CONC/el-cwd" "$CONC/home-na" "$SPROJ" --godot "$EL_GODOT" --out "$CONC/el-out" \
			export --export "Linux x86-64" --out "$CONC/el-cwd/package" ) >"$CONC/el.log" 2>&1
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$(cat "$CONC/engine-lock-state" 2>/dev/null)" = "held" ] &&
		CI_EXPORT_ENGINE_LOCK="$CONC/el-private.ci-lock" sh -c "$_el_probe"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the engine export runs under the engine export lock, released afterwards -> $_ok"
	[ "$_ok" = "yes" ] || sed 's/^/  | /' "$CONC/el.log" >&2

	# A live holder makes the export wait and then fail closed with ci.sh's own
	# structured verdict, before the engine is entered.
	rm -f "$CONC/el-hold-ready" "$CONC/el-hold-done" "$CONC/engine-lock-state"
	CI_EXPORT_ENGINE_LOCK="$CONC/el-private.ci-lock" $_el_hold "$CONC/el-private.ci-lock" \
		sh -c ': >"$1"; while [ ! -e "$2" ]; do sleep 0.2 2>/dev/null || sleep 1; done' sh \
		"$CONC/el-hold-ready" "$CONC/el-hold-done" &
	_el_hold_pid=$!
	_n=0
	while [ ! -e "$CONC/el-hold-ready" ]; do
		kill -0 "$_el_hold_pid" 2>/dev/null || break
		_n=$((_n + 1)); [ "$_n" -ge 100 ] && break
		sleep 0.2 2>/dev/null || sleep 1
	done
	rm -rf "$CONC/el-cwd"
	mkdir -p "$CONC/el-cwd"
	( export TMPDIR="$CONC/tmp-na" CI_EXPORT_ENGINE_LOCK="$CONC/el-private.ci-lock" CI_EXPORT_ENGINE_LOCK_WAIT=1
		ci_rel_at_home "$CONC/el-cwd" "$CONC/home-na" "$SPROJ" --godot "$EL_GODOT" --out "$CONC/el-out-held" \
			export --export "Linux x86-64" --out "$CONC/el-cwd/package" ) >"$CONC/el-held.log" 2>&1
	_el_held_rc=$?
	: >"$CONC/el-hold-done"
	wait "$_el_hold_pid" 2>/dev/null
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_el_held_rc" -ne 0 ] && [ -e "$CONC/el-hold-ready" ] && [ ! -e "$CONC/engine-lock-state" ] &&
		grep -q "timed out after 1s waiting for lock $CONC/el-private.ci-lock" "$CONC/el-held.log" &&
		grep -q 'reason=lock-timeout' "$CONC/el-out-held/reports/"export-linux-x86-64-*.txt 2>/dev/null; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a held engine export lock fails closed with reason=lock-timeout before the engine runs -> $_ok"
	[ "$_ok" = "yes" ] || sed 's/^/  | /' "$CONC/el-held.log" >&2

	# Regression for the false failures: two ci.sh runs exporting the macOS
	# preset of one project at the same time, each with its own TMPDIR, HOME,
	# CI_OUT and destination. The engine stages both bundles in
	# <engine temp dir>/<config/name>/ and both fat-binary extractions in
	# <engine temp dir>/_lipo/; without the lock they erased each other mid-
	# signing ("CodeSign: Failed to process nested resources",
	# "rename_error != 0"). Both must now pass.
	rm -rf "$CONC/mac-a" "$CONC/mac-b"
	mkdir -p "$CONC/mac-a" "$CONC/mac-b"
	( export TMPDIR="$CONC/tmp-na"; ci_rel_at_home "$CONC/mac-a" "$CONC/home-na" "$SPROJ" --godot "$_e2e_bin" --out "$CONC/mac-a/out" \
		export --export "macOS Apple Silicon" --out "$CONC/mac-a/package.zip" ) >"$CONC/mac-a.log" 2>&1 &
	_mac_a=$!
	( export TMPDIR="$CONC/tmp-nb"; ci_rel_at_home "$CONC/mac-b" "$CONC/home-nb" "$SPROJ" --godot "$_e2e_bin" --out "$CONC/mac-b/out" \
		export --export "macOS Apple Silicon" --out "$CONC/mac-b/package.zip" ) >"$CONC/mac-b.log" 2>&1 &
	_mac_b=$!
	wait "$_mac_a" 2>/dev/null; _mac_a_rc=$?
	wait "$_mac_b" 2>/dev/null; _mac_b_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_mac_a_rc" -eq 0 ] && [ "$_mac_b_rc" -eq 0 ] &&
		[ -s "$CONC/mac-a/package.zip" ] && [ -s "$CONC/mac-b/package.zip" ] &&
		grep -q 'export result=pass' "$CONC/mac-a/out/reports/"export-macos-apple-silicon-*.txt 2>/dev/null &&
		grep -q 'export result=pass' "$CONC/mac-b/out/reports/"export-macos-apple-silicon-*.txt 2>/dev/null; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: two concurrent macOS exports of one project both pass -> $_ok"
	[ "$_ok" = "yes" ] || {
		sed 's/^/  | MAC-A: /' "$CONC/mac-a.log" >&2
		sed 's/^/  | MAC-B: /' "$CONC/mac-b.log" >&2
	}

	# Sol 482069e finding 1: a destination may not live inside the reserved
	# .ci-lock namespace. Wrapper proves engine entry if the guard fails.
	NS_GODOT="$CONC/godot-ns-check"
	cat >"$NS_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*) touch "$CONC/ns-ready"; exit 0 ;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$NS_GODOT"
	rm -f "$CONC/ns-ready"
	NS_CWD="$CONC/ns-a"
	mkdir -p "$NS_CWD"
	( export TMPDIR="$CONC/tmp-ns-a"; ci_rel_at_home "$NS_CWD" "$CONC/home-na" "$SPROJ" --godot "$NS_GODOT" \
		--out "$CONC/out-ns-a" export --export "Linux x86-64" --out "$NS_CWD/namespace.exe.ci-lock" ) >"$CONC/ns.log" 2>&1
	_ns_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_ns_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns.log" &&
		[ ! -e "$CONC/ns-ready" ] && [ ! -e "$NS_CWD/namespace.exe.ci-lock" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a destination inside the .ci-lock namespace is rejected before the engine -> $_ok"

	# Direct __export-inner call: the reserved-namespace guard must check each
	# path separately. The worker previously concatenated the lowercased main
	# and sidecar names, so an output ending .ci-lock with a derived .pck
	# sidecar slipped past the guard. Prove refusal happens before any lock
	# file, project copy or engine invocation.
	DI_CWD="$CONC/direct-inner-ns"
	rm -rf "$DI_CWD"; mkdir -p "$DI_CWD"
	DI_DEST="$DI_CWD/namespace-direct.exe.ci-lock"
	DI_PCK="$DI_CWD/namespace-direct.exe.pck"
	rm -f "$CONC/ns-ready"
	( export TMPDIR="$CONC/tmp-di"; ci_rel_at_home "$DI_CWD" "$CONC/home-na" "$SPROJ" --godot "$NS_GODOT" \
		--out "$CONC/out-direct-inner" __export-inner "Linux x86-64" release "$DI_DEST" ) >"$CONC/direct-inner.log" 2>&1
	_di_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_di_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/direct-inner.log" &&
		[ ! -e "$CONC/ns-ready" ] && [ ! -e "$DI_DEST" ] && [ ! -L "$DI_DEST" ] &&
		[ ! -e "$DI_DEST.ci-lock" ] && [ ! -e "$DI_PCK" ] &&
		[ ! -d "$CONC/out-direct-inner/attempts" ] &&
		grep -rq 'reason=lock-namespace' "$CONC/out-direct-inner/reports" 2>/dev/null; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct __export-inner namespace destination is refused before locks, writes or engine -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  di_rc=$_di_rc dest=$([ -e "$DI_DEST" ] && echo present || echo absent) lock=$([ -e "$DI_DEST.ci-lock" ] && echo present || echo absent) ready=$([ -e "$CONC/ns-ready" ] && echo present || echo absent)" >&2; sed 's/^/  | /' "$CONC/direct-inner.log" >&2; }

	# Cooperating held-engine control: while another normal export holds its
	# engine seam, the rejected namespace destination must still not be used.
	NS_HOLD="$CONC/godot-ns-hold"
	cat >"$NS_HOLD" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		"\$_real" "\$@"
		_rc=\$?
		[ "\$_rc" -eq 0 ] || exit "\$_rc"
		touch "$CONC/ns-hold-ready"
		while [ ! -e "$CONC/ns-hold-done" ]; do sleep 0.2 2>/dev/null || sleep 1; done
		exit 0
		;;
esac
	"\$_real" "\$@"
	exit "\$?"
EOF
	chmod +x "$NS_HOLD"
	rm -f "$CONC/ns-hold-ready" "$CONC/ns-hold-done"
	NS_HOLD_CWD="$CONC/ns-hold"
	mkdir -p "$NS_HOLD_CWD"
	( export TMPDIR="$CONC/tmp-ns-hold"; ci_rel_at_home "$NS_HOLD_CWD" "$CONC/home-nb" "$SPROJ" --godot "$NS_HOLD" \
		--out "$CONC/out-ns-hold" export --export "Linux x86-64" --out "$NS_HOLD_CWD/package" ) >"$CONC/ns-hold.log" 2>&1 &
	_ns_hold_pid=$!
	_n=0
	while [ ! -e "$CONC/ns-hold-ready" ]; do
		kill -0 "$_ns_hold_pid" 2>/dev/null || break
		_n=$((_n + 1)); [ "$_n" -ge 300 ] && break
		sleep 0.2 2>/dev/null || sleep 1
	done
	CASES_RUN=$((CASES_RUN + 1))
	if [ -e "$CONC/ns-hold-ready" ] && [ ! -e "$NS_CWD/namespace.exe.ci-lock" ] &&
		[ -s "$NS_HOLD_CWD/package" ] && [ -s "$NS_HOLD_CWD/package.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a held normal export proceeds while the namespace destination stays unused -> $_ok"
	: >"$CONC/ns-hold-done"
	wait "$_ns_hold_pid" 2>/dev/null

	# Sol 482069e finding 2: two exports sharing one CI_OUT must not share a
	# mutable project copy or engine-log files. A holds its engine seam while B
	# runs against the SAME CI_OUT; A's copy/log must survive unchanged.
	HA_GODOT="$CONC/godot-hold-after"
	cat >"$HA_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		"\$_real" "\$@"
		_rc=\$?
		[ "\$_rc" -eq 0 ] || exit "\$_rc"
		touch "$CONC/ha-ready"
		while [ ! -e "$CONC/ha-done" ]; do sleep 0.2 2>/dev/null || sleep 1; done
		exit 0
		;;
esac
	"\$_real" "\$@"
	exit "\$?"
EOF
	chmod +x "$HA_GODOT"
	SHARED_OUT="$CONC/shared-out"
	rm -rf "$SHARED_OUT" "$CONC/ha-ready" "$CONC/ha-done"
	mkdir -p "$CONC/ha-a" "$CONC/ha-b"
	( export TMPDIR="$CONC/tmp-ha-a"; ci_rel_at_home "$CONC/ha-a" "$CONC/home-sa" "$SPROJ" --godot "$HA_GODOT" \
		--out "$SHARED_OUT" export --export "Linux x86-64" --out "$CONC/ha-a/package-one" ) >"$CONC/ha-a.log" 2>&1 &
	_ha_pid=$!
	_n=0
	while [ ! -e "$CONC/ha-ready" ]; do
		kill -0 "$_ha_pid" 2>/dev/null || break
		_n=$((_n + 1)); [ "$_n" -ge 300 ] && break
		sleep 0.2 2>/dev/null || sleep 1
	done
	_A_COPY="$(ls -1dt "$SHARED_OUT/attempts/"*/project-copy 2>/dev/null | head -n 1)"
	_A_LOG="$(find "$SHARED_OUT/logs" -name 'export-linux-x86-64-2-export.log' 2>/dev/null | head -n 1)"
	_A_COPY_OK=no; _A_LOG_SHA_BEFORE=""
	if [ -n "$_A_COPY" ] && [ -f "$_A_COPY/project.godot" ]; then _A_COPY_OK=yes; fi
	if [ -n "$_A_LOG" ] && [ -s "$_A_LOG" ]; then _A_LOG_SHA_BEFORE="$(ci_sha256 "$_A_LOG")"; fi
	# A holds the shared engine export lock while it is parked, which already
	# keeps every other exporter out of the engine's temp directory, so B uses
	# a private engine lock instead of waiting for A forever.
	( export TMPDIR="$CONC/tmp-ha-b" CI_EXPORT_ENGINE_LOCK="$CONC/ha-b-engine.ci-lock"; ci_rel_at_home "$CONC/ha-b" "$CONC/home-sb" "$SPROJ" --godot "$_e2e_bin" \
		--out "$SHARED_OUT" export --export "Linux x86-64" --out "$CONC/ha-b/package-two" ) >"$CONC/ha-b.log" 2>&1
	_ha_b_rc=$?
	_B_COPY="$(ls -1dt "$SHARED_OUT/attempts/"*/project-copy 2>/dev/null | head -n 1)"
	_COPY_STAMPS="$(find "$SHARED_OUT/attempts" -maxdepth 3 -name '.ci-tools-fingerprint' 2>/dev/null | wc -l | tr -d ' ')"
	_A_LOG_SHA_AFTER=""
	[ -n "$_A_LOG" ] && _A_LOG_SHA_AFTER="$(ci_sha256 "$_A_LOG")"
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_ha_b_rc" -eq 0 ] && [ "$_A_COPY_OK" = "yes" ] && [ -f "$_A_COPY/project.godot" ] &&
		[ -n "$_A_LOG_SHA_BEFORE" ] && [ "$_A_LOG_SHA_BEFORE" = "$_A_LOG_SHA_AFTER" ] &&
		[ "$_A_COPY" != "$_B_COPY" ] && [ -f "$_B_COPY/project.godot" ] &&
		[ "$_COPY_STAMPS" = "2" ] && [ -f "$_A_COPY/.ci-tools-fingerprint" ] && [ -f "$_B_COPY/.ci-tools-fingerprint" ] &&
		[ -s "$CONC/ha-a/package-one" ] && [ -s "$CONC/ha-b/package-two" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: concurrent exports sharing CI_OUT keep independent copies and logs -> $_ok"
	: >"$CONC/ha-done"
	wait "$_ha_pid" 2>/dev/null

	# --- Persistent OS-lock controls (Sol 675ec1c finding 1) ---------------
	# The lock object is <destination>.ci-lock, a persistent regular file that
	# advisory-locks (flock/lockf) across processes. It is never deleted or
	# truncated, and stale locks do not block later exports.
	HOLD_GODOT="$CONC/godot-hold-lock"
	cat >"$HOLD_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		touch "$CONC/hold-ready"
		while [ ! -e "$CONC/hold-done" ]; do
			sleep 0.2 2>/dev/null || sleep 1
		done
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$HOLD_GODOT"

	LOCK_FOREIGN_CWD="$CONC/lock-foreign"
	mkdir -p "$LOCK_FOREIGN_CWD"
	LOCK_FOREIGN_DEST="$LOCK_FOREIGN_CWD/package"
	rm -f "$CONC/hold-ready" "$CONC/hold-done" "$LOCK_FOREIGN_DEST" "$LOCK_FOREIGN_DEST.pck"
	printf 'user-sentinel\n' >"$LOCK_FOREIGN_DEST.ci-lock"
	_lock_sentinel_before="$(cat "$LOCK_FOREIGN_DEST.ci-lock")"
	(
		export TMPDIR="$CONC/tmp-lock-foreign"
		ci_rel_at_home "$LOCK_FOREIGN_CWD" "$CONC/home-ls" "$SPROJ" --godot "$HOLD_GODOT" \
			--out "$CONC/out-lock-foreign" export --export "Linux x86-64" --out "$LOCK_FOREIGN_DEST"
	) >"$CONC/lock-foreign.log" 2>&1 &
	_hold_pid=$!
	_n=0
	while [ ! -e "$CONC/hold-ready" ]; do
		kill -0 "$_hold_pid" 2>/dev/null || break
		_n=$((_n + 1))
		[ "$_n" -ge 300 ] && break
		sleep 0.2 2>/dev/null || sleep 1
	done
	# A second overlapping invocation must block on the live advisory lock and
	# then fail closed; it must not modify the foreign sentinel file.
	(
		export TMPDIR="$CONC/tmp-lock-second" CI_EXPORT_LOCK_WAIT=2
		ci_rel_at_home "$LOCK_FOREIGN_CWD" "$CONC/home-ls" "$SPROJ" --godot "$_e2e_bin" \
			--out "$CONC/out-lock-second" export --export "Linux x86-64" --out "$LOCK_FOREIGN_DEST"
	) >"$CONC/lock-second.log" 2>&1
	_lock_second_rc=$?
	unset CI_EXPORT_LOCK_WAIT
	: >"$CONC/hold-done"
	wait "$_hold_pid" 2>/dev/null
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_lock_second_rc" -ne 0 ] &&
		{ grep -q 'held by another process' "$CONC/lock-second.log" || grep -q 'already locked' "$CONC/lock-second.log" || grep -q 'timed out after .* waiting for lock' "$CONC/lock-second.log"; } &&
		[ "$(cat "$LOCK_FOREIGN_DEST.ci-lock")" = "$_lock_sentinel_before" ] &&
		[ ! -e "$LOCK_FOREIGN_DEST" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a foreign lock FILE is preserved, a live owner blocks others, and ci.sh emits its structured lock-timeout verdict -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_lock_second_rc" >&2; sed 's/^/  | /' "$CONC/lock-second.log" >&2; }

	CONC="$WORK_DIR/concurrent"
	# Deterministic reservation controls: a fixed token/suffix pair makes the
	# reservation collision reproducible without weakening production randomness.
	SHIM_FIXED="$CONC/shim-fixed"
	rm -rf "$SHIM_FIXED"; mkdir -p "$SHIM_FIXED"
	_real_mktemp="$(command -v mktemp)"
	_real_date="$(command -v date)"
	cat >"$SHIM_FIXED/mktemp" <<EOF
#!/bin/sh
for _a in "\$@"; do
	case "\$_a" in
		*XXXXXX*) _t="\${_a%XXXXXX}C01152"; rm -f "\$_t"; : >"\$_t"; printf '%s\n' "\$_t"; exit 0 ;;
	esac
done
exec "$_real_mktemp" "\$@"
EOF
	cat >"$SHIM_FIXED/date" <<EOF
#!/bin/sh
if [ "\$1" = "-u" ] || [ "\$1" = "-u+" ]; then
	printf '20260101T000000Z\n'
	exit 0
fi
exec "$_real_date" "\$@"
EOF
	chmod +x "$SHIM_FIXED/mktemp" "$SHIM_FIXED/date"

	RC_OUT="$CONC/report-collide"
	rm -rf "$RC_OUT"; mkdir -p "$RC_OUT/reports"
	RC_LOG1="$CONC/rc1.log"; RC_LOG2="$CONC/rc2.log"
	( export PATH="$SHIM_FIXED:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$RC_OUT" pin ) >"$RC_LOG1" 2>&1
	_rc1=$?
	_RC_FILE="$RC_OUT/reports/pin-20260101T000000Z-C01152.txt"
	_rc_before="$(cat "$_RC_FILE" 2>/dev/null)"
	( export PATH="$SHIM_FIXED:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$RC_OUT" pin ) >"$RC_LOG2" 2>&1
	_rc2=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_rc1" -eq 0 ] && [ "$_rc2" -ne 0 ] &&
		grep -q 'could not exclusively reserve' "$RC_LOG2" &&
		[ "$(cat "$_RC_FILE" 2>/dev/null)" = "$_rc_before" ] && [ -n "$_rc_before" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a forced same-second report-token collision cannot overwrite prior evidence -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc1=$_rc1 rc2=$_rc2 file=$_RC_FILE" >&2; cat "$RC_LOG2" >&2 | sed 's/^/  | /' >&2; }

	rm -rf "$RC_OUT"; mkdir -p "$RC_OUT/reports"
	ln -s "$CONC/does-not-exist-report" "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt"
	( export PATH="$SHIM_FIXED:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$RC_OUT" pin ) >"$RC_LOG2" 2>&1
	_rc2=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_rc2" -ne 0 ] && [ -L "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt" ] &&
		[ ! -e "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a dangling symlink at the report path is refused and preserved -> $_ok"

# A directory at the reserved report name must be refused without creating a
# child body inside it (two-operand ln would do exactly that).
rm -rf "$RC_OUT"; mkdir -p "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt"
( export PATH="$SHIM_FIXED:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$RC_OUT" pin ) >"$RC_LOG2" 2>&1
_rc2=$?
CASES_RUN=$((CASES_RUN + 1))
if [ "$_rc2" -ne 0 ] &&
	[ -d "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt" ] &&
	[ -z "$(ls -A "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt" 2>/dev/null)" ] &&
	[ -z "$(find "$RC_OUT/reports" -name '.ci-report-body.*' -print 2>/dev/null)" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a directory at the reserved report path is refused without linking inside -> $_ok"

# A symlink to a directory at the reserved name is likewise refused, with the
# target left untouched.
rm -rf "$RC_OUT" "$CONC/res-link-target"; mkdir -p "$RC_OUT/reports" "$CONC/res-link-target"
ln -s "$CONC/res-link-target" "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt"
( export PATH="$SHIM_FIXED:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$RC_OUT" pin ) >"$RC_LOG2" 2>&1
_rc2=$?
CASES_RUN=$((CASES_RUN + 1))
if [ "$_rc2" -ne 0 ] && [ -L "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt" ] &&
	[ "$(readlink "$RC_OUT/reports/pin-20260101T000000Z-C01152.txt")" = "$CONC/res-link-target" ] &&
	[ -z "$(ls -A "$CONC/res-link-target" 2>/dev/null)" ]; then
	_ok=yes
	CASES_OK=$((CASES_OK + 1))
else
	_ok=no
fi
log "case $CASES_RUN: a symlink to a directory at the reserved report path is refused -> $_ok"

	DIV_OUT="$CONC/report-divergence"
	rm -rf "$DIV_OUT" "$CONC/divcwd"; mkdir -p "$DIV_OUT/reports" "$CONC/divcwd"
	_GENERIC="$DIV_OUT/reports/export-20260101T000000Z-C01152.txt"
	_RENAMED="$DIV_OUT/reports/export-linux-x86-64-20260101T000000Z-C01152.txt"
	ln -s "$CONC/does-not-renamed" "$_RENAMED"
	DIV_GODOT="$CONC/godot-div-zero"
	cat >"$DIV_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --version "*) printf '4.7.2.stable.official.ed1daf0bf\n'; exit 0 ;;
	*" --export-"*) touch "$CONC/div-writer-called"; exit 0 ;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$DIV_GODOT"
	rm -f "$CONC/div-writer-called"
	( export PATH="$SHIM_FIXED:$PATH" TMPDIR="$CONC/tmp-div"; ci_rel_at_home "$CONC/divcwd" "$CONC/home-ia" "$SPROJ" \
		--godot "$DIV_GODOT" --out "$DIV_OUT" export --export "Linux x86-64" --out "$CONC/divcwd/package" ) >"$CONC/div.log" 2>&1
	_div_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_div_rc" -ne 0 ] && [ -L "$_RENAMED" ] && [ ! -e "$_RENAMED" ] &&
		[ -s "$_GENERIC" ] && grep -q 'attempt-id: 20260101T000000Z-C01152' "$_GENERIC" &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$_GENERIC" &&
		grep -q "^\[ci\] report: $_GENERIC$" "$CONC/div.log" &&
		[ ! -e "$CONC/div-writer-called" ] && [ ! -e "$CONC/divcwd/package" ] &&
		[ ! -e "$CONC/divcwd/package.ci-lock" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a failed preset rename keeps one visible report path for parent and worker -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  div_rc=$_div_rc islink=$([ -L "$_RENAMED" ] && echo y || echo n) generic=$_GENERIC" >&2; grep -n "report:" "$CONC/div.log" | sed 's/^/  | /' >&2; }

	# Force the destination to appear at publication time. Shimming python3 lets
	# the suite claim the final per-attempt report name just before os.link runs:
	# an exact-destination create-only link must fail closed and leave the
	# sentinel bytes, while a check-then-mv sequence would replace them.
	RACE_PY="$CONC/shim-python-race"
	rm -rf "$RACE_PY"; mkdir -p "$RACE_PY"
	_real_python3="$(command -v python3)"
	cat >"$RACE_PY/python3" <<EOF
#!/bin/sh
for _a in "\$@"; do
	case "\$_a" in
		*/export-linux-x86-64-20260101T000000Z-C01152.txt)
			printf 'sentinel-race\n' >"\$_a" 2>/dev/null
			;;
	esac
done
exec "$_real_python3" "\$@"
EOF
	chmod +x "$RACE_PY/python3"
	RACE_OUT="$CONC/report-race"
	rm -rf "$RACE_OUT" "$CONC/racecwd"; mkdir -p "$RACE_OUT/reports" "$CONC/racecwd"
	RACE_GENERIC="$RACE_OUT/reports/export-20260101T000000Z-C01152.txt"
	RACE_RENAMED="$RACE_OUT/reports/export-linux-x86-64-20260101T000000Z-C01152.txt"
	rm -f "$CONC/div-writer-called"
	( export PATH="$SHIM_FIXED:$RACE_PY:$PATH" TMPDIR="$CONC/tmp-race"; ci_rel_at_home "$CONC/racecwd" "$CONC/home-ia" "$SPROJ" \
		--godot "$DIV_GODOT" --out "$RACE_OUT" export --export "Linux x86-64" --out "$CONC/racecwd/package" ) >"$CONC/race.log" 2>&1
	_race_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_race_rc" -ne 0 ] &&
		[ "$(cat "$RACE_RENAMED" 2>/dev/null)" = "sentinel-race" ] &&
		[ -s "$RACE_GENERIC" ] &&
		grep -q 'attempt-id: 20260101T000000Z-C01152' "$RACE_GENERIC" &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$RACE_GENERIC" &&
		grep -q "^\[ci\] report: $RACE_GENERIC$" "$CONC/race.log" &&
		[ ! -e "$CONC/div-writer-called" ] && [ ! -e "$CONC/racecwd/package" ] &&
		[ ! -e "$CONC/racecwd/package.ci-lock" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a report path claimed at publication time is not replaced -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  race_rc=$_race_rc renamed=$(cat "$RACE_RENAMED" 2>/dev/null)" >&2; sed 's/^/  | /' "$CONC/race.log" >&2; }

	# -----------------------------------------------------------------------
	# Report publication at the real call sites, plus the pre-engine
	# .ci-lock guard. PUB_SEAM records EVERY Godot invocation, including
	# --version, then delegates to the real pinned editor.
	# -----------------------------------------------------------------------
	PUB_SEAM="$CONC/godot-pub-seam"
	cat >"$PUB_SEAM" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$CONC/pub-seam.log"
case " \$* " in
	*" --export-"*) touch "$CONC/pub-writer-called"; exit 0 ;;
esac
exec "$_e2e_bin" "\$@"
EOF
	chmod +x "$PUB_SEAM"
	PUB_SEAM_LOG="$CONC/pub-seam.log"
	PUB_WRITER="$CONC/pub-writer-called"

	# Outer call site, directory occupant: publication must fail before the
	# engine writes anything, leaving the directory empty and the generic
	# report carrying a truthful attempt-bound failure.
	PUB_OUT="$CONC/pub-outer-dir"
	rm -rf "$PUB_OUT" "$CONC/pubcwd-od" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$PUB_OUT/reports/export-linux-x86-64-pubdir1.txt" "$CONC/pubcwd-od"
	( export TMPDIR="$CONC/tmp-pub-od" ROADSTORM_CI_ATTEMPT_ID=pubdir1
		ci_rel_at_home "$CONC/pubcwd-od" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$PUB_OUT" export --export "Linux x86-64" --out "$CONC/pubcwd-od/pkg" ) >"$CONC/pub-outer-dir.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] &&
		[ -d "$PUB_OUT/reports/export-linux-x86-64-pubdir1.txt" ] &&
		[ -z "$(ls -A "$PUB_OUT/reports/export-linux-x86-64-pubdir1.txt" 2>/dev/null)" ] &&
		[ -s "$PUB_OUT/reports/export-pubdir1.txt" ] &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$PUB_OUT/reports/export-pubdir1.txt" &&
		grep -q "^\[ci\] report: $PUB_OUT/reports/export-pubdir1.txt$" "$CONC/pub-outer-dir.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/pubcwd-od/pkg" ] &&
		[ ! -e "$CONC/pubcwd-od/pkg.ci-lock" ] &&
		[ "$(wc -l <"$PUB_SEAM_LOG" 2>/dev/null | tr -d ' ')" = "1" ] &&
		grep -q -- '--version' "$PUB_SEAM_LOG"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer directory report occupant aborts publication before the engine writes -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-outer-dir.log" >&2; }

	# Outer call site, symlink-to-directory occupant.
	PUB_OUT="$CONC/pub-outer-sym"
	rm -rf "$PUB_OUT" "$CONC/pubcwd-os" "$CONC/pub-sym-target" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$PUB_OUT/reports" "$CONC/pubcwd-os" "$CONC/pub-sym-target"
	ln -s "$CONC/pub-sym-target" "$PUB_OUT/reports/export-linux-x86-64-pubsym1.txt"
	( export TMPDIR="$CONC/tmp-pub-os" ROADSTORM_CI_ATTEMPT_ID=pubsym1
		ci_rel_at_home "$CONC/pubcwd-os" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$PUB_OUT" export --export "Linux x86-64" --out "$CONC/pubcwd-os/pkg" ) >"$CONC/pub-outer-sym.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] &&
		[ -L "$PUB_OUT/reports/export-linux-x86-64-pubsym1.txt" ] &&
		[ -z "$(ls -A "$CONC/pub-sym-target" 2>/dev/null)" ] &&
		[ -s "$PUB_OUT/reports/export-pubsym1.txt" ] &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$PUB_OUT/reports/export-pubsym1.txt" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/pubcwd-os/pkg" ] &&
		[ "$(wc -l <"$PUB_SEAM_LOG" 2>/dev/null | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer symlink-to-directory report occupant aborts publication -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-outer-sym.log" >&2; }

	# Direct __export-inner call site, directory occupant: refuse before any
	# lock file, scratch copy or package appears.
	PUB_INNER="$CONC/pub-inner-dir"
	rm -rf "$PUB_INNER" "$CONC/pubicwd" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$PUB_INNER/reports/export-linux-x86-64-innerdir1.txt" "$CONC/pubicwd"
	( export TMPDIR="$CONC/tmp-pub-id" ROADSTORM_CI_ATTEMPT_ID=innerdir1
		ci_rel_at_home "$CONC/pubicwd" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$PUB_INNER" __export-inner "Linux x86-64" release "$CONC/pubicwd/pkg" ) >"$CONC/pub-inner-dir.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] &&
		[ -d "$PUB_INNER/reports/export-linux-x86-64-innerdir1.txt" ] &&
		[ -z "$(ls -A "$PUB_INNER/reports/export-linux-x86-64-innerdir1.txt" 2>/dev/null)" ] &&
		[ -s "$PUB_INNER/reports/__export-inner-innerdir1.txt" ] &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$PUB_INNER/reports/__export-inner-innerdir1.txt" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/pubicwd/pkg" ] &&
		[ ! -e "$CONC/pubicwd/pkg.ci-lock" ] && [ ! -d "$PUB_INNER/attempts" ] &&
		[ "$(wc -l <"$PUB_SEAM_LOG" 2>/dev/null | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct inner directory report occupant aborts before locks, copies or engine -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-inner-dir.log" >&2; }

	# Direct __export-inner call site, symlink-to-directory occupant.
	PUB_INNER="$CONC/pub-inner-sym"
	rm -rf "$PUB_INNER" "$CONC/pubisycwd" "$CONC/pub-isy-target" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$PUB_INNER/reports" "$CONC/pubisycwd" "$CONC/pub-isy-target"
	ln -s "$CONC/pub-isy-target" "$PUB_INNER/reports/export-linux-x86-64-innersym1.txt"
	( export TMPDIR="$CONC/tmp-pub-isy" ROADSTORM_CI_ATTEMPT_ID=innersym1
		ci_rel_at_home "$CONC/pubisycwd" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$PUB_INNER" __export-inner "Linux x86-64" release "$CONC/pubisycwd/pkg" ) >"$CONC/pub-inner-sym.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] &&
		[ -L "$PUB_INNER/reports/export-linux-x86-64-innersym1.txt" ] &&
		[ -z "$(ls -A "$CONC/pub-isy-target" 2>/dev/null)" ] &&
		[ -s "$PUB_INNER/reports/__export-inner-innersym1.txt" ] &&
		grep -q '^export result=fail .*reason=report-publication-failed' "$PUB_INNER/reports/__export-inner-innersym1.txt" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/pubisycwd/pkg" ] &&
		[ ! -d "$PUB_INNER/attempts" ] &&
		[ "$(wc -l <"$PUB_SEAM_LOG" 2>/dev/null | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct inner symlink-to-directory report occupant aborts publication -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-inner-sym.log" >&2; }

	# Positive control at the real outer call site: a successful publication
	# leaves one inode behind both report names, so the worker's PASS verdict is
	# visible through the generic name too.
	PUB_POS="$CONC/pub-positive"
	rm -rf "$PUB_POS" "$CONC/pubposcwd" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/pubposcwd"
	( export ROADSTORM_CI_ATTEMPT_ID=pubpos1
		ci_at_home "$REALHOME" "$SPROJ" --godot "$_e2e_bin" --out "$PUB_POS" \
			export --export "Linux x86-64" --out "$CONC/pubposcwd/pkg" ) >"$CONC/pub-positive.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -eq 0 ] &&
		[ -s "$PUB_POS/reports/export-pubpos1.txt" ] &&
		[ -s "$PUB_POS/reports/export-linux-x86-64-pubpos1.txt" ] &&
		[ "$(_inode "$PUB_POS/reports/export-pubpos1.txt")" = "$(_inode "$PUB_POS/reports/export-linux-x86-64-pubpos1.txt")" ] &&
		grep -q '^export result=pass' "$PUB_POS/reports/export-linux-x86-64-pubpos1.txt" &&
		grep -q '^export result=pass' "$PUB_POS/reports/export-pubpos1.txt" &&
		[ -s "$CONC/pubposcwd/pkg" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a successful outer publication shares one inode across both report names -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-positive.log" >&2; }

	# The reserved .ci-lock namespace must be refused before ANY Godot
	# invocation, including the --version probe. The seam proves the count is
	# zero for both call shapes, lower- and uppercase.
	NS_SEAM_OUT="$CONC/ns-seam-outer"
	rm -rf "$NS_SEAM_OUT" "$CONC/nscwd-sl" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nscwd-sl"
	( export TMPDIR="$CONC/tmp-ns-sl"
		ci_rel_at_home "$CONC/nscwd-sl" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" export --export "Linux x86-64" --out "$CONC/nscwd-sl/namespace.exe.ci-lock" ) >"$CONC/ns-seam-outer.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-outer.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nscwd-sl/namespace.exe.ci-lock" ] &&
		[ ! -e "$CONC/nscwd-sl/namespace.exe.ci-lock.ci-lock" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a lowercase outer .ci-lock destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-outer.log" >&2; }

	NS_SEAM_OUT="$CONC/ns-seam-outer-upper"
	rm -rf "$NS_SEAM_OUT" "$CONC/nscwd-su" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nscwd-su"
	( export TMPDIR="$CONC/tmp-ns-su"
		ci_rel_at_home "$CONC/nscwd-su" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" export --export "Linux x86-64" --out "$CONC/nscwd-su/namespace.EXE.CI-LOCK" ) >"$CONC/ns-seam-outer-upper.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-outer-upper.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nscwd-su/namespace.EXE.CI-LOCK" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an uppercase outer .CI-LOCK destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-outer-upper.log" >&2; }

	NS_SEAM_OUT="$CONC/ns-seam-inner"
	rm -rf "$NS_SEAM_OUT" "$CONC/nsicwd-sl" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nsicwd-sl"
	( export TMPDIR="$CONC/tmp-ns-il"
		ci_rel_at_home "$CONC/nsicwd-sl" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" __export-inner "Linux x86-64" release "$CONC/nsicwd-sl/namespace.exe.ci-lock" ) >"$CONC/ns-seam-inner.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-inner.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nsicwd-sl/namespace.exe.ci-lock" ] &&
		[ ! -e "$CONC/nsicwd-sl/namespace.exe.ci-lock.ci-lock" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a lowercase inner .ci-lock destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-inner.log" >&2; }

	NS_SEAM_OUT="$CONC/ns-seam-inner-upper"
	rm -rf "$NS_SEAM_OUT" "$CONC/nsicwd-su" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nsicwd-su"
	( export TMPDIR="$CONC/tmp-ns-iu"
		ci_rel_at_home "$CONC/nsicwd-su" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" __export-inner "Linux x86-64" release "$CONC/nsicwd-su/namespace-direct.EXE.CI-LOCK" ) >"$CONC/ns-seam-inner-upper.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-inner-upper.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nsicwd-su/namespace-direct.EXE.CI-LOCK" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an uppercase inner .CI-LOCK destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-inner-upper.log" >&2; }

	# The outer --mode forms are valid cmd_export grammar (subcommand first,
	# then --mode/--mode=, then preset/--out). Both must be caught by the early
	# guard, with zero Godot invocations including --version.
	NS_SEAM_OUT="$CONC/ns-seam-outer-mode"
	rm -rf "$NS_SEAM_OUT" "$CONC/nscwd-mode" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nscwd-mode"
	( export TMPDIR="$CONC/tmp-ns-mode"
		ci_rel_at_home "$CONC/nscwd-mode" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" export --export --mode debug "Linux x86-64" --out "$CONC/nscwd-mode/namespace.exe.CI-LOCK" ) >"$CONC/ns-seam-outer-mode.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-outer-mode.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nscwd-mode/namespace.exe.CI-LOCK" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer --mode debug .CI-LOCK destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-outer-mode.log" >&2; }

	NS_SEAM_OUT="$CONC/ns-seam-outer-mode-eq"
	rm -rf "$NS_SEAM_OUT" "$CONC/nscwd-modeeq" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nscwd-modeeq"
	( export TMPDIR="$CONC/tmp-ns-modeeq"
		ci_rel_at_home "$CONC/nscwd-modeeq" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" export --export --mode=debug --preset "Linux x86-64" --out "$CONC/nscwd-modeeq/namespace.EXE.CI-LOCK" ) >"$CONC/ns-seam-outer-mode-eq.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/ns-seam-outer-mode-eq.log" &&
		grep -rq 'reason=lock-namespace' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$CONC/nscwd-modeeq/namespace.EXE.CI-LOCK" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer --mode=debug .CI-LOCK destination invokes no Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-outer-mode-eq.log" >&2; }

	# A literal newline in the output path must be rejected before engine
	# discovery on either entry point: serializing it through line-delimited
	# fields would truncate the suffix and bypass the guard.
	_pub_nl_outer="$CONC/pubcwd-nl/line
end.CI-LOCK"
	NS_SEAM_OUT="$CONC/ns-seam-outer-newline"
	rm -rf "$NS_SEAM_OUT" "$CONC/nscwd-nl" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nscwd-nl"
	( export TMPDIR="$CONC/tmp-ns-nl"
		ci_rel_at_home "$CONC/nscwd-nl" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" export --export "Linux x86-64" --out "$_pub_nl_outer" ) >"$CONC/ns-seam-outer-newline.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'literal newline' "$CONC/ns-seam-outer-newline.log" &&
		grep -rq 'reason=invalid-output-path' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$_pub_nl_outer" ] &&
		[ ! -e "$_pub_nl_outer.ci-lock" ] && [ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer newline output path is refused before any Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-outer-newline.log" >&2; }

	_pub_nl_inner="$CONC/pubcwd-nli/inner
end.CI-LOCK"
	NS_SEAM_OUT="$CONC/ns-seam-inner-newline"
	rm -rf "$NS_SEAM_OUT" "$CONC/nsicwd-nl" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$CONC/nsicwd-nl"
	( export TMPDIR="$CONC/tmp-ns-inl"
		ci_rel_at_home "$CONC/nsicwd-nl" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$NS_SEAM_OUT" __export-inner "Linux x86-64" release "$_pub_nl_inner" ) >"$CONC/ns-seam-inner-newline.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'literal newline' "$CONC/ns-seam-inner-newline.log" &&
		grep -rq 'reason=invalid-output-path' "$NS_SEAM_OUT/reports" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -e "$_pub_nl_inner" ] &&
		[ ! -d "$NS_SEAM_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct inner newline output path is refused before any Godot process -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/ns-seam-inner-newline.log" >&2; }

	# The early .ci-lock/invalid-output guards run before CI_REPORT_REQUIRE_BOUND
	# would normally be set by the export paths. An inherited but unbound
	# ROADSTORM_CI_REPORT must never receive a FAIL append from them, and a
	# missing inherited path must never be created by that append.
	UG_OUT="$CONC/unguard-foreign"
	rm -rf "$UG_OUT" "$CONC/ugcwd-f" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$UG_OUT/reports" "$CONC/ugcwd-f"
	printf 'foreign evidence\n' >"$UG_OUT/reports/inherited-ug1.txt"
	( export TMPDIR="$CONC/tmp-ug-f" ROADSTORM_CI_REPORT="$UG_OUT/reports/inherited-ug1.txt" \
		ROADSTORM_CI_ATTEMPT_ID=ug1
		ci_rel_at_home "$CONC/ugcwd-f" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$UG_OUT" export --export "Linux x86-64" --out "$CONC/ugcwd-f/ns.ci-lock" ) >"$CONC/unguard-foreign.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/unguard-foreign.log" &&
		[ "$(cat "$UG_OUT/reports/inherited-ug1.txt")" = "foreign evidence" ] &&
		! grep -rq 'reason=lock-namespace' "$UG_OUT/reports/inherited-ug1.txt" 2>/dev/null &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -d "$UG_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an early .ci-lock refusal never appends to an unbound inherited report -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/unguard-foreign.log" >&2; }

	UG_MISS="$CONC/unguard-missing"
	rm -rf "$UG_MISS" "$CONC/ugcwd-m" "$PUB_SEAM_LOG" "$PUB_WRITER"
	mkdir -p "$UG_MISS/reports" "$CONC/ugcwd-m"
	( export TMPDIR="$CONC/tmp-ug-m" ROADSTORM_CI_REPORT="$UG_MISS/reports/missing-ug2.txt" \
		ROADSTORM_CI_ATTEMPT_ID=ug2
		ci_rel_at_home "$CONC/ugcwd-m" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$UG_MISS" export --export "Linux x86-64" --out "$CONC/ugcwd-m/ns.CI-LOCK" ) >"$CONC/unguard-missing.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'reserved .ci-lock' "$CONC/unguard-missing.log" &&
		[ ! -e "$UG_MISS/reports/missing-ug2.txt" ] &&
		[ ! -s "$PUB_SEAM_LOG" ] && [ ! -d "$UG_MISS/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a missing inherited report path is not created by an early refusal -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/unguard-missing.log" >&2; }

	# A report source that disappears or stops being a regular file after the
	# attempt has started must fail closed at both publication sites: no export
	# writer, no PASS, nonzero exit. The fake --version seam invalidates the
	# environment-provided source before dispatch.
	PUB_INV_SEAM="$CONC/godot-pub-invalidate"
	cat >"$PUB_INV_SEAM" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$CONC/pub-invocations.log"
case " \$* " in
	*" --version "*)
		if [ -n "\$FAKE_INVALIDATE_MODE" ] && [ -n "\$ROADSTORM_CI_REPORT" ]; then
			rm -rf "\$ROADSTORM_CI_REPORT" 2>/dev/null
			[ "\$FAKE_INVALIDATE_MODE" = "dir" ] && mkdir -p "\$ROADSTORM_CI_REPORT" 2>/dev/null
		fi
		printf '4.7.2.stable.official.ed1daf0bf\n'
		exit 0
		;;
esac
case " \$* " in
	*" --export-"*) touch "$CONC/pub-inv-writer-called"; exit 0 ;;
esac
exit 0
EOF
	chmod +x "$PUB_INV_SEAM"

	INV_OUT="$CONC/pub-inv-outer"
	rm -rf "$INV_OUT" "$CONC/invcwd-o" "$CONC/pub-invocations.log" "$CONC/pub-inv-writer-called"
	mkdir -p "$INV_OUT/reports" "$CONC/invcwd-o"
	printf 'reserved body\n' >"$INV_OUT/reports/pre-inv1.txt"
	( export TMPDIR="$CONC/tmp-inv-o" ROADSTORM_CI_REPORT="$INV_OUT/reports/pre-inv1.txt" \
		ROADSTORM_CI_ATTEMPT_ID=inv1 FAKE_INVALIDATE_MODE=rm
		ci_rel_at_home "$CONC/invcwd-o" "$CONC/home-ia" "$SPROJ" --godot "$PUB_INV_SEAM" \
			--out "$INV_OUT" export --export "Linux x86-64" --out "$CONC/invcwd-o/pkg" ) >"$CONC/pub-inv-outer.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'not a regular file' "$CONC/pub-inv-outer.log" &&
		[ ! -e "$CONC/pub-inv-writer-called" ] && [ ! -e "$CONC/invcwd-o/pkg" ] &&
		[ ! -e "$CONC/invcwd-o/pkg.ci-lock" ] && [ ! -d "$INV_OUT/attempts" ] &&
		! grep -q 'PASS' "$CONC/pub-inv-outer.log" &&
		[ ! -e "$INV_OUT/reports/pre-inv1.txt" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an outer missing report source aborts before writer and PASS -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-inv-outer.log" >&2; }

	INV_INNER="$CONC/pub-inv-inner"
	rm -rf "$INV_INNER" "$CONC/invcwd-i" "$CONC/pub-invocations.log" "$CONC/pub-inv-writer-called"
	mkdir -p "$INV_INNER/reports" "$CONC/invcwd-i"
	printf 'reserved body\n' >"$INV_INNER/reports/pre-inv2.txt"
	( export TMPDIR="$CONC/tmp-inv-i" ROADSTORM_CI_REPORT="$INV_INNER/reports/pre-inv2.txt" \
		ROADSTORM_CI_ATTEMPT_ID=inv2 FAKE_INVALIDATE_MODE=dir
		ci_rel_at_home "$CONC/invcwd-i" "$CONC/home-ia" "$SPROJ" --godot "$PUB_INV_SEAM" \
			--out "$INV_INNER" __export-inner "Linux x86-64" release "$CONC/invcwd-i/pkginner" ) >"$CONC/pub-inv-inner.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'not a regular file' "$CONC/pub-inv-inner.log" &&
		[ ! -e "$CONC/pub-inv-writer-called" ] && [ ! -e "$CONC/invcwd-i/pkginner" ] &&
		[ ! -e "$CONC/invcwd-i/pkginner.ci-lock" ] && [ ! -d "$INV_INNER/attempts" ] &&
		! grep -q 'PASS' "$CONC/pub-inv-inner.log" &&
		[ -d "$INV_INNER/reports/pre-inv2.txt" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct inner non-regular report source aborts before writer and PASS -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-inv-inner.log" >&2; }

	# An empty attempt id must also fail closed instead of skipping publication.
	INV_OUT="$CONC/pub-noattempt"
	rm -rf "$INV_OUT" "$CONC/noattcwd" "$CONC/pub-invocations.log" "$CONC/pub-inv-writer-called"
	mkdir -p "$INV_OUT/reports" "$CONC/noattcwd"
	printf 'reserved body\n' >"$INV_OUT/reports/pre-noatt.txt"
	( export TMPDIR="$CONC/tmp-noatt" ROADSTORM_CI_REPORT="$INV_OUT/reports/pre-noatt.txt"
		ci_rel_at_home "$CONC/noattcwd" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$INV_OUT" export --export "Linux x86-64" --out "$CONC/noattcwd/pkg" ) >"$CONC/pub-noattempt.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'no attempt id is reserved' "$CONC/pub-noattempt.log" &&
		[ "$(cat "$INV_OUT/reports/pre-noatt.txt")" = "reserved body" ] &&
		[ ! -e "$CONC/pub-inv-writer-called" ] && [ ! -e "$CONC/noattcwd/pkg" ] &&
		[ ! -e "$CONC/noattcwd/pkg.ci-lock" ] && [ ! -d "$INV_OUT/attempts" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an empty attempt id aborts publication before writer -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-noattempt.log" >&2; }

	# A regular but headerless inherited ROADSTORM_CI_REPORT must not pass the
	# publication handoff at either call site. The descriptor is bound so the
	# failure comes from the exact-first-line header check through fd 7, not
	# from the missing-identity gate.
	HDR_OUT="$CONC/pub-hdrless-outer"
	rm -rf "$HDR_OUT" "$CONC/hdrcwd-o" "$PUB_WRITER"
	mkdir -p "$HDR_OUT/reports" "$CONC/hdrcwd-o"
	printf 'foreign bytes with no attempt header\n' >"$HDR_OUT/reports/hdrless-o.txt"
	HDR_O_ID="$(ci_report_identity "$HDR_OUT/reports/hdrless-o.txt")"
	( export TMPDIR="$CONC/tmp-hdr-o" ROADSTORM_CI_REPORT="$HDR_OUT/reports/hdrless-o.txt" \
		ROADSTORM_CI_ATTEMPT_ID=hdr1 ROADSTORM_CI_REPORT_IDENTITY="$HDR_O_ID" ROADSTORM_CI_REPORT_FD=7
		exec 7<"$HDR_OUT/reports/hdrless-o.txt"
		ci_rel_at_home "$CONC/hdrcwd-o" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$HDR_OUT" export --export "Linux x86-64" --out "$CONC/hdrcwd-o/pkg" ) >"$CONC/pub-hdrless-outer.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'does not carry this attempt' "$CONC/pub-hdrless-outer.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/hdrcwd-o/pkg" ] &&
		[ ! -e "$CONC/hdrcwd-o/pkg.ci-lock" ] && [ ! -d "$HDR_OUT/attempts" ] &&
		[ "$(cat "$HDR_OUT/reports/hdrless-o.txt")" = "foreign bytes with no attempt header" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a headerless inherited outer report is refused before writer -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-hdrless-outer.log" >&2; }

	HDR_INNER="$CONC/pub-hdrless-inner"
	rm -rf "$HDR_INNER" "$CONC/hdrcwd-i" "$PUB_WRITER"
	mkdir -p "$HDR_INNER/reports" "$CONC/hdrcwd-i"
	printf 'foreign bytes with no attempt header\n' >"$HDR_INNER/reports/hdrless-i.txt"
	HDR_I_ID="$(ci_report_identity "$HDR_INNER/reports/hdrless-i.txt")"
	( export TMPDIR="$CONC/tmp-hdr-i" ROADSTORM_CI_REPORT="$HDR_INNER/reports/hdrless-i.txt" \
		ROADSTORM_CI_ATTEMPT_ID=hdr2 ROADSTORM_CI_REPORT_IDENTITY="$HDR_I_ID" ROADSTORM_CI_REPORT_FD=7
		exec 7<"$HDR_INNER/reports/hdrless-i.txt"
		ci_rel_at_home "$CONC/hdrcwd-i" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$HDR_INNER" __export-inner "Linux x86-64" release "$CONC/hdrcwd-i/pkg" ) >"$CONC/pub-hdrless-inner.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'does not carry this attempt' "$CONC/pub-hdrless-inner.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/hdrcwd-i/pkg" ] &&
		[ ! -e "$CONC/hdrcwd-i/pkg.ci-lock" ] && [ ! -d "$HDR_INNER/attempts" ] &&
		[ "$(cat "$HDR_INNER/reports/hdrless-i.txt")" = "foreign bytes with no attempt header" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a headerless inherited direct inner report is refused -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-hdrless-inner.log" >&2; }

	# A regular inherited ROADSTORM_CI_REPORT with a plausible attempt id but no
	# live descriptor must be refused BEFORE any report-path read (a swap to a
	# FIFO at that moment would otherwise block the awk header check).
	UNB_OUT="$CONC/pub-unbound-outer"
	rm -rf "$UNB_OUT" "$CONC/unbcwd-o" "$PUB_WRITER"
	mkdir -p "$UNB_OUT/reports" "$CONC/unbcwd-o"
	printf 'attempt-id: unb1\ncommand: export-linux-x86-64\n' >"$UNB_OUT/reports/pre-unb1.txt"
	UNB_O_ID="$(ci_report_identity "$UNB_OUT/reports/pre-unb1.txt")"
	( export TMPDIR="$CONC/tmp-unb-o" ROADSTORM_CI_REPORT="$UNB_OUT/reports/pre-unb1.txt" \
		ROADSTORM_CI_ATTEMPT_ID=unb1 ROADSTORM_CI_REPORT_IDENTITY="$UNB_O_ID"
		ci_rel_at_home "$CONC/unbcwd-o" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$UNB_OUT" export --export "Linux x86-64" --out "$CONC/unbcwd-o/pkg" ) >"$CONC/pub-unbound-outer.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'no authentic attempt-report identity' "$CONC/pub-unbound-outer.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/unbcwd-o/pkg" ] &&
		[ ! -e "$CONC/unbcwd-o/pkg.ci-lock" ] && [ ! -d "$UNB_OUT/attempts" ] &&
		[ "$(cat "$UNB_OUT/reports/pre-unb1.txt")" = "$(printf 'attempt-id: unb1\ncommand: export-linux-x86-64')" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: an unbound inherited regular report is refused before any path read -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-unbound-outer.log" >&2; }

	UNB_INNER="$CONC/pub-unbound-inner"
	rm -rf "$UNB_INNER" "$CONC/unbcwd-i" "$PUB_WRITER"
	mkdir -p "$UNB_INNER/reports" "$CONC/unbcwd-i"
	printf 'attempt-id: unb2\ncommand: export-linux-x86-64\n' >"$UNB_INNER/reports/pre-unb2.txt"
	UNB_I_ID="$(ci_report_identity "$UNB_INNER/reports/pre-unb2.txt")"
	( export TMPDIR="$CONC/tmp-unb-i" ROADSTORM_CI_REPORT="$UNB_INNER/reports/pre-unb2.txt" \
		ROADSTORM_CI_ATTEMPT_ID=unb2 ROADSTORM_CI_REPORT_IDENTITY="$UNB_I_ID"
		ci_rel_at_home "$CONC/unbcwd-i" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$UNB_INNER" __export-inner "Linux x86-64" release "$CONC/unbcwd-i/pkg" ) >"$CONC/pub-unbound-inner.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && grep -q 'no authentic attempt-report identity' "$CONC/pub-unbound-inner.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/unbcwd-i/pkg" ] &&
		[ ! -e "$CONC/unbcwd-i/pkg.ci-lock" ] && [ ! -d "$UNB_INNER/attempts" ] &&
		[ "$(cat "$UNB_INNER/reports/pre-unb2.txt")" = "$(printf 'attempt-id: unb2\ncommand: export-linux-x86-64')" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a direct inner unbound inherited report is refused before any path read -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc" >&2; sed 's/^/  | /' "$CONC/pub-unbound-inner.log" >&2; }

	# Post-publication disappearance: after a successful writer/inventory run,
	# remove the reserved report and require the final verdict to fail closed
	# instead of being recreated by >> and printed as a success.
	POST_DEL="$CONC/godot-post-delete"
	cat >"$POST_DEL" <<EOF
#!/bin/sh
printf '%s\n' "\$*" >> "$CONC/post-del-calls.log"
case " \$* " in
	*" --export-"*)
		"$_e2e_bin" "\$@"
		_pd_rc=\$?
		[ -n "\$FAKE_DELETE_AFTER_EXPORT" ] && rm -f "\$FAKE_DELETE_AFTER_EXPORT" 2>/dev/null
		exit "\$_pd_rc"
		;;
esac
exec "$_e2e_bin" "\$@"
EOF
	chmod +x "$POST_DEL"
	PD_OUT="$CONC/pub-post-disappear"
	PD_REPORT="$PD_OUT/reports/export-linux-x86-64-pd1.txt"
	rm -rf "$PD_OUT" "$CONC/pdcwd" "$CONC/post-del-calls.log"
	mkdir -p "$PD_OUT/reports" "$CONC/pdcwd"
	printf 'attempt-id: pd1\ncommand: export-linux-x86-64\n' >"$PD_REPORT"
	PD_ID="$(ci_report_identity "$PD_REPORT")"
	( export HOME="$REALHOME"; unset GODOT_TEMPLATES_DIR
		exec 7<"$PD_REPORT"
		export ROADSTORM_CI_REPORT="$PD_REPORT" ROADSTORM_CI_ATTEMPT_ID=pd1 \
			ROADSTORM_CI_REPORT_IDENTITY="$PD_ID" ROADSTORM_CI_REPORT_FD=7 \
			FAKE_DELETE_AFTER_EXPORT="$PD_REPORT"
		sh "$CI_SH" --project "$SPROJ" --godot "$POST_DEL" --out "$PD_OUT" \
			__export-inner "Linux x86-64" release "$CONC/pdcwd/pkg" ) >"$CONC/pub-post-disappear.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -ne 0 ] && [ ! -e "$PD_REPORT" ] && [ -s "$CONC/pdcwd/pkg" ] &&
		grep -q 'not a regular file' "$CONC/pub-post-disappear.log" &&
		! grep -q '\[ci:ok\] export:' "$CONC/pub-post-disappear.log" &&
		! grep -q 'export result=pass' "$CONC/pub-post-disappear.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a report deleted after publication is not recreated as a pass -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc report=$([ -e "$PD_REPORT" ] && echo present || echo absent)" >&2; sed 's/^/  | /' "$CONC/pub-post-disappear.log" >&2; }

	# Simulated Linux without usable Python: the ln -T report fallback still
	# lets pin reserve, but the export must refuse before scratch or writer.
	PY_LIN="$CONC/py-broken-linux"
	rm -rf "$PY_LIN" "$CONC/py-lin-pin-out" "$PUB_WRITER"
	mkdir -p "$PY_LIN"
	printf '#!/bin/sh\necho Linux\n' >"$PY_LIN/uname"
	printf '#!/bin/sh\nexit 127\n' >"$PY_LIN/python3"
	_real_python2="$(command -v python3)"
	if [ -n "$_real_python2" ]; then
		cat >"$PY_LIN/ln" <<EOF
#!/bin/sh
[ "\$1" = "-T" ] && shift
[ "\$1" = "--" ] && shift
"$_real_python2" -I -c 'import os, sys
try:
    os.link(sys.argv[1], sys.argv[2])
except OSError as exc:
    sys.exit(exc.errno or 1)' "\$1" "\$2"
EOF
		chmod +x "$PY_LIN/uname" "$PY_LIN/python3" "$PY_LIN/ln"
		( export PATH="$PY_LIN:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$CONC/py-lin-pin-out" pin ) >"$CONC/py-lin-pin.log" 2>&1
		_py_pin_rc=$?
		rm -rf "$CONC/py-lin-inner-out"; mkdir -p "$CONC/py-lin-inner-out/reports" "$CONC/pycwd"
		( export PATH="$PY_LIN:$PATH" TMPDIR="$CONC/tmp-py-lin"
			ci_rel_at_home "$CONC/pycwd" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
				--out "$CONC/py-lin-inner-out" __export-inner "Linux x86-64" release "$CONC/pycwd/pkg" ) >"$CONC/py-lin-inner.log" 2>&1
		_py_in_rc=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_py_pin_rc" -eq 0 ] && [ "$_py_in_rc" -ne 0 ] &&
			grep -q 'no authentic attempt-report identity' "$CONC/py-lin-inner.log" &&
			! grep -rq 'reason=inventory-python-unavailable' "$CONC/py-lin-inner-out/reports" 2>/dev/null &&
			[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/pycwd/pkg" ] &&
			[ ! -e "$CONC/pycwd/pkg.ci-lock" ] && [ ! -d "$CONC/py-lin-inner-out/attempts" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: broken Python blocks the writer while pin still reserves via ln -T -> $_ok"
		[ "$_ok" = "yes" ] || { echo "  pin=$_py_pin_rc inner=$_py_in_rc writer=$([ -e "$PUB_WRITER" ] && echo y || echo n) pkg=$([ -e "$CONC/pycwd/pkg" ] && echo y || echo n) lock=$([ -e "$CONC/pycwd/pkg.ci-lock" ] && echo y || echo n) attempts=$([ -d "$CONC/py-lin-inner-out/attempts" ] && echo y || echo n)" >&2; sed 's/^/  | /' "$CONC/py-lin-inner.log" >&2; }
	else
		log "note: no real python3 available to emulate ln -T; the broken-Python Linux case was skipped"
	fi

	# The inventory preflight and the actual checker must run the interpreter
	# identically (-I), so a corrupt PYTHONHOME cannot let a preflight pass while
	# the checker fails after the writer. This fake python fails any invocation
	# without -I when PYTHONHOME is set, mirroring plain startup honouring it.
	PYHOME="$CONC/pyhome-isolation"
	_real_pyhome="$(command -v python3)"
	if [ -n "$_real_pyhome" ]; then
		rm -rf "$PYHOME" "$CONC/pyhome-out" "$CONC/phcwd"
		mkdir -p "$PYHOME" "$CONC/phcwd"
		cat >"$PYHOME/python3" <<EOF
#!/bin/sh
_ph_i=no
for _ph_a in "\$@"; do [ "\$_ph_a" = "-I" ] && _ph_i=yes; done
if [ "\$_ph_i" != yes ] && [ -n "\$PYTHONHOME" ]; then exit 1; fi
exec "$_real_pyhome" "\$@"
EOF
		chmod +x "$PYHOME/python3"
		( export PATH="$PYHOME:$PATH" PYTHONHOME="$CONC/no-such-pythonhome" HOME="$REALHOME"
			unset GODOT_TEMPLATES_DIR
			sh "$CI_SH" --project "$SPROJ" --godot "$_e2e_bin" --out "$CONC/pyhome-out" \
				__export-inner "Linux x86-64" release "$CONC/phcwd/pkg" ) >"$CONC/pyhome-isolation.log" 2>&1
		_pyhome_rc=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_pyhome_rc" -eq 0 ] && [ -s "$CONC/phcwd/pkg" ] &&
			grep -rq '^export result=pass' "$CONC/pyhome-out/reports" 2>/dev/null; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: corrupted PYTHONHOME still exports because preflight and checker share -I -> $_ok"
		[ "$_ok" = "yes" ] || { echo "  rc=$_pyhome_rc pkg=$([ -s "$CONC/phcwd/pkg" ] && echo y || echo n)" >&2; sed 's/^/  | /' "$CONC/pyhome-isolation.log" >&2; }
	else
		log "note: no real python3 to build the PYTHONHOME isolation seam; skipped"
	fi

	# A writer that exits nonzero after deleting the reserved report must not
	# recreate a headerless FAIL report through >>.
	DELW="$CONC/godot-delete-on-fail"
	cat >"$DELW" <<EOF
#!/bin/sh
case " \$* " in
	*" --version "*) printf '4.7.2.stable.official.ed1daf0bf\n'; exit 0 ;;
	*" --import "*) exec "$_e2e_bin" "\$@" ;;
	*" --export-"*) rm -f "\$FAKE_DELETE_REPORT" 2>/dev/null; exit 99 ;;
esac
exit 0
EOF
	chmod +x "$DELW"
	DW_OUT="$CONC/writer-deletes-report"
	DW_REPORT="$DW_OUT/reports/export-linux-x86-64-dw1.txt"
	rm -rf "$DW_OUT" "$CONC/dwcwd"
	mkdir -p "$DW_OUT/reports" "$CONC/dwcwd"
	printf 'attempt-id: dw1\ncommand: export-linux-x86-64\n' >"$DW_REPORT"
	DW_ID="$(ci_report_identity "$DW_REPORT")"
	( exec 7<"$DW_REPORT"
		export ROADSTORM_CI_REPORT="$DW_REPORT" ROADSTORM_CI_ATTEMPT_ID=dw1 \
			ROADSTORM_CI_REPORT_IDENTITY="$DW_ID" ROADSTORM_CI_REPORT_FD=7 FAKE_DELETE_REPORT="$DW_REPORT"
		sh "$CI_SH" --project "$SPROJ" --godot "$DELW" --out "$DW_OUT" \
			__export-inner "Linux x86-64" release "$CONC/dwcwd/pkg" ) >"$CONC/writer-deletes-report.log" 2>&1
	_dw_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_dw_rc" -ne 0 ] && [ ! -e "$DW_REPORT" ] && [ ! -e "$CONC/dwcwd/pkg" ] &&
		! grep -q '\[ci:ok\] export:' "$CONC/writer-deletes-report.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a failing writer that deletes the report leaves no recreated verdict -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_dw_rc report=$([ -e "$DW_REPORT" ] && echo present || echo absent)" >&2; sed 's/^/  | /' "$CONC/writer-deletes-report.log" >&2; }

	# Same protection against replacement: a writer substitutes a new regular
	# file carrying the right header line; the bound inode must reject it.
	REPL="$CONC/godot-replace-on-fail"
	cat >"$REPL" <<EOF
#!/bin/sh
case " \$* " in
	*" --version "*) printf '4.7.2.stable.official.ed1daf0bf\n'; exit 0 ;;
	*" --import "*) exec "$_e2e_bin" "\$@" ;;
	*" --export-"*)
		rm -f "\$FAKE_REPLACE_REPORT" 2>/dev/null
		printf 'attempt-id: rp1\ncommand: foreign\n' >"\$FAKE_REPLACE_REPORT" 2>/dev/null
		exit 99 ;;
esac
exit 0
EOF
	chmod +x "$REPL"
	RP_OUT="$CONC/writer-replaces-report"
	RP_REPORT="$RP_OUT/reports/export-linux-x86-64-rp1.txt"
	rm -rf "$RP_OUT" "$CONC/rpcwd"
	mkdir -p "$RP_OUT/reports" "$CONC/rpcwd"
	printf 'attempt-id: rp1\ncommand: export-linux-x86-64\n' >"$RP_REPORT"
	RP_ID="$(ci_report_identity "$RP_REPORT")"
	( exec 7<"$RP_REPORT"
		export ROADSTORM_CI_REPORT="$RP_REPORT" ROADSTORM_CI_ATTEMPT_ID=rp1 \
			ROADSTORM_CI_REPORT_IDENTITY="$RP_ID" ROADSTORM_CI_REPORT_FD=7 FAKE_REPLACE_REPORT="$RP_REPORT"
		sh "$CI_SH" --project "$SPROJ" --godot "$REPL" --out "$RP_OUT" \
			__export-inner "Linux x86-64" release "$CONC/rpcwd/pkg" ) >"$CONC/writer-replaces-report.log" 2>&1
	_rp_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_rp_rc" -ne 0 ] && [ ! -e "$CONC/rpcwd/pkg" ] &&
		[ "$(cat "$RP_REPORT" 2>/dev/null)" = "$(printf 'attempt-id: rp1\ncommand: foreign')" ] &&
		! grep -q '\[ci:ok\] export:' "$CONC/writer-replaces-report.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a writer-replaced report with the right header is not appended -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_rp_rc report=$(cat "$RP_REPORT" 2>/dev/null | tr '\n' '|')" >&2; sed 's/^/  | /' "$CONC/writer-replaces-report.log" >&2; }

	# A same-header file substituted BEFORE binding must not become the trusted
	# inode: the parent identity was captured from a different file.
	SB_OUT="$CONC/prebind-swap"
	SB_A="$SB_OUT/authoritative.txt"
	SB_B="$SB_OUT/reports/export-linux-x86-64-sb1.txt"
	rm -rf "$SB_OUT" "$CONC/sbcwd" "$PUB_WRITER"
	mkdir -p "$SB_OUT/reports" "$CONC/sbcwd"
	printf 'attempt-id: sb1\ncommand: authoritative\n' >"$SB_A"
	printf 'attempt-id: sb1\ncommand: substituted\n' >"$SB_B"
	SB_A_ID="$(ci_report_identity "$SB_A")"
	( exec 7<"$SB_A"
		export ROADSTORM_CI_REPORT="$SB_B" ROADSTORM_CI_ATTEMPT_ID=sb1 \
			ROADSTORM_CI_REPORT_IDENTITY="$SB_A_ID" ROADSTORM_CI_REPORT_FD=7
		ci_rel_at_home "$CONC/sbcwd" "$CONC/home-ia" "$SPROJ" --godot "$PUB_SEAM" \
			--out "$SB_OUT" __export-inner "Linux x86-64" release "$CONC/sbcwd/pkg" ) >"$CONC/prebind-swap.log" 2>&1
	_sb_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_sb_rc" -ne 0 ] && grep -q 'pinned by the reserved body' "$CONC/prebind-swap.log" &&
		[ ! -e "$PUB_WRITER" ] && [ ! -e "$CONC/sbcwd/pkg" ] &&
		[ ! -e "$CONC/sbcwd/pkg.ci-lock" ] && [ ! -d "$SB_OUT/attempts" ] &&
		[ "$(cat "$SB_B")" = "$(printf 'attempt-id: sb1\ncommand: substituted')" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a pre-bind same-header substitution is rejected before writer -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_sb_rc" >&2; sed 's/^/  | /' "$CONC/prebind-swap.log" >&2; }

	# Passing writer, swapped report: after a real successful export the
	# reserved report is replaced by a same-header file; the final verdict must
	# refuse it and print no export success line.
	SWAPOK="$CONC/godot-swap-on-success"
	cat >"$SWAPOK" <<EOF
#!/bin/sh
case " \$* " in
	*" --version "*) printf '4.7.2.stable.official.ed1daf0bf\n'; exit 0 ;;
	*" --import "*) exec "$_e2e_bin" "\$@" ;;
	*" --export-"*)
		"$_e2e_bin" "\$@"
		_sw_rc=\$?
		if [ "\$_sw_rc" -eq 0 ] && [ -n "\$FAKE_SWAP_REPORT" ]; then
			rm -f "\$FAKE_SWAP_REPORT" 2>/dev/null
			printf 'attempt-id: sw2\ncommand: foreign\n' >"\$FAKE_SWAP_REPORT" 2>/dev/null
		fi
		exit "\$_sw_rc" ;;
esac
exec "$_e2e_bin" "\$@"
EOF
	chmod +x "$SWAPOK"
	SW_OUT="$CONC/passing-swap"
	SW_REPORT="$SW_OUT/reports/export-linux-x86-64-sw2.txt"
	rm -rf "$SW_OUT" "$CONC/swcwd"
	mkdir -p "$SW_OUT/reports" "$CONC/swcwd"
	printf 'attempt-id: sw2\ncommand: export-linux-x86-64\n' >"$SW_REPORT"
	SW_ID="$(ci_report_identity "$SW_REPORT")"
	( export HOME="$REALHOME"; unset GODOT_TEMPLATES_DIR
		exec 7<"$SW_REPORT"
		export ROADSTORM_CI_REPORT="$SW_REPORT" ROADSTORM_CI_ATTEMPT_ID=sw2 \
			ROADSTORM_CI_REPORT_IDENTITY="$SW_ID" ROADSTORM_CI_REPORT_FD=7 FAKE_SWAP_REPORT="$SW_REPORT"
		sh "$CI_SH" --project "$SPROJ" --godot "$SWAPOK" --out "$SW_OUT" \
			__export-inner "Linux x86-64" release "$CONC/swcwd/pkg" ) >"$CONC/passing-swap.log" 2>&1
	_sw_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_sw_rc" -ne 0 ] && [ -s "$CONC/swcwd/pkg" ] &&
		[ "$(cat "$SW_REPORT" 2>/dev/null)" = "$(printf 'attempt-id: sw2\ncommand: foreign')" ] &&
		! grep -q '\[ci:ok\] export:' "$CONC/passing-swap.log" &&
		! grep -q 'export result=pass' "$CONC/passing-swap.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a passing writer that swaps the report prints no success -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_sw_rc report=$(cat "$SW_REPORT" 2>/dev/null | tr '\n' '|')" >&2; sed 's/^/  | /' "$CONC/passing-swap.log" >&2; }

	# A FIFO substituted for the report pathname at the moment the OLD
	# path-based header check would open it must not hang the export gate: the
	# bound header check now reads fd 7, so this seam should never fire. The
	# whole run stays hard-bounded (a regression to a path read times out).
	FIFO_OUT="$CONC/pub-fifo-hang"
	FIFO_REPORT="$FIFO_OUT/reports/inherited-fifo1.txt"
	AWK_FIFO="$CONC/awk-fifo-seam"
	rm -rf "$FIFO_OUT" "$AWK_FIFO" "$CONC/fifocwd" "$CONC/fifo-marker"
	mkdir -p "$FIFO_OUT/reports" "$AWK_FIFO" "$CONC/fifocwd"
	printf 'attempt-id: fifo1\ncommand: export-linux-x86-64\n' >"$FIFO_REPORT"
	FIFO_ID="$(ci_report_identity "$FIFO_REPORT")"
	_real_awk_fifo="$(command -v awk)"
	cat >"$AWK_FIFO/awk" <<EOF
#!/bin/sh
for _af_a in "\$@"; do
	if [ "\$_af_a" = "$FIFO_REPORT" ]; then
		rm -f "$FIFO_REPORT" 2>/dev/null
		mkfifo "$FIFO_REPORT" 2>/dev/null
		: >"$CONC/fifo-marker"
		break
	fi
done
exec "$_real_awk_fifo" "\$@"
EOF
	chmod +x "$AWK_FIFO/awk"
	if command -v mkfifo >/dev/null 2>&1; then
		_fifo_rc=0
		run_bounded_tree 90 env \
			FIFO_CI_SH="$CI_SH" FIFO_SPROJ="$SPROJ" FIFO_GODOT="$DELW" \
			FIFO_CWD="$CONC/fifocwd" FIFO_HOME="$REALHOME" FIFO_TMP="$CONC/tmp-fifo" \
			FIFO_REPORT="$FIFO_REPORT" FIFO_IDENTITY="$FIFO_ID" \
			FIFO_OUT="$FIFO_OUT" FIFO_PKG="$CONC/fifocwd/pkg" \
			FIFO_SHIM="$AWK_FIFO" \
			sh -c '
				cd "$FIFO_CWD" || exit 2
				HOME="$FIFO_HOME"; export HOME
				unset GODOT_TEMPLATES_DIR
				exec 7<"$FIFO_REPORT" || exit 2
				export PATH="$FIFO_SHIM:$PATH" TMPDIR="$FIFO_TMP" \
					ROADSTORM_CI_REPORT="$FIFO_REPORT" ROADSTORM_CI_ATTEMPT_ID=fifo1 \
					ROADSTORM_CI_REPORT_IDENTITY="$FIFO_IDENTITY" ROADSTORM_CI_REPORT_FD=7
				exec sh "$FIFO_CI_SH" --project "$FIFO_SPROJ" --godot "$FIFO_GODOT" \
					--out "$FIFO_OUT" __export-inner "Linux x86-64" release "$FIFO_PKG"
			' >"$CONC/pub-fifo-hang.log" 2>&1
		_fifo_rc=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_fifo_rc" -ne 0 ] && [ ! -e "$CONC/fifo-marker" ] &&
			! grep -q '\[ci:ok\] export:' "$CONC/pub-fifo-hang.log" &&
			! grep -q 'export result=pass' "$CONC/pub-fifo-hang.log" &&
			[ ! -e "$CONC/fifocwd/pkg" ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: a FIFO substituted at the header-read seam does not hang the export gate -> $_ok"
		[ "$_ok" = "yes" ] || { echo "  rc=$_fifo_rc marker=$([ -e "$CONC/fifo-marker" ] && echo y || echo n)" >&2; sed 's/^/  | /' "$CONC/pub-fifo-hang.log" >&2; }
	else
		log "note: mkfifo is unavailable; the FIFO header-read seam case was skipped"
	fi

	# Where the host's real ln supports -T, exercise the genuine GNU/coreutils
	# fallback with Python disabled rather than the Python-backed emulator.
	RL_PROBE="$WORK_DIR/real-ln-probe"
	rm -rf "$RL_PROBE"; mkdir -p "$RL_PROBE"
	: >"$RL_PROBE/src"
	if ln -T -- "$RL_PROBE/src" "$RL_PROBE/dst" >/dev/null 2>&1 && [ -f "$RL_PROBE/dst" ]; then
		RL="$CONC/real-ln-fallback"
		rm -rf "$RL" "$CONC/real-ln-pin-out"
		mkdir -p "$RL"
		printf '#!/bin/sh\necho Linux\n' >"$RL/uname"
		printf '#!/bin/sh\nexit 127\n' >"$RL/python3"
		chmod +x "$RL/uname" "$RL/python3"
		( export PATH="$RL:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$CONC/real-ln-pin-out" pin ) >"$CONC/real-ln-pin.log" 2>&1
		_rl_pin=$?
		printf 'real ln body\n' >"$RL/src.txt"
		(
			export PATH="$RL:$PATH"
			. "$COMMON_SH" >/dev/null 2>&1
			_r=0
			ci_link_create_only "$RL/src.txt" "$RL/new.txt" || _r=$?
			[ "$_r" -eq 0 ] || exit 1
			[ "$(_inode "$RL/src.txt")" = "$(_inode "$RL/new.txt")" ] || exit 1
			printf 'foreign\n' >"$RL/existing.txt"
			ci_link_create_only "$RL/src.txt" "$RL/existing.txt" && exit 1
			[ "$(cat "$RL/existing.txt")" = "foreign" ] || exit 1
			rm -rf "$RL/dir"; mkdir -p "$RL/dir"
			ci_link_create_only "$RL/src.txt" "$RL/dir" && exit 1
			[ -z "$(ls -A "$RL/dir" 2>/dev/null)" ] || exit 1
			exit 0
		)
		_rl_probe=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_rl_pin" -eq 0 ] && [ "$_rl_probe" -eq 0 ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: the real host ln -T fallback links exactly with Python disabled -> $_ok"
		[ "$_ok" = "yes" ] || { echo "  pin=$_rl_pin probe=$_rl_probe" >&2; sed 's/^/  | /' "$CONC/real-ln-pin.log" >&2; }
	else
		log "note: this host's ln lacks -T; the real ln -T fallback case was skipped (the emulator case covers classification)"
	fi

	# Host-independent no-mechanism seam: a broken python3 plus a non-Linux
	# uname forces the none branch on every host. The previous version relied on
	# the host being macOS and silently passed on Ubuntu's working ln -T.
	NO_MECH="$CONC/no-mechanism"
	rm -rf "$NO_MECH" "$CONC/mktemp-count" "$CONC/no-mech-out"
	mkdir -p "$NO_MECH"
	printf '#!/bin/sh\necho Darwin\n' >"$NO_MECH/uname"
	printf '#!/bin/sh\nexit 127\n' >"$NO_MECH/python3"
	_real_mktemp2="$(command -v mktemp)"
	cat >"$NO_MECH/mktemp" <<EOF
#!/bin/sh
# Count only reservation bodies, not unrelated watchdog state files.
case "\$1" in */.ci-report-body.XXXXXX) printf 'x\\n' >> "$CONC/mktemp-count" ;; esac
exec "$_real_mktemp2" "\$@"
EOF
	chmod +x "$NO_MECH/uname" "$NO_MECH/python3" "$NO_MECH/mktemp"
	( export PATH="$NO_MECH:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$CONC/no-mech-out" pin ) >"$CONC/no-mechanism.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -eq 2 ] && grep -q 'atomic report reservation is unavailable' "$CONC/no-mechanism.log" &&
		[ "$(wc -l <"$CONC/mktemp-count" 2>/dev/null | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: no usable hard-link mechanism fails once on any host -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc mktemp=$(wc -l <"$CONC/mktemp-count" 2>/dev/null | tr -d ' ')" >&2; sed 's/^/  | /' "$CONC/no-mechanism.log" >&2; }

	# Simulated Linux semantics for the real GNU/busybox ln -T fallback: an
	# unusable python3, uname Linux, and an ln -T emulator backed by the real
	# interpreter. pin must still reserve a report, and the helper must preserve
	# exact-destination and occupant-refusal behaviour through ln -T.
	LIN_LN="$CONC/linux-ln-fallback"
	_real_python="$(command -v python3)"
	_lin_fallback_ok=no
	if [ -n "$_real_python" ]; then
		rm -rf "$LIN_LN" "$CONC/lin-pin-out"
		mkdir -p "$LIN_LN"
		printf '#!/bin/sh\necho Linux\n' >"$LIN_LN/uname"
		printf '#!/bin/sh\nexit 127\n' >"$LIN_LN/python3"
		cat >"$LIN_LN/ln" <<EOF
#!/bin/sh
[ "\$1" = "-T" ] && shift
[ "\$1" = "--" ] && shift
"$_real_python" -I -c 'import os, sys
try:
    os.link(sys.argv[1], sys.argv[2])
except OSError as exc:
    sys.exit(exc.errno or 1)' "\$1" "\$2"
EOF
		chmod +x "$LIN_LN/uname" "$LIN_LN/python3" "$LIN_LN/ln"
		( export PATH="$LIN_LN:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$CONC/lin-pin-out" pin ) >"$CONC/linux-ln-pin.log" 2>&1
		_lin_pin_rc=$?
		printf 'fallback body\n' >"$LIN_LN/src.txt"
		(
			export PATH="$LIN_LN:$PATH"
			. "$COMMON_SH" >/dev/null 2>&1
			_r=0
			ci_link_create_only "$LIN_LN/src.txt" "$LIN_LN/new.txt" || _r=$?
			[ "$_r" -eq 0 ] || exit 1
			[ "$(_inode "$LIN_LN/src.txt")" = "$(_inode "$LIN_LN/new.txt")" ] || exit 1
			printf 'foreign\n' >"$LIN_LN/existing.txt"
			ci_link_create_only "$LIN_LN/src.txt" "$LIN_LN/existing.txt" && exit 1
			[ "$(cat "$LIN_LN/existing.txt")" = "foreign" ] || exit 1
			rm -rf "$LIN_LN/dir"; mkdir -p "$LIN_LN/dir"
			ci_link_create_only "$LIN_LN/src.txt" "$LIN_LN/dir" && exit 1
			[ -z "$(ls -A "$LIN_LN/dir" 2>/dev/null)" ] || exit 1
			exit 0
		)
		_lin_probe_rc=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_lin_pin_rc" -eq 0 ] && [ -n "$(ls "$CONC/lin-pin-out/reports/"*.txt 2>/dev/null)" ] &&
			[ "$_lin_probe_rc" -eq 0 ]; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: simulated Linux ln -T fallback links exactly and refuses occupants -> $_ok"
		[ "$_ok" = "yes" ] || { echo "  pin=$_lin_pin_rc probe=$_lin_probe_rc" >&2; sed 's/^/  | /' "$CONC/linux-ln-pin.log" >&2; }
	else
		log "note: no real python3 to emulate ln -T; the simulated Linux fallback case was skipped"
	fi

	# A detected ln -T that fails with no occupant must fail fast instead of
	# retrying 101 times and mislabelling the cause as an occupied name.
	LIN_BAD="$CONC/linux-ln-broken"
	rm -rf "$LIN_BAD" "$CONC/mktemp-count" "$CONC/lin-bad-out"
	mkdir -p "$LIN_BAD"
	printf '#!/bin/sh\necho Linux\n' >"$LIN_BAD/uname"
	printf '#!/bin/sh\nexit 127\n' >"$LIN_BAD/python3"
	printf '#!/bin/sh\nexit 1\n' >"$LIN_BAD/ln"
	cat >"$LIN_BAD/mktemp" <<EOF
#!/bin/sh
# Count only reservation bodies, not unrelated watchdog state files.
case "\$1" in */.ci-report-body.XXXXXX) printf 'x\\n' >> "$CONC/mktemp-count" ;; esac
exec "$_real_mktemp2" "\$@"
EOF
	chmod +x "$LIN_BAD/uname" "$LIN_BAD/python3" "$LIN_BAD/ln" "$LIN_BAD/mktemp"
	( export PATH="$LIN_BAD:$PATH"; sh "$CI_SH" --project "$SPROJ" --out "$CONC/lin-bad-out" pin ) >"$CONC/linux-ln-broken.log" 2>&1
	_pub_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pub_rc" -eq 2 ] && grep -q 'atomic report reservation is unavailable' "$CONC/linux-ln-broken.log" &&
		[ "$(wc -l <"$CONC/mktemp-count" 2>/dev/null | tr -d ' ')" = "1" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a detected but broken ln -T fails fast without retry -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_pub_rc mktemp=$(wc -l <"$CONC/mktemp-count" 2>/dev/null | tr -d ' ')" >&2; sed 's/^/  | /' "$CONC/linux-ln-broken.log" >&2; }

	# A pre-existing symlink at the lock path is refused and never followed.
	LOCK_SYM_CWD="$CONC/lock-symlink"
	mkdir -p "$LOCK_SYM_CWD"
	LOCK_SYM_DEST="$LOCK_SYM_CWD/package"
	rm -rf "$LOCK_SYM_DEST" "$LOCK_SYM_DEST.pck" "$LOCK_SYM_DEST.ci-lock" "$CONC/lock-sym-target"
	mkdir -p "$CONC/lock-sym-target"
	printf 'foreign\n' >"$CONC/lock-sym-target/user.txt"
	ln -s "$CONC/lock-sym-target" "$LOCK_SYM_DEST.ci-lock"
	(
		export TMPDIR="$CONC/tmp-lock-sym" CI_EXPORT_LOCK_WAIT=2
		ci_rel_at_home "$LOCK_SYM_CWD" "$CONC/home-ls" "$SPROJ" --godot "$_e2e_bin" \
			--out "$CONC/out-lock-sym" export --export "Linux x86-64" --out "$LOCK_SYM_DEST"
	) >"$CONC/lock-symlink.log" 2>&1
	_lock_sym_rc=$?
	unset CI_EXPORT_LOCK_WAIT
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_lock_sym_rc" -ne 0 ] && grep -q 'refusing to follow existing symlink lock path' "$CONC/lock-symlink.log" &&
		[ -L "$LOCK_SYM_DEST.ci-lock" ] && [ -f "$CONC/lock-sym-target/user.txt" ] && [ ! -e "$LOCK_SYM_DEST" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a symlink lock path is refused and left intact -> $_ok"

	# A pre-existing non-regular lock path (directory) is refused and preserved.
	LOCK_DIR_CWD="$CONC/lock-dir"
	mkdir -p "$LOCK_DIR_CWD/package.ci-lock"
	printf 'keep\n' >"$LOCK_DIR_CWD/package.ci-lock/sentinel"
	(
		export TMPDIR="$CONC/tmp-lock-dir" CI_EXPORT_LOCK_WAIT=2
		ci_rel_at_home "$LOCK_DIR_CWD" "$CONC/home-ls" "$SPROJ" --godot "$_e2e_bin" \
			--out "$CONC/out-lock-dir" export --export "Linux x86-64" --out "$LOCK_DIR_CWD/package"
	) >"$CONC/lock-dir.log" 2>&1
	_lock_dir_rc=$?
	unset CI_EXPORT_LOCK_WAIT
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_lock_dir_rc" -ne 0 ] && grep -q 'refusing to use non-regular lock path' "$CONC/lock-dir.log" &&
		[ -d "$LOCK_DIR_CWD/package.ci-lock" ] && [ "$(cat "$LOCK_DIR_CWD/package.ci-lock/sentinel")" = "keep" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a non-regular lock path is refused and preserved -> $_ok"

	# During-export lock mutation: appending foreign bytes to the live lock file
	# must not be undone, and replacing the lock path with a symlink must leave
	# both symlink and target untouched. Advisory locks follow the moved inode.
	INJECT_GODOT="$CONC/godot-lock-mutate"
	cat >"$INJECT_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		_last=""
		for _a in "\$@"; do _last="\$_a"; done
		_dir="\$(dirname "\$_last")"
		_base="\$(basename "\$_last")"
		_stem="\${_base%%.*}"
		_main_lock="\$_last.ci-lock"
		_pck_lock="\$_dir/\$_stem.pck.ci-lock"
		case "\$LOCK_INJECT_MODE" in
			signal)
				touch "$CONC/inject-ready"
				kill -TERM "\${ROADSTORM_CI_PID:-}" 2>/dev/null
				sleep 1
				exit 0
				;;
		esac
		"\$_real" "\$@"
		_rc=\$?
		[ "\$_rc" -eq 0 ] || exit "\$_rc"
		case "\$LOCK_INJECT_MODE" in
			appendforeign)
				printf 'foreign bytes\\n' >>"\$_main_lock" 2>/dev/null
				printf 'foreign bytes\\n' >>"\$_pck_lock" 2>/dev/null
				;;
			locklink)
				_tgt="$CONC/mutate-target"; mkdir -p "\$_tgt"; : >"\$_tgt/user.txt"
				mv "\$_main_lock" "\$_main_lock.orig" 2>/dev/null
				ln -s "\$_tgt" "\$_main_lock" 2>/dev/null
				_tgt2="$CONC/mutate-target2"; mkdir -p "\$_tgt2"; : >"\$_tgt2/user.txt"
				mv "\$_pck_lock" "\$_pck_lock.orig" 2>/dev/null
				ln -s "\$_tgt2" "\$_pck_lock" 2>/dev/null
				;;
		esac
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$INJECT_GODOT"

	mutate_case() {
		_mc_mode="$1"; _mc_cwd="$2"; _mc_dest="$3"; _mc_home="$4"; _mc_log="$5"; _mc_out="$6"
		rm -rf "$_mc_cwd" "$_mc_out" "$CONC/mutate-target" "$CONC/mutate-target2"
		mkdir -p "$_mc_cwd" "$_mc_out"
		LOCK_INJECT_MODE="$_mc_mode"
		export LOCK_INJECT_MODE
		_mc_tmp="$CONC/tmp-mutate-$_mc_mode"
		rm -rf "$_mc_tmp"; mkdir -p "$_mc_tmp"
		( export TMPDIR="$_mc_tmp"; ci_rel_at_home "$_mc_cwd" "$_mc_home" "$SPROJ" --godot "$INJECT_GODOT" \
			--out "$_mc_out" export --export "Linux x86-64" --out "$_mc_dest" ) >>"$_mc_log" 2>&1
		_mc_rc=$?
		unset LOCK_INJECT_MODE
		return $_mc_rc
	}

	MC_APPEND="$CONC/mutate-append"
	mutate_case appendforeign "$MC_APPEND" "$MC_APPEND/package" "$CONC/home-ia" "$CONC/mutate-append.log" "$CONC/mutate-append-out"
	_mc_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_mc_rc" -eq 0 ] && [ -s "$MC_APPEND/package" ] &&
		grep -q 'foreign bytes' "$MC_APPEND/package.ci-lock" 2>/dev/null &&
		grep -q 'foreign bytes' "$MC_APPEND/package.pck.ci-lock" 2>/dev/null; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: foreign bytes appended to a live lock file are preserved -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_mc_rc" >&2; ls -la "$MC_APPEND" 2>&1 | sed 's/^/  | /' >&2; sed 's/^/  | /' "$CONC/mutate-append.log" >&2; }

	MC_LINK="$CONC/mutate-link"
	mutate_case locklink "$MC_LINK" "$MC_LINK/package" "$REALHOME" "$CONC/mutate-link.log" "$CONC/mutate-link-out"
	_mc_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_mc_rc" -eq 0 ] && [ -L "$MC_LINK/package.ci-lock" ] && [ -L "$MC_LINK/package.pck.ci-lock" ] &&
		[ -f "$CONC/mutate-target/user.txt" ] && [ -f "$CONC/mutate-target2/user.txt" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a lock path replaced with a symlink during export is preserved -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_mc_rc" >&2; ls -la "$MC_LINK" "$CONC/mutate-target" 2>&1 | sed 's/^/  | /' >&2; sed 's/^/  | /' "$CONC/mutate-link.log" >&2; }

	# SIGTERM: the kernel releases the advisory lock automatically. A follow-up
	# export over the still-present lock files must succeed.
	MC_SIG="$CONC/mutate-signal"
	rm -f "$CONC/inject-ready"
	mutate_case signal "$MC_SIG" "$MC_SIG/package" "$CONC/home-is" "$CONC/mutate-signal.log" "$CONC/mutate-signal-out"
	_mc_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_mc_rc" -ne 0 ] && [ -e "$CONC/inject-ready" ] && [ ! -e "$MC_SIG/package" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: SIGTERM releases the advisory lock and leaves no package -> $_ok"
	[ "$_ok" = "yes" ] || { echo "  rc=$_mc_rc" >&2; sed 's/^/  | /' "$CONC/mutate-signal.log" >&2; }
	(
		export TMPDIR="$CONC/tmp-mutate-retry"
		ci_rel_at_home "$MC_SIG" "$CONC/home-is" "$SPROJ" --godot "$_e2e_bin" \
			--out "$CONC/mutate-signal-out" export --export "Linux x86-64" --out "$MC_SIG/package"
	) >"$CONC/mutate-signal-retry.log" 2>&1
	_mc_retry_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_mc_retry_rc" -eq 0 ] && [ -s "$MC_SIG/package" ] && [ -s "$MC_SIG/package.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: stale persistent lock files are inert after SIGTERM -> $_ok"

	# Direction (a): the actual writer process inherits the export lock fds
	# on purpose. If the exporter shell dies, a writer-spawned descendant keeps
	# the destination locked until it exits -- a second export must not enter.
	RETAIN_GODOT="$CONC/godot-retain-child"
	cat >"$RETAIN_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		( sleep 6 ) &
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$RETAIN_GODOT"
	RETAIN_CWD="$CONC/retain-a"
	rm -rf "$RETAIN_CWD" "$CONC/retain-b" "$CONC/retain-c" "$CONC/out-retain"
	mkdir -p "$RETAIN_CWD" "$CONC/retain-b" "$CONC/retain-c"
	( export TMPDIR="$CONC/tmp-retain-a"; ci_rel_at_home "$RETAIN_CWD" "$CONC/home-la" "$SPROJ" --godot "$RETAIN_GODOT" \
		--out "$CONC/out-retain" export --export "Linux x86-64" --out "$RETAIN_CWD/package" ) >"$CONC/retain-a.log" 2>&1
	( export TMPDIR="$CONC/tmp-retain-b" CI_EXPORT_LOCK_WAIT=1; ci_rel_at_home "$CONC/retain-b" "$CONC/home-lb" "$SPROJ" --godot "$_e2e_bin" \
		--out "$CONC/out-retain" export --export "Linux x86-64" --out "$RETAIN_CWD/package" ) >"$CONC/retain-b.log" 2>&1
	_retain_b_rc=$?
	unset CI_EXPORT_LOCK_WAIT
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_retain_b_rc" -ne 0 ] && grep -q 'timed out after 1s waiting for lock' "$CONC/retain-b.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a live writer descendant keeps the destination locked after the exporter exits -> $_ok"

	# Once the writer descendant is gone, the retained lock must be acquirable.
	sleep 7
	( export TMPDIR="$CONC/tmp-retain-c"; ci_rel_at_home "$CONC/retain-c" "$CONC/home-la" "$SPROJ" --godot "$_e2e_bin" \
		--out "$CONC/out-retain" export --export "Linux x86-64" --out "$RETAIN_CWD/package" ) >"$CONC/retain-c.log" 2>&1
	_retain_c_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_retain_c_rc" -eq 0 ] && [ -s "$RETAIN_CWD/package" ] && [ -s "$RETAIN_CWD/package.pck" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: after the writer descendant exits the lock becomes acquirable -> $_ok"

	# Direction (b): the timeout watchdog closes its inherited lock fds before
	# living on as a harmless background child. That child must NOT prolong the
	# lock after the writer/exporter has exited.
	CLOSE_GODOT="$CONC/godot-close-child"
	cat >"$CLOSE_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		exec 9>&- 8>&- 6>&-
		( sleep 6 ) &
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$CLOSE_GODOT"
	CLOSE_CWD="$CONC/close-a"
	rm -rf "$CLOSE_CWD" "$CONC/close-b" "$CONC/out-close"
	mkdir -p "$CLOSE_CWD" "$CONC/close-b"
	( export TMPDIR="$CONC/tmp-close-a"; ci_rel_at_home "$CLOSE_CWD" "$CONC/home-lb" "$SPROJ" --godot "$CLOSE_GODOT" \
		--out "$CONC/out-close" export --export "Linux x86-64" --out "$CLOSE_CWD/package" ) >"$CONC/close-a.log" 2>&1
	( export TMPDIR="$CONC/tmp-close-b" CI_EXPORT_LOCK_WAIT=1; ci_rel_at_home "$CONC/close-b" "$CONC/home-la" "$SPROJ" --godot "$_e2e_bin" \
		--out "$CONC/out-close" export --export "Linux x86-64" --out "$CLOSE_CWD/package" ) >"$CONC/close-b.log" 2>&1
	_close_b_rc=$?
	unset CI_EXPORT_LOCK_WAIT
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_close_b_rc" -eq 0 ] && [ -s "$CLOSE_CWD/package" ] && ! grep -q 'timed out after' "$CONC/close-b.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a watchdog-like child that closed the lock fds does not prolong the lock -> $_ok"

	# Export-failure transcript: the whole indented engine log survives on both
	# a nonzero engine exit and an engine-errors gate failure. The helper must
	# exist; a missing definition must fail this case instead of passing quietly.
	FAIL9_GODOT="$CONC/godot-fail9"
	cat >"$FAIL9_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		printf 'ERROR: first-line-diagnostic\n    indented-second-line-PRINTER-MARKER\n' >&2
		exit 9
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$FAIL9_GODOT"
	rm -rf "$CONC/fail9" "$CONC/out-fail9"; mkdir -p "$CONC/fail9"
	( export TMPDIR="$CONC/tmp-fail9"; ci_rel_at_home "$CONC/fail9" "$CONC/home-ia" "$SPROJ" --godot "$FAIL9_GODOT" \
		--out "$CONC/out-fail9" export --export "Linux x86-64" --out "$CONC/fail9/package" ) >"$CONC/fail9.log" 2>&1
	_fail9_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_fail9_rc" -ne 0 ] && grep -q 'indented-second-line-PRINTER-MARKER' "$CONC/fail9.log" &&
		! grep -q 'ci_print_export_failure_log: not found\|command not found' "$CONC/fail9.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the printer emits the indented second-line engine diagnostic -> $_ok"

	FAIL0_GODOT="$CONC/godot-fail0"
	cat >"$FAIL0_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
case " \$* " in
	*" --export-"*)
		"\$_real" "\$@"
		_rc=\$?
		[ "\$_rc" -eq 0 ] || exit "\$_rc"
		printf 'ERROR: injected-gate-error\n    indented-second-line-GATE-MARKER\n' >&2
		exit 0
		;;
esac
"\$_real" "\$@"
exit "\$?"
EOF
	chmod +x "$FAIL0_GODOT"
	rm -rf "$CONC/fail0" "$CONC/out-fail0"; mkdir -p "$CONC/fail0"
	( export TMPDIR="$CONC/tmp-fail0"; ci_rel_at_home "$CONC/fail0" "$CONC/home-ib" "$SPROJ" --godot "$FAIL0_GODOT" \
		--out "$CONC/out-fail0" export --export "Linux x86-64" --out "$CONC/fail0/package" ) >"$CONC/fail0.log" 2>&1
	_fail0_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_fail0_rc" -ne 0 ] && grep -q 'indented-second-line-GATE-MARKER' "$CONC/fail0.log" &&
		! grep -q 'ci_print_export_failure_log: not found\|command not found' "$CONC/fail0.log"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the printer emits the indented gate-failure diagnostic -> $_ok"

	# Forced same-token integration controls using the ACTUAL final
	# pack_inventory.py create-only interface. A pre-seeded regular file or
	# dangling symlink must be preserved byte/link-exact and fail closed.
	_force_token="fixturetoken"
	_sha_tag="deadbeefcafe"
	_pre_out="$CONC/out-preseed"
	_pre_inv="$_pre_out/reports/export-package-inventory-linux-x86-64-${_sha_tag}-${_force_token}.txt"
	run_forced_export() { # <cwd> <out-file> <log>
		( export TMPDIR="$CONC/tmp-preseed" ROADSTORM_CI_ATTEMPT_ID="$_force_token";
			ci_rel_at_home "$1" "$REALHOME" "$SPROJ" --godot "$_e2e_bin" \
			--out "$_pre_out" --source-sha deadbeefcafe1234 \
			export --export "Linux x86-64" --out "$2" ) >"$3" 2>&1
	}
	rm -rf "$_pre_out" "$CONC/preseed-a" "$CONC/preseed-b"; mkdir -p "$_pre_out/reports" "$CONC/preseed-a" "$CONC/preseed-b"
	printf 'PRIOR PASS BYTES\n' >"$_pre_inv"
	_pre_before="$(cat "$_pre_inv")"
	run_forced_export "$CONC/preseed-a" "$CONC/preseed-a/pkg" "$CONC/preseed-a.log"
	_pre_rc=$?
	_pre_ev="$(ls -1t "$_pre_out/reports/"ci-evidence.* 2>/dev/null | head -n 1)"
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pre_rc" -ne 0 ] && [ "$(cat "$_pre_inv")" = "$_pre_before" ] && [ ! -L "$_pre_inv" ] &&
		[ -n "$_pre_ev" ] && grep -q '^verdict=FAIL$' "$_pre_ev" &&
		grep -q "^inventory_report_path=$_pre_inv$" "$_pre_ev"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a pre-existing regular inventory report is preserved and fails closed -> $_ok"

	rm -f "$_pre_inv"
	ln -s "$CONC/does-not-exist-inv" "$_pre_inv"
	run_forced_export "$CONC/preseed-b" "$CONC/preseed-b/pkg" "$CONC/preseed-b.log"
	_pre_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_pre_rc" -ne 0 ] && [ -L "$_pre_inv" ] && [ ! -e "$_pre_inv" ] &&
		grep -q "^inventory_report_path=$_pre_inv$" "$(ls -1t "$_pre_out/reports/"ci-evidence.* 2>/dev/null | head -n 1)"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a dangling-symlink inventory report is preserved and fails closed -> $_ok"

	# Same inventory identity is claimed exclusively by the ACTUAL final CLI:
	# first checker creates it, a second checker on the occupied path fails and
	# the original PASS bytes are unchanged. This also covers concurrent attempts
	# at the namespace level without racing two full exports.
	_dup_out="$CONC/out-inv-dup/reports"
	rm -rf "$CONC/out-inv-dup"; mkdir -p "$_dup_out"
	_dup_rep="$_dup_out/duplicate-check.txt"
	_dup_script="$PROJECT_DIR/tools/export_smoke/lib/pack_inventory.py"
	if [ -s "$PKG/linux" ]; then
		( export TMPDIR="$CONC/tmp-dup"; python3 "$_dup_script" check --platform Linux --main "$PKG/linux" --report "$_dup_rep" --quiet >/dev/null 2>&1 )
		_dup1=$?
		_dup_before="$(cat "$_dup_rep" 2>/dev/null)"
		( export TMPDIR="$CONC/tmp-dup"; python3 "$_dup_script" check --platform Linux --main "$PKG/linux" --report "$_dup_rep" --quiet >/dev/null 2>&1 )
		_dup2=$?
		CASES_RUN=$((CASES_RUN + 1))
		if [ "$_dup1" -eq 0 ] && [ "$_dup2" -ne 0 ] &&
			[ "$(cat "$_dup_rep" 2>/dev/null)" = "$_dup_before" ] &&
			printf '%s\n' "$_dup_before" | grep -q '^verdict=PASS$'; then
			_ok=yes
			CASES_OK=$((CASES_OK + 1))
		else
			_ok=no
		fi
		log "case $CASES_RUN: same-token inventory checks cannot borrow an occupied PASS report -> $_ok"
	else
		log "note: no Linux package available for the inventory identity control; skipped"
	fi

	# All three presets ran in separate processes; their export logs must all
	# still exist with distinct names.
	CASES_RUN=$((CASES_RUN + 1))
	_distinct=yes
	_log_dirs=""
	for _dl in macos-apple-silicon windows-x86-64 linux-x86-64; do
		_dl_log="$(ls -1t "$SPROJ/tools/ci/out/logs/"*/export-${_dl}-2-export.log 2>/dev/null | head -n 1)"
		if [ -z "$_dl_log" ] || [ ! -s "$_dl_log" ]; then
			_distinct=no
		else
			_dl_dir="${_dl_log%/*}"
			case "|$_log_dirs|" in *"|$_dl_dir|"*) _distinct=no ;; *) _log_dirs="$_log_dirs|$_dl_dir" ;; esac
		fi
	done
	if [ "$_distinct" = "yes" ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: all three preset export logs survived with distinct names -> $_ok"

	# Sol 8c6c928 fault injection: delegate to the real pinned editor, then
	# replace the freshly written sidecar .pck with garbage after a successful
	# --export-release call. The wrapper lives only in this suite's private
	# temporary directory; it links nothing and writes no installed tool.
	CORRUPT_GODOT="$WORK_DIR/godot-corrupt-pck"
	cat >"$CORRUPT_GODOT" <<EOF
#!/bin/sh
_real="$_e2e_bin"
"\$_real" "\$@"
_rc=\$?
case " \$* " in
	*" --export-"*)
		[ "\$_rc" -eq 0 ] || exit "\$_rc"
		_last=""
		for _a in "\$@"; do _last="\$_a"; done
		_dir="\$(dirname "\$_last")"
		_base="\$(basename "\$_last")"
		_stem="\${_base%%.*}"
		[ -n "\$_stem" ] || _stem="\$_base"
		# Replace the freshly written sidecar with unparseable bytes. The
		# inventory checker dies before writing a PASS report for THIS attempt;
		# its reason text is preserved by ci.sh in the uploaded logs.
		printf 'corrupt pack\n' >"\$_dir/\$_stem.pck" 2>/dev/null
		;;
esac
exit "\$_rc"
EOF
	chmod +x "$CORRUPT_GODOT"
	CORRUPT_CWD="$WORK_DIR/corrupt-cwd"
	rm -rf "$CORRUPT_CWD"
	mkdir -p "$CORRUPT_CWD"
	CORRUPT_LOG="$WORK_DIR/corrupt-export.log"
	ci_rel_at_home "$CORRUPT_CWD" "$REALHOME" "$SPROJ" --godot "$CORRUPT_GODOT" \
		--source-sha deadbeefcafe1234 \
		export --export "Linux x86-64" --out "build/corrupt-package" \
		>"$CORRUPT_LOG" 2>&1
	_corrupt_rc=$?
	CASES_RUN=$((CASES_RUN + 1))
	if [ "$_corrupt_rc" -ne 0 ] &&
		grep -q "package inventory check FAILED" "$CORRUPT_LOG" &&
		! grep -q "export: PASS" "$CORRUPT_LOG" &&
		! grep -q "export result=pass" "$CORRUPT_LOG"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: a corrupted package exits nonzero, prints no PASS and names the inventory failure -> $_ok"
	[ "$_ok" = "yes" ] || sed 's/^/  | /' "$CORRUPT_LOG" >&2

	# The per-run report must carry exactly one verdict, and it must be the
	# failing one. A stale or premature pass line would leave a rejected build
	# looking successful to any consumer of the report.
	_corrupt_rep="$(ls -1t "$SPROJ/tools/ci/out/reports/"export-linux-x86-64-*.txt 2>/dev/null | head -n 1)"
	CASES_RUN=$((CASES_RUN + 1))
	if [ -n "$_corrupt_rep" ] &&
		[ "$(grep -c '^export result=' "$_corrupt_rep" 2>/dev/null)" = "1" ] &&
		grep -q '^export result=fail .*reason=pack-inventory' "$_corrupt_rep"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the rejected export report carries one fail verdict and no pass verdict -> $_ok"

	# The failed attempt has its own inventory filename carrying the same
	# attempt id as its run report; it must be a FAIL report (never PASS).
	_corrupt_attempt=""
	if [ -n "$_corrupt_rep" ]; then
		_corrupt_attempt="${_corrupt_rep##*/}"
		_corrupt_attempt="${_corrupt_attempt#export-linux-x86-64-}"
		_corrupt_attempt="${_corrupt_attempt%.txt}"
	fi
	_corrupt_inv="$SPROJ/tools/ci/out/reports/export-package-inventory-linux-x86-64-${_corrupt_attempt}.txt"
	# The failed attempt has its own inventory filename. It must carry no
	# PASS verdict (it may legitimately be absent because the checker died
	# before writing); historical successful attempts keep their own files.
	_hist_pass_count="$(grep -l '^verdict=PASS' "$SPROJ/tools/ci/out/reports/"export-package-inventory-linux-x86-64-*.txt 2>/dev/null | wc -l | tr -d ' ')"
	CASES_RUN=$((CASES_RUN + 1))
	if [ -n "$_corrupt_attempt" ] &&
		{ [ ! -f "$_corrupt_inv" ] || ! grep -q '^verdict=PASS' "$_corrupt_inv"; } &&
		[ "$_hist_pass_count" -ge 1 ]; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the failed attempt owns no PASS inventory; prior PASS history stays separate -> $_ok"

	# The checker's reason/exit must survive in an exclusively created FAIL
	# evidence record even when no inventory report is written.
	_corrupt_ev=""
	for _e in $(ls -1t "$SPROJ/tools/ci/out/reports/"ci-evidence.* 2>/dev/null); do
		if grep -q "^attempt_id=$_corrupt_attempt$" "$_e" 2>/dev/null; then
			_corrupt_ev="$_e"
			break
		fi
	done
	CASES_RUN=$((CASES_RUN + 1))
	if [ -n "$_corrupt_ev" ] && [ -s "$_corrupt_ev" ] &&
		grep -q '^verdict=FAIL$' "$_corrupt_ev" && grep -q '^reason=checker-failed$' "$_corrupt_ev" &&
		grep -q '^checker_exit=1$' "$_corrupt_ev" && grep -q '^source_sha=deadbeefcafe1234$' "$_corrupt_ev"; then
		_ok=yes
		CASES_OK=$((CASES_OK + 1))
	else
		_ok=no
	fi
	log "case $CASES_RUN: the inventory failure reason is preserved in an exclusive FAIL record -> $_ok"
	else
		log "note: the pinned export templates are not installed on this host; the sidecar .pck export case was skipped"
	fi
else
	log "note: no installed Godot matches pin '$_e2e_pin'; the sidecar .pck export case was skipped"
fi

# ---------------------------------------------------------------------------
# Summary
# ---------------------------------------------------------------------------
log "summary: $CASES_OK/$CASES_RUN cases behaved as expected"
if [ "$CASES_OK" -eq "$CASES_RUN" ]; then
	log "PASS: tools/ci self-test"
	exit 0
fi
log "FAIL: $((CASES_RUN - CASES_OK)) case(s) did not behave as expected" >&2
exit 1
