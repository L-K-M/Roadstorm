#!/bin/sh
# Shared helpers for the Roadstorm Racer! command-line tooling.
#
# Sourced by tools/ci/ci.sh. Everything here is POSIX shell so the same
# commands run on macOS, Linux and any host with a Bourne-compatible /bin/sh
# (Git Bash, WSL, busybox ash). No project-specific paths are hardcoded: the
# project root, Godot binary and output directory are all overridable.
#
# Ownership: tools/ci/** only (PLAN.md "How agents execute the plan").
# This file is original project code under the Unlicense.

# ---------------------------------------------------------------------------
# Exit codes used across the tooling
# ---------------------------------------------------------------------------
# 0  check passed / command completed
# 1  check failed (a real, reported problem)
# 2  the command could not run at all (usage error, missing tool, bad path)
CI_OK=0
CI_FAIL=1
CI_USAGE=2

# ---------------------------------------------------------------------------
# Warning policy. 0 = engine WARNING lines are surfaced and counted but do not
# fail a check (the default: a warning is not an error, and the accepted ones
# are recorded in tools/ci/warnings.allow rather than hidden); 1 = an unexpected
# WARNING line fails the check (--strict-warnings, or CI_STRICT_WARNINGS=1 in
# the environment).
# ---------------------------------------------------------------------------
CI_STRICT_WARNINGS="${CI_STRICT_WARNINGS:-0}"
case "$CI_STRICT_WARNINGS" in
0 | 1) : ;;
*) CI_STRICT_WARNINGS=0 ;;
esac

# ---------------------------------------------------------------------------
# Output helpers
# ---------------------------------------------------------------------------
CI_C_RESET=""
CI_C_RED=""
CI_C_GREEN=""
CI_C_YELLOW=""
CI_C_BLUE=""
CI_C_BOLD=""
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ]; then
	CI_C_RESET="$(printf '\033[0m')"
	CI_C_RED="$(printf '\033[31m')"
	CI_C_GREEN="$(printf '\033[32m')"
	CI_C_YELLOW="$(printf '\033[33m')"
	CI_C_BLUE="$(printf '\033[34m')"
	CI_C_BOLD="$(printf '\033[1m')"
fi

ci_info() { printf '%s[ci]%s %s\n' "$CI_C_BLUE" "$CI_C_RESET" "$*"; }
ci_ok() { printf '%s[ci:ok]%s %s\n' "$CI_C_GREEN" "$CI_C_RESET" "$*"; }
ci_warn() { printf '%s[ci:warn]%s %s\n' "$CI_C_YELLOW" "$CI_C_RESET" "$*" >&2; }
ci_fail() { printf '%s[ci:fail]%s %s\n' "$CI_C_RED" "$CI_C_RESET" "$*" >&2; }
ci_step() { printf '%s==>%s %s\n' "$CI_C_BOLD" "$CI_C_RESET" "$*"; }
ci_note() { printf '    %s\n' "$*"; }

# ci_die <message> : the command itself is unusable (not a check failure).
ci_die() {
	ci_fail "$*"
	ci_fail "this is a tooling/usage error (exit $CI_USAGE), not a check result"
	exit "$CI_USAGE"
}

# ---------------------------------------------------------------------------
# Logging of engine invocations. Every Godot run is captured so a failure can
# be inspected without re-running it.
# ---------------------------------------------------------------------------
CI_LOG_DIR=""
CI_LOG_SEQ=0
# Open advisory-lock descriptors held by the current export process (space
# separated). Children must close them before exec so an orphaned watchdog or
# engine process cannot keep the destination lock alive after the exporter is
# gone. The kernel also releases these on process exit/signals/crash.
_CI_LOCK_HELD=""

_ci_close_lock_fds() {
	[ -n "$_CI_LOCK_HELD" ] || return 0
	for _clf in $_CI_LOCK_HELD; do
		eval "exec $_clf>&-"
	done
	_CI_LOCK_HELD=""
	return 0
}

# ---------------------------------------------------------------------------
# Timeout watchdog lifecycle
# ---------------------------------------------------------------------------
# A watchdog is a direct child of this shell. Keep its identity and a private
# state file globally so normal completion and ci.sh's EXIT/signal traps can
# stop the same watchdog, including its current sleep, before this shell exits.
# The state file is a second line of defence: the watchdog rechecks it after
# every sleep and immediately before each target signal, suppressing cooperative
# cleanup races. It is not an absolute PID-reuse guard; the target PID is only
# meaningful while its parent still owns and supervises that direct child.
_CI_WATCHDOG_PID=""
_CI_WATCHDOG_STOP=""
_CI_WATCHDOG_BUSY=0
_CI_WATCHDOG_DEFERRED_EXIT=""
_CI_WATCHDOG_SIGNAL_SEQ=0
_CI_ACTIVE_WRITER_PID=""
_CI_ACTIVE_WRITER_RELEASED=0

# Signal traps must not exit while _ci_stop_watchdog is already cleaning up.
# A nested trap records the conventional status and returns; the outer stop
# performs that exit only after its watchdog has been reaped and state removed.
# The resulting EXIT trap then runs the rest of the ordinary cleanup exactly
# once. Statuses are supplied by the fixed ci.sh traps, never by a signal name.
_ci_exit_on_signal() {
	# wait returns 128+signal when a handled nested signal interrupts it, even
	# if the direct child is still alive. Count every trap delivery so stop can
	# distinguish that interruption from the child's eventual real exit status.
	_CI_WATCHDOG_SIGNAL_SEQ=$((_CI_WATCHDOG_SIGNAL_SEQ + 1))
	if [ "$_CI_WATCHDOG_BUSY" -ne 0 ]; then
		_CI_WATCHDOG_DEFERRED_EXIT="$1"
		return 0
	fi
	exit "$1"
}

# On cancellation, keep the watchdog alive until any released writer exits.
# Before release, mark stop so the gated child exits without starting work.
_ci_handle_signal() {
	_cih_signal_status="$1"
	if [ "$_CI_WATCHDOG_BUSY" -ne 0 ]; then
		_ci_exit_on_signal "$_cih_signal_status"
		return 0
	fi
	if [ -n "$_CI_ACTIVE_WRITER_PID" ]; then
		_CI_WATCHDOG_BUSY=1
		_CI_WATCHDOG_DEFERRED_EXIT="$_cih_signal_status"
		if [ "$_CI_ACTIVE_WRITER_RELEASED" -eq 0 ] && [ -n "$_CI_WATCHDOG_STOP" ]; then
			printf 'stop\n' >"$_CI_WATCHDOG_STOP" 2>/dev/null || :
		fi
		while :; do
			_cih_signal_seq="$_CI_WATCHDOG_SIGNAL_SEQ"
			wait "$_CI_ACTIVE_WRITER_PID" 2>/dev/null || :
			[ "$_cih_signal_seq" -ne "$_CI_WATCHDOG_SIGNAL_SEQ" ] || break
		done
		_CI_ACTIVE_WRITER_PID=""
		_CI_ACTIVE_WRITER_RELEASED=0
		_CI_WATCHDOG_BUSY=0
	fi
	_ci_stop_watchdog
	_ci_cleanup_godot_version
	_ci_exit_on_signal "$_cih_signal_status"
}

_ci_watchdog_state_running() {
	[ -n "$_CI_WATCHDOG_STOP" ] || return 1
	IFS= read -r _cws_state <"$_CI_WATCHDOG_STOP" 2>/dev/null || return 1
	[ "$_cws_state" = "run" ]
}

# Use only the private mktemp file for the readiness handshake. Its first
# line stays "run" until shutdown; the child appends "ready" after arming.
_ci_watchdog_is_ready() {
	[ -n "$_CI_WATCHDOG_STOP" ] || return 1
	{
		IFS= read -r _ciwr_state || return 1
		IFS= read -r _ciwr_ready || return 1
	} 2>/dev/null <"$_CI_WATCHDOG_STOP"
	[ "$_ciwr_state" = run ] && [ "$_ciwr_ready" = ready ]
}

_ci_wait_watchdog_ready() {
	_ciwr_attempts=0
	until _ci_watchdog_is_ready; do
		if [ "$_ciwr_attempts" -ge 500 ] || [ -z "$_CI_WATCHDOG_PID" ] ||
			! kill -0 "$_CI_WATCHDOG_PID" 2>/dev/null; then
			return 1
		fi
		# Fractional sleep exists on supported hosts; a POSIX-only sleep falls
		# back to five one-second attempts instead of spinning or failing.
		if command sleep 0.01 2>/dev/null; then
			_ciwr_attempts=$((_ciwr_attempts + 1))
		else
			command sleep 1 || :
			_ciwr_attempts=$((_ciwr_attempts + 100))
		fi
	done
	return 0
}

# The command child waits for the owner to complete supervision startup.
# A failed or removed state file makes it exit without launching the writer.
_ci_wait_writer_go() {
	_ciwg_required="${1:-go}"
	_ciwg_attempts=0
	while [ "$_ciwg_attempts" -lt 500 ]; do
		_ci_wg_state=""
		_ci_wg_ready=""
		_ci_wg_go=""
		_ci_wg_armed=""
		{
			IFS= read -r _ci_wg_state || :
			IFS= read -r _ci_wg_ready || :
			IFS= read -r _ci_wg_go || :
			IFS= read -r _ci_wg_armed || :
		} 2>/dev/null <"$_CI_WATCHDOG_STOP" || return 1
		[ "$_ci_wg_state" = run ] || return 1
		if [ "$_ci_wg_ready" = ready ] && [ "$_ci_wg_go" = go ]; then
			[ "$_ciwg_required" = go ] && return 0
			[ "$_ciwg_required" = armed ] && [ "$_ci_wg_armed" = armed ] && return 0
		fi
		if command sleep 0.01 2>/dev/null; then
			_ciwg_attempts=$((_ciwg_attempts + 1))
		else
			command sleep 1 || :
			_ciwg_attempts=$((_ciwg_attempts + 100))
		fi
	done
	return 1
}

# Reserve watchdog state before launching a writer, so an allocation error
# cannot leave a command running without its supervisor.
_ci_prepare_watchdog() {
	_csw_dir="${CI_LOG_DIR:-${CI_OUT:-${TMPDIR:-/tmp}}}"
	_CI_WATCHDOG_STOP="$(mktemp "$_csw_dir/.ci-watchdog.XXXXXX" 2>/dev/null)" || return 1
	if ! printf 'run\n' >"$_CI_WATCHDOG_STOP"; then
		rm -f "$_CI_WATCHDOG_STOP" 2>/dev/null || :
		_CI_WATCHDOG_STOP=""
		return 1
	fi
	return 0
}

# Run a timeout as the watchdog's direct child. A test can replace this
# function with a bounded fake; production replaces the child with sleep.
_ci_watchdog_sleep() {
	exec sleep "$1"
}

_ci_start_watchdog() {
	_csw_target="$1"
	_csw_timeout="$2"
	_csw_grace="$3"
	[ -n "$_CI_WATCHDOG_STOP" ] || _ci_prepare_watchdog || return 1
	# The caller may have already set this before forking the writer. Signal
	# traps defer their exit until the watchdog has published its own PID.
	_CI_WATCHDOG_BUSY=1

	(
		_ci_close_lock_fds
		_cwt_target="$_csw_target"
		_cwt_timeout="$_csw_timeout"
		_cwt_grace="$_csw_grace"
		_cwt_sleep_pid=""
		_cwt_interrupted=0
		_cwt_signal_seq=0
		# shellcheck disable=SC2329 # invoked by the signal trap below
		_cwt_cleanup() {
			_cwt_interrupted=1
			if [ -n "$_cwt_sleep_pid" ]; then
				kill -TERM "$_cwt_sleep_pid" 2>/dev/null || :
				while :; do
					_cwt_before_wait="$_cwt_signal_seq"
					wait "$_cwt_sleep_pid" 2>/dev/null || :
					[ "$_cwt_before_wait" -ne "$_cwt_signal_seq" ] || break
				done
			fi
			exit 0
		}
		# Defer cleanup until after a just-forked timer PID has been assigned.
		trap '_cwt_interrupted=1; _cwt_signal_seq=$((_cwt_signal_seq + 1))' HUP INT TERM

		# Publish readiness before forking the timer. If publication fails,
		# the owner can terminate this child without orphaning a timer.
		_ci_watchdog_state_running || exit 0
		printf 'ready\n' >>"$_CI_WATCHDOG_STOP" || _cwt_cleanup
		# If the owner disappears before releasing the writer, both this
		# gate and the writer gate expire without signalling a stale PID.
		_ci_wait_writer_go || exit 0
		_ci_watchdog_state_running || _cwt_cleanup
		[ "$_cwt_interrupted" -eq 0 ] || _cwt_cleanup
		(
			# TERM can arrive before this fork has reset the inherited trap.
			# If it did, honour the inherited flag; otherwise the reset makes
			# even a pre-exec TERM terminate this direct timer child.
			trap - HUP INT TERM
			[ "$_cwt_interrupted" -eq 0 ] || exit 0
			_ci_watchdog_sleep "$_cwt_timeout"
		) 2>/dev/null &
		_cwt_sleep_pid=$!
		[ "$_cwt_interrupted" -eq 0 ] || _cwt_cleanup
		_ci_watchdog_state_running || _cwt_cleanup
		# The writer must not start if this watchdog expired or failed before
		# it could install the timer.
		printf 'armed\n' >>"$_CI_WATCHDOG_STOP" || _cwt_cleanup
		wait "$_cwt_sleep_pid" 2>/dev/null
		[ "$_cwt_interrupted" -eq 0 ] || _cwt_cleanup
		_cwt_sleep_pid=""
		_ci_watchdog_state_running || exit 0

		kill -TERM "$_cwt_target" 2>/dev/null
		(
			trap - HUP INT TERM
			[ "$_cwt_interrupted" -eq 0 ] || exit 0
			_ci_watchdog_sleep "$_cwt_grace"
		) 2>/dev/null &
		_cwt_sleep_pid=$!
		[ "$_cwt_interrupted" -eq 0 ] || _cwt_cleanup
		wait "$_cwt_sleep_pid" 2>/dev/null
		[ "$_cwt_interrupted" -eq 0 ] || _cwt_cleanup
		_cwt_sleep_pid=""
		_ci_watchdog_state_running || exit 0
		kill -KILL "$_cwt_target" 2>/dev/null
	) >/dev/null 2>&1 &
	_CI_WATCHDOG_PID=$!
	# A short-lived writer can finish before the child has installed its
	# deferring trap. Do not let the owner stop an uninitialized watchdog.
	if ! _ci_wait_watchdog_ready; then
		# Readiness can race its deadline. Request a cooperative stop first
		# so a timer forked in that window is terminated and reaped by its
		# direct parent rather than orphaned by a forced watchdog kill.
		printf 'stop\n' >"$_CI_WATCHDOG_STOP" 2>/dev/null || :
		kill -TERM "$_CI_WATCHDOG_PID" 2>/dev/null || :
		while :; do
			_csw_signal_seq="$_CI_WATCHDOG_SIGNAL_SEQ"
			wait "$_CI_WATCHDOG_PID" 2>/dev/null || :
			[ "$_csw_signal_seq" -ne "$_CI_WATCHDOG_SIGNAL_SEQ" ] || break
		done
		rm -f "$_CI_WATCHDOG_STOP" 2>/dev/null || :
		_CI_WATCHDOG_PID=""
		_CI_WATCHDOG_STOP=""
		_CI_WATCHDOG_BUSY=0
		return 1
	fi
	_CI_WATCHDOG_BUSY=0
	# A trap during startup deferred its exit while BUSY was set.
	if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
		_csw_deferred_signal="$_CI_WATCHDOG_DEFERRED_EXIT"
		_CI_WATCHDOG_DEFERRED_EXIT=""
		_ci_handle_signal "$_csw_deferred_signal"
	fi
	return 0
}

_ci_stop_watchdog() {
	[ "$_CI_WATCHDOG_BUSY" -eq 0 ] || return 0
	_CI_WATCHDOG_BUSY=1
	if [ -n "$_CI_WATCHDOG_STOP" ]; then
		printf 'stop\n' >"$_CI_WATCHDOG_STOP" 2>/dev/null || :
	fi
	_csw_watch_pid="$_CI_WATCHDOG_PID"
	_CI_WATCHDOG_PID=""
	if [ -n "$_csw_watch_pid" ]; then
		kill -TERM "$_csw_watch_pid" 2>/dev/null || :
		# Retry only when a trap ran during this wait. Never loop on status:
		# a child may legitimately exit nonzero. Ignore wait's status entirely
		# and sample the monotonic trap sequence before each attempt so repeated
		# same-signal deliveries each force another wait for the same child.
		while :; do
			_csw_signal_seq="$_CI_WATCHDOG_SIGNAL_SEQ"
			wait "$_csw_watch_pid" 2>/dev/null
			[ "$_csw_signal_seq" -ne "$_CI_WATCHDOG_SIGNAL_SEQ" ] || break
		done
	fi
	if [ -n "$_CI_WATCHDOG_STOP" ]; then
		rm -f "$_CI_WATCHDOG_STOP" 2>/dev/null || :
		_CI_WATCHDOG_STOP=""
	fi
	_CI_WATCHDOG_BUSY=0
	if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
		_csw_deferred_exit="$_CI_WATCHDOG_DEFERRED_EXIT"
		_CI_WATCHDOG_DEFERRED_EXIT=""
		exit "$_csw_deferred_exit"
	fi
	return 0
}

ci_init_logs() {
	# Export attempts may override the log root so two invocations sharing one
	# CI_OUT get independent engine-log state (a per-attempt subdirectory).
	CI_LOG_DIR="${ROADSTORM_CI_LOG_BASE:-$CI_OUT/logs}"
	mkdir -p "$CI_LOG_DIR" || ci_die "cannot create log directory: $CI_LOG_DIR"
}

# ci_run_bounded <seconds> <command...>
# Runs a short command with a wall-clock limit, without capturing its output.
# Function arguments may do shell-only work; callers running subprocesses
# must pass the executable directly so the timeout reaches the real process.
# Used where a full engine run is not needed (the `--version` probe) but a hung
# or wedged binary must not hang the tooling with it. Same supervision shape as
# ci_run_godot, and for the same reason: POSIX has no `timeout`.
ci_run_bounded() {
	_limit="$1"
	shift
	_ci_prepare_watchdog || ci_die "cannot prepare command watchdog"
	_CI_WATCHDOG_BUSY=1
	(
		_ci_close_lock_fds
		_ci_wait_writer_go armed || exit 2
		# Preserve shell-function commands such as ci_python3. External
		# executables replace this wrapper so timeout signals reach the writer.
		case "$(command -v "$1")" in
			*/*) exec "$@" ;;
			*) "$@" ;;
		esac
	) &
	_pid=$!
	_CI_ACTIVE_WRITER_PID="$_pid"
	_CI_ACTIVE_WRITER_RELEASED=0
	if ! _ci_start_watchdog "$_pid" "$_limit" 2; then
		wait "$_pid" 2>/dev/null || :
		_CI_ACTIVE_WRITER_PID=""
		if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
			exit "$_CI_WATCHDOG_DEFERRED_EXIT"
		fi
		ci_die "could not start command watchdog"
	fi
	_CI_WATCHDOG_BUSY=1
	if ! printf 'go\n' >>"$_CI_WATCHDOG_STOP"; then
		_CI_WATCHDOG_BUSY=0
		if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
			_cir_deferred_signal="$_CI_WATCHDOG_DEFERRED_EXIT"
			_CI_WATCHDOG_DEFERRED_EXIT=""
			_ci_handle_signal "$_cir_deferred_signal"
		fi
		_ci_stop_watchdog
		wait "$_pid" 2>/dev/null || :
		_CI_ACTIVE_WRITER_PID=""
		ci_die "could not release command after watchdog startup"
	fi
	_CI_ACTIVE_WRITER_RELEASED=1
	_CI_WATCHDOG_BUSY=0
	if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
		_cir_deferred_signal="$_CI_WATCHDOG_DEFERRED_EXIT"
		_CI_WATCHDOG_DEFERRED_EXIT=""
		_ci_handle_signal "$_cir_deferred_signal"
	fi
	wait "$_pid" 2>/dev/null
	_rc=$?
	_CI_ACTIVE_WRITER_PID=""
	_CI_ACTIVE_WRITER_RELEASED=0
	_ci_stop_watchdog
	return "$_rc"
}

# ci_run_godot <label> <godot args...>
# Runs Godot with a wall-clock timeout, capturing combined stdout/stderr.
# Sets CI_LAST_EXIT and CI_LAST_LOG. Set CI_RUN_TIMEOUT before the call to
# override the limit for one invocation; assign it as a normal variable rather
# than a command prefix, because prefixed assignments to shell functions do not
# behave the same way in every /bin/sh.
CI_LAST_EXIT=0
CI_LAST_LOG=""
CI_TIMEOUT_DEFAULT="${CI_TIMEOUT_DEFAULT:-300}"

ci_run_godot() {
	_label="$1"
	shift
	CI_LOG_SEQ=$((CI_LOG_SEQ + 1))
	CI_LAST_LOG="$CI_LOG_DIR/${CI_RUN_NAME}-${CI_LOG_SEQ}-${_label}.log"
	_timeout="${CI_RUN_TIMEOUT:-$CI_TIMEOUT_DEFAULT}"

	ci_info "godot $_label: $GODOT_BIN $*"
	ci_info "  log: $CI_LAST_LOG (timeout ${_timeout}s)"

	# Portable timeout: `timeout` is not part of POSIX and is missing from a
	# stock macOS install, so supervise the child ourselves. Both background
	# processes must not inherit this script's stdout, or a caller piping our
	# output would wait for them before seeing end-of-file.
	# The actual engine/writer child INTENTIONALLY keeps the export lock
	# descriptors open: if this shell crashes or is signalled while Godot is
	# still writing, the writer itself keeps the destination locked until it
	# exits, so a second export cannot slip in beside a live writer. Only the
	# timeout watchdog closes them (it must never prolong a finished export).
	_ci_prepare_watchdog || ci_die "cannot prepare Godot watchdog"
	_CI_WATCHDOG_BUSY=1
	(
		_ci_wait_writer_go armed || exit 2
		exec "$GODOT_BIN" "$@"
	) >"$CI_LAST_LOG" 2>&1 &
	_pid=$!
	_CI_ACTIVE_WRITER_PID="$_pid"
	_CI_ACTIVE_WRITER_RELEASED=0
	if ! _ci_start_watchdog "$_pid" "$_timeout" 3; then
		wait "$_pid" 2>/dev/null || :
		_CI_ACTIVE_WRITER_PID=""
		if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
			exit "$_CI_WATCHDOG_DEFERRED_EXIT"
		fi
		ci_die "could not start Godot watchdog"
	fi
	_CI_WATCHDOG_BUSY=1
	if ! printf 'go\n' >>"$_CI_WATCHDOG_STOP"; then
		_CI_WATCHDOG_BUSY=0
		if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
			_cir_deferred_signal="$_CI_WATCHDOG_DEFERRED_EXIT"
			_CI_WATCHDOG_DEFERRED_EXIT=""
			_ci_handle_signal "$_cir_deferred_signal"
		fi
		_ci_stop_watchdog
		wait "$_pid" 2>/dev/null || :
		_CI_ACTIVE_WRITER_PID=""
		ci_die "could not release Godot after watchdog startup"
	fi
	_CI_ACTIVE_WRITER_RELEASED=1
	_CI_WATCHDOG_BUSY=0
	if [ -n "$_CI_WATCHDOG_DEFERRED_EXIT" ]; then
		_cir_deferred_signal="$_CI_WATCHDOG_DEFERRED_EXIT"
		_CI_WATCHDOG_DEFERRED_EXIT=""
		_ci_handle_signal "$_cir_deferred_signal"
	fi
	wait "$_pid" 2>/dev/null
	CI_LAST_EXIT=$?
	_CI_ACTIVE_WRITER_PID=""
	_CI_ACTIVE_WRITER_RELEASED=0
	_ci_stop_watchdog

	if [ "$CI_LAST_EXIT" -ge 124 ] && [ "$CI_LAST_EXIT" -le 137 ]; then
		# 128+signal, or the 124/137 conventions of coreutils' timeout.
		if grep -q . "$CI_LAST_LOG" 2>/dev/null; then :; fi
		ci_warn "godot $_label exited with $CI_LAST_EXIT (timeout or signal?)"
	fi
	return "$CI_LAST_EXIT"
}

# ci_log_error_lines <logfile>
# Prints engine error lines. Godot prefixes them at the start of a line, so
# anchor the match: mid-line mentions of "ERROR" in ordinary output are not
# engine errors. Verified against the pinned engine: a scene referencing a
# missing script still loads and instantiates (exit 0) while printing
# "ERROR: ..." lines, so log inspection is the only reliable signal.
#
# The pattern deliberately covers the same shapes as the supported smoke
# wrapper tools/smoke/run_boot_smoke.sh, because Opus recheck finding N1 is
# exactly that a bare `--script` run reports these as informational while the
# wrapper fails on them. Measured against the pinned engine
# 4.7.2.stable.official.ed1daf0bf:
#   SCRIPT ERROR: Invalid access to property or key 'missing_key' ...
#   ERROR: Failed to load script "res://..." with error "Parse error".
#   ERROR: injected runtime error ...      <- push_error() from GDScript
# USER ERROR: is kept for parity with the wrapper even though push_error() was
# measured to print the plain "ERROR:" prefix on this build.
ci_log_error_lines() {
	_file="$1"
	[ -f "$_file" ] || return 0
	grep -nE '^(ERROR|SCRIPT ERROR|FATAL|USER ERROR):|^Failed to load script|^Parse Error' "$_file" 2>/dev/null
}

# ci_log_warning_lines <logfile>
# Prints engine warning lines, with the same anchoring rule as the error lines
# above. Warnings are not errors: the pinned engine prints them for conditions
# that do not fail a check, and this project already emits a benign one
# (measured: "WARNING: Detected another project.godot at
# res://tools/tick_probe." during a headless --import). They are surfaced and
# counted on every run anyway, because the open R7 item is precisely a warning
# that used to pass unnoticed ("Jolt Physics job system exceeded the maximum
# number of jobs ...").
ci_log_warning_lines() {
	_file="$1"
	[ -f "$_file" ] || return 0
	grep -nE '^(WARNING|USER WARNING):' "$_file" 2>/dev/null
}

# ci_warning_allow_file : the accepted-warning list (tools/ci/**), or empty
# when the tooling is relocated without it. An accepted warning is still
# printed on every run; it is recorded here rather than hidden, so a reviewer
# can see what the project has decided to live with.
CI_WARNINGS_ALLOW="warnings.allow"
ci_warning_allow_file() {
	if [ -n "${CI_TOOLS_DIR:-}" ] && [ -f "$CI_TOOLS_DIR/$CI_WARNINGS_ALLOW" ]; then
		printf '%s\n' "$CI_TOOLS_DIR/$CI_WARNINGS_ALLOW"
	fi
}

# ci_warning_is_accepted <log-line> : true when the line matches an entry in
# the accepted-warning list. Entries are POSIX EREs; `#` starts a comment. A
# pattern may match the line exactly as this tooling prints it (with the
# `grep -n` line-number prefix) or the engine's own message without that prefix,
# so the list reads the way the engine printed the warning.
ci_warning_is_accepted() {
	_file="$(ci_warning_allow_file)"
	[ -n "$_file" ] || return 1
	_message="$(printf '%s\n' "$1" | sed 's/^[[:space:]]*[0-9]\{1,\}://')"
	while IFS= read -r _pattern || [ -n "$_pattern" ]; do
		case "$_pattern" in
			'' | \#*) continue ;;
		esac
		if printf '%s\n' "$1" | grep -qE "$_pattern" 2>/dev/null; then
			return 0
		fi
		if printf '%s\n' "$_message" | grep -qE "$_pattern" 2>/dev/null; then
			return 0
		fi
	done <"$_file"
	return 1
}

# ci_log_unexpected_warning_lines <logfile> : warning lines that are NOT in the
# accepted list. These are the ones strict mode fails on.
ci_log_unexpected_warning_lines() {
	ci_log_warning_lines "$1" | while IFS= read -r _line || [ -n "$_line" ]; do
		ci_warning_is_accepted "$_line" || printf '%s\n' "$_line"
	done
}

# ci_log_warning_count <logfile> : number of warning lines, normalised.
ci_log_warning_count() {
	ci_log_warning_lines "$1" | ci_count_lines
}

# ci_log_unexpected_warning_count <logfile>
ci_log_unexpected_warning_count() {
	ci_log_unexpected_warning_lines "$1" | ci_count_lines
}

# ci_is_jolt_physics_warning <log-line> : true only for one of the five Jolt
# physics warnings the pinned engine (4.7.2.stable.official.ed1daf0bf) emits,
# verified in its source:
#   modules/jolt_physics/spaces/jolt_job_system.cpp:123
#     "Jolt Physics job system exceeded the maximum number of jobs. ..."
#   modules/jolt_physics/spaces/jolt_space_3d.cpp:199,206,213
#     "Jolt Physics manifold cache exceeded capacity and contacts were ignored. ..."
#     "Jolt Physics body pair cache exceeded capacity and contacts were ignored. ..."
#     "Jolt Physics contact constraint buffer exceeded capacity and contacts were ignored. ..."
#   modules/jolt_physics/spaces/jolt_temp_allocator.cpp:89
#     "Jolt Physics temporary memory allocator exceeded capacity of %d MiB. ..."
# Each one reports a simulation limit being exceeded, so a run that printed one
# must not be reported as a clean pass unless the project has accepted it with
# evidence (Opus recheck finding R7'). Four of them mean contacts were ignored
# or a slower allocator was used. The job-system one means the creating thread
# waited for a free job slot (no job is dropped); tools/ci/warnings.allow
# accepts that exact message on the evidence in
# docs/evidence/ci-reliability-20261207.md, so it is printed, labelled and
# counted (ci_log_jolt_job_wait_count) but not fatal. The match is on those
# message shapes, NOT on the substring "jolt": a benign warning about a nested
# project path such as res://tools/jolt_inventory mentions Jolt without being a
# physics failure, and failing for that reason is exactly the false positive
# hosted run 45921573623 hit. A Jolt warning the project has decided to accept
# belongs in tools/ci/warnings.allow, which keeps the acceptance explicit
# instead of hidden.
ci_is_jolt_physics_warning() {
	case "$1" in
		*"Jolt Physics job system exceeded"* | *"Jolt Physics manifold cache exceeded"* | *"Jolt Physics body pair cache exceeded"* | *"Jolt Physics contact constraint buffer exceeded"* | *"Jolt Physics temporary memory allocator exceeded"*)
			return 0
			;;
	esac
	return 1
}

# ci_log_jolt_warning_lines <logfile>
# The unexpected WARNING lines that are one of the five known Jolt physics
# warnings above -- not every line containing "jolt".
ci_log_jolt_warning_lines() {
	ci_log_unexpected_warning_lines "$1" |
		while IFS= read -r _ijw_line || [ -n "$_ijw_line" ]; do
			ci_is_jolt_physics_warning "$_ijw_line" && printf '%s\n' "$_ijw_line"
		done
}

# ci_log_jolt_warning_count <logfile>
ci_log_jolt_warning_count() {
	ci_log_jolt_warning_lines "$1" | ci_count_lines
}

# ci_log_jolt_job_wait_count <logfile> : warning lines carrying the Jolt
# job-system message, accepted or not. The engine prints it at most once per
# process (WARN_PRINT_ONCE), so this counts runs that hit the wait, not waits.
# Reports carry it as jolt_job_waits= so the accepted R7 rate stays visible.
ci_log_jolt_job_wait_count() {
	ci_log_warning_lines "$1" | grep -F 'Jolt Physics job system exceeded' | ci_count_lines
}

# ci_log_warning_gate <logfile> [context]
# Surfaces engine warnings: never silent, and fatal only when strict warnings
# are requested (--strict-warnings / CI_STRICT_WARNINGS=1). Strict is opt-in
# because a warning is not an error: failing a check for a warning the project
# has not decided about would be failing for the wrong reason, which is the
# defect this tooling avoids elsewhere. Every warning line is printed either
# way, and the ones the project has accepted are labelled as accepted, so a
# warning can be tolerated without being invisible.
ci_log_warning_gate() {
	_file="$1"
	_context="${2:-}"
	_total="$(ci_log_warning_count "$_file")"
	[ "$_total" = "0" ] && return "$CI_OK"
	_unexpected="$(ci_log_unexpected_warning_count "$_file")"
	_accepted=$((_total - _unexpected))
	_note=""
	[ "$_accepted" -gt 0 ] && _note=" ($_accepted accepted in $CI_WARNINGS_ALLOW)"
	if [ "${CI_STRICT_WARNINGS:-0}" -eq 1 ] && [ "$_unexpected" != "0" ]; then
		ci_fail "$_unexpected unexpected engine warning line(s) in $(ci_relpath "$_file")${_context:+ ($_context)}; strict warnings are on:$_note"
		ci_log_unexpected_warning_lines "$_file" | sed 's/^/    /'
		return "$CI_FAIL"
	fi
	if [ "${CI_STRICT_WARNINGS:-0}" -eq 1 ]; then
		ci_warn "$_total engine warning line(s) in $(ci_relpath "$_file")${_context:+ ($_context)}; all accepted:$_note"
	else
		ci_warn "$_total engine warning line(s) in $(ci_relpath "$_file")${_context:+ ($_context)} (surfaced, not fatal; --strict-warnings fails on unexpected ones):$_note"
	fi
	ci_log_warning_lines "$_file" | sed 's/^/    /'
	return "$CI_OK"
}

# ci_count_lines <stdin-text> : number of non-empty lines, normalised to a
# bare integer. `grep -c` prints 0 *and* exits 1 when nothing matches, so the
# `|| printf 0` idiom would otherwise produce "0\n0".
ci_count_lines() {
	_n="$(grep -c . 2>/dev/null || :)"
	case "$_n" in
		'' | *[!0-9]*) _n=0 ;;
	esac
	printf '%s\n' "$_n"
}

ci_log_error_count() {
	ci_log_error_lines "$1" | ci_count_lines
}

# ci_log_gate <logfile> : CI_OK when the captured engine log has no error lines.
# Essential because the pinned engine exits 0 even when a script fails to load
# or a scene references a missing resource; the log is the only signal.
ci_log_gate() {
	_n="$(ci_log_error_count "$1")"
	if [ "$_n" != "0" ]; then
		ci_fail "$_n engine error line(s) in $(ci_relpath "$1"):"
		ci_log_error_lines "$1" | sed 's/^/    /'
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

# Per-lab engine error allowances (`ERRORS:<file>` on a labs.list row; see
# tools/ci/README.md "Lab registry"). A few labs prove a refusal by provoking
# the product's own push_error() on purpose. An allowance names each such line
# and exactly how often it must appear; anything else still fails the lab.
#
# File format, one entry per line (`#` comments and blank lines ignored):
#   <count>|<line>
# <count> is the exact number of times the line must appear. <line> is either
# a literal whole engine error line starting `ERROR: `, or an extended regular
# expression anchored as `^ERROR: <literal text>...$`, without alternation.
#
# Lines matching CI_ERROR_NEVER_ALLOWED_RE are never covered, whatever an
# allowance declares: script errors, parse errors and failed script loads
# always fail a lab.
CI_ERROR_NEVER_ALLOWED_RE='SCRIPT ERROR|[Pp][Aa][Rr][Ss][Ee] [Ee][Rr][Rr][Oo][Rr]|Failed to load script'

# ci_project_file_inside <project dir> <relative path> : CI_OK when the path
# names a regular file whose physical location is inside <project dir>. The
# lexical refusal of absolute paths and `..` is not enough on its own: a
# symlinked directory component, or a symlink as the file itself, could name a
# file outside the project. Symlinked files are refused outright; directory
# components are resolved physically by ci_abs_path.
ci_project_file_inside() {
	{ [ -f "$1/$2" ] && [ ! -L "$1/$2" ]; } || return "$CI_FAIL"
	_pfi_root="$(ci_abs_path "$1")" || return "$CI_FAIL"
	_pfi_file="$(ci_abs_path "$1/$2")" || return "$CI_FAIL"
	case "$_pfi_file" in
		"$_pfi_root"/*) return "$CI_OK" ;;
	esac
	return "$CI_FAIL"
}

# ci_error_allowance_entries <file> : the entries of an allowance file.
ci_error_allowance_entries() {
	grep -vE '^[[:space:]]*(#|$)' "$1" 2>/dev/null || :
}

# ci_error_allowance_validate <file> : CI_OK when <file> is a well-formed
# allowance; otherwise prints one problem per line and returns CI_FAIL.
ci_error_allowance_validate() {
	if [ ! -f "$1" ]; then
		printf '%s\n' "allowance file not found"
		return "$CI_FAIL"
	fi
	_eav_entries="$(ci_error_allowance_entries "$1")"
	if [ -z "$_eav_entries" ]; then
		printf '%s\n' "no allowance entries"
		return "$CI_FAIL"
	fi
	_eav_rc="$CI_OK"
	_eav_seen=""
	_eav_cr="$(printf '\r')"
	while IFS= read -r _eav_line; do
		_eav_problem=""
		_eav_count="${_eav_line%%|*}"
		_eav_text="${_eav_line#*|}"
		# Engine error lines never end in a carriage return or a blank, so such
		# an entry could only fail later as an uncovered line; refuse it here.
		case "$_eav_line" in
			*"$_eav_cr"*) _eav_problem="contains a carriage return (CRLF line endings are not allowed)" ;;
			*[[:space:]]) _eav_problem="has trailing whitespace" ;;
			*'|'*) ci_is_positive_int "$_eav_count" || _eav_problem="count '$_eav_count' is not a positive integer" ;;
			*) _eav_problem="expected <count>|<line>" ;;
		esac
		if [ -z "$_eav_problem" ]; then
			case "$_eav_text" in
				'ERROR: '?*) : ;;
				'^ERROR: '[A-Za-z0-9]*'$')
					case "$_eav_text" in
						*'|'*) _eav_problem="a pattern may not use alternation: one entry covers one line" ;;
						*'\$') _eav_problem="a pattern must end with an unescaped \$ anchor" ;;
						*)
							printf '\n' | grep -Eq -- "$_eav_text" 2>/dev/null
							[ "$?" -le 1 ] || _eav_problem="not a valid extended regular expression"
							;;
					esac
					;;
				*) _eav_problem="must be a literal 'ERROR: ...' line or a pattern anchored as '^ERROR: <text>...\$'" ;;
			esac
		fi
		if [ -z "$_eav_problem" ] && printf '%s\n' "$_eav_text" | grep -Eq -- "$CI_ERROR_NEVER_ALLOWED_RE"; then
			_eav_problem="script errors, parse errors and failed script loads are never allowable"
		fi
		if [ -z "$_eav_problem" ] && printf '%s\n' "$_eav_seen" | grep -qxF -- "$_eav_text"; then
			_eav_problem="duplicate entry"
		fi
		_eav_seen="$_eav_seen
$_eav_text"
		if [ -n "$_eav_problem" ]; then
			printf '%s\n' "'$_eav_line': $_eav_problem"
			_eav_rc="$CI_FAIL"
		fi
	done <<CI_ALLOWANCE_ENTRIES
$_eav_entries
CI_ALLOWANCE_ENTRIES
	return "$_eav_rc"
}

# ci_log_error_allowance_judge <log> <allowance file> : CI_OK when every engine
# error line in <log> is covered by an entry of the (validated) allowance and
# every entry matched exactly its count. Entries are tried in file order and a
# line counts only for the first entry that covers it. On failure sets
# CI_ALLOW_REASON to engine-errors (a line no entry covers, or one that is never
# allowable) or error-allowance (an entry seen a different number of times),
# and CI_ALLOW_DETAIL to one line per problem.
ci_log_error_allowance_judge() {
	CI_ALLOW_REASON=""
	CI_ALLOW_DETAIL=""
	_eaj_all="$(ci_log_error_lines "$1" | sed 's/^[0-9]*://')"
	_eaj_never="$(printf '%s\n' "$_eaj_all" | grep -E -- "$CI_ERROR_NEVER_ALLOWED_RE" || :)"
	_eaj_pool="$(printf '%s\n' "$_eaj_all" | grep -vE -- "$CI_ERROR_NEVER_ALLOWED_RE" || :)"
	_eaj_counts=""
	while IFS= read -r _eaj_line; do
		[ -n "$_eaj_line" ] || continue
		_eaj_want="${_eaj_line%%|*}"
		_eaj_text="${_eaj_line#*|}"
		case "$_eaj_text" in
			'^'*)
				_eaj_seen="$(printf '%s\n' "$_eaj_pool" | grep -cE -- "$_eaj_text" || :)"
				_eaj_pool="$(printf '%s\n' "$_eaj_pool" | grep -vE -- "$_eaj_text" || :)"
				;;
			*)
				_eaj_seen="$(printf '%s\n' "$_eaj_pool" | grep -cxF -- "$_eaj_text" || :)"
				_eaj_pool="$(printf '%s\n' "$_eaj_pool" | grep -vxF -- "$_eaj_text" || :)"
				;;
		esac
		if [ "${_eaj_seen:-0}" != "$_eaj_want" ]; then
			_eaj_counts="$_eaj_counts
allowed $_eaj_want, seen ${_eaj_seen:-0}: $_eaj_text"
		fi
	done <<CI_ALLOWANCE_ENTRIES
$(ci_error_allowance_entries "$2")
CI_ALLOWANCE_ENTRIES
	_eaj_unexpected="$(printf '%s\n%s\n' "$_eaj_never" "$_eaj_pool" | grep -v '^$' || :)"
	if [ -n "$_eaj_unexpected" ]; then
		CI_ALLOW_REASON="engine-errors"
		CI_ALLOW_DETAIL="$(printf '%s\n' "$_eaj_unexpected" | sed 's/^/not allowed: /')$_eaj_counts"
		return "$CI_FAIL"
	fi
	if [ -n "$_eaj_counts" ]; then
		CI_ALLOW_REASON="error-allowance"
		CI_ALLOW_DETAIL="${_eaj_counts#?}"
		return "$CI_FAIL"
	fi
	return "$CI_OK"
}

ci_prune_logs() {
	# Keep the newest 20 logs; `out/` is local scratch and gitignored.
	[ -d "$CI_LOG_DIR" ] || return 0
	_count="$(ls -1 "$CI_LOG_DIR" 2>/dev/null | ci_count_lines)"
	if [ "$_count" -gt 20 ]; then
		ls -1t "$CI_LOG_DIR" 2>/dev/null | tail -n +21 | while read -r _old; do
			rm -f "$CI_LOG_DIR/$_old" 2>/dev/null
		done
	fi
}

# ci_tooling_selftest : run the tooling's own self-test (tests/run_tests.sh)
# for `validate`.
#
# `validate` proves the project is sound and `test` proves the engine checks
# fail correctly, but neither covers the tooling's own logic -- the pin parser,
# the digest comparison, the capture viewport override and the argument
# validation. Those are exactly where a silent no-op would let an unverified
# artifact through (M0.1) or report a capture at the wrong resolution as a
# success (M0.6). The suite runs from a private temporary directory.
#
# The console shows only failures, notes and the summary, so the full output,
# including each failing case's captured command output, is kept on every run
# in $CI_LOG_DIR/tooling-selftest/<run>-<attempt>.log and named in the
# verdict. The subdirectory keeps it out of ci_prune_logs, which removes all
# but the newest 20 top-level logs; an `all` run writes about 40.
ci_tooling_selftest() {
	_runner="$CI_TOOLS_DIR/tests/run_tests.sh"
	if [ ! -f "$_runner" ]; then
		ci_fail "missing tooling self-test: $(ci_relpath "$_runner")"
		return "$CI_FAIL"
	fi
	_st_log="$CI_LOG_DIR/tooling-selftest/${CI_RUN_NAME}-${CI_ATTEMPT_ID:-$$}.log"
	if ! mkdir -p "$CI_LOG_DIR/tooling-selftest" || [ -e "$_st_log" ] || [ -L "$_st_log" ]; then
		ci_fail "tooling self-test: cannot create a fresh log at $_st_log"
		ci_report "tooling-selftest result=fail reason=log-unavailable"
		return "$CI_FAIL"
	fi
	# Forward GODOT_BIN so the suite uses the same editor this command already
	# resolved (on CI that is the digest-verified downloaded binary). Without it
	# the hosted self-test cannot discover an engine and silently skips every
	# engine-backed export --check case even though the runner has one.
	_out="$(PROJECT_DIR="$CI_PROJECT" TOOLS_CI_DIR="$CI_TOOLS_DIR" GODOT_BIN="$GODOT_BIN" sh "$_runner" 2>&1)"
	_status=$?
	if ! printf '%s\n' "$_out" >"$_st_log"; then
		ci_fail "tooling self-test: cannot write its full output to $_st_log"
		ci_report "tooling-selftest result=fail reason=log-unavailable exit=$_status"
		return "$CI_FAIL"
	fi
	# Failures, notes and the summary line; the passing case lines stay in the
	# self-test's own output so `validate` remains readable.
	printf '%s\n' "$_out" | grep -E '^\[ci-selftest\] (.*-> no|summary|note|PASS|FAIL)' | sed 's/^/    /'
	if [ "$_status" -ne 0 ]; then
		ci_fail "tooling self-test exited $_status; full output: $(ci_relpath "$_st_log")"
		ci_note "re-run directly for the full case list: sh tools/ci/tests/run_tests.sh"
		ci_report "tooling-selftest result=fail exit=$_status log=$_st_log"
		return "$CI_FAIL"
	fi
	_summary="$(printf '%s\n' "$_out" | grep -E '^\[ci-selftest\] summary' | tail -n 1)"
	ci_ok "tooling self-test passed${_summary:+ ($_summary)}; full output: $(ci_relpath "$_st_log")"
	ci_report "tooling-selftest result=pass log=$_st_log"
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# Godot discovery and the engine pin (PLAN.md M0.1)
# ---------------------------------------------------------------------------
GODOT_BIN="${GODOT_BIN:-}"
GODOT_VERSION_FULL=""
_CI_GODOT_VERSION_TMP=""

_ci_cleanup_godot_version() {
	[ -n "$_CI_GODOT_VERSION_TMP" ] || return 0
	rm -f "$_CI_GODOT_VERSION_TMP" 2>/dev/null || :
	_CI_GODOT_VERSION_TMP=""
	return 0
}

# ci_find_godot : resolves $GODOT_BIN and verifies it runs.
ci_find_godot() {
	if [ -n "$GODOT_BIN" ]; then
		[ -x "$GODOT_BIN" ] || ci_die "GODOT_BIN is set but not executable: $GODOT_BIN"
	else
		for candidate in \
			"$(command -v godot 2>/dev/null)" \
			"$(command -v godot4 2>/dev/null)" \
			"$(command -v Godot 2>/dev/null)" \
			"/Applications/Godot.app/Contents/MacOS/Godot" \
			"/opt/homebrew/bin/godot" \
			"/usr/local/bin/godot" \
			"/usr/bin/godot"
		do
			if [ -n "$candidate" ] && [ -x "$candidate" ]; then
				GODOT_BIN="$candidate"
				break
			fi
		done
	fi
	[ -n "$GODOT_BIN" ] || ci_die "no Godot editor binary found. Set GODOT_BIN=/path/to/godot (see tools/ci/README.md)."

	# Keep the bounded call in this shell. A command substitution would give the
	# watchdog to a subshell whose identity is unavailable to ci.sh's signal
	# traps, so interruption could leave that watchdog behind.
	_CI_GODOT_VERSION_TMP="$(mktemp "$CI_OUT/.ci-godot-version.XXXXXX" 2>/dev/null)" ||
		ci_die "cannot create engine version capture file in $CI_OUT"
	ci_run_bounded 30 "$GODOT_BIN" --version >"$_CI_GODOT_VERSION_TMP" 2>/dev/null
	_ci_version_rc=$?
	GODOT_VERSION_FULL=""
	IFS= read -r GODOT_VERSION_FULL <"$_CI_GODOT_VERSION_TMP" || :
	_ci_cleanup_godot_version
	[ "$_ci_version_rc" -eq 0 ] || ci_die "engine version probe failed with exit $_ci_version_rc: $GODOT_BIN"
	[ -n "$GODOT_VERSION_FULL" ] || ci_die "cannot read the engine version from: $GODOT_BIN"
	# Example: 4.7.2.stable.official.ed1daf0bf
	case "$GODOT_VERSION_FULL" in
		*.*.*) : ;;
		*) ci_die "unexpected engine version string from $GODOT_BIN: $GODOT_VERSION_FULL" ;;
	esac
}

# ci_pin_load : reads the pinned engine version into CI_PIN_* variables.
#
# Precedence: tools/toolchain/pin/engine.txt when the project carries it, because
# that is the M0.1 record (PLAN.md M0.1) and holds the upstream-verification
# status; tools/ci/pin/engine.txt is the fallback for a standalone checkout of
# this tooling. Both files use the same fields, so a single source of truth is
# kept even though the files live in different owned directories.
# ci_pin_load : reads the pinned engine version into CI_PIN_* variables.
#
# Two pin files with two different jobs, so neither can silently win:
#
#   tools/toolchain/pin/engine.txt  the M0.1 record for the INSTALLED toolchain
#                                   (version, official sources, local digests,
#                                   upstream-verification status). Authoritative
#                                   for the version fields when the project
#                                   carries it, so the two files cannot drift
#                                   apart on what version is required.
#   tools/ci/pin/engine.txt         owned by tools/ci/**. Always supplies the
#                                   RELEASE ARTIFACT fields: the official
#                                   archive CI downloads and verifies before
#                                   extraction and execution. The toolchain
#                                   record deliberately does not carry them: a
#                                   digest recorded on one host for an installed
#                                   file is not a portable expectation, but a
#                                   published release archive is the same bytes
#                                   everywhere.
#
# Both files use `key=value` lines, so a single parser reads either.
CI_PIN_SOURCE=""
CI_PIN_VERSION_STRING=""
CI_PIN_UPSTREAM_VERIFIED=""
# Official release artifact that CI downloads and verifies before use. Empty
# means "not recorded"; ci_verify_digest refuses an empty expectation.
CI_PIN_RELEASE_URL=""
CI_PIN_RELEASE_CHECKSUMS_URL=""
CI_PIN_RELEASE_SHA512=""
CI_PIN_RELEASE_SHA256=""
CI_PIN_RELEASE_BINARY_SHA256=""
# Official export-template archive (the .tpz) that CI downloads and verifies
# before extraction, plus the publisher's SHA-512 of it. Same rule as the editor
# archive: a published release artifact is the same bytes everywhere, so its
# digest IS a portable expectation (Opus recheck finding E1).
CI_PIN_TEMPLATES_URL=""
CI_PIN_TEMPLATES_SHA512=""

# ci_pin_parse_version <file> : version/authority fields.
ci_pin_parse_version() {
	while IFS='=' read -r _key _value; do
		case "$_key" in
			'' | \#*) continue ;;
			major) CI_PIN_MAJOR="$_value" ;;
			minor) CI_PIN_MINOR="$_value" ;;
			patch) CI_PIN_PATCH="$_value" ;;
			tag) CI_PIN_TAG="$_value" ;;
			version_string) CI_PIN_VERSION_STRING="$_value" ;;
			upstream_verified) CI_PIN_UPSTREAM_VERIFIED="$_value" ;;
		esac
	done <"$1"
}

# ci_pin_parse_release <file> : release-artifact fields (tools/ci's own pin).
ci_pin_parse_release() {
	while IFS='=' read -r _key _value; do
		case "$_key" in
			'' | \#*) continue ;;
			release_archive_url) CI_PIN_RELEASE_URL="$_value" ;;
			release_checksums_url) CI_PIN_RELEASE_CHECKSUMS_URL="$_value" ;;
			release_archive_sha512) CI_PIN_RELEASE_SHA512="$_value" ;;
			release_archive_sha256) CI_PIN_RELEASE_SHA256="$_value" ;;
			release_binary_sha256) CI_PIN_RELEASE_BINARY_SHA256="$_value" ;;
			templates_url) CI_PIN_TEMPLATES_URL="$_value" ;;
			templates_archive_sha512) CI_PIN_TEMPLATES_SHA512="$_value" ;;
		esac
	done <"$1"
}

ci_pin_load() {
	_own="$CI_TOOLS_DIR/pin/engine.txt"
	[ -f "$_own" ] || ci_die "missing engine pin file: $_own"
	_toolchain="$CI_PROJECT/tools/toolchain/pin/engine.txt"

	_pin="$_own"
	CI_PIN_SOURCE="$(ci_relpath "$_own")"
	if [ -f "$_toolchain" ]; then
		_pin="$_toolchain"
		CI_PIN_SOURCE="$(ci_relpath "$_toolchain") (M0.1 record)"
	fi

	ci_pin_parse_version "$_pin"
	# The release artifact block always comes from tools/ci's own pin file.
	ci_pin_parse_release "$_own"

	[ -n "$CI_PIN_MAJOR$CI_PIN_MINOR$CI_PIN_PATCH" ] || ci_die "engine pin file is incomplete: $_pin"
	return 0
}

# ci_check_engine_pin : prints one line per fact, returns CI_OK/CI_FAIL.
ci_check_engine_pin() {
	_rc="$CI_OK"
	_major="${GODOT_VERSION_FULL%%.*}"
	_rest="${GODOT_VERSION_FULL#*.}"
	_minor="${_rest%%.*}"
	_rest="${_rest#*.}"
	_patch="${_rest%%.*}"

	if [ "$_major" = "$CI_PIN_MAJOR" ] && [ "$_minor" = "$CI_PIN_MINOR" ] && [ "$_patch" = "$CI_PIN_PATCH" ]; then
		ci_ok "engine pin: $GODOT_VERSION_FULL matches pinned ${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH} (from $CI_PIN_SOURCE)"
	else
		ci_fail "engine pin: expected Godot ${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}, found $GODOT_VERSION_FULL ($GODOT_BIN); pin source: $CI_PIN_SOURCE"
		_rc="$CI_FAIL"
	fi

	# Advisory: the pinned build's exact --version string. A different official
	# build of the same version (another platform, another commit) prints a
	# different string, so this is a warning rather than a failure.
	if [ -n "$CI_PIN_VERSION_STRING" ] && [ "$CI_PIN_VERSION_STRING" != "$GODOT_VERSION_FULL" ]; then
		ci_warn "engine build string: pinned '$CI_PIN_VERSION_STRING', found '$GODOT_VERSION_FULL' (same version, different build)"
	fi

	case "$CI_PIN_UPSTREAM_VERIFIED" in
		yes)
			ci_ok "engine checksum: the pin records upstream verification (selected artifacts only; see tools/ci/pin/engine.txt for scope and tools/toolchain/pin/engine.txt for the M0.1 record)"
			;;
		no)
			ci_warn "engine checksum: pin records upstream_verified=no; the version is checked, the artifact digests are not verified here"
			;;
		*)
			ci_warn "engine checksum: pin does not record an upstream-verification status"
			;;
	esac

	# The release artifact CI downloads is pinned separately from the installed
	# editor: 'ci.sh verify-engine' compares it against the publisher's digest
	# BEFORE extraction and before execution (PLAN.md M0.1).
	if [ -n "$CI_PIN_RELEASE_SHA512" ]; then
		ci_ok "release artifact: pinned sha512 digest recorded for the official editor archive ($CI_PIN_RELEASE_URL)"
	else
		ci_warn "release artifact: no release_archive_sha512 recorded; 'ci.sh verify-engine' would refuse the download"
	fi

	# Export templates (needed by export preparation only). The engine reads
	# them from its own user-data directory; see ci_templates_engine_dir.
	_tdir="$(ci_templates_engine_dir || true)"
	_envdir="$(ci_templates_env_dir || true)"
	if [ -n "$_envdir" ] && [ "$_envdir" != "$_tdir" ]; then
		ci_warn "export templates: GODOT_TEMPLATES_DIR=$_envdir is NOT read by the engine (measured); the engine reads $_tdir"
	fi
	if [ -n "$_tdir" ] && [ -d "$_tdir/${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable" ]; then
		_tver="$(head -n 1 "$_tdir/${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable/version.txt" 2>/dev/null)"
		if [ "$_tver" = "${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable" ]; then
			ci_ok "export templates: ${_tver} installed in $_tdir"
		else
			ci_fail "export templates: version.txt reports '$_tver' in $_tdir"
			_rc="$CI_FAIL"
		fi
	elif [ -n "$_tdir" ]; then
		ci_warn "export templates: no ${CI_PIN_MAJOR}.${CI_PIN_MINOR}.${CI_PIN_PATCH}.stable directory in $_tdir (only needed by 'ci.sh export')"
	else
		ci_warn "export templates: template directory not found (only needed by 'ci.sh export')"
	fi

	ci_note "local artifact digests are checked by tools/toolchain/verify.sh on the machine that recorded them, not here: a digest from one host is not a portable expectation for another."
	return "$_rc"
}

# ci_templates_engine_dir : prints the directory the engine itself reads export
# templates from, following the engine's own user-data rules.
#
# MEASURED against the pinned engine (4.7.2.stable.official.ed1daf0bf), because
# Opus recheck finding E1 is exactly a check that looked in the wrong place:
# the engine reads <user data dir>/export_templates/<version>.stable and does
# NOT read $GODOT_TEMPLATES_DIR. The variable name does not appear in the engine
# binary at all, and an export with GODOT_TEMPLATES_DIR pointing at a complete
# template tree while the user-data directory is empty fails with
#   "No export template found at the expected path:
#    <HOME>/Library/Application Support/Godot/export_templates/4.7.2.stable/..."
# A presence check that honoured the variable could therefore pass a tree whose
# export then fails, which is the false green this function exists to prevent.
#
# Prints nothing and returns 1 when the user-data directory cannot be derived
# (no HOME on a Unix host, no APPDATA on Windows).
ci_templates_engine_dir() {
	[ -n "${HOME:-}" ] || return 1
	case "$(uname -s 2>/dev/null)" in
		Darwin) printf '%s/Library/Application Support/Godot/export_templates\n' "$HOME" ;;
		Linux)
			if [ -n "${XDG_DATA_HOME:-}" ]; then
				printf '%s/godot/export_templates\n' "$XDG_DATA_HOME"
			else
				printf '%s/.local/share/godot/export_templates\n' "$HOME"
			fi
			;;
		MINGW* | MSYS* | CYGWIN*)
			[ -n "${APPDATA:-}" ] || return 1
			printf '%s/Godot/export_templates\n' "$APPDATA"
			;;
		*) return 1 ;;
	esac
	return 0
}

# ci_engine_temp_dir : prints the directory the pinned engine stages exports in
# (EditorPaths::get_temp_dir(), which is OS::get_temp_path()). It honours
# neither TMPDIR nor HOME, so a per-run TMPDIR or HOME does not separate two
# exports:
#   * macOS: NSTemporaryDirectory() (platform/macos/os_macos.mm), the per-user
#     DARWIN_USER_TEMP_DIR. Measured: with TMPDIR set to a private directory,
#     OS.get_temp_dir() still returned /var/folders/.../T;
#   * other Unix hosts: the fixed "/tmp" (drivers/unix/os_unix.cpp).
# Every export writes <dir>/tmpproject.binary; macOS exports also stage the
# bundle in <dir>/<config/name>/ and extract fat binaries into <dir>/_lipo/,
# and Windows exports write <dir>/_tmp.ico. Two concurrent exports by one user
# therefore share these paths. Prints nothing and returns 1 when the directory
# cannot be determined (Windows hosts are not supported here).
ci_engine_temp_dir() {
	case "$(uname -s 2>/dev/null)" in
		Darwin)
			_etd="$(getconf DARWIN_USER_TEMP_DIR 2>/dev/null)" || return 1
			_etd="${_etd%/}"
			[ -n "$_etd" ] || return 1
			printf '%s\n' "$_etd"
			;;
		Linux | *BSD) printf '/tmp\n' ;;
		*) return 1 ;;
	esac
	return 0
}

# ci_engine_export_lock_path : the advisory lock file that serializes engine
# exports sharing ci_engine_temp_dir (see ci_export_build_inner). The lock
# lives in that directory, so its scope is exactly the engine's collision
# domain. CI_EXPORT_ENGINE_LOCK replaces the path; it exists for a caller
# that already excludes other exporters, such as the self-test case whose
# first export holds the shared lock while a second one runs. Pointing it
# anywhere else removes the protection.
CI_ENGINE_EXPORT_LOCK_NAME="roadstorm-ci-engine-export.ci-lock"
ci_engine_export_lock_path() {
	if [ -n "${CI_EXPORT_ENGINE_LOCK:-}" ]; then
		printf '%s\n' "$CI_EXPORT_ENGINE_LOCK"
		return 0
	fi
	_eld="$(ci_engine_temp_dir)" || return 1
	printf '%s/%s\n' "$_eld" "$CI_ENGINE_EXPORT_LOCK_NAME"
}

# ci_lock_tool : prints the advisory lock tool this host offers, flock(1) or
# lockf(1), and returns 1 when it has neither.
ci_lock_tool() {
	for _clt in flock lockf; do
		if command -v "$_clt" >/dev/null 2>&1; then
			printf '%s\n' "$_clt"
			return 0
		fi
	done
	return 1
}

# ci_engine_export_lock_take : the one way every export path in the repo
# (ci.sh export, tools/export_smoke/run_export_smoke.sh) enters the engine.
# Opens ci_engine_export_lock_path on fd 6 without truncating it and takes an
# exclusive advisory lock, waiting at most CI_EXPORT_ENGINE_LOCK_WAIT seconds
# (default 900), then failing closed. The caller runs the engine while fd 6 is
# open and calls ci_engine_export_lock_release afterwards. The engine child
# inherits fd 6 on purpose: a writer that outlives a killed caller keeps the
# temp directory locked until it exits. Any other long-lived child started
# while the lock is held (a timeout watchdog, say) must close fd 6, or it
# keeps the lock after the release.
#
# On success sets CI_ENGINE_LOCK_FILE and CI_ENGINE_LOCK_WAITED (seconds).
# On failure returns 1 with fd 6 closed, CI_ENGINE_LOCK_REASON set to
# engine-lock-path, lock-path-invalid, lock-tool-missing, lock-open-failed or
# lock-timeout, and CI_ENGINE_LOCK_DETAIL a one-line explanation for the
# caller to print in its own format.
CI_ENGINE_EXPORT_LOCK_WAIT_DEFAULT=900
CI_ENGINE_LOCK_FILE=""
CI_ENGINE_LOCK_WAIT=""
CI_ENGINE_LOCK_TOOL=""
CI_ENGINE_LOCK_WAITED=0
CI_ENGINE_LOCK_REASON=""
CI_ENGINE_LOCK_DETAIL=""
ci_engine_export_lock_take() {
	CI_ENGINE_LOCK_FILE=""
	CI_ENGINE_LOCK_TOOL=""
	CI_ENGINE_LOCK_WAITED=0
	CI_ENGINE_LOCK_REASON=""
	CI_ENGINE_LOCK_DETAIL=""
	CI_ENGINE_LOCK_WAIT="${CI_EXPORT_ENGINE_LOCK_WAIT:-$CI_ENGINE_EXPORT_LOCK_WAIT_DEFAULT}"
	if ! CI_ENGINE_LOCK_FILE="$(ci_engine_export_lock_path)"; then
		CI_ENGINE_LOCK_FILE=""
		CI_ENGINE_LOCK_REASON="engine-lock-path"
		CI_ENGINE_LOCK_DETAIL="cannot determine the engine's export staging directory on $(uname -s); refusing to export without the engine export lock"
		return 1
	fi
	if [ -L "$CI_ENGINE_LOCK_FILE" ] || { [ -e "$CI_ENGINE_LOCK_FILE" ] && [ ! -f "$CI_ENGINE_LOCK_FILE" ]; }; then
		CI_ENGINE_LOCK_REASON="lock-path-invalid"
		CI_ENGINE_LOCK_DETAIL="refusing a symlink or non-regular engine export lock path: $CI_ENGINE_LOCK_FILE (remove or replace it manually)"
		return 1
	fi
	if ! CI_ENGINE_LOCK_TOOL="$(ci_lock_tool)"; then
		CI_ENGINE_LOCK_TOOL=""
		CI_ENGINE_LOCK_REASON="lock-tool-missing"
		CI_ENGINE_LOCK_DETAIL="neither flock(1) nor lockf(1) is available; refusing to export without the engine export lock"
		return 1
	fi
	# Probe the open in a subshell first: a failed redirection on `exec` exits
	# dash, and `command exec` inside a function crashes macOS /bin/sh (bash
	# 3.2.57, measured: abort before the next command).
	if ! ( : >>"$CI_ENGINE_LOCK_FILE" ) 2>/dev/null; then
		CI_ENGINE_LOCK_REASON="lock-open-failed"
		CI_ENGINE_LOCK_DETAIL="cannot open the engine export lock $CI_ENGINE_LOCK_FILE"
		return 1
	fi
	exec 6>>"$CI_ENGINE_LOCK_FILE"
	_elt_t0="$(date +%s)"
	if [ "$CI_ENGINE_LOCK_TOOL" = flock ]; then
		_elt_err="$(flock -x -w "$CI_ENGINE_LOCK_WAIT" 6 2>&1)"
	else
		_elt_err="$(lockf -s -t "$CI_ENGINE_LOCK_WAIT" 6 2>&1)"
	fi
	_elt_rc=$?
	if [ "$_elt_rc" -ne 0 ]; then
		exec 6>&-
		CI_ENGINE_LOCK_REASON="lock-timeout"
		CI_ENGINE_LOCK_DETAIL="timed out after ${CI_ENGINE_LOCK_WAIT}s waiting for lock $CI_ENGINE_LOCK_FILE (tool $CI_ENGINE_LOCK_TOOL rc $_elt_rc); another export is still active or the lock path is not writable${_elt_err:+: $_elt_err}"
		return 1
	fi
	CI_ENGINE_LOCK_WAITED=$(($(date +%s) - _elt_t0))
	return 0
}

ci_engine_export_lock_release() {
	exec 6>&-
}

# ci_templates_env_dir : prints $GODOT_TEMPLATES_DIR when it names an existing
# directory. The pinned engine does NOT read it (see ci_templates_engine_dir), so
# this is reported for information only -- never used to pass the export check.
ci_templates_env_dir() {
	if [ -n "${GODOT_TEMPLATES_DIR:-}" ] && [ -d "$GODOT_TEMPLATES_DIR" ]; then
		printf '%s\n' "$GODOT_TEMPLATES_DIR"
		return 0
	fi
	return 1
}

# ci_templates_version_dir <templates-root> : prints the pinned version's
# template directory (<root>/<major>.<minor>.<patch>.stable), which is the name
# the engine looks for regardless of where the root is.
ci_templates_version_dir() {
	_rtv_root="$1"
	[ -n "$_rtv_root" ] || return 1
	printf '%s/%s.%s.%s.stable\n' "$_rtv_root" "$CI_PIN_MAJOR" "$CI_PIN_MINOR" "$CI_PIN_PATCH"
	return 0
}

# ---------------------------------------------------------------------------
# Project copy
# ---------------------------------------------------------------------------
# Every engine run happens in a scratch copy of the project so the shared
# checkout's .godot/ import cache is never written by CI tooling. Reviewers
# get the same behaviour for their immutable source snapshots
# (plan/IMPLEMENTATION.md: "isolated .godot/import caches and output paths").
CI_PROJECT_COPY=""

ci_copy_project() {
	_src="$1"
	_dst="$2"
	rm -rf "$_dst" || ci_die "cannot clear scratch copy: $_dst"
	mkdir -p "$_dst" || ci_die "cannot create scratch copy: $_dst"

	_excludes=""
	if [ -n "${CI_OUT_REL_PATTERN:-}" ]; then
		_excludes="--exclude=$CI_OUT_REL_PATTERN"
	fi

	# ./build is CI export output (root .gitignore ignores /build/), not a
	# project resource. Excluding it keeps earlier presets' packages out of
	# later presets' scratch copies: without this, the Windows copy carries the
	# macOS zip and the Linux copy carries both, so each preset's input tree
	# depends on build order and tools/ci/out/project-copy bloats with packages.
	#
	# tar with --exclude works with both bsdtar (macOS) and GNU tar (Linux).
	if tar -cf - -C "$_src" --exclude=./.git --exclude=./.godot --exclude=./work --exclude=./build $_excludes . 2>/dev/null |
		(cd "$_dst" && tar -xf - 2>/dev/null); then
		:
	else
		ci_warn "tar copy failed; falling back to cp -R"
		cp -R "$_src/." "$_dst/" 2>/dev/null || ci_die "cannot copy project to $_dst"
		rm -rf "$_dst/.git" "$_dst/.godot" "$_dst/work" "$_dst/build" 2>/dev/null
	fi

	if [ ! -f "$_dst/project.godot" ]; then
		# Belt and braces: a silently empty copy would make later checks lie.
		ci_die "scratch copy has no project.godot ($_dst); refusing to run checks against it"
	fi
	# Remove the nested output directory if it survived the copy.
	if [ -n "${CI_OUT_REL_PATH:-}" ]; then
		rm -rf "$_dst/$CI_OUT_REL_PATH" 2>/dev/null
	fi
	return 0
}

# ci_tools_fingerprint : cheap content hash of the tooling itself, so a reused
# scratch copy can never run a stale copy of these scripts.
ci_tools_fingerprint() {
	( cd "$CI_TOOLS_DIR" 2>/dev/null && find . -type f ! -path './out/*' ! -path './out' -exec cat {} + 2>/dev/null ) |
		ci_sha256_stdin
}

# The pinned editor has occasionally aborted during shutdown after a clean
# headless import. Retry that specific exit once against the completed cache
# from the same private copy, avoiding a second cold import of identical assets.
# Errors, early aborts, warnings barred by the current gate, and failed retries
# still fail the preparation. Both logs retain their own invocation numbers.
ci_import_scratch() {
	ci_run_godot import --headless --path "$CI_PROJECT_COPY" --import && return "$CI_OK"
	[ "$CI_LAST_EXIT" -eq 134 ] || return "$CI_FAIL"
	grep -Eq '\[ DONE \].*loading_editor_layout' "$CI_LAST_LOG" || return "$CI_FAIL"
	[ "$(ci_log_error_count "$CI_LAST_LOG")" -eq 0 ] || return "$CI_FAIL"
	ci_log_warning_gate "$CI_LAST_LOG" "aborted headless import" || return "$CI_FAIL"
	[ "$CI_PROJECT_COPY" != "$CI_PROJECT" ] || return "$CI_FAIL"
	ci_warn "editor aborted after import completed; retrying once on the same private copy (original log: $CI_LAST_LOG)"
	ci_run_godot import-retry --headless --path "$CI_PROJECT_COPY" --import
}

# ci_prepare_copy : creates a fresh scratch copy and imports it once.
ci_prepare_copy() {
	# Per-attempt scratch copy root: concurrent exports that share a CI_OUT must
	# never recursively delete/rebuild one another's active project copy.
	CI_PROJECT_COPY="${ROADSTORM_CI_COPY_BASE:-$CI_OUT/project-copy}"
	_stamp="$CI_PROJECT_COPY/.ci-tools-fingerprint"
	_fingerprint="$(ci_tools_fingerprint)"
	if [ "${CI_REUSE_COPY:-0}" -eq 1 ] && [ -f "$CI_PROJECT_COPY/project.godot" ] && [ -d "$CI_PROJECT_COPY/.godot" ] &&
		[ -f "$_stamp" ] && [ "$(cat "$_stamp" 2>/dev/null)" = "$_fingerprint" ]; then
		ci_info "reusing scratch copy: $CI_PROJECT_COPY"
		return "$CI_OK"
	fi
	if [ "${CI_REUSE_COPY:-0}" -eq 1 ] && [ -f "$CI_PROJECT_COPY/project.godot" ]; then
		ci_warn "the tooling changed since the scratch copy was made; refreshing it"
	fi
	ci_step "preparing scratch project copy (shared .godot/ cache is not touched)"
	ci_copy_project "$CI_PROJECT" "$CI_PROJECT_COPY"
	# Overlay this checkout's tooling into the copy. Without it, a project
	# snapshot that carries an older tools/ci/ (or none at all) would run stale
	# scripts and report results for code that is not the one being tested.
	if ! tar -cf - -C "$CI_TOOLS_DIR" --exclude=./out . 2>/dev/null |
		(cd "$CI_PROJECT_COPY/tools/ci" 2>/dev/null && tar -xf - 2>/dev/null); then
		ci_warn "could not overlay tools/ci into the scratch copy; using the project's own tooling"
	fi
	ci_info "scratch copy: $CI_PROJECT_COPY"

	if [ -d "$CI_PROJECT_COPY/.godot" ]; then
		ci_info "scratch copy already has an import cache"
	else
		ci_step "importing the scratch copy (headless --import)"
		if ! ci_import_scratch; then
			ci_fail "headless import exited $CI_LAST_EXIT (log: $CI_LAST_LOG)"
			ci_log_error_lines "$CI_LAST_LOG" | sed 's/^/    /'
			return "$CI_FAIL"
		fi
	fi
	_errs="$(ci_log_error_count "$CI_LAST_LOG")"
	if [ "$_errs" != "0" ]; then
		ci_fail "import log contains $_errs engine error line(s) (log: $CI_LAST_LOG)"
		ci_log_error_lines "$CI_LAST_LOG" | sed 's/^/    /'
		return "$CI_FAIL"
	fi
	ci_ok "import: no engine errors in the scratch copy"
	# Warnings are surfaced here too, so the one this project is known to emit
	# (the nested tools/tick_probe/project.godot) is visible on every run rather
	# than only when someone greps the log by hand. Fatal only in strict mode.
	ci_log_warning_gate "$CI_LAST_LOG" "headless import" || return "$CI_FAIL"
	if [ ! -d "$CI_PROJECT_COPY/.godot" ]; then
		ci_fail "headless import produced no scratch cache (log: $CI_LAST_LOG)"
		return "$CI_FAIL"
	fi
	printf '%s\n' "$_fingerprint" >"$_stamp" 2>/dev/null
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# Project viewport size (used by the capture path)
# ---------------------------------------------------------------------------
# Godot's movie writer records the PROJECT VIEWPORT size, not the window size.
# `--resolution <W>x<H>` only requests a window size (verified against the
# pinned engine: it changes DisplayServer.window_get_size() while
# `--write-movie` still reports and records the project's viewport size). A
# capture therefore has to set the viewport size in the scratch copy's
# project.godot to record at the requested resolution. The shared checkout's
# project.godot is never touched.

# ci_project_viewport_size <project.godot> : prints "<w>x<h>" or nothing.
#
# Godot writes section-relative keys, so the viewport size appears as
# `window/size/viewport_width=1920` under `[display]`; a full
# `display/window/size/viewport_width=` form is accepted too.
ci_project_viewport_size() {
	_cfg="$1"
	[ -f "$_cfg" ] || return 1
	_out="$(awk '
		/^window\/size\/viewport_width=/ { v = $0; sub(/^[^=]*=/, "", v); w = v; next }
		/^display\/window\/size\/viewport_width=/ { v = $0; sub(/^[^=]*=/, "", v); w = v; next }
		/^window\/size\/viewport_height=/ { v = $0; sub(/^[^=]*=/, "", v); h = v; next }
		/^display\/window\/size\/viewport_height=/ { v = $0; sub(/^[^=]*=/, "", v); h = v; next }
		END { if (w != "" && h != "") printf "%sx%s\n", w, h }
	' "$_cfg" 2>/dev/null)"
	case "$_out" in
		'' | *[!0-9x]*) return 1 ;;
	esac
	printf '%s\n' "$_out"
}

# ci_set_project_viewport_size <project.godot> <w> <h> : rewrites the viewport
# (and any explicit window-size overrides) in place. Returns CI_FAIL when the
# file has no viewport_width/viewport_height keys to rewrite, so a silent
# no-op cannot be reported as a successful override.
ci_set_project_viewport_size() {
	_cfg="$1"
	_w="$2"
	_h="$3"
	[ -f "$_cfg" ] || return "$CI_FAIL"
	_tmp="$_cfg.ci-viewport.tmp"
	awk -v w="$_w" -v h="$_h" '
		/^window\/size\/viewport_width=/ { print "window/size/viewport_width=" w; seen++; next }
		/^display\/window\/size\/viewport_width=/ { print "display/window/size/viewport_width=" w; seen++; next }
		/^window\/size\/viewport_height=/ { print "window/size/viewport_height=" h; seen++; next }
		/^display\/window\/size\/viewport_height=/ { print "display/window/size/viewport_height=" h; seen++; next }
		/^window\/size\/window_width_override=/ { print "window/size/window_width_override=" w; next }
		/^display\/window\/size\/window_width_override=/ { print "display/window/size/window_width_override=" w; next }
		/^window\/size\/window_height_override=/ { print "window/size/window_height_override=" h; next }
		/^display\/window\/size\/window_height_override=/ { print "display/window/size/window_height_override=" h; next }
		{ print }
		END { if (seen < 2) exit 1 }
	' "$_cfg" >"$_tmp" 2>/dev/null || {
		rm -f "$_tmp" 2>/dev/null
		return "$CI_FAIL"
	}
	mv "$_tmp" "$_cfg" 2>/dev/null || {
		rm -f "$_tmp" 2>/dev/null
		return "$CI_FAIL"
	}
	return "$CI_OK"
}

# ---------------------------------------------------------------------------
# Export presets (export_presets.cfg)
# ---------------------------------------------------------------------------
# The required native targets from docs/TECHNICAL_DESIGN.md ("Packaging and
# operations"): macOS Apple Silicon, Windows x86-64, Linux x86-64. These are the
# plan's short names for those targets.
CI_EXPORT_PLATFORMS="macOS Windows Linux"

# ci_preset_table <export_presets.cfg> : prints one
# "<preset.N>\t<name>\t<platform>" line per [preset.N] section, with the name
# and platform exactly as written in the file (empty when a key is absent).
# Variables are prefixed so calling it never clobbers the caller's state.
ci_preset_table() {
	_tbl_cfg="$1"
	[ -f "$_tbl_cfg" ] || return 1
	awk '
		/^\[/ {
			if (inpreset) printf "%s\t%s\t%s\n", idx, name, platform
			inpreset = ($0 ~ /^\[preset\.[0-9]+\]$/)
			idx = ""; name = ""; platform = ""
			if (inpreset) { idx = $0; sub(/^\[/, "", idx); sub(/\]$/, "", idx) }
			next
		}
		inpreset && /^name=/ { v = $0; sub(/^name="/, "", v); sub(/"$/, "", v); name = v }
		inpreset && /^platform=/ { v = $0; sub(/^platform="/, "", v); sub(/"$/, "", v); platform = v }
		END { if (inpreset) printf "%s\t%s\t%s\n", idx, name, platform }
	' "$_tbl_cfg" 2>/dev/null
}

# ci_preset_platform_for <requirement> : prints the value Godot writes in a
# preset's `platform=` line for that required target; fails for an unknown
# requirement.
#
# The requirement names are the plan's; the preset values are Godot's, and they
# are NOT the same strings. Comparing a requirement against the preset file
# directly reported a covered platform as missing: Godot writes
# `platform="Windows Desktop"` for the Windows desktop target, not
# `platform="Windows"` ("Windows" names the template files
# windows_<mode>_x86_64.exe and the CI platform list, never a preset). The
# false "preset platform missing: Windows" that mapping fixes is why this
# function exists instead of a direct string comparison.
ci_preset_platform_for() {
	case "$1" in
		macOS) printf 'macOS\n' ;;
		Windows) printf 'Windows Desktop\n' ;;
		Linux) printf 'Linux\n' ;;
		*) return 1 ;;
	esac
	return 0
}

# ci_preset_platform_coverage <export_presets.cfg> : verifies every required
# native target has a preset whose platform value maps to it. Prints one
# ci_ok/ci_fail line per requirement and returns CI_OK/CI_FAIL, so a preset
# declared with a platform Godot does not use (or a missing preset) fails
# instead of being waved through.
#
# Every variable is prefixed (_cov_*): a plain _rc here would clobber the
# caller's result -- which is how a template failure earlier in
# `ci.sh export --check` could be forgotten by the time it returns.
ci_preset_platform_coverage() {
	_cov_cfg="$1"
	_cov_rc="$CI_OK"
	_cov_table="$(ci_preset_table "$_cov_cfg" 2>/dev/null)"
	for _cov_req in $CI_EXPORT_PLATFORMS; do
		_cov_want="$(ci_preset_platform_for "$_cov_req")"
		if printf '%s\n' "$_cov_table" | cut -f3 | grep -qxF -- "$_cov_want"; then
			ci_ok "preset platform covered: $_cov_req (platform=\"$_cov_want\")"
		else
			ci_fail "preset platform missing: $_cov_req (no preset with platform=\"$_cov_want\")"
			_cov_rc="$CI_FAIL"
		fi
	done
	return "$_cov_rc"
}

# ci_preset_field <export_presets.cfg> <preset.N> <key> : prints the value of
# <key> as written in that preset's own section or in its [preset.N.options]
# section, with surrounding quotes stripped. Prints nothing and returns 1 when
# the key is absent, so a caller can never mistake an empty line for a value.
ci_preset_field() {
	_pf_cfg="$1"
	_pf_idx="$2"
	_pf_key="$3"
	[ -f "$_pf_cfg" ] || return 1
	_pf_out="$(awk -v idx="$_pf_idx" -v key="$_pf_key" '
		/^\[/ { insec = ($0 == "[" idx "]" || $0 == "[" idx ".options]"); next }
		insec && index($0, key "=") == 1 {
			v = $0; sub(/^[^=]*=/, "", v); gsub(/^"|"$/, "", v); out = v
		}
		END { if (out != "") print out }
	' "$_pf_cfg" 2>/dev/null)"
	[ -n "$_pf_out" ] || return 1
	printf '%s\n' "$_pf_out"
	return 0
}

# ci_preset_index_for <export_presets.cfg> <preset name> : prints "preset.N"
# for the preset with that exact name, so the field reader above can be driven
# from a name the way `export --export <name>` is.
ci_preset_index_for() {
	_pi_cfg="$1"
	_pi_name="$2"
	[ -f "$_pi_cfg" ] || return 1
	_pi_out="$(ci_preset_table "$_pi_cfg" 2>/dev/null | awk -F'\t' -v n="$_pi_name" '$2 == n { print $1; exit }')"
	[ -n "$_pi_out" ] || return 1
	printf '%s\n' "$_pi_out"
	return 0
}

# ci_preset_architecture <export_presets.cfg> <preset.N> : prints the preset's
# binary_format/architecture, or fails when it is not declared. Opus recheck
# finding E2 is that a presence check accepting ANY architecture reported a
# green check for a build that cannot be produced: an export uses the
# architecture the preset declares, and a missing or different template fails
# at export time. Refusing to guess keeps the check honest.
ci_preset_architecture() {
	_pa_cfg="$1"
	_pa_idx="$2"
	_pa_arch="$(ci_preset_field "$_pa_cfg" "$_pa_idx" binary_format/architecture 2>/dev/null)" || return 1
	[ -n "$_pa_arch" ] || return 1
	printf '%s\n' "$_pa_arch"
	return 0
}

# ---------------------------------------------------------------------------
# Export template files
# ---------------------------------------------------------------------------
# The template file names the pinned official release ships, measured from
# export_templates/4.7.2.stable/ in that release (not invented):
#   macos.zip                     one universal archive for every architecture
#   windows_<mode>_<arch>.exe     x86_64 | x86_32 | arm64
#   linux_<mode>.<arch>           x86_64 | x86_32 | arm64 | arm32
# The Windows *_console.exe variants are accepted alternatives: Godot selects
# them when the preset enables the console wrapper, and the release ships both.

# ci_template_architectures <platform> : the architecture values Godot accepts
# for that platform, space separated. Fails for an unknown platform.
ci_template_architectures() {
	case "$1" in
		macOS) printf 'universal arm64 x86_64\n' ;;
		Windows) printf 'x86_64 x86_32 arm64\n' ;;
		Linux) printf 'x86_64 x86_32 arm64 arm32\n' ;;
		*) return 1 ;;
	esac
	return 0
}

# ci_template_files_for <platform> <architecture> <mode> : prints the template
# file name(s) the engine looks for, one per line. Fails for an architecture
# Godot does not accept on that platform, for an unknown platform, or for an
# unknown export mode, so a caller cannot fall back to "any file will do".
ci_template_files_for() {
	_tf_platform="$1"
	_tf_arch="$2"
	_tf_mode="$3"
	case "$_tf_mode" in
		debug | release) : ;;
		*) return 1 ;;
	esac
	_tf_known=no
	for _tf_a in $(ci_template_architectures "$_tf_platform" 2>/dev/null); do
		if [ "$_tf_a" = "$_tf_arch" ]; then
			_tf_known=yes
			break
		fi
	done
	[ "$_tf_known" = yes ] || return 1
	case "$_tf_platform" in
		macOS) printf 'macos.zip\n' ;;
		Windows)
			printf 'windows_%s_%s.exe\n' "$_tf_mode" "$_tf_arch"
			printf 'windows_%s_%s_console.exe\n' "$_tf_mode" "$_tf_arch"
			;;
		Linux) printf 'linux_%s.%s\n' "$_tf_mode" "$_tf_arch" ;;
		*) return 1 ;;
	esac
	return 0
}

# ci_is_positive_int <value> : true for a non-empty run of digits that is not
# zero. Used for --frames/--fps: `--quit-after 0` tells Godot to never quit, so
# accepting 0 would turn a bounded probe into an unbounded one.
ci_is_positive_int() {
	case "$1" in
		'' | *[!0-9]*) return 1 ;;
	esac
	case "$1" in
		*[!0]*) return 0 ;;
		*) return 1 ;;
	esac
}

# ci_is_wxh <value> : true for exactly "<positive int>x<positive int>".
ci_is_wxh() {
	case "$1" in
		'' | *x*x*) return 1 ;;
	esac
	case "$1" in
		*x*) : ;;
		*) return 1 ;;
	esac
	_w="${1%%x*}"
	_h="${1##*x}"
	ci_is_positive_int "$_w" || return 1
	ci_is_positive_int "$_h" || return 1
	return 0
}

# ci_probe_video_size <file> : prints "<w>x<h>" of the first video stream, or
# nothing when ffprobe is unavailable or the file has no video stream. Used to
# confirm what a capture ACTUALLY recorded instead of what was requested.
ci_probe_video_size() {
	_file="$1"
	[ -s "$_file" ] || return 1
	command -v ffprobe >/dev/null 2>&1 || return 1
	_out="$(ffprobe -v error -select_streams v:0 -show_entries stream=width,height \
		-of default=noprint_wrappers=1:nokey=1 "$_file" 2>/dev/null | tr '\n' ' ')"
	_w="$(printf '%s' "$_out" | awk '{print $1}')"
	_h="$(printf '%s' "$_out" | awk '{print $2}')"
	case "$_w$_h" in
		'' | *[!0-9\ ]*) return 1 ;;
	esac
	printf '%sx%s\n' "$_w" "$_h"
}

# ---------------------------------------------------------------------------
# Reports
# ---------------------------------------------------------------------------
CI_RUN_NAME="${CI_RUN_NAME:-run}"
CI_REPORT=""
# dev/inode of the reserved report, when an identity could be captured. Verdict
# appends use it to bind to that inode and to refuse creating a missing path.
CI_REPORT_IDENTITY=""
# Whether CI_REPORT_IDENTITY came from the private mktemp body or an authentic
# parent handoff, rather than being merely absent for a Python-less host.
CI_REPORT_IDENTITY_TRUSTED="no"
# Set by export build paths: their verdict appends must never fall back to a
# create-on-append when no identity could be bound.
CI_REPORT_REQUIRE_BOUND="0"
# Read descriptor held on the original private report body for the whole
# export handoff. While it is open the inode cannot be freed and reused, so a
# replacement at the pathname can never compare equal. Nested workers inherit
# this descriptor.
CI_REPORT_FD="7"
_CI_REPORT_FD_HELD="no"
# Unique id for THIS invocation/attempt (<utc>-<random>). The per-run report and
# the pack-inventory report share it, so a consumer can associate an inventory
# with the exact attempt that produced it (Sol recheck 675ec1c finding 2).
CI_ATTEMPT_ID=""

ci_init_report() {
	# A nested locked worker (ci.sh __export-inner) appends to the outer
	# invocation's report instead of creating a second one.
	if [ -n "${ROADSTORM_CI_REPORT:-}" ]; then
		CI_REPORT="$ROADSTORM_CI_REPORT"
		[ -n "${ROADSTORM_CI_ATTEMPT_ID:-}" ] && CI_ATTEMPT_ID="$ROADSTORM_CI_ATTEMPT_ID"
		CI_REPORT_IDENTITY=""
		CI_REPORT_IDENTITY_TRUSTED="no"
		# Authentic nested handoff: an inherited open descriptor on the original
		# body, plus its numeric identity. Without a usable descriptor this is not
		# trustworthy and export verification fails closed.
		case "${ROADSTORM_CI_REPORT_FD:-}" in
		7)
			_fd_id="$(ci_report_identity_fd 7 2>/dev/null)" || _fd_id=""
			if [ -n "$_fd_id" ]; then
				CI_REPORT_FD=7
				CI_REPORT_IDENTITY="$_fd_id"
				CI_REPORT_IDENTITY_TRUSTED=yes
				_CI_REPORT_FD_HELD=yes
			fi
			;;
		esac
		case "${ROADSTORM_CI_REPORT_IDENTITY:-}" in
		'') : ;;
		*[!0-9\ ]*) : ;;
		*) [ "$(printf '%s\n' "$ROADSTORM_CI_REPORT_IDENTITY" | wc -w | tr -d ' ')" = "2" ] || ROADSTORM_CI_REPORT_IDENTITY="" ;;
		esac
		return 0
	fi
	if [ -n "${ROADSTORM_CI_ATTEMPT_ID:-}" ]; then
		case "$ROADSTORM_CI_ATTEMPT_ID" in
			'' | *[!A-Za-z0-9._-]*) ci_die "ROADSTORM_CI_ATTEMPT_ID contains unsupported characters" ;;
		esac
		_fixed_attempt=yes
	fi
	mkdir -p "$CI_OUT/reports" 2>/dev/null
	_stamp="$(date -u +%Y%m%dT%H%M%SZ 2>/dev/null || date -u +%s)"
	# Reserve the FINAL evidence path exclusively and atomically: build the
	# header in a uniquely created temporary file, then hard-link it into place
	# at the exact destination. The link is create-only: it fails if any
	# occupant (regular file, dangling symlink, directory or symlink to one)
	# already exists, so a forced same-second token collision can never
	# overwrite prior evidence or write a child into a directory. There is
	# deliberately no non-atomic mv fallback.
	CI_REPORT=""
	_try=0
	while [ "$_try" -le 100 ]; do
		_body="$(mktemp "$CI_OUT/reports/.ci-report-body.XXXXXX" 2>/dev/null)" || break
		_rand="${_body##*/}"
		_rand="${_rand#.ci-report-body.}"
		if [ "${_fixed_attempt:-no}" = "yes" ]; then
			CI_ATTEMPT_ID="$ROADSTORM_CI_ATTEMPT_ID"
		else
			CI_ATTEMPT_ID="${_stamp}-${_rand}"
		fi
		_new_report="$CI_OUT/reports/${CI_RUN_NAME:-run}-${CI_ATTEMPT_ID}.txt"
		_body_ok=1
		printf 'attempt-id: %s\n' "$CI_ATTEMPT_ID" >"$_body" 2>/dev/null || _body_ok=0
		printf 'command: %s\n' "${CI_RUN_NAME:-run}" >>"$_body" 2>/dev/null || _body_ok=0
		printf 'utc: %s\n' "$_stamp" >>"$_body" 2>/dev/null || _body_ok=0
		printf 'project: %s\n' "${CI_PROJECT:-not set}" >>"$_body" 2>/dev/null || _body_ok=0
		printf 'godot: %s (%s)\n' "${GODOT_VERSION_FULL:-not resolved}" "${GODOT_BIN:-not resolved}" >>"$_body" 2>/dev/null || _body_ok=0
		printf 'os: %s %s\n' "$(uname -s 2>/dev/null)" "$(uname -r 2>/dev/null)" >>"$_body" 2>/dev/null || _body_ok=0
		printf 'source-sha: %s\n' "${ROADSTORM_SOURCE_SHA:-not recorded}" >>"$_body" 2>/dev/null || _body_ok=0
		if [ "$_body_ok" -ne 1 ]; then
			rm -f "$_body" 2>/dev/null
			ci_die "could not write the complete reserved report body $_body in $CI_OUT/reports (unwritable filesystem or exhausted disk); refusing to link an unverified report"
		fi
		# Open the private body read-only and keep that descriptor for the whole
		# export handoff: it pins the inode, so a later replacement cannot reuse
		# the freed inode number (the Linux failure mode).
		#
		# Probe readability in a subshell first. A failed redirection on the
		# special builtin `exec` terminates a non-interactive dash shell before
		# the cleanup below, leaving a .ci-report-body.* file behind (Opus
		# recheck N3); the subshell turns that ordinary failure into a status.
		# `command exec` is deliberately NOT used: bash-as-sh clears the
		# caller's positional parameters around it.
		exec 7>&-
		if ! ( : <"$_body" ) 2>/dev/null ||
			! exec 7<"$_body"; then
			rm -f "$_body" 2>/dev/null
			ci_die "cannot hold a read descriptor on the reserved report body $_body; refusing to publish an unbound report"
		fi
		_CI_REPORT_FD_HELD=yes
		CI_REPORT_FD=7
		_cri_id="$(ci_report_identity_fd 7 2>/dev/null)" || _cri_id=""
		if [ -n "$_cri_id" ]; then
			CI_REPORT_IDENTITY="$_cri_id"
			CI_REPORT_IDENTITY_TRUSTED=yes
		else
			# Descriptor held, but no interpreter to number the inode (Python-less
			# ln -T host). Reservation still works for pin; an export refuses
			# before reading or appending the report because no authentic identity
			# is bound.
			CI_REPORT_IDENTITY=""
			CI_REPORT_IDENTITY_TRUSTED=no
		fi
		_link_rc=0
		ci_link_create_only "$_body" "$_new_report" 2>/dev/null || _link_rc=$?
		if [ "$_link_rc" -eq 0 ]; then
			rm -f "$_body" 2>/dev/null
			CI_REPORT="$_new_report"
			break
		fi
		exec 7>&-
		_CI_REPORT_FD_HELD=no
		rm -f "$_body" 2>/dev/null
		if [ "$_link_rc" -eq 2 ]; then
			ci_die "atomic report reservation is unavailable: no working python3/GNU ln -T, or the link failed for a non-collision reason (permission, cross-device, unwritable path); refusing to reserve a report in $CI_OUT/reports"
		fi
		_try=$((_try + 1))
	done
	if [ -z "$CI_REPORT" ] || [ -z "$CI_ATTEMPT_ID" ]; then
		ci_die "could not exclusively reserve a per-attempt report in $CI_OUT/reports (hard-link publication unavailable or all 100 candidate names occupied)"
	fi
}


ci_report() {
	[ -n "$CI_REPORT" ] || return 0
	# Never create a missing path and never follow a symlink: a verdict append
	# must land on the reserved report inode, not on a replacement created by
	# the append itself. When an identity was bound, a small isolated Python
	# helper opens O_WRONLY|O_APPEND without O_CREAT and re-verifies dev/inode.
	if [ -L "$CI_REPORT" ] || [ ! -f "$CI_REPORT" ]; then
		return 1
	fi
	if [ -n "$CI_REPORT_IDENTITY" ]; then
		ci_append_report_verdict "$*"
		return "$?"
	fi
	# Export verdict paths must never create a missing report. Without a bound
	# identity there is no verified target, so fail closed rather than recreate.
	if [ "${CI_REPORT_REQUIRE_BOUND:-0}" = "1" ]; then
		return 1
	fi
	# Return the append status: a caller emitting a PASS verdict must not be
	# able to exit 0 while the verdict silently failed to reach the report.
	printf '%s\n' "$*" >>"$CI_REPORT" 2>/dev/null
}

# Close the held read descriptor, if this process owns one. A read
# descriptor never blocks writers, but closing explicitly avoids leaking it
# into unrelated long-lived children.
_ci_close_report_fd() {
	[ "${_CI_REPORT_FD_HELD:-no}" = "yes" ] || return 0
	# Literal descriptor number: `exec "$var">&-` is parsed as running a
	# command named by the variable while closing stdout (sh/dash exit 127).
	# No 2>/dev/null here: on a redirection-only exec it would permanently point
	# this shell's stderr at /dev/null.
	exec 7>&-
	_CI_REPORT_FD_HELD=no
}

# ci_report_identity <file> : print "<st_dev> <st_ino>" for a path. Used by
# diagnostics and tests; export binding uses the held descriptor below.
ci_report_identity() {
	python3 -I -c 'import os, sys
st = os.stat(sys.argv[1])
print("%d %d" % (st.st_dev, st.st_ino))' "$1" 2>/dev/null
}

# ci_report_identity_fd <fd> : print "<st_dev> <st_ino>" of an open descriptor.
ci_report_identity_fd() {
	python3 -I -c 'import os, sys
st = os.fstat(int(sys.argv[1]))
print("%d %d" % (st.st_dev, st.st_ino))' "$1" 2>/dev/null
}

# ci_report_matches_bound_fd <path> : true when the pathname still refers to
# the inode pinned by the held descriptor. A replacement with a reused
# inode number cannot match while the descriptor is open.
#
# One no-follow stat supplies BOTH facts: a symlink whose target is a second
# name for the authentic inode must not pass merely because os.stat follows it,
# and a FIFO substituted for the report must not pass either. The lstat result
# must itself be a regular file, matching the descriptor opened on the private
# body; only then are dev/inode compared.
ci_report_matches_bound_fd() {
	[ -n "$CI_REPORT_FD" ] || return 1
	python3 -I -c 'import os, stat as statmod, sys
path, rfd = sys.argv[1], int(sys.argv[2])
try:
    expected = os.fstat(rfd)
    actual = os.lstat(path)
except OSError:
    sys.exit(1)
if not statmod.S_ISREG(expected.st_mode) or not statmod.S_ISREG(actual.st_mode):
    sys.exit(1)
if (expected.st_dev, expected.st_ino) != (actual.st_dev, actual.st_ino):
    sys.exit(1)' "$1" "$CI_REPORT_FD" 2>/dev/null
}

# ci_append_report_verdict <message> : append one line to the reserved report.
# Opens with O_WRONLY|O_APPEND|O_NONBLOCK and NO O_CREAT, then compares the
# opened descriptor against the held body descriptor; a missing, swapped or
# FIFO target fails closed instead of being created or blocking.
ci_append_report_verdict() {
	python3 -I -c 'import os, stat as statmod, sys
path, rfd, message = sys.argv[1], int(sys.argv[2]), sys.argv[3]
try:
    expected = os.fstat(rfd)
except OSError:
    sys.exit(1)
flags = os.O_WRONLY | os.O_APPEND | os.O_NONBLOCK
if hasattr(os, "O_NOFOLLOW"):
    flags |= os.O_NOFOLLOW
try:
    fd = os.open(path, flags)
except OSError:
    sys.exit(1)
try:
    actual = os.fstat(fd)
    if not statmod.S_ISREG(actual.st_mode):
        sys.exit(1)
    if (expected.st_dev, expected.st_ino) != (actual.st_dev, actual.st_ino):
        sys.exit(1)
    data = (message + "\n").encode("utf-8")
    while data:
        written = os.write(fd, data)
        data = data[written:]
finally:
    os.close(fd)' "$CI_REPORT" "$CI_REPORT_FD" "$1" 2>/dev/null
}

# ci_report_has_attempt_header <file> <attempt-id> : true only when the
# reserved report contains EXACTLY this attempt's header line. A substring,
# comment, prefix or suffix match is not evidence: the whole line must equal
# "attempt-id: <id>" and the id must use the bounded token alphabet.
#
# This reads by pathname and therefore must never be used for a bound export
# path: a swap to a FIFO between the identity check and this awk open blocks
# indefinitely. Export paths use ci_report_has_attempt_header_fd instead.
ci_report_has_attempt_header() {
	[ -n "$1" ] && [ -n "$2" ] || return 1
	case "$2" in
	'' | *[!A-Za-z0-9._-]*) return 1 ;;
	esac
	awk -v _crah_id="$2" 'NR == 1 && $0 == "attempt-id: " _crah_id { _crah_found = 1 } END { exit _crah_found ? 0 : 1 }' "$1" 2>/dev/null
}

# ci_report_first_line_fd <fd> : print the first line of an open descriptor.
# os.pread reads at offset 0 WITHOUT advancing the shared file offset, so the
# held descriptor can be re-read later and concurrent writers are undisturbed.
ci_report_first_line_fd() {
	python3 -I -c 'import os, sys
try:
    data = os.pread(int(sys.argv[1]), 4096, 0)
except OSError:
    sys.exit(1)
sys.stdout.write(data.split(b"\n", 1)[0].decode("utf-8", "replace") + "\n")' "$1" 2>/dev/null
}

# ci_report_has_attempt_header_fd <fd> <attempt-id> : the same exact-first-line
# check, but through a held descriptor rather than the pathname. Because the
# descriptor is the pinned report body, a symlink, regular file or FIFO
# substituted at the path cannot alter the answer or block the read.
ci_report_has_attempt_header_fd() {
	[ -n "$1" ] && [ -n "$2" ] || return 1
	case "$2" in
	'' | *[!A-Za-z0-9._-]*) return 1 ;;
	esac
	[ "$(ci_report_first_line_fd "$1")" = "attempt-id: $2" ]
}

# The package inventory checker and every capability probe must use the same
# interpreter startup: isolated (-I), so PYTHONHOME/PYTHONPATH cannot make a
# preflight disagree with the real check.
CI_PYTHON3_IMPORTS="argparse, fnmatch, hashlib, json, os, shutil, struct, sys, tempfile, zipfile"
ci_python3() {
	python3 -I "$@"
}

# ci_new_evidence_file <dir> : create-only evidence file. mktemp guarantees a
# name that did not exist and is unique among concurrent attempts; the caller
# owns the resulting inode and may write it directly. Never overwrites.
ci_new_evidence_file() {
	_nef_dir="$1"
	mkdir -p "$_nef_dir" 2>/dev/null || return 1
	mktemp "$_nef_dir/ci-evidence.XXXXXX" 2>/dev/null
}

# ci_link_mechanism : detect the available exact-destination link(2)
# mechanism once per process and cache it in _ci_LINK_MECHANISM (python3, lnT
# or none). Returns 0 when a mechanism is available, 1 when none is. Callers
# must use the variable directly: running this through command substitution
# would lose the cache assignment to a subshell and re-probe every call.
_ci_LINK_MECHANISM=""
ci_link_mechanism() {
	if [ -z "$_ci_LINK_MECHANISM" ]; then
		if command -v python3 >/dev/null 2>&1 &&
			ci_run_bounded 10 python3 -I -c 'import os' >/dev/null 2>&1; then
			_ci_LINK_MECHANISM="python3"
		elif [ "$(uname -s 2>/dev/null)" = "Linux" ] && command -v ln >/dev/null 2>&1; then
			_ci_LINK_MECHANISM="lnT"
		else
			_ci_LINK_MECHANISM="none"
		fi
	fi
	[ "$_ci_LINK_MECHANISM" != "none" ]
}

# ci_link_create_only <source> <destination> : create a hard link at exactly
# <destination>, atomically, without writing through or into an occupant.
#
# Two-operand ln(1) is NOT exact-destination: given an existing directory, or a
# symlink to one, it descends and creates a CHILD link named after the source
# basename, exiting 0 (measured on macOS and GNU/Linux). A stat precheck is
# racy: the occupant can appear between the check and the link. link(2) is the
# atomic primitive; Python's os.link binds it portably on the supported macOS
# and Linux hosts and fails with EEXIST for a regular file, dangling symlink,
# directory or symlink-to-directory occupant. When Python 3 is unavailable,
# GNU coreutils `ln -T` provides the same exact-destination link(2)
# semantics on Linux when Python 3 is unavailable; busybox `ln -T` takes the
# same code path but is not verified on this project's hosts. Returns 0 only when the link exists at <destination>;
# every failure leaves the destination byte/link-exact. Returns 2 when no
# usable mechanism exists or a non-collision error (permission, cross-device,
# unwritable path, broken interpreter) makes retrying pointless; returns 1 for
# an occupant at the exact destination, which is the only case where trying
# another candidate name can help.
ci_link_create_only() {
	_lco_src="$1"
	_lco_dst="$2"
	[ -n "$_lco_src" ] && [ -n "$_lco_dst" ] || return 1
	[ -f "$_lco_src" ] || return 1
	if ! ci_link_mechanism; then
		return 2
	fi
	case "$_ci_LINK_MECHANISM" in
	python3)
		python3 -I -c 'import os, sys
try:
    os.link(sys.argv[1], sys.argv[2])
except OSError as exc:
    sys.exit(exc.errno or 1)' "$_lco_src" "$_lco_dst" 2>/dev/null
		_lco_rc=$?
		# EEXIST/EISDIR/ENOTDIR: the exact name is occupied or unusable as a
		# link target -- a candidate-name collision, safe to retry.
		case "$_lco_rc" in
		0) return 0 ;;
		17 | 20 | 21) return 1 ;;	# EEXIST, ENOTDIR, EISDIR
		*) return 2 ;;		# EACCES/EPERM/EXDEV/ENOENT/broken interpreter
		esac
		;;
	lnT)
		if ln -T -- "$_lco_src" "$_lco_dst" 2>/dev/null; then
			return 0
		fi
		# Classify AFTER the failed syscall: an occupant explains the refusal,
		# anything else is permanent and must fail fast rather than loop.
		if [ -e "$_lco_dst" ] || [ -L "$_lco_dst" ]; then
			return 1
		fi
		return 2
		;;
	esac
	return 2
}

# ci_publish_report_exclusive <source> <final-name> : publish an existing report
# at its final per-attempt name WITHOUT replacing anything already there.
# ci_link_create_only addresses the exact destination atomically, so a regular
# file, dangling symlink, directory or symlink-to-directory occupant is
# refused and left byte/link-exact; nothing is linked into a target directory.
# The source is deliberately kept after a successful link, so both pathnames
# resolve to one inode: a parent/worker handoff through either name keeps
# reading the same report. Returns 0 when publication succeeded (or
# source == final-name), nonzero when it did not.
ci_publish_report_exclusive() {
	_pre_src="$1"
	_pre_dst="$2"
	[ -n "$_pre_src" ] && [ -n "$_pre_dst" ] || return 1
	[ -f "$_pre_src" ] || return 1
	[ "$_pre_src" = "$_pre_dst" ] && return 0
	ci_link_create_only "$_pre_src" "$_pre_dst"
}

# ---------------------------------------------------------------------------
# Small utilities
# ---------------------------------------------------------------------------
# ci_yes_no <value> : normalises truthy strings.
ci_is_true() {
	case "$1" in
		1 | true | TRUE | True | yes | YES | on | ON) return 0 ;;
		*) return 1 ;;
	esac
}

# ci_sha256 <file> : portable sha256 (macOS has shasum, Linux usually sha256sum).
ci_sha256() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 "$1" 2>/dev/null | awk '{print $1}'
	elif command -v sha256sum >/dev/null 2>&1; then
		sha256sum "$1" 2>/dev/null | awk '{print $1}'
	else
		printf 'unavailable'
	fi
}

# ci_sha512 <file> : portable sha512. Needed because the publisher's
# SHA512-SUMS.txt is SHA-512, so the pinned artifact digest is compared with the
# same algorithm the publisher used rather than a re-derived one.
ci_sha512() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 512 "$1" 2>/dev/null | awk '{print $1}'
	elif command -v sha512sum >/dev/null 2>&1; then
		sha512sum "$1" 2>/dev/null | awk '{print $1}'
	else
		printf 'unavailable'
	fi
}

# ci_sha256_tool : prints the name of an available sha256 utility, or nothing.
ci_sha256_tool() {
	if command -v shasum >/dev/null 2>&1; then
		printf 'shasum'
	elif command -v sha256sum >/dev/null 2>&1; then
		printf 'sha256sum'
	fi
}

# ci_sha512_tool : prints the name of an available sha512 utility, or nothing.
ci_sha512_tool() {
	if command -v shasum >/dev/null 2>&1; then
		printf 'shasum'
	elif command -v sha512sum >/dev/null 2>&1; then
		printf 'sha512sum'
	fi
}

# ci_verify_digest <label> <file> <expected> <sha256|sha512>
# Returns CI_OK when the file's digest equals <expected>, CI_FAIL otherwise.
# An empty <expected> is a FAIL, not a pass: an unrecorded pin must never let an
# artifact through (PLAN.md M0.1: "never invent ... a digest").
ci_verify_digest() {
	_label="$1"
	_file="$2"
	_expected="$3"
	_algo="$4"

	[ -n "$_expected" ] || {
		ci_fail "$_label: no pinned digest recorded; refusing to accept the artifact unverified"
		return "$CI_FAIL"
	}
	case "$_algo" in
		sha256) _observed="$(ci_sha256 "$_file")" ;;
		sha512) _observed="$(ci_sha512 "$_file")" ;;
		*) ci_die "ci_verify_digest: unknown algorithm '$_algo'" ;;
	esac
	case "$_observed" in
		'' | unavailable)
			ci_fail "$_label: cannot compute a $_algo digest of $_file (file unreadable or no $_algo utility on PATH)"
			return "$CI_FAIL"
			;;
	esac
	if [ "$_observed" = "$_expected" ]; then
		ci_ok "$_label: $_algo matches the pinned digest ($_observed)"
		return "$CI_OK"
	fi
	ci_fail "$_label: $_algo MISMATCH"
	ci_fail "  expected: $_expected"
	ci_fail "  observed: $_observed"
	ci_fail "  file:     $_file"
	return "$CI_FAIL"
}

# ci_sha256_stdin : portable sha256 of standard input.
ci_sha256_stdin() {
	if command -v shasum >/dev/null 2>&1; then
		shasum -a 256 2>/dev/null | awk '{print $1}'
	elif command -v sha256sum >/dev/null 2>&1; then
		sha256sum 2>/dev/null | awk '{print $1}'
	else
		printf 'unavailable'
	fi
}

# ci_relpath <abs> : path relative to the project root, for reporting.
ci_relpath() {
	case "$1" in
		"$CI_PROJECT"/*) printf '%s\n' "${1#$CI_PROJECT/}" ;;
		*) printf '%s\n' "$1" ;;
	esac
}

# ci_tracked_output_paths <project-root> <rel-out-dir> : prints paths tracked
# in the Git index under <rel-out-dir>, one per line, EXCLUDING the exact
# sentinel "<rel-out-dir>/.gitignore" that keeps the scratch directory ignored
# while itself staying tracked. Every other tracked path is build output and is
# a failure: exempting the whole directory, or every dotfile, would defeat the
# check this function exists for.
#
# The real status of `git ls-files` is captured and returned: piping it would
# mask a failure, and a truncated or unreadable index must NEVER look like an
# empty path list (Sol recheck 8c6c928: git exited 128 while validate stayed
# green). Prints nothing and returns 0 only when Git/index is unavailable (the
# caller already decided whether that case applies).
ci_tracked_output_paths() {
	_top_root="$1"
	_top_rel="$2"
	[ -n "$_top_root" ] && [ -n "$_top_rel" ] || return 1
	command -v git >/dev/null 2>&1 || return 0
	if [ ! -d "$_top_root/.git" ] && [ ! -f "$_top_root/.git" ]; then
		return 0
	fi
	_top_out="$(cd "$_top_root" && git ls-files -- "$_top_rel")"
	_top_rc=$?
	if [ "$_top_rc" -ne 0 ]; then
		printf 'ci_tracked_output_paths: git ls-files failed in %s (exit %s)\n' "$_top_root" "$_top_rc" >&2
		return "$_top_rc"
	fi
	printf '%s\n' "$_top_out" | while IFS= read -r _top_path || [ -n "$_top_path" ]; do
		[ -n "$_top_path" ] || continue
		[ "$_top_path" = "$_top_rel/.gitignore" ] && continue
		printf '%s\n' "$_top_path"
	done
	return 0
}

# ci_preset_slug <preset-name> : lowercase, dash-separated token safe for log
# and report file names.
ci_preset_slug() {
	printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | tr -c '[:alnum:]-' '-' | tr -s '-'
}

# ci_abs_path <path> : prints <path> made absolute against the current working
# directory and resolved with FILESYSTEM semantics: a ".." following a
# symlinked component follows the target's parent, exactly as opening the
# caller's path would. Lexically collapsing ".." first is wrong --
# `caller/via/../package` with `via -> elsewhere/inner` reaches
# `elsewhere/package`, not `caller/package` (reproduced by Sol at 245ee1d).
# Even `cd` cannot be used on the whole path for this: shells apply ".."
# logically to the textual prefix, which reproduces the same error. Each
# component is therefore resolved step by step: symlinks are followed by the
# kernel, and ".." moves up from the PHYSICAL parent. The first component that
# does not exist (and everything after it) is appended unchanged, which is the
# best available answer for a path that cannot exist yet.
#
# A relative export --out must be canonicalised against the CALLER's directory
# before Godot sees it: Godot resolves a relative export path against --path
# (the scratch project), which is the hosted-run defect where the package
# landed in tools/ci/out/project-copy and the wrapper reported "export produced
# no output". Returns 1 on an empty argument.
ci_abs_path() {
	_cap_in="$1"
	[ -n "$_cap_in" ] || return 1
	case "$_cap_in" in
		/*) : ;;
		*) _cap_in="${PWD:-$(pwd)}/$_cap_in" ;;
	esac
	# Remove "." and duplicate separators ONLY. ".." must stay: whether it
	# cancels the previous component depends on whether that component is a
	# symlink, which only stepwise filesystem resolution can honour.
	_cap_comps="$(printf '%s\n' "$_cap_in" | awk '
		BEGIN { RS = "/" }
		$0 == "" || $0 == "." { next }
		{ print }
	')"
	_cap_cur="/"
	_cap_tail=""
	_cap_missing=0
	while IFS= read -r _cap_comp; do
		[ -n "$_cap_comp" ] || continue
		if [ "$_cap_missing" -eq 1 ]; then
			_cap_tail="$_cap_tail/$_cap_comp"
			continue
		fi
		if [ "$_cap_comp" = ".." ]; then
			_cap_cur="${_cap_cur%/*}"
			[ -n "$_cap_cur" ] || _cap_cur="/"
			continue
		fi
		case "$_cap_cur" in
			/) _cap_next="/$_cap_comp" ;;
			*) _cap_next="$_cap_cur/$_cap_comp" ;;
		esac
		if [ -d "$_cap_next" ]; then
			_cap_resolved="$(cd "$_cap_next" 2>/dev/null && { pwd -P 2>/dev/null || pwd; })" || {
				_cap_tail="$_cap_comp"
				_cap_missing=1
				continue
			}
			_cap_cur="$_cap_resolved"
		else
			_cap_tail="$_cap_comp"
			_cap_missing=1
		fi
	done <<EOF
$_cap_comps
EOF
	if [ -n "$_cap_tail" ]; then
		case "$_cap_cur" in
			/) _cap_cur="/$_cap_tail" ;;
			*/) _cap_cur="${_cap_cur}${_cap_tail}" ;;
			*) _cap_cur="$_cap_cur/$_cap_tail" ;;
		esac
	fi
	printf '%s\n' "$_cap_cur"
}
