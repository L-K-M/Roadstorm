extends SceneTree
## ci-timeout: 300
## Quit-with-live-audio regression lab. A quit is judged after the main loop
## has ended, so each case runs quit_probe.gd in a child process of this engine
## on this project and reads the child's log and exit code. The probe holds
## weak references to the playbacks that were live before the quit and counts
## the ones still alive in its _finalize(), after the scene tree is freed and
## the AudioServer is no longer updated; those are the playbacks the engine
## may report as "ObjectDB instances were leaked at exit", depending on
## whether its audio thread mixes once more during shutdown.
##   close-race, menu-quit  must release every tracked playback before exit,
##                          print no leak warning and no quit handler timeout,
##                          exit 0 without engine or script errors, and finish
##                          within QUIT_BOUND_MSEC of the request; close-race
##                          must have had live race audio;
##   direct-quit            control: SceneTree.quit() with live race audio must
##                          leave tracked playbacks alive at exit, proving the
##                          probe detects them. Its leak warning is recorded;
##   stalled-driver         a close request while the audio thread cannot mix
##                          must still quit with exit 0 within QUIT_BOUND_MSEC,
##                          after the quit handler's timeout warning.
## Usage: --script res://tools/audio_quit_lab/audio_quit_lab.gd -- \
##   [--driver=Dummy|CoreAudio] [--cases=close-race,menu-quit,direct-quit,stalled-driver] \
##   [--out-dir=<absolute dir for child logs>]
## Prints AUDIO_QUIT_RESULT {...} and exits 1 when a check fails. macOS and
## Linux only (the child's output goes through /bin/sh).

const PROBE := "res://tools/audio_quit_lab/quit_probe.gd"
const ALL_CASES: Array[String] = ["close-race", "menu-quit", "direct-quit", "stalled-driver"]
const CHILD_TIMEOUT_MSEC := 90000
## Drain bound of AppQuit (500 ms) plus scheduling slack on a loaded host.
const QUIT_BOUND_MSEC := 2000
const LEAK_TEXT := "ObjectDB instances were leaked at exit"
const DRAIN_TIMEOUT_TEXT := "AppQuit: audio was not released"
const ERROR_PATTERN := "(?m)^(SCRIPT ERROR|Parse Error|ERROR:)"

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var driver := "Dummy"
	var cases: Array[String] = ALL_CASES.duplicate()
	var out_dir := OS.get_user_data_dir().path_join("audio_quit_lab")
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--driver="):
			driver = argument.trim_prefix("--driver=")
		elif argument.begins_with("--cases="):
			cases.assign(argument.trim_prefix("--cases=").split(",", false))
		elif argument.begins_with("--out-dir="):
			out_dir = argument.trim_prefix("--out-dir=")
		else:
			_check(false, "unknown argument " + argument)
	for name in cases:
		_check(ALL_CASES.has(name), "known case " + name)
	DirAccess.make_dir_recursive_absolute(out_dir)
	var reports: Array[Dictionary] = []
	if _failures.is_empty():
		for name in cases:
			reports.append(_run_case(name, driver, out_dir))
	print("AUDIO_QUIT_RESULT ", JSON.stringify({"driver": driver, "cases": reports, "checks": _checks,
		"failed": _failures.size(), "failures": _failures, "pass": _failures.is_empty() and _checks > 0}))
	quit(0 if _failures.is_empty() and _checks > 0 else 1)


func _run_case(name: String, driver: String, out_dir: String) -> Dictionary:
	var log_path := out_dir.path_join("%s-%s.log" % [name, driver])
	var args := PackedStringArray(["-c", "exec \"$@\" >\"$0\" 2>&1", log_path, OS.get_executable_path(),
		"--headless", "--fixed-fps", "60", "--audio-driver", driver,
		"--path", ProjectSettings.globalize_path("res://"), "--script", PROBE, "--", "--case=" + name])
	var started := Time.get_ticks_msec()
	var pid := OS.create_process("/bin/sh", args)
	_check(pid > 0, "%s: child process started" % name)
	if pid <= 0:
		return {"case": name, "started": false}
	while OS.is_process_running(pid) and Time.get_ticks_msec() - started < CHILD_TIMEOUT_MSEC:
		OS.delay_msec(20)
	var timed_out := OS.is_process_running(pid)
	if timed_out:
		OS.kill(pid)
	var exit_code := OS.get_process_exit_code(pid)
	var text := FileAccess.get_file_as_string(log_path)
	var marker := _json_after(text, "AUDIO_QUIT_PROBE ")
	var start := _json_after(text, "AUDIO_QUIT_PROBE_START ")
	var finalize := _json_after(text, "AUDIO_QUIT_FINALIZE ")
	var leaked := text.contains(LEAK_TEXT)
	var errors := RegEx.create_from_string(ERROR_PATTERN).search(text) != null
	var report := {"case": name, "exit_code": exit_code, "timed_out": timed_out, "leak_warning": leaked,
		"errors": errors, "driver_used": start.get("driver", ""), "live_playbacks": marker.get("live_playbacks", -1),
		"tracked": finalize.get("tracked", -1), "alive_at_exit": finalize.get("alive_at_exit", -1),
		"quit_handler": marker.get("quit_handler", false), "ms_after_request": finalize.get("ms_after_request", -1),
		"drain_timeout": text.contains(DRAIN_TIMEOUT_TEXT), "log": log_path}
	_check(not timed_out, "%s: child finished within %d ms" % [name, CHILD_TIMEOUT_MSEC])
	_check(exit_code == 0, "%s: child exit code %d" % [name, exit_code])
	_check(not errors, "%s: no engine or script errors in %s" % [name, log_path])
	_check(str(start.get("driver", "")) == driver, "%s: child ran the %s driver" % [name, driver])
	_check(not marker.is_empty(), "%s: the probe reached its quit request" % name)
	_check(not finalize.is_empty() and int(finalize.get("tracked", 0)) > 0, "%s: live playbacks were tracked" % name)
	var alive := int(finalize.get("alive_at_exit", -1))
	var after := int(finalize.get("ms_after_request", -1))
	if name == "direct-quit":
		_check(int(marker.get("live_playbacks", 0)) > 0, "%s: race audio was live" % name)
		_check(alive > 0, "%s: control leaves tracked playbacks alive at exit (%d)" % [name, alive])
		return report
	if name == "stalled-driver":
		_check(report["drain_timeout"], "%s: the quit handler gave up waiting and said so" % name)
		_check(after >= 0 and after <= QUIT_BOUND_MSEC, "%s: quit %d ms after the request (bound %d)" % [name, after, QUIT_BOUND_MSEC])
		return report
	if name == "close-race":
		_check(int(marker.get("live_playbacks", 0)) > 0, "%s: race audio was live" % name)
	_check(alive == 0, "%s: every tracked playback released before exit (%d alive)" % [name, alive])
	_check(not leaked, "%s: no ObjectDB leak at exit" % name)
	_check(not report["drain_timeout"], "%s: audio released before the drain timeout" % name)
	_check(after >= 0 and after <= QUIT_BOUND_MSEC, "%s: quit %d ms after the request (bound %d)" % [name, after, QUIT_BOUND_MSEC])
	return report


static func _json_after(text: String, prefix: String) -> Dictionary:
	for line in text.split("\n"):
		if line.begins_with(prefix):
			var parsed: Variant = JSON.parse_string(line.trim_prefix(prefix))
			return parsed if parsed is Dictionary else {}
	return {}


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("AUDIO_QUIT_FAIL ", label)
