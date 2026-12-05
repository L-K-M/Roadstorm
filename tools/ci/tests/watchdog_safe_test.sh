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
	sleep() {
		if [ -e /dev/fd/9 ]; then _wtt_fd=open; else _wtt_fd=closed; fi
		printf 'sleep-start %s fd9=%s\n' "$1" "$_wtt_fd" >>"$WATCHDOG_TEST_CASE/events.log"
		: >"$WATCHDOG_TEST_CASE/sleep-started"
		_wtt_seconds=$1
		[ "$_wtt_seconds" -le 3 ] || _wtt_seconds=3
		command sleep "$_wtt_seconds"
		_wtt_sleep_rc=$?
		printf 'sleep-end %s rc=%s\n' "$1" "$_wtt_sleep_rc" >>"$WATCHDOG_TEST_CASE/events.log"
		return "$_wtt_sleep_rc"
	}

	CI_LOG_DIR="$WATCHDOG_TEST_CASE/logs"
	CI_OUT="$WATCHDOG_TEST_CASE/out"
	mkdir -p "$CI_LOG_DIR" "$CI_OUT" || exit 2

	case "$WATCHDOG_TEST_MODE" in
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
			command sleep 4 &
			_wtt_child=$!
			command wait "$_wtt_child"
			exit 23
		) &
		_CI_WATCHDOG_PID=$!
		printf '%s\n' "$_CI_WATCHDOG_PID" >"$WATCHDOG_TEST_CASE/watchdog.pid"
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
