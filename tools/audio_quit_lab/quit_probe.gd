extends SceneTree
## Child process of audio_quit_lab.gd. Boots the real game (boot -> menu),
## changes to the default eight-car race scene, waits until its audio
## playbacks are live, then quits through one product path:
##   close-race   a window close request during the race (what the window's
##                close button and Cmd+Q deliver: the notification, then the
##                root window's close_requested signal);
##   menu-quit    return to the menu, then press its Quit button on the first
##                frame the menu is up (the race stopped its players about one
##                frame earlier);
##   direct-quit  control: SceneTree.quit() during the race, bypassing every
##                product quit path;
##   stalled-driver  close-race while this process holds the AudioServer lock,
##                so the audio thread cannot mix: the quit must still finish,
##                after the quit handler's bounded wait.
## Before quitting it takes a weak reference to every live playback. Its
## _finalize() runs after the scene tree is freed, when the main loop no longer
## updates the AudioServer, so a playback still alive there is one the quit
## path did not release: whether the engine then reports it as leaked depends
## only on whether its audio thread happens to mix again during shutdown. The
## parent judges this process's log and exit code; see README.md.

const BOOT_SCENE := "res://scenes/boot.tscn"
const MENU_SCENE := "res://scenes/main_menu.tscn"
const RACE_SCENE := "res://scenes/race.tscn"
const CASES: Array[String] = ["close-race", "menu-quit", "direct-quit", "stalled-driver"]
const PLAYER_CLASSES: Array[String] = ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]
## Wall-clock time the race audio must have been live before the quit, so the
## audio thread has mixed it. --fixed-fps 60 decouples frames from wall time.
const LIVE_WAIT_MSEC := 300
const STAGE_LIMIT_MSEC := 60000

var _case := ""
var _stage := "boot"
var _stage_started := 0
var _live_since := -1
var _requested_msec := -1
var _tracked: Array[WeakRef] = []
var _audio_locked := false


func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--case="):
			_case = argument.trim_prefix("--case=")
	if not CASES.has(_case):
		printerr("AUDIO_QUIT_PROBE_ERROR unknown case '%s'" % _case)
		quit(2)
		return
	print("AUDIO_QUIT_PROBE_START ", JSON.stringify({"case": _case, "driver": AudioServer.get_driver_name()}))
	_enter("boot")
	change_scene_to_file(BOOT_SCENE)
	process_frame.connect(_on_frame)


func _finalize() -> void:
	if _audio_locked:
		# The engine joins the audio thread at shutdown; release it first.
		AudioServer.unlock()
	if _requested_msec < 0:
		return
	var alive := 0
	for playback in _tracked:
		if playback.get_ref() != null:
			alive += 1
	print("AUDIO_QUIT_FINALIZE ", JSON.stringify({"case": _case, "tracked": _tracked.size(),
		"alive_at_exit": alive, "ms_after_request": Time.get_ticks_msec() - _requested_msec}))


func _on_frame() -> void:
	if _requested_msec >= 0:
		return
	if Time.get_ticks_msec() - _stage_started > STAGE_LIMIT_MSEC:
		_abort("stage '%s' did not complete within %d ms" % [_stage, STAGE_LIMIT_MSEC])
		return
	var scene := current_scene
	if scene == null or not scene.is_node_ready():
		return
	if _stage == "boot" and scene.scene_file_path == MENU_SCENE:
		_enter("race")
		change_scene_to_file(RACE_SCENE)
	elif _stage == "race" and scene is RaceWorld:
		_on_race_frame(scene as RaceWorld)
	elif _stage == "menu" and scene.scene_file_path == MENU_SCENE:
		_mark("menu")
		var quit_button := scene.get_node_or_null("Center/Panel/QuitButton") as Button
		if quit_button == null:
			_abort("the menu has no Quit button")
			return
		quit_button.pressed.emit()


func _on_race_frame(race: RaceWorld) -> void:
	if not race._initialized:
		_abort("the race did not initialize: " + race.setup_error)
		return
	if _live_players().is_empty():
		_live_since = -1
		return
	if _live_since < 0:
		_live_since = Time.get_ticks_msec()
	OS.delay_msec(1)
	if Time.get_ticks_msec() - _live_since < LIVE_WAIT_MSEC:
		return
	if _case == "menu-quit":
		_track()
		_enter("menu")
		if not race.return_to_menu():
			_abort("the race refused to return to the menu: " + race.last_step_error)
		return
	_mark("race")
	if _case == "direct-quit":
		quit()
		return
	if _case == "stalled-driver":
		AudioServer.lock()
		_audio_locked = true
	root.propagate_notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	root.close_requested.emit()


func _mark(where: String) -> void:
	var live := _live_players().size()
	_track()
	_requested_msec = Time.get_ticks_msec()
	print("AUDIO_QUIT_PROBE ", JSON.stringify({"case": _case, "where": where, "live_playbacks": live,
		"tracked": _tracked.size(), "auto_accept_quit": auto_accept_quit, "quit_handler": root.has_node("AppQuit")}))


## Weak references only: tracking must not keep a playback alive.
func _track() -> void:
	for player in _live_players():
		_tracked.append(weakref(player.get_stream_playback()))


func _live_players() -> Array:
	var live := []
	for type in PLAYER_CLASSES:
		var players: Array = root.find_children("*", type, true, false)
		for player in players:
			if player.has_stream_playback():
				live.append(player)
	return live


func _enter(stage: String) -> void:
	_stage = stage
	_stage_started = Time.get_ticks_msec()


func _abort(reason: String) -> void:
	printerr("AUDIO_QUIT_PROBE_ERROR ", reason)
	_requested_msec = -1
	process_frame.disconnect(_on_frame)
	quit(3)
