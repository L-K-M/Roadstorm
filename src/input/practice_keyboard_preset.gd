class_name PracticeKeyboardPreset
extends RefCounted

const ProfileSchema := preload("res://src/save/profile_schema_v2.gd")
const BindingPresetScript := preload("res://src/input/binding_preset.gd")
const PlayerRosterScript := preload("res://src/input/player_roster.gd")
const ControlPresetsScript := preload("res://src/input/control_presets.gd")

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var preset: BindingPreset = null
	var used_default := false


static func from_profile_snapshot(p_snapshot: Dictionary, p_has_valid_profile: bool) -> Result:
	var defaults := BindingPresetScript.keyboard_default()
	if p_snapshot.is_empty():
		if p_has_valid_profile:
			return _failure("invalid_profile", "FlowScene marks an empty profile snapshot as valid.")
		return _default(defaults, "missing_snapshot", "FlowScene profile snapshot is missing; using default keyboard bindings.")
	if not p_has_valid_profile:
		return _default(defaults, "unvalidated_snapshot", "FlowScene profile snapshot is not a validated saved profile; using default keyboard bindings.")
	var checked := ProfileSchema.validate(p_snapshot)
	if not checked.ok:
		return _failure("invalid_profile", "FlowScene profile snapshot is invalid: " + checked.message)
	var presets: Variant = checked.profile["control_presets"]
	if not presets is Dictionary:
		return _failure("invalid_profile", "FlowScene profile snapshot has no control-preset dictionary.")
	var keyboard := PlayerRosterScript.Device.keyboard()
	var fingerprint := "device:%s:%s" % [keyboard.id(), keyboard.guid]
	if not presets.has(fingerprint):
		return _default(defaults, "missing_preset", "No saved keyboard preset exists; using default keyboard bindings.")
	var stored: Variant = presets[fingerprint]
	if not stored is Dictionary or stored.size() != 5:
		return _failure("invalid_preset", "Stored keyboard preset has an invalid shape.")
	for key in ["schema", "device_kind", "bindings", "deadzone", "sensitivity"]:
		if not stored.has(key):
			return _failure("invalid_preset", "Stored keyboard preset is missing " + key + ".")
	if stored["schema"] != BindingPresetScript.SCHEMA or stored["device_kind"] != "keyboard":
		return _failure("invalid_preset", "Stored keyboard preset has the wrong schema or device kind.")
	var preset := BindingPresetScript.from_bindings(
		PlayerRosterScript.Device.DeviceKind.KEYBOARD,
		stored["bindings"], float(stored["deadzone"]), float(stored["sensitivity"])
	)
	if preset == null or not has_usable_keys(preset):
		return _failure("invalid_preset", "Stored keyboard preset contains an invalid or unidentified key.")
	var result := Result.new()
	result.ok = true
	result.code = "profile"
	result.message = "Using the saved keyboard preset."
	result.preset = preset
	return result


## KEY_NONE cannot be pressed and may describe an unidentified event. The
## rule is the one solo races and lobby seats apply (ControlPresets), so the
## tutorial refuses exactly the stored keys they refuse.
static func has_usable_keys(preset: BindingPreset) -> bool:
	return ControlPresetsScript.unpressable_reason(preset).is_empty()


static func _default(p_preset: BindingPreset, p_code: String, p_message: String) -> Result:
	var result := Result.new()
	result.ok = true
	result.code = p_code
	result.message = p_message
	result.preset = p_preset
	result.used_default = true
	return result


static func _failure(p_code: String, p_message: String) -> Result:
	var result := Result.new()
	result.code = p_code
	result.message = p_message
	return result
