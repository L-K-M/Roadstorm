class_name MainMenuPlaceholder
extends Control
## Main menu with the kinematic race graybox and graybox practice entry.

const GAME_SCENE_PATH := "res://scenes/game.tscn"
const RACE_SCENE_PATH := "res://scenes/race.tscn"
const JOIN_SCENE_PATH := "res://scenes/join.tscn"
const LOBBY_SCENE_PATH := "res://scenes/lobby.tscn"
const LICENSES_SCENE_PATH := "res://scenes/licenses.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const ProfileSessionScript := preload("res://src/save/profile_session.gd")
const GaragePanelScript := preload("res://src/boot/garage_panel.gd")
const ControlsPanelScript := preload("res://src/boot/controls_panel.gd")
const ControlPresetsScript := preload("res://src/input/control_presets.gd")
const SoloRaceBindingsScript := preload("res://src/input/solo_race_bindings.gd")
const PracticeKeyboardPresetScript := preload("res://src/input/practice_keyboard_preset.gd")
## What a solo RaceWorld opens: the event alone, or Practice with the tutorial.
enum SoloSession { EVENT, TUTORIAL }
## Solo race modes as the menu names them in refusals.
const MODE_TITLES := {
	"quick_race": "Quick Race", "time_attack": "Time Attack", "arcade_rush": "Arcade Rush",
	"practice": "Practice", "career": "Career",
}
const Recovery := preload("res://src/save/snapshot_recovery.gd")
const PROFILE_PATH := "user://roadstorm-profile.json"
const BACKUP_PATH := "user://roadstorm-profile.json.bak"
const DEFAULT_NAME := "Racer One"
const PROFILE_SLOT_IDS := ["guest", "player_one", "local_profile_two", "local_profile_three", "local_profile_four"]
const PROFILE_SLOT_NAMES := ["Guest (read-only)", "Slot 1", "Slot 2", "Slot 3", "Slot 4"]
const MusicLoop := preload("res://src/audio/music_loop.gd")
const MENU_THEME_PATH := "res://assets/audio/menu_candidate.wav"
const DEFAULT_MUSIC := 0.75
const DEFAULT_EFFECTS := 0.5
const CATALOG_PATH := "res://content/courses/catalog.json"
const DEFAULT_COURSE_ID := "course.riviera_run"
const CAR_CATALOG_PATH := "res://content/cars/catalog.json"
const DEFAULT_CAR_ID := "car.sparrow"
const CareerLaunch := preload("res://src/progression/career_launch.gd")
const CareerCup := preload("res://src/progression/career_cup.gd")
const CupCatalog := preload("res://src/progression/cup_catalog.gd")
## An unsaved race result blocks every saved-profile event and profile write
## until it is saved or explicitly discarded here. Guest, Practice and local
## play never write a profile and stay available.
const PendingResults := preload("res://src/save/pending_result_store.gd")
const PENDING_MODE_NAMES := {"quick_race": "Quick Race", "career": "Career", "time_attack": "Time Attack", "arcade_rush": "Arcade Rush"}
const PENDING_DISCARD_TEXT := "Discard Result"
const PENDING_DISCARD_CONFIRM_TEXT := "Confirm Discard (cannot be undone)"
const QUIT_TEXT := "Quit"
const PENDING_QUIT_CONFIRM_TEXT := "Quit and Lose Unsaved Result"
const MENU_BODY_SCREEN_PX := 12.0
const MENU_BUTTON_SCREEN_PX := 21.0
const MENU_ACTION_SCREEN_PX := 18.0
## Accent for the primary menu action (Quick Race): the amber the race HUD
## already uses for the drift-entry cue, so the menu shares the game's palette.
const ACCENT_COLOR := Color(0.96, 0.62, 0.04, 1.0)
const ACCENT_HOVER_COLOR := Color(1.0, 0.72, 0.18, 1.0)
const ACCENT_PRESSED_COLOR := Color(0.78, 0.48, 0.02, 1.0)
const ACCENT_TEXT_COLOR := Color(0.09, 0.06, 0.02, 1.0)
const PENDING_REFUSAL := "%s refused: an unsaved race result is pending. Retry Save, Export Result or Discard Result first."

@onready var _profile_slot: OptionButton = %ProfileSlot
@onready var _practice_button: Button = %PracticeButton
@onready var _race_graybox_button: Button = %RaceGrayboxButton
@onready var _time_attack_button: Button = %TimeAttackButton
@onready var _arcade_rush_button: Button = %ArcadeRushButton
@onready var _quick_race_laps: OptionButton = %QuickRaceLaps
@onready var _quick_race_difficulty: OptionButton = %QuickRaceDifficulty
@onready var _credits: Label = %Credits
@onready var _join_button: Button = %JoinButton
@onready var _tutorial_button: Button = %TutorialButton
@onready var _licenses_button: Button = %LicensesButton
@onready var _quit_button: Button = %QuitButton
@onready var _name_edit: LineEdit = %DisplayName
@onready var _music_slider: HSlider = %MusicVolume
@onready var _effects_slider: HSlider = %EffectsVolume
@onready var _units_option: OptionButton = %Units
@onready var _course_option: OptionButton = %Course
@onready var _course_status: Label = %CourseStatus
@onready var _car_option: OptionButton = %Car
@onready var _car_status: Label = %CarStatus
@onready var _save_button: Button = %SaveButton
@onready var _garage_button: Button = %GarageButton
@onready var _profile_status: Label = %ProfileStatus

# Test seams keep all production I/O in ProfileStore while allowing an isolated
# real-filesystem destination and deliberate write failure in the headless lab.
var _primary_path := PROFILE_PATH
var _backup_path := BACKUP_PATH
var _filesystem: Variant
var _session: ProfileSession
var _profile_write_refused := false
var _conflict_choices: OptionButton
var _resolve_button: Button
var _reload_button: Button
var _profile: Dictionary = {}
var _solo_configuration: OptionButton
var _configuration_status: Label
var _has_valid_profile := false
var _recovered_primary := false
var _profile_load_refused := false
var _quarantine_offered := false
var _course_catalog: Array = []
var _course_catalog_error := ""
var _car_catalog: Array = []
var _car_catalog_error := ""
# Solo Career panel, built in code so the committed menu scene stays intact.
var _career_box: VBoxContainer
var _career_cup: OptionButton
var _career_status: Label
var _career_button: Button
var _career_replay_pending := ""
var _career_note: Label
var _cup_catalog: Dictionary = {}
var _cup_catalog_error := ""
var _career_refusal := ""
var _garage_panel: GaragePanel
var _garage_open := false
var _controls_button: Button
var _controls_panel: ControlsPanel
var _selected_slot := 1
var _guest := false
var _pending_slot := -1
var _profile_paths_are_test_seam := false
var _menu_music: AudioStreamPlayer
var _pending_box: VBoxContainer
var _pending_status: Label
var _pending_retry: Button
var _pending_export: Button
var _pending_discard: Button
## Candidate digest armed by the first Discard press; any other action disarms.
var _pending_discard_armed := ""
## Digest of the pending result a first Quit press warned about; a second
## press on the same result quits.
var _quit_armed_digest := ""
var _menu_font_sizes: Dictionary = {}
var _menu_button_minima: Dictionary = {}


func _ready() -> void:
	# The committed polygon font intentionally has a small glyph inventory.
	# Missing glyphs must never silently switch to an unrelated system font.
	var font := FlowSceneScript.font() as FontFile
	if font != null:
		font.allow_system_fallback = false
	_units_option.add_item("Metric")
	_units_option.add_item("Imperial")
	for laps: int in EventConfig.LAP_OPTIONS:
		_quick_race_laps.add_item("1 lap" if laps == 1 else "%d laps" % laps, laps)
	for difficulty: String in EventConfig.DIFFICULTIES:
		_quick_race_difficulty.add_item(difficulty.capitalize())
	_load_course_catalog()
	_load_car_catalog()
	for index in PROFILE_SLOT_NAMES.size():
		_profile_slot.add_item(PROFILE_SLOT_NAMES[index], index)
	_profile_slot.item_selected.connect(_on_profile_slot_selected)
	_profile_paths_are_test_seam = _primary_path != PROFILE_PATH or _backup_path != BACKUP_PATH
	_selected_slot = FlowSceneScript.selected_profile_slot if FlowSceneScript.selected_profile_slot is int else 1
	if _selected_slot < 0 or _selected_slot >= PROFILE_SLOT_IDS.size():
		_selected_slot = 1
	_profile_slot.select(_selected_slot)
	_apply_profile(_default_profile())
	_publish_profile_snapshot(false)
	_build_recovery_controls()
	_build_pending_controls()
	_build_career_controls()
	_build_solo_configuration_controls()
	_build_garage_controls()
	_build_controls_panel()
	_select_profile_slot(_selected_slot)
	_car_option.item_selected.connect(func(_index: int) -> void: _refresh_garage())
	_garage_button.pressed.connect(_toggle_garage)
	_race_graybox_button.pressed.connect(_on_race_graybox_pressed)
	_time_attack_button.pressed.connect(_on_time_attack_pressed)
	_arcade_rush_button.pressed.connect(_on_arcade_rush_pressed)
	_join_button.text = "Practice"
	_join_button.pressed.connect(_on_practice_pressed)
	_practice_button.text = "Local Multiplayer Lobby"
	_practice_button.pressed.connect(_on_local_lobby_pressed)
	_tutorial_button.pressed.connect(_on_tutorial_pressed)
	_licenses_button.pressed.connect(_on_licenses_pressed)
	_quit_button.pressed.connect(_on_quit_pressed)
	_save_button.pressed.connect(_on_save_pressed)
	_profile_slot.grab_focus()
	_start_menu_music()
	_apply_menu_branding()
	_prepare_responsive_layout()
	# Stable ready marker, printed last so it proves _ready completed. The boot
	# smoke wrapper and the exported-package launch probe require this exact line.
	print("[menu] main menu ready")


## Gives the primary action (Quick Race) the accent fill and writes the build
## version into the quiet footer; every other control keeps the default theme.
func _apply_menu_branding() -> void:
	var accent := StyleBoxFlat.new()
	accent.bg_color = ACCENT_COLOR
	accent.set_corner_radius_all(4)
	accent.content_margin_left = 8
	accent.content_margin_right = 8
	accent.content_margin_top = 4
	accent.content_margin_bottom = 4
	var hover := accent.duplicate() as StyleBoxFlat
	hover.bg_color = ACCENT_HOVER_COLOR
	var pressed := accent.duplicate() as StyleBoxFlat
	pressed.bg_color = ACCENT_PRESSED_COLOR
	var disabled := accent.duplicate() as StyleBoxFlat
	disabled.bg_color = Color(0.45, 0.36, 0.22, 0.55)
	var focus := StyleBoxFlat.new()
	focus.bg_color = Color(0, 0, 0, 0)
	focus.border_color = ACCENT_HOVER_COLOR
	focus.set_border_width_all(2)
	focus.set_corner_radius_all(4)
	_race_graybox_button.add_theme_stylebox_override("normal", accent)
	_race_graybox_button.add_theme_stylebox_override("hover", hover)
	_race_graybox_button.add_theme_stylebox_override("pressed", pressed)
	_race_graybox_button.add_theme_stylebox_override("disabled", disabled)
	_race_graybox_button.add_theme_stylebox_override("focus", focus)
	_race_graybox_button.add_theme_color_override("font_color", ACCENT_TEXT_COLOR)
	_race_graybox_button.add_theme_color_override("font_hover_color", ACCENT_TEXT_COLOR)
	_race_graybox_button.add_theme_color_override("font_pressed_color", ACCENT_TEXT_COLOR)
	_race_graybox_button.add_theme_color_override("font_disabled_color", Color(0.09, 0.06, 0.02, 0.7))
	var footer := $Background/VersionFooter as Label
	footer.text = "v%s" % str(ProjectSettings.get_setting("application/config/version", ""))


func _prepare_responsive_layout() -> void:
	var panel := $Center/Panel as VBoxContainer
	panel.theme = theme.duplicate() as Theme
	# Keep the desktop sizes so resizing back restores the authored layout.
	for label: Label in panel.find_children("*", "Label", true, false):
		if not _garage_panel.is_ancestor_of(label) and label.has_theme_font_size_override("font_size"):
			_menu_font_sizes[label] = label.get_theme_font_size("font_size")
	for button: BaseButton in panel.find_children("*", "BaseButton", true, false):
		if not _garage_panel.is_ancestor_of(button):
			_menu_button_minima[button] = button.custom_minimum_size
	get_window().size_changed.connect(_update_menu_layout, CONNECT_DEFERRED)
	resized.connect(_center_visible_menu, CONNECT_DEFERRED)
	panel.minimum_size_changed.connect(_center_visible_menu, CONNECT_DEFERRED)
	_update_menu_layout.call_deferred()


func _update_menu_layout() -> void:
	if not is_inside_tree():
		return
	var canvas_scale := get_viewport().get_stretch_transform().get_scale()
	var scale_factor := minf(canvas_scale.x, canvas_scale.y)
	if scale_factor <= 0.0:
		return
	var panel := $Center/Panel as VBoxContainer
	var compact := 16.0 * scale_factor < MENU_BODY_SCREEN_PX
	var minimum_font := ceili(MENU_BODY_SCREEN_PX / scale_factor) if compact else 0
	panel.theme.default_font_size = maxi(16, minimum_font)
	var width := minf(880.0 / scale_factor, 0.84 * get_viewport_rect().size.x) if compact else 640.0
	panel.custom_minimum_size.x = width
	for label: Label in _menu_font_sizes:
		label.add_theme_font_size_override("font_size", maxi(_menu_font_sizes[label], minimum_font))
	for button: BaseButton in _menu_button_minima:
		var base: Vector2 = _menu_button_minima[button]
		var is_menu_action := button.get_parent() == panel and button != _save_button
		var target := MENU_ACTION_SCREEN_PX if is_menu_action else MENU_BUTTON_SCREEN_PX
		var width_floor := minf(216.0 / scale_factor, width) if compact and is_menu_action else 0.0
		var height_floor := target / scale_factor if compact else 0.0
		button.custom_minimum_size = Vector2(maxf(base.x, width_floor), maxf(base.y, height_floor))
	_center_visible_menu()


func _center_visible_menu() -> void:
	if not is_inside_tree():
		return
	var center := $Center as ScrollContainer
	var panel := $Center/Panel as VBoxContainer
	var needed := panel.get_combined_minimum_size()
	if needed.y > size.y:
		needed.x += center.get_v_scroll_bar().get_combined_minimum_size().x
	center.size = needed.min(size)
	center.position = ((size - center.size) * 0.5).floor()
	if needed.y > size.y:
		var focus := get_viewport().gui_get_focus_owner()
		if focus != null and panel.is_ancestor_of(focus):
			center.ensure_control_visible(focus)


func _start_menu_music() -> void:
	var stream := MusicLoop.from_wav(MENU_THEME_PATH)
	if stream == null:
		push_warning("Menu theme has no decodable audio")
		return
	_menu_music = AudioStreamPlayer.new()
	_menu_music.name = "MenuTheme"
	_menu_music.stream = stream
	add_child(_menu_music)
	_music_slider.value_changed.connect(_update_menu_music)
	_update_menu_music(_music_slider.value)
	if AudioServer.get_driver_name() != "Dummy":
		_menu_music.play()


func _update_menu_music(volume: float) -> void:
	if _menu_music != null:
		_menu_music.volume_db = MusicLoop.volume_db(volume)


func _notification(what: int) -> void:
	if _menu_music == null:
		return
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		_menu_music.stream_paused = true
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		_menu_music.stream_paused = false


func _exit_tree() -> void:
	if _menu_music != null:
		_menu_music.stop()
		_menu_music.stream = null


func _on_local_lobby_pressed() -> void:
	if _profile_write_refused and not _guest:
		_profile_status.text = "Local lobby refused: profile is read-only. Resolve or reload the profile first."
		return
	if _profile_load_refused:
		_profile_status.text = "Local lobby refused: no valid profile. Restore a backup or use the quarantine/create flow."
		return
	# A seat whose saved controls cannot be used could not join.
	var unusable := ControlPresetsScript.unusable_entries(_profile)
	if not unusable.is_empty():
		_refuse_for_controls("Local lobby", unusable[0].message)
		return
	if not _has_valid_profile:
		var checked := ProfileStore.serialize_profile(_profile)
		if not checked.ok:
			_profile_status.text = "Local lobby refused: " + checked.message
			return
		FlowSceneScript.profile_snapshot = checked.profile
	# The host's lobby seat settings save through this same session, so the
	# lobby inherits its generation baseline. Guest and unsaved profiles get none.
	LocalLobbyScreen.profile_session = _session if _has_valid_profile and not _guest and not _profile_write_refused else null
	get_tree().change_scene_to_file(LOBBY_SCENE_PATH)


func _load_course_catalog() -> void:
	_course_catalog_error = ""
	var result := CourseCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	if not bool(result.get("ok", false)):
		_course_catalog = []
		_course_catalog_error = "Course catalog unavailable (%s): %s" % [
			str(result.get("code", "load-failed")), str(result.get("error", "unknown error")),
		]
		_course_option.clear()
		_course_option.disabled = true
		_course_status.visible = true
		_course_status.text = _course_catalog_error
		_race_graybox_button.disabled = true
		_refresh_race_entry()
		return
	_course_catalog = result["entries"]
	for entry in _course_catalog:
		_course_option.add_item(str(entry["display_name"]))
		var index := _course_option.item_count - 1
		_course_option.set_item_metadata(index, str(entry["course_id"]))
		if str(entry["course_id"]) == DEFAULT_COURSE_ID:
			_course_option.select(index)
	_course_option.disabled = false
	_course_status.visible = false
	_course_status.text = ""
	_refresh_race_entry()


func _load_car_catalog() -> void:
	_car_catalog_error = ""
	var result := CarCatalog.load_catalog(FileAccess.get_file_as_string(CAR_CATALOG_PATH), "res://")
	if not bool(result.get("ok", false)):
		_car_catalog = []
		_car_catalog_error = "Car catalog unavailable (%s): %s" % [
			str(result.get("code", "load-failed")), str(result.get("error", "unknown error")),
		]
	else:
		_car_catalog = result["entries"]
	_car_option.clear()
	for entry in _car_catalog:
		_car_option.add_item(str(entry["display_name"]))
		var index := _car_option.item_count - 1
		_car_option.set_item_metadata(index, str(entry["car_id"]))
		if str(entry["car_id"]) == DEFAULT_CAR_ID:
			_car_option.select(index)
	_car_option.disabled = not _car_catalog_error.is_empty()
	_car_status.visible = not _car_catalog_error.is_empty()
	_car_status.text = _car_catalog_error
	FlowSceneScript.selected_car_id = _selected_car_id()
	_refresh_race_entry()


func _selected_car_id() -> String:
	if not _car_catalog_error.is_empty() or _car_option.selected < 0:
		return ""
	return str(_car_option.get_item_metadata(_car_option.selected))


func _refresh_race_entry() -> void:
	_race_graybox_button.disabled = not _course_catalog_error.is_empty() or not _car_catalog_error.is_empty()


func _selected_course_id() -> String:
	if not _course_catalog_error.is_empty() or _course_option.selected < 0:
		return ""
	return str(_course_option.get_item_metadata(_course_option.selected))


func _default_profile() -> Dictionary:
	var display_name := DEFAULT_NAME if _selected_slot == 1 else ("Guest" if _guest else "Racer %d" % _selected_slot)
	return ProfileSchemaV2.default_profile(PROFILE_SLOT_IDS[_selected_slot], display_name)

func _slot_paths(slot: int) -> Array[String]:
	if slot == 1:
		return [PROFILE_PATH, BACKUP_PATH]
	return ["user://roadstorm-profile-slot-%d.json" % slot, "user://roadstorm-profile-slot-%d.json.bak" % slot]

func _on_profile_slot_selected(index: int) -> void:
	if index == _selected_slot and not _guest:
		return
	if _refuse_slot_change(index):
		return
	# A second explicit selection confirms discarding unsaved menu edits.
	if _pending_slot == index:
		_pending_slot = -1
		_select_profile_slot(index)
		return
	if _has_unsaved_changes():
		_pending_slot = index
		_profile_status.text = "Unsaved changes will be discarded. Select %s again to switch profiles." % PROFILE_SLOT_NAMES[index]
		_profile_slot.select(_selected_slot)
		_profile_slot.grab_focus()
		return
	_select_profile_slot(index)

func _has_unsaved_changes() -> bool:
	var settings: Dictionary = _profile.get("settings", {})
	return _name_edit.text != str(_profile.get("display_name", "")) or _music_slider.value != float(settings.get("music_volume", 0.75)) or _effects_slider.value != float(settings.get("effects_volume", 0.5)) or _units_option.selected != (0 if settings.get("units", "metric") == "metric" else 1)

## While a result is pending only Guest (writes nothing) and the pending
## result's own profile may be selected, so no other profile is loaded for
## writing in the meantime.
func _refuse_slot_change(slot: int) -> bool:
	if slot == _selected_slot or slot == 0 or not PendingResults.has_pending():
		return false
	if PROFILE_SLOT_IDS[slot] == str(PendingResults.pending()["profile_id"]):
		return false
	_pending_slot = -1
	_quit_armed_digest = ""
	_profile_slot.select(_selected_slot)
	_profile_status.text = PENDING_REFUSAL % "Profile switch"
	_refresh_pending_banner()
	return true

func _select_profile_slot(slot: int) -> void:
	if _refuse_slot_change(slot):
		return
	if _solo_configuration != null:
		_solo_configuration.select(0)
	_selected_slot = slot
	_guest = slot == 0
	FlowSceneScript.selected_profile_slot = slot
	_pending_slot = -1
	_garage_open = false
	_career_replay_pending = ""
	if _guest:
		_session = null
		_has_valid_profile = false
		_profile_write_refused = true
		_profile_load_refused = false
		_recovered_primary = false
		_save_button.disabled = true
		_save_button.text = "Guest is read-only"
		_name_edit.editable = false
		_music_slider.editable = false
		_effects_slider.editable = false
		_units_option.disabled = true
		_clear_recovery_controls()
		_apply_profile(ProfileSchemaV2.seal(_default_profile()).profile)
		_publish_profile_snapshot(false)
		_profile_status.text = "Guest: memory-only. No profiles, credits, records or ghosts are written."
		_refresh_career()
		_refresh_garage()
		_profile_slot.grab_focus()
		return
	# Test seams may replace path pairs before the scene enters the tree.
	if not _profile_paths_are_test_seam:
		_primary_path = _slot_paths(slot)[0]
		_backup_path = _slot_paths(slot)[1]
	_name_edit.editable = true
	_music_slider.editable = true
	_effects_slider.editable = true
	_units_option.disabled = false
	_has_valid_profile = false
	_recovered_primary = false
	_apply_profile(_default_profile())
	_load_profile()
	_profile_slot.grab_focus()

func _load_profile() -> void:
	if _guest:
		_select_profile_slot(0)
		return
	_new_session()
	_profile_write_refused = false
	_save_button.disabled = false
	_name_edit.editable = true
	_music_slider.editable = true
	_effects_slider.editable = true
	_units_option.disabled = false
	_clear_recovery_controls()
	var result := _session.load()
	_profile_load_refused = false
	_quarantine_offered = false
	_save_button.text = "Save profile"
	if result.ok:
		_has_valid_profile = true
		_recovered_primary = result.recovered
		_apply_profile(result.profile)
		_publish_profile_snapshot(result.writable)
		if result.promoted:
			_profile_status.text = "Loaded backup generation %d from %s and promoted it under a profile lease." % [result.generation, result.selected_slot]
		elif result.recovered:
			_profile_status.text = "Loaded backup generation %d. Save to repair it." % result.generation
		else:
			_profile_status.text = "Loaded profile generation %d." % result.generation
		if not result.writable:
			_refuse_writes(result)
	elif result.code == ProfileStore.NOT_FOUND:
		_has_valid_profile = false
		_recovered_primary = false
		_apply_profile(_default_profile())
		_publish_profile_snapshot(false)
		_profile_status.text = "No saved profile yet. Defaults shown; Save to create one."
	elif result.code in [ProfileSession.CONTESTED, ProfileSession.READ_ONLY, ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, "identity_mismatch", Recovery.SLOT_UNREADABLE]:
		_refuse_writes(result)
	elif result.code == "no_valid_snapshot":
		_profile_load_refused = true
		_has_valid_profile = false
		_publish_profile_snapshot(false)
		_profile_status.text = "Profile refused: %s. Save again only to offer a new profile that quarantines the old bytes." % result.message
	else:
		_profile_load_refused = true
		_has_valid_profile = false
		_publish_profile_snapshot(false)
		_profile_status.text = "Profile refused: %s. Last usable values kept; the corrupt profile is never deleted." % result.message
	_refresh_career()
	_refresh_garage()

## Career entry: cup selection, visible standings/round statuses and the one
## course-independent start/resume button. Built here so main_menu.tscn is
## untouched; Quick Race, Time Attack, Practice and the local lobby keep their
## own controls.
func _build_career_controls() -> void:
	_career_box = VBoxContainer.new()
	_career_box.name = "Career"
	_career_box.add_theme_constant_override("separation", 4)
	var heading := Label.new()
	heading.text = "Solo Career"
	heading.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_career_box.add_child(heading)
	_career_cup = OptionButton.new()
	_career_cup.name = "Cup"
	_career_cup.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_career_cup.item_selected.connect(func(_index: int) -> void:
		_career_replay_pending = ""
		_refresh_career()
	)
	_career_box.add_child(_career_cup)
	_career_status = Label.new()
	_career_status.name = "CareerStatus"
	_career_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_career_status.custom_minimum_size.x = 640
	_career_status.add_theme_font_size_override("font_size", 12)
	_career_box.add_child(_career_status)
	_career_note = Label.new()
	_career_note.name = "CareerNote"
	_career_note.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_career_note.custom_minimum_size.x = 640
	_career_note.add_theme_font_size_override("font_size", 12)
	_career_note.text = "Classic Only. Select an unlocked car above. The cup sets the course."
	_career_box.add_child(_career_note)
	_career_button = Button.new()
	_career_button.name = "CareerButton"
	_career_button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_career_button.pressed.connect(_on_career_pressed)
	_career_box.add_child(_career_button)
	var panel := get_node("Center/Panel")
	panel.add_child(_career_box)
	panel.move_child(_career_box, _save_button.get_index())
	var loaded := CupCatalog.load_default()
	if bool(loaded["ok"]):
		_cup_catalog = loaded["catalog"]
		_cup_catalog_error = ""
		for cup: Dictionary in _cup_catalog["cups"]:
			_career_cup.add_item(str(cup["display_name"]))
			_career_cup.set_item_metadata(_career_cup.item_count - 1, str(cup["cup_id"]))
	else:
		_cup_catalog = {}
		_cup_catalog_error = "Cup catalog unavailable (%s): %s" % [str(loaded.get("code", "failed")), str(loaded.get("error", ""))]
		_career_cup.add_item("No cups")

func _build_solo_configuration_controls() -> void:
	# The shared solo selector belongs to the existing keyboard/pad focus order.
	_solo_configuration = OptionButton.new()
	_solo_configuration.name = "SoloConfiguration"
	_solo_configuration.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_solo_configuration.tooltip_text = "Quick Race and Time Attack tuning. Garage uses a saved profile."
	_solo_configuration.add_item("Stock", 0)
	_solo_configuration.add_item("Garage", 1)
	_solo_configuration.select(0)
	_solo_configuration.item_selected.connect(_on_solo_configuration_selected)
	var options := _quick_race_difficulty.get_parent()
	options.add_child(_solo_configuration)
	_configuration_status = Label.new()
	_configuration_status.name = "ConfigurationStatus"
	_configuration_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_configuration_status.add_theme_font_size_override("font_size", 12)
	var section := _car_status.get_parent()
	section.add_child(_configuration_status)
	section.move_child(_configuration_status, _car_status.get_index())
	_refresh_solo_configuration()


func _garage_racing_available() -> bool:
	return not _guest and _has_valid_profile and not _profile_write_refused and not _profile_load_refused


func _refresh_solo_configuration() -> void:
	if _solo_configuration == null:
		return
	var available := _garage_racing_available()
	_solo_configuration.set_item_disabled(1, not available)
	if not available:
		_solo_configuration.select(0)
	_on_solo_configuration_selected(_solo_configuration.selected)


func _on_solo_configuration_selected(index: int) -> void:
	_configuration_status.text = "Stock uses factory tuning." if index == 0 \
		else "Garage rivals match your equipped levels in Quick Race. Time Attack keeps separate records."


func _build_garage_controls() -> void:
	_garage_panel = GaragePanelScript.new()
	_garage_panel.mutation_requested.connect(_on_garage_mutation)
	_garage_panel.paint_requested.connect(_on_garage_paint)
	var panel := get_node("Center/Panel")
	panel.add_child(_garage_panel)
	panel.move_child(_garage_panel, _save_button.get_index())
	_refresh_garage()


## Controls: a button beside the profile slot (one press right of the
## menu's first focus) opens ControlsPanel in place of the menu. The panel
## only proposes complete presets; they are saved here, through the selected
## profile's session, like Garage changes.
func _build_controls_panel() -> void:
	_controls_button = Button.new()
	_controls_button.name = "ControlsButton"
	_controls_button.text = "Controls"
	_controls_button.custom_minimum_size.x = 120
	_controls_button.pressed.connect(_open_controls)
	_profile_slot.get_parent().add_child(_controls_button)
	_controls_panel = ControlsPanelScript.new()
	_controls_panel.visible = false
	_controls_panel.preset_change_requested.connect(_on_controls_change)
	_controls_panel.repair_requested.connect(_on_controls_repair)
	_controls_panel.close_requested.connect(_close_controls)
	add_child(_controls_panel)


## The menu's ui_accept has no pad binding, so a pad's A on the focused
## Controls button opens the panel, which then handles the pad itself.
func _input(event: InputEvent) -> void:
	if event is InputEventJoypadButton and event.pressed and event.button_index == JOY_BUTTON_A \
			and _controls_button != null and _controls_button.has_focus():
		get_viewport().set_input_as_handled()
		_open_controls()


func _open_controls() -> void:
	_refresh_controls()
	get_node("Center").visible = false
	_controls_panel.open()


func _close_controls() -> void:
	_controls_panel.visible = false
	get_node("Center").visible = true
	_controls_button.grab_focus()


func _controls_writable() -> bool:
	return not _guest and _has_valid_profile and not _profile_write_refused and not _profile_load_refused


## Guest and unsaved or read-only profiles see the bindings their races use
## and change nothing; the note says why.
func _refresh_controls() -> void:
	var note := "Changes are saved to %s at once and apply from the next race." % PROFILE_SLOT_NAMES[_selected_slot]
	if _guest:
		note = "Guest races use the default controls shown here, and Guest saves nothing. Choose a profile slot to change controls."
	elif _profile_write_refused or _profile_load_refused:
		note = "This profile is read-only, so its controls cannot change. Resolve or reload the profile first."
	elif not _has_valid_profile:
		note = "This profile is not saved yet, so its races use the default controls. Save the profile, then change controls here."
	_controls_panel.refresh(_profile, _controls_writable(), note)


## A solo race reads the controls RaceWorld will (SoloRaceBindings) and
## refuses to start on saved controls it cannot use; refusing here says so,
## where the player can open Controls, instead of in a race that never
## starts. RaceWorld's setup refusal stays as the backstop.
func _refuse_unusable_race_controls(activity: String) -> bool:
	var problem := SoloRaceBindingsScript.for_race(_profile, RaceWorld.CONTROLLER_DEVICE).error
	if problem.is_empty():
		return false
	_refuse_for_controls(activity, problem)
	return true


func _refuse_for_controls(activity: String, problem: String) -> void:
	_profile_status.text = "%s refused: %s. Open Controls, beside the profile slot, and choose %s." % [
		activity, problem, ControlsPanelScript.REPAIR_TEXT]


func _on_controls_repair() -> void:
	_save_controls(ControlPresetsScript.repaired(_profile), "")


func _on_controls_change(preset: BindingPreset, summary: String) -> void:
	_save_controls(ControlPresetsScript.with_preset(_profile, preset), summary)


## Save one Controls candidate through the profile session, like Garage
## changes. `summary` describes the change; empty uses the candidate's.
func _save_controls(candidate: ControlPresetsScript.Candidate, summary: String) -> void:
	if not _controls_writable():
		_refresh_controls()
		_controls_panel.set_status("Not saved: load a writable profile first.")
		return
	# A profile write would change the base the pending result was derived from.
	if _refuse_while_pending("Controls save"):
		_refresh_controls()
		_controls_panel.set_status("Not saved: " + _profile_status.text)
		return
	if not candidate.ok:
		_refresh_controls()
		_controls_panel.set_status("Not saved: " + candidate.message)
		return
	if summary.is_empty():
		summary = candidate.message
	_session.filesystem = _filesystem if _filesystem != null else Recovery.FileSystem.new()
	var saved := _session.save(candidate.profile, _recovered_primary)
	if not saved.ok:
		if saved.code in [ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, ProfileSession.CONTESTED, ProfileSession.READ_ONLY, "identity_mismatch"]:
			_refuse_writes(saved)
		_refresh_controls()
		_controls_panel.set_status("Not saved (%s): %s" % [saved.code, saved.message])
		return
	_recovered_primary = false
	_profile = saved.profile.duplicate(true)
	_publish_profile_snapshot(true)
	_refresh_controls()
	_controls_panel.set_status("Saved. " + summary)
	_profile_status.text = "Controls saved. Generation %d." % int(saved.profile["generation"])


func _refresh_garage() -> void:
	if _garage_panel == null:
		return
	var car_id := _selected_car_id()
	var display_name := car_id
	for entry in _car_catalog:
		if str(entry["car_id"]) == car_id:
			display_name = str(entry["display_name"])
	var unlocked: bool = _profile.get("unlocked_car_ids", []).has(car_id)
	_garage_button.disabled = not unlocked
	_garage_button.text = "Close Garage" if _garage_open and unlocked else "Garage"
	_garage_panel.visible = _garage_open and unlocked
	if _garage_panel.visible:
		_garage_panel.refresh(_profile, car_id, display_name, _has_valid_profile and not _profile_write_refused and not _profile_load_refused)
	_refresh_solo_configuration()


func _toggle_garage() -> void:
	_garage_open = not _garage_open
	_refresh_garage()
	if _garage_panel.visible:
		_garage_panel.focus_first()
	else:
		_garage_button.grab_focus()


func _save_garage_candidate(candidate: Dictionary, success: String) -> void:
	if not _has_valid_profile or _profile_write_refused or _profile_load_refused:
		_garage_panel.set_status("Not saved: load a writable profile first.")
		return
	# A garage write would change the base the pending result was derived from.
	if _refuse_while_pending("Garage save"):
		_garage_panel.set_status("Not saved: " + _profile_status.text)
		return
	_session.filesystem = _filesystem if _filesystem != null else Recovery.FileSystem.new()
	var saved := _session.save(candidate, _recovered_primary)
	if not saved.ok:
		_garage_panel.set_status("Not saved (%s): %s" % [saved.code, saved.message])
		if saved.code in [ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, ProfileSession.CONTESTED, ProfileSession.READ_ONLY, "identity_mismatch"]:
			_refuse_writes(saved)
		_refresh_garage()
		return
	_recovered_primary = false
	_profile = saved.profile.duplicate(true)
	_credits.text = "%d credits" % int(_profile["credits"])
	_refresh_garage()
	_publish_profile_snapshot(true)
	_garage_panel.set_status("Saved. " + success)
	_profile_status.text = "Garage saved. Generation %d." % int(saved.profile["generation"])
	_refresh_career()


func _on_garage_mutation(category: int, level: int) -> void:
	var car_id := _selected_car_id()
	if car_id.is_empty():
		return
	var result := GarageLoadout.purchase(_profile, car_id, category) if level < 0 else GarageLoadout.equip(_profile, car_id, category, level)
	if not result.ok:
		_refresh_garage()
		_garage_panel.set_status("Not saved: " + result.message)
		return
	_save_garage_candidate(result.profile, "%s %s." % [GarageLoadout.CATEGORY_NAMES[category].capitalize(), "purchased" if level < 0 else "equipped"])


func _on_garage_paint(paint_index: int) -> void:
	var car_id := _selected_car_id()
	if car_id.is_empty():
		return
	var result := GarageLoadout.select_paint(_profile, car_id, paint_index)
	if not result.ok:
		_refresh_garage()
		_garage_panel.set_status("Not saved: " + result.message)
		return
	_save_garage_candidate(result.profile, "Paint selected.")


func _selected_cup_id() -> String:
	if _cup_catalog.is_empty() or _career_cup == null or _career_cup.selected < 0:
		return ""
	return str(_career_cup.get_item_metadata(_career_cup.selected))

func _refresh_career() -> void:
	if _career_button == null:
		return
	if not _cup_catalog_error.is_empty():
		_career_status.text = _cup_catalog_error
		_career_button.text = "Career unavailable"
		_career_button.disabled = true
		return
	var cup_id := _selected_cup_id()
	if _career_replay_pending != "" and _career_replay_pending != cup_id:
		_career_replay_pending = ""
	var cup := CupCatalog.cup_by_id(_cup_catalog, cup_id)
	var track: Dictionary = _profile.get("cups", {}).get(cup_id, {})
	var active: bool = track.get("status", "") == "active"
	var completed: bool = track.get("status", "") in ["completed", "legacy_completed"] or (not track.has("status") and not track.is_empty() and not track["completed_event_ids"].is_empty())
	var available := CupCatalog.career_available_cup_ids(_cup_catalog, CareerCup._completed_cups(_profile)).has(cup_id)
	var physics := CareerLaunch.preset_physics_status(cup)
	var upgrades: Dictionary = cup["career_ai_upgrades"]
	var preset_text := "%d/%d/%d" % [int(upgrades["engine"]), int(upgrades["tires"]), int(upgrades["chassis"])]
	var rounds: Array[String] = []
	for index in cup["course_ids"].size():
		var course := _course_display_name_for(str(cup["course_ids"][index]))
		if index < track.get("event_results", []).size():
			var places: Dictionary = track["event_results"][index]["classification"]
			var place := (places["finish_order"] as Array).find(str(track.get("human_id", "human"))) + 1
			rounds.append("R%d %s: done %d/8" % [index + 1, course, place])
		else:
			var pending_text := "" if bool(physics["ok"]) else " (AI preset %s: physics pending)" % preset_text
			rounds.append("R%d %s: pending%s" % [index + 1, course, pending_text])
	var lines := PackedStringArray()
	if active:
		var resumed = CareerCup.resume(_profile, _cup_catalog, cup_id)
		var can_rebind: bool = resumed.code == "stale-pending-token"
		lines.append("%s  |  %s" % [" / ".join(rounds), str(track["difficulty"]).capitalize()])
		if resumed.ok:
			for row in resumed.standings:
				lines.append("  %d. %s %d pts" % [int(row["cup_place"]), "You" if row["participant_id"] == track["human_id"] else _roster_display_name(track, str(row["participant_id"])), int(row["points"])])
			var pending := int(track["event_results"].size())
			_career_button.text = "Race Round %d/%d: %s" % [pending + 1, cup["course_ids"].size(), _course_display_name_for(str(cup["course_ids"][pending]))]
		elif can_rebind:
			_career_button.text = "Resume pending round"
		else:
			lines.append(resumed.message)
			_career_button.text = "Career unavailable"
		if not bool(physics["ok"]):
			lines.append(physics["message"])
			_career_button.text = "Pending: AI preset physics unavailable"
		_career_button.disabled = (not resumed.ok and not can_rebind) or not bool(physics["ok"])
	elif completed:
		var best: Dictionary = track.get("best_completed", track)
		var best_text := "legacy completion" if best.get("status", "") in ["", "legacy_completed"] else "place %d" % int(best.get("award_place", 8))
		lines.append("Best: %s. Awards saved. Replay keeps earned cars and cup unlocks.%s" % [best_text, " Rounds: " + "; ".join(rounds)])
		_career_button.text = "Confirm replay (keep best %s)" % best_text if _career_replay_pending == cup_id else "Replay %s (best %s)" % [str(cup["display_name"]), best_text]
		_career_button.disabled = not bool(physics["ok"])
	elif not available:
		lines.append("Locked: complete %s first." % ", ".join(cup["career_requires"].map(func(id: String) -> String: return _cup_display_name(id))))
		_career_button.text = "Locked"
		_career_button.disabled = true
	else:
		lines.append("Not started: %s, %d laps each, AI preset %d/%d/%d (%s)." % ["; ".join(rounds), int(cup["laps"]), int(cup["career_ai_upgrades"]["engine"]), int(cup["career_ai_upgrades"]["tires"]), int(cup["career_ai_upgrades"]["chassis"]), physics["message"]])
		_career_button.text = "Start %s" % str(cup["display_name"]) if bool(physics["ok"]) else "Pending: AI preset physics unavailable"
		_career_button.disabled = not bool(physics["ok"])
	if _guest:
		lines.append("Guest is read-only. Career is unavailable.")
		_career_button.disabled = true
	if not _has_valid_profile and not _guest:
		lines.append("Save a profile to start Career.")
		_career_button.disabled = true
	if _profile_write_refused or _profile_load_refused:
		lines.append("Resolve or restore the profile to continue Career.")
		_career_button.disabled = true
	if not _career_refusal.is_empty():
		lines.append(_career_refusal)
	_career_status.text = "\n".join(lines)

func _course_display_name_for(course_id: String) -> String:
	for entry in _course_catalog:
		if str(entry["course_id"]) == course_id:
			return str(entry["display_name"])
	return course_id

func _cup_display_name(cup_id: String) -> String:
	return str(CupCatalog.cup_by_id(_cup_catalog, cup_id).get("display_name", cup_id))

func _roster_display_name(track: Dictionary, participant_id: String) -> String:
	for participant: Dictionary in track.get("roster", []):
		if str(participant["participant_id"]) == participant_id:
			return "%s (%s)" % [str(participant.get("ai_recipe", participant_id)).capitalize(), str(participant.get("personality", ""))]
	return participant_id

func _on_career_pressed() -> void:
	_career_refusal = ""
	if _guest:
		_career_refusal = "Career refused: Guest is read-only."
		_refresh_career()
		return
	if _profile_write_refused or _profile_load_refused or not _has_valid_profile:
		_career_refusal = "Career refused: load and save a writable profile first."
		_refresh_career()
		return
	if _refuse_while_pending("Career"):
		_career_refusal = _profile_status.text
		_refresh_career()
		return
	if _refuse_unusable_race_controls("Career"):
		_career_refusal = _profile_status.text
		_refresh_career()
		return
	var cup_id := _selected_cup_id()
	var car_id := _selected_car_id()
	if car_id.is_empty() or not _profile.get("unlocked_car_ids", []).has(car_id):
		_career_refusal = "Career refused: choose an unlocked car from your garage for this round."
		_refresh_career()
		return
	var track: Dictionary = _profile.get("cups", {}).get(cup_id, {})
	if track.get("status", "") != "active":
		var completed: bool = track.get("status", "") in ["completed", "legacy_completed"] or (not track.has("status") and not track.is_empty() and not track["completed_event_ids"].is_empty())
		if completed and _career_replay_pending != cup_id:
			_career_replay_pending = cup_id
			_refresh_career()
			return
		if not _start_career_cup(cup_id, car_id):
			return
	var bound = CareerLaunch.bind(_profile, _cup_catalog, cup_id, car_id)
	if bound.code == "pending-rebind-required":
		# Another solo event advanced the sequence while the cup was saved; the
		# rebound candidate must be durable before the race can start.
		var published := _session.save(bound.candidate)
		if not published.ok:
			_career_refusal = "Career refused: pending round could not be rebound (%s). %s" % [published.code, published.message]
			if published.code in [ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, ProfileSession.CONTESTED, ProfileSession.READ_ONLY, "identity_mismatch"]:
				_refuse_writes(published)
			_refresh_career()
			return
		_apply_profile(published.profile)
		_publish_profile_snapshot(true)
		bound = CareerLaunch.bind(_profile, _cup_catalog, cup_id, car_id)
	if not bound.ok:
		_career_refusal = "Career refused (%s): %s" % [bound.code, bound.message]
		_refresh_career()
		return
	var context: Dictionary = bound.context
	var configuration := EventConfig.default_config()
	configuration.mode = "career"
	configuration.course_id = str(context["course_id"])
	configuration.car_id = car_id
	configuration.laps = int(context["laps"])
	configuration.difficulty = str(context["difficulty"])
	configuration.seed = int(context["seed"])
	# Rookie solo Career waits for every car; faster difficulties use the standard deadline.
	configuration.finish_policy = "wait_for_humans" if configuration.difficulty == "rookie" else "standard"
	configuration.participant_count = EventConfig.FIELD_SIZE
	configuration.seeded_grid = false
	_apply_reference_duration(configuration)
	var packed := load(RACE_SCENE_PATH) as PackedScene
	var world := packed.instantiate() as RaceWorld
	world.event_config = configuration
	world.career_context = context
	world.bind_solo_profile(_session, _profile)
	FlowSceneScript.tutorial_enabled = false
	var changed := get_tree().change_scene_to_node(world)
	if changed != OK:
		world.free()
		_career_refusal = "Could not start the Career round. " + error_string(changed)
		_refresh_career()

## Start a fresh cup: fixed seeded Classic Only roster, saved before launch.
func _start_career_cup(cup_id: String, car_id: String) -> bool:
	var cup := CupCatalog.cup_by_id(_cup_catalog, cup_id)
	var physics := CareerLaunch.preset_physics_status(cup)
	if not bool(physics["ok"]):
		_career_refusal = "Career pending (%s): %s" % [physics["code"], physics["message"]]
		_refresh_career()
		return false
	if not CupCatalog.career_available_cup_ids(_cup_catalog, CareerCup._completed_cups(_profile)).has(cup_id):
		_career_refusal = "Career refused: complete the required cups first."
		_refresh_career()
		return false
	var difficulty: String = EventConfig.DIFFICULTIES[mini(_quick_race_difficulty.selected, EventConfig.DIFFICULTIES.size() - 1)]
	var seed := CareerLaunch.cup_seed(str(_profile["profile_id"]), cup_id, int(_profile["generation"]))
	var roster := CareerLaunch.build_roster(cup, CareerLaunch.HUMAN_PARTICIPANT_ID, car_id, seed)
	if not bool(roster["ok"]):
		_career_refusal = "Career refused: %s" % str(roster["error"])
		_refresh_career()
		return false
	var started = CareerCup.start(_profile, _cup_catalog, cup_id, CareerLaunch.HUMAN_PARTICIPANT_ID, roster["roster"], difficulty, seed)
	if not started.ok:
		_career_refusal = "Career refused (%s): %s" % [started.code, started.message]
		_refresh_career()
		return false
	_session.filesystem = _filesystem if _filesystem != null else Recovery.FileSystem.new()
	var saved := _session.save(started.profile)
	if not saved.ok:
		_career_refusal = "Career refused: the new cup could not be saved (%s). %s" % [saved.code, saved.message]
		if saved.code in [ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, ProfileSession.CONTESTED, ProfileSession.READ_ONLY, "identity_mismatch"]:
			_refuse_writes(saved)
		_refresh_career()
		return false
	_has_valid_profile = true
	_apply_profile(saved.profile)
	_publish_profile_snapshot(true)
	_career_replay_pending = ""
	return true

func _new_session() -> void:
	_session = ProfileSessionScript.new(_primary_path, _backup_path, PROFILE_SLOT_IDS[_selected_slot], "menu", _filesystem)

func _build_recovery_controls() -> void:
	var row := HBoxContainer.new()
	row.name = "ProfileRecovery"
	_conflict_choices = OptionButton.new()
	_conflict_choices.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_conflict_choices.tooltip_text = "Explicit conflict generation and slot"
	row.add_child(_conflict_choices)
	_resolve_button = Button.new()
	_resolve_button.text = "Use selected snapshot"
	_resolve_button.pressed.connect(_on_resolve_conflict)
	row.add_child(_resolve_button)
	_reload_button = Button.new()
	_reload_button.text = "Reload latest"
	_reload_button.pressed.connect(_load_profile)
	_reload_button.pressed.connect(_refresh_career)
	row.add_child(_reload_button)
	get_node("Center/Panel").add_child(row)
	row.visible = false
	_conflict_choices.set_meta(&"row", row)

## Persistent banner for the unsaved result held by PendingResultStore. Built
## here so main_menu.tscn stays unchanged.
func _build_pending_controls() -> void:
	_pending_box = VBoxContainer.new()
	_pending_box.name = "PendingResult"
	_pending_status = Label.new()
	_pending_status.name = "PendingResultStatus"
	_pending_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pending_status.custom_minimum_size.x = 640
	_pending_status.add_theme_font_size_override("font_size", 12)
	_pending_box.add_child(_pending_status)
	var row := HBoxContainer.new()
	_pending_box.add_child(row)
	_pending_retry = _add_pending_button(row, "PendingRetry", "Retry Save", _on_pending_retry_pressed)
	_pending_export = _add_pending_button(row, "PendingExport", "Export Result", _on_pending_export_pressed)
	_pending_discard = _add_pending_button(row, "PendingDiscard", PENDING_DISCARD_TEXT, _on_pending_discard_pressed)
	var panel := get_node("Center/Panel")
	panel.add_child(_pending_box)
	panel.move_child(_pending_box, 1)
	_refresh_pending_banner()

func _add_pending_button(row: HBoxContainer, button_name: String, text: String, handler: Callable) -> Button:
	var button := Button.new()
	button.name = button_name
	button.text = text
	button.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	button.pressed.connect(handler)
	row.add_child(button)
	return button

func _refresh_pending_banner(note := "") -> void:
	if _pending_box == null:
		return
	var record := PendingResults.pending()
	_pending_box.visible = not record.is_empty()
	if record.is_empty():
		_pending_discard_armed = ""
		_quit_armed_digest = ""
		_quit_button.text = QUIT_TEXT
		return
	var summary: Dictionary = record["summary"]
	var event: Dictionary = record["event"]
	var lines := PackedStringArray([
		"UNSAVED RACE RESULT: %s on %s (%s), %s. %s" % [PENDING_MODE_NAMES.get(record["mode"], str(record["mode"])),
			str(summary.get("course_name", "")), str(summary.get("car_name", "")), str(event.get("event_id", "")), str(summary.get("detail", ""))],
		"Not saved (%s): %s Attempts: %d." % [record["last_error_code"], record["last_error_message"], int(record["attempts"])],
		"Retry Save, Export Result or Discard Result. Saved-profile races and profile changes stay blocked until then; Guest, Practice and local play remain available.",
	])
	if not note.is_empty():
		lines.append(note)
	_pending_status.text = "\n".join(lines)
	var armed := _pending_discard_armed == str(record["candidate_digest"])
	_pending_discard.text = PENDING_DISCARD_CONFIRM_TEXT if armed else PENDING_DISCARD_TEXT
	var quit_armed := _quit_armed_digest == str(record["candidate_digest"])
	_quit_button.text = PENDING_QUIT_CONFIRM_TEXT if quit_armed else QUIT_TEXT

## True, with a visible refusal, while an unsaved result blocks this action.
## Guest writes nothing and is never blocked.
func _refuse_while_pending(action: String) -> bool:
	if _guest or not PendingResults.has_pending():
		return false
	_pending_discard_armed = ""
	_quit_armed_digest = ""
	_profile_status.text = PENDING_REFUSAL % action
	_refresh_pending_banner()
	return true

func _on_pending_retry_pressed() -> void:
	_pending_discard_armed = ""
	_quit_armed_digest = ""
	var retried := PendingResults.retry(_filesystem)
	if not retried.ok:
		_refresh_pending_banner("Retry did not save the result.")
		return
	# The acknowledged generation is on disk; reload so the menu shows it.
	_career_refusal = ""
	if not _guest:
		_load_profile()
	_profile_status.text = "%s %s" % [retried.message, _profile_status.text]
	_refresh_pending_banner()

func _on_pending_export_pressed() -> void:
	_pending_discard_armed = ""
	_quit_armed_digest = ""
	var exported := PendingResults.export_pending()
	_refresh_pending_banner(exported.message if exported.ok else "Export failed: " + exported.message)

## The only discard path: a first press arms, a second press on the same
## result discards it.
func _on_pending_discard_pressed() -> void:
	var record := PendingResults.pending()
	if record.is_empty():
		_refresh_pending_banner()
		return
	var digest := str(record["candidate_digest"])
	_quit_armed_digest = ""
	if _pending_discard_armed != digest:
		_pending_discard_armed = digest
		_refresh_pending_banner("Press %s to permanently discard this result. Export it first to keep a copy." % PENDING_DISCARD_CONFIRM_TEXT)
		_pending_discard.grab_focus()
		return
	_pending_discard_armed = ""
	var discarded := PendingResults.discard(digest)
	_refresh_pending_banner()
	_profile_status.text = discarded.message if discarded.ok else "Discard refused: " + discarded.message
	_career_refusal = ""
	_refresh_career()

func _clear_recovery_controls() -> void:
	if _conflict_choices != null:
		(_conflict_choices.get_meta(&"row") as Control).visible = false

func _refuse_writes(result: ProfileSession.Result) -> void:
	_profile_write_refused = true
	_has_valid_profile = result.ok
	_publish_profile_snapshot(false)
	_save_button.disabled = true
	_profile_status.text = "Profile read-only (%s): %s" % [result.code, result.message]
	if _conflict_choices == null:
		return
	var row := _conflict_choices.get_meta(&"row") as Control
	row.visible = true
	_conflict_choices.clear()
	_conflict_choices.visible = not result.conflicts.is_empty()
	_resolve_button.visible = _conflict_choices.visible
	for conflict in result.conflicts:
		for slot in conflict.get("slots", {}):
			_conflict_choices.add_item("Generation %d: %s" % [int(conflict["generation"]), str(slot)])
			_conflict_choices.set_item_metadata(_conflict_choices.item_count - 1, [int(conflict["generation"]), str(slot)])

func _on_resolve_conflict() -> void:
	if not _profile_write_refused or _conflict_choices.selected < 0:
		return
	var choice: Array = _conflict_choices.get_item_metadata(_conflict_choices.selected)
	var result := _session.resolve_conflict(int(choice[0]), str(choice[1]))
	_career_refusal = ""
	_load_profile()
	_refresh_career()
	if not result.ok:
		_profile_status.text = "Profile choice needs attention (%s). %s" % [result.code, result.message]


func _publish_profile_snapshot(valid: bool) -> void:
	FlowSceneScript.profile_snapshot = _profile.duplicate(true)
	FlowSceneScript.has_valid_profile = valid


func _apply_profile(profile: Dictionary) -> void:
	_profile = profile.duplicate(true)
	_name_edit.text = str(profile["display_name"])
	_music_slider.set_value_no_signal(float(profile["settings"]["music_volume"]))
	_update_menu_music(_music_slider.value)
	_effects_slider.set_value_no_signal(float(profile["settings"]["effects_volume"]))
	_units_option.select(0 if profile["settings"]["units"] == "metric" else 1)
	_credits.text = "%d credits" % int(profile.get("credits", 0))
	_refresh_garage()


func _on_save_pressed() -> void:
	if _guest:
		_profile_status.text = "Guest is memory-only and read-only. Nothing was saved."
		return
	if _profile_write_refused:
		_profile_status.text = "Profile is read-only. Reload the latest snapshot or choose a conflicting snapshot explicitly; no progression was written."
		return
	# Any profile write would change the base the pending result was derived from.
	if _refuse_while_pending("Profile save"):
		return
	if _profile_load_refused and _quarantine_offered:
		_create_new_profile_after_quarantine()
		return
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
	_session.filesystem = _filesystem if _filesystem != null else Recovery.FileSystem.new()
	var result := _session.save(checked.profile, _recovered_primary)
	if not result.ok:
		# Refuse once, then make the choice explicit on the existing button.
		# No old bytes are touched by this offer.
		if result.code == "no_valid_snapshot" and not _has_valid_profile:
			_quarantine_offered = true
			_save_button.text = "Create new profile (quarantine old)"
			_profile_status.text = "Profile not saved: %s. Choose Create new profile to quarantine the old bytes and start fresh." % result.message
		elif result.code in [ProfileSession.CONFLICT, ProfileSession.STALE_WRITER, ProfileSession.CONTESTED, ProfileSession.READ_ONLY, "identity_mismatch"]:
			_refuse_writes(result)
		else:
			_profile_status.text = "Profile not saved: %s. Previous profile preserved; fix the problem and try again." % result.message
		return
	_has_valid_profile = true
	_recovered_primary = false
	_profile_load_refused = false
	_quarantine_offered = false
	_save_button.text = "Save profile"
	_apply_profile(result.profile)
	_publish_profile_snapshot(true)
	_profile_status.text = "Profile saved. Generation %d." % int(result.profile["generation"])
	_refresh_career()


func _create_new_profile_after_quarantine() -> void:
	# A fresh profile inherits no progression. ProfileStore rechecks the
	# corrupt-no-backup state before moving any bytes.
	var candidate := _default_profile()
	candidate["display_name"] = _name_edit.text
	candidate["settings"] = {
		"music_volume": _music_slider.value,
		"effects_volume": _effects_slider.value,
		"units": _units_option.get_item_text(_units_option.selected).to_lower(),
	}
	_session.filesystem = _filesystem if _filesystem != null else Recovery.FileSystem.new()
	var result := _session.create_new_profile_after_quarantine(candidate)
	if not result.ok:
		if result.read_only:
			_refuse_writes(result)
		else:
			_profile_status.text = "New profile not created. %s" % result.message
		return
	_has_valid_profile = true
	_recovered_primary = false
	_profile_load_refused = false
	_quarantine_offered = false
	_save_button.text = "Save profile"
	_apply_profile(result.profile)
	_publish_profile_snapshot(true)
	_profile_status.text = "New profile saved. Generation 1. Old bytes quarantined: %s" % ", ".join(result.quarantined_paths)


## Join opens the Driving Lab, the legacy Practice host that labs still
## enter; no menu button leads here. It never opens the Driving Lab
## tutorial: the Tutorial entry is the course tutorial in RaceWorld.
func _on_join_pressed() -> void:
	if _profile_write_refused and not _guest:
		_profile_status.text = "Practice/Join refused: profile is read-only. Resolve or reload the profile first."
		return
	if _profile_load_refused:
		_profile_status.text = "Join refused: no valid profile. Use the quarantine/create flow or restore a valid backup."
		return
	# The Driving Lab reads the keyboard preset exactly so.
	var practice := PracticeKeyboardPresetScript.from_profile_snapshot(FlowSceneScript.profile_snapshot, FlowSceneScript.has_valid_profile)
	if not practice.ok:
		if practice.code == "invalid_preset":
			_refuse_for_controls("Join", practice.message.trim_suffix("."))
		else:
			_profile_status.text = "Join refused: " + practice.message
		return
	var decision := FlowSceneScript.ensure_flow().apply_event(GameFlow.Event.JOIN)
	if not decision.ok:
		_profile_status.text = "Refused: " + String(decision.error)
		return
	FlowSceneScript.tutorial_enabled = false
	get_tree().change_scene_to_file(JOIN_SCENE_PATH)


func _on_race_graybox_pressed() -> void:
	if _profile_load_refused and not _guest:
		_profile_status.text = "Quick Race refused: restore or recover the profile first."
		return
	if _profile_write_refused and not _guest:
		_profile_status.text = "Quick Race refused: profile is read-only. Resolve or reload the profile first."
		return
	if _refuse_while_pending("Quick Race"):
		return
	if _solo_configuration.selected == 1 and not _garage_racing_available():
		_car_status.visible = true
		_car_status.text = "Quick Race Garage requires a saved profile."
		return
	var course_id := _selected_course_id()
	var car_id := _selected_car_id()
	if not course_id.is_empty() and car_id.is_empty():
		_car_status.visible = true
		_car_status.text = "Race refused: no valid car selected"
	if course_id.is_empty() or car_id.is_empty():
		_course_status.visible = true
		_course_status.text = "Race refused: " + (_course_catalog_error if not _course_catalog_error.is_empty() else "no valid course selected")
		return
	if not _profile.get("unlocked_car_ids", []).has(car_id):
		_car_status.visible = true
		_car_status.text = "Quick Race uses the cars in your garage."
		return
	FlowSceneScript.tutorial_enabled = false
	FlowSceneScript.selected_course_id = course_id
	FlowSceneScript.selected_car_id = car_id
	var configuration := EventConfig.default_config()
	configuration.course_id = course_id
	configuration.car_id = car_id
	configuration.laps = _quick_race_laps.get_selected_id()
	configuration.difficulty = EventConfig.DIFFICULTIES[_quick_race_difficulty.selected]
	configuration.configuration = "garage" if _solo_configuration.selected == 1 else "stock"
	_apply_reference_duration(configuration)
	_open_solo_race(configuration)


## Circuit races get the GAME_DESIGN safety cap max(600 s, 3 x reference).
## Time Attack and Arcade Rush are one lap, where the 600 s floor already
## dominates, and Practice has no cap. Without a current measurement the race
## still starts on the 600 s floor, and the warning says why.
func _apply_reference_duration(configuration: EventConfig.Config) -> void:
	var reference := EventConfig.apply_reference_duration(configuration)
	if not bool(reference["ok"]):
		push_warning("%s on %s keeps the 600 s safety cap floor: %s (%s)" % [
			configuration.mode, configuration.course_id, reference["message"], reference["code"]])


func _on_time_attack_pressed() -> void:
	if _profile_load_refused and not _guest:
		_profile_status.text = "Time Attack refused: restore or recover the profile first."
		return
	if _profile_write_refused and not _guest:
		_profile_status.text = "Time Attack refused: profile is read-only. Resolve or reload the profile first."
		return
	if _refuse_while_pending("Time Attack"):
		return
	var course_id := _selected_course_id()
	var car_id := _selected_car_id()
	if course_id.is_empty() or car_id.is_empty():
		_course_status.visible = true
		_course_status.text = "Select a course and an unlocked car for Time Attack."
		return
	if not _profile.get("unlocked_car_ids", []).has(car_id):
		_car_status.visible = true
		_car_status.text = "Time Attack uses the cars in your garage."
		return
	if _solo_configuration.selected == 1 and not _garage_racing_available():
		_car_status.visible = true
		_car_status.text = "Time Attack Garage requires a saved profile."
		return
	var configuration := EventConfig.default_config()
	configuration.mode = "time_attack"
	configuration.course_id = course_id
	configuration.car_id = car_id
	configuration.participant_count = 1
	configuration.configuration = "garage" if _solo_configuration.selected == 1 else "stock"
	configuration.seeded_grid = false
	_open_solo_race(configuration)


func _on_arcade_rush_pressed() -> void:
	if _profile_load_refused and not _guest:
		_profile_status.text = "Arcade Rush refused: restore or recover the profile first."
		return
	if _profile_write_refused and not _guest:
		_profile_status.text = "Arcade Rush refused: profile is read-only. Resolve or reload the profile first."
		return
	if _refuse_while_pending("Arcade Rush"):
		return
	var course_id := _selected_course_id()
	var car_id := _selected_car_id()
	if course_id.is_empty() or car_id.is_empty() or not _profile.get("unlocked_car_ids", []).has(car_id):
		_course_status.visible = true
		_course_status.text = "Select a course and an unlocked car for Arcade Rush."
		return
	if ArcadeRushReferences.lookup(course_id, car_id).is_empty():
		_course_status.visible = true
		_course_status.text = "Arcade Rush timing is unavailable for this course and car."
		return
	FlowSceneScript.tutorial_enabled = false
	FlowSceneScript.selected_course_id = course_id
	FlowSceneScript.selected_car_id = car_id
	var configuration := EventConfig.default_config()
	configuration.mode = "arcade_rush"
	configuration.course_id = course_id
	configuration.car_id = car_id
	configuration.difficulty = EventConfig.DIFFICULTIES[_quick_race_difficulty.selected]
	configuration.participant_count = 1
	configuration.seeded_grid = false
	_open_solo_race(configuration)


func _open_solo_race(configuration: EventConfig.Config, session := SoloSession.EVENT) -> void:
	var title := "Tutorial" if session == SoloSession.TUTORIAL else String(MODE_TITLES.get(configuration.mode, "Race"))
	if _refuse_unusable_race_controls(title):
		return
	var packed := load(RACE_SCENE_PATH) as PackedScene
	var world := packed.instantiate() as RaceWorld
	world.event_config = configuration
	world.tutorial_enabled = session == SoloSession.TUTORIAL
	if _guest:
		if not world.bind_guest_profile():
			world.free()
			_course_status.visible = true
			_course_status.text = "Could not start a Guest race."
			return
	elif not _profile_write_refused and not _profile_load_refused:
		world.bind_solo_profile(_session, _profile)
	var changed := get_tree().change_scene_to_node(world)
	if changed != OK:
		world.free()
		_course_status.visible = true
		_course_status.text = "Could not start the race. " + error_string(changed)


func _on_practice_pressed() -> void:
	if (_profile_write_refused and not _guest) or _profile_load_refused:
		_profile_status.text = "Practice refused: resolve or restore the profile first."
		return
	var course_id := _selected_course_id()
	var car_id := _selected_car_id()
	if course_id.is_empty() or car_id.is_empty() or not _profile.get("unlocked_car_ids", []).has(car_id):
		_course_status.visible = true
		_course_status.text = "Practice needs a selected course and an unlocked garage car."
		return
	FlowSceneScript.tutorial_enabled = false
	FlowSceneScript.selected_course_id = course_id
	FlowSceneScript.selected_car_id = car_id
	var configuration := EventConfig.default_config()
	configuration.mode = "practice"
	configuration.course_id = course_id
	configuration.car_id = car_id
	configuration.participant_count = 1
	configuration.seeded_grid = false
	configuration.finish_policy = "free_run"
	_open_solo_race(configuration)


## The Tutorial is solo Practice on CourseTutorial.COURSE_ID with the opening
## tutorial over it (docs/GAME_DESIGN.md:238): like Practice it has no timer
## and writes no result. It uses the selected car when that car is in the
## garage, otherwise the default starter, so it always has a car.
func _on_tutorial_pressed() -> void:
	if (_profile_write_refused and not _guest) or _profile_load_refused:
		_profile_status.text = "Tutorial refused: resolve or restore the profile first."
		return
	var car_id := _selected_car_id()
	if not _profile.get("unlocked_car_ids", []).has(car_id):
		car_id = DEFAULT_CAR_ID
	FlowSceneScript.tutorial_enabled = false
	var configuration := EventConfig.default_config()
	configuration.mode = "practice"
	configuration.course_id = CourseTutorial.COURSE_ID
	configuration.car_id = car_id
	configuration.participant_count = 1
	configuration.seeded_grid = false
	configuration.finish_policy = "free_run"
	_open_solo_race(configuration, SoloSession.TUTORIAL)


func _on_licenses_pressed() -> void:
	# Profile ownership and Practice/Tutorial state are untouched.
	get_tree().change_scene_to_file(LICENSES_SCENE_PATH)


## A pending result lives only in memory, so quitting would lose it. The
## first press warns; a second press on the same result quits. Closing the
## window is not intercepted.
func _on_quit_pressed() -> void:
	var digest := PendingResults.pending_digest()
	if not digest.is_empty() and _quit_armed_digest != digest:
		_quit_armed_digest = digest
		_pending_discard_armed = ""
		_refresh_pending_banner("Quitting now loses this unsaved result. Export Result keeps a copy; press %s to quit anyway." % PENDING_QUIT_CONFIRM_TEXT)
		_quit_button.grab_focus()
		return
	AppQuit.request(get_tree())
