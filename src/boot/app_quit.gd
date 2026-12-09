class_name AppQuit
extends Node
## Quits the application only after the audio that was live at the request has
## been released, so the engine does not report it as leaked at exit.
##
## Godot 4.7.2 releases a stopped playback in two steps: the audio thread's
## next mix removes it from the AudioServer's playback list, and the main
## thread's next AudioServer update frees it. AudioServer.finish() at exit does
## neither, so quitting while race or menu audio plays, or within one mix of
## stopping it, leaves those playbacks and their streams alive and the engine
## prints "ObjectDB instances were leaked at exit"
## (docs/evidence/race-audio-cleanup-20261207.md).
##
## A request frees every other child of the root, so the current scene stops
## its players exactly as on a scene change. Once those nodes are gone, a
## silent sentinel playback is started and stopped. The audio thread removes
## stopped playbacks in one pass over its list, so when the sentinel and every
## playback the freed players held are released, everything stopped before
## them is released too, and the tree quits. Frames keep running while it
## waits. DRAIN_TIMEOUT_MSEC bounds that drain poll, not the whole quit: the
## deadline starts with the drain, but the player scan and the queued teardown
## of the freed scene run before _process() can first check it, so a slow
## teardown can run past the bound. A driver that never mixes delays the quit
## by about the bound, prints a warning and leaves the engine's exit warning,
## nothing worse.
##
## The boot scene installs one instance and turns off
## SceneTree.auto_accept_quit, so a window close request (Cmd+Q on macOS
## arrives as one) checks for an unsaved result before starting the drain.

const NODE_NAME := &"AppQuit"
const QUIT_DIALOG_FONT := preload("res://assets/fonts/roadstorm_ui.ttf")
const QUIT_DIALOG_FONT_SIZE := 24
const DRAIN_TIMEOUT_MSEC := 500
const PLAYER_CLASSES: Array[String] = ["AudioStreamPlayer", "AudioStreamPlayer2D", "AudioStreamPlayer3D"]
const SENTINEL_BUFFER_SECONDS := 0.05
const SENTINEL_VOLUME_DB := -80.0

static var _instance: AppQuit = null

var _requested := false
var _started := false
var _exit_code := 0
var _deadline_msec := 0
## Instance IDs of the root children freed for the quit.
var _freed_ids: Array[int] = []
## Weak references to the playbacks that must be released before quitting.
var _playbacks: Array[WeakRef] = []
var _sentinel: AudioStreamPlayer = null
var _close_confirmation: ConfirmationDialog
var _close_result_digest := ""


## Adds the quit handler to the root and routes window close requests through
## it. Safe to call while the root is still adding its first scene.
static func install(tree: SceneTree) -> void:
	_attach(tree)


## Quits with `exit_code` once the live audio has been released, or at the
## first drain poll past DRAIN_TIMEOUT_MSEC. A second request keeps the first
## exit code.
static func request(tree: SceneTree, exit_code := 0) -> void:
	_attach(tree)._begin(exit_code)


static func _attach(tree: SceneTree) -> AppQuit:
	if is_instance_valid(_instance):
		return _instance
	_instance = AppQuit.new()
	_instance.name = NODE_NAME
	tree.root.add_child.call_deferred(_instance)
	return _instance


func _enter_tree() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	get_tree().auto_accept_quit = false
	if _requested:
		_start()


func _ready() -> void:
	# Godot enables _process() on ready; it only runs once a quit has started.
	set_process(_started)


func _exit_tree() -> void:
	# Never leave a window that cannot be closed.
	get_tree().auto_accept_quit = true


func _notification(what: int) -> void:
	if what == NOTIFICATION_WM_CLOSE_REQUEST:
		_request_window_close()


func _request_window_close() -> void:
	if _requested:
		return
	var digest := PendingResultStore.pending_digest()
	if digest.is_empty():
		_begin(0)
		return
	if _close_confirmation == null:
		_close_confirmation = ConfirmationDialog.new()
		_close_confirmation.name = "PendingResultQuit"
		_close_confirmation.title = "Unsaved Race Result"
		_close_confirmation.dialog_text = "Quitting will lose your unsaved race result.\nKeep the game open to retry the save or export a copy."
		_close_confirmation.ok_button_text = "Quit Anyway"
		_close_confirmation.cancel_button_text = "Keep Open"
		var dialog_theme := Theme.new()
		dialog_theme.default_font = QUIT_DIALOG_FONT
		dialog_theme.default_font_size = QUIT_DIALOG_FONT_SIZE
		dialog_theme.set_font_size(&"title_font_size", &"Window", QUIT_DIALOG_FONT_SIZE)
		_close_confirmation.theme = dialog_theme
		_close_confirmation.confirmed.connect(_confirm_window_close)
		_close_confirmation.canceled.connect(func() -> void: _close_result_digest = "")
		add_child(_close_confirmation)
	if _close_confirmation.visible:
		return
	_close_result_digest = digest
	_close_confirmation.popup_centered()
	_close_confirmation.get_cancel_button().grab_focus()


func _confirm_window_close() -> void:
	if not _close_result_digest.is_empty() and _close_result_digest == PendingResultStore.pending_digest():
		_begin(0)
	_close_result_digest = ""


func _begin(exit_code: int) -> void:
	if _requested:
		return
	_requested = true
	_exit_code = exit_code
	if is_inside_tree():
		_start()


func _start() -> void:
	if _started:
		return
	_started = true
	_deadline_msec = Time.get_ticks_msec() + DRAIN_TIMEOUT_MSEC
	var root := get_tree().root
	for type in PLAYER_CLASSES:
		var players: Array = root.find_children("*", type, true, false)
		for player in players:
			if player.has_stream_playback():
				_playbacks.append(weakref(player.get_stream_playback()))
	for child in root.get_children():
		if child != self:
			_freed_ids.append(child.get_instance_id())
			child.queue_free()
	set_process(true)


func _process(_delta: float) -> void:
	if not _started:
		return
	if Time.get_ticks_msec() >= _deadline_msec:
		push_warning("AppQuit: audio was not released within %d ms; quitting anyway" % DRAIN_TIMEOUT_MSEC)
		_quit()
		return
	if _sentinel == null:
		for id in _freed_ids:
			if is_instance_id_valid(id):
				_yield_to_audio()
				return
		_start_sentinel()
	for playback in _playbacks:
		if playback.get_ref() != null:
			_yield_to_audio()
			return
	_quit()


## Started and stopped only after the freed players have stopped theirs, so
## its release proves a mix and a cleanup ran after every earlier stop.
func _start_sentinel() -> void:
	var stream := AudioStreamGenerator.new()
	stream.buffer_length = SENTINEL_BUFFER_SECONDS
	_sentinel = AudioStreamPlayer.new()
	_sentinel.name = "Sentinel"
	_sentinel.stream = stream
	_sentinel.volume_db = SENTINEL_VOLUME_DB
	add_child(_sentinel)
	_sentinel.play()
	if _sentinel.has_stream_playback():
		_playbacks.append(weakref(_sentinel.get_stream_playback()))
	_sentinel.stop()


## Frames run back to back under --fixed-fps; a short sleep leaves the audio
## thread the processor while the main thread only polls.
static func _yield_to_audio() -> void:
	OS.delay_msec(1)


func _quit() -> void:
	set_process(false)
	get_tree().quit(_exit_code)
