class_name LocalLobbyScreen
extends Control
## Player-facing four-slot lobby and deterministic rules above J28/J29.
## Start emits a validated LocalRaceConfig but deliberately does not launch the
## present one-human RaceWorld. J47/J52 own that production integration.

const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")

## Deterministic local-lobby rules above J29 InputRouter and J28 profile v2.
## These rule methods read no scene tree, clock or input device. The presentation
## adapter below polls devices and calls poll(dt); the lab supplies raw frames.

const DEFAULT_COURSE_ID := "course.riviera_run"
const DEFAULT_CAR_ID := "car.sparrow"
const PROFILE_FINGERPRINT_PREFIX := "device:"

enum Code {
	NONE, INVALID_CATALOG, INVALID_PROFILE, UNKNOWN_DEVICE, NOT_HOST,
	INVALID_SLOT, EMPTY_SLOT, INVALID_CAR, INVALID_COURSE, NOT_READY,
	INVALID_FRAME, ROSTER_REFUSED, INVALID_CONFIG,
}

const CODE_NAMES := {
	Code.NONE: "none", Code.INVALID_CATALOG: "invalid_catalog",
	Code.INVALID_PROFILE: "invalid_profile", Code.UNKNOWN_DEVICE: "unknown_device",
	Code.NOT_HOST: "not_host", Code.INVALID_SLOT: "invalid_slot",
	Code.EMPTY_SLOT: "empty_slot", Code.INVALID_CAR: "invalid_car",
	Code.INVALID_COURSE: "invalid_course", Code.NOT_READY: "not_ready",
	Code.INVALID_FRAME: "invalid_frame", Code.ROSTER_REFUSED: "roster_refused",
	Code.INVALID_CONFIG: "invalid_config",
}

var router: InputRouter
var profile: Dictionary = {}
var selected_course := DEFAULT_COURSE_ID
var selected_revision := ""
var notice := "Press A or Enter on an unclaimed device to join."
var last_error := ""
var _courses: Array = []
var _cars: Array = []
var _catalog_car_ids: Array[String] = []
var _car_choices: Array[String] = []
var _config: LocalRaceConfig


func initialize_model(p_profile: Dictionary, p_courses: Array, p_cars: Array) -> bool:
	if not _valid_catalog(p_courses, "course_id", "revision") or not _valid_catalog(p_cars, "car_id", "revision"):
		return false
	if p_profile.is_empty():
		profile = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	else:
		var checked := ProfileSchemaV2.validate(p_profile)
		if not checked.ok:
			return false
		profile = checked.profile
	_courses = p_courses.duplicate(true)
	_cars = p_cars.duplicate(true)
	selected_revision = _revision_for(_courses, "course_id", selected_course, "revision")
	_car_choices.resize(PlayerRoster.MAX_PLAYERS)
	_car_choices.fill(DEFAULT_CAR_ID)
	for entry in _cars:
		_catalog_car_ids.append(String(entry["car_id"]))
	router = InputRouter.new(PlayerRoster.new(), SessionLifecycle.new())
	return true


func attach_device(p_device) -> Dictionary:
	if p_device == null or not p_device.is_valid():
		return _failure(Code.UNKNOWN_DEVICE, "invalid device")
	var known := false
	for device in router.known_devices():
		if device.matches(p_device):
			known = true
			break
	if known:
		return _failure(Code.UNKNOWN_DEVICE, "device is already attached")
	var preset := BindingPreset.for_device(p_device.kind)
	var fingerprint := _fingerprint(p_device)
	if profile["control_presets"].has(fingerprint):
		var stored: Variant = profile["control_presets"][fingerprint]
		var kind := PlayerRoster.Device.DeviceKind.KEYBOARD if stored["device_kind"] == "keyboard" else PlayerRoster.Device.DeviceKind.GAMEPAD
		var restored := BindingPreset.from_bindings(kind, stored["bindings"], float(stored["deadzone"]), float(stored["sensitivity"]))
		if restored == null:
			return _failure(Code.INVALID_PROFILE, "stored control preset is invalid")
		preset = restored
	var code: int = router.connect_with_preset(p_device, preset)
	if code != InputRouter.Refusal.NONE:
		return _failure(Code.ROSTER_REFUSED, InputRouter.refusal_name(code))
	return _success("device attached")


## Adopt real or synthetic raw frames, then resolve each explicit join request.
## Requests never join by themselves: this method performs the explicit policy
## decision for each requesting device and drains lifecycle events.
func poll(p_dt: float, p_frames: Dictionary = {}) -> Dictionary:
	var sampled: Dictionary = router.tick(p_dt)
	var results: Array[Dictionary] = []
	for id: Variant in p_frames:
		var device := _device_by_id(String(id))
		if device == null:
			results.append(_failure(Code.UNKNOWN_DEVICE, "frame names an unattached device"))
			continue
		var code: int = router.set_raw(device, p_frames[id])
		if code != InputRouter.Refusal.NONE:
			results.append(_failure(Code.INVALID_FRAME, InputRouter.refusal_name(code)))
	# Frames supplied before tick must be observed in this same poll. Re-sample
	# once without advancing the public model again; the router's tick count is
	# intentionally part of its command-age contract.
	if not p_frames.is_empty():
		sampled = router.tick(0.0)
	var events: Array = sampled["events"]
	for event: Variant in events:
		if String(event["kind"]) != "join_request":
			continue
		var device := _device_by_id(String(event["device"]))
		var code: int = router.accept_join(device)
		if code == InputRouter.Refusal.NONE:
			var slot: int = router.roster().slot_index_for_device(device)
			_apply_profile_slot(slot)
			notice = "%s joined slot %d. Choose a stock loaner, then ready." % [device.name, slot + 1]
			results.append(_success("%s joined" % device.name, slot))
		else:
			last_error = "Join refused: " + InputRouter.refusal_name(code)
			notice = last_error
			results.append(_failure(Code.ROSTER_REFUSED, last_error))
	return {"ok": results.is_empty(), "results": results, "events": events, "tick": sampled["tick"]}


func select_car(p_slot: int, p_car_id: String) -> Dictionary:
	if not _owned(p_slot):
		return _failure(Code.EMPTY_SLOT, "choose a joined slot")
	if not _catalog_car_ids.has(p_car_id):
		return _failure(Code.INVALID_CAR, "car is not in the stock loaner catalog")
	_car_choices[p_slot] = p_car_id
	return _success("car selected", p_slot)


func set_ready(p_slot: int, p_ready: bool) -> Dictionary:
	if not _owned(p_slot):
		return _failure(Code.EMPTY_SLOT, "choose a joined slot")
	var code: int = router.roster().set_ready(p_slot, p_ready)
	if code != PlayerRoster.Refusal.NONE:
		return _failure(Code.ROSTER_REFUSED, PlayerRoster.refusal_name(code))
	return _success("ready" if p_ready else "not ready", p_slot)


func leave(p_slot: int) -> Dictionary:
	if not _owned(p_slot):
		return _failure(Code.EMPTY_SLOT, "slot is empty")
	var roster: PlayerRoster = router.roster()
	var was_host: bool = roster.host_slot() == p_slot
	var previous_host: int = roster.host_slot()
	roster.leave_slot(p_slot)
	if was_host and roster.player_count() > 0:
		notice = "Host left. Slot %d is now host." % [roster.host_slot() + 1]
	elif roster.player_count() == 0:
		notice = "Lobby empty. Press A or Enter to join."
	elif previous_host != roster.host_slot():
		notice = "Slot %d is now host." % [roster.host_slot() + 1]
	return _success("left", p_slot)


func select_course(p_slot: int, p_selected_course: String) -> Dictionary:
	if p_slot != router.roster().host_slot():
		return _failure(Code.NOT_HOST, "only the host can choose the course")
	if not LocalRaceConfig.COURSE_IDS.has(p_selected_course):
		return _failure(Code.INVALID_COURSE, "unknown course")
	for entry in _courses:
		if String(entry["course_id"]) == p_selected_course:
			selected_course = p_selected_course
			selected_revision = String(entry["revision"])
			return _success("course selected", p_slot)
	return _failure(Code.INVALID_COURSE, "course is not in the loaded catalog")


func transfer_host(p_slot: int, p_requester_slot: int = PlayerRoster.NO_HOST) -> Dictionary:
	if p_requester_slot != router.roster().host_slot():
		return _failure(Code.NOT_HOST, "only the current host can transfer hosting")
	if router.roster().host_slot() == p_slot:
		return _success("host unchanged", p_slot)
	var code: int = router.roster().transfer_host(p_slot)
	if code != PlayerRoster.Refusal.NONE:
		return _failure(Code.INVALID_SLOT, "host must be an active slot")
	notice = "Slot %d is now host." % [p_slot + 1]
	return _success("host transferred", p_slot)


func build_config() -> Dictionary:
	if not router.roster().all_ready():
		return _failure(Code.NOT_READY, "every joined slot must ready before start")
	var players: Array[Dictionary] = []
	for slot in range(PlayerRoster.MAX_PLAYERS):
		var device: PlayerRoster.Device = router.roster().device_at(slot)
		if device == null:
			continue
		var preset: BindingPreset = router.preset_for(device)
		players.append({
			"slot": slot, "device_id": device.id(),
			"device_kind": "keyboard" if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD else "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": _car_choices[slot],
			"car_revision": _revision_for(_cars, "car_id", _car_choices[slot], "revision"), "ready": true,
			"settings": router.roster().slot_settings(slot).to_dictionary(),
			"binding_preset": preset.to_dictionary(),
			"control_preference": router.roster().preference_for(device).to_dictionary(),
		})
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": selected_course,
		"course_revision": selected_revision, "host_slot": router.roster().host_slot(),
		"players": players, "stock_loaners": true, "career_rewards": false,
	})
	if not checked.ok:
		return _failure(Code.INVALID_CONFIG, checked.code + ": " + checked.message)
	_config = checked.config
	return _success("local race config validated")


func validated_config() -> LocalRaceConfig:
	return _config


func selected_car(p_slot: int) -> String:
	return _car_choices[p_slot] if p_slot >= 0 and p_slot < _car_choices.size() else ""


func car_ids() -> Array[String]:
	return _catalog_car_ids.duplicate()


func _apply_profile_slot(p_slot: int) -> void:
	var stored: Dictionary = profile["slot_preferences"][p_slot]["settings"]
	var settings := PlayerRoster.SlotSettings.new()
	settings.stability_assist = stored["stability_assist"]
	settings.auto_accelerate = stored["auto_accelerate"]
	settings.steering_smoothing = stored["steering_smoothing"]
	settings.camera_mode = stored["camera_mode"]
	settings.fov_deg = stored["fov_deg"]
	settings.hud_scale = stored["hud_scale"]
	router.roster().set_slot_settings(p_slot, settings)
	_car_choices[p_slot] = DEFAULT_CAR_ID


func _device_by_id(p_id: String) -> PlayerRoster.Device:
	for device in router.known_devices():
		if device.id() == p_id:
			return device
	return null


func _owned(p_slot: int) -> bool:
	return p_slot >= 0 and p_slot < PlayerRoster.MAX_PLAYERS and router.roster().device_at(p_slot) != null


func _fingerprint(p_device) -> String:
	return PROFILE_FINGERPRINT_PREFIX + p_device.id() + ":" + p_device.guid


func _valid_catalog(value: Array, id_key: String, revision_key: String) -> bool:
	var seen := {}
	for entry: Variant in value:
		if not entry is Dictionary or not entry.has(id_key) or not entry.has(revision_key):
			return false
		if not entry[id_key] is String or entry[id_key] is String and String(entry[id_key]).is_empty():
			return false
		if not entry[revision_key] is String or String(entry[revision_key]).is_empty():
			return false
		if seen.has(entry[id_key]):
			return false
		seen[entry[id_key]] = true
	return not value.is_empty()


func _revision_for(entries: Array, id_key: String, id: String, revision_key: String) -> String:
	for entry in entries:
		if String(entry[id_key]) == id:
			return String(entry[revision_key])
	return ""


func _failure(code: Code, message: String, slot := -1) -> Dictionary:
	last_error = message
	return {"ok": false, "code": int(code), "code_name": String(CODE_NAMES[code]), "message": message, "slot": slot}


func _success(message: String, slot := -1) -> Dictionary:
	last_error = ""
	return {"ok": true, "code": "none", "code_name": "none", "message": message, "slot": slot}


## Player-facing adapter. The scene contains only the root; all controls are
## built here so slot count, catalog entries and host authority stay in sync.



signal local_race_requested(config: LocalRaceConfig)

const COURSE_CATALOG_PATH := "res://content/courses/catalog.json"
const CAR_CATALOG_PATH := "res://content/cars/catalog.json"
const MAIN_MENU_PATH := "res://scenes/main_menu.tscn"
const RACE_PATH := "res://scenes/race.tscn"

var model
var _device_list: Array[PlayerRoster.Device] = []
var _slots_box: VBoxContainer
var _course_option: OptionButton
var _transfer_option: OptionButton
var _status: Label
var _notice: Label
var _start_button: Button
var _back_button: Button
var _last_actions: Dictionary = {}
var _load_error := ""
var _test_emit_only := false
var _race_pending := false


func _ready() -> void:
	_build_ui()
	var courses := CourseCatalog.load_catalog(FileAccess.get_file_as_string(COURSE_CATALOG_PATH), "res://")
	var cars := CarCatalog.load_catalog(FileAccess.get_file_as_string(CAR_CATALOG_PATH), "res://")
	if not courses.get("ok", false) or not cars.get("ok", false):
		_load_error = "Catalog unavailable; local lobby cannot start."
		_status.text = _load_error
		_start_button.disabled = true
		return
	model = self
	if not initialize_model(FlowSceneScript.profile_snapshot, courses["entries"], cars["entries"]):
		model = null
	if model == null:
		_load_error = "Profile v2 or catalog validation refused the lobby."
		_status.text = _load_error
		_start_button.disabled = true
		return
	_refresh()
	_back_button.grab_focus()


func _process(delta: float) -> void:
	if model == null or _test_emit_only:
		return
	var frames := {}
	_discover_devices()
	for device in _device_list:
		frames[device.id()] = _raw_frame(device)
	_apply_frames(delta, frames)


func _apply_frames(delta: float, frames: Dictionary) -> Dictionary:
	_handle_menu(frames)
	var result: Dictionary = model.poll(delta, frames)
	if not result["results"].is_empty():
		_refresh()
	_notice.text = model.notice
	return result


## Deterministic adapter seam used by the headless lab. Device attachment
## and frame submission still pass through the same poll/join policy.
func attach_test_device(p_device: PlayerRoster.Device) -> Dictionary:
	var result: Dictionary = model.attach_device(p_device)
	if result["ok"]:
		_device_list.append(p_device.copy())
	return result


func submit_test_frame(p_id: String, p_frame: Dictionary) -> Dictionary:
	return _apply_frames(1.0 / 60.0, {p_id: p_frame})


func _build_ui() -> void:
	var lobby_theme := Theme.new()
	lobby_theme.default_font = FlowSceneScript.font()
	lobby_theme.default_font_size = 20
	theme = lobby_theme
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var background := ColorRect.new()
	background.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	background.color = Color(0.043, 0.063, 0.114)
	background.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(background)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "top", "right", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 16)
	add_child(margin)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	margin.add_child(scroll)
	var column := VBoxContainer.new()
	column.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	column.add_theme_constant_override("separation", 8)
	scroll.add_child(column)
	var heading := Label.new()
	heading.text = "Local Multiplayer Lobby"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	heading.add_theme_font_size_override("font_size", 24)
	column.add_child(heading)
	var help := Label.new()
	help.text = "Join with A or Enter. Navigate with the D-pad or arrow keys. Leave your slot with B or Escape."
	help.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	help.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(help)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	column.add_child(row)
	_slots_box = VBoxContainer.new()
	_slots_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_slots_box.add_theme_constant_override("separation", 8)
	row.add_child(_slots_box)
	var settings := VBoxContainer.new()
	settings.custom_minimum_size.x = 300
	settings.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	settings.add_theme_constant_override("separation", 8)
	row.add_child(settings)
	var course_label := Label.new()
	course_label.text = "Course (host only)"
	settings.add_child(course_label)
	_course_option = OptionButton.new()
	_course_option.item_selected.connect(_on_course_selected)
	settings.add_child(_course_option)
	var transfer_label := Label.new()
	transfer_label.text = "Transfer hosting"
	settings.add_child(transfer_label)
	_transfer_option = OptionButton.new()
	_transfer_option.item_selected.connect(_on_host_selected)
	settings.add_child(_transfer_option)
	_notice = Label.new()
	_notice.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_notice.custom_minimum_size.y = 48
	settings.add_child(_notice)
	_start_button = Button.new()
	_start_button.text = "Confirm lineup"
	_start_button.pressed.connect(_on_start_pressed)
	settings.add_child(_start_button)
	_back_button = Button.new()
	_back_button.text = "Back to main menu"
	_back_button.pressed.connect(func(): get_tree().change_scene_to_file(MAIN_MENU_PATH))
	settings.add_child(_back_button)
	_status = Label.new()
	_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(_status)


func _refresh() -> void:
	if model == null:
		return
	var focus_meta: Dictionary = {}
	var focus := get_viewport().gui_get_focus_owner()
	if focus != null and focus.has_meta("lobby_action"):
		focus_meta = focus.get_meta("lobby_action")
	for child in _slots_box.get_children():
		_slots_box.remove_child(child)
		child.queue_free()
	_course_option.clear()
	for entry in model._courses:
		_course_option.add_item(String(entry["display_name"]))
		_course_option.set_item_metadata(_course_option.item_count - 1, String(entry["course_id"]))
		if String(entry["course_id"]) == model.selected_course:
			_course_option.select(_course_option.item_count - 1)
	var roster: PlayerRoster = model.router.roster()
	var host_controls := roster.host_slot() != PlayerRoster.NO_HOST
	_course_option.disabled = not host_controls
	_transfer_option.clear()
	for slot in range(PlayerRoster.MAX_PLAYERS):
		var device: PlayerRoster.Device = roster.device_at(slot)
		if device == null:
			var empty := PanelContainer.new()
			var label := Label.new()
			label.text = "Slot %d: press A / Enter to join" % [slot + 1]
			empty.add_child(label)
			_slots_box.add_child(empty)
			continue
		var panel := PanelContainer.new()
		_slots_box.add_child(panel)
		var column := VBoxContainer.new()
		column.add_theme_constant_override("separation", 4)
		panel.add_child(column)
		var title := Label.new()
		title.text = "Slot %d: %s%s" % [slot + 1, device.name, " - HOST" if slot == roster.host_slot() else ""]
		column.add_child(title)
		var car := OptionButton.new()
		for car_id in model.car_ids():
			car.add_item(_car_name(car_id))
			car.set_item_metadata(car.item_count - 1, car_id)
			if car_id == model.selected_car(slot):
				car.select(car.item_count - 1)
		car.set_meta("lobby_action", {"kind": "car", "slot": slot})
		car.item_selected.connect(_on_car_selected.bind(slot))
		column.add_child(car)
		var actions := HBoxContainer.new()
		column.add_child(actions)
		var ready := Button.new()
		ready.text = "Unready" if roster.is_ready(slot) else "Ready"
		ready.set_meta("lobby_action", {"kind": "ready", "slot": slot})
		ready.pressed.connect(_on_ready_pressed.bind(slot))
		actions.add_child(ready)
		var leave_button := Button.new()
		leave_button.text = "Leave"
		leave_button.set_meta("lobby_action", {"kind": "leave", "slot": slot})
		leave_button.pressed.connect(_on_leave_pressed.bind(slot))
		actions.add_child(leave_button)
		_transfer_option.add_item("Slot %d" % [slot + 1])
		_transfer_option.set_item_metadata(_transfer_option.item_count - 1, slot)
		if slot == roster.host_slot():
			_transfer_option.select(_transfer_option.item_count - 1)
	_transfer_option.disabled = not host_controls
	_start_button.disabled = not roster.all_ready()
	_status.text = "%d/4 joined. All joined slots must ready. Stock 0/0/0 loaners; no unlocks or career rewards." % roster.player_count()
	_notice.text = model.notice
	if not focus_meta.is_empty():
		_focus_action(focus_meta)
	else:
		_back_button.grab_focus()


func _focus_action(meta: Dictionary) -> void:
	for control in _focusables():
		if control.has_meta("lobby_action") and control.get_meta("lobby_action") == meta:
			control.grab_focus()
			return

func _handle_menu(frames: Dictionary) -> void:
	var roster: PlayerRoster = model.router.roster()
	for device in _device_list:
		if not frames.has(device.id()):
			continue
		var frame: Dictionary = frames[device.id()]
		var previous: Dictionary = _last_actions.get(device.id(), {})
		var left := _menu_left(device, frame)
		var right := _menu_right(device, frame)
		var up := _menu_up(device, frame)
		var down := _menu_down(device, frame)
		var activate := _menu_activate(device, frame)
		var back := _menu_back(device, frame)
		if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
			left = left or KEY_LEFT in frame["keys"] or KEY_A in frame["keys"]
			right = right or KEY_RIGHT in frame["keys"] or KEY_D in frame["keys"]
			up = up or KEY_UP in frame["keys"] or KEY_W in frame["keys"]
			down = down or KEY_DOWN in frame["keys"] or KEY_S in frame["keys"]
			activate = activate or KEY_ENTER in frame["keys"] or KEY_SPACE in frame["keys"]
			back = back or KEY_ESCAPE in frame["keys"]
		_last_actions[device.id()] = {"left": left, "right": right, "up": up, "down": down, "activate": activate, "back": back}
		var slot := roster.slot_index_for_device(device)
		if slot == PlayerRoster.NO_HOST:
			continue
		var focus := get_viewport().gui_get_focus_owner()
		if focus is Button and not focus.disabled and _device_can_act(focus, slot, roster.host_slot()):
			if activate and not bool(previous.get("activate", false)) and not focus is OptionButton:
				focus.pressed.emit()
			if (left and not bool(previous.get("left", false))) or (right and not bool(previous.get("right", false))):
				_move_focus_horizontal(left)
		if back and not bool(previous.get("back", false)):
			_on_leave_pressed(slot)
			return
		if (up and not bool(previous.get("up", false))) or (down and not bool(previous.get("down", false))):
			_move_focus_vertical(up, slot, roster.host_slot())


func _device_can_act(control: Control, slot: int, host_slot: int) -> bool:
	if control.has_meta("lobby_action"):
		return int(control.get_meta("lobby_action")["slot"]) == slot
	if control in [_course_option, _transfer_option, _start_button, _back_button]:
		return slot == host_slot
	return true


func _raw_frame(p_device: PlayerRoster.Device) -> Dictionary:
	var frame := InputRouter.neutral_frame()
	if p_device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		for key in [KEY_A, KEY_D, KEY_W, KEY_S, KEY_LEFT, KEY_RIGHT, KEY_UP, KEY_DOWN, KEY_SPACE, KEY_C, KEY_R, KEY_SHIFT, KEY_ESCAPE, KEY_ENTER]:
			if Input.is_physical_key_pressed(key):
				frame["keys"].append(key)
		return frame
	var index := p_device.index
	if index not in Input.get_connected_joypads():
		return frame
	frame["steer"] = Input.get_joy_axis(index, JOY_AXIS_LEFT_X)
	frame["throttle"] = Input.get_joy_axis(index, JOY_AXIS_TRIGGER_RIGHT)
	frame["brake"] = Input.get_joy_axis(index, JOY_AXIS_TRIGGER_LEFT)
	for button in [JOY_BUTTON_A, JOY_BUTTON_B, JOY_BUTTON_X, JOY_BUTTON_Y, JOY_BUTTON_RIGHT_SHOULDER, JOY_BUTTON_START, JOY_BUTTON_DPAD_UP, JOY_BUTTON_DPAD_DOWN, JOY_BUTTON_DPAD_LEFT, JOY_BUTTON_DPAD_RIGHT]:
		if Input.is_joy_button_pressed(index, button):
			frame["buttons"] = int(frame["buttons"]) | (1 << button)
	return frame


func _discover_devices() -> void:
	var keyboard := PlayerRoster.Device.keyboard()
	var has_keyboard := false
	for device in _device_list:
		if device.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
			has_keyboard = true
	if not has_keyboard and model != null:
		model.attach_device(keyboard)
		_device_list.append(keyboard)
	for index in Input.get_connected_joypads():
		var has_index := false
		for device in _device_list:
			if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD and device.index == index:
				has_index = true
		if has_index or model == null:
			continue
		var device := PlayerRoster.Device.gamepad(index, Input.get_joy_guid(index), Input.get_joy_name(index))
		model.attach_device(device)
		_device_list.append(device)


func _menu_activate(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return (int(frame["buttons"]) & (1 << JOY_BUTTON_A)) != 0 if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD else false


func _menu_back(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return (int(frame["buttons"]) & (1 << JOY_BUTTON_B)) != 0 if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD else false


func _menu_left(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return _dpad(device, frame, JOY_BUTTON_DPAD_LEFT) or float(frame["steer"]) < -0.6


func _menu_right(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return _dpad(device, frame, JOY_BUTTON_DPAD_RIGHT) or float(frame["steer"]) > 0.6


func _menu_up(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return _dpad(device, frame, JOY_BUTTON_DPAD_UP) or float(frame["steer"]) < -0.6


func _menu_down(device: PlayerRoster.Device, frame: Dictionary) -> bool:
	return _dpad(device, frame, JOY_BUTTON_DPAD_DOWN) or float(frame["steer"]) > 0.6


func _dpad(device: PlayerRoster.Device, frame: Dictionary, button: int) -> bool:
	return device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD and (int(frame["buttons"]) & (1 << button)) != 0


func _move_focus_horizontal(p_left: bool) -> void:
	var focus := get_viewport().gui_get_focus_owner()
	if focus is OptionButton:
		var delta := -1 if p_left else 1
		var selected := posmod(focus.selected + delta, focus.item_count)
		focus.select(selected)
		focus.item_selected.emit(selected)


func _move_focus_vertical(p_up: bool, slot: int, host_slot: int) -> void:
	var controls := _focusables().filter(func(control: Control) -> bool:
		return _device_can_act(control, slot, host_slot))
	if controls.is_empty():
		return
	var focus := get_viewport().gui_get_focus_owner()
	var index := controls.find(focus)
	index = posmod(index + (-1 if p_up else 1), controls.size())
	controls[index].grab_focus()


func _focusables() -> Array[Control]:
	var controls: Array[Control] = []
	_collect_focusables(self, controls)
	return controls


func _collect_focusables(node: Node, controls: Array[Control]) -> void:
	for child in node.get_children():
		if child is Button and not child.disabled and child.is_visible_in_tree() and child.focus_mode != Control.FOCUS_NONE:
			controls.append(child)
		_collect_focusables(child, controls)

func _car_name(car_id: String) -> String:
	for entry in model._cars:
		if String(entry["car_id"]) == car_id:
			return String(entry["display_name"]) + " (stock loaner)"
	return car_id


func _on_car_selected(index: int, slot: int) -> void:
	if model == null or index < 0:
		return
	var result: Dictionary = model.select_car(slot, String(model.car_ids()[index]))
	_notice.text = result["message"]


func _on_ready_pressed(slot: int) -> void:
	if model == null:
		return
	var result: Dictionary = model.set_ready(slot, not model.router.roster().is_ready(slot))
	_notice.text = result["message"]
	_refresh()


func _on_leave_pressed(slot: int) -> void:
	if model == null:
		return
	var result: Dictionary = model.leave(slot)
	_notice.text = result["message"]
	_refresh()


func _on_course_selected(index: int) -> void:
	if model == null or index < 0:
		return
	var slot: int = model.router.roster().host_slot()
	var result: Dictionary = model.select_course(slot, String(_course_option.get_item_metadata(index)))
	_notice.text = result["message"]


func _on_host_selected(index: int) -> void:
	if model == null or index < 0:
		return
	var host: int = model.router.roster().host_slot()
	var target := int(_transfer_option.get_item_metadata(index))
	if host < 0:
		return
	var result: Dictionary = model.transfer_host(target, host)
	_notice.text = result["message"]
	_refresh()


func _on_start_pressed() -> void:
	if _race_pending:
		return
	var result: Dictionary = model.build_config()
	if not result["ok"]:
		notice = result["message"]
		_notice.text = notice
		return
	var config: LocalRaceConfig = model.validated_config()
	notice = "Starting a %d-player exhibition." % config.players.size()
	_notice.text = notice
	local_race_requested.emit(config)
	if not _test_emit_only:
		_race_pending = true
		_start_button.disabled = true
		_enter_local_race.call_deferred(config)


func _enter_local_race(config: LocalRaceConfig) -> void:
	var packed := load(RACE_PATH) as PackedScene
	var race := packed.instantiate() as RaceWorld
	race.local_config = config
	var result := get_tree().change_scene_to_node(race)
	if result != OK:
		race.free()
		_race_pending = false
		notice = "Could not start local exhibition. " + error_string(result)
		_notice.text = notice
		_refresh()
