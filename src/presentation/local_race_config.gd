class_name LocalRaceConfig
extends RefCounted
## Immutable-by-convention, validated handoff from the local lobby to J47/J52.
##
## This value describes humans and stock loaners only. It does not start a race,
## mutate a profile, reserve progression rewards or claim RaceWorld support.
## Every identifier is an explicit catalog string, never a dropdown index.

const SCHEMA := "roadstorm.local_race_config.v1"
const MAX_PLAYERS := 4
const COURSE_IDS: Array[String] = [
	"course.riviera_run", "course.alpine_switchback", "course.emerald_rally",
	"course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale",
]
const SETTINGS_KEYS := ["stability_assist", "auto_accelerate", "steering_smoothing", "camera_mode", "fov_deg", "hud_scale"]
const SLOT_KEYS := [
	"slot", "device_id", "device_kind", "device_index", "device_guid", "device_name",
	"car_id", "car_revision", "ready", "settings", "binding_preset", "control_preference",
]

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var config: LocalRaceConfig


static func validate(p_value: Variant) -> Result:
	var result := Result.new()
	if not p_value is Dictionary:
		return _fail(result, "invalid_type", "local race config must be a dictionary")
	var value: Dictionary = p_value
	var expected := ["schema", "course_id", "course_revision", "host_slot", "players", "stock_loaners", "career_rewards"]
	if value.size() != expected.size():
		return _fail(result, "invalid_shape", "local race config fields do not match v1")
	for key in expected:
		if not value.has(key):
			return _fail(result, "invalid_shape", "missing field: " + key)
	if value["schema"] != SCHEMA:
		return _fail(result, "invalid_schema", "unsupported local race config schema")
	if not value["course_id"] is String or not COURSE_IDS.has(value["course_id"]):
		return _fail(result, "invalid_course", "course_id is not a catalog course")
	if not _text(value["course_revision"], 64):
		return _fail(result, "invalid_revision", "course_revision must be bounded printable text")
	if value["stock_loaners"] != true or value["career_rewards"] != false:
		return _fail(result, "invalid_rewards", "local lobby permits stock loaners and no career rewards only")
	var players: Variant = value["players"]
	if not players is Array or players.is_empty() or players.size() > MAX_PLAYERS:
		return _fail(result, "invalid_players", "one to four joined players are required")
	var slots := {}
	var devices := {}
	var players_copy: Array = players
	for player: Variant in players_copy:
		if not player is Dictionary or not _exact_keys(player, SLOT_KEYS):
			return _fail(result, "invalid_player", "player fields do not match v1")
		var slot := _integer(player["slot"], 0, MAX_PLAYERS - 1)
		if slot < 0 or slots.has(slot):
			return _fail(result, "invalid_slot", "player slots must be unique and in 0..3")
		slots[slot] = true
		if not _text(player["device_id"], 96) or not player["device_id"] is String:
			return _fail(result, "invalid_device", "device_id must be bounded text")
		if devices.has(player["device_id"]):
			return _fail(result, "duplicate_device", "a device may own only one slot")
		devices[player["device_id"]] = true
		if player["device_kind"] not in ["keyboard", "gamepad"]:
			return _fail(result, "invalid_device", "device_kind must be keyboard or gamepad")
		var index := _integer(player["device_index"], 0, PlayerRoster.MAX_GAMEPADS - 1)
		if index < 0:
			return _fail(result, "invalid_device", "device_index is outside the supported range")
		if player["device_kind"] == "keyboard":
			if index != 0 or player["device_id"] != "keyboard" or player["device_guid"] != "":
				return _fail(result, "invalid_device", "keyboard identity must be keyboard/0/empty GUID")
		elif player["device_id"] != "gamepad:%d" % index:
			return _fail(result, "invalid_device", "gamepad device_id must match its index")
		if not _text(player["device_guid"], PlayerRoster.MAX_GUID_LENGTH, false) or not _text(player["device_name"], PlayerRoster.MAX_DEVICE_NAME_LENGTH, false):
			return _fail(result, "invalid_device", "device fingerprint text is invalid")
		if not player["car_id"] is String or not ProfileSchemaV2.CAR_IDS.has(player["car_id"]):
			return _fail(result, "invalid_car", "car_id is not in the twelve-car catalog")
		if not _text(player["car_revision"], 64):
			return _fail(result, "invalid_revision", "car_revision must be bounded printable text")
		if player["ready"] != true:
			return _fail(result, "not_ready", "every joined slot must be explicitly ready")
		if not _valid_settings(player["settings"]):
			return _fail(result, "invalid_settings", "slot settings are invalid")
		if not _valid_preset(player):
			return _fail(result, "invalid_preset", "binding preset does not match the device")
		if not _valid_preference(player["control_preference"]):
			return _fail(result, "invalid_preference", "control preference is invalid")
	var host := _integer(value["host_slot"], 0, MAX_PLAYERS - 1)
	if host < 0 or not slots.has(host):
		return _fail(result, "invalid_host", "host must name a joined slot")
	result.ok = true
	result.config = LocalRaceConfig.new()
	result.config.course_id = value["course_id"]
	result.config.course_revision = value["course_revision"]
	result.config.host_slot = host
	result.config.players.assign(players_copy.duplicate(true))
	return result

var course_id := ""
var course_revision := ""
var host_slot := PlayerRoster.NO_HOST
var players: Array = []


func to_dictionary() -> Dictionary:
	return {
		"schema": SCHEMA, "course_id": course_id,
		"course_revision": course_revision, "host_slot": host_slot,
		"players": players.duplicate(true), "stock_loaners": true, "career_rewards": false,
	}


func car_id_for_slot(p_slot: int) -> String:
	for player in players:
		if int(player["slot"]) == p_slot:
			return String(player["car_id"])
	return ""


static func _valid_settings(value: Variant) -> bool:
	if not value is Dictionary or not _exact_keys(value, SETTINGS_KEYS):
		return false
	if value["stability_assist"] not in PlayerRoster.STABILITY_LEVELS or value["camera_mode"] not in PlayerRoster.CAMERA_MODES or not value["auto_accelerate"] is bool:
		return false
	if not _number(value["steering_smoothing"], 0.0, 1.0) or not _number(value["fov_deg"], PlayerRoster.MIN_FOV_DEG, PlayerRoster.MAX_FOV_DEG) or not _number(value["hud_scale"], PlayerRoster.MIN_HUD_SCALE, PlayerRoster.MAX_HUD_SCALE):
		return false
	return true


static func _valid_preset(player: Dictionary) -> bool:
	var preset: Variant = player["binding_preset"]
	if not preset is Dictionary or not _exact_keys(preset, ["schema", "device_kind", "bindings", "deadzone", "sensitivity"]):
		return false
	if preset["schema"] != BindingPreset.SCHEMA or preset["device_kind"] != player["device_kind"]:
		return false
	if not preset["bindings"] is Dictionary or not _number(preset["deadzone"], 0.0, 1.0, false):
		return false
	var kind := PlayerRoster.Device.DeviceKind.KEYBOARD if player["device_kind"] == "keyboard" else PlayerRoster.Device.DeviceKind.GAMEPAD
	return BindingPreset.from_bindings(kind, preset["bindings"], float(preset["deadzone"]), float(preset["sensitivity"])) != null


static func _valid_preference(value: Variant) -> bool:
	if not value is Dictionary or not _exact_keys(value, ["mapping_id", "deadzone"]):
		return false
	if not _text(value["mapping_id"], 32):
		return false
	var id := String(value["mapping_id"])
	if id in PlayerRoster.BUILTIN_MAPPING_IDS:
		return _number(value["deadzone"], 0.0, 1.0, false)
	if not id.begins_with("remap_") or not id.trim_prefix("remap_").is_valid_int():
		return false
	var index := id.trim_prefix("remap_").to_int()
	return index >= 0 and index < PlayerRoster.MAX_REMAPS and _number(value["deadzone"], 0.0, 1.0, false)


static func _exact_keys(value: Dictionary, keys: Array) -> bool:
	if value.size() != keys.size():
		return false
	for key in keys:
		if not value.has(key):
			return false
	return true


static func _integer(value: Variant, low: int, high: int) -> int:
	if not value is int or value < low or value > high:
		return -1
	return value


static func _text(value: Variant, maximum: int, nonempty := true) -> bool:
	if not value is String or value.length() > maximum or (nonempty and value.is_empty()):
		return false
	for index in value.length():
		var code: int = value.unicode_at(index)
		if code < 32 or code == 127:
			return false
	return true


static func _number(value: Variant, low: float, high: float, high_inclusive := true) -> bool:
	if not (value is int or value is float) or not is_finite(value) or value < low:
		return false
	return value <= high if high_inclusive else value < high


static func _fail(result: Result, code: String, message: String) -> Result:
	result.code = code
	result.message = message
	return result
