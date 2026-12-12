extends Node
## Global game state: input bindings, settings, records, the current race
## session and screen changes with a short fade.

const SETTINGS_PATH := "user://settings.cfg"
const RECORDS_PATH := "user://records.cfg"
const BASE_SIZE := Vector2i(1280, 720)
const RETRO_SIZE := Vector2i(640, 360)

const SCREENS := {
	"title": "res://src/ui/title_screen.gd",
	"menu": "res://src/ui/main_menu.gd",
	"race": "res://src/race/race_world.gd",
	"coast": "res://src/race/coast_run.gd",
}

var settings := {
	"master_volume": 0.9,
	"music_volume": 0.7,
	"sfx_volume": 0.9,
	"fullscreen": false,
	"msaa": true,
	"retro_pixels": false,
	"manual": false,
	"units": "kmh",
	"camera": 0,
	"car": "tempest",
	"driver": DriverLibrary.ids()[0],
	"track": "palm_bay",
	"karting": false,
	"difficulty": 1,
}

## Parameters of the race being set up or played.
var session := {
	"mode": "circuit",
	"track": "palm_bay",
	"car": "tempest",
	"driver": DriverLibrary.ids()[0],
	"manual": false,
	"laps": 3,
	"difficulty": 1,
	"opponents": 7,
}

var _records := ConfigFile.new()
var _fade: ColorRect
var _fade_layer: CanvasLayer
var _current: Node
var _busy := false


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	InputSetup.register()
	_load_settings()
	_records.load(RECORDS_PATH)
	_fade_layer = CanvasLayer.new()
	_fade_layer.layer = 100
	add_child(_fade_layer)
	_fade = ColorRect.new()
	_fade.color = Color(0.02, 0.02, 0.05, 0.0)
	_fade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_fade.set_anchors_preset(Control.PRESET_FULL_RECT)
	_fade_layer.add_child(_fade)
	apply_settings()
	# Engines, music and impacts can stack; keep the mix out of clipping.
	var limiter := AudioEffectHardLimiter.new()
	limiter.ceiling_db = -0.5
	AudioServer.add_bus_effect(0, limiter)


func _load_settings() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return
	for k in settings.keys():
		if cfg.has_section_key("settings", k):
			var v: Variant = cfg.get_value("settings", k)
			if typeof(v) == typeof(settings[k]) or (typeof(settings[k]) == TYPE_FLOAT and typeof(v) == TYPE_INT):
				settings[k] = v


func save_settings() -> void:
	var cfg := ConfigFile.new()
	for k in settings.keys():
		cfg.set_value("settings", k, settings[k])
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_warning("Game: could not save settings (%s)" % error_string(err))


func apply_settings() -> void:
	_set_bus_volume("Master", settings.master_volume)
	_set_bus_volume("Music", settings.music_volume)
	_set_bus_volume("SFX", settings.sfx_volume)
	var mode := DisplayServer.WINDOW_MODE_FULLSCREEN if settings.fullscreen else DisplayServer.WINDOW_MODE_WINDOWED
	if DisplayServer.get_name() != "headless" and DisplayServer.window_get_mode() != mode:
		DisplayServer.window_set_mode(mode)
	get_viewport().msaa_3d = Viewport.MSAA_4X if settings.msaa else Viewport.MSAA_DISABLED
	_apply_pixels(settings.retro_pixels)


## True while arcade pixels mode is on.
func pixels_on() -> bool:
	return get_tree().root.content_scale_mode == Window.CONTENT_SCALE_MODE_VIEWPORT


## Arcade pixels: the whole picture renders at 640x360 and is scaled up
## with hard pixel edges, like an early-90s arcade monitor.
func _apply_pixels(on: bool) -> void:
	var root := get_tree().root
	if on:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_VIEWPORT
		root.content_scale_size = RETRO_SIZE
		root.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_NEAREST
	else:
		root.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
		root.content_scale_size = BASE_SIZE
		root.canvas_item_default_texture_filter = Viewport.DEFAULT_CANVAS_ITEM_TEXTURE_FILTER_LINEAR


func _set_bus_volume(bus_name: String, v: float) -> void:
	var idx := AudioServer.get_bus_index(bus_name)
	if idx < 0:
		idx = AudioServer.bus_count
		AudioServer.add_bus(idx)
		AudioServer.set_bus_name(idx, bus_name)
		AudioServer.set_bus_send(idx, "Master")
	AudioServer.set_bus_volume_db(idx, linear_to_db(maxf(v, 0.0001)))
	AudioServer.set_bus_mute(idx, v <= 0.001)


# --- Records -------------------------------------------------------------------

func record_key(track: String, car: String, karting: bool, laps := 0) -> String:
	# Preserve every existing pure lap and race key.
	var key := "race|%s|%s|%d" % [track, car, laps] if laps > 0 else "lap2|%s|%s" % [track, car]
	return "kart|" + key if karting else key


func best_time(key: String) -> float:
	return float(_records.get_value("best", key, 0.0))


## Stores `t` if it beats the record. Returns true for a new record.
func submit_time(key: String, t: float) -> bool:
	var old := best_time(key)
	if old > 0.0 and t >= old:
		return false
	_records.set_value("best", key, t)
	var err := _records.save(RECORDS_PATH)
	if err != OK:
		push_warning("Game: could not save records (%s)" % error_string(err))
	return true


# --- Screens -------------------------------------------------------------------

func goto(screen: String) -> void:
	if _busy:
		return
	_busy = true
	get_tree().paused = false
	var tw := create_tween()
	tw.tween_property(_fade, "color:a", 1.0, 0.22)
	await tw.finished
	_swap(screen)
	# A pause opened on the old screen during the fade must not freeze the new one.
	get_tree().paused = false
	# Let the new screen build (track meshes) before fading in.
	await get_tree().process_frame
	await get_tree().process_frame
	var tw2 := create_tween()
	tw2.tween_property(_fade, "color:a", 0.0, 0.3)
	await tw2.finished
	_busy = false


func show_first(screen: String) -> void:
	_swap(screen)


## Makes `node` the current screen, for developer entry points that build and
## configure a screen themselves (--race, --coast). Leaving it through goto()
## frees it like any other screen.
func show_node(node: Node) -> void:
	_replace_current(node)


## Arcade pixels for this run only (--pixels); the saved setting is untouched.
func preview_pixels() -> void:
	_apply_pixels(true)


func _swap(screen: String) -> void:
	var script: GDScript = load(SCREENS[screen])
	var node: Node = script.new()
	node.name = screen.capitalize().replace(" ", "")
	_replace_current(node)


func _replace_current(node: Node) -> void:
	if _current != null and is_instance_valid(_current):
		_current.queue_free()
	_current = node
	get_tree().root.add_child.call_deferred(node)


func start_race() -> void:
	goto("coast" if session.get("mode", "circuit") == "coast" else "race")
