class_name MainMenuPlaceholder
extends Control
## Main menu with the kinematic race graybox and graybox practice entry.

const GAME_SCENE_PATH := "res://scenes/game.tscn"
const RACE_SCENE_PATH := "res://scenes/race.tscn"
const JOIN_SCENE_PATH := "res://scenes/join.tscn"
const LICENSES_SCENE_PATH := "res://scenes/licenses.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const PROFILE_PATH := "user://roadstorm-profile.json"
const BACKUP_PATH := "user://roadstorm-profile.json.bak"
const DEFAULT_NAME := "Racer One"
const DEFAULT_MUSIC := 0.75
const DEFAULT_EFFECTS := 0.5

@onready var _practice_button: Button = %PracticeButton
@onready var _race_graybox_button: Button = %RaceGrayboxButton
@onready var _join_button: Button = %JoinButton
@onready var _tutorial_button: Button = %TutorialButton
@onready var _licenses_button: Button = %LicensesButton
@onready var _quit_button: Button = %QuitButton
@onready var _name_edit: LineEdit = %DisplayName
@onready var _music_slider: HSlider = %MusicVolume
@onready var _effects_slider: HSlider = %EffectsVolume
@onready var _units_option: OptionButton = %Units
@onready var _save_button: Button = %SaveButton
@onready var _profile_status: Label = %ProfileStatus

# Test seams keep all production I/O in ProfileStore while allowing an isolated
# real-filesystem destination and deliberate write failure in the headless lab.
var _primary_path := PROFILE_PATH
var _backup_path := BACKUP_PATH
var _filesystem: Variant
var _store := ProfileStore.new()
var _profile: Dictionary = {}
var _has_valid_profile := false
var _recovered_primary := false
var _profile_load_refused := false


func _ready() -> void:
	# The committed polygon font intentionally has a small glyph inventory.
	# Missing glyphs must never silently switch to an unrelated system font.
	var font := FlowSceneScript.font() as FontFile
	if font != null:
		font.allow_system_fallback = false
	_units_option.add_item("Metric")
	_units_option.add_item("Imperial")
	_apply_profile(_default_profile())
	_publish_profile_snapshot(false)
	_load_profile()
	_race_graybox_button.pressed.connect(_on_race_graybox_pressed)
	_practice_button.pressed.connect(_on_practice_pressed)
	_join_button.pressed.connect(_on_join_pressed)
	_tutorial_button.pressed.connect(_on_tutorial_pressed)
	_licenses_button.pressed.connect(_on_licenses_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_save_button.pressed.connect(_on_save_pressed)


func _default_profile() -> Dictionary:
	return {
		"schema_version": ProfileStore.SCHEMA_VERSION,
		"profile_id": "player_one",
		"display_name": DEFAULT_NAME,
		"generation": 1,
		"settings": {"music_volume": DEFAULT_MUSIC, "effects_volume": DEFAULT_EFFECTS, "units": "metric"},
		"progress": {"races_completed": 0, "wins": 0, "best_lap_ms": 0},
	}


func _load_profile() -> void:
	var result := _store.load(_primary_path, _backup_path, _filesystem)
	_profile_load_refused = false
	if result.ok:
		_has_valid_profile = true
		_recovered_primary = result.recovered
		_apply_profile(result.profile)
		_publish_profile_snapshot(true)
		if result.recovered:
			_profile_status.text = "Primary profile unavailable. Loaded backup generation %d. Save to repair it." % int(result.profile["generation"])
		else:
			_profile_status.text = "Loaded profile generation %d." % int(result.profile["generation"])
	elif result.code == ProfileStore.NOT_FOUND:
		_profile_status.text = "No saved profile yet. Defaults shown; Save to create one."
	else:
		_profile_load_refused = true
		_publish_profile_snapshot(false)
		# Defaults (or the last successfully loaded/saved values) stay in the
		# controls. A corrupt primary is never silently overwritten.
		_profile_status.text = "Profile refused: %s. Last usable values kept; fix or remove the corrupt profile before saving." % result.message


func _publish_profile_snapshot(valid: bool) -> void:
	FlowSceneScript.profile_snapshot = _profile.duplicate(true)
	FlowSceneScript.has_valid_profile = valid


func _apply_profile(profile: Dictionary) -> void:
	_profile = profile.duplicate(true)
	_name_edit.text = str(profile["display_name"])
	_music_slider.set_value_no_signal(float(profile["settings"]["music_volume"]))
	_effects_slider.set_value_no_signal(float(profile["settings"]["effects_volume"]))
	_units_option.select(0 if profile["settings"]["units"] == "metric" else 1)


func _on_save_pressed() -> void:
	var candidate := _profile.duplicate(true)
	candidate["display_name"] = _name_edit.text
	candidate["generation"] = int(_profile["generation"]) + 1 if _has_valid_profile else 1
	candidate["settings"] = {
		"music_volume": _music_slider.value,
		"effects_volume": _effects_slider.value,
		"units": _units_option.get_item_text(_units_option.selected).to_lower(),
	}
	var checked := ProfileStore.serialize_profile(candidate)
	if not checked.ok:
		_profile_status.text = "Settings not saved: %s. Use a 1-32 character name without surrounding whitespace or control characters." % checked.message
		return
	# Save is the explicit recovery acceptance after the disclosed warning.
	var result := _store.save(checked.profile, _primary_path, _backup_path, _filesystem, _recovered_primary)
	if not result.ok:
		_profile_status.text = "Profile not saved: %s. Previous profile preserved; fix the problem and try again." % result.message
		return
	_has_valid_profile = true
	_recovered_primary = false
	_profile_load_refused = false
	_apply_profile(result.profile)
	_publish_profile_snapshot(true)
	_profile_status.text = "Profile saved. Generation %d." % int(result.profile["generation"])


func _on_join_pressed() -> void:
	if _profile_load_refused:
		_profile_status.text = "Join refused: no valid profile. Fix or remove the corrupt profile first."
		return
	var decision := FlowSceneScript.ensure_flow().apply_event(GameFlow.Event.JOIN)
	if not decision.ok:
		_profile_status.text = "Refused: " + String(decision.error)
		return
	get_tree().change_scene_to_file(JOIN_SCENE_PATH)


func _on_race_graybox_pressed() -> void:
	# RaceWorld owns its return-to-menu transition. This entry is a kinematic
	# graybox and deliberately does not write progress or change profile state.
	get_tree().change_scene_to_file(RACE_SCENE_PATH)


func _on_practice_pressed() -> void:
	# Practice and Tutorial share Join -> Select; readiness explicitly starts
	# DriveLab. Tutorial only enables optional prompts inside that same run.
	FlowSceneScript.tutorial_enabled = false
	_on_join_pressed()


func _on_tutorial_pressed() -> void:
	FlowSceneScript.tutorial_enabled = true
	_on_join_pressed()


func _on_licenses_pressed() -> void:
	# Profile ownership and Practice/Tutorial state are untouched.
	get_tree().change_scene_to_file(LICENSES_SCENE_PATH)


func _on_quit_pressed() -> void:
	get_tree().quit()
