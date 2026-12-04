class_name LocalLobbyScreen
extends Control
## Player-facing four-slot lobby for Exhibition and in-memory Local Cup.

const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const CupCore := preload("res://src/progression/local_cup.gd")
const CupCatalog := preload("res://src/progression/cup_catalog.gd")
const Loadout := preload("res://src/progression/loadout.gd")

## Process-only persistence. Nothing in this room writes a profile.
static var active_cup: LocalCup
static var cup_controls: LocalRaceControls
static var cup_config: LocalRaceConfig
static var cup_event: Dictionary = {}
static var cup_selection := "cup.coastal"
static var cup_seed := 50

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
var _cup_mode := false
var _cup_garage_mode := "stock"
var _has_saved_profile := false


func _has_pending_cup() -> bool:
	return active_cup != null and not active_cup.is_complete()


func initialize_model(p_profile: Dictionary, p_courses: Array, p_cars: Array, p_has_saved_profile := false) -> bool:
	if not _valid_catalog(p_courses, "course_id", "revision") or not _valid_catalog(p_cars, "car_id", "revision"):
		return false
	if p_profile.is_empty():
		profile = ProfileSchemaV2.seal(ProfileSchemaV2.default_profile()).profile
	else:
		var checked := ProfileSchemaV2.validate(p_profile)
		if not checked.ok:
			return false
		profile = checked.profile
	_has_saved_profile = p_has_saved_profile and not p_profile.is_empty()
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
		if _has_pending_cup():
			notice = "The current cup keeps its original slots."
			results.append(_failure(Code.ROSTER_REFUSED, notice))
			continue
		var device := _device_by_id(String(event["device"]))
		var code: int = router.accept_join(device)
		if code == InputRouter.Refusal.NONE:
			var slot: int = router.roster().slot_index_for_device(device)
			_apply_profile_slot(slot)
			notice = "%s joined slot %d. Choose a %s car, then ready." % [device.name, slot + 1, "Garage" if _cup_garage_mode == "garage" else "stock loaner"]
			results.append(_success("%s joined" % device.name, slot))
		else:
			last_error = "Join refused: " + InputRouter.refusal_name(code)
			notice = last_error
			results.append(_failure(Code.ROSTER_REFUSED, last_error))
	return {"ok": results.is_empty(), "results": results, "events": events, "tick": sampled["tick"]}


func select_car(p_slot: int, p_car_id: String) -> Dictionary:
	if not _owned(p_slot):
		return _failure(Code.EMPTY_SLOT, "choose a joined slot")
	if not car_ids().has(p_car_id):
		return _failure(Code.INVALID_CAR, "car is not in the selected %s pool" % ("Garage" if _cup_garage_mode == "garage" else "stock loaner"))
	if _has_pending_cup():
		var changed := active_cup.select_car(p_slot, p_car_id)
		if not changed["ok"]:
			return _failure(Code.INVALID_CAR, changed["error"])
		cup_event = active_cup.event()["event"]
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
	if _has_pending_cup():
		notice = "The current cup keeps its original slots."
		return _failure(Code.ROSTER_REFUSED, notice)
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
	if _has_pending_cup():
		return _failure(Code.INVALID_COURSE, "This round uses the scheduled course")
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


func _ready_to_start() -> bool:
	if not _has_pending_cup():
		return router.roster().all_ready()
	var required := 0
	for slot in range(PlayerRoster.MAX_PLAYERS):
		if active_cup.controller_for("cup.slot.%d" % slot) != "human":
			continue
		if not router.roster().is_ready(slot):
			return false
		required += 1
	return required > 0


func build_config() -> Dictionary:
	if not _ready_to_start():
		return _failure(Code.NOT_READY, "every joined slot must ready before start")
	var players: Array[Dictionary] = []
	for slot in range(PlayerRoster.MAX_PLAYERS):
		var device: PlayerRoster.Device = router.roster().device_at(slot)
		if device == null:
			continue
		if _has_pending_cup() and active_cup.controller_for("cup.slot.%d" % slot) != "human":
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
	if _cup_mode:
		return _build_cup_config(players)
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


func select_cup(p_id: String) -> Dictionary:
	if _has_pending_cup():
		return _failure(Code.INVALID_CONFIG, "Complete the current cup first")
	if router.roster().host_slot() == PlayerRoster.NO_HOST:
		return _failure(Code.NOT_HOST, "join before choosing a cup")
	if not CupCatalog.local_cup_available_cup_ids(_load_cup_catalog()).has(p_id):
		return _failure(Code.INVALID_COURSE, "unknown local cup")
	cup_selection = p_id
	_cup_mode = true
	return _success("Classic Only Local Cup selected")


func select_exhibition() -> Dictionary:
	if _has_pending_cup():
		return _failure(Code.INVALID_CONFIG, "Complete the current cup first")
	if any_ready():
		return _failure(Code.INVALID_CONFIG, "Unready every slot before changing Local Cup mode")
	_cup_mode = false
	_cup_garage_mode = "stock"
	return _success("Exhibition selected")

func any_ready() -> bool:
	for slot in range(PlayerRoster.MAX_PLAYERS):
		if router.roster().is_ready(slot):
			return true
	return false

func select_garage_mode(p_slot: int, p_mode: String) -> Dictionary:
	if not _cup_mode or _has_pending_cup():
		return _failure(Code.INVALID_CONFIG, "Choose Local Cup before choosing Stock or Garage")
	if p_slot == PlayerRoster.NO_HOST or p_slot != router.roster().host_slot():
		return _failure(Code.NOT_HOST, "Only the host can choose Stock or Garage")
	if any_ready():
		return _failure(Code.INVALID_CONFIG, "Unready every slot before changing Stock or Garage")
	if p_mode not in ["stock", "garage"]:
		return _failure(Code.INVALID_CONFIG, "Choose Stock or Garage")
	if p_mode == "garage" and garage_car_ids().is_empty():
		return _failure(Code.INVALID_PROFILE, "Garage requires a saved profile with unlocked cars")
	_cup_garage_mode = p_mode
	var choices := car_ids()
	for slot in range(PlayerRoster.MAX_PLAYERS):
		if router.roster().device_at(slot) != null and not choices.has(_car_choices[slot]):
			_car_choices[slot] = choices[0]
	return _success("Local Cup %s selected" % ("Garage" if p_mode == "garage" else "Stock"))

func garage_car_ids() -> Array[String]:
	if not _has_saved_profile:
		return []
	var unlocked: Array[String] = []
	unlocked.assign(profile["unlocked_car_ids"])
	return unlocked


func _displayed_loadout(car_id: String) -> Dictionary:
	if _has_pending_cup():
		return active_cup.frozen_loadout(car_id)
	return Loadout.resolve(profile, car_id, Loadout.Context.CAREER).loadout


func _load_cup_catalog() -> Dictionary:
	return CupCatalog.load_default()["catalog"]


func _build_cup_config(players: Array[Dictionary]) -> Dictionary:
	if players.size() < 2 and not _has_pending_cup():
		return _failure(Code.NOT_READY, "Local Cup requires two to four ready local players")
	var data := {"schema": LocalRaceConfig.SCHEMA, "course_id": selected_course,
		"course_revision": selected_revision, "host_slot": router.roster().host_slot(),
		"players": players, "stock_loaners": true, "career_rewards": false}
	var checked := LocalRaceConfig.validate(data)
	if not checked.ok:
		return _failure(Code.INVALID_CONFIG, checked.message)
	if _has_pending_cup():
		var prepared := active_cup.event()
		if not prepared["ok"]:
			return _failure(Code.INVALID_CONFIG, prepared.get("error", prepared.get("code", "cup boundary refused")))
		cup_config = checked.config
		cup_event = prepared["event"]
		return _success("continuing in-memory Local Cup")
	var made := LocalRaceControls.from_config(checked.config)
	if not made.ok:
		return _failure(Code.INVALID_CONFIG, made.message)
	var lifecycle := made.controls.lifecycle()
	for slot in checked.config.players:
		var bound := lifecycle.bind_participant(int(slot["slot"]), "cup.slot.%d" % int(slot["slot"]))
		if not bound["ok"]:
			return _failure(Code.INVALID_CONFIG, bound.get("error", "participant binding failed"))
	var catalog := _load_cup_catalog()
	var selected_profile: Dictionary = profile.duplicate(true) if _cup_garage_mode == "garage" else {}
	var started := CupCore.create(catalog, cup_selection, data, lifecycle, "rookie", cup_seed,
		CupCatalog.AiFamilyPreference.CLASSIC_ONLY, _cup_garage_mode, selected_profile)
	if not started["ok"]:
		return _failure(Code.INVALID_CONFIG, started.get("error", started.get("code")))
	active_cup = started["session"]
	cup_controls = made.controls
	cup_config = checked.config
	cup_event = active_cup.event()["event"]
	return _success("Local Cup roster frozen")


func _restore_cup_roster() -> void:
	_cup_mode = true
	_cup_garage_mode = "garage" if active_cup.is_garage() else "stock"
	router = cup_controls.router()
	for player: Dictionary in cup_config.players:
		var slot := int(player["slot"])
		_car_choices[slot] = String(player["car_id"])
	_device_list.assign(router.known_devices())
	selected_course = str(cup_event.get("course_id", cup_config.course_id))
	selected_revision = _revision_for(_courses, "course_id", selected_course, "revision")


static func reset_cup() -> void:
	active_cup = null
	cup_controls = null
	cup_config = null
	cup_event = {}


func selected_car(p_slot: int) -> String:
	return _car_choices[p_slot] if p_slot >= 0 and p_slot < _car_choices.size() else ""


func car_ids() -> Array[String]:
	if _has_pending_cup():
		return active_cup.car_pool()
	if _cup_mode and _cup_garage_mode == "garage":
		return garage_car_ids()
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
	var choices := car_ids()
	_car_choices[p_slot] = choices[0] if _cup_mode and _cup_garage_mode == "garage" else DEFAULT_CAR_ID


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
var _cup_option: OptionButton
var _garage_option: OptionButton
var _transfer_option: OptionButton
var _status: Label
var _notice: Label
var _start_button: Button
var _back_button: Button
var _exhibition_button: Button
var _cup_button: Button
var _last_actions: Dictionary = {}
var _load_error := ""
var _test_emit_only := false
var _availability: Label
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
	var named_profile := FlowSceneScript.has_valid_profile and FlowSceneScript.selected_profile_slot > 0
	if not initialize_model(FlowSceneScript.profile_snapshot, courses["entries"], cars["entries"], named_profile):
		model = null
	if model == null:
		_load_error = "Profile v2 or catalog validation refused the lobby."
		_status.text = _load_error
		_start_button.disabled = true
		return
	if active_cup != null:
		_restore_cup_roster()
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
	var mode_row := HBoxContainer.new()
	settings.add_child(mode_row)
	_exhibition_button = Button.new()
	_exhibition_button.text = "Exhibition"
	_exhibition_button.pressed.connect(func():
		if select_exhibition()["ok"]:
			reset_cup()
		_refresh()
	)
	mode_row.add_child(_exhibition_button)
	_cup_button = Button.new()
	_cup_button.text = "Local Cup"
	_cup_button.pressed.connect(func():
		select_cup(cup_selection)
		_refresh()
	)
	mode_row.add_child(_cup_button)
	_cup_option = OptionButton.new()
	for id in CupCatalog.local_cup_available_cup_ids(_load_cup_catalog()):
		_cup_option.add_item(CupCatalog.cup_by_id(_load_cup_catalog(), id)["display_name"])
		_cup_option.set_item_metadata(_cup_option.item_count - 1, id)
		if id == cup_selection:
			_cup_option.select(_cup_option.item_count - 1)
	_cup_option.item_selected.connect(func(index: int): select_cup(_cup_option.get_item_metadata(index)); _refresh())
	settings.add_child(_cup_option)
	_garage_option = OptionButton.new()
	_garage_option.add_item("Stock (default)")
	_garage_option.set_item_metadata(0, "stock")
	_garage_option.add_item("Garage")
	_garage_option.set_item_metadata(1, "garage")
	_garage_option.item_selected.connect(_on_garage_selected)
	settings.add_child(_garage_option)
	_availability = Label.new()
	_availability.text = "Classic Only, 8 cars, 3 laps. Garage shares the selected profile’s unlocked cars and saved loadouts."
	_availability.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	settings.add_child(_availability)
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
	var pending_cup := _has_pending_cup()
	_course_option.disabled = not host_controls or _cup_mode
	_cup_option.disabled = not host_controls or pending_cup
	_exhibition_button.disabled = not host_controls or pending_cup
	_cup_button.disabled = not host_controls or pending_cup
	_garage_option.visible = _cup_mode
	_garage_option.disabled = not host_controls or pending_cup or any_ready()
	_garage_option.set_item_disabled(1, not pending_cup and garage_car_ids().is_empty())
	_garage_option.tooltip_text = "Save a profile to use Garage" if _garage_option.is_item_disabled(1) else ""
	_garage_option.select(1 if _cup_garage_mode == "garage" else 0)
	_availability.visible = _cup_mode
	_transfer_option.clear()
	for slot in range(PlayerRoster.MAX_PLAYERS):
		var device: PlayerRoster.Device = roster.device_at(slot)
		if device == null:
			var empty := PanelContainer.new()
			var label := Label.new()
			label.text = "Slot %d: empty" % [slot + 1] if pending_cup else "Slot %d: press A / Enter to join" % [slot + 1]
			empty.add_child(label)
			_slots_box.add_child(empty)
			continue
		if pending_cup and active_cup.controller_for("cup.slot.%d" % slot) != "human":
			var retired_panel := PanelContainer.new()
			var retired_label := Label.new()
			retired_label.text = "Slot %d: Classic AI (withdrawn)" % [slot + 1]
			retired_panel.add_child(retired_label)
			_slots_box.add_child(retired_panel)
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
			var label := _car_name(car_id)
			if _cup_mode and _cup_garage_mode == "garage":
				var saved: Dictionary = model._displayed_loadout(car_id)
				var levels: Dictionary = saved["levels"]
				label += "  E%d T%d C%d · Paint %d" % [levels.engine, levels.tires, levels.chassis, int(saved["paint_index"]) + 1]
			else:
				label += " (stock loaner)"
			car.add_item(label)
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
		leave_button.visible = not pending_cup
		leave_button.set_meta("lobby_action", {"kind": "leave", "slot": slot})
		leave_button.pressed.connect(_on_leave_pressed.bind(slot))
		actions.add_child(leave_button)
		_transfer_option.add_item("Slot %d" % [slot + 1])
		_transfer_option.set_item_metadata(_transfer_option.item_count - 1, slot)
		if slot == roster.host_slot():
			_transfer_option.select(_transfer_option.item_count - 1)
	_transfer_option.disabled = not host_controls
	_start_button.disabled = not model._ready_to_start() or (_cup_mode and not pending_cup and roster.player_count() < 2)
	_start_button.text = "Next cup round" if pending_cup else ("Start cup" if _cup_mode else "Confirm lineup")
	_status.text = "%d/4 joined. %s. No unlocks or Career rewards." % [roster.player_count(), "Local Cup Garage uses saved upgrades and paint" if _cup_garage_mode == "garage" else ("Local Cup Stock loaners 0/0/0" if _cup_mode else "Exhibition stock loaners 0/0/0")]
	if _cup_mode:
		_status.text += " Classic Only. All four cups available."
	if pending_cup:
		_status.text += " Round %d of %d. Next course %s." % [int(cup_event["round"]) + 1, active_cup.snapshot()["schedule"].size(), _course_option.get_item_text(_course_option.selected)]
	elif active_cup != null:
		_status.text += " Cup complete."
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
		if _has_pending_cup():
			var participant := "cup.slot.%d" % slot
			if active_cup.controller_for(participant) != "human":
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
	if control in [_course_option, _cup_option, _garage_option, _exhibition_button, _cup_button, _transfer_option, _start_button, _back_button]:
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
	if String(Input.get_joy_guid(index)) != p_device.guid:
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
		if not focus.is_item_disabled(selected):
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
			return String(entry["display_name"])
	return car_id


func _on_car_selected(index: int, slot: int) -> void:
	if model == null or index < 0:
		return
	var result: Dictionary = model.select_car(slot, String(model.car_ids()[index]))
	_notice.text = result["message"]


func _on_garage_selected(index: int) -> void:
	if model == null or index < 0:
		return
	var host: int = model.router.roster().host_slot()
	var result: Dictionary = model.select_garage_mode(host, String(_garage_option.get_item_metadata(index)))
	_refresh()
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
	if _cup_mode and active_cup != null and active_cup.is_complete():
		reset_cup()
	var result: Dictionary = model.build_config()
	if not result["ok"]:
		notice = result["message"]
		_notice.text = notice
		return
	var config: LocalRaceConfig = model.validated_config()
	if _cup_mode:
		config = model.cup_config
		notice = "Starting Classic Only Local Cup round %d." % (int(model.cup_event["round"]) + 1)
	else:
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
	if _cup_mode:
		race.local_cup_context = {"session": active_cup, "controls": cup_controls, "event": cup_event}
	var result := get_tree().change_scene_to_node(race)
	if result != OK:
		race.free()
		_race_pending = false
		notice = "Could not start the local race. " + error_string(result)
		_notice.text = notice
		_refresh()
