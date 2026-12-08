#!/bin/sh
# shellcheck disable=SC1090,SC2034,SC2329,SC2094,SC2317
# Bounded, hermetic regressions for the ci.sh watchdog lifecycle.
#
# Safety contract:
# - The harness signals only a worker it started and still owns as $!.
# - Signals aimed at the fake writer or its supervising subshell are mocked.
# - Fake children self-expire quickly; no process enumeration, process-group
#   signalling, kill 0, negative PID, /tmp default, HOME or CODEX_HOME change.
# - Reaping evidence comes from delegated wait calls on PIDs pinned as $! by
#   the production shell, not from process-table inspection.

set -u
WATCHDOG_TEST_SHELL="${WATCHDOG_TEST_SHELL:-sh}"
if ! command -v "$WATCHDOG_TEST_SHELL" >/dev/null 2>&1; then
	printf 'watchdog_safe_test: worker shell not found: %s\n' "$WATCHDOG_TEST_SHELL" >&2
	exit 2
fi

_watchdog_test_worker() {
	. "$WATCHDOG_TEST_COMMON"

	# Record all signal attempts. Only attempts aimed at the fake writer or its
	# direct supervising subshell are mocked; watchdog/sleep cleanup remains
	# real so the test can prove that those direct children are waited for.
	kill() {
		printf 'kill %s\n' "$*" >>"$WATCHDOG_TEST_CASE/signals.log"
		if [ "$#" -eq 2 ] && [ -s "$WATCHDOG_TEST_CASE/writer.pid" ] &&
			[ -s "$WATCHDOG_TEST_CASE/supervisor.pid" ]; then
			_wtt_writer="$(cat "$WATCHDOG_TEST_CASE/writer.pid")"
			_wtt_supervisor="$(cat "$WATCHDOG_TEST_CASE/supervisor.pid")"
			if [ "$2" = "$_wtt_writer" ] || [ "$2" = "$_wtt_supervisor" ]; then
				printf 'writer-signal %s %s\n' "$1" "$2" >>"$WATCHDOG_TEST_CASE/signals.log"
				return 0
			fi
		fi
		command kill "$@"
	}

	# Delegate to the real shell builtin. The log proves wait was invoked for
	# the exact pinned child and records the status by which it was reaped.
	wait() {
		# Deterministically interrupt cleanup while the worker still owns its
		# direct watchdog child. $$ is this directly started worker, never an
		# enumerated or recycled PID. The signal trap must defer its exit until
		# this wait and the surrounding stop/cleanup have finished.
		if [ "$WATCHDOG_TEST_MODE" = reentrant ] &&
			[ "$_CI_WATCHDOG_BUSY" -eq 1 ] && [ "$#" -eq 1 ] &&
			[ "$1" = "${_csw_watch_pid:-}" ] &&
			[ ! -e "$WATCHDOG_TEST_CASE/reentrant-triggered" ]; then
			: >"$WATCHDOG_TEST_CASE/reentrant-triggered"
			printf 'reentrant-trigger busy=1\n' >>"$WATCHDOG_TEST_CASE/events.log"
			kill -TERM "$$"
		fi
		# Start the interrupter only once the real stop wait is about to block.
		# Its two deliveries are separated so the second lands in the retry.
		# The child targets only the worker PID passed at fork, never a scan.
		if [ "$WATCHDOG_TEST_MODE" = wait-interrupted ] &&
			[ "$_CI_WATCHDOG_BUSY" -eq 1 ] && [ "$#" -eq 1 ] &&
			[ "$1" = "${_csw_watch_pid:-}" ] && [ -z "${_wtt_signal_pid:-}" ]; then
			(
				command sleep 1
				printf 'signal-send 1 TERM %s\n' "$_wtt_worker_pid" >>"$WATCHDOG_TEST_CASE/events.log"
				command kill -TERM "$_wtt_worker_pid"
				command sleep 1
				printf 'signal-send 2 TERM %s\n' "$_wtt_worker_pid" >>"$WATCHDOG_TEST_CASE/events.log"
				command kill -TERM "$_wtt_worker_pid"
			) &
			_wtt_signal_pid=$!
		fi
		printf 'wait %s\n' "$*" >>"$WATCHDOG_TEST_CASE/waits.log"
		command wait "$@"
		_wtt_wait_rc=$?
		printf 'waited %s %s\n' "$*" "$_wtt_wait_rc" >>"$WATCHDOG_TEST_CASE/waits.log"
		return "$_wtt_wait_rc"
	}

	# Keep watchdog sleeps bounded and record whether an export lock descriptor
	# leaked into the watchdog. The external sleep still self-expires if a
	# regression leaves its supervising shell behind.
	_ci_watchdog_sleep() {
		if [ -e /dev/fd/9 ]; then _wtt_fd=open; else _wtt_fd=closed; fi
		printf 'sleep-start %s fd9=%s\n' "$1" "$_wtt_fd" >>"$WATCHDOG_TEST_CASE/events.log"
		: >"$WATCHDOG_TEST_CASE/sleep-started"
		_wtt_seconds=$1
		[ "$_wtt_seconds" -le 3 ] || _wtt_seconds=3
		exec sleep "$_wtt_seconds"
	}

	CI_LOG_DIR="$WATCHDOG_TEST_CASE/logs"
	CI_OUT="$WATCHDOG_TEST_CASE/out"
	mkdir -p "$CI_LOG_DIR" "$CI_OUT" || exit 2

	case "$WATCHDOG_TEST_MODE" in
	cancel-after-armed)
		# Pause the owned gate immediately after it reads the armed marker.
		# The harness signals only this worker while its writer is delayed.
		read() {
			command read "$@"
			_wtt_read_rc=$?
			if [ "${2:-}" = _ci_wg_armed ] && [ "${_ci_wg_armed:-}" = armed ]; then
				: >"$WATCHDOG_TEST_CASE/armed-observed"
				command sleep 0.6
			fi
			return "$_wtt_read_rc"
		}
		trap '_ci_handle_signal 143' TERM
		ci_run_bounded 3 sh -c '
			set -- "$WATCHDOG_TEST_CASE/logs"/.ci-watchdog.*
			_state=""
			if [ -f "$1" ]; then IFS= read -r _state < "$1"; fi
			if [ "$_state" = run ]; then
				: > "$WATCHDOG_TEST_CASE/writer-supervised"
			else
				: > "$WATCHDOG_TEST_CASE/writer-unsupervised"
			fi
		'
		exit 0
		;;
	writer-waits-armed)
		_CI_WATCHDOG_STOP="$WATCHDOG_TEST_CASE/manual-state"
		printf 'run\nready\ngo\n' >"$_CI_WATCHDOG_STOP"
		# Record that the gate actually read the missing fourth line. The
		# old three-line gate returns instead, so neither path depends on a
		# fixed sleep being long enough for the child to be scheduled.
		read() {
			command read "$@"
			_wtt_read_rc=$?
			if [ "${2:-}" = _ci_wg_armed ] && [ -z "${_ci_wg_armed:-}" ]; then
				: >"$WATCHDOG_TEST_CASE/unarmed-observed"
			fi
			return "$_wtt_read_rc"
		}
		(
			_ci_wait_writer_go armed
			printf '%s\n' "$?" >"$WATCHDOG_TEST_CASE/gate-result"
		) &
		_wtt_gate_pid=$!
		_i=0
		while [ ! -e "$WATCHDOG_TEST_CASE/gate-result" ] &&
			[ ! -e "$WATCHDOG_TEST_CASE/unarmed-observed" ] && [ "$_i" -lt 100 ]; do
			command sleep 0.02
			_i=$((_i + 1))
		done
		if [ -e "$WATCHDOG_TEST_CASE/gate-result" ] || [ ! -e "$WATCHDOG_TEST_CASE/unarmed-observed" ]; then
			_wtt_gate_early=1
		else
			_wtt_gate_early=0
		fi
		printf 'armed\n' >>"$_CI_WATCHDOG_STOP"
		wait "$_wtt_gate_pid"
		if [ "$_wtt_gate_early" -ne 0 ] || [ "$(cat "$WATCHDOG_TEST_CASE/gate-result")" != 0 ]; then
			exit 1
		fi
		exit 0
		;;
	owner-dies-before-go)
		# The harness kills only this worker ($!), while the watchdog's kill
		# function mocks signals aimed at this worker. Its timer is bounded.
		printf '%s\n' "$$" >"$WATCHDOG_TEST_CASE/writer.pid"
		printf '%s\n' "$$" >"$WATCHDOG_TEST_CASE/supervisor.pid"
		_ci_close_lock_fds() {
			trap ': >"$WATCHDOG_TEST_CASE/watchdog-exited"' EXIT
		}
		_ci_watchdog_sleep() {
			: >"$WATCHDOG_TEST_CASE/timer-started"
			exec sleep 2
		}
		_ci_start_watchdog "$$" 2 1 || exit 2
		: >"$WATCHDOG_TEST_CASE/owner-ready"
		while :; do :; done
		;;
	timer-waits-go)
		_ci_watchdog_sleep() {
			: >"$WATCHDOG_TEST_CASE/timer-started"
			exec sleep 2
		}
		_ci_start_watchdog "$$" 2 1 || exit 2
		command sleep 0.3
		if [ -e "$WATCHDOG_TEST_CASE/timer-started" ]; then
			_wtt_go_rc=1
		else
			_wtt_go_rc=0
		fi
		_ci_stop_watchdog
		exit "$_wtt_go_rc"
		;;
	start-ready)
		# Delay child initialization in the owned watchdog, so this fails if
		# the parent returns before the child is ready for an immediate stop.
		_ci_close_lock_fds() {
			command sleep 0.3
			: >"$WATCHDOG_TEST_CASE/watchdog-initialized"
		}
		_ci_start_watchdog "$$" 2 1 || exit 2
		if [ -e "$WATCHDOG_TEST_CASE/watchdog-initialized" ]; then
			_wtt_start_rc=0
		else
			_wtt_start_rc=1
		fi
		_ci_stop_watchdog
		exit "$_wtt_start_rc"
		;;
	timeout-writer)
		# The external writer records TERM itself. It self-expires after a
		# short bound even if a broken wrapper receives the signal instead.
		ci_run_bounded 1 sh -c '
			trap ": > \"$WATCHDOG_TEST_CASE/writer-term\"; exit 0" TERM
			: > "$WATCHDOG_TEST_CASE/writer-started"
			_i=0
			while [ "$_i" -lt 30 ]; do
				command sleep 0.1
				_i=$((_i + 1))
			done
			: > "$WATCHDOG_TEST_CASE/writer-survived"
		'
		_wtt_timeout_rc=$?
		printf '%s\n' "$_wtt_timeout_rc" >"$WATCHDOG_TEST_CASE/worker.result"
		exit 0
		;;
	timeout-python | timeout-python-wrapper)
		mkdir -p "$WATCHDOG_TEST_CASE/bin"
		cat >"$WATCHDOG_TEST_CASE/bin/python3" <<'EOF'
#!/bin/sh
[ "${1:-}" = -I ] || exit 42
trap ': > "$WATCHDOG_TEST_CASE/writer-term"; exit 0' TERM
: > "$WATCHDOG_TEST_CASE/writer-started"
_i=0
while [ "$_i" -lt 30 ]; do
	command sleep 0.1
	_i=$((_i + 1))
done
: > "$WATCHDOG_TEST_CASE/writer-survived"
EOF
		chmod +x "$WATCHDOG_TEST_CASE/bin/python3"
		PATH="$WATCHDOG_TEST_CASE/bin:$PATH"
		export PATH
		if [ "$WATCHDOG_TEST_MODE" = timeout-python-wrapper ]; then
			ci_run_bounded 1 ci_python3 -c 'import os'
		else
			ci_run_bounded 1 python3 -I -c 'import os'
		fi
		exit 0
		;;
	timeout-godot)
		GODOT_BIN="$WATCHDOG_TEST_CASE/fake-timeout-godot"
		cat >"$GODOT_BIN" <<'EOF'
#!/bin/sh
trap ': > "$WATCHDOG_TEST_CASE/writer-term"; exit 0' TERM
: > "$WATCHDOG_TEST_CASE/writer-started"
_i=0
while [ "$_i" -lt 30 ]; do
	command sleep 0.1
	_i=$((_i + 1))
done
: > "$WATCHDOG_TEST_CASE/writer-survived"
EOF
		chmod +x "$GODOT_BIN"
		CI_RUN_NAME="timeout-godot"
		CI_LOG_SEQ=0
		CI_RUN_TIMEOUT=1
		ci_run_godot fake --headless
		exit 0
		;;
	function-command)
		_wtt_function() { return 37; }
		ci_run_bounded 2 _wtt_function
		_wtt_function_rc=$?
		printf '%s\n' "$_wtt_function_rc" >"$WATCHDOG_TEST_CASE/worker.result"
		exit 0
		;;
	ready-race-failure)
		# Force the owner to time out after this owned timer has started.
		# A self-expiring timer records TERM if its watchdog reaps it.
		_ci_watchdog_sleep() {
			trap ': > "$WATCHDOG_TEST_CASE/timer-term"; exit 0' TERM
			: >"$WATCHDOG_TEST_CASE/timer-started"
			_i=0
			while [ "$_i" -lt 30 ]; do
				command sleep 0.1
				_i=$((_i + 1))
			done
			: >"$WATCHDOG_TEST_CASE/timer-survived"
		}
		_ci_wait_watchdog_ready() {
			_i=0
			while ! _ci_watchdog_is_ready && [ "$_i" -lt 100 ]; do
				command sleep 0.01
				_i=$((_i + 1))
			done
			printf 'go\n' >>"$_CI_WATCHDOG_STOP"
			_i=0
			while [ ! -e "$WATCHDOG_TEST_CASE/timer-started" ] && [ "$_i" -lt 100 ]; do
				command sleep 0.01
				_i=$((_i + 1))
			done
			return 1
		}
		_ci_start_watchdog "$$" 2 1 || exit 2
		exit 0
		;;
	ready-write-failure | ready-write-failure-signal)
		# Delay and fail only the child's readiness write. A timer must not
		# have started before a failed readiness handshake. The marker shows
		# that the write was attempted. The 1.5 s delay leaves the signal
		# case's signaller room to be descheduled and stays well inside the
		# owner's readiness wait (500 polls, at least 5 s).
		printf() {
			if [ "${1:-}" = 'ready\n' ]; then
				: >"$WATCHDOG_TEST_CASE/ready-write-started"
				command sleep 1.5
				return 1
			fi
			command printf "$@"
		}
		_ci_watchdog_sleep() {
			: >"$WATCHDOG_TEST_CASE/timer-started"
			exec sleep 2
		}
		if [ "$WATCHDOG_TEST_MODE" = ready-write-failure-signal ]; then
			# Signal once the readiness write has started, so TERM lands
			# while the owner waits for readiness. A fixed delay could land
			# before the fork, testing nothing, or after the failed handshake
			# had ended the worker. Bounded at 5 s; if the write never starts,
			# the missing marker fails the case.
			_wtt_worker_pid=$$
			(
				_wtt_i=0
				while [ ! -e "$WATCHDOG_TEST_CASE/ready-write-started" ] && [ "$_wtt_i" -lt 100 ]; do
					command sleep 0.05
					_wtt_i=$((_wtt_i + 1))
				done
				command kill -TERM "$_wtt_worker_pid"
			) &
			trap '_ci_stop_watchdog; _ci_exit_on_signal 143' TERM
		fi
		ci_run_bounded 2 sh -c 'exec sleep 2'
		exit 0
		;;
	prepare-failure)
		# Delay and reject state allocation so an old implementation launches
		# its fake writer before the error; the corrected one does not.
		mktemp() { command sleep 0.2; return 1; }
		CI_LOG_DIR="$WATCHDOG_TEST_CASE/nonexistent"
		ci_run_bounded 2 sh -c 'printf started > "$WATCHDOG_TEST_CASE/writer-started"'
		exit 0
		;;
	start-interrupted)
		# The signal must land while the watchdog child initializes. A fixed
		# delay raced the owner's watchdog preparation on a slow runner: a
		# signal before the fork leaves no watchdog to wait for (hosted run
		# 47993771335). So signal once the child has started, bounded at 5 s;
		# if it never starts, the missing marker below fails the case. The
		# 1.5 s initialization leaves the signaller room to be descheduled and
		# stays well inside the owner's readiness wait (500 polls, at least 5 s).
		_ci_close_lock_fds() {
			: >"$WATCHDOG_TEST_CASE/watchdog-starting"
			command sleep 1.5
			: >"$WATCHDOG_TEST_CASE/watchdog-initialized"
		}
		_wtt_worker_pid=$$
		(
			_wtt_i=0
			while [ ! -e "$WATCHDOG_TEST_CASE/watchdog-starting" ] && [ "$_wtt_i" -lt 100 ]; do
				command sleep 0.05
				_wtt_i=$((_wtt_i + 1))
			done
			command kill -TERM "$_wtt_worker_pid"
		) &
		trap '_ci_stop_watchdog; _ci_exit_on_signal 143' TERM
		_ci_start_watchdog "$$" 2 1
		exit 0
		;;
	discovery)
		GODOT_BIN="$WATCHDOG_TEST_CASE/fake-godot"
		_watchdog_test_trap() {
			printf 'trap pid=%s stop=%s\n' "${_CI_WATCHDOG_PID:-}" \
				"${_CI_WATCHDOG_STOP:-}" >>"$WATCHDOG_TEST_CASE/events.log"
		}
		trap '_ci_stop_watchdog; _ci_cleanup_godot_version' EXIT
		trap '_watchdog_test_trap; _ci_stop_watchdog; _ci_cleanup_godot_version; exit 143' HUP INT TERM
		ci_find_godot
		_wtt_rc=$?
		printf '%s\n' "$_wtt_rc" >"$WATCHDOG_TEST_CASE/worker.rc"
		exit "$_wtt_rc"
		;;
	discovery-normal | discovery-missing-tmp)
		if [ "$WATCHDOG_TEST_MODE" = discovery-missing-tmp ]; then
			CI_LOG_DIR=""
			TMPDIR="$WATCHDOG_TEST_CASE/not-created"
			export TMPDIR
		fi
		GODOT_BIN="$WATCHDOG_TEST_CASE/fake-godot"
		ci_find_godot
		_wtt_rc=$?
		printf 'rc=%s version=%s\n' "$_wtt_rc" "$GODOT_VERSION_FULL" \
			>"$WATCHDOG_TEST_CASE/worker.result"
		exit "$_wtt_rc"
		;;
	reentrant)
		# Model ci.sh's canonical top-level traps. Ordinary ci_run_bounded owns
		# the watchdog in this shell; the nested signal arrives inside its stop.
		trap '_ci_stop_watchdog; _ci_cleanup_godot_version' EXIT
		trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 129' HUP
		trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 130' INT
		trap '_ci_stop_watchdog; _ci_cleanup_godot_version; _ci_exit_on_signal 143' TERM
		_CI_GODOT_VERSION_TMP="$WATCHDOG_TEST_CASE/version.tmp"
		printf '4.7.2.stable.official.ed1daf0bf\n' >"$_CI_GODOT_VERSION_TMP"
		ci_run_bounded 2 sh -c 'command sleep 1; exit 37'
		printf 'unexpected normal return\n' >"$WATCHDOG_TEST_CASE/worker.result"
		exit 0
		;;
	wait-interrupted)
		# Replace only the watchdog body with an owned, bounded direct child.
		# Ignoring TERM keeps it alive across cleanup so both signals demonstrably
		# arrive during actual blocked waits. Its sleep self-expires after 4s.
		_wtt_worker_pid=$$
		_CI_WATCHDOG_STOP="$(mktemp "$CI_LOG_DIR/.ci-watchdog.XXXXXX")" || exit 2
		printf 'run\n' >"$_CI_WATCHDOG_STOP" || exit 2
		(
			trap '' TERM
			: >"$WATCHDOG_TEST_CASE/fake-watchdog-ready"
			command sleep 4 &
			_wtt_child=$!
			command wait "$_wtt_child"
			exit 23
		) &
		_CI_WATCHDOG_PID=$!
		printf '%s\n' "$_CI_WATCHDOG_PID" >"$WATCHDOG_TEST_CASE/watchdog.pid"
		# The stop below sends TERM at once. A fake watchdog scheduled late on
		# a loaded host would die of it before ignoring it, leaving one
		# uninterrupted wait. So stop it only once it ignores TERM, bounded at
		# 5 s; if it never gets there, the wait checks below fail the case.
		_wtt_i=0
		while [ ! -e "$WATCHDOG_TEST_CASE/fake-watchdog-ready" ] && [ "$_wtt_i" -lt 100 ]; do
			command sleep 0.05
			_wtt_i=$((_wtt_i + 1))
		done
		_wtt_cleanup() {
			if [ -n "${_wtt_signal_pid:-}" ]; then
				command wait "$_wtt_signal_pid" 2>/dev/null
				_wtt_signal_pid=""
			fi
			_ci_stop_watchdog
			_ci_cleanup_godot_version
		}
		trap '_wtt_cleanup' EXIT
		trap '_ci_stop_watchdog; _ci_exit_on_signal 129' HUP
		trap '_ci_stop_watchdog; _ci_exit_on_signal 130' INT
		trap '_ci_stop_watchdog; _ci_exit_on_signal 143' TERM
		_ci_stop_watchdog
		printf 'unexpected normal return\n' >"$WATCHDOG_TEST_CASE/worker.result"
		exit 0
		;;
	lock-status)
		exec 9>>"$WATCHDOG_TEST_CASE/export.ci-lock" || exit 2
		_CI_LOCK_HELD=9
		CI_RUN_NAME="watchdog-safe"
		CI_RUN_TIMEOUT=2
		GODOT_BIN="$WATCHDOG_TEST_CASE/fake-godot"
		ci_run_godot fake --headless
		_wtt_engine_rc=$?
		if [ -e /dev/fd/9 ]; then _wtt_fd=open; else _wtt_fd=closed; fi
		printf 'rc=%s parent-fd9=%s held=%s\n' "$_wtt_engine_rc" "$_wtt_fd" \
			"$_CI_LOCK_HELD" >"$WATCHDOG_TEST_CASE/worker.result"
		ci_run_bounded 2 sh -c 'exit 37'
		_wtt_bounded_rc=$?
		printf 'bounded-rc=%s\n' "$_wtt_bounded_rc" >>"$WATCHDOG_TEST_CASE/worker.result"
		exec 9>&-
		exit "$_wtt_engine_rc"
		;;
	*) exit 2 ;;
	esac
}

if [ "${1:-}" = "--worker" ]; then
	_watchdog_test_worker
	exit 2
fi
if [ "${1:-}" != "" ]; then
	printf 'usage: %s\n' "$0" >&2
	exit 2
fi

# Never default to /tmp. The caller must provide a private TMPDIR.
if [ -z "${TMPDIR:-}" ]; then
	printf 'watchdog_safe_test: set a private TMPDIR (never defaults to /tmp)\n' >&2
	exit 2
fi
case "$TMPDIR" in
/*) : ;;
*) printf 'watchdog_safe_test: TMPDIR must be absolute\n' >&2; exit 2 ;;
esac

_TEST_DIR="$(mktemp -d "$TMPDIR/roadstorm-watchdog-safe.XXXXXX" 2>/dev/null)" || {
	printf 'watchdog_safe_test: cannot create private test directory\n' >&2
	exit 2
}
trap 'rm -rf "$_TEST_DIR"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM

XDG_CONFIG_HOME="$_TEST_DIR/xdg/config"
XDG_CACHE_HOME="$_TEST_DIR/xdg/cache"
XDG_STATE_HOME="$_TEST_DIR/xdg/state"
XDG_DATA_HOME="$_TEST_DIR/xdg/data"
export XDG_CONFIG_HOME XDG_CACHE_HOME XDG_STATE_HOME XDG_DATA_HOME
mkdir -p "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_STATE_HOME" "$XDG_DATA_HOME"

_TEST_SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
_TEST_COMMON="$(cd "$(dirname "$0")/../lib" && pwd)/common.sh"
[ -f "$_TEST_COMMON" ] || {
	printf 'watchdog_safe_test: missing common.sh: %s\n' "$_TEST_COMMON" >&2
	exit 2
}
WATCHDOG_TEST_COMMON="$_TEST_COMMON"
export WATCHDOG_TEST_COMMON

cat >"$_TEST_DIR/fake-godot" <<'EOF'
#!/bin/sh
printf '%s\n' "$$" >"$WATCHDOG_TEST_CASE/writer.pid"
printf '%s\n' "$PPID" >"$WATCHDOG_TEST_CASE/supervisor.pid"
: >"$WATCHDOG_TEST_CASE/ready"
case "$WATCHDOG_TEST_MODE" in
discovery)
	sleep 4
	printf '4.7.2.stable.official.ed1daf0bf\n'
	exit 0
	;;
discovery-normal | discovery-missing-tmp)
	printf '4.7.2.stable.official.ed1daf0bf\n'
	exit 0
	;;
lock-status)
	_i=0
	while [ ! -e "$WATCHDOG_TEST_CASE/sleep-started" ] && [ "$_i" -lt 4 ]; do
		sleep 1
		_i=$((_i + 1))
	done
	if [ -e /dev/fd/9 ]; then printf 'open\n'; else printf 'closed\n'; fi \
		>"$WATCHDOG_TEST_CASE/writer-fd9"
	exit 23
	;;
*) exit 2 ;;
esac
EOF
chmod +x "$_TEST_DIR/fake-godot"

_fail=0
_fail_detail() {
	printf 'watchdog_safe_test: %s\n' "$*" >&2
	_fail=1
}

# A fast command must not be able to stop the watchdog before the child has
# installed its deferring signal trap.
_start_ready="$_TEST_DIR/start-ready"
mkdir -p "$_start_ready/logs" "$_start_ready/out"
WATCHDOG_TEST_CASE="$_start_ready"
WATCHDOG_TEST_MODE=start-ready
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_start_ready/worker.log" 2>&1 &
_start_ready_worker=$!
wait "$_start_ready_worker"
_start_ready_rc=$?
if [ "$_start_ready_rc" -ne 0 ]; then
	_fail_detail "watchdog start returned before the child was ready (rc $_start_ready_rc)"
fi
set -- "$_start_ready/logs"/.ci-watchdog.*
if [ -e "$1" ]; then
	_fail_detail "watchdog startup left a state or readiness file behind"
fi

# A watchdog must not start a target-signalling timer before the parent
# releases the writer. If the owner disappears, both gates expire harmlessly.
_timer_go="$_TEST_DIR/timer-waits-go"
mkdir -p "$_timer_go/logs" "$_timer_go/out"
WATCHDOG_TEST_CASE="$_timer_go"
WATCHDOG_TEST_MODE=timer-waits-go
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_timer_go/worker.log" 2>&1 &
_timer_go_worker=$!
wait "$_timer_go_worker"
_timer_go_rc=$?
if [ "$_timer_go_rc" -ne 0 ]; then
	_fail_detail "watchdog timer started before writer release"
fi

# A writer may proceed only after the watchdog confirms its timer is armed.
_writer_armed="$_TEST_DIR/writer-waits-armed"
mkdir -p "$_writer_armed/logs" "$_writer_armed/out"
WATCHDOG_TEST_CASE="$_writer_armed"
WATCHDOG_TEST_MODE=writer-waits-armed
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_writer_armed/worker.log" 2>&1 &
_writer_armed_worker=$!
wait "$_writer_armed_worker"
_writer_armed_rc=$?
if [ "$_writer_armed_rc" -ne 0 ]; then
	_fail_detail "writer was released before the watchdog timer was armed"
fi

# Cancellation after the writer consumes armed must not stop its watchdog
# before the delayed writer executes. Signal only the owned worker.
_cancel_armed="$_TEST_DIR/cancel-after-armed"
mkdir -p "$_cancel_armed/logs" "$_cancel_armed/out"
WATCHDOG_TEST_CASE="$_cancel_armed"
WATCHDOG_TEST_MODE=cancel-after-armed
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_cancel_armed/worker.log" 2>&1 &
_cancel_armed_worker=$!
_i=0
while [ ! -e "$_cancel_armed/armed-observed" ] && [ "$_i" -lt 50 ]; do
	sleep 0.1
	_i=$((_i + 1))
done
if [ -e "$_cancel_armed/armed-observed" ]; then
	kill -TERM "$_cancel_armed_worker"
	wait "$_cancel_armed_worker"
	_cancel_armed_rc=$?
else
	wait "$_cancel_armed_worker"
	_cancel_armed_rc=$?
	_fail_detail "writer did not reach the armed cancellation window"
fi
# A baseline orphan is short-lived and must finish before inspecting its proof.
sleep 1
if [ "$_cancel_armed_rc" -ne 143 ] || [ -e "$_cancel_armed/writer-unsupervised" ] ||
	[ ! -e "$_cancel_armed/writer-supervised" ]; then
	_fail_detail "cancellation stopped the watchdog before the released writer finished"
fi

# The owner may die after watchdog readiness but before go. Only the worker
# captured as $! is killed; its watchdog mocks target signals and exits after
# its own bounded gate. The exit marker avoids process enumeration.
_owner_die="$_TEST_DIR/owner-dies-before-go"
mkdir -p "$_owner_die/logs" "$_owner_die/out"
WATCHDOG_TEST_CASE="$_owner_die"
WATCHDOG_TEST_MODE=owner-dies-before-go
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_owner_die/worker.log" 2>&1 &
_owner_die_worker=$!
_i=0
while [ ! -e "$_owner_die/owner-ready" ] && [ "$_i" -lt 50 ]; do
	sleep 0.1
	_i=$((_i + 1))
done
if [ -e "$_owner_die/owner-ready" ]; then
	kill -KILL "$_owner_die_worker"
	wait "$_owner_die_worker" 2>/dev/null || :
else
	wait "$_owner_die_worker" 2>/dev/null || :
	_fail_detail "owner-death worker did not reach watchdog readiness"
fi
# The watchdog leaves through its writer gate, bounded at 500 polls of
# `sleep 0.01`, which take far longer than 5 s on a loaded host. Wait up to
# 60 s for it so the bound below tests "never exits", not host speed.
_i=0
while [ ! -e "$_owner_die/watchdog-exited" ] && [ "$_i" -lt 600 ]; do
	sleep 0.1
	_i=$((_i + 1))
done
if [ ! -e "$_owner_die/watchdog-exited" ] || [ -e "$_owner_die/timer-started" ]; then
	_fail_detail "owner death before release started a timer or left the watchdog running"
fi

# A signal can also arrive while the parent is waiting for readiness. The
# child delays its initialization so the trap must handle that exact window.
_start_interrupted="$_TEST_DIR/start-interrupted"
mkdir -p "$_start_interrupted/logs" "$_start_interrupted/out"
WATCHDOG_TEST_CASE="$_start_interrupted"
WATCHDOG_TEST_MODE=start-interrupted
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_start_interrupted/worker.log" 2>&1 &
_start_interrupted_worker=$!
wait "$_start_interrupted_worker"
_start_interrupted_rc=$?
if [ "$_start_interrupted_rc" -ne 143 ] || [ ! -e "$_start_interrupted/watchdog-initialized" ]; then
	_fail_detail "signal during watchdog startup did not wait for safe initialization"
fi
set -- "$_start_interrupted/logs"/.ci-watchdog.*
if [ -e "$1" ]; then
	_fail_detail "interrupted watchdog startup left a state or readiness file behind"
fi

# If private state cannot be allocated, refuse before any writer starts.
_prepare_failure="$_TEST_DIR/prepare-failure"
mkdir -p "$_prepare_failure/logs" "$_prepare_failure/out"
WATCHDOG_TEST_CASE="$_prepare_failure"
WATCHDOG_TEST_MODE=prepare-failure
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_prepare_failure/worker.log" 2>&1 &
_prepare_failure_worker=$!
wait "$_prepare_failure_worker"
_prepare_failure_rc=$?
if [ "$_prepare_failure_rc" -ne 2 ] || [ -e "$_prepare_failure/writer-started" ]; then
	_fail_detail "watchdog state allocation failure did not prevent writer launch"
fi

# A failed readiness write must happen before a timer exists; if the
# caller was signalled in that window, preserve its conventional exit status.
for _ready_mode in ready-write-failure ready-write-failure-signal; do
	_ready_case="$_TEST_DIR/$_ready_mode"
	mkdir -p "$_ready_case/logs" "$_ready_case/out"
	WATCHDOG_TEST_CASE="$_ready_case"
	WATCHDOG_TEST_MODE="$_ready_mode"
	export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
	"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_ready_case/worker.log" 2>&1 &
	_ready_worker=$!
	wait "$_ready_worker"
	_ready_rc=$?
	_ready_expected=2
	[ "$_ready_mode" != ready-write-failure-signal ] || _ready_expected=143
	if [ "$_ready_rc" -ne "$_ready_expected" ] || [ -e "$_ready_case/timer-started" ]; then
		_fail_detail "$_ready_mode left a timer or lost the failure/signal status"
	fi
	if [ ! -e "$_ready_case/ready-write-started" ]; then
		_fail_detail "$_ready_mode never attempted the readiness write"
	fi
done

# Timeout must reach the external writer, while shell functions remain valid
# bounded commands. Fake writer sleeps are short and self-expire on failure.
for _command_mode in timeout-writer timeout-godot timeout-python function-command; do
	_command_case="$_TEST_DIR/$_command_mode"
	mkdir -p "$_command_case/logs" "$_command_case/out"
	WATCHDOG_TEST_CASE="$_command_case"
	WATCHDOG_TEST_MODE="$_command_mode"
	export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
	"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_command_case/worker.log" 2>&1 &
	_command_worker=$!
	wait "$_command_worker"
	_command_rc=$?
	if [ "$_command_rc" -ne 0 ]; then
		_fail_detail "$_command_mode worker failed (rc $_command_rc)"
	elif [ "$_command_mode" != function-command ] &&
		{ [ ! -e "$_command_case/writer-term" ] || [ -e "$_command_case/writer-survived" ]; }; then
		_fail_detail "timeout did not reach the external writer"
	elif [ "$_command_mode" = function-command ] &&
		{ [ ! -f "$_command_case/worker.result" ] || [ "$(cat "$_command_case/worker.result")" != 37 ]; }; then
		_fail_detail "bounded shell function did not preserve its exit status"
	fi
done
# The broken baseline's fake writer is bounded to three seconds.
sleep 3

# If readiness races its deadline after a timer was forked, stopping the
# watchdog must let it terminate that timer without launching the writer.
_ready_race="$_TEST_DIR/ready-race-failure"
mkdir -p "$_ready_race/logs" "$_ready_race/out"
WATCHDOG_TEST_CASE="$_ready_race"
WATCHDOG_TEST_MODE=ready-race-failure
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_ready_race/worker.log" 2>&1 &
_ready_race_worker=$!
wait "$_ready_race_worker"
_ready_race_rc=$?
if [ "$_ready_race_rc" -ne 2 ] || [ ! -e "$_ready_race/timer-term" ] ||
	[ -e "$_ready_race/timer-survived" ] || [ -e "$_ready_race/writer-started" ]; then
	_fail_detail "readiness timeout did not stop its timer before refusing the writer"
fi
# The baseline timer self-expires within three seconds if it was orphaned.
sleep 3

# Former command-substitution call site: interrupt engine discovery while its
# bounded writer is active. The fixed call site must keep watchdog ownership in
# this worker so its direct-child signal trap can stop and reap the watchdog.
_discovery="$_TEST_DIR/discovery"
mkdir -p "$_discovery/logs" "$_discovery/out"
cp "$_TEST_DIR/fake-godot" "$_discovery/fake-godot"
WATCHDOG_TEST_CASE="$_discovery"
WATCHDOG_TEST_MODE=discovery
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_discovery/worker.log" 2>&1 &
_discovery_worker=$!
_i=0
while [ ! -e "$_discovery/ready" ] && [ "$_i" -lt 5 ]; do
	sleep 1
	_i=$((_i + 1))
done
if [ ! -e "$_discovery/ready" ]; then
	wait "$_discovery_worker" 2>/dev/null
	_fail_detail "fake discovery writer did not become ready"
else
	# This is the only signal delivered by the harness, and the target is the
	# direct child captured immediately above.
	kill -TERM "$_discovery_worker"
	wait "$_discovery_worker"
	_discovery_rc=$?
	set -- "$_discovery/logs"/.ci-watchdog.*
	if [ -e "$1" ]; then _discovery_state=present; else _discovery_state=absent; fi
	set -- "$_discovery/out"/.ci-godot-version.*
	if [ -e "$1" ]; then _discovery_tmp=present; else _discovery_tmp=absent; fi
fi

# Let every fake writer/sleep self-expire even when the regression is present.
sleep 6

if [ "${_discovery_rc:-}" != "143" ]; then
	_fail_detail "discovery worker rc ${_discovery_rc:-unset}, expected 143"
fi
if [ "${_discovery_state:-}" != "absent" ]; then
	_fail_detail "watchdog state remained after interrupted discovery worker (${_discovery_state:-unset})"
fi
if [ "${_discovery_tmp:-}" != "absent" ]; then
	_fail_detail "version capture file remained after interrupted discovery (${_discovery_tmp:-unset})"
fi
if [ -f "$_discovery/events.log" ] &&
	grep -q '^trap pid= stop=' "$_discovery/events.log"; then
	_fail_detail "discovery signal trap did not own the active watchdog"
fi
if [ -f "$_discovery/signals.log" ] &&
	grep -q '^writer-signal ' "$_discovery/signals.log"; then
	_fail_detail "watchdog attempted to signal the fake discovery writer"
	sed 's/^/  signal: /' "$_discovery/signals.log" >&2
fi
if [ ! -f "$_discovery/waits.log" ] ||
	! grep -q '^waited [0-9][0-9]* 143$' "$_discovery/waits.log" ||
	[ "$(grep -c '^wait ' "$_discovery/waits.log")" -lt 4 ]; then
	_fail_detail "discovery cleanup did not wait for the watchdog and its pinned sleep child"
fi

# Reentrant TERM during outer watchdog cleanup. The old traps exited from
# inside the nested signal trap, leaving the stop half-finished. The worker
# signals only itself ($$), at a busy-point pinned by its own wait wrapper.
_reentrant="$_TEST_DIR/reentrant"
mkdir -p "$_reentrant/logs" "$_reentrant/out"
WATCHDOG_TEST_CASE="$_reentrant"
WATCHDOG_TEST_MODE=reentrant
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_reentrant/worker.log" 2>&1 &
_reentrant_worker=$!
wait "$_reentrant_worker"
_reentrant_rc=$?
if [ "$_reentrant_rc" -ne 143 ]; then
	_fail_detail "reentrant worker rc $_reentrant_rc, expected 143"
fi
if [ ! -e "$_reentrant/reentrant-triggered" ]; then
	_fail_detail "reentrant cleanup point was not reached"
fi
set -- "$_reentrant/logs"/.ci-watchdog.*
if [ -e "$1" ]; then
	_fail_detail "watchdog state remained after reentrant cleanup"
fi
if [ -e "$_reentrant/version.tmp" ]; then
	_fail_detail "outer EXIT cleanup did not remove the version capture after reentrant TERM"
fi
if [ -f "$_reentrant/worker.result" ]; then
	_fail_detail "reentrant worker unexpectedly returned normally"
fi
if [ ! -f "$_reentrant/waits.log" ] ||
	! grep -q '^waited [0-9][0-9]* 143$' "$_reentrant/waits.log" ||
	[ "$(grep -c '^wait ' "$_reentrant/waits.log")" -lt 3 ]; then
	_fail_detail "reentrant cleanup did not reap the watchdog and its pinned sleep child"
fi
# Fake children self-expire even on the failing baseline.
sleep 4

# TERM delivered during the actual blocked wait on a direct watchdog child,
# twice, including a repeated same-signal delivery. Only the owned signaler
# child targets the worker PID it was given at fork. The fake watchdog is also
# a direct, self-expiring child and never targets a fake writer.
_wait_interrupted="$_TEST_DIR/wait-interrupted"
mkdir -p "$_wait_interrupted/logs" "$_wait_interrupted/out"
WATCHDOG_TEST_CASE="$_wait_interrupted"
WATCHDOG_TEST_MODE=wait-interrupted
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_wait_interrupted/worker.log" 2>&1 &
_wait_interrupted_worker=$!
wait "$_wait_interrupted_worker"
_wait_interrupted_rc=$?
if [ "$_wait_interrupted_rc" -ne 143 ]; then
	_fail_detail "wait-interrupted worker rc $_wait_interrupted_rc, expected 143"
fi
if [ ! -f "$_wait_interrupted/events.log" ] ||
	[ "$(grep -c '^signal-send .* TERM ' "$_wait_interrupted/events.log")" -ne 2 ]; then
	_fail_detail "wait-interrupted worker did not receive two TERM deliveries"
	[ ! -f "$_wait_interrupted/events.log" ] || sed 's/^/  wait-interrupted: /' "$_wait_interrupted/events.log" >&2
	[ ! -f "$_wait_interrupted/waits.log" ] || sed 's/^/  wait-interrupted: /' "$_wait_interrupted/waits.log" >&2
fi
set -- "$_wait_interrupted/logs"/.ci-watchdog.*
if [ -e "$1" ]; then
	_fail_detail "watchdog state remained after interrupted wait cleanup"
fi
if [ -e "$_wait_interrupted/worker.result" ]; then
	_fail_detail "wait-interrupted worker unexpectedly returned normally"
fi
if [ ! -f "$_wait_interrupted/waits.log" ] ||
	[ "$(grep -c '^wait ' "$_wait_interrupted/waits.log")" -ne 3 ] ||
	[ "$(grep -c '^waited [0-9][0-9]* 143$' "$_wait_interrupted/waits.log")" -ne 2 ] ||
	! grep -q '^waited [0-9][0-9]* 23$' "$_wait_interrupted/waits.log"; then
	_fail_detail "interrupted waits were not retried to the watchdog's actual nonzero exit status"
	[ ! -f "$_wait_interrupted/waits.log" ] || sed 's/^/  wait-interrupted: /' "$_wait_interrupted/waits.log" >&2
fi
# The fixed path waits 4s for the self-expiring fake watchdog; a failing path
# also waits for the signaler in EXIT cleanup. No orphan needs a cleanup wait.

# Normal writer completion proves the opposing invariants together: the engine
# inherits and the parent retains the writer-owned export lock, while the
# watchdog closes it; exact bounded and engine statuses survive cleanup.
_lock="$_TEST_DIR/lock-status"
mkdir -p "$_lock/logs" "$_lock/out"
cp "$_TEST_DIR/fake-godot" "$_lock/fake-godot"
WATCHDOG_TEST_CASE="$_lock"
WATCHDOG_TEST_MODE=lock-status
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_lock/worker.log" 2>&1 &
_lock_worker=$!
wait "$_lock_worker"
_lock_rc=$?

if [ "$_lock_rc" -ne 23 ]; then
	_fail_detail "lock/status worker rc $_lock_rc, expected 23"
fi
if [ ! -f "$_lock/worker.result" ] ||
	! grep -q '^rc=23 parent-fd9=open held=9$' "$_lock/worker.result" ||
	! grep -q '^bounded-rc=37$' "$_lock/worker.result"; then
	_fail_detail "writer lock ownership or exact exit status was not preserved"
	[ ! -f "$_lock/worker.result" ] || sed 's/^/  result: /' "$_lock/worker.result" >&2
fi
if [ ! -f "$_lock/writer-fd9" ] || [ "$(cat "$_lock/writer-fd9")" != "open" ]; then
	_fail_detail "engine child did not inherit the writer-owned export lock fd"
fi
if [ ! -f "$_lock/events.log" ] || ! grep -q '^sleep-start .*fd9=closed$' "$_lock/events.log"; then
	_fail_detail "watchdog inherited the export lock fd"
fi
if [ -f "$_lock/signals.log" ] && grep -q '^writer-signal ' "$_lock/signals.log"; then
	_fail_detail "normal completion attempted to signal the fake writer"
	sed 's/^/  signal: /' "$_lock/signals.log" >&2
fi
if [ ! -f "$_lock/waits.log" ] ||
	! grep -q '^waited [0-9][0-9]* 143$' "$_lock/waits.log" ||
	! grep -q '^waited [0-9][0-9]* 0$' "$_lock/waits.log" ||
	[ "$(grep -c '^wait ' "$_lock/waits.log")" -lt 4 ]; then
	_fail_detail "normal cleanup did not reap the watchdog and its pinned sleep child"
fi

# Positive control for the refactored capture path: ordinary discovery still
# reads the first version line and removes its private capture file.
_discovery_normal="$_TEST_DIR/discovery-normal"
mkdir -p "$_discovery_normal/logs" "$_discovery_normal/out"
cp "$_TEST_DIR/fake-godot" "$_discovery_normal/fake-godot"
WATCHDOG_TEST_CASE="$_discovery_normal"
WATCHDOG_TEST_MODE=discovery-normal
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_discovery_normal/worker.log" 2>&1 &
_discovery_normal_worker=$!
wait "$_discovery_normal_worker"
_discovery_normal_rc=$?
if [ "$_discovery_normal_rc" -ne 0 ] || [ ! -f "$_discovery_normal/worker.result" ] ||
	! grep -q '^rc=0 version=4\.7\.2\.stable\.official\.ed1daf0bf$' "$_discovery_normal/worker.result"; then
	_fail_detail "ordinary engine discovery did not preserve the version capture result"
	[ ! -f "$_discovery_normal/worker.result" ] || sed 's/^/  discovery-normal: /' "$_discovery_normal/worker.result" >&2
fi
set -- "$_discovery_normal/out"/.ci-godot-version.*
if [ -e "$1" ]; then
	_fail_detail "ordinary engine discovery left its version capture file behind"
fi

# The export self-tests intentionally pass a not-yet-created TMPDIR. During
# discovery CI_OUT already exists, while CI_LOG_DIR has not been initialized.
_missing_tmp="$_TEST_DIR/discovery-missing-tmp"
mkdir -p "$_missing_tmp/logs" "$_missing_tmp/out"
cp "$_TEST_DIR/fake-godot" "$_missing_tmp/fake-godot"
WATCHDOG_TEST_CASE="$_missing_tmp"
WATCHDOG_TEST_MODE=discovery-missing-tmp
export WATCHDOG_TEST_CASE WATCHDOG_TEST_MODE
"$WATCHDOG_TEST_SHELL" "$_TEST_SELF" --worker >"$_missing_tmp/worker.log" 2>&1 &
_missing_tmp_worker=$!
wait "$_missing_tmp_worker"
_missing_tmp_rc=$?
if [ "$_missing_tmp_rc" -ne 0 ] || [ ! -f "$_missing_tmp/worker.result" ] ||
	! grep -q '^rc=0 version=4\.7\.2\.stable\.official\.ed1daf0bf$' "$_missing_tmp/worker.result"; then
	_fail_detail "engine discovery failed with a nonexistent TMPDIR and valid CI_OUT"
fi
if [ -e "$_missing_tmp/not-created" ]; then
	_fail_detail "engine discovery created the nonexistent TMPDIR"
fi

if [ "$_fail" -ne 0 ]; then
	[ ! -f "$_reentrant/worker.log" ] || sed 's/^/  reentrant: /' "$_reentrant/worker.log" >&2
	[ ! -f "$_wait_interrupted/worker.log" ] || sed 's/^/  wait-interrupted: /' "$_wait_interrupted/worker.log" >&2
	[ ! -f "$_discovery/worker.log" ] || sed 's/^/  discovery: /' "$_discovery/worker.log" >&2
	[ ! -f "$_lock/worker.log" ] || sed 's|^|  lock/status: |' "$_lock/worker.log" >&2
	[ ! -f "$_discovery_normal/worker.log" ] || sed 's/^/  discovery-normal: /' "$_discovery_normal/worker.log" >&2
	printf 'watchdog_safe_test: FAIL\n' >&2
	exit 1
fi

_wait_interrupted_statuses="$(sed -n 's/^waited [0-9][0-9]* //p' "$_wait_interrupted/waits.log" 2>/dev/null | tr '\n' ',')"
printf 'watchdog_safe_test: PASS (reentrant rc=%s; discovery rc=%s; normal discovery rc=%s; engine rc=%s; bounded rc=37; wait-interrupted rc=%s statuses=%s; pinned children reaped; locks preserved)\n' \
	"$_reentrant_rc" "${_discovery_rc:-unset}" "$_discovery_normal_rc" "$_lock_rc" \
	"$_wait_interrupted_rc" "$_wait_interrupted_statuses"
exit 0
