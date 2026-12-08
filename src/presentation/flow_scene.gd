class_name FlowScene
extends Control
## Shared presentation shell for the Join / Driving Lab Practice flow.
##
## GameFlow is the only transition authority. This class owns navigation and
## rendering, never rewards or race simulation. The static instance deliberately
## survives scene replacement so attempt IDs and the accepted result stay atomic.

const MENU_PATH := "res://scenes/main_menu.tscn"
const JOIN_PATH := "res://scenes/join.tscn"
const SELECT_PATH := "res://scenes/select.tscn"
const GAME_PATH := "res://scenes/game.tscn"
const RESULTS_PATH := "res://scenes/results.tscn"
const FONT_PATH := "res://assets/fonts/roadstorm_ui.ttf"
## Catalog identities, not local aliases. The order follows the three starter
## entries in content/cars/catalog.json (Sparrow, Comet, Slidewinder), and each
## name is that entry's display_name; tools/ui_flow_lab checks the pairing.
const CARS := ["car.sparrow", "car.balanced_starter", "car.slidewinder"]
const CAR_NAMES := ["Sparrow", "Comet", "Slidewinder"]

## Lazy allocation avoids constructing script instances during the CI scan.
static var flow: GameFlow = null
static var tutorial_enabled := false
## Measured presentation telemetry is kept outside the immutable pure result.
static var practice_result: Dictionary = {}
## MainMenu is the only profile I/O owner. This is a detached, validated
## snapshot (or disclosed defaults), never a path or mutable store reference.
static var profile_snapshot: Dictionary = {}
static var has_valid_profile := false
## Main-menu slot selection survives race/menu scene replacement, but not restart.
## Slots 1-4 use saved local stores; slot 0 is the memory-only Guest.
static var selected_profile_slot := 1
## Transient presentation selection only. ProfileStore owns no course field.
static var selected_course_id := "course.riviera_run"
## Transient human-car selection. The committed CarCatalog owns validation.
static var selected_car_id := "car.sparrow"
## The committed result mode is submitted by the active host. Practice is
## always non-rewarding, including when it was entered through Tutorial.
static var result_mode: int = GameFlow.Mode.PRACTICE

@export var screen := "menu"
var status_label: Label
var controls: VBoxContainer
var _last_refusal := ""


static func font() -> Font:
	var loaded := load(FONT_PATH) as FontFile
	if loaded != null:
		loaded.allow_system_fallback = false
	return loaded


static func ensure_flow() -> GameFlow:
	if flow == null:
		flow = GameFlow.new()
	return flow


func _ready() -> void:
	ensure_flow()
	theme = Theme.new()
	theme.default_font = font()
	theme.default_font_size = 20
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_build_shell()
	_build_screen()


func _build_shell() -> void:
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color(0.043, 0.063, 0.114)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	margin.add_theme_constant_override("margin_left", 64)
	margin.add_theme_constant_override("margin_right", 64)
	margin.add_theme_constant_override("margin_top", 48)
	margin.add_theme_constant_override("margin_bottom", 48)
	add_child(margin)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	margin.add_child(column)
	var title := Label.new()
	title.text = "Roadstorm Racer!"
	title.add_theme_font_size_override("font_size", 36)
	column.add_child(title)
	var subtitle := Label.new()
	subtitle.text = "Driving Lab Practice. Development build: handling, art and sound are not final."
	subtitle.add_theme_font_size_override("font_size", 18)
	column.add_child(subtitle)
	controls = VBoxContainer.new()
	controls.size_flags_vertical = Control.SIZE_EXPAND
	controls.alignment = BoxContainer.ALIGNMENT_CENTER
	controls.add_theme_constant_override("separation", 12)
	column.add_child(controls)
	status_label = Label.new()
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	status_label.custom_minimum_size.y = 56
	column.add_child(status_label)


func _build_screen() -> void:
	match screen:
		"join": _build_join()
		"select": _build_select()
		"results": _build_results()
		_: status_label.text = "Unknown flow screen: " + screen


func _build_join() -> void:
	_heading("Join / profile")
	_info("Confirm the current saved profile identity. Display name and settings stay on the menu." if has_valid_profile else "No valid saved profile. Confirming uses disclosed defaults; save a profile from the menu to persist identity.")
	_label("Profile: " + _profile_id() + "    Display name: " + _display_name())
	_button("Confirm profile", _confirm_profile)
	_button("Cancel to menu", _cancel)


func _build_select() -> void:
	_heading("Select starter identity")
	_info("Choose a starter car. The Driving Lab drives with its handling and draws it as a plain box.")
	for index in CARS.size():
		_button(CAR_NAMES[index] + " (" + CARS[index] + ")", _select_car.bind(index))
	_button("Ready - start Practice", _set_ready)
	_button("Not ready", _set_not_ready)
	_button("Cancel to menu", _cancel)
	_refresh()


func _build_results() -> void:
	_heading("Practice complete")
	var result := flow.accepted_result()
	if result.is_empty():
		status_label.text = "No accepted result."
		return
	var mode := int(result.get("mode", GameFlow.Mode.QUICK_RACE))
	if mode == GameFlow.Mode.PRACTICE:
		_info("Attempt %d    %s / %s    Practice session (no competitive placing)" % [
			int(result.attempt_id), result.profile_id, result.car_id,
		])
	else:
		_info("Attempt %d    %s / %s    %s    Finish position %d" % [
			int(result.attempt_id), result.profile_id, result.car_id,
			GameFlow.mode_name(mode), int(result.finish_position),
		])
	var telemetry := practice_result
	_info("Elapsed: %.3f s    Top speed: %.1f km/h    Distance: %.1f m" % [
		float(result.elapsed_ms) / 1000.0,
		float(telemetry.get("top_speed_m_s", 0.0)) * 3.6,
		float(telemetry.get("distance_m", 0.0)),
	])
	_info("Drift telemetry: %d non-grip ticks    maximum slip %.1f deg    %.3f s non-grip" % [
		int(telemetry.get("drift_sustained_ticks", 0)), float(telemetry.get("max_drift_slip_deg", 0.0)), float(telemetry.get("drift_active_s", 0.0)),
	])
	_info("Practice rewards: none. No laps, career rewards, AI finishing positions or contact evidence are recorded.")
	_button("Rematch", _rematch)
	_button("Return to menu", _return_to_menu)


func _heading(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 28)
	controls.add_child(label)


func _info(text: String) -> void:
	var label := Label.new()
	label.text = text
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.custom_minimum_size.x = 900
	controls.add_child(label)


func _label(text: String) -> void:
	var label := Label.new()
	label.text = text
	controls.add_child(label)


func _button(text: String, callback: Callable) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(360, 48)
	button.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	button.pressed.connect(callback)
	controls.add_child(button)
	return button


func apply(event: int, payload: Dictionary = {}) -> Dictionary:
	var decision := flow.apply_event(event, payload)
	if not bool(decision.ok):
		_show_refusal(String(decision.error))
	else:
		_last_refusal = ""
		if status_label != null:
			status_label.text = ""
	return decision


func _show_refusal(reason: String) -> void:
	_last_refusal = reason
	if status_label != null:
		status_label.text = "Refused: " + reason
	push_warning("[ui-flow] " + reason)


func _profile_id() -> String:
	var id := String(flow.snapshot().get("profile_id", ""))
	if not id.is_empty():
		return id
	return String(profile_snapshot.get("profile_id", "player_one"))


func _display_name() -> String:
	return String(profile_snapshot.get("display_name", "Racer One"))


func start_practice(tutorial: bool) -> void:
	tutorial_enabled = tutorial
	var decision := apply(GameFlow.Event.START_RACE)
	if bool(decision.ok):
		get_tree().change_scene_to_file(GAME_PATH)


func _confirm_profile() -> void:
	var decision := apply(GameFlow.Event.SELECT_PROFILE, {"profile_id": _profile_id(), "car_id": selected_car_id})
	if bool(decision.ok):
		get_tree().change_scene_to_file(SELECT_PATH)


func _select_car(index: int) -> void:
	var decision := apply(GameFlow.Event.SELECT_PROFILE, {
		"profile_id": _profile_id(), "car_id": CARS[index],
	})
	if bool(decision.ok):
		selected_car_id = CARS[index]
		_refresh()


func _set_ready() -> void:
	var decision := apply(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY})
	if bool(decision.ok):
		start_practice(tutorial_enabled)


func _set_not_ready() -> void:
	apply(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.NOT_READY})
	_refresh()


func _refresh() -> void:
	var snapshot := flow.snapshot()
	status_label.text = "Profile: %s    Car: %s    Ready: %s" % [
		snapshot.profile_id, snapshot.car_id, snapshot.ready_name,
	]


func _cancel() -> void:
	var decision := apply(GameFlow.Event.CANCEL)
	if bool(decision.ok):
		get_tree().change_scene_to_file(MENU_PATH)


func _rematch() -> void:
	var decision := apply(GameFlow.Event.REMATCH)
	if bool(decision.ok):
		get_tree().change_scene_to_file(GAME_PATH)


func _return_to_menu() -> void:
	var decision := apply(GameFlow.Event.RETURN_TO_MENU)
	if bool(decision.ok):
		get_tree().change_scene_to_file(MENU_PATH)
