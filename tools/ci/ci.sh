#!/bin/sh
# Roadstorm Racer! - portable command-line entry points and CI driver.
#
# Ownership: tools/ci/** (see PLAN.md "How agents execute the plan"). Nothing in
# this file writes to the shared Godot project or its .godot/ import cache: every
# engine run happens in a scratch copy under tools/ci/out/, which is gitignored.
#
# Commands
#   doctor                 report the machine, engine and tooling environment
#   import                 headless import of a scratch copy (T01)
#   validate               engine pin, project settings, resource/script scan (T01)
#   test                   run the discovered headless checks + exit-code proof (M0.4)
#   labs                   run tiers of the lab registry (labs.list) + runner proof
#   capture                deterministic movie capture driver
#   export                 export preparation (templates + presets + optional build)
#   verify-engine          verify a downloaded release artifact against the
#                          pinned publisher digest, before extraction/execution
#                          (M0.1)
#   install-templates      verify the export-template archive, then install its
#                          templates/<version> payload where the engine reads it;
#                          refuses an existing installed tree instead of deleting
#   pin                    print the pinned engine facts as key=value lines
#   all                    import + validate + test (what CI runs)
#   help | commands | version
#
# Design rules (PLAN.md M0.4/M0.5, docs/TECHNICAL_DESIGN.md verification matrix):
#   * a failing check returns exit 1; an unusable command returns exit 2;
#   * nothing that is not implemented is claimed to work - missing export
#     presets, capture stages or content validation fail (or report) explicitly;
#   * every engine invocation is logged under tools/ci/out/logs/.
#
# Original project code under the Unlicense.

CI_TOOLS_DIR="$(cd "$(dirname "$0")" && pwd)"
CI_DEFAULT_PROJECT="$(cd "$CI_TOOLS_DIR/../.." && pwd)"
# Exposed so a bounded test shim can signal the exact ci.sh process; it is
# informational and never used to infer lock ownership.
ROADSTORM_CI_PID="$$"
export ROADSTORM_CI_PID

# shellcheck source=lib/common.sh
. "$CI_TOOLS_DIR/lib/common.sh"

# A bounded engine run may still be active when this shell exits. Preserve the
# normal signal statuses here; the export worker installs its own 130 trap after
# it has acquired report and destination locks.
trap '_ci_stop_watchdog; _ci_cleanup_godot_version' EXIT
trap '_ci_handle_signal 129' HUP
trap '_ci_handle_signal 130' INT
trap '_ci_handle_signal 143' TERM

# ---------------------------------------------------------------------------
# Global options
# ---------------------------------------------------------------------------
CI_PROJECT="$CI_DEFAULT_PROJECT"
CI_OUT=""
CI_IN_PLACE=0
CI_REUSE_COPY=0
CI_STRICT_CONTRACTS=0
# Warning policy: 0 = engine WARNING lines are surfaced and counted but do not
# fail a check (default); 1 = any WARNING line fails (--strict-warnings).
CI_STRICT_WARNINGS=0

ci_usage() {
	cat <<'EOF'
Roadstorm Racer! command tooling (tools/ci/ci.sh)

Usage: ci.sh [global options] <command> [command options]

Global options:
  --project <dir>    Project root containing project.godot
                     (default: the checkout this script lives in)
  --godot <path>     Godot editor binary (default: $GODOT_BIN, then PATH,
                     then common install locations)
  --out <dir>        Scratch/report directory (default: <project>/tools/ci/out)
  --in-place         Run the engine against the project itself instead of a
                     scratch copy. This writes the project's .godot/ import
                     cache; do not use it on a shared checkout.
  --reuse-copy       Keep an existing scratch copy instead of re-copying
  --strict-contracts  Treat `pending` content-contract entries as failures
  --strict-warnings   Fail a check when the engine log contains a WARNING line
                      that is not listed in tools/ci/warnings.allow (default:
                      warnings are surfaced and counted, not fatal)
  --timeout <sec>    Wall-clock limit per engine invocation (default 300)
  --source-sha <sha> Record the source revision under test in the report
  --no-color         Disable ANSI colour
  -h, --help         This help

Commands:
  doctor [--display]      Machine/engine/tooling report. --display also runs
                          the engine with a real display driver to record the
                          GPU and input devices (headless reports dummies).
  import [--in-place]     Headless --import of a scratch copy (T01).
  validate                Engine pin, project settings, resource/script scan,
                          tooling self-check, content-contract inventory.
  test [--list] [--filter <substr>] [--require-tests]
                          Run the discovered headless checks; prove that a
                          deliberately failing check exits nonzero (M0.4).
                          Every check is judged on its exit status AND on its
                          captured engine log: a runtime error that leaves the
                          engine running (exit 0) fails the check, exactly as
                          tools/smoke/run_boot_smoke.sh does.
  labs --tier <tier[,tier]> [--list] [--filter <substr>] [--shard <k>/<n>]
       [--registry <file>]
                          Run registered labs (tools/ci/labs.list) of the given
                          tiers: fast, extended, quarantine (desktop: --list
                          only). Each lab runs with its own user:// directory
                          and must exit with its registered status and print
                          its summary marker; an entry expecting exit 0 must
                          also leave no engine error lines (the gate is
                          skipped for a nonzero expected exit) other than
                          those its ERRORS: allowance names, each exactly its
                          declared number of times. A timeout or signal
                          always fails. A runner proof then shows that
                          vacuous, failing, hung and erroring labs fail and
                          that allowed error lines must match exactly.
                          --in-place is refused: labs only run on a scratch
                          copy. --shard k/n runs only shard k of n: the
                          selected tiers' rows are split into n disjoint,
                          deterministic shards balanced on registry timeouts
                          (before --filter), so the n shards together run
                          every row exactly once.
  capture --check | --list | --probe | --target <res://path>
                          Deterministic movie capture (AVI) driver. The requested
                          resolution is applied to the scratch copy's viewport
                          and the recorded size is verified afterwards.
  export --check | --list-presets | --export <preset> --out <file>
                          Export preparation and optional native export. --check
                          verifies the export templates where the ENGINE reads
                          them (its own user-data directory), for the
                          architecture each preset declares, plus preset
                          coverage.
  verify-engine --archive <file> [--binary <file>]
                          Compare a downloaded release archive (and optionally
                          the extracted editor binary) against the pinned
                          publisher digest in tools/ci/pin/engine.txt. Fails
                          before anything is extracted or executed (M0.1).
                          Resolves no engine, so it runs on a host with none.
  verify-templates --archive <file> [--dir <dir>] [--mode release|debug]
                          Compare the downloaded export-template archive against
                          the pinned publisher digest BEFORE it is extracted,
                          and/or verify an installed template tree
                          (<dir>/<version>.stable: version.txt and the
                          templates this project's presets require, non-empty).
                          Resolves no engine. (M0.1, Opus recheck E1.)
  install-templates --archive <file> --dest <dir> [--mode release|debug]
                          Verify the archive against the pinned publisher digest
                          BEFORE extraction, then install the archive's template
                          payload at <dest>/<version>.stable. Godot's official
                          .tpz packages templates/* at the archive root (there is
                          no <version>.stable directory inside it), so the
                          payload is located by its version.txt and that version
                          is validated before anything is moved into <dest>.
                          The staged tree must satisfy this project's presets.
                          An existing <dest>/<version>.stable is REFUSED, never
                          replaced (remove it explicitly to reinstall).
                          Resolves no engine. (M0.1; coordinator follow-up.)
  pin [--field <name>]    Print the pinned engine facts (tag, version, official
                          URLs and digests) as key=value lines.
  all                     import + validate + test (the CI check set).

Environment:
  GODOT_BIN, ROADSTORM_SOURCE_SHA, NO_COLOR, CI_TIMEOUT_DEFAULT, CI_STRICT_WARNINGS
  GODOT_TEMPLATES_DIR is reported but NOT used to pass the export check: the
  engine reads templates from its own user-data directory (measured, see
  lib/common.sh ci_templates_engine_dir), so a check that honoured the variable
  could pass a tree whose export then fails.

Exit codes: 0 = passed, 1 = a check failed, 2 = the command could not run.
EOF
}

ci_commands() {
	cat <<'EOF'
doctor      environment and engine-pin report
import      headless import of a scratch project copy
validate    static checks: pin, settings, resource/script scan, tooling
test        run discovered headless checks and the exit-code proof
labs        run tiers of the lab registry and the runner proof
capture     deterministic AVI capture driver
export      export preparation and optional native export
verify-engine  verify a downloaded release archive against the pinned digest
verify-templates  verify the export-template archive / an installed template tree
install-templates  verify the archive, then install it where the engine reads it
pin         print the pinned engine facts
all         import + validate + test
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--project)
			[ $# -ge 2 ] || ci_die "--project needs a directory"
			CI_PROJECT="$2"
			shift 2
			;;
		--project=*)
			CI_PROJECT="${1#--project=}"
			shift
			;;
		--godot)
			[ $# -ge 2 ] || ci_die "--godot needs a path"
			GODOT_BIN="$2"
			shift 2
			;;
		--godot=*)
			GODOT_BIN="${1#--godot=}"
			shift
			;;
		--out)
			[ $# -ge 2 ] || ci_die "--out needs a directory"
			CI_OUT="$2"
			shift 2
			;;
		--out=*)
			CI_OUT="${1#--out=}"
			shift
			;;
		--in-place)
			CI_IN_PLACE=1
			shift
			;;
		--reuse-copy)
			CI_REUSE_COPY=1
			shift
			;;
		--strict-contracts)
			CI_STRICT_CONTRACTS=1
			shift
			;;
		--strict-warnings)
			CI_STRICT_WARNINGS=1
			shift
			;;
		--timeout)
			[ $# -ge 2 ] || ci_die "--timeout needs seconds"
			CI_TIMEOUT_DEFAULT="$2"
			shift 2
			;;
		--source-sha)
			[ $# -ge 2 ] || ci_die "--source-sha needs a revision"
			ROADSTORM_SOURCE_SHA="$2"
			shift 2
			;;
		--source-sha=*)
			ROADSTORM_SOURCE_SHA="${1#--source-sha=}"
			shift
			;;
		--no-color | --no-colour)
			NO_COLOR=1
			CI_C_RESET=""
			CI_C_RED=""
			CI_C_GREEN=""
			CI_C_YELLOW=""
			CI_C_BLUE=""
			CI_C_BOLD=""
			shift
			;;
		-h | --help | help)
			ci_usage
			exit "$CI_OK"
			;;
		commands)
			ci_commands
			exit "$CI_OK"
			;;
		--)
			shift
			break
			;;
		-*)
			ci_die "unknown global option: $1 (see --help)"
			;;
		*)
			break
			;;
	esac
done

CI_COMMAND="${1:-}"
[ -n "$CI_COMMAND" ] || {
	ci_usage
	exit "$CI_USAGE"
}
shift 2>/dev/null || true

# ---------------------------------------------------------------------------
# Early export-namespace guard
#
# ci_find_godot below runs "$GODOT_BIN" --version before the command is
# dispatched, so a destination inside the reserved .ci-lock namespace must be
# rejected BEFORE this point. The later canonical guards in ci_export_build
# and ci_export_build_inner stay in place as the authority for everything that
# runs under the destination locks; this pass only stops an invalid request
# from ever touching the engine, a lock file, the scratch copy or the output.
# ---------------------------------------------------------------------------

# ci_export_path_in_lock_namespace <path> : true when <path>, case-insensitively,
# ends in the reserved .ci-lock suffix.
ci_export_path_in_lock_namespace() {
	case "$(printf '%s' "$1" | tr '[:upper:]' '[:lower:]')" in
	*.ci-lock) return 0 ;;
	esac
	return 1
}

# ci_export_sidecar_for_out <main-output> : print the sidecar .pck path derived
# from the output BASENAME, so a dot in a directory component cannot move it.
ci_export_sidecar_for_out() {
	_cso_out="$1"
	case "$_cso_out" in
	*/*) _cso_dir="${_cso_out%/*}"; _cso_base="${_cso_out##*/}" ;;
	*) _cso_dir="."; _cso_base="$_cso_out" ;;
	esac
	case "$_cso_base" in
	*.*) _cso_base="${_cso_base%.*}" ;;
	esac
	printf '%s/%s.pck\n' "$_cso_dir" "$_cso_base"
}

# _ci_assert_publishable_report : fail closed unless this process holds an
# attempt-bound, regular report source. An empty pointer, a vanished file, a
# symlink/directory in its place or an empty attempt id must never silently
# skip the preset-specific publication and let the export produce a headerless
# PASS report later.
_ci_assert_publishable_report() {
	if [ -z "$CI_REPORT" ]; then
		ci_fail "export --export: no per-attempt report source is reserved (CI_REPORT is empty); refusing to export without an attempt-bound verdict"
		return "$CI_FAIL"
	fi
	if [ -L "$CI_REPORT" ] || [ ! -f "$CI_REPORT" ]; then
		ci_fail "export --export: the reserved report source is not a regular file: $CI_REPORT"
		return "$CI_FAIL"
	fi
	if [ -z "$CI_ATTEMPT_ID" ]; then
		ci_fail "export --export: no attempt id is reserved (CI_ATTEMPT_ID is empty); refusing to export without an attempt-bound verdict"
		ci_report "export result=fail reason=no-attempt-id"
		return "$CI_FAIL"
	fi
	# A bound export must hold an authentic identity from a live descriptor. If
	# it does not, refuse BEFORE any pathname read: the header check for such a
	# path could block on a FIFO substituted after the checks above, and there is
	# no verified inode to bind anyway.
	if [ "${CI_REPORT_REQUIRE_BOUND:-0}" = "1" ] &&
		[ "${CI_REPORT_IDENTITY_TRUSTED:-no}" != "yes" ]; then
		ci_fail "export --export: no authentic attempt-report identity is bound to a live descriptor for $CI_REPORT; refusing to read or append the report by path"
		return "$CI_FAIL"
	fi
	if [ -n "$CI_REPORT_IDENTITY" ] &&
		! ci_report_matches_bound_fd "$CI_REPORT"; then
		ci_fail "export --export: the report at $CI_REPORT is not the inode pinned by the reserved body; refusing to publish or record a verdict in a replacement"
		return "$CI_FAIL"
	fi
	if [ "${CI_REPORT_IDENTITY_TRUSTED:-no}" = "yes" ]; then
		# Read the exact first line through the held descriptor at offset 0.
		# The pathname is deliberately not opened here: a swap to a FIFO between
		# the identity check and the read would block indefinitely.
		if ! ci_report_has_attempt_header_fd "$CI_REPORT_FD" "$CI_ATTEMPT_ID"; then
			ci_fail "export --export: the report source $CI_REPORT does not carry this attempt's attempt-id header; refusing to publish or record a verdict in a foreign/headerless report"
			return "$CI_FAIL"
		fi
	else
		if ! ci_report_has_attempt_header "$CI_REPORT" "$CI_ATTEMPT_ID"; then
			ci_fail "export --export: the report source $CI_REPORT does not carry this attempt's attempt-id header; refusing to publish or record a verdict in a foreign/headerless report"
			return "$CI_FAIL"
		fi
	fi
	return "$CI_OK"
}

# _ci_verify_report_identity : confirm the pathname still refers to the inode
# pinned by the held descriptor from the private body. The open descriptor
# prevents inode reuse, so a same-header replacement cannot compare equal.
_ci_verify_report_identity() {
	if [ "${CI_REPORT_IDENTITY_TRUSTED:-no}" != "yes" ] || [ -z "$CI_REPORT_IDENTITY" ]; then
		if command -v python3 >/dev/null 2>&1 &&
			ci_run_bounded 10 python3 -I -c 'import os' >/dev/null 2>&1; then
			ci_fail "export --export: no authentic attempt-report identity is available for $CI_REPORT; refusing before locks or writer"
			return "$CI_FAIL"
		fi
		# No usable interpreter: the inventory capability guard refuses the writer.
		return "$CI_OK"
	fi
	if ! ci_report_matches_bound_fd "$CI_REPORT"; then
		ci_fail "export --export: the report at $CI_REPORT is not the inode pinned by the reserved body (replaced, swapped or deleted); refusing before locks or writer"
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# _ci_assert_inventory_capable <preset> <mode> <out> : fail closed when the
# package inventory checker cannot run, BEFORE locks, scratch preparation or any
# export writer. command -v alone is not a usability claim: probe the interpreter
# with the exact standard-library imports pack_inventory.py needs.
_ci_assert_inventory_capable() {
	_iic_preset="$1"; _iic_mode="$2"; _iic_out="$3"
	_iic_script="$CI_TOOLS_DIR/../export_smoke/lib/pack_inventory.py"
	[ -f "$_iic_script" ] || _iic_script="$CI_PROJECT/tools/export_smoke/lib/pack_inventory.py"
	if [ ! -f "$_iic_script" ]; then
		ci_fail "export --export: package inventory tool is missing: $_iic_script (cannot verify the package contents)"
		ci_report "export result=fail preset=$_iic_preset mode=$_iic_mode reason=inventory-tool-missing output=$_iic_out"
		return "$CI_FAIL"
	fi
	if ! command -v python3 >/dev/null 2>&1 ||
		! ci_run_bounded 10 python3 -I -c "import ${CI_PYTHON3_IMPORTS}" >/dev/null 2>&1; then
		ci_fail "export --export: python3 is missing or unusable for the package inventory checker ($_iic_script); refusing before scratch preparation or the export writer"
		ci_report "export result=fail preset=$_iic_preset mode=$_iic_mode reason=inventory-python-unavailable output=$_iic_out"
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# _ci_early_emit_request <out> <preset> <mode> : print the three request
# fields, or a single marker when the output path contains a literal newline.
# The newline marker matters: serializing a raw path through line-delimited
# fields truncates it, so `line<newline>end.CI-LOCK` would otherwise look like a
# harmless first line and bypass the guard before ci_abs_path could mangle it.
_ci_early_emit_request() {
	_eer_out="$1"
	case "$(printf '%s' "$_eer_out" | wc -l | tr -d ' ')" in
	0) : ;;
	*) printf '%s\n' "__ROADSTORM_CI_INVALID_OUTPUT_PATH__"; return 0 ;;
	esac
	printf '%s\n%s\n%s\n' "$_eer_out" "$2" "$3"
}

# _ci_early_export_request <command> [args...] : print three lines
# (<out>, <preset>, <mode>) for a package-building request, or nothing when the
# invocation cannot be recognised as one. The outer grammar mirrors cmd_export:
# the subcommand comes first, then leading --mode/--mode= options, then the
# ci_export_build arguments (positional or --preset, --out). Anything unusual
# returns nothing and is left to the real parsers, which fail in their own way.
_ci_early_export_request() {
	_eer_cmd="$1"
	shift
	case "$_eer_cmd" in
	export)
		case "${1:-}" in
		--export | export) shift ;;
		*) return 0 ;;
		esac
		_eer_mode="release"
		while [ $# -gt 0 ]; do
			case "$1" in
			--mode) [ $# -ge 2 ] || return 0; _eer_mode="$2"; shift 2 ;;
			--mode=*) _eer_mode="${1#--mode=}"; shift ;;
			*) break ;;
			esac
		done
		_eer_preset=""
		_eer_out=""
		while [ $# -gt 0 ]; do
			case "$1" in
			--preset) [ $# -ge 2 ] || break; _eer_preset="$2"; shift 2 ;;
			--preset=*) _eer_preset="${1#--preset=}"; shift ;;
			--out) [ $# -ge 2 ] || break; _eer_out="$2"; shift 2 ;;
			--out=*) _eer_out="${1#--out=}"; shift ;;
			--) shift; break ;;
			-*) break ;;
			*) [ -z "$_eer_preset" ] && _eer_preset="$1"; shift ;;
			esac
		done
		[ -n "$_eer_out" ] || return 0
		_ci_early_emit_request "$_eer_out" "$_eer_preset" "$_eer_mode"
		;;
	__export-inner)
		[ $# -ge 3 ] || return 0
		[ -n "$3" ] || return 0
		_ci_early_emit_request "$3" "$1" "$2"
		;;
	esac
	return 0
}

# ci_early_namespace_guard <command> [args...] : reject a build destination in
# the .ci-lock namespace before any Godot invocation. Returns CI_OK when the
# request is clear (or is not a build), CI_FAIL with a structured report line
# when it is refused. On refusal it creates only logs/reports evidence: no
# lock file, scratch copy or package output is touched.
ci_early_namespace_guard() {
	_eng_req="$(_ci_early_export_request "$@" 2>/dev/null)" || return "$CI_OK"
	[ -n "$_eng_req" ] || return "$CI_OK"
	# Every refusal below records an export verdict. This runs before the normal
	# export path can set CI_REPORT_REQUIRE_BOUND, so set it here: an inherited
	# but unbound ROADSTORM_CI_REPORT must never receive a FAIL line, and a
	# missing path must never be created by the append.
	CI_REPORT_REQUIRE_BOUND=1
	case "$_eng_req" in
	__ROADSTORM_CI_INVALID_OUTPUT_PATH__)
		ci_init_logs
		ci_init_report
		ci_fail "export: refusing an output path that contains a literal newline before engine discovery"
		ci_report "export result=fail reason=invalid-output-path"
		ci_info "report: $CI_REPORT" >&2
		return "$CI_FAIL"
		;;
	esac
	_eng_out_raw="$(printf '%s\n' "$_eng_req" | sed -n '1p')"
	_eng_preset="$(printf '%s\n' "$_eng_req" | sed -n '2p')"
	_eng_mode="$(printf '%s\n' "$_eng_req" | sed -n '3p')"
	case "$_eng_out_raw" in
	/*) : ;;
	*) _eng_out_raw="${PWD:-$(pwd)}/$_eng_out_raw" ;;
	esac
	_eng_out="$(ci_abs_path "$_eng_out_raw" 2>/dev/null)" || return "$CI_OK"
	_eng_pck="$(ci_export_sidecar_for_out "$_eng_out")"
	if ci_export_path_in_lock_namespace "$_eng_out"; then
		ci_init_logs
		ci_init_report
		ci_fail "export: destination is inside the reserved .ci-lock lock namespace: $_eng_out (choose another output name)"
		ci_report "export result=fail preset=$_eng_preset mode=$_eng_mode reason=lock-namespace output=$_eng_out"
		ci_info "report: $CI_REPORT" >&2
		return "$CI_FAIL"
	fi
	if ci_export_path_in_lock_namespace "$_eng_pck"; then
		ci_init_logs
		ci_init_report
		ci_fail "export: sidecar destination is inside the reserved .ci-lock lock namespace: $_eng_pck (choose another output name)"
		ci_report "export result=fail preset=$_eng_preset mode=$_eng_mode reason=lock-namespace output=$_eng_out"
		ci_info "report: $CI_REPORT" >&2
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# Resolve the project, the output directory and the engine
# ---------------------------------------------------------------------------
[ -d "$CI_PROJECT" ] || ci_die "project directory does not exist: $CI_PROJECT"
CI_PROJECT="$(cd "$CI_PROJECT" && pwd)"
[ -f "$CI_PROJECT/project.godot" ] || ci_die "no project.godot in $CI_PROJECT"

if [ -z "$CI_OUT" ]; then
	CI_OUT="$CI_PROJECT/tools/ci/out"
fi
mkdir -p "$CI_OUT" 2>/dev/null || ci_die "cannot create output directory: $CI_OUT"
CI_OUT="$(cd "$CI_OUT" && pwd)"

# Paths used to exclude the scratch directory from project copies.
CI_OUT_REL_PATH=""
CI_OUT_REL_PATTERN=""
case "$CI_OUT" in
	"$CI_PROJECT"/*)
		CI_OUT_REL_PATH="${CI_OUT#$CI_PROJECT/}"
		CI_OUT_REL_PATTERN="./$CI_OUT_REL_PATH"
		;;
esac
CI_OUT_RES=""
[ -n "$CI_OUT_REL_PATH" ] && CI_OUT_RES="res://$CI_OUT_REL_PATH"

CI_RUN_NAME="$CI_COMMAND"

# Refuse a reserved .ci-lock destination before the engine version probe. This
# must run before ci_find_godot, which invokes the engine.
ci_early_namespace_guard "$CI_COMMAND" "$@" || exit "$?"

# `labs` writes a per-lab override.cfg into the project it runs, so on the
# real checkout an interrupted run could leave one behind. Refuse --in-place
# before the runner writes into any project or probes the engine (the --out
# directory may already exist by then).
if [ "$CI_COMMAND" = labs ] && [ "$CI_IN_PLACE" -eq 1 ]; then
	ci_die "labs: --in-place is refused: the lab runner writes a per-lab override.cfg into the project it runs, so it only runs on a scratch copy"
fi

# Engine discovery is lazy. `verify-engine` and `pin` only read pinned data and
# hash local files, so they must work on a host with no Godot installed at all --
# exactly the state of a clean CI runner before the pinned editor has been
# downloaded and verified. Resolving the engine eagerly would make those
# commands unusable at the point they are needed.
CI_NEEDS_GODOT=1
case "$CI_COMMAND" in
	verify-engine | verify-templates | install-templates | pin) CI_NEEDS_GODOT=0 ;;
esac
if [ "$CI_NEEDS_GODOT" -eq 1 ]; then
	ci_find_godot || exit "$?"
fi
ci_pin_load || exit "$?"
ci_init_logs
ci_init_report

# ---------------------------------------------------------------------------
# Shared helpers used by the commands
# ---------------------------------------------------------------------------

# ci_prepared_copy : returns a usable scratch copy in $CI_PROJECT_COPY.
ci_prepared_copy() {
	if [ "$CI_IN_PLACE" -eq 1 ]; then
		CI_PROJECT_COPY="$CI_PROJECT"
		ci_warn "--in-place: the engine will write $CI_PROJECT/.godot/ (the shared import cache)"
		return "$CI_OK"
	fi
	# ci_prepare_copy owns the reuse decision, including refusing a stale copy of
	# the tooling itself.
	ci_prepare_copy
}

# ci_res_path <abs file> : res:// path for an engine argument. Accepts a path
# inside the scratch copy or inside the project (the copy mirrors the project);
# anything else is passed through unchanged, which the engine also accepts.
ci_res_path() {
	case "$1" in
		"$CI_PROJECT_COPY"/*) printf 'res://%s\n' "${1#$CI_PROJECT_COPY/}" ;;
		"$CI_PROJECT"/*) printf 'res://%s\n' "${1#$CI_PROJECT/}" ;;
		*) printf '%s\n' "$1" ;;
	esac
}

# ---------------------------------------------------------------------------
# verify-engine : verify a downloaded release artifact against the pinned
# publisher digest BEFORE it is extracted or executed (PLAN.md M0.1: "Pin Godot
# 4.7.2 Standard ... with checksums. Verify before installation").
#
# This command deliberately resolves no engine: a clean CI runner has none yet,
# and verifying the download is what makes it safe to install one.
#
# Exit codes: 0 = every requested digest matched, 1 = a mismatch or an
# unrecorded pin, 2 = the command could not run.
# ---------------------------------------------------------------------------
cmd_verify_engine() {
	_archive=""
	_binary=""
	while [ $# -gt 0 ]; do
		case "$1" in
			--archive)
				[ $# -ge 2 ] || ci_die "verify-engine: --archive needs a file"
				_archive="$2"
				shift 2
				;;
			--archive=*) _archive="${1#--archive=}"; shift ;;
			--binary)
				[ $# -ge 2 ] || ci_die "verify-engine: --binary needs a file"
				_binary="$2"
				shift 2
				;;
			--binary=*) _binary="${1#--binary=}"; shift ;;
			*) ci_die "verify-engine: unknown option $1" ;;
		esac
	done
	if [ -z "$_archive" ] && [ -z "$_binary" ]; then
		ci_die "verify-engine: give --archive <file> and/or --binary <file>"
	fi

	_rc="$CI_OK"
	ci_step "verify-engine: pinned release artifacts"
	ci_info "pin source:  $CI_PIN_SOURCE"
	ci_info "release tag: $CI_PIN_TAG"
	ci_info "archive url: ${CI_PIN_RELEASE_URL:-not recorded}"
	ci_info "checksums:  ${CI_PIN_RELEASE_CHECKSUMS_URL:-not recorded}"

	if [ -z "$(ci_sha512_tool)" ]; then
		ci_fail "no sha512 utility on PATH (need shasum or sha512sum); the publisher's digest cannot be checked, so the artifact is refused"
		return "$CI_FAIL"
	fi

	if [ -n "$_archive" ]; then
		if [ ! -f "$_archive" ]; then
			ci_fail "verify-engine: archive does not exist: $_archive"
			return "$CI_FAIL"
		fi
		ci_info "archive:     $_archive ($(wc -c <"$_archive" 2>/dev/null | tr -d ' ') bytes)"
		# The publisher publishes SHA-512, so compare with SHA-512: a re-derived
		# digest is not the publisher's expectation.
		ci_verify_digest "editor archive sha512" "$_archive" "$CI_PIN_RELEASE_SHA512" sha512 || _rc="$CI_FAIL"
		if [ -n "$CI_PIN_RELEASE_SHA256" ]; then
			ci_verify_digest "editor archive sha256" "$_archive" "$CI_PIN_RELEASE_SHA256" sha256 || _rc="$CI_FAIL"
		else
			ci_warn "editor archive sha256: not pinned; the publisher sha512 above is the authoritative check"
		fi
		if [ "$_rc" -eq 0 ]; then
			ci_ok "the archive may be extracted"
		else
			ci_fail "DO NOT extract or run this archive: it does not match the pinned digest"
		fi
	fi

	if [ -n "$_binary" ]; then
		if [ ! -f "$_binary" ]; then
			ci_fail "verify-engine: binary does not exist: $_binary"
			return "$CI_FAIL"
		fi
		ci_info "binary:      $_binary ($(wc -c <"$_binary" 2>/dev/null | tr -d ' ') bytes)"
		# A locally observed digest of the single member of the verified archive.
		# It is a second, cheap check that extraction produced the expected
		# binary; the publisher's sha512 of the archive is the authority.
		if [ -n "$CI_PIN_RELEASE_BINARY_SHA256" ]; then
			ci_verify_digest "editor binary sha256" "$_binary" "$CI_PIN_RELEASE_BINARY_SHA256" sha256 || _rc="$CI_FAIL"
		else
			ci_warn "editor binary sha256: not pinned; the archive sha512 is the authoritative check"
		fi
		if [ "$_rc" -eq 0 ]; then
			ci_ok "the binary may be executed"
		else
			ci_fail "DO NOT execute this binary: it does not match the pinned digest"
		fi
	fi

	ci_report "verify-engine result=$([ "$_rc" -eq 0 ] && printf pass || printf fail) archive=${_archive:-none} binary=${_binary:-none}"
	[ "$_rc" -eq 0 ] && ci_ok "verify-engine: PASS" || ci_fail "verify-engine: FAIL"
	return "$_rc"
}

# ---------------------------------------------------------------------------
# verify-templates : verify the export-template archive BEFORE extraction, and
# an installed template tree (M0.1; Opus recheck finding E1).
#
# The hosted export-preparation job used to install no templates at all, so
# `export --check` could not pass on a fresh runner and the obvious workaround
# (GODOT_TEMPLATES_DIR) would have turned a red check green while the build
# still failed. This command closes both halves: the archive is compared against
# the publisher's pinned SHA-512 before anything is unpacked, and the installed
# tree is checked where the engine actually reads it.
#
# Like verify-engine, it resolves no engine: it hashes files and reads the pin.
#
# Exit codes: 0 = every requested check matched, 1 = a mismatch or an
# unrecorded pin, 2 = the command could not run.
# ---------------------------------------------------------------------------
cmd_verify_templates() {
	_archive=""
	_dir=""
	_mode="release"
	while [ $# -gt 0 ]; do
		case "$1" in
			--archive)
				[ $# -ge 2 ] || ci_die "verify-templates: --archive needs a file"
				_archive="$2"
				shift 2
				;;
			--archive=*) _archive="${1#--archive=}"; shift ;;
			--dir)
				[ $# -ge 2 ] || ci_die "verify-templates: --dir needs a directory"
				_dir="$2"
				shift 2
				;;
			--dir=*) _dir="${1#--dir=}"; shift ;;
			--mode)
				[ $# -ge 2 ] || ci_die "verify-templates: --mode needs debug or release"
				_mode="$2"
				shift 2
				;;
			--mode=*) _mode="${1#--mode=}"; shift ;;
			*) ci_die "verify-templates: unknown option $1" ;;
		esac
	done
	case "$_mode" in
		debug | release) : ;;
		*) ci_die "verify-templates: --mode must be debug or release (got '$_mode')" ;;
	esac
	if [ -z "$_archive" ] && [ -z "$_dir" ]; then
		ci_die "verify-templates: give --archive <file> and/or --dir <dir>"
	fi

	_rc="$CI_OK"
	ci_step "verify-templates: pinned export templates"
	ci_info "pin source:     $CI_PIN_SOURCE"
	ci_info "pinned tag:     $CI_PIN_TAG"
	ci_info "templates url:  ${CI_PIN_TEMPLATES_URL:-not recorded}"
	ci_info "checksums url:  ${CI_PIN_RELEASE_CHECKSUMS_URL:-not recorded}"

	if [ -z "$(ci_sha512_tool)" ]; then
		ci_fail "no sha512 utility on PATH (need shasum or sha512sum); the publisher's digest cannot be checked, so the artifact is refused"
		return "$CI_FAIL"
	fi

	if [ -n "$_archive" ]; then
		if [ ! -f "$_archive" ]; then
			ci_fail "verify-templates: archive does not exist: $_archive"
			return "$CI_FAIL"
		fi
		ci_info "archive:        $_archive ($(wc -c <"$_archive" 2>/dev/null | tr -d ' ') bytes)"
		# The publisher publishes SHA-512, so compare with SHA-512.
		ci_verify_digest "export templates archive sha512" "$_archive" "$CI_PIN_TEMPLATES_SHA512" sha512 || _rc="$CI_FAIL"
		if [ "$_rc" -eq 0 ]; then
			ci_ok "the template archive may be extracted"
		else
			ci_fail "DO NOT extract or install this template archive: it does not match the pinned digest"
		fi
	fi

	if [ -n "$_dir" ]; then
		_tver="${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable"
		if [ ! -d "$_dir/$_tver" ]; then
			ci_fail "verify-templates: no $_tver directory in $_dir (the engine reads $_dir/$_tver)"
			_rc="$CI_FAIL"
		else
			_vtxt="$(head -n 1 "$_dir/$_tver/version.txt" 2>/dev/null)"
			if [ "$_vtxt" = "$_tver" ]; then
				ci_ok "installed templates: version.txt reports $_tver in $_dir"
			else
				ci_fail "installed templates: version.txt reports '$_vtxt' in $_dir/$_tver (expected $_tver)"
				_rc="$CI_FAIL"
			fi
			ci_export_templates_check "$_dir" "$_mode" "$CI_PROJECT/export_presets.cfg" || _rc="$CI_FAIL"
		fi
	fi

	ci_report "verify-templates result=$([ "$_rc" -eq 0 ] && printf pass || printf fail) archive=${_archive:-none} dir=${_dir:-none} mode=$_mode"
	[ "$_rc" -eq 0 ] && ci_ok "verify-templates: PASS" || ci_fail "verify-templates: FAIL"
	return "$_rc"
}

# ---------------------------------------------------------------------------
# install-templates : verify the export-template archive against the pinned
# publisher digest BEFORE extraction, then install the payload where the engine
# reads it (coordinator follow-up).
#
# The official Godot build-release.sh packages the template files under a
# top-level templates/ directory inside the .tpz:
#     templates/version.txt, templates/linux_release.x86_64, ...
# There is no <version>.stable/ directory in the archive, so searching the
# extracted tree for one fails on the publisher's own artifact. This command
# locates the payload by its version.txt instead, validates that the version
# matches the pin BEFORE anything is moved, and requires the staged tree to
# satisfy this project's presets before it replaces <dest>/<version>.stable.
#
# `--dest` is the engine's export_templates root (on GitHub Linux,
# $HOME/.local/share/godot/export_templates); the installed tree is
# <dest>/<major>.<minor>.<patch>.stable. An existing target directory is
# REFUSED, never deleted or replaced silently: this command must not be able to
# destroy an installed template tree. Remove the existing directory explicitly
# if a reinstall is intended (a fresh hosted runner has none).
#
# Like verify-engine/verify-templates, it resolves no engine.
#
# Exit codes: 0 = installed and verified, 1 = mismatch/refused, 2 = unusable.
# ---------------------------------------------------------------------------
cmd_install_templates() {
	_archive=""
	_dest=""
	_mode="release"
	while [ $# -gt 0 ]; do
		case "$1" in
			--archive)
				[ $# -ge 2 ] || ci_die "install-templates: --archive needs a file"
				_archive="$2"
				shift 2
				;;
			--archive=*) _archive="${1#--archive=}"; shift ;;
			--dest)
				[ $# -ge 2 ] || ci_die "install-templates: --dest needs a directory"
				_dest="$2"
				shift 2
				;;
			--dest=*) _dest="${1#--dest=}"; shift ;;
			--mode)
				[ $# -ge 2 ] || ci_die "install-templates: --mode needs debug or release"
				_mode="$2"
				shift 2
				;;
			--mode=*) _mode="${1#--mode=}"; shift ;;
			*) ci_die "install-templates: unknown option $1" ;;
		esac
	done
	case "$_mode" in
		debug | release) : ;;
		*) ci_die "install-templates: --mode must be debug or release (got '$_mode')" ;;
	esac
	if [ -z "$_archive" ] || [ -z "$_dest" ]; then
		ci_die "install-templates: give --archive <file> and --dest <dir>"
	fi

	_tver="${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable"
	ci_step "install-templates: pinned export templates"
	ci_info "pin source:    $CI_PIN_SOURCE"
	ci_info "pinned tag:    $CI_PIN_TAG"
	ci_info "templates url: ${CI_PIN_TEMPLATES_URL:-not recorded}"
	ci_info "destination:   $_dest/$_tver"

	if [ -z "$(ci_sha512_tool)" ]; then
		ci_fail "no sha512 utility on PATH (need shasum or sha512sum); the publisher's digest cannot be checked, so the artifact is refused"
		return "$CI_FAIL"
	fi
	if [ ! -f "$_archive" ]; then
		ci_fail "install-templates: archive does not exist: $_archive"
		return "$CI_FAIL"
	fi

	# PLAN.md M0.1: verify before installation. Nothing is extracted unless the
	# archive is the publisher's pinned bytes.
	ci_info "archive:       $_archive ($(wc -c <"$_archive" | tr -d ' ') bytes)"
	if ! ci_verify_digest "export templates archive sha512" "$_archive" "$CI_PIN_TEMPLATES_SHA512" sha512; then
		ci_fail "DO NOT extract or install this template archive: it does not match the pinned digest"
		return "$CI_FAIL"
	fi
	ci_ok "the archive matches the pinned digest and may be extracted"

	_stage="$(mktemp -d "$CI_OUT/templates-stage.XXXXXX" 2>/dev/null)" || {
		ci_fail "install-templates: cannot create a staging directory under $CI_OUT"
		return "$CI_FAIL"
	}
	trap 'rm -rf "$_stage"' EXIT INT TERM

	mkdir -p "$_dest" || {
		ci_fail "install-templates: cannot create destination: $_dest"
		return "$CI_FAIL"
	}

	if ! unzip -q "$_archive" -d "$_stage"; then
		ci_fail "install-templates: unzip failed for $_archive"
		return "$CI_FAIL"
	fi

	# The publisher's archive carries templates/<files> at its root. Find the
	# payload by version.txt rather than assuming a directory named after the
	# version, while still accepting a self-named legacy layout.
	_payload=""
	if [ -f "$_stage/templates/version.txt" ]; then
		_payload="$_stage/templates"
	else
		_candidates="$(find "$_stage" -maxdepth 3 -type f -name version.txt 2>/dev/null | sort)"
		_n="$(printf '%s\n' "$_candidates" | grep -c . || true)"
		if [ "$_n" = "1" ]; then
			_payload="$(dirname "$_candidates")"
		elif [ "$_n" -gt 1 ]; then
			ci_fail "install-templates: the archive contains $_n version.txt files; cannot choose the template payload"
			printf '%s\n' "$_candidates" | sed 's/^/    /' >&2
			return "$CI_FAIL"
		fi
	fi
	if [ -z "$_payload" ] || [ ! -f "$_payload/version.txt" ]; then
		ci_fail "install-templates: the verified archive contains no template payload (expected templates/version.txt)"
		return "$CI_FAIL"
	fi

	# Validate the version BEFORE anything is placed: a payload for another
	# engine version must never reach the engine's directory.
	_vtxt="$(head -n 1 "$_payload/version.txt" 2>/dev/null)"
	if [ "$_vtxt" != "$_tver" ]; then
		ci_fail "install-templates: refusing to install: version.txt reports '$_vtxt' (expected $_tver)"
		return "$CI_FAIL"
	fi
	ci_ok "staged templates: version.txt reports $_tver"

	# Verify the staged tree against this project's presets before it replaces
	# anything in the destination. ci_export_templates_check expects the tree at
	# <root>/<version>.stable, so stage it under that name first.
	_check_root="$_stage/install"
	mkdir -p "$_check_root" || {
		ci_fail "install-templates: cannot create the staging root $_check_root"
		return "$CI_FAIL"
	}
	if ! mv "$_payload" "$_check_root/$_tver"; then
		ci_fail "install-templates: could not stage the payload at $_check_root/$_tver"
		return "$CI_FAIL"
	fi
	if ! ci_export_templates_check "$_check_root" "$_mode" "$CI_PROJECT/export_presets.cfg"; then
		ci_fail "install-templates: refusing to install: the staged templates do not satisfy the project's export presets"
		return "$CI_FAIL"
	fi

	# Destination policy: never mutate an existing installed tree. A fresh
	# hosted runner has no <dest>/<version>.stable; on a persistent host the
	# operator removes it explicitly before reinstalling. This check runs after
	# archive, payload, and template validation, immediately before the move.
	# It is not a race-free transaction with another installer.
	if [ -e "$_dest/$_tver" ] || [ -L "$_dest/$_tver" ]; then
		ci_fail "install-templates: $_dest/$_tver already exists; refusing to replace an installed template tree (remove it explicitly if a reinstall is intended)"
		return "$CI_FAIL"
	fi

	if ! mv "$_check_root/$_tver" "$_dest/$_tver"; then
		ci_fail "install-templates: could not install the verified templates into $_dest/$_tver"
		return "$CI_FAIL"
	fi

	ci_ok "installed templates: $_dest/$_tver"
	ci_report "install-templates result=pass dest=$_dest tver=$_tver mode=$_mode archive=$_archive"
	ci_ok "install-templates: PASS"
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# pin : print the pinned engine facts as key=value lines, so a workflow or a
# reviewer reads one source of truth instead of a second copy of the digests.
# ---------------------------------------------------------------------------
cmd_pin() {
	while [ $# -gt 0 ]; do
		case "$1" in
			--field)
				[ $# -ge 2 ] || ci_die "pin: --field needs a name"
				ci_pin_field "$2"
				return "$?"
				;;
			--field=*) ci_pin_field "${1#--field=}"; return "$?" ;;
			*) ci_die "pin: unknown option $1" ;;
		esac
	done
	printf 'source=%s\n' "$CI_PIN_SOURCE"
	printf 'tag=%s\n' "$CI_PIN_TAG"
	printf 'version=%s.%s.%s\n' "$CI_PIN_MAJOR" "$CI_PIN_MINOR" "$CI_PIN_PATCH"
	printf 'version_string=%s\n' "$CI_PIN_VERSION_STRING"
	printf 'upstream_verified=%s\n' "${CI_PIN_UPSTREAM_VERIFIED:-no}"
	printf 'release_archive_url=%s\n' "$CI_PIN_RELEASE_URL"
	printf 'release_checksums_url=%s\n' "$CI_PIN_RELEASE_CHECKSUMS_URL"
	printf 'release_archive_sha512=%s\n' "$CI_PIN_RELEASE_SHA512"
	printf 'release_archive_sha256=%s\n' "$CI_PIN_RELEASE_SHA256"
	printf 'release_binary_sha256=%s\n' "$CI_PIN_RELEASE_BINARY_SHA256"
	printf 'templates_url=%s\n' "$CI_PIN_TEMPLATES_URL"
	printf 'templates_archive_sha512=%s\n' "$CI_PIN_TEMPLATES_SHA512"
	return "$CI_OK"
}

# ci_pin_field <name> : print one pinned fact. A digest field that is not
# recorded fails instead of printing an empty line, so a caller can never verify
# against nothing.
ci_pin_field() {
	_field="$1"
	_value=""
	_digest=0
	case "$_field" in
		source) _value="$CI_PIN_SOURCE" ;;
		tag) _value="$CI_PIN_TAG" ;;
		version) _value="${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}" ;;
		version_string) _value="$CI_PIN_VERSION_STRING" ;;
		upstream_verified) _value="${CI_PIN_UPSTREAM_VERIFIED:-no}" ;;
		release_archive_url) _value="$CI_PIN_RELEASE_URL" ;;
		release_checksums_url) _value="$CI_PIN_RELEASE_CHECKSUMS_URL" ;;
		release_archive_sha512) _value="$CI_PIN_RELEASE_SHA512"; _digest=1 ;;
		release_archive_sha256) _value="$CI_PIN_RELEASE_SHA256"; _digest=1 ;;
		release_binary_sha256) _value="$CI_PIN_RELEASE_BINARY_SHA256"; _digest=1 ;;
		templates_url) _value="$CI_PIN_TEMPLATES_URL" ;;
		templates_archive_sha512) _value="$CI_PIN_TEMPLATES_SHA512"; _digest=1 ;;
		*)
			ci_fail "pin: unknown field '$_field'"
			return "$CI_USAGE"
			;;
	esac
	if [ "$_digest" -eq 1 ] && [ -z "$_value" ]; then
		ci_fail "pin: field '$_field' is not recorded in $CI_PIN_SOURCE"
		return "$CI_FAIL"
	fi
	printf '%s\n' "$_value"
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# doctor
# ---------------------------------------------------------------------------
cmd_doctor() {
	_display=0
	while [ $# -gt 0 ]; do
		case "$1" in
			--display) _display=1 ;;
			*) ci_die "doctor: unknown option $1" ;;
		esac
		shift
	done

	ci_step "environment report"
	ci_info "project:        $CI_PROJECT"
	ci_info "tooling:        $CI_TOOLS_DIR"
	ci_info "output:         $CI_OUT (local scratch, gitignored)"
	ci_info "engine binary:  $GODOT_BIN"
	ci_info "engine version: $GODOT_VERSION_FULL"
	ci_info "engine sha256:  $(ci_sha256 "$GODOT_BIN")"
	ci_info "shell:          $0 (pid $$)"
	ci_info "os:             $(uname -s) $(uname -r) $(uname -m)"
	ci_info "cpu count:      $( (command -v nproc >/dev/null 2>&1 && nproc) || sysctl -n hw.ncpu 2>/dev/null || printf 'unknown')"
	ci_info "templates:      $(ci_templates_engine_dir || printf 'not determined')"

	_rc="$CI_OK"
	ci_check_engine_pin || _rc="$CI_FAIL"

	ci_prepared_copy || return "$CI_FAIL"

	ci_step "engine runtime report"
	if [ "$_display" -eq 1 ]; then
		ci_info "running with a real display driver (no --headless)"
		ci_run_godot env --path "$CI_PROJECT_COPY" --script "res://tools/ci/scripts/environment_report.gd"
	else
		ci_run_godot env --headless --path "$CI_PROJECT_COPY" --script "res://tools/ci/scripts/environment_report.gd"
	fi
	sed 's/^/    /' "$CI_LAST_LOG"
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "environment report exited $CI_LAST_EXIT"
		_rc="$CI_FAIL"
	fi
	ci_log_gate "$CI_LAST_LOG" || _rc="$CI_FAIL"

	if [ "$_display" -eq 0 ]; then
		ci_warn "headless report only: display/audio drivers are dummies and input devices cannot be enumerated. Re-run 'ci.sh doctor --display' on a machine with a display for the real GPU, renderer and controllers (PLAN.md M0.6)."
	fi

	ci_report "doctor engine=$GODOT_VERSION_FULL result=$([ "$_rc" -eq 0 ] && printf pass || printf fail)"
	[ "$_rc" -eq 0 ] && ci_ok "doctor: PASS" || ci_fail "doctor: FAIL"
	return "$_rc"
}

# ---------------------------------------------------------------------------
# import
# ---------------------------------------------------------------------------
cmd_import() {
	while [ $# -gt 0 ]; do
		case "$1" in
			--in-place) CI_IN_PLACE=1 ;;
			*) ci_die "import: unknown option $1" ;;
		esac
		shift
	done

	ci_prepared_copy || return "$CI_FAIL"
	_target="$CI_PROJECT_COPY"

	ci_step "import: headless resource import"
	ci_info "target: $_target"
	if [ "$_target" = "$CI_PROJECT" ]; then
		ci_warn "importing the project in place; this writes $CI_PROJECT/.godot/"
	fi
	ci_run_godot import --headless --path "$_target" --import
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "import exited $CI_LAST_EXIT"
		ci_log_error_lines "$CI_LAST_LOG" | sed 's/^/    /'
		ci_report "import result=fail exit=$CI_LAST_EXIT"
		return "$CI_FAIL"
	fi
	ci_log_gate "$CI_LAST_LOG" || {
		ci_report "import result=fail reason=engine-errors"
		return "$CI_FAIL"
	}
	[ -d "$_target/.godot" ] || {
		ci_fail "import produced no .godot/ cache in $_target"
		ci_report "import result=fail reason=no-cache"
		return "$CI_FAIL"
	}
	ci_ok "import: PASS (cache written to $_target/.godot, shared checkout untouched)"
	ci_report "import result=pass target=$_target"
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# validate
# ---------------------------------------------------------------------------
cmd_validate() {
	_rc="$CI_OK"

	ci_step "validate: engine pin"
	ci_check_engine_pin || _rc="$CI_FAIL"

	ci_prepared_copy || return "$CI_FAIL"

	ci_step "validate: project settings"
	ci_run_godot settings --headless --path "$CI_PROJECT_COPY" \
		--script "res://tools/ci/scripts/check_settings.gd" -- "${CI_PIN_MAJOR}.${CI_PIN_MINOR}"
	_settings_out="$(grep -E '^\[ci-settings\] (key=|summary)' "$CI_LAST_LOG" 2>/dev/null)"
	[ -n "$_settings_out" ] && printf '%s\n' "$_settings_out" | sed 's/^/    /'
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "project settings check failed (exit $CI_LAST_EXIT)"
		_rc="$CI_FAIL"
	else
		ci_ok "project settings check passed"
	fi
	ci_log_gate "$CI_LAST_LOG" || _rc="$CI_FAIL"

	ci_step "validate: resource and script scan"
	_scan_args=""
	[ -n "$CI_OUT_RES" ] && _scan_args="$CI_OUT_RES"
	ci_run_godot scan --headless --path "$CI_PROJECT_COPY" \
		--script "res://tools/ci/scripts/scan_project.gd" -- $_scan_args
	_scan_out="$(grep -E '^\[ci-scan\] (kind=|summary|RESULT)' "$CI_LAST_LOG" 2>/dev/null)"
	[ -n "$_scan_out" ] && printf '%s\n' "$_scan_out" | sed 's/^/    /'
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "resource/script scan failed (exit $CI_LAST_EXIT)"
		_rc="$CI_FAIL"
	else
		ci_ok "resource/script scan passed"
	fi
	ci_log_gate "$CI_LAST_LOG" || _rc="$CI_FAIL"

	# Every engine run above is also gated on its captured log (ci_log_gate): the
	# pinned engine exits 0 even when a script fails to compile or a resource is
	# missing, so the exit code alone would falsely pass.

	ci_step "validate: tooling self-check"
	ci_tooling_selfcheck || _rc="$CI_FAIL"

	ci_step "validate: tooling self-test"
	ci_tooling_selftest || _rc="$CI_FAIL"

	ci_step "validate: content-contract inventory"
	ci_contract_inventory || _rc="$CI_FAIL"

	ci_report "validate result=$([ "$_rc" -eq 0 ] && printf pass || printf fail)"
	[ "$_rc" -eq 0 ] && ci_ok "validate: PASS" || ci_fail "validate: FAIL"
	return "$_rc"
}

ci_tooling_selfcheck() {
	# Scoped result variable: a plain _rc here would clobber the caller's.
	_self_rc="$CI_OK"
	for _f in "$CI_TOOLS_DIR/ci.sh" "$CI_TOOLS_DIR/lib/common.sh" \
		"$CI_TOOLS_DIR/scripts/runtime_error_gate.sh" \
		"$CI_TOOLS_DIR/scripts/warning_watch.sh"; do
		if [ -x "$_f" ]; then
			ci_ok "executable: $(ci_relpath "$_f")"
		else
			ci_fail "not executable: $(ci_relpath "$_f")"
			_self_rc="$CI_FAIL"
		fi
	done
	for _f in "$CI_TOOLS_DIR/scripts/"*.gd "$CI_TOOLS_DIR/pin/engine.txt" "$CI_TOOLS_DIR/contracts.list" \
		"$CI_TOOLS_DIR/labs.list" "$CI_TOOLS_DIR/warnings.allow" "$CI_TOOLS_DIR/tests/run_tests.sh"; do
		if [ -f "$_f" ]; then
			ci_ok "present: $(ci_relpath "$_f")"
		else
			ci_fail "missing tooling file: $(ci_relpath "$_f")"
			_self_rc="$CI_FAIL"
		fi
	done
	# The scratch output directory must never be committed. It keeps itself
	# ignored with a tracked .gitignore sentinel; that exact sentinel is the
	# intended exception (tools/ci/out/.gitignore is deliberately in the index),
	# while every other tracked path there is build output and fails. Exempting
	# the whole directory or every dotfile would defeat the check.
	if [ -n "$CI_OUT_REL_PATH" ] && command -v git >/dev/null 2>&1 &&
		{ [ -d "$CI_PROJECT/.git" ] || [ -f "$CI_PROJECT/.git" ]; }; then
		# Fail closed: the helper returns git ls-files' real status, so an
		# unreadable or truncated index fails here instead of looking like an
		# empty path list (Sol recheck 8c6c928).
		_tracked_list="$(ci_tracked_output_paths "$CI_PROJECT" "$CI_OUT_REL_PATH")"
		_tracked_rc=$?
		if [ "$_tracked_rc" -ne 0 ]; then
			ci_fail "tracked-output check: could not list tracked paths under $CI_OUT_REL_PATH (git exited $_tracked_rc); refusing to report it clean"
			_self_rc="$CI_FAIL"
		else
			_tracked="$(printf '%s\n' "$_tracked_list" | ci_count_lines)"
			if [ "$_tracked" = "0" ]; then
				ci_ok "no tracked build output under $CI_OUT_REL_PATH (its own .gitignore sentinel is the intended exception)"
			else
				ci_fail "$_tracked tracked file(s) under $CI_OUT_REL_PATH - build output must not be committed:"
				printf '%s\n' "$_tracked_list" | sed 's/^/    /'
				_self_rc="$CI_FAIL"
			fi
		fi
	fi
	# The deliberate-failure probe must exist; test depends on it.
	[ -f "$CI_TOOLS_DIR/scripts/expect_failure_probe.gd" ] || _self_rc="$CI_FAIL"
	return "$_self_rc"
}

# Content-contract inventory. This is deliberately an inventory, not a
# validation: it validates no content and claims none. The T09 course-contract
# checks run as registry labs (`labs`) and standard-library contract suites;
# T15 is not validated here. Entries marked `required` in contracts.list must
# exist; entries marked `pending` are reported and only enforced with
# --strict-contracts.
ci_contract_inventory() {
	# NOTE: deliberately not named _rc; a caller's _rc must survive this call.
	_inv_rc="$CI_OK"
	_list="$CI_TOOLS_DIR/contracts.list"
	[ -f "$_list" ] || {
		ci_fail "missing contracts list: $_list"
		return "$CI_FAIL"
	}
	while IFS='|' read -r _status _path _milestone _note; do
		case "$_status" in
			''|\#*) continue ;;
		esac
		if [ -e "$CI_PROJECT/$_path" ]; then
			ci_ok "present:  $_path ($_milestone) - $_note"
		else
			case "$_status" in
				required)
					ci_fail "absent:   $_path ($_milestone) - $_note"
					_inv_rc="$CI_FAIL"
					;;
				pending)
					if [ "$CI_STRICT_CONTRACTS" -eq 1 ]; then
						ci_fail "absent (strict): $_path ($_milestone) - $_note"
						_inv_rc="$CI_FAIL"
					else
						ci_warn "absent:   $_path ($_milestone) - $_note"
					fi
					;;
				*)
					ci_note "optional absent: $_path ($_milestone) - $_note"
					;;
			esac
		fi
	done <"$_list"
	ci_note "inventory only: this check validates no content (T09 course-contract checks run as registry labs and contract suites; T15 is not validated here)."
	ci_report "contracts result=$([ "$_inv_rc" -eq 0 ] && printf pass || printf fail) strict=$CI_STRICT_CONTRACTS"
	return "$_inv_rc"
}

# ---------------------------------------------------------------------------
# test
# ---------------------------------------------------------------------------
CI_TEST_LIST=""
CI_TEST_RUN=0
CI_TEST_PASS=0
CI_TEST_FAIL=0
# Engine WARNING lines seen across the discovered checks: total, and how many of
# them are not in tools/ci/warnings.allow. Both are reported, so a run that
# printed warnings is never reported as an unqualified pass (Opus recheck
# finding R7') and a warning the project has accepted is visibly accepted
# rather than quietly dropped.
CI_TEST_WARN=0
CI_TEST_WARN_UNEXPECTED=0

cmd_test() {
	_list_only=0
	_require=0
	_filter=""
	while [ $# -gt 0 ]; do
		case "$1" in
			--list) _list_only=1 ;;
			--require-tests) _require=1 ;;
			--filter)
				[ $# -ge 2 ] || ci_die "--filter needs a substring"
				_filter="$2"
				shift
				;;
			--filter=*) _filter="${1#--filter=}" ;;
			*) ci_die "test: unknown option $1" ;;
		esac
		shift
	done

	ci_prepared_copy || return "$CI_FAIL"
	ci_discover_tests "$_filter"

	if [ "$_list_only" -eq 1 ]; then
		ci_step "discovered headless checks"
		if [ -z "$CI_TEST_LIST" ]; then
			ci_warn "no test scripts discovered"
		else
			printf '%s\n' "$CI_TEST_LIST" | while IFS= read -r _t; do
				[ -n "$_t" ] && ci_note "$(ci_res_path "$_t")"
			done
		fi
		return "$CI_OK"
	fi

	if [ -z "$CI_TEST_LIST" ]; then
		if [ "$_require" -eq 1 ]; then
			ci_fail "no test scripts discovered and --require-tests was given"
			ci_report "test result=fail reason=no-tests"
			return "$CI_FAIL"
		fi
		ci_warn "no test scripts discovered under tests/ or tools/smoke/ (PLAN.md M0.4 is not satisfied by this run)"
	fi

	ci_step "running headless checks"
	while IFS= read -r _test; do
		[ -n "$_test" ] || continue
		ci_run_one_test "$_test"
	done <<EOF
$CI_TEST_LIST
EOF

	ci_step "exit-code proof (PLAN.md M0.4)"
	ci_exit_code_proof

	if [ "$CI_TEST_WARN" -gt 0 ]; then
		if [ "$CI_STRICT_WARNINGS" -eq 1 ]; then
			ci_warn "$CI_TEST_WARN engine warning line(s) across $CI_TEST_RUN check(s), $CI_TEST_WARN_UNEXPECTED of them not accepted in $CI_WARNINGS_ALLOW; strict warnings are on, so an unaccepted warning failed its check (see the per-check lines above)"
		else
			ci_warn "$CI_TEST_WARN engine warning line(s) across $CI_TEST_RUN check(s), $CI_TEST_WARN_UNEXPECTED of them not accepted in $CI_WARNINGS_ALLOW; surfaced, not fatal (use --strict-warnings to fail on unexpected ones)"
		fi
	fi
	ci_report "test result=$([ "$CI_TEST_FAIL" -eq 0 ] && [ "$CI_TEST_RUN" -gt 0 ] && printf pass || printf fail) run=$CI_TEST_RUN pass=$CI_TEST_PASS fail=$CI_TEST_FAIL warnings=$CI_TEST_WARN unexpected_warnings=$CI_TEST_WARN_UNEXPECTED strict_warnings=$CI_STRICT_WARNINGS"
	if [ "$CI_TEST_FAIL" -gt 0 ]; then
		ci_fail "test: FAIL ($CI_TEST_FAIL of $CI_TEST_RUN check(s) failed)"
		return "$CI_FAIL"
	fi
	if [ "$CI_TEST_RUN" -eq 0 ]; then
		ci_warn "test: nothing was run"
		return "$CI_FAIL"
	fi
	ci_ok "test: PASS ($CI_TEST_RUN check(s))"
	return "$CI_OK"
}

ci_discover_tests() {
	_filter="$1"
	CI_TEST_LIST=""
	_list_file="$CI_OUT/test-list.txt"
	: >"$_list_file"
	for _root in "$CI_PROJECT/tests" "$CI_PROJECT/tools/smoke"; do
		[ -d "$_root" ] || continue
		find "$_root" -type f -name '*.gd' 2>/dev/null >>"$_list_file"
	done
	# Deterministic order; skip the tooling's own scratch directory.
	sort -u "$_list_file" 2>/dev/null | while IFS= read -r _f; do
		[ -n "$_f" ] || continue
		case "$_f" in
			"$CI_OUT"/*) continue ;;
		esac
		printf '%s\n' "$_f"
	done >"$_list_file.tmp" 2>/dev/null
	mv "$_list_file.tmp" "$_list_file" 2>/dev/null

	if [ -n "$_filter" ]; then
		grep -F "$_filter" "$_list_file" 2>/dev/null >"$_list_file.tmp" || : >"$_list_file.tmp"
		mv "$_list_file.tmp" "$_list_file" 2>/dev/null
	fi
	CI_TEST_LIST="$(cat "$_list_file" 2>/dev/null)"
}

# ci_run_one_test : run one discovered headless check and judge it.
#
# Three independent signals decide the verdict, because the pinned engine exits 0
# for a script that throws at runtime (Opus recheck finding N1):
#   1. the exit status;
#   2. the captured engine log, gated on error lines exactly as the supported
#      wrapper tools/smoke/run_boot_smoke.sh gates it;
#   3. unaccepted Jolt physics warnings in that log, which mean the physics
#      step ignored contacts or fell back to a slower allocator (finding R7').
#      The accepted job-system wait is printed and counted as jolt_job_waits=.
# Signal 2 is what makes `ci.sh test` at least as strong as the wrapper: a
# runtime error in any boot script (a missing dictionary key, push_error(), ...)
# leaves the shell running, so the exit code alone reports a pass.
#
# Engine WARNING lines that do not name Jolt are surfaced and counted, never
# silent, and are fatal only with --strict-warnings (see ci_log_warning_gate).
# The exit-code proof is untouched: a deliberately failing check must still exit
# nonzero.
ci_run_one_test() {
	_test="$1"
	_res="$(ci_res_path "$_test")"
	_runner="script"
	_timeout="$CI_TIMEOUT_DEFAULT"
	# Optional per-test directives in the first lines of the script:
	#   ## ci-runner: script|scene
	#   ## ci-timeout: 60
	_directives="$(head -n 30 "$_test" 2>/dev/null | grep -E '^##[[:space:]]*ci-(runner|timeout):' || true)"
	if [ -n "$_directives" ]; then
		_v="$(printf '%s\n' "$_directives" | grep 'ci-runner:' | head -n 1 | sed 's/.*ci-runner:[[:space:]]*//')"
		[ -n "$_v" ] && _runner="$_v"
		_v="$(printf '%s\n' "$_directives" | grep 'ci-timeout:' | head -n 1 | sed 's/.*ci-timeout:[[:space:]]*//')"
		case "$_v" in
			'' | *[!0-9]*) : ;;
			*) _timeout="$_v" ;;
		esac
	fi

	CI_TEST_RUN=$((CI_TEST_RUN + 1))
	ci_step "check: $_res (runner=$_runner)"
	CI_RUN_TIMEOUT="$_timeout"
	case "$_runner" in
		script)
			ci_run_godot "test$CI_TEST_RUN" --headless --path "$CI_PROJECT_COPY" --script "$_res"
			;;
		scene)
			ci_run_godot "test$CI_TEST_RUN" --headless --path "$CI_PROJECT_COPY" --scene "$_res"
			;;
		*)
			ci_fail "unknown ci-runner '$_runner' in $_res"
			CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
			return "$CI_FAIL"
			;;
	esac
	CI_RUN_TIMEOUT=""

	# Signal 1: the exit status.
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "FAIL: $_res exited $CI_LAST_EXIT"
		ci_log_error_lines "$CI_LAST_LOG" | tail -n 20 | sed 's/^/    /'
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		ci_count_check_warnings "$CI_LAST_LOG"
		ci_report "check=$_res result=fail exit=$CI_LAST_EXIT errors=$(ci_log_error_count "$CI_LAST_LOG") warnings=$(ci_log_warning_count "$CI_LAST_LOG") unexpected_warnings=$(ci_log_unexpected_warning_count "$CI_LAST_LOG") jolt_warnings=$(ci_log_jolt_warning_count "$CI_LAST_LOG") jolt_job_waits=$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
		ci_log_warning_gate "$CI_LAST_LOG" "$_res" || CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		return "$CI_OK"
	fi

	# Signal 2: engine error lines in the captured log. The exit status was 0, so
	# this is the only remaining signal that the check really ran clean.
	_errs="$(ci_log_error_count "$CI_LAST_LOG")"
	if [ "$_errs" != "0" ]; then
		ci_fail "FAIL: $_res exited 0 but the engine reported $_errs error line(s); the check did not fail on a runtime error"
		ci_log_error_lines "$CI_LAST_LOG" | tail -n 20 | sed 's/^/    /'
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		ci_count_check_warnings "$CI_LAST_LOG"
		ci_report "check=$_res result=fail exit=0 reason=engine-errors errors=$_errs warnings=$(ci_log_warning_count "$CI_LAST_LOG") unexpected_warnings=$(ci_log_unexpected_warning_count "$CI_LAST_LOG") jolt_warnings=$(ci_log_jolt_warning_count "$CI_LAST_LOG") jolt_job_waits=$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
		ci_log_warning_gate "$CI_LAST_LOG" "$_res" || CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		return "$CI_OK"
	fi

	# Signal 3, before the pass is recorded: an unaccepted Jolt warning is a
	# physics result, not noise (see ci_log_jolt_warning_lines for the five
	# shapes the pinned engine emits), so it turns an exit-0 check into a
	# failure.
	_jolt="$(ci_log_jolt_warning_count "$CI_LAST_LOG")"
	if [ "$_jolt" != "0" ]; then
		ci_fail "FAIL: $_res reported $_jolt Jolt physics warning line(s); the engine ignores contacts or falls back to a slower allocator when these appear"
		ci_log_jolt_warning_lines "$CI_LAST_LOG" | sed 's/^/    /'
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		ci_count_check_warnings "$CI_LAST_LOG"
		ci_report "check=$_res result=fail exit=0 reason=jolt-warning errors=0 warnings=$(ci_log_warning_count "$CI_LAST_LOG") unexpected_warnings=$(ci_log_unexpected_warning_count "$CI_LAST_LOG") jolt_warnings=$_jolt jolt_job_waits=$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
		return "$CI_OK"
	fi

	# Signal 4, decided BEFORE the verdict is recorded. With --strict-warnings an
	# unaccepted warning is fatal, and Sol recheck finding 4 is that the pass was
	# recorded and counted first, so a strict failure left a passing per-check
	# record next to a failed stage. The gate also prints every warning line, so
	# the FAIL line that follows it still names the reason.
	if ! ci_log_warning_gate "$CI_LAST_LOG" "$_res"; then
		ci_fail "FAIL: $_res (strict warnings: an unaccepted engine warning is fatal)"
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		ci_count_check_warnings "$CI_LAST_LOG"
		ci_report "check=$_res result=fail exit=0 reason=strict-warnings errors=0 warnings=$(ci_log_warning_count "$CI_LAST_LOG") unexpected_warnings=$(ci_log_unexpected_warning_count "$CI_LAST_LOG") jolt_warnings=$(ci_log_jolt_warning_count "$CI_LAST_LOG") jolt_job_waits=$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
		return "$CI_OK"
	fi

	ci_ok "PASS: $_res"
	CI_TEST_PASS=$((CI_TEST_PASS + 1))
	ci_count_check_warnings "$CI_LAST_LOG"
	ci_report "check=$_res result=pass exit=0 errors=0 warnings=$(ci_log_warning_count "$CI_LAST_LOG") unexpected_warnings=$(ci_log_unexpected_warning_count "$CI_LAST_LOG") jolt_warnings=0 jolt_job_waits=$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
	return "$CI_OK"
}

# ci_count_check_warnings <logfile> : add one check's warning lines to the
# stage totals used in the report.
ci_count_check_warnings() {
	_w="$(ci_log_warning_count "$1")"
	_u="$(ci_log_unexpected_warning_count "$1")"
	[ "$_w" != "0" ] && CI_TEST_WARN=$((CI_TEST_WARN + _w))
	[ "$_u" != "0" ] && CI_TEST_WARN_UNEXPECTED=$((CI_TEST_WARN_UNEXPECTED + _u))
	return 0
}

ci_exit_code_proof() {
	_probe="$CI_TOOLS_DIR/scripts/expect_failure_probe.gd"
	if [ ! -f "$_probe" ]; then
		ci_fail "exit-code proof: missing probe $_probe"
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		return "$CI_FAIL"
	fi
	ci_run_godot exitproof --headless --path "$CI_PROJECT_COPY" --script "$(ci_res_path "$_probe")"
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_ok "exit-code proof: a deliberately failing check exited $CI_LAST_EXIT (nonzero)"
	else
		ci_fail "exit-code proof: the deliberately failing probe exited 0 - failures would be reported as passes"
		CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
	fi

	# The existing smoke runner also documents its own --expect-failure flag;
	# exercise it too, but only when it still advertises the flag.
	_smoke="$CI_PROJECT/tools/smoke/boot_smoke.gd"
	if [ -f "$_smoke" ] && grep -q -- '--expect-failure' "$_smoke" 2>/dev/null; then
		ci_run_godot exitproof-smoke --headless --path "$CI_PROJECT_COPY" \
			--script "$(ci_res_path "$_smoke")" -- --expect-failure
		if [ "$CI_LAST_EXIT" -ne 0 ]; then
			ci_ok "exit-code proof: tools/smoke/boot_smoke.gd --expect-failure exited $CI_LAST_EXIT"
		else
			ci_fail "exit-code proof: tools/smoke/boot_smoke.gd --expect-failure exited 0"
			CI_TEST_FAIL=$((CI_TEST_FAIL + 1))
		fi
	else
		ci_note "exit-code proof: tools/smoke/boot_smoke.gd does not advertise --expect-failure; using the tooling probe only"
	fi
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# labs : run tiers of the lab registry (tools/ci/labs.list)
#
# `test` discovers only tests/ and tools/smoke/, while most gameplay rules,
# saves, progression and course contracts are guarded by labs under tools/.
# Their wrappers stage git archives, wait on a coordinator lock and set a
# private HOME, so hosted CI never ran them and a drifted lab went unnoticed
# (docs/evidence/classic-calibration-golden-20261205.md). The registry names
# each lab's headless entry script and arguments, its tier, time limit,
# expected exit status and the summary marker proving it ran checks. This
# command runs the selected tiers through the same engine runner and log gate
# as `test`, so a lab that exits 0 after zero checks, or after an engine error,
# fails.
#
# Tiers: fast (hosted CI on every push), extended (on demand or nightly),
# desktop (needs a window, GPU, audio device or hardware: listed, never run
# here) and quarantine (fails on the recorded revision: listed with its
# evidence, run nightly in a leg that cannot fail the workflow and on demand
# to check a fix, never in a blocking job).
# ---------------------------------------------------------------------------
CI_LABS_TIERS="fast extended desktop quarantine"
# The summary line most labs print; also what the proof's vacuous lab misses.
CI_LABS_STANDARD_MARKER='^CHECKS_TOTAL=[1-9][0-9]* CHECKS_FAILED=0$'
CI_LABS_RUN=0
CI_LABS_PASS=0
CI_LABS_FAIL=0
CI_LABS_WARN=0
CI_LABS_JOLT_WAITS=0
CI_LABS_REASON=""
CI_LABS_SELECTED=""
CI_LABS_SUMMARY=""
# Private per-invocation directory under CI_OUT (selection, seen ids, lab
# output directories), so two runs sharing CI_OUT never collide.
CI_LABS_RUN_DIR=""
CI_LABS_RUN_ID=""

cmd_labs() {
	_labs_tiers=""
	_labs_list_only=0
	_labs_filter=""
	_labs_shard=""
	_labs_registry="$CI_TOOLS_DIR/labs.list"
	while [ $# -gt 0 ]; do
		case "$1" in
			--tier)
				[ $# -ge 2 ] || ci_die "labs: --tier needs a tier name"
				_labs_tiers="$_labs_tiers $2"
				shift
				;;
			--tier=*) _labs_tiers="$_labs_tiers ${1#--tier=}" ;;
			--list) _labs_list_only=1 ;;
			--filter)
				[ $# -ge 2 ] || ci_die "labs: --filter needs a substring"
				_labs_filter="$2"
				shift
				;;
			--filter=*) _labs_filter="${1#--filter=}" ;;
			--shard)
				[ $# -ge 2 ] || ci_die "labs: --shard needs <k>/<n>"
				_labs_shard="$2"
				shift
				;;
			--shard=*) _labs_shard="${1#--shard=}" ;;
			--registry)
				[ $# -ge 2 ] || ci_die "labs: --registry needs a file"
				_labs_registry="$2"
				shift
				;;
			--registry=*) _labs_registry="${1#--registry=}" ;;
			*) ci_die "labs: unknown option $1" ;;
		esac
		shift
	done

	_labs_requested="$(printf '%s\n' "$_labs_tiers" | tr ',' ' ')"
	_labs_tiers=""
	_labs_tag=""
	for _t in $_labs_requested; do
		case " $CI_LABS_TIERS " in
			*" $_t "*) : ;;
			*) ci_die "labs: unknown tier '$_t' (expected one or more of: $CI_LABS_TIERS)" ;;
		esac
		_labs_tiers="${_labs_tiers:+$_labs_tiers }$_t"
		_labs_tag="${_labs_tag:+$_labs_tag-}$_t"
	done
	[ -n "$_labs_tag" ] || ci_die "labs: --tier is required (one or more of: $CI_LABS_TIERS)"
	if [ -n "$_labs_shard" ]; then
		ci_labs_shard_valid "$_labs_shard" || ci_die "labs: --shard must be <k>/<n> with 1 <= k <= n, got '$_labs_shard'"
		_labs_tag="$_labs_tag-shard${_labs_shard%/*}of${_labs_shard#*/}"
	fi
	if [ "$_labs_list_only" -eq 0 ]; then
		case " $_labs_tiers " in
			*" desktop "*) ci_die "labs: desktop labs need a window, GPU, audio device or hardware; this runner only runs headless labs. List them with --tier desktop --list and run each lab's own wrapper on a desktop session." ;;
		esac
	fi
	[ -f "$_labs_registry" ] || ci_die "labs: registry not found: $_labs_registry"
	CI_LABS_RUN_DIR="$(mktemp -d "$CI_OUT/labs-run-XXXXXX")" || ci_die "labs: cannot create a run directory under $CI_OUT"
	CI_LABS_RUN_ID="${CI_LABS_RUN_DIR##*/}"

	ci_step "lab registry: $(ci_relpath "$_labs_registry") (tiers: $_labs_tiers)"
	if ! ci_labs_select "$_labs_registry" "$_labs_tiers" "$_labs_filter" "$_labs_shard"; then
		ci_report "labs result=fail reason=registry registry=$(ci_relpath "$_labs_registry")"
		rm -rf "$CI_LABS_RUN_DIR"
		return "$CI_FAIL"
	fi

	if ! grep -q . "$CI_LABS_SELECTED" 2>/dev/null; then
		ci_fail "labs: no registered lab matches tiers '$_labs_tiers'${_labs_filter:+ and filter '$_labs_filter'}${_labs_shard:+ in shard $_labs_shard}; an empty selection is not a pass"
		ci_report "labs result=fail reason=no-labs tiers=$_labs_tag"
		rm -rf "$CI_LABS_RUN_DIR"
		return "$CI_FAIL"
	fi

	if [ "$_labs_list_only" -eq 1 ]; then
		ci_labs_list
		rm -rf "$CI_LABS_RUN_DIR"
		return "$CI_OK"
	fi

	if ! ci_prepared_copy || ! ci_labs_override_reset; then
		rm -rf "$CI_LABS_RUN_DIR"
		return "$CI_FAIL"
	fi
	if [ "$CI_PROJECT_COPY" = "$CI_PROJECT" ]; then
		ci_fail "labs: refusing to write override.cfg into the project itself; labs run only on a scratch copy"
		rm -rf "$CI_LABS_RUN_DIR"
		return "$CI_FAIL"
	fi

	# Lab logs get their own directory per tier selection: the end-of-command
	# log pruning keeps only the newest top-level logs, and the workflow uploads
	# and warning-watches this subdirectory with the rest.
	_labs_saved_log_dir="$CI_LOG_DIR"
	CI_LOG_DIR="$_labs_saved_log_dir/labs-$_labs_tag"
	rm -rf "$CI_LOG_DIR" 2>/dev/null
	mkdir -p "$CI_LOG_DIR" || ci_die "cannot create lab log directory: $CI_LOG_DIR"
	CI_LABS_SUMMARY="$CI_LOG_DIR/summary.tsv"
	: >"$CI_LABS_SUMMARY"

	_labs_t0="$(date +%s)"
	ci_step "lab user data: every lab gets its own user:// directory"
	if ! ci_labs_userdir_check; then
		ci_fail "labs: refusing to run labs without private user data (they read, replace and delete profiles in user://); run directory kept: $CI_LABS_RUN_DIR"
		ci_report "labs result=fail reason=user-data-isolation tiers=$_labs_tag"
		ci_labs_userdir_finish
		CI_LOG_DIR="$_labs_saved_log_dir"
		return "$CI_FAIL"
	fi

	ci_step "running labs ($_labs_tiers)"
	while IFS='|' read -r _l_id _l_tier _l_timeout _l_expect _l_script _l_args _l_marker; do
		[ -n "$_l_id" ] || continue
		ci_labs_run_one "$_l_id" "$_l_tier" "$_l_timeout" "$_l_expect" "$_l_script" "$_l_args" "$_l_marker"
	done <"$CI_LABS_SELECTED"

	ci_step "lab runner proof: vacuous, failing, hung and erroring labs must fail; allowed error lines must match exactly"
	_labs_proof="pass"
	ci_labs_proof || _labs_proof="fail"
	ci_labs_userdir_finish
	_labs_secs=$(($(date +%s) - _labs_t0))

	ci_step "lab summary ($_labs_tiers): $CI_LABS_PASS passed, $CI_LABS_FAIL failed, runner proof $_labs_proof, ${_labs_secs}s"
	while IFS="$(printf '\t')" read -r _s_result _s_id _s_tier _s_secs _s_reason; do
		printf '    %-4s %5ss  %-44s %s%s\n' "$_s_result" "$_s_secs" "$_s_id" "$_s_tier" "${_s_reason:+  ($_s_reason)}"
	done <"$CI_LABS_SUMMARY"
	ci_info "lab logs: $CI_LOG_DIR"
	CI_LOG_DIR="$_labs_saved_log_dir"

	_labs_result=pass
	{ [ "$CI_LABS_FAIL" -eq 0 ] && [ "$_labs_proof" = pass ]; } || _labs_result=fail
	# Lab outputs ({out}) are kept for a failed run only.
	if [ "$_labs_result" = pass ]; then
		rm -rf "$CI_LABS_RUN_DIR"
	else
		ci_info "lab outputs kept: $CI_LABS_RUN_DIR/labs"
	fi
	ci_report "labs result=$_labs_result tiers=$_labs_tag run=$CI_LABS_RUN pass=$CI_LABS_PASS fail=$CI_LABS_FAIL proof=$_labs_proof warnings=$CI_LABS_WARN jolt_job_waits=$CI_LABS_JOLT_WAITS seconds=$_labs_secs"
	if [ "$_labs_result" = fail ]; then
		ci_fail "labs: FAIL ($CI_LABS_FAIL of $CI_LABS_RUN lab(s) failed; runner proof $_labs_proof)"
		return "$CI_FAIL"
	fi
	ci_ok "labs: PASS ($CI_LABS_RUN lab(s), tiers: $_labs_tiers; runner proof passed)"
	return "$CI_OK"
}

# ci_labs_select <registry> <tiers> <filter> : validate EVERY registry line,
# then write the lines of the requested tiers (and id filter) to
# $CI_LABS_SELECTED. A malformed line anywhere fails the selection, so an
# entry cannot rot unnoticed just because its tier was not requested.
#
# Line format (`|`-separated; `#` comments and blank lines ignored):
#   id|tier|timeout_s|expected_exit|script|args|marker
# The marker is an extended regular expression and is the last field, so it
# may itself contain `|`. args are whitespace-separated tokens; `{out}` is
# replaced by the lab's private output directory, an `ENV:NAME=value` token
# sets an environment variable for that lab instead of an argument, and one
# `ERRORS:<file>` token names a project-relative per-lab engine error
# allowance (format in lib/common.sh; only for expected exit 0), also never
# passed to the lab. script is a project-relative SceneTree entry (.gd, run
# with --script) or a self-judging probe scene (.tscn, run with --scene).
ci_labs_select() {
	_ls_registry="$1"
	_ls_tiers="$2"
	_ls_filter="$3"
	_ls_shard="${4:-}"
	_ls_rc="$CI_OK"
	CI_LABS_SELECTED="$CI_LABS_RUN_DIR/selected.txt"
	_ls_seen="$CI_LABS_RUN_DIR/seen.txt"
	_ls_tier_rows="$CI_LABS_RUN_DIR/tier-rows.txt"
	: >"$CI_LABS_SELECTED"
	: >"$_ls_seen"
	: >"$_ls_tier_rows"
	_ls_line=0
	while IFS='|' read -r _ls_id _ls_tier _ls_timeout _ls_expect _ls_script _ls_args _ls_marker || [ -n "$_ls_id" ]; do
		_ls_line=$((_ls_line + 1))
		case "$_ls_id" in
			'' | \#*) continue ;;
		esac
		_ls_where="$(ci_relpath "$_ls_registry"):$_ls_line ($_ls_id)"
		_ls_bad=""
		case "$_ls_id" in
			*[!a-z0-9_]*) _ls_bad="id must use only a-z, 0-9 and _" ;;
		esac
		if [ -z "$_ls_bad" ] && grep -qxF "$_ls_id" "$_ls_seen" 2>/dev/null; then
			_ls_bad="duplicate id"
		fi
		case " $CI_LABS_TIERS " in
			*" $_ls_tier "*) : ;;
			*) _ls_bad="${_ls_bad:+$_ls_bad; }unknown tier '$_ls_tier'" ;;
		esac
		ci_is_positive_int "$_ls_timeout" || _ls_bad="${_ls_bad:+$_ls_bad; }timeout '$_ls_timeout' is not a positive integer"
		case "$_ls_expect" in
			'' | *[!0-9]*) _ls_bad="${_ls_bad:+$_ls_bad; }expected exit '$_ls_expect' is not an integer" ;;
			*)
				if [ "$_ls_expect" -gt 255 ]; then
					_ls_bad="${_ls_bad:+$_ls_bad; }expected exit '$_ls_expect' is above 255"
				elif [ "$_ls_expect" -eq 124 ] || [ "$_ls_expect" -gt 128 ]; then
					_ls_bad="${_ls_bad:+$_ls_bad; }expected exit '$_ls_expect' is a timeout or signal status, which always fails"
				fi
				;;
		esac
		case "$_ls_script" in
			*.gd | *.tscn) : ;;
			*) _ls_bad="${_ls_bad:+$_ls_bad; }script '$_ls_script' is neither a .gd entry script nor a .tscn probe scene" ;;
		esac
		case "$_ls_script" in
			/* | *..* | res://*) _ls_bad="${_ls_bad:+$_ls_bad; }script '$_ls_script' must be a project-relative path" ;;
			*) [ -f "$CI_PROJECT/$_ls_script" ] || _ls_bad="${_ls_bad:+$_ls_bad; }script '$_ls_script' does not exist" ;;
		esac
		_ls_allows=0
		set -f
		for _ls_tok in $_ls_args; do
			case "$_ls_tok" in
				ERRORS:*)
					_ls_allows=$((_ls_allows + 1))
					_ls_allow="${_ls_tok#ERRORS:}"
					case "$_ls_allow" in
						'' | /* | *..* | res://*) _ls_bad="${_ls_bad:+$_ls_bad; }'$_ls_tok' must name a project-relative allowance file" ;;
						*)
							if [ ! -f "$CI_PROJECT/$_ls_allow" ]; then
								_ls_bad="${_ls_bad:+$_ls_bad; }error allowance '$_ls_allow' does not exist"
							elif ! ci_project_file_inside "$CI_PROJECT" "$_ls_allow"; then
								_ls_bad="${_ls_bad:+$_ls_bad; }error allowance '$_ls_allow' must be a regular file inside the project, not a symlink or a path through one that leaves it"
							elif ! _ls_problems="$(ci_error_allowance_validate "$CI_PROJECT/$_ls_allow")"; then
								_ls_bad="${_ls_bad:+$_ls_bad; }error allowance '$_ls_allow' is malformed: $(printf '%s' "$_ls_problems" | tr '\n' ';')"
							fi
							;;
					esac
					;;
				ENV:*=*)
					_ls_name="${_ls_tok#ENV:}"
					_ls_name="${_ls_name%%=*}"
					case "$_ls_name" in
						'' | [0-9]* | *[!A-Za-z0-9_]*) _ls_bad="${_ls_bad:+$_ls_bad; }'$_ls_tok' does not name a valid environment variable" ;;
						*)
							case " $CI_LABS_RUNNER_ENV " in
								*" $_ls_name "*) _ls_bad="${_ls_bad:+$_ls_bad; }'$_ls_tok' would override $_ls_name, which the runner owns (HOME is never changed)" ;;
							esac
							;;
					esac
					;;
				ENV:*) _ls_bad="${_ls_bad:+$_ls_bad; }'$_ls_tok' must have the form ENV:NAME=value" ;;
			esac
		done
		set +f
		[ "$_ls_allows" -le 1 ] || _ls_bad="${_ls_bad:+$_ls_bad; }at most one ERRORS: allowance per entry"
		if [ "$_ls_allows" -ge 1 ] && [ "$_ls_expect" != 0 ]; then
			_ls_bad="${_ls_bad:+$_ls_bad; }an error allowance needs expected exit 0 (a nonzero-exit entry's engine errors are not judged)"
		fi
		if [ -z "$_ls_marker" ]; then
			_ls_bad="${_ls_bad:+$_ls_bad; }no summary marker (every lab must name the line that proves it ran checks)"
		else
			# grep exits 2 for an invalid expression and 1 for no match.
			printf '\n' | grep -Eq -- "$_ls_marker" 2>/dev/null
			[ "$?" -le 1 ] || _ls_bad="${_ls_bad:+$_ls_bad; }marker is not a valid extended regular expression"
		fi
		printf '%s\n' "$_ls_id" >>"$_ls_seen"
		if [ -n "$_ls_bad" ]; then
			ci_fail "registry $_ls_where: $_ls_bad"
			_ls_rc="$CI_FAIL"
			continue
		fi
		case " $_ls_tiers " in
			*" $_ls_tier "*) : ;;
			*) continue ;;
		esac
		printf '%s|%s\n' "$_ls_id" "$_ls_timeout" >>"$_ls_tier_rows"
		case "$_ls_id" in
			*"$_ls_filter"*) : ;;
			*) continue ;;
		esac
		printf '%s|%s|%s|%s|%s|%s|%s\n' "$_ls_id" "$_ls_tier" "$_ls_timeout" "$_ls_expect" "$_ls_script" "$_ls_args" "$_ls_marker" >>"$CI_LABS_SELECTED"
	done <"$_ls_registry"
	rm -f "$_ls_seen" 2>/dev/null
	if [ "$_ls_rc" -ne 0 ]; then
		ci_fail "the lab registry is malformed; fix the lines above"
		return "$CI_FAIL"
	fi
	if [ -n "$_ls_shard" ]; then
		_ls_k="${_ls_shard%/*}"
		_ls_n="${_ls_shard#*/}"
		_ls_ids="$CI_LABS_RUN_DIR/shard-ids.txt"
		ci_labs_shard_ids "$_ls_tier_rows" "$_ls_k" "$_ls_n" >"$_ls_ids"
		awk -F'|' 'NR == FNR { keep[$0] = 1; next } ($1 in keep)' "$_ls_ids" "$CI_LABS_SELECTED" >"$CI_LABS_SELECTED.tmp" &&
			mv "$CI_LABS_SELECTED.tmp" "$CI_LABS_SELECTED"
		ci_note "shard $_ls_shard: $(ci_count_lines <"$_ls_ids") of $(ci_count_lines <"$_ls_tier_rows") row(s) of tiers '$_ls_tiers', balanced on registry timeouts ($(ci_labs_shard_weight "$_ls_tier_rows" "$_ls_k" "$_ls_n")s of timeout)"
	fi
	rm -f "$_ls_tier_rows" 2>/dev/null
	ci_ok "registry: every line is well formed; $(ci_count_lines <"$CI_LABS_SELECTED") lab(s) selected"
	return "$CI_OK"
}

# Sharding (`labs --shard k/n`). The hosted extended tier outgrew one job, so
# it runs as n parallel jobs. The split is a pure function of the rows of the
# selected tiers (id and timeout_s), computed before --filter:
#   1. sort the rows by timeout_s, largest first, then by id (C locale);
#   2. give each row to the shard with the smallest timeout total so far, the
#      lowest-numbered shard on a tie (longest-processing-time-first).
# Every row lands in exactly one shard, so shards 1..n together run the tier
# exactly once (tests/run_tests.sh checks this on the real registry), and the
# same registry always gives the same split. The registry timeout is the
# weight because it is the only per-row cost the registry records; it is an
# upper bound, not a measured duration, so a shard's real time varies with the
# labs in it. Adding or retiming a row can move other rows between shards.

# ci_labs_shard_valid <k/n> : true for positive integers with k <= n.
ci_labs_shard_valid() {
	case "$1" in
		*/*/* | /* | */ | *[!0-9/]*) return 1 ;;
		*/*) : ;;
		*) return 1 ;;
	esac
	_lsv_k="${1%/*}"
	_lsv_n="${1#*/}"
	case "$_lsv_k$_lsv_n" in
		0* | *[!0-9]*) return 1 ;;
	esac
	case "$_lsv_n" in
		0*) return 1 ;;
	esac
	[ "$_lsv_k" -ge 1 ] && [ "$_lsv_k" -le "$_lsv_n" ]
}

# ci_labs_shard_assign <tier-rows> <n> : prints "<shard>|<id>|<timeout>" for
# every row of <tier-rows> ("<id>|<timeout>" lines), in assignment order.
ci_labs_shard_assign() {
	LC_ALL=C sort -t'|' -k2,2nr -k1,1 "$1" | awk -F'|' -v n="$2" '
		BEGIN { for (s = 1; s <= n; s++) load[s] = 0 }
		{
			best = 1
			for (s = 2; s <= n; s++) if (load[s] < load[best]) best = s
			load[best] += $2
			print best "|" $1 "|" $2
		}'
}

# ci_labs_shard_ids <tier-rows> <k> <n> : the ids of shard k.
ci_labs_shard_ids() {
	ci_labs_shard_assign "$1" "$3" | awk -F'|' -v k="$2" '$1 == k { print $2 }'
}

# ci_labs_shard_weight <tier-rows> <k> <n> : shard k's timeout total.
ci_labs_shard_weight() {
	ci_labs_shard_assign "$1" "$3" | awk -F'|' -v k="$2" '$1 == k { t += $3 } END { print t + 0 }'
}

ci_labs_list() {
	while IFS='|' read -r _ll_id _ll_tier _ll_timeout _ll_expect _ll_script _ll_args _ll_marker; do
		ci_note "$_ll_tier  $_ll_id  (timeout ${_ll_timeout}s, exit $_ll_expect)"
		ci_note "    res://$_ll_script${_ll_args:+ -- $_ll_args}"
		ci_note "    marker: $_ll_marker"
		_ll_allow="$(ci_labs_allowance "$_ll_args")"
		if [ -n "$_ll_allow" ]; then
			ci_note "    allowed engine errors ($_ll_allow), exact counts:"
			ci_error_allowance_entries "$CI_PROJECT/$_ll_allow" | while IFS= read -r _ll_entry; do
				ci_note "      ${_ll_entry%%|*} x ${_ll_entry#*|}"
			done
		fi
	done <"$CI_LABS_SELECTED"
}

# ci_labs_allowance <args> : the project-relative error allowance an entry's
# `ERRORS:<file>` token names (registry validation allows at most one), or
# nothing.
ci_labs_allowance() {
	set -f
	for _la_tok in $1; do
		case "$_la_tok" in
			ERRORS:*)
				set +f
				printf '%s\n' "${_la_tok#ERRORS:}"
				return "$CI_OK"
				;;
		esac
	done
	set +f
	return "$CI_OK"
}

# ci_labs_expand <token> <dir> : the token with every `{out}` replaced by <dir>.
ci_labs_expand() {
	_le_tok="$1"
	_le_res=""
	while :; do
		case "$_le_tok" in
			*"{out}"*)
				_le_res="$_le_res${_le_tok%%"{out}"*}$2"
				_le_tok="${_le_tok#*"{out}"}"
				;;
			*) break ;;
		esac
	done
	printf '%s\n' "$_le_res$_le_tok"
}

# Each lab runs in a private output directory, $CI_LABS_RUN_DIR/labs/<id>/
# (`{out}` in its args), with a private TMPDIR and XDG tree inside it, and with
# its own user:// directory. Many labs boot the menu and read, replace or
# delete the profile in user://, and some expect a fresh one; the lab wrappers
# isolate them with a private HOME, which this runner never sets. Godot 4.7.2
# on macOS also ignores the XDG variables for user:// (measured), so the
# runner writes an override.cfg into the scratch copy for each lab that sets
# application/config/use_custom_user_dir and points
# application/config/custom_user_dir_name at roadstorm-ci-labs/<run id>/<id>.
# The engine then resolves user:// under its data path:
# ~/Library/Application Support on macOS (measured), XDG_DATA_HOME (the lab's
# private tree) on Linux (from the engine source; unverified until a hosted
# run). The override and that directory are removed after the lab.
# ci_labs_userdir_check proves the mechanism against the engine before any
# lab runs and refuses to run labs if it does not hold.
#
# Some labs take an isolation hook from the environment instead (for example
# PRACTICE_TMP, which points the menu's profile at an absolute path); an
# `ENV:NAME=value` token in the registry args sets one for that lab's engine
# run only.
CI_LABS_RUNNER_ENV="HOME TMPDIR XDG_DATA_HOME XDG_CONFIG_HOME XDG_CACHE_HOME"
CI_LABS_USERDIR_PREFIX="roadstorm-ci-labs"
# First line of every override.cfg the runner writes, so a leftover from an
# interrupted run can be told apart from a project's own override.cfg.
CI_LABS_OVERRIDE_TAG="; written by tools/ci/ci.sh labs: per-lab user data directory"
# User data modes for ci_labs_exec.
CI_LABS_USERDIR_ISOLATED="isolated"
CI_LABS_USERDIR_DEFAULT="default"
CI_LABS_SECS=0
CI_LABS_USERDIR=""

# ci_labs_env_push <newline-separated NAME=value list> : export each one and
# remember its previous state for ci_labs_env_pop. The evals only build
# variable names: every name is an identifier (validated by ci_labs_select, or
# set by the runner itself), and the saved and restored values pass through
# plain parameter expansion, which is not evaluated again. An inherited value
# such as `$(cmd)` or a backquoted command is kept byte for byte and never run
# (checked with sh, dash and bash).
ci_labs_env_push() {
	_lep_names=""
	while IFS= read -r _lep_a; do
		[ -n "$_lep_a" ] || continue
		_lep_n="${_lep_a%%=*}"
		case " $_lep_names " in
			*" $_lep_n "*) : ;;
			*)
				eval "_lep_set_$_lep_n=\${$_lep_n+set}; _lep_old_$_lep_n=\${$_lep_n-}"
				_lep_names="$_lep_names $_lep_n"
				;;
		esac
		export "$_lep_a"
	done <<LABS_ENV
$1
LABS_ENV
}

ci_labs_env_pop() {
	for _lep_n in $_lep_names; do
		eval "_lep_s=\${_lep_set_$_lep_n}; _lep_v=\${_lep_old_$_lep_n}"
		if [ -n "$_lep_s" ]; then
			export "$_lep_n=$_lep_v"
		else
			unset "$_lep_n"
		fi
	done
	_lep_names=""
}

# ci_labs_userdir <lab output dir> <lab id> : the user:// directory the engine
# uses for that lab under the runner's override. HOME is only read.
ci_labs_userdir() {
	case "$(uname -s)" in
		Darwin)
			[ -n "${HOME:-}" ] || return "$CI_FAIL"
			printf '%s/Library/Application Support/%s/%s/%s\n' "$HOME" "$CI_LABS_USERDIR_PREFIX" "$CI_LABS_RUN_ID" "$2"
			;;
		*) printf '%s/xdg-data/%s/%s/%s\n' "$1" "$CI_LABS_USERDIR_PREFIX" "$CI_LABS_RUN_ID" "$2" ;;
	esac
}

# ci_labs_userdir_remove <dir> : delete one lab's user:// directory. Only a
# real directory inside this run's roadstorm-ci-labs/<run id>/ is touched.
ci_labs_userdir_remove() {
	case "$1" in
		*/"$CI_LABS_USERDIR_PREFIX/$CI_LABS_RUN_ID/"?*) : ;;
		*) return "$CI_FAIL" ;;
	esac
	[ ! -L "$1" ] || return "$CI_FAIL"
	rm -rf "$1" 2>/dev/null
	[ ! -e "$1" ]
}

# ci_labs_userdir_finish : remove this run's now-empty roadstorm-ci-labs/<run
# id>/ directory (and the prefix directory when no other run uses it).
ci_labs_userdir_finish() {
	_lf_dir="$(ci_labs_userdir "$CI_LABS_RUN_DIR/labs/_" _)" || return "$CI_OK"
	_lf_dir="${_lf_dir%/_}"
	rmdir "$_lf_dir" 2>/dev/null && rmdir "${_lf_dir%/*}" 2>/dev/null
	return "$CI_OK"
}

ci_labs_override_write() {
	_lo_file="$CI_PROJECT_COPY/override.cfg"
	if [ -e "$_lo_file" ] || [ -L "$_lo_file" ]; then
		ci_fail "labs: $_lo_file already exists; refusing to replace it"
		return "$CI_FAIL"
	fi
	printf '%s\n[application]\n\nconfig/use_custom_user_dir=true\nconfig/custom_user_dir_name="%s/%s/%s"\n' \
		"$CI_LABS_OVERRIDE_TAG" "$CI_LABS_USERDIR_PREFIX" "$CI_LABS_RUN_ID" "$1" >"$_lo_file"
}

ci_labs_override_remove() {
	rm -f "$CI_PROJECT_COPY/override.cfg"
}

# ci_labs_override_reset : before a run, drop an override.cfg that an
# interrupted run left in the scratch copy; refuse one the runner did not
# write (a project's own override.cfg would be replaced by the per-lab one).
ci_labs_override_reset() {
	_lo_file="$CI_PROJECT_COPY/override.cfg"
	[ -e "$_lo_file" ] || [ -L "$_lo_file" ] || return "$CI_OK"
	if [ -f "$_lo_file" ] && [ ! -L "$_lo_file" ] && [ "$(head -n 1 "$_lo_file")" = "$CI_LABS_OVERRIDE_TAG" ]; then
		ci_note "labs: removing an override.cfg left in the scratch copy by an interrupted lab run"
		rm -f "$_lo_file"
		return "$CI_OK"
	fi
	ci_fail "labs: the scratch copy has its own override.cfg; the lab runner needs that file for per-lab user data and will not replace it"
	return "$CI_FAIL"
}

# ci_labs_exec <id> <timeout> <script> <args> <user data mode> : run one lab
# entry headless in its private output directory. <script> is project-relative
# (or already res:// or absolute, for the tooling's own probes). In the
# isolated mode the lab gets its own user:// directory (see above); the
# default mode leaves the project's user data in place and exists only for
# ci_labs_userdir_check's control run. Sets CI_LAST_EXIT, CI_LAST_LOG,
# CI_LABS_SECS and CI_LABS_USERDIR. Returns 1 with CI_LABS_REASON set when the
# lab could not be prepared or its user data could not be removed afterwards.
ci_labs_exec() {
	_lx_id="$1"
	_lx_timeout="$2"
	_lx_script="$3"
	_lx_args="$4"
	_lx_mode="$5"
	_lx_out="$CI_LABS_RUN_DIR/labs/$_lx_id"
	CI_LABS_SECS=0
	CI_LABS_USERDIR=""
	CI_LABS_REASON=""
	CI_LAST_LOG=""
	CI_LAST_EXIT=""
	if ! mkdir -p "$_lx_out/tmp" "$_lx_out/xdg-data" "$_lx_out/xdg-config" "$_lx_out/xdg-cache"; then
		CI_LABS_REASON="output-dir"
		return "$CI_FAIL"
	fi
	if [ "$_lx_mode" = "$CI_LABS_USERDIR_ISOLATED" ]; then
		if ! CI_LABS_USERDIR="$(ci_labs_userdir "$_lx_out" "$_lx_id")" || ! ci_labs_override_write "$_lx_id"; then
			CI_LABS_REASON="user-dir"
			return "$CI_FAIL"
		fi
	fi

	# A .tscn entry is a probe scene that judges itself; run it as the scene.
	_lx_flag="--script"
	case "$_lx_script" in
		*.tscn) _lx_flag="--scene" ;;
	esac
	case "$_lx_script" in
		res://* | /*) _lx_res="$_lx_script" ;;
		*) _lx_res="res://$_lx_script" ;;
	esac

	# Engine argument vector, built in the positional parameters. Registry
	# args are whitespace-separated tokens with globbing off, so a token is
	# never expanded against the working directory; ENV:NAME=value tokens
	# become environment for this run instead of arguments. The control run
	# keeps the default user:// (see ci_labs_userdir_check), so its engine
	# file log goes to the run directory instead of into that user://.
	_lx_env="TMPDIR=$_lx_out/tmp
XDG_DATA_HOME=$_lx_out/xdg-data
XDG_CONFIG_HOME=$_lx_out/xdg-config
XDG_CACHE_HOME=$_lx_out/xdg-cache"
	set -f
	set -- --headless --fixed-fps 60 --path "$CI_PROJECT_COPY"
	[ "$_lx_mode" = "$CI_LABS_USERDIR_DEFAULT" ] && set -- "$@" --log-file "$_lx_out/engine-file.log"
	set -- "$@" "$_lx_flag" "$_lx_res"
	_lx_sep=0
	for _lx_tok in $_lx_args; do
		_lx_tok="$(ci_labs_expand "$_lx_tok" "$_lx_out")"
		case "$_lx_tok" in
			ENV:*)
				_lx_env="$_lx_env
${_lx_tok#ENV:}"
				;;
			ERRORS:*) : ;;
			*)
				[ "$_lx_sep" -eq 1 ] || set -- "$@" --
				_lx_sep=1
				set -- "$@" "$_lx_tok"
				;;
		esac
	done
	set +f

	ci_labs_env_push "$_lx_env"
	CI_RUN_TIMEOUT="$_lx_timeout"
	_lx_t0="$(date +%s)"
	ci_run_godot "lab-$_lx_id" "$@"
	CI_LABS_SECS=$(($(date +%s) - _lx_t0))
	CI_RUN_TIMEOUT=""
	ci_labs_env_pop

	if [ "$_lx_mode" = "$CI_LABS_USERDIR_ISOLATED" ]; then
		ci_labs_override_remove
		if ! ci_labs_userdir_remove "$CI_LABS_USERDIR"; then
			CI_LABS_REASON="user-dir-cleanup"
			return "$CI_FAIL"
		fi
	fi
	return "$CI_OK"
}

# ci_labs_userdir_check : before any lab runs, prove per-lab user data
# isolation against the engine. The judge probe prints OS.get_user_data_dir()
# once without the override (the project's default user data, the directory
# a real profile lives in) and as two isolated labs. Each isolated lab must
# see exactly the directory the runner computed for it, the two must differ
# from each other and from the default, and each must be gone afterwards.
ci_labs_userdir_check() {
	_lu_probe="$CI_TOOLS_DIR/scripts/labs_judge_probe.gd"
	if [ ! -f "$_lu_probe" ]; then
		ci_fail "labs user data check: missing probe $_lu_probe"
		return "$CI_FAIL"
	fi
	_lu_script="$(ci_res_path "$_lu_probe")"
	_lu_default=""
	_lu_a=""
	_lu_b=""
	for _lu_case in "labsproof_userdir_default:$CI_LABS_USERDIR_DEFAULT" \
		"labsproof_userdir_a:$CI_LABS_USERDIR_ISOLATED" "labsproof_userdir_b:$CI_LABS_USERDIR_ISOLATED"; do
		_lu_id="${_lu_case%%:*}"
		if ! ci_labs_exec "$_lu_id" 120 "$_lu_script" "--mode=user-dir" "${_lu_case#*:}"; then
			ci_fail "labs user data check: $_lu_id: $CI_LABS_REASON${CI_LAST_LOG:+ (log $CI_LAST_LOG)}"
			return "$CI_FAIL"
		fi
		_lu_seen="$(sed -n 's/^LABS_USER_DIR //p' "$CI_LAST_LOG" | tail -n 1)"
		if [ "$CI_LAST_EXIT" -ne 0 ] || [ -z "$_lu_seen" ]; then
			ci_fail "labs user data check: $_lu_id printed no user data directory (exit $CI_LAST_EXIT; log $CI_LAST_LOG)"
			return "$CI_FAIL"
		fi
		if [ -n "$CI_LABS_USERDIR" ] && [ "$_lu_seen" != "$CI_LABS_USERDIR" ]; then
			ci_fail "labs user data check: $_lu_id used $_lu_seen, not its private $CI_LABS_USERDIR (log $CI_LAST_LOG)"
			return "$CI_FAIL"
		fi
		case "$_lu_id" in
			*_default) _lu_default="$_lu_seen" ;;
			*_a) _lu_a="$_lu_seen" ;;
			*) _lu_b="$_lu_seen" ;;
		esac
	done
	if [ "$_lu_a" = "$_lu_b" ] || [ "$_lu_a" = "$_lu_default" ] || [ "$_lu_b" = "$_lu_default" ]; then
		ci_fail "labs user data check: labs share user data (a=$_lu_a b=$_lu_b default=$_lu_default)"
		return "$CI_FAIL"
	fi
	ci_ok "labs user data: two labs saw $_lu_a and $_lu_b, each removed afterwards; neither is the default $_lu_default"
	ci_report "labs-userdir result=pass default=$_lu_default"
	return "$CI_OK"
}

# ci_labs_run_one <id> <tier> <timeout> <expected exit> <script> <args> <marker>
ci_labs_run_one() {
	_lr_id="$1"
	_lr_tier="$2"
	_lr_expect="$4"
	_lr_marker="$7"
	CI_LABS_RUN=$((CI_LABS_RUN + 1))
	ci_step "lab: $_lr_id [$_lr_tier] res://$5${6:+ -- $6}"

	if ! ci_labs_exec "$_lr_id" "$3" "$5" "$6" "$CI_LABS_USERDIR_ISOLATED"; then
		ci_fail "FAIL: lab $_lr_id: $CI_LABS_REASON${CI_LAST_LOG:+ (log $CI_LAST_LOG)}"
		[ "$CI_LABS_REASON" = "user-dir-cleanup" ] && ci_note "its user data directory $CI_LABS_USERDIR could not be removed"
		CI_LABS_FAIL=$((CI_LABS_FAIL + 1))
		printf 'FAIL\t%s\t%s\t%s\t%s\n' "$_lr_id" "$_lr_tier" "$CI_LABS_SECS" "$CI_LABS_REASON" >>"$CI_LABS_SUMMARY"
		ci_report "lab=$_lr_id tier=$_lr_tier result=fail reason=$CI_LABS_REASON log=${CI_LAST_LOG:-none}"
		return "$CI_OK"
	fi

	_lr_warn="$(ci_log_warning_count "$CI_LAST_LOG")"
	CI_LABS_WARN=$((CI_LABS_WARN + _lr_warn))
	_lr_waits="$(ci_log_jolt_job_wait_count "$CI_LAST_LOG")"
	CI_LABS_JOLT_WAITS=$((CI_LABS_JOLT_WAITS + _lr_waits))
	_lr_allow="$(ci_labs_allowance "$6")"
	if ci_labs_judge "$CI_LAST_LOG" "$CI_LAST_EXIT" "$_lr_expect" "$_lr_marker" "${_lr_allow:+$CI_PROJECT/$_lr_allow}"; then
		ci_ok "PASS: lab $_lr_id (${CI_LABS_SECS}s)"
		[ -n "$_lr_allow" ] && ci_note "its $(ci_log_error_count "$CI_LAST_LOG") engine error line(s) match $_lr_allow exactly"
		CI_LABS_PASS=$((CI_LABS_PASS + 1))
		_lr_result=pass
		[ "$_lr_tier" = quarantine ] && ci_note "quarantined lab $_lr_id passed: if it passes reliably, move it to a blocking tier and drop its known-failure note"
	else
		ci_fail "FAIL: lab $_lr_id: $CI_LABS_REASON (exit $CI_LAST_EXIT, expected $_lr_expect; ${CI_LABS_SECS}s; log $CI_LAST_LOG)"
		ci_log_error_lines "$CI_LAST_LOG" | tail -n 20 | sed 's/^/    /'
		if [ -n "$_lr_allow" ] && [ -n "$CI_ALLOW_DETAIL" ]; then
			ci_note "against its error allowance $_lr_allow:"
			printf '%s\n' "$CI_ALLOW_DETAIL" | tail -n 20 | sed 's/^/        /'
		fi
		case "$CI_LABS_REASON" in
			no-marker | exit | signal-or-timeout)
				ci_note "required marker: $_lr_marker"
				ci_note "last log lines:"
				tail -n 8 "$CI_LAST_LOG" 2>/dev/null | cut -c1-300 | sed 's/^/        /'
				;;
			jolt-warning) ci_log_jolt_warning_lines "$CI_LAST_LOG" | sed 's/^/    /' ;;
		esac
		CI_LABS_FAIL=$((CI_LABS_FAIL + 1))
		_lr_result=fail
	fi
	# Surface every warning line, as `test` does; the verdict above already
	# applied the strict-warnings rule, so the gate's status is not reused.
	ci_log_warning_gate "$CI_LAST_LOG" "lab $_lr_id" || :
	printf '%s\t%s\t%s\t%s\t%s\n' "$(printf '%s' "$_lr_result" | tr '[:lower:]' '[:upper:]')" "$_lr_id" "$_lr_tier" "$CI_LABS_SECS" "${CI_LABS_REASON}" >>"$CI_LABS_SUMMARY"
	ci_report "lab=$_lr_id tier=$_lr_tier result=$_lr_result reason=${CI_LABS_REASON:-none} exit=$CI_LAST_EXIT expected_exit=$_lr_expect seconds=$CI_LABS_SECS errors=$(ci_log_error_count "$CI_LAST_LOG") warnings=$_lr_warn jolt_job_waits=$_lr_waits log=$CI_LAST_LOG"
	return "$CI_OK"
}

# ci_labs_judge <log> <exit> <expected exit> <marker> [<allowance file>] : 0
# when the run meets its registry contract, else 1 with CI_LABS_REASON naming
# the first broken signal. A timeout or signal status (124 from timeout(1),
# above 128 for 128+signal, including the TERM 143 the engine watchdog sends)
# always fails, whatever the entry expects: a lab can print its summary and
# then hang, and registry validation refuses such expected statuses. Engine
# error lines fail an entry that expects exit 0 (the pinned engine exits 0
# after a script error), except the lines its error allowance names, each of
# which must then appear exactly its declared number of times
# (error-allowance otherwise); an entry registered with a nonzero exit may
# report its deliberate failure through push_error(), so for it the exit
# status and the marker decide. Unaccepted Jolt physics warnings always fail,
# and unaccepted warnings fail with --strict-warnings, exactly as in `test`.
ci_labs_judge() {
	CI_LABS_REASON=""
	CI_ALLOW_DETAIL=""
	if [ "$2" -eq 124 ] || [ "$2" -gt 128 ]; then
		CI_LABS_REASON="signal-or-timeout"
		return "$CI_FAIL"
	fi
	if [ "$2" -ne "$3" ]; then
		CI_LABS_REASON="exit"
		return "$CI_FAIL"
	fi
	if [ "$3" -eq 0 ] && [ -n "${5:-}" ]; then
		if ! ci_log_error_allowance_judge "$1" "$5"; then
			CI_LABS_REASON="$CI_ALLOW_REASON"
			return "$CI_FAIL"
		fi
	elif [ "$3" -eq 0 ] && [ "$(ci_log_error_count "$1")" != "0" ]; then
		CI_LABS_REASON="engine-errors"
		return "$CI_FAIL"
	fi
	if [ "$(ci_log_jolt_warning_count "$1")" != "0" ]; then
		CI_LABS_REASON="jolt-warning"
		return "$CI_FAIL"
	fi
	if [ "${CI_STRICT_WARNINGS:-0}" -eq 1 ] && [ "$(ci_log_unexpected_warning_count "$1")" != "0" ]; then
		CI_LABS_REASON="strict-warnings"
		return "$CI_FAIL"
	fi
	if ! grep -Eq -- "$4" "$1" 2>/dev/null; then
		CI_LABS_REASON="no-marker"
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# ci_labs_proof_case <description> <expected reason> <log> <exit> <expected
# exit> <marker> [<allowance file>] : one judged case of the proof. An empty
# expected reason is a positive control that must pass; otherwise the run must
# fail for exactly that reason.
ci_labs_proof_case() {
	if ci_labs_judge "$3" "$4" "$5" "$6" "${7:-}"; then
		if [ -z "$2" ]; then
			ci_ok "labs proof: $1 is judged PASS"
			return "$CI_OK"
		fi
		ci_fail "labs proof: $1 was judged a PASS (exit $4; log $3)"
		return "$CI_FAIL"
	fi
	if [ "$CI_LABS_REASON" = "$2" ]; then
		ci_ok "labs proof: $1 is judged FAIL ($2)"
		return "$CI_OK"
	fi
	ci_fail "labs proof: $1 was judged '${CI_LABS_REASON}' instead of '${2:-PASS}' (exit $4; log $3)"
	return "$CI_FAIL"
}

# ci_labs_proof : the registry runner's deliberate-failure proof, run after
# every tier. Probe labs go through the same isolated runner and judge as a
# registered lab:
#   1. a vacuous lab that exits 0 after zero checks must FAIL for its missing
#      marker, and must PASS when its own zero-count line is the marker
#      (positive control: the judge does not simply fail everything);
#   2. the tooling's exit-3 probe registered as expecting exit 0 must FAIL on
#      its exit status, and must PASS when registered as expecting 3;
#   3. a lab that prints a passing summary and then hangs is stopped by the
#      watchdog and must FAIL as a timeout, also when an entry names the
#      killed status as its expected exit;
#   4. a lab that prints a passing summary next to an engine error line and
#      exits 0 must FAIL for the error line;
#   5. a lab that prints a passing summary and two deliberate engine error
#      lines must PASS when an error allowance names both (one literal, one
#      anchored pattern), FAIL as engine-errors when it names only one, and
#      FAIL as error-allowance when it also names a line that never appears
#      or expects a line twice.
# Any misjudgement fails the command, so a runner that reports every lab as a
# pass cannot itself pass.
ci_labs_proof() {
	_lp_zero="$CI_TOOLS_DIR/scripts/labs_zero_checks_probe.gd"
	_lp_fail="$CI_TOOLS_DIR/scripts/expect_failure_probe.gd"
	_lp_judge="$CI_TOOLS_DIR/scripts/labs_judge_probe.gd"
	_lp_rc="$CI_OK"
	for _lp_f in "$_lp_zero" "$_lp_fail" "$_lp_judge"; do
		if [ ! -f "$_lp_f" ]; then
			ci_fail "labs proof: missing probe $_lp_f"
			_lp_rc="$CI_FAIL"
		fi
	done
	if [ "$_lp_rc" -eq 0 ]; then
		_lp_iso="$CI_LABS_USERDIR_ISOLATED"
		if ci_labs_exec labsproof_zero 120 "$(ci_res_path "$_lp_zero")" "" "$_lp_iso"; then
			ci_labs_proof_case "a lab that exits 0 after zero checks" no-marker "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "positive control: the same run with its own line as the marker" "" "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 '^CHECKS_TOTAL=0 CHECKS_FAILED=0$' || _lp_rc="$CI_FAIL"
		else
			ci_fail "labs proof: zero-check probe: $CI_LABS_REASON"
			_lp_rc="$CI_FAIL"
		fi

		if ci_labs_exec labsproof_exit 120 "$(ci_res_path "$_lp_fail")" "" "$_lp_iso"; then
			ci_labs_proof_case "a lab exiting $CI_LAST_EXIT where 0 is registered" exit "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 '\[ci-expect-failure\]' || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "positive control: the same run with exit 3 registered" "" "$CI_LAST_LOG" "$CI_LAST_EXIT" 3 '\[ci-expect-failure\]' || _lp_rc="$CI_FAIL"
		else
			ci_fail "labs proof: exit-3 probe: $CI_LABS_REASON"
			_lp_rc="$CI_FAIL"
		fi

		if ci_labs_exec labsproof_hang 5 "$(ci_res_path "$_lp_judge")" "--mode=hang" "$_lp_iso"; then
			if [ "$CI_LAST_EXIT" -ne 124 ] && [ "$CI_LAST_EXIT" -le 128 ]; then
				ci_fail "labs proof: the hanging probe was not stopped by the watchdog (exit $CI_LAST_EXIT; log $CI_LAST_LOG)"
				_lp_rc="$CI_FAIL"
			fi
			ci_labs_proof_case "a lab stopped at its 5 s limit after printing a passing summary" signal-or-timeout "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "the same run with its kill status $CI_LAST_EXIT registered" signal-or-timeout "$CI_LAST_LOG" "$CI_LAST_EXIT" "$CI_LAST_EXIT" "$CI_LABS_STANDARD_MARKER" || _lp_rc="$CI_FAIL"
		else
			ci_fail "labs proof: hang probe: $CI_LABS_REASON"
			_lp_rc="$CI_FAIL"
		fi

		if ci_labs_exec labsproof_error 120 "$(ci_res_path "$_lp_judge")" "--mode=engine-error" "$_lp_iso"; then
			ci_labs_proof_case "a lab exiting 0 with a passing summary and an engine error line" engine-errors "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" || _lp_rc="$CI_FAIL"
		else
			ci_fail "labs proof: engine-error probe: $CI_LABS_REASON"
			_lp_rc="$CI_FAIL"
		fi

		if ci_labs_exec labsproof_allowed 120 "$(ci_res_path "$_lp_judge")" "--mode=allowed-errors" "$_lp_iso"; then
			_lp_dir="$CI_LABS_RUN_DIR/labs/labsproof_allowed"
			_lp_a='1|ERROR: labs judge probe: deliberate allowed error A'
			_lp_b='1|^ERROR: labs judge probe: deliberate allowed error B [0-9]+$'
			printf '%s\n%s\n' "$_lp_a" "$_lp_b" >"$_lp_dir/both.allow"
			printf '%s\n' "$_lp_a" >"$_lp_dir/one.allow"
			printf '%s\n%s\n%s\n' "$_lp_a" "$_lp_b" '1|ERROR: labs judge probe: deliberate allowed error C' >"$_lp_dir/absent.allow"
			printf '%s\n%s\n' "2|${_lp_a#1|}" "$_lp_b" >"$_lp_dir/twice.allow"
			for _lp_allow in both one absent twice; do
				if ! ci_error_allowance_validate "$_lp_dir/$_lp_allow.allow" >/dev/null; then
					ci_fail "labs proof: the proof's own allowance $_lp_allow.allow is malformed"
					_lp_rc="$CI_FAIL"
				fi
			done
			ci_labs_proof_case "a lab whose two deliberate engine error lines are each allowed once" "" "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" "$_lp_dir/both.allow" || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "the same run allowing only the first line (an unexpected additional error line)" engine-errors "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" "$_lp_dir/one.allow" || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "the same run with an allowed line that does not appear" error-allowance "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" "$_lp_dir/absent.allow" || _lp_rc="$CI_FAIL"
			ci_labs_proof_case "the same run with an allowed line expected twice but printed once" error-allowance "$CI_LAST_LOG" "$CI_LAST_EXIT" 0 "$CI_LABS_STANDARD_MARKER" "$_lp_dir/twice.allow" || _lp_rc="$CI_FAIL"
		else
			ci_fail "labs proof: allowed-errors probe: $CI_LABS_REASON"
			_lp_rc="$CI_FAIL"
		fi
	fi
	[ "$_lp_rc" -eq 0 ] || CI_LABS_FAIL=$((CI_LABS_FAIL + 1))
	ci_report "labs-proof result=$([ "$_lp_rc" -eq 0 ] && printf pass || printf fail)"
	return "$_lp_rc"
}

# ---------------------------------------------------------------------------
# capture
# ---------------------------------------------------------------------------
cmd_capture() {
	_sub="${1:-}"
	[ -n "$_sub" ] && shift
	case "$_sub" in
		--check | check) ci_capture_check "$@" ;;
		--list | list) ci_capture_list "$@" ;;
		--probe | probe) ci_capture_probe "$@" ;;
		--target) ci_capture_run "$_sub" "$@" ;;
		'') ci_die "capture: no mode given. Use --check, --list, --probe or --target <res://path> (see --help)." ;;
		*) ci_die "capture: unknown mode '$_sub'" ;;
	esac
}

ci_capture_display_ok() {
	case "$(uname -s 2>/dev/null)" in
		Darwin) return 0 ;;
		*)
			if [ -n "${DISPLAY:-}" ] || [ -n "${WAYLAND_DISPLAY:-}" ]; then
				return 0
			fi
			return 1
			;;
	esac
}

ci_capture_check() {
	_rc="$CI_OK"
	ci_step "capture readiness"
	ci_check_engine_pin || _rc="$CI_FAIL"
	if ci_capture_display_ok; then
		ci_ok "display: available ($(uname -s))"
	else
		ci_note "display: unavailable on this host (no DISPLAY/WAYLAND_DISPLAY); movie capture cannot run here. Run 'ci.sh capture --probe' on a desktop session or under xvfb."
	fi
	# The resolution a capture will actually record, and whether it can be
	# checked. Recorded here because a requested resolution that the engine
	# silently ignores is exactly the failure mode M0.6's inventory reported.
	_cfg="$CI_PROJECT/project.godot"
	_vp="$(ci_project_viewport_size "$_cfg" 2>/dev/null || true)"
	if [ -n "$_vp" ]; then
		ci_ok "project viewport: $_vp (a capture records the project viewport size, not the window size; '--resolution' requests a window size)"
	else
		ci_warn "project viewport: cannot read display/window/size/viewport_width|height from $(ci_relpath "$_cfg")"
	fi
	if command -v ffprobe >/dev/null 2>&1; then
		ci_ok "ffprobe: available (the recorded resolution is verified after every capture)"
	else
		ci_warn "ffprobe: not found; a capture's recorded resolution cannot be verified and will be reported as unverified"
	fi
	_targets="$(ci_capture_targets)"
	if [ -z "$_targets" ]; then
		ci_note "capture stages: none authored yet (PLAN.md M2.6/M5.5). 'capture' still works against any scene you name with --target."
	else
		ci_ok "capture stages: $(printf '%s\n' "$_targets" | grep -c .) scene(s) under res://scenes/"
		printf '%s\n' "$_targets" | sed 's/^/    /'
	fi
	ci_note "AVI output via --write-movie is verified with the pinned engine on macOS. PNG sequence output was not reproduced and is intentionally not offered."
	ci_report "capture-check result=$([ "$_rc" -eq 0 ] && printf pass || printf fail)"
	return "$_rc"
}

ci_capture_list() {
	ci_step "scenes available as capture targets"
	_targets="$(ci_capture_targets)"
	if [ -z "$_targets" ]; then
		ci_warn "no scenes under res://scenes/ in $CI_PROJECT"
		return "$CI_OK"
	fi
	printf '%s\n' "$_targets"
	return "$CI_OK"
}

ci_capture_targets() {
	_dir="$CI_PROJECT/scenes"
	[ -d "$_dir" ] || return 0
	find "$_dir" -type f -name '*.tscn' 2>/dev/null | sort | while IFS= read -r _f; do
		printf 'res://%s\n' "${_f#$CI_PROJECT/}"
	done
}

ci_capture_probe() {
	_frames="${CAPTURE_FRAMES:-6}"
	_fps="${CAPTURE_FPS:-30}"
	_resolution="${CAPTURE_RESOLUTION:-640x360}"
	_target="${1:-}"
	if [ -z "$_target" ]; then
		_target="$(ci_capture_targets | head -n 1)"
	fi
	[ -n "$_target" ] || ci_die "capture --probe: no scene to capture (nothing under res://scenes/ and no --target given)"
	ci_capture_run --target "$_target" --frames "$_frames" --fps "$_fps" --resolution "$_resolution" --name probe
}

ci_capture_run() {
	# Accept both `capture --target X --frames N` and `capture --target=X`.
	_target=""
	_frames=60
	_fps=30
	_resolution="960x540"
	_name=""
	while [ $# -gt 0 ]; do
		case "$1" in
			--target)
				[ $# -ge 2 ] || ci_die "capture: --target needs a res:// path"
				_target="$2"
				shift 2
				;;
			--target=*) _target="${1#--target=}"; shift ;;
			--frames)
				[ $# -ge 2 ] || ci_die "capture: --frames needs a number"
				_frames="$2"
				shift 2
				;;
			--frames=*) _frames="${1#--frames=}"; shift ;;
			--fps)
				[ $# -ge 2 ] || ci_die "capture: --fps needs a number"
				_fps="$2"
				shift 2
				;;
			--fps=*) _fps="${1#--fps=}"; shift ;;
			--resolution)
				[ $# -ge 2 ] || ci_die "capture: --resolution needs WxH"
				_resolution="$2"
				shift 2
				;;
			--resolution=*) _resolution="${1#--resolution=}"; shift ;;
			--name)
				[ $# -ge 2 ] || ci_die "capture: --name needs a value"
				_name="$2"
				shift 2
				;;
			--name=*) _name="${1#--name=}"; shift ;;
			*) ci_die "capture: unknown option $1" ;;
		esac
	done

	[ -n "$_target" ] || ci_die "capture: --target <res://path> is required"
	case "$_frames" in
		'' | *[!0-9]*) ci_die "capture: --frames must be a positive integer" ;;
	esac
	case "$_fps" in
		'' | *[!0-9]*) ci_die "capture: --fps must be a positive integer" ;;
	esac
	# A zero frame count would pass `--quit-after 0`, which tells Godot never to
	# quit: the run would only end when the wall-clock watchdog killed it.
	ci_is_positive_int "$_frames" || ci_die "capture: --frames must be greater than 0 (a 0 would disable --quit-after and run unbounded)"
	ci_is_positive_int "$_fps" || ci_die "capture: --fps must be greater than 0"
	ci_is_wxh "$_resolution" || ci_die "capture: --resolution must be <width>x<height> with positive integers, e.g. 960x540 (got '$_resolution')"

	ci_prepared_copy || return "$CI_FAIL"
	_res="$_target"
	case "$_target" in
		res://*) : ;;
		*) _res="$(ci_res_path "$_target")" ;;
	esac
	# The target must exist in the scratch copy, which mirrors the project.
	case "$_res" in
		res://*) _res_file="$CI_PROJECT_COPY/${_res#res://}" ;;
		*) _res_file="$_res" ;;
	esac
	if [ ! -e "$_res_file" ]; then
		ci_fail "capture target does not exist: $_res"
		ci_note "list scenes with 'ci.sh capture --list'. No capture stage is authored yet (PLAN.md M2.6/M5.5), so name an existing scene such as res://scenes/game.tscn."
		return "$CI_FAIL"
	fi
	# Scenes run with --scene; a script-driven capture stage runs with --script.
	case "$_res" in
		*.gd) _run_flag="--script" ;;
		*) _run_flag="--scene" ;;
	esac

	ci_capture_display_ok || {
		ci_fail "capture: no display available on this host; movie capture needs a rendering display driver"
		return "$CI_FAIL"
	}

	_stamp="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date -u +%s)"
	[ -n "$_name" ] || _name="$(printf '%s' "$_res" | sed 's|.*/||; s|\.tscn$||; s|\.gd$||')"
	mkdir -p "$CI_OUT/captures" 2>/dev/null || ci_die "cannot create $CI_OUT/captures"
	_out="$CI_OUT/captures/${_name}-${_stamp}.avi"

	ci_step "capture: $_res -> $(ci_relpath "$_out")"
	ci_info "frames=$_frames fps=$_fps requested resolution=$_resolution (deterministic: --fixed-fps)"

	# --- Requested resolution vs what the engine will actually record ---------
	# Measured against the pinned engine: Godot's movie writer records the
	# PROJECT VIEWPORT size, while `--resolution` only requests a window size.
	# A capture that silently records 1920x1080 when 960x540 was asked for breaks
	# the BENCHMARKS "four 960x540 panels" convention and M2.6/M5 capture
	# planning, so the viewport is set in the SCRATCH COPY (never the shared
	# checkout) and the recorded size is probed afterwards and must match.
	_scratch_cfg="$CI_PROJECT_COPY/project.godot"
	_project_vp="$(ci_project_viewport_size "$_scratch_cfg" 2>/dev/null || true)"
	ci_info "project viewport: ${_project_vp:-unknown} ($(ci_relpath "$_scratch_cfg") in the scratch copy)"
	if [ -z "$_project_vp" ]; then
		ci_warn "capture: cannot read the scratch project's viewport size; the requested resolution may not be honoured"
	elif [ "$_project_vp" != "$_resolution" ]; then
		_w="${_resolution%%x*}"
		_h="${_resolution##*x}"
		if ci_set_project_viewport_size "$_scratch_cfg" "$_w" "$_h"; then
			ci_info "viewport override applied to the scratch copy: $_project_vp -> $_resolution"
		else
			ci_fail "capture: cannot apply the requested viewport size to $(ci_relpath "$_scratch_cfg") (no viewport_width/viewport_height keys?)"
			ci_note "the shared checkout's project.godot was not modified"
			return "$CI_FAIL"
		fi
	fi
	# --write-movie forces --fixed-fps; --quit-after bounds the run.
	ci_run_godot capture --path "$CI_PROJECT_COPY" "$_run_flag" "$_res" \
		--write-movie "$_out" --fixed-fps "$_fps" --quit-after "$_frames" \
		--resolution "$_resolution"
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "capture exited $CI_LAST_EXIT"
		ci_log_error_lines "$CI_LAST_LOG" | sed 's/^/    /'
		return "$CI_FAIL"
	fi
	ci_log_gate "$CI_LAST_LOG" || return "$CI_FAIL"
	if [ ! -s "$_out" ]; then
		ci_fail "capture produced no output file: $_out"
		return "$CI_FAIL"
	fi
	_size="$(wc -c <"$_out" 2>/dev/null | tr -d ' ')"

	# What was ACTUALLY recorded, not what was requested. Without ffprobe the
	# size is reported as unverified rather than assumed correct.
	_recorded="$(ci_probe_video_size "$_out" 2>/dev/null || true)"
	if [ -z "$_recorded" ]; then
		ci_warn "recorded resolution could not be verified (ffprobe unavailable or no video stream); requested $_resolution"
		ci_report "capture result=pass target=$_res output=$_out bytes=$_size requested=$_resolution recorded=unverified"
		ci_ok "capture: PASS ($_size bytes at $(ci_relpath "$_out"), recorded resolution unverified)"
		grep -E 'frames at|recorded in' "$CI_LAST_LOG" 2>/dev/null | sed 's/^/    /'
		return "$CI_OK"
	fi
	if [ "$_recorded" != "$_resolution" ]; then
		ci_fail "capture recorded $_recorded but $_resolution was requested"
		ci_note "Godot's movie writer uses the project viewport size; '--resolution' only requests a window size."
		ci_note "This tooling sets the scratch copy's viewport before recording. If it still disagrees, the engine's"
		ci_note "movie-writer behaviour changed: record the finding instead of shipping a mis-sized capture."
		ci_report "capture result=fail reason=recorded-resolution target=$_res requested=$_resolution recorded=$_recorded output=$_out"
		return "$CI_FAIL"
	fi

	ci_ok "capture: PASS ($_size bytes at $(ci_relpath "$_out"), recorded $_recorded as requested)"
	grep -E 'frames at|recorded in' "$CI_LAST_LOG" 2>/dev/null | sed 's/^/    /'
	ci_report "capture result=pass target=$_res output=$_out bytes=$_size requested=$_resolution recorded=$_recorded"
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# export
# ---------------------------------------------------------------------------
# The required native targets (docs/TECHNICAL_DESIGN.md "Packaging and
# operations") and their Godot preset `platform=` values live in
# lib/common.sh: CI_EXPORT_PLATFORMS, ci_preset_platform_for and
# ci_preset_platform_coverage. The names differ from the preset values
# ("Windows" is platform="Windows Desktop" in export_presets.cfg), so the
# coverage check must go through the mapping rather than compare directly.
cmd_export() {
	_sub="${1:-}"
	[ -n "$_sub" ] && shift
	_mode="release"
	while [ $# -gt 0 ]; do
		case "$1" in
			--mode)
				[ $# -ge 2 ] || ci_die "export: --mode needs debug or release"
				_mode="$2"
				shift 2
				;;
			--mode=*) _mode="${1#--mode=}"; shift ;;
			*) break ;;
		esac
	done
	case "$_mode" in
		debug | release) : ;;
		*) ci_die "export: --mode must be debug or release (got '$_mode')" ;;
	esac

	case "$_sub" in
		--check | check) ci_export_check "$_mode" ;;
		--list-presets | list-presets) ci_export_list "$@" ;;
		--export | export) ci_export_build "$_mode" "$@" ;;
		'') ci_die "export: no mode given. Use --check, --list-presets or --export <preset> --out <file> (see --help)." ;;
		*) ci_die "export: unknown mode '$_sub'" ;;
	esac
}

# ci_export_templates_check <templates-root> <mode> <export_presets.cfg> :
# verifies that the template tree holds the template every REQUIRED target
# needs, for the architecture that target's preset declares. Prints one
# ci_ok/ci_fail line per covering preset and returns CI_OK/CI_FAIL.
#
# Two findings this closes, both measured against the pinned engine:
#   E1 - the engine reads <user data dir>/export_templates/<version>.stable and
#        ignores $GODOT_TEMPLATES_DIR, so the tree passed in here must be the
#        engine's own (the caller decides which directory that is).
#   E2 - a presence check that accepted ANY architecture passed a tree holding
#        only the 32-bit Windows and Linux templates while both presets declare
#        x86_64; the export then fails. The required file is now derived from
#        the preset's binary_format/architecture, and an empty file is refused
#        (a zero-byte template is corrupt and cannot be exported).
# Variables are prefixed (_etc_*) so no caller state is clobbered.
ci_export_templates_check() {
	_etc_root="$1"
	_etc_mode="$2"
	_etc_cfg="$3"
	_etc_rc="$CI_OK"

	if [ ! -f "$_etc_cfg" ]; then
		ci_fail "templates: no export_presets.cfg at $_etc_cfg, so the required templates cannot be determined"
		return "$CI_FAIL"
	fi

	_tver="${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable"
	_vtxt="$(head -n 1 "$_etc_root/$_tver/version.txt" 2>/dev/null)"
	if [ "$_vtxt" = "$_tver" ]; then
		ci_ok "templates: version.txt reports $_tver in $(ci_relpath "$_etc_root")"
	else
		ci_fail "templates: version.txt reports '$_vtxt' in $(ci_relpath "$_etc_root")/$_tver (expected $_tver)"
		_etc_rc="$CI_FAIL"
	fi

	_etc_table="$(ci_preset_table "$_etc_cfg" 2>/dev/null | tr '\t' '|')"
	while IFS='|' read -r _etc_idx _etc_name _etc_platform; do
		[ -n "$_etc_idx" ] || continue
		# Only presets that cover a REQUIRED target constrain the templates;
		# ci_preset_platform_coverage reports the targets themselves.
		_etc_req=""
		for _etc_r in $CI_EXPORT_PLATFORMS; do
			if [ "$(ci_preset_platform_for "$_etc_r")" = "$_etc_platform" ]; then
				_etc_req="$_etc_r"
				break
			fi
		done
		[ -n "$_etc_req" ] || continue

		_etc_arch="$(ci_preset_architecture "$_etc_cfg" "$_etc_idx" 2>/dev/null)"
		if [ -z "$_etc_arch" ]; then
			ci_fail "templates: preset '$_etc_name' ($_etc_platform) declares no binary_format/architecture, so the required template cannot be determined (declare it; do not rely on the engine default)"
			_etc_rc="$CI_FAIL"
			continue
		fi
		_etc_files="$(ci_template_files_for "$_etc_req" "$_etc_arch" "$_etc_mode" 2>/dev/null)"
		if [ -z "$_etc_files" ]; then
			ci_fail "templates: preset '$_etc_name' declares architecture '$_etc_arch', which Godot does not accept for $_etc_req (accepted: $(ci_template_architectures "$_etc_req" 2>/dev/null | tr '\n' ' '))"
			_etc_rc="$CI_FAIL"
			continue
		fi

		_etc_found=""
		for _etc_f in $_etc_files; do
			if [ -s "$_etc_root/$_tver/$_etc_f" ]; then
				_etc_found="$_etc_found $_etc_f"
			fi
		done
		if [ -n "$_etc_found" ]; then
			ci_ok "templates: $_etc_req preset '$_etc_name' (architecture=$_etc_arch, mode=$_etc_mode) ->$_etc_found"
		else
			ci_fail "templates: $_etc_req preset '$_etc_name' (architecture=$_etc_arch, mode=$_etc_mode) -> none of [$(printf '%s ' $_etc_files)] in $(ci_relpath "$_etc_root")/$_tver"
			_etc_rc="$CI_FAIL"
		fi

		# The official macOS template ships ONE universal archive, so an arm64 or
		# x86_64 request is a build-time failure the check cannot see here. Say so
		# instead of letting the file presence look like coverage.
		if [ "$_etc_req" = "macOS" ] && [ "$_etc_arch" != "universal" ]; then
			ci_warn "templates: macOS preset '$_etc_name' requests architecture '$_etc_arch'; the official 4.7.2 macOS template (macos.zip) ships only a universal binary, so the build step will fail unless a custom_template is configured"
		fi
	done <<EOF
$_etc_table
EOF
	return "$_etc_rc"
}

ci_export_check() {
	_mode="$1"
	_rc="$CI_OK"
	ci_step "export preparation (mode=$_mode)"
	ci_check_engine_pin || _rc="$CI_FAIL"

	_cfg="$CI_PROJECT/export_presets.cfg"
	if [ ! -f "$_cfg" ]; then
		ci_fail "export presets: no export_presets.cfg at the project root"
		ci_note "Native export preparation is not implemented yet (PLAN.md M0.5/M9.1)."
		ci_note "Add export_presets.cfg through the editor's Project > Export dialog (or hand-author it),"
		ci_note "then re-run 'ci.sh export --check'. Until then, no export is claimed to work."
		ci_report "export-check mode=$_mode result=fail reason=no-presets"
		ci_fail "export preparation: FAIL"
		return "$CI_FAIL"
	fi

	_presets="$(ci_preset_table "$_cfg")"
	if [ -z "$_presets" ]; then
		ci_fail "export presets: export_presets.cfg has no [preset.N] sections"
		ci_report "export-check mode=$_mode result=fail reason=no-preset-sections"
		ci_fail "export preparation: FAIL"
		return "$CI_FAIL"
	fi
	ci_ok "export presets: $(printf '%s\n' "$_presets" | grep -c .) preset(s) declared"
	printf '%s\n' "$_presets" | sed 's/^/    /'
	# Map each required target to the platform value Godot writes in a preset
	# before looking for it, so a covered target is not reported missing
	# ("Windows" -> platform="Windows Desktop").
	ci_preset_platform_coverage "$_cfg" || _rc="$CI_FAIL"

	# Templates: verified where the ENGINE reads them, not where an environment
	# variable points. Measured against the pinned engine: GODOT_TEMPLATES_DIR is
	# not read at all (the name does not appear in the binary, and an export with
	# it set while the engine's own directory is empty fails with "No export
	# template found at the expected path" under that directory). Opus recheck
	# finding E1 is exactly that a check honouring the variable passed a tree the
	# engine then refused to export, so the variable is only ever reported.
	_edir="$(ci_templates_engine_dir || true)"
	_envdir="$(ci_templates_env_dir || true)"
	_tver="${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable"
	if [ -z "$_edir" ]; then
		ci_fail "export templates: cannot determine the engine's user-data directory (HOME/APPDATA unset?)"
		_rc="$CI_FAIL"
	else
		if [ -n "$_envdir" ] && [ "$_envdir" != "$_edir" ]; then
			ci_warn "GODOT_TEMPLATES_DIR=$_envdir is NOT read by the engine; the check below verifies the engine's own directory instead ($_edir)"
			ci_note "install the templates into $_edir/$_tver (the CI workflow does exactly that, after verifying the publisher's digest)"
		fi
		ci_info "engine template directory: $_edir"
		ci_export_templates_check "$_edir" "$_mode" "$_cfg" || _rc="$CI_FAIL"
	fi

	ci_note "A successful export is not a verified release package: PLAN.md M9.2 still requires launching it on each target OS."
	ci_report "export-check mode=$_mode result=$([ "$_rc" -eq 0 ] && printf pass || printf fail)"
	[ "$_rc" -eq 0 ] && ci_ok "export preparation: PASS" || ci_fail "export preparation: FAIL"
	return "$_rc"
}

ci_export_list() {
	_cfg="$CI_PROJECT/export_presets.cfg"
	[ -f "$_cfg" ] || ci_die "no export_presets.cfg at $CI_PROJECT"
	_presets="$(ci_preset_table "$_cfg")"
	[ -n "$_presets" ] || ci_die "export_presets.cfg has no [preset.N] sections"
	case "${1:-}" in
		--format | names) printf '%s\n' "$_presets" | cut -f2 ;;
		*) printf '%s\n' "$_presets" ;;
	esac
}

# ---------------------------------------------------------------------------
# Export destination locking (Sol recheck 675ec1c finding 1)
# ---------------------------------------------------------------------------
# Robust OS advisory locks on persistent lock FILES. `<destination>.ci-lock`
# is created without truncation when absent; its bytes are never written. The
# kernel releases the lock automatically when the owning process exits,
# including on a crash, so a stale lock never blocks a later export. No lock
# path is ever deleted or unlinked by this tool. Pre-existing regular files at
# a lock path are preserved byte-for-byte and merely locked; a pre-existing
# symlink or non-regular path is refused, never followed or removed.
_CI_LOCK_TOOL="$(ci_lock_tool)" || _CI_LOCK_TOOL=""
_CI_LOCK_HELD=""

ci_export_build() {
	_mode="$1"
	shift
	# Verdict appends in this path must be bound to the reserved inode; never
	# fall back to a create-on-append if identity binding was impossible.
	CI_REPORT_REQUIRE_BOUND=1
	_preset=""
	_out=""
	# `export --export <preset> --out <file>` and `export --export --preset <name>`
	# are both accepted.
	if [ $# -gt 0 ]; then
		case "$1" in
			--*) : ;;
			*) _preset="$1"; shift ;;
		esac
	fi
	while [ $# -gt 0 ]; do
		case "$1" in
			--preset)
				[ $# -ge 2 ] || ci_die "export --export: --preset needs a name"
				_preset="$2"
				shift 2
				;;
			--preset=*) _preset="${1#--preset=}"; shift ;;
			--out)
				[ $# -ge 2 ] || ci_die "export --export: --out needs a file path"
				_out="$2"
				shift 2
				;;
			--out=*) _out="${1#--out=}"; shift ;;
			*) ci_die "export --export: unknown option $1" ;;
		esac
	done
	[ -n "$_preset" ] || ci_die "export --export: --preset <name> is required"
	[ -n "$_out" ] || ci_die "export --export: --out <file> is required (the correct extension depends on the preset platform)"

	# Canonicalise --out against the CALLER's directory BEFORE invoking the
	# engine. Godot resolves a relative export path against --path (the scratch
	# project), so a relative --out silently lands in tools/ci/out/project-copy/
	# while this wrapper looks for it in the caller's directory -- reproduced
	# locally for all three presets as exit 0 followed by "export produced no
	# output". ci_abs_path resolves the result with filesystem semantics, so a
	# ".." after a symlink follows the target's parent as the OS would.
	case "$_out" in
		/*) : ;;
		*) _out="${PWD:-$(pwd)}/$_out" ;;
	esac
	mkdir -p "$(dirname "$_out")" 2>/dev/null || ci_die "cannot create output directory for $_out"
	_out="$(ci_abs_path "$_out")"

	_cfg="$CI_PROJECT/export_presets.cfg"
	[ -f "$_cfg" ] || {
		ci_fail "export --export: no export_presets.cfg at the project root; native export preparation is not implemented yet (PLAN.md M0.5/M9.1)"
		return "$CI_FAIL"
	}
	if ! ci_export_list names | grep -Fqx -- "$_preset"; then
		ci_fail "export --export: preset '$_preset' is not declared in export_presets.cfg"
		ci_note "declared presets: $(ci_export_list names | tr '\n' ' ')"
		return "$CI_FAIL"
	fi

	# Give this invocation preset-specific log/report names. Each ci.sh process
	# starts CI_LOG_SEQ at 0, so without this every preset overwrites the
	# previous preset's export-2-export.log and the evidence for earlier presets
	# disappears from the uploaded logs.
	_slug="$(ci_preset_slug "$_preset")"
	[ -n "$_slug" ] || _slug="preset"
	CI_RUN_NAME="export-$_slug"
	# ci_init_report ran before dispatch and therefore used the generic command
	# name. Give the already-written report the same preset-specific name as the
	# logs so two presets can never share an evidence file. Publication is
	# create-only at the exact destination (ci_link_create_only): a regular
	# file, dangling symlink, directory or symlink-to-directory occupant is
	# refused instead of written through or into, and the successful link leaves
	# one inode behind both names so the parent/worker handoff stays coherent.
	# A failure here aborts before the engine writes anything: continuing would
	# let an export exit 0 while its verdict landed nowhere.
	if ! _ci_assert_publishable_report; then
		return "$CI_FAIL"
	fi
	if ! _ci_verify_report_identity; then
		return "$CI_FAIL"
	fi
	_new_report="$CI_OUT/reports/export-${_slug}-${CI_ATTEMPT_ID}.txt"
	_pub_rc=0
	ci_publish_report_exclusive "$CI_REPORT" "$_new_report" || _pub_rc=$?
	if [ "$_pub_rc" -ne 0 ]; then
		if [ "$_pub_rc" -eq 2 ]; then
			ci_fail "export --export: cannot publish the preset-specific report at $_new_report: hard-link publication failed for a non-collision reason (missing/broken python3 or ln -T, permission, cross-device or unwritable path)"
		else
			ci_fail "export --export: cannot publish the preset-specific report at $_new_report; the name is occupied by something that is not this attempt's report"
		fi
		ci_note "refusing to continue without a writable per-attempt verdict; the attempt keeps its report at $CI_REPORT"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=report-publication-failed output=$_out report=$_new_report"
		return "$CI_FAIL"
	fi
	CI_REPORT="$_new_report"

	# Sidecar path, derived from the output BASENAME so a dot in a directory
	# component cannot move it. Computed before the engine runs.
	_pck="$(ci_export_sidecar_for_out "$_out")"

	# Reject destinations inside the reserved ".ci-lock" namespace. Lock files
	# are "<destination>.ci-lock"; an output ending in .ci-lock would itself be
	# another invocation's lock file, letting two cooperating exports enter the
	# engine and one overwrite the other's empty lock with package bytes. The
	# early guard already refused this before the engine version probe; keep the
	# canonical checks on each path separately under the real parsed values.
	if ci_export_path_in_lock_namespace "$_out"; then
		ci_fail "export --export: destination is inside the reserved .ci-lock lock namespace: $_out (choose another output name)"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-namespace output=$_out"
		return "$CI_FAIL"
	fi
	if ci_export_path_in_lock_namespace "$_pck"; then
		ci_fail "export --export: sidecar destination is inside the reserved .ci-lock lock namespace: $_pck (choose another output name)"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-namespace output=$_out"
		return "$CI_FAIL"
	fi

	# Validate the lock namespace and lock paths here for a fast, structured
	# failure. The worker re-checks under its own process and acquires the fds.
	_wait="${CI_EXPORT_LOCK_WAIT:-900}"
	case "$_wait" in '' | *[!0-9]*) _wait=900 ;; esac
	if [ "$_out" = "$_pck" ]; then
		_lock_list="$_out.ci-lock"
	else
		_lock_list="$(printf '%s.ci-lock\n%s.ci-lock\n' "$_out" "$_pck" | LC_ALL=C sort)"
	fi
	while IFS= read -r _lp; do
		[ -n "$_lp" ] || continue
		_ci_lock_precheck "$_lp" || {
			ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-path-invalid lock=$_lp"
			return "$CI_FAIL"
		}
	done <<EOF
$_lock_list
EOF
	if [ -z "$_CI_LOCK_TOOL" ]; then
		ci_fail "export --export: neither flock(1) nor lockf(1) is available; refusing to export without an exclusive lock"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-tool-missing"
		return "$CI_FAIL"
	fi
	_saved_report_env="${ROADSTORM_CI_REPORT:-}"
	export ROADSTORM_CI_REPORT="$CI_REPORT" ROADSTORM_CI_ATTEMPT_ID="$CI_ATTEMPT_ID" \
		ROADSTORM_CI_REPORT_IDENTITY="$CI_REPORT_IDENTITY" \
		ROADSTORM_CI_REPORT_FD="$CI_REPORT_FD"
	_attempt_slug="${_slug}-${CI_ATTEMPT_ID}"
	export ROADSTORM_CI_LOG_BASE="$CI_OUT/logs/export-${_attempt_slug}"
	export ROADSTORM_CI_COPY_BASE="$CI_OUT/attempts/export-${_attempt_slug}/project-copy"
	export CI_STRICT_WARNINGS="${CI_STRICT_WARNINGS:-0}" CI_TIMEOUT_DEFAULT="${CI_TIMEOUT_DEFAULT:-300}"
	_shq() {
		printf "'%s'" "$(printf '%s' "$1" | sed "s/'/'\\\\''/g")"
	}
	_source_sha_args=""
	[ -n "${ROADSTORM_SOURCE_SHA:-}" ] && _source_sha_args="--source-sha $(_shq "$ROADSTORM_SOURCE_SHA")"
	_inner_cmd="$(_shq "$CI_TOOLS_DIR/ci.sh") --project $(_shq "$CI_PROJECT") --godot $(_shq "$GODOT_BIN") --out $(_shq "$CI_OUT") $_source_sha_args __export-inner $(_shq "$_preset") $(_shq "$_mode") $(_shq "$_out")"
	# Restore the caller-visible report pointer after the worker handoff:
	# leaving ROADSTORM_CI_REPORT exported would suppress this process's own
	# final `report:` line even though it did not create that file.
	eval "$_inner_cmd"
	_inner_rc=$?
	_ci_close_report_fd
	if [ -n "$_saved_report_env" ]; then
		export ROADSTORM_CI_REPORT="$_saved_report_env"
	else
		unset ROADSTORM_CI_REPORT
	fi
	return "$_inner_rc"
}

# _ci_lock_precheck <path> : refuse symlinks/non-regular pre-existing lock paths.
_ci_lock_precheck() {
	_lpc="$1"
	if [ -L "$_lpc" ]; then
		ci_fail "export --export: refusing to follow existing symlink lock path: $_lpc (remove or replace it manually)"
		return "$CI_FAIL"
	fi
	if [ -e "$_lpc" ] && [ ! -f "$_lpc" ]; then
		ci_fail "export --export: refusing to use non-regular lock path: $_lpc (remove or replace it manually)"
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# _ci_lock_acquire_fd <fd> <path> <timeout> : acquire an in-process advisory
# lock on an already-open descriptor. Keeping the fd in this shell means the
# kernel releases the lock when the exporting process exits, is signalled or
# crashes; no external locker process or inherited watchdog holds it alive.
_ci_lock_acquire_fd() {
	_af_fd="$1"; _af_file="$2"; _af_wait="$3"
	_af_err="$CI_LOG_DIR/export-lock-error.log"
	: >"$_af_err" 2>/dev/null
	case "$_CI_LOCK_TOOL" in
		flock) flock -x -w "$_af_wait" "$_af_fd" 2>"$_af_err" ;;
		lockf) lockf -s -t "$_af_wait" "$_af_fd" 2>"$_af_err" ;;
		*) ci_die "unknown lock tool: $_CI_LOCK_TOOL" ;;
	esac
	_af_rc=$?
	if [ "$_af_rc" -ne 0 ]; then
		_af_msg="$(cat "$_af_err" 2>/dev/null)"
		ci_fail "export --export: timed out after ${_af_wait}s waiting for lock $_af_file (tool $_CI_LOCK_TOOL rc $_af_rc); another export is still active or the lock path is not writable"
		[ -n "$_af_msg" ] && printf '%s\n' "$_af_msg" | sed 's/^/    /'
		ci_report "export result=fail reason=lock-timeout lock=$_af_file wait=$_af_wait tool=$_CI_LOCK_TOOL rc=$_af_rc"
		return "$CI_FAIL"
	fi
	_CI_LOCK_HELD="$_CI_LOCK_HELD $_af_fd"
	return "$CI_OK"
}

# Engine export lock. The destination locks above keep two exports off one
# output, but the engine also stages every export in its own temp directory,
# which ignores TMPDIR and HOME (ci_engine_temp_dir): tmpproject.binary for all
# platforms, <config/name>/ and _lipo/ for macOS, _tmp.ico for Windows. Two
# concurrent exports by one user therefore erased each other's macOS bundle
# mid-signing ("CodeSign: Failed to process nested resources",
# "rename_error != 0"; docs/evidence/ci-reliability-20261207.md). The engine
# call is serialized by the shared ci_engine_export_lock_take (lib/common.sh),
# which tools/export_smoke/run_export_smoke.sh uses too. Like the destination
# locks, fd 6 is listed in _CI_LOCK_HELD so the watchdog closes it.
_ci_engine_export_lock_take() {
	if ! ci_engine_export_lock_take; then
		ci_fail "export --export: $CI_ENGINE_LOCK_DETAIL"
		ci_report "export result=fail preset=$1 mode=$2 reason=$CI_ENGINE_LOCK_REASON lock=${CI_ENGINE_LOCK_FILE:-none} wait=$CI_ENGINE_LOCK_WAIT tool=${CI_ENGINE_LOCK_TOOL:-none}"
		return "$CI_FAIL"
	fi
	_CI_LOCK_HELD="$_CI_LOCK_HELD 6"
	[ "$CI_ENGINE_LOCK_WAITED" -gt 0 ] &&
		ci_note "export: waited ${CI_ENGINE_LOCK_WAITED}s for the engine export lock $CI_ENGINE_LOCK_FILE (another export was using the engine's temp directory)"
	return "$CI_OK"
}

_ci_engine_export_lock_release() {
	ci_engine_export_lock_release
	_el_left=""
	for _el_fd in $_CI_LOCK_HELD; do
		[ "$_el_fd" = 6 ] || _el_left="$_el_left $_el_fd"
	done
	_CI_LOCK_HELD="$_el_left"
}

# ci_print_export_failure_log <logfile> : print the whole captured engine log,
# indented. Godot's export configuration errors are multi-line and indented;
# filtering to anchored ERROR lines alone hid the reason in hosted run
# 45921573623. Called only on a failed export; never replaces the verdict.
ci_print_export_failure_log() {
	_pfl="$1"
	[ -f "$_pfl" ] || return 0
	ci_note "full engine log ($_pfl):"
	sed 's/^/    /' "$_pfl"
	return 0
}

ci_export_build_inner() {
	_preset="$1"
	_mode="$2"
	_out="$3"
	CI_REPORT_REQUIRE_BOUND=1
	_cfg="$CI_PROJECT/export_presets.cfg"
	[ -f "$_cfg" ] || {
		ci_fail "export --export: no export_presets.cfg at the project root"
		return "$CI_FAIL"
	}
	if ! ci_export_list names | grep -Fqx -- "$_preset"; then
		ci_fail "export --export: preset '$_preset' is not declared in export_presets.cfg"
		return "$CI_FAIL"
	fi
	_slug="$(ci_preset_slug "$_preset")"
	[ -n "$_slug" ] || _slug="preset"
	CI_RUN_NAME="export-$_slug"
	# Same exact-destination create-only publication as the outer path: a
	# direct __export-inner call must not replace an existing report path
	# either, and must abort before any lock or engine write if it cannot.
	if ! _ci_assert_publishable_report; then
		return "$CI_FAIL"
	fi
	if ! _ci_verify_report_identity; then
		return "$CI_FAIL"
	fi
	_new_report="$CI_OUT/reports/export-${_slug}-${CI_ATTEMPT_ID}.txt"
	_pub_rc=0
	ci_publish_report_exclusive "$CI_REPORT" "$_new_report" || _pub_rc=$?
	if [ "$_pub_rc" -ne 0 ]; then
		if [ "$_pub_rc" -eq 2 ]; then
			ci_fail "export --export: cannot publish the preset-specific report at $_new_report: hard-link publication failed for a non-collision reason (missing/broken python3 or ln -T, permission, cross-device or unwritable path)"
		else
			ci_fail "export --export: cannot publish the preset-specific report at $_new_report; the name is occupied by something that is not this attempt's report"
		fi
		ci_note "refusing to continue without a writable per-attempt verdict; the attempt keeps its report at $CI_REPORT"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=report-publication-failed output=$_out report=$_new_report"
		return "$CI_FAIL"
	fi
	CI_REPORT="$_new_report"
	_pck="$(ci_export_sidecar_for_out "$_out")"

	# Reserved lock namespace must be rejected even for a direct worker call,
	# and the early guard has already done so before any engine invocation. Check
	# each path separately, exactly like the outer path: concatenating the
	# lowercased names lets an output ending in .ci-lock hide behind a sidecar
	# suffix that does not (e.g. out=name.ci-lock, pck=name.pck), so the
	# combined string no longer ends in .ci-lock and the guard would bypass.
	if ci_export_path_in_lock_namespace "$_out"; then
		ci_fail "export --export: destination is inside the reserved .ci-lock lock namespace: $_out (choose another output name)"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-namespace output=$_out"
		return "$CI_FAIL"
	fi
	if ci_export_path_in_lock_namespace "$_pck"; then
		ci_fail "export --export: sidecar destination is inside the reserved .ci-lock lock namespace: $_pck (choose another output name)"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-namespace output=$_out"
		return "$CI_FAIL"
	fi

	# Validate the package inventory capability BEFORE taking locks, preparing a
	# scratch copy or invoking the writer. On a Python-less Linux host the report
	# may still be linkable via ln -T, but an export whose package cannot be
	# verified must not write a package first.
	if ! _ci_assert_inventory_capable "$_preset" "$_mode" "$_out"; then
		return "$CI_FAIL"
	fi

	# Acquire both destination locks IN THIS PROCESS before the stale-output
	# check. fd-form flock/lockf associate the advisory lock with the open file
	# description held by this shell, so the kernel releases it when the actual
	# export process exits, is signalled or crashes -- including cases where an
	# engine watchdog child would otherwise inherit an external locker's fd.
	_wait="${CI_EXPORT_LOCK_WAIT:-900}"
	case "$_wait" in '' | *[!0-9]*) _wait=900 ;; esac
	if [ "$_out" = "$_pck" ]; then
		_lock_list="$_out.ci-lock"
	else
		_lock_list="$(printf '%s.ci-lock\n%s.ci-lock\n' "$_out" "$_pck" | LC_ALL=C sort)"
	fi
	while IFS= read -r _lp; do
		[ -n "$_lp" ] || continue
		_ci_lock_precheck "$_lp" || {
			ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-path-invalid lock=$_lp"
			return "$CI_FAIL"
		}
	done <<EOF
$_lock_list
EOF
	if [ -z "$_CI_LOCK_TOOL" ]; then
		ci_fail "export --export: neither flock(1) nor lockf(1) is available; refusing to export without an exclusive lock"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-tool-missing"
		return "$CI_FAIL"
	fi
	_lock1="$(printf '%s\n' "$_lock_list" | head -n 1)"
	if ! exec 9>>"$_lock1"; then
		ci_fail "export --export: cannot open lock file $_lock1"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-open-failed lock=$_lock1"
		return "$CI_FAIL"
	fi
	if ! _ci_lock_acquire_fd 9 "$_lock1" "$_wait"; then
		exec 9>&-
		return "$CI_FAIL"
	fi
	if [ "$_out" != "$_pck" ]; then
		_lock2="$(printf '%s\n' "$_lock_list" | tail -n 1)"
		if ! exec 8>>"$_lock2"; then
			ci_fail "export --export: cannot open lock file $_lock2"
			_ci_close_lock_fds
			ci_report "export result=fail preset=$_preset mode=$_mode reason=lock-open-failed lock=$_lock2"
			return "$CI_FAIL"
		fi
		if ! _ci_lock_acquire_fd 8 "$_lock2" "$_wait"; then
			_ci_close_lock_fds
			return "$CI_FAIL"
		fi
	fi
	trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_close_report_fd; _ci_close_lock_fds' EXIT
	trap '_ci_handle_signal 130' INT TERM HUP

	# Under the lock: refuse to reuse an output path that already holds a file
	# or sidecar (Opus R2). Without this, a later engine run that silently
	# writes nothing would be validated against the PREVIOUS package and its
	# inventory would pass on old bytes. ci.sh never deletes or replaces
	# existing user outputs: the caller moves/removes them explicitly.
	_stale=""
	{ [ -e "$_out" ] || [ -L "$_out" ]; } && _stale="$_out"
	if [ -z "$_stale" ]; then
		{ [ -e "$_pck" ] || [ -L "$_pck" ]; } && _stale="$_pck"
	fi
	if [ -n "$_stale" ]; then
		ci_fail "export --export: refusing to overwrite existing output: $_stale"
		ci_note "ci.sh never deletes or replaces existing outputs; move or remove it and re-run"
		ci_report "export result=fail preset=$_preset mode=$_mode reason=output-exists output=$_out"
		return "$CI_FAIL"
	fi

	ci_prepared_copy || return "$CI_FAIL"
	_flag="--export-release"
	[ "$_mode" = "debug" ] && _flag="--export-debug"
	ci_step "export: preset '$_preset' ($_mode) -> $_out"
	_ci_engine_export_lock_take "$_preset" "$_mode" || return "$CI_FAIL"
	ci_run_godot export --headless --path "$CI_PROJECT_COPY" "$_flag" "$_preset" "$_out"
	_ci_engine_export_lock_release
	if [ "$CI_LAST_EXIT" -ne 0 ]; then
		ci_fail "export exited $CI_LAST_EXIT"
		ci_print_export_failure_log "$CI_LAST_LOG"
		ci_report "export result=fail preset=$_preset exit=$CI_LAST_EXIT"
		return "$CI_FAIL"
	fi
	ci_log_gate "$CI_LAST_LOG" || {
		ci_print_export_failure_log "$CI_LAST_LOG"
		ci_report "export result=fail preset=$_preset reason=engine-errors"
		return "$CI_FAIL"
	}
	if [ ! -s "$_out" ]; then
		ci_fail "export produced no output: $_out"
		ci_note "the engine exited 0 and its log was checked; if --out was relative, it has been resolved against the caller's directory ($PWD), not the scratch copy"
		ci_print_export_failure_log "$CI_LAST_LOG"
		ci_report "export result=fail preset=$_preset reason=no-output"
		return "$CI_FAIL"
	fi

	# The package is more than its main file (Opus recheck finding E3). With
	# binary_format/embed_pck=false Godot writes a sidecar .pck NEXT TO the
	# output, with the output's extension replaced -- measured against the pinned
	# engine: the Linux preset (embed_pck=false) writes "<out>.pck", the Windows
	# preset (which does not declare the key, so the engine default applies) also
	# writes "<name>.pck", and the macOS preset embeds the .pck inside the app
	# bundle in the .zip and writes no sidecar. On Linux the main binary IS the
	# pinned stock template -- its digest identifies no game content at all,
	# while the .pck carries the project -- so hashing only the main file proved
	# nothing about what was built. The sidecar is required when the preset
	# declares it, and hashed whenever it is written.
	_idx="$(ci_preset_index_for "$_cfg" "$_preset" 2>/dev/null)"
	_embed=""
	[ -n "$_idx" ] && _embed="$(ci_preset_field "$_cfg" "$_idx" binary_format/embed_pck 2>/dev/null)"
	_size="$(wc -c <"$_out" 2>/dev/null | tr -d ' ')"
	_sha="$(ci_sha256 "$_out")"
	_pck_note=""
	_pass_msg=""
	_pass_fields=""
	if [ -e "$_pck" ]; then
		if [ ! -s "$_pck" ]; then
			ci_fail "export wrote an empty sidecar .pck: $_pck (the package carries no project data)"
			ci_report "export result=fail preset=$_preset reason=empty-pck"
			return "$CI_FAIL"
		fi
		_pck_size="$(wc -c <"$_pck" 2>/dev/null | tr -d ' ')"
		_pck_sha="$(ci_sha256 "$_pck")"
		_pck_note="; pck $_pck ($_pck_size bytes, sha256 $_pck_sha)"
		_pass_msg="PASS (main $_out $_size bytes, sha256 $_sha$_pck_note)"
		_pass_fields="output=$_out bytes=$_size sha256=$_sha pck=$_pck pck_bytes=$_pck_size pck_sha256=$_pck_sha embed_pck=${_embed:-not-declared}"
	elif [ "$_embed" = "false" ]; then
		# Declared, and then missing: the package was not produced as configured.
		ci_fail "export: preset '$_preset' declares binary_format/embed_pck=false but no sidecar .pck was written next to $_out (expected $_pck)"
		ci_note "a package whose .pck is missing carries no project data; do not treat the main file alone as the build"
		ci_report "export result=fail preset=$_preset reason=missing-pck output=$_out bytes=$_size"
		return "$CI_FAIL"
	else
		_pck_note="; no sidecar .pck was written (binary_format/embed_pck=${_embed:-not declared}; the macOS preset embeds the .pck inside the app bundle)"
		_pass_msg="PASS (main $_out $_size bytes, sha256 $_sha$_pck_note)"
		_pass_fields="output=$_out bytes=$_size sha256=$_sha embed_pck=${_embed:-not-declared} sidecar_pck=absent"
	fi

	# Re-read the produced package with the project's own pack inventory
	# (tools/export_smoke/lib/pack_inventory.py): it verifies the .pck parses,
	# every pack entry's MD-5 matches its bytes, no excluded development-only
	# path reappeared and every required runtime resource is present. This makes
	# E4 an actual check on packages CI uploads, not only on export-smoke runs.
	# --snapshot is deliberately omitted: CI exports the clean checkout, while
	# byte-for-byte source comparison belongs to the frozen export-smoke
	# candidate. The report goes under $CI_OUT/reports, which the narrowed
	# export-logs artifact uploads.
	_inv_plat=""
	_inv_platform_line="$(ci_preset_table "$_cfg" 2>/dev/null | awk -F'\t' -v n="$_preset" '$2 == n { print $3; exit }')"
	case "$_inv_platform_line" in
		macOS) _inv_plat=macOS ;;
		"Windows Desktop") _inv_plat=Windows ;;
		Linux) _inv_plat=Linux ;;
	esac
	_inv_script="$CI_TOOLS_DIR/../export_smoke/lib/pack_inventory.py"
	[ -f "$_inv_script" ] || _inv_script="$CI_PROJECT/tools/export_smoke/lib/pack_inventory.py"
	if [ -z "$_inv_plat" ]; then
		ci_fail "export: cannot map preset '$_preset' to a pack-inventory platform"
		ci_report "export result=fail preset=$_preset reason=unknown-inventory-platform"
		return "$CI_FAIL"
	fi
	if [ ! -f "$_inv_script" ]; then
		ci_fail "export: package inventory tool is missing: $_inv_script (cannot verify the package contents)"
		ci_report "export result=fail preset=$_preset reason=inventory-tool-missing"
		return "$CI_FAIL"
	fi
	if ! command -v python3 >/dev/null 2>&1; then
		ci_fail "export: python3 is required to run the package inventory check ($_inv_script)"
		ci_report "export result=fail preset=$_preset reason=no-python3"
		return "$CI_FAIL"
	fi
	# Bind the inventory evidence to the source revision when one was supplied
	# (--source-sha). The SHA is also in this run's report header; putting it in
	# the inventory filename means a downloaded artifact names its source even
	# though tools/export_smoke (not owned here) writes the file itself.
	_inv_tag="$_slug"
	_sha_tag="$(printf '%s' "${ROADSTORM_SOURCE_SHA:-}" | tr -c '[:alnum:]-' '-' | cut -c 1-12)"
	[ -n "$_sha_tag" ] && _inv_tag="${_inv_tag}-${_sha_tag}"
	# Same per-attempt token as this invocation's report, so an inventory can
	# always be associated with the attempt that produced it -- including a
	# failed attempt (Sol recheck 675ec1c finding 2). Earlier attempts keep
	# their own distinct files as history; they cannot masquerade as this one.
	[ -n "$CI_ATTEMPT_ID" ] && _inv_tag="${_inv_tag}-${CI_ATTEMPT_ID}"
	_inv_report="$CI_OUT/reports/export-package-inventory-${_inv_tag}.txt"
	mkdir -p "$(dirname "$_inv_report")" 2>/dev/null || ci_die "cannot create report directory for $_inv_report"
	# Do NOT pre-create, pre-check or reserve this pathname: the smoke owner's
	# CLI creates --report with O_CREAT|O_EXCL and refuses any existing regular
	# file, directory or symlink. Pre-creating it here would make every export
	# fail after the handoff. The checker therefore owns the success identity;
	# ci.sh only validates what it produced and writes failure evidence under a
	# separate, exclusively created name.
	_inv_out="$(ci_python3 "$_inv_script" check --platform "$_inv_plat" --main "$_out" --report "$_inv_report" --quiet 2>&1)"
	_inv_rc=$?
	if [ "$_inv_rc" -ne 0 ]; then
		_fr="$(ci_new_evidence_file "$CI_OUT/reports")" || {
			ci_fail "export: package inventory check failed and no exclusive failure evidence path could be reserved"
			ci_report "export result=fail preset=$_preset reason=pack-inventory-no-evidence"
			return "$CI_FAIL"
		}
		{
			printf 'verdict=FAIL\n'
			printf 'reason=checker-failed\n'
			printf 'attempt_id=%s\n' "$CI_ATTEMPT_ID"
			printf 'source_sha=%s\n' "${ROADSTORM_SOURCE_SHA:-not recorded}"
			printf 'preset=%s\n' "$_preset"
			printf 'platform=%s\n' "$_inv_plat"
			printf 'checker_exit=%s\n' "$_inv_rc"
			printf 'inventory_report_path=%s\n' "$_inv_report"
			printf 'checker_output_start:\n%s\nchecker_output_end:\n' "$_inv_out"
		} >"$_fr" 2>/dev/null
		ci_fail "export: package inventory check FAILED for preset '$_preset' ($_inv_plat); distinct FAIL evidence: $_fr"
		printf '%s\n' "$_inv_out" | sed 's/^/    /'
		ci_report "export result=fail preset=$_preset reason=pack-inventory inventory_report=none inventory_failure_record=$_fr"
		return "$CI_FAIL"
	fi
	# Exit 0 alone is insufficient: require a regular non-symlink report created
	# by THIS checker invocation (the exclusive-create contract), carrying the
	# expected platform/main identity and an explicit PASS verdict. Never read,
	# append to or stamp a prior PASS file by pathname.
	if [ -L "$_inv_report" ] || [ ! -f "$_inv_report" ] || [ ! -s "$_inv_report" ] ||
		! grep -q "^platform=$_inv_plat$" "$_inv_report" 2>/dev/null ||
		! grep -q "^main=$(basename "$_out")$" "$_inv_report" 2>/dev/null ||
		! grep -q '^verdict=PASS$' "$_inv_report" 2>/dev/null; then
		_fr="$(ci_new_evidence_file "$CI_OUT/reports")" || {
			ci_fail "export: inventory checker exited 0 without attributable PASS evidence and no failure evidence path could be reserved"
			ci_report "export result=fail preset=$_preset reason=inventory-no-evidence"
			return "$CI_FAIL"
		}
		{
			printf 'verdict=FAIL\n'
			printf 'reason=missing-or-invalid-checker-report\n'
			printf 'attempt_id=%s\n' "$CI_ATTEMPT_ID"
			printf 'source_sha=%s\n' "${ROADSTORM_SOURCE_SHA:-not recorded}"
			printf 'preset=%s\n' "$_preset"
			printf 'platform=%s\n' "$_inv_plat"
			printf 'checker_exit=0\n'
			printf 'inventory_report_path=%s\n' "$_inv_report"
		} >"$_fr" 2>/dev/null
		ci_fail "export: inventory checker exited 0 but left no current-attempt PASS report; FAIL evidence: $_fr"
		ci_report "export result=fail preset=$_preset reason=invalid-inventory-report inventory_report=$_inv_report inventory_failure_record=$_fr"
		return "$CI_FAIL"
	fi
	# Separate, exclusively created identity/evidence companion for the success
	# report (the checker owns that file and does not append arbitrary fields).
	_inv_meta="$(ci_new_evidence_file "$CI_OUT/reports")" || {
		ci_fail "export: cannot reserve inventory identity evidence"
		ci_report "export result=fail preset=$_preset reason=inventory-evidence-unavailable"
		return "$CI_FAIL"
	}
	{
		printf 'verdict=PASS\n'
		printf 'attempt_id=%s\n' "$CI_ATTEMPT_ID"
		printf 'source_sha=%s\n' "${ROADSTORM_SOURCE_SHA:-not recorded}"
		printf 'preset=%s\n' "$_preset"
		printf 'platform=%s\n' "$_inv_plat"
		printf 'inventory_report=%s\n' "$_inv_report"
	} >"$_inv_meta" 2>/dev/null

	# Emit PASS only AFTER the package itself and its inventory have both
	# succeeded. Printing or recording a passing verdict first let a rejected
	# package look successful and left it eligible for the package upload
	# (Sol recheck 8c6c928).
	#
	# Bind the final verdict to the still-present, attempt-bound report. The
	# append goes through the held descriptor with O_CREAT omitted, so a
	# missing path is refused rather than recreated; the residual is a hostile
	# change AFTER the post-append recheck below (or in-place edits of the
	# genuine inode), which no tool-level check can prevent.
	if ! _ci_assert_publishable_report; then
		return "$CI_FAIL"
	fi
	if ! ci_report "export result=pass preset=$_preset mode=$_mode $_pass_fields pack_inventory=pass platform=$_inv_plat report=$_inv_report"; then
		ci_fail "export: the passing verdict could not be appended to $CI_REPORT; refusing to report an unrecorded pass"
		return "$CI_FAIL"
	fi
	# Re-check after the append and before any success line: the target must
	# still be a regular file at the reserved inode, so a concurrent swap or
	# unlink cannot yield a printed PASS on foreign or absent evidence.
	if [ -L "$CI_REPORT" ] || [ ! -f "$CI_REPORT" ] ||
		! ci_report_matches_bound_fd "$CI_REPORT"; then
		ci_fail "export: the report at $CI_REPORT no longer matches the reserved inode after the append; refusing to print success"
		return "$CI_FAIL"
	fi
	ci_ok "export: $_pass_msg"
	ci_ok "export: package inventory passed ($_inv_plat; report $_inv_report)"

	ci_note "This is a locally built package, not a verified release: launching it on the target OS (PLAN.md M9.2) and signing/notarization (M9.3) are separate steps."
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# all
# ---------------------------------------------------------------------------
cmd_all() {
	_rc="$CI_OK"
	# One shared scratch copy for the whole check set.
	ci_prepared_copy || return "$CI_FAIL"
	CI_REUSE_COPY=1

	cmd_import || _rc="$CI_FAIL"
	cmd_validate || _rc="$CI_FAIL"
	cmd_test || _rc="$CI_FAIL"

	ci_prune_logs
	ci_report "all result=$([ "$_rc" -eq 0 ] && printf pass || printf fail)"
	[ "$_rc" -eq 0 ] && ci_ok "all: PASS" || ci_fail "all: FAIL"
	return "$_rc"
}

# ---------------------------------------------------------------------------
# Dispatch
# ---------------------------------------------------------------------------
case "$CI_COMMAND" in
	doctor) cmd_doctor "$@" ;;
	import) cmd_import "$@" ;;
	validate) cmd_validate "$@" ;;
	test) cmd_test "$@" ;;
	labs) cmd_labs "$@" ;;
	capture) cmd_capture "$@" ;;
	export) cmd_export "$@" ;;
	__export-inner) ci_export_build_inner "$@" ;;
	verify-engine) cmd_verify_engine "$@" ;;
	verify-templates) cmd_verify_templates "$@" ;;
	install-templates) cmd_install_templates "$@" ;;
	pin) cmd_pin "$@" ;;
	all) cmd_all "$@" ;;
	version)
		printf 'pinned: %s.%s.%s (%s)\n' "$CI_PIN_MAJOR" "$CI_PIN_MINOR" "$CI_PIN_PATCH" "$CI_PIN_TAG"
		printf 'found:  %s (%s)\n' "$GODOT_VERSION_FULL" "$GODOT_BIN"
		;;
	*)
		ci_die "unknown command: $CI_COMMAND (see --help)"
		;;
esac
_rc=$?

ci_prune_logs
# The report location is diagnostic metadata, not command output: `pin`,
# `capture --list` and `export --list-presets` print data on stdout that a
# caller may pipe, so this goes to stderr.
[ -n "$CI_REPORT" ] && [ -z "${ROADSTORM_CI_REPORT:-}" ] && ci_info "report: $CI_REPORT" >&2
exit "$_rc"
