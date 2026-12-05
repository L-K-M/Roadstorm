class_name GamePlaceholder
extends Node3D
## Playable graybox Practice host for the single committed DriveLab instance.
##
## DriveLab retains ownership of physics, keyboard controls, camera, HUD and
## audio. This host observes completion, submits through GameFlow exactly once,
## and owns pause/confirmation navigation only.

const MENU_SCENE_PATH := "res://scenes/main_menu.tscn"
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const TutorialScript := preload("res://src/presentation/tutorial_prompts.gd")
const PracticeKeyboardPresetScript := preload("res://src/input/practice_keyboard_preset.gd")

@onready var _drive_lab: DriveLab = $DriveLab as DriveLab

var _diagnostic_label: Label
var _diagnostic_shown := ""
var _pause_layer: CanvasLayer
var _pause_panel: Control
var _pause_cover: Control
var _pause_status: Label
var _resume_button: Button
var _back_hint: Label
var _paused := false
var _controls_ready := false
var _auto_tick_before_pause := true
var _submitted := false
var _tutorial: TutorialPrompts
var _attempt_id := 0
var _elapsed_ticks := 0
var _drift_ticks := 0
var _drift_active_s := 0.0
var _max_slip := 0.0


func _ready() -> void:
	FlowSceneScript.ensure_flow()
	_build_overlay()
	if _drive_lab == null:
		push_error("[game] DriveLab instance is missing from scenes/game.tscn")
		_show_diagnostic("Driving Lab unavailable: DriveLab instance is missing")
		return
	var profile_snapshot := FlowSceneScript.profile_snapshot.duplicate(true)
	var has_valid_profile := FlowSceneScript.has_valid_profile
	var preset_result := PracticeKeyboardPresetScript.from_profile_snapshot(profile_snapshot, has_valid_profile)
	if not preset_result.ok:
		_drive_lab.set_auto_tick(false)
		_show_diagnostic("Practice keyboard controls refused: " + preset_result.message)
		return
	if not _drive_lab.set_keyboard_preset(preset_result.preset):
		_drive_lab.set_auto_tick(false)
		_show_diagnostic("Practice keyboard controls refused: DriveLab rejected the validated preset.")
		return
	_controls_ready = true
	# Must happen before the first physics tick: KEYBOARD samples live keys.
	_drive_lab.command_mode = DriveLab.CommandMode.KEYBOARD
	_drive_lab.reset_committed.connect(_on_drive_reset)
	_update_back_hint(preset_result.preset)
	_attempt_id = int(FlowSceneScript.flow.snapshot().attempt_id)
	# DriveLab owns its laboratory wall-event identity. Publish the selected
	# catalog car separately so J26 can tune this same instance without
	# reinterpreting the laboratory's stable impact-event identity.
	_drive_lab.set_meta(&"catalog_car_id", String(FlowSceneScript.flow.snapshot().car_id))
	_drive_lab.set_meta(&"flow_profile_id", String(FlowSceneScript.flow.snapshot().profile_id))
	FlowSceneScript.result_mode = GameFlow.Mode.PRACTICE
	if FlowSceneScript.tutorial_enabled:
		_tutorial = TutorialScript.new()
		_tutorial.name = "TutorialPrompts"
		_tutorial.lab = _drive_lab
		_tutorial.preset = preset_result.preset.copy()
		(_drive_lab.hud_layer as CanvasLayer).add_child(_tutorial)


## Losing focus pauses the active attempt and requires an explicit resume.
func _notification(what: int) -> void:
	if what != Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			and what != Node.NOTIFICATION_APPLICATION_FOCUS_OUT:
		return
	if _controls_ready and not _paused and not _submitted:
		_open_pause()


func _input(event: InputEvent) -> void:
	# Handle the current pause binding before GUI focus can consume it. Escape
	# remains a menu back action while paused, but may be bound to driving when
	# the car is active. Non-keyboard ui_cancel remains available as before.
	var pause := false
	if event is InputEventKey:
		var key := event as InputEventKey
		if key.pressed and not key.echo:
			var code := DriveLab.keyboard_event_code(key)
			if code != Key.KEY_NONE and _controls_ready and _drive_lab != null:
				pause = _drive_lab.keyboard_action_is_bound("pause", code)
			if not pause and (_paused or not _controls_ready):
				pause = event.is_action_pressed("ui_cancel")
	else:
		pause = event.is_action_pressed("ui_cancel")
	if pause:
		get_viewport().set_input_as_handled()
		_toggle_pause()
		return
	if event is InputEventKey and _controls_ready and not _paused and _drive_lab != null:
		var key := event as InputEventKey
		if _drive_lab.keyboard_code_is_driving(DriveLab.keyboard_event_code(key)):
			_drive_lab.handle_keyboard_event(key)
			get_viewport().set_input_as_handled()


func _toggle_pause() -> void:
	if _paused:
		_resume()
	else:
		_open_pause()


func _physics_process(_delta: float) -> void:
	if not _controls_ready or _drive_lab == null or _paused or _submitted:
		return
	_elapsed_ticks += 1
	_drift_active_s += _drive_lab.DT if _drive_lab.drift_phase != 0 else 0.0
	if _drive_lab.drift_phase != 0:
		_drift_ticks += 1
	_max_slip = maxf(_max_slip, _drive_lab.drift_slip_deg)
	_check_completion()


func _process(_delta: float) -> void:
	if not _controls_ready or _drive_lab == null:
		return
	if _drive_lab.failed:
		_show_diagnostic("Driving Lab failed: %s" % _failure_text(_drive_lab.failure_reason, "no reason recorded"))
	elif _drive_lab.halted:
		_check_completion()
		if not _submitted:
			_show_diagnostic("Driving Lab halted without a completable result: %s" % _failure_text(_drive_lab.halt_reason, "no reason recorded"))
	else:
		_show_diagnostic("")


func _check_completion() -> void:
	if _submitted or _drive_lab == null:
		return
	if not _drive_lab.completed and _drive_lab.halt_reason != "course limit reached":
		return
	_submitted = true
	_drive_lab.stop()
	var payload := {
		"attempt_id": _attempt_id,
		"outcome": GameFlow.Outcome.COMPLETED,
		"elapsed_ms": int(round(float(_elapsed_ticks) * _drive_lab.DT * 1000.0)),
		"finish_position": 1,
		"mode": FlowSceneScript.result_mode,
		"reward_eligible": false,
	}
	var decision := FlowSceneScript.flow.apply_event(GameFlow.Event.SUBMIT_RESULT, payload)
	if not decision.ok:
		# Never advance on refusal. This is a live diagnostic, not a result.
		_show_diagnostic("Result refused: " + String(decision.error))
		return
	FlowSceneScript.practice_result = {
		"top_speed_m_s": _drive_lab.max_speed_m_s,
		"distance_m": _drive_lab.total_accepted_motion_m,
		"drift_sustained_ticks": _drift_ticks,
		"max_drift_slip_deg": _max_slip,
		"drift_active_s": _drift_active_s,
	}
	get_tree().change_scene_to_file("res://scenes/results.tscn")


func _open_pause() -> void:
	if _drive_lab == null or _submitted:
		return
	_paused = true
	_auto_tick_before_pause = _drive_lab.is_auto_tick()
	_drive_lab.set_auto_tick(false)
	_drive_lab.set_keyboard_input_enabled(false)
	_drive_lab.stop()
	_pause_cover.visible = true
	_pause_panel.visible = true
	_pause_status.text = "Attempt %d paused. Restart abandons this attempt with no result or credits." % _attempt_id
	_resume_button.grab_focus()


func _resume() -> void:
	# Resume with no held keyboard controls from before or during pause.
	_drive_lab.set_keyboard_input_enabled(true)
	_paused = false
	_pause_cover.visible = false
	_pause_panel.visible = false
	_drive_lab.set_auto_tick(_auto_tick_before_pause)
	_drive_lab.start()


func _reset_car() -> void:
	if _drive_lab == null or _submitted:
		return
	if not _drive_lab.reset_to_authored_start():
		_pause_status.text = "Reset refused: " + _drive_lab.get_reset_error()
		return
	_resume()


func _on_drive_reset(_reset_count: int) -> void:
	_elapsed_ticks = 0
	_drift_ticks = 0
	_drift_active_s = 0.0
	_max_slip = 0.0


func _restart() -> void:
	# GameFlow has no racing restart event. A restart is explicitly an
	# abandonment followed by a fresh Join/Select/Ready/Start sequence, so the
	# old attempt can never submit a result and the new attempt ID is legal.
	var selected := FlowSceneScript.flow.snapshot()
	var abandoned := FlowSceneScript.flow.apply_event(GameFlow.Event.ABANDON)
	if not abandoned.ok:
		_pause_status.text = "Restart refused: " + String(abandoned.error)
		return
	for decision in [
		FlowSceneScript.flow.apply_event(GameFlow.Event.JOIN),
		FlowSceneScript.flow.apply_event(GameFlow.Event.SELECT_PROFILE, {
			"profile_id": String(selected.profile_id),
			"car_id": String(selected.car_id),
		}),
		FlowSceneScript.flow.apply_event(GameFlow.Event.SET_READY, {"ready_state": GameFlow.ReadyState.READY}),
		FlowSceneScript.flow.apply_event(GameFlow.Event.START_RACE),
	]:
		if not decision.ok:
			_pause_status.text = "Restart refused: " + String(decision.error)
			return
	get_tree().change_scene_to_file("res://scenes/game.tscn")


func _abandon() -> void:
	var decision := FlowSceneScript.flow.apply_event(GameFlow.Event.ABANDON)
	if decision.ok:
		get_tree().change_scene_to_file(MENU_SCENE_PATH)
	else:
		_pause_status.text = "Refused: " + String(decision.error)


## Public navigation retained for existing lab callers. It follows the same
## Abandon authority; it cannot award a result.
func return_to_menu() -> void:
	if not _paused:
		_open_pause()
	_abandon()


func _failure_text(reason: String, fallback: String) -> String:
	var trimmed := reason.strip_edges()
	return trimmed if not trimmed.is_empty() else fallback


func _build_overlay() -> void:
	_pause_layer = CanvasLayer.new()
	_pause_layer.name = "GameOverlay"
	add_child(_pause_layer)
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.name = "PauseCover"
	shade.color = Color(0.0, 0.0, 0.0, 0.72)
	_pause_layer.add_child(shade)
	_pause_cover = shade
	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_pause_layer.add_child(center)
	_pause_panel = PanelContainer.new()
	_pause_panel.custom_minimum_size = Vector2(620, 0)
	center.add_child(_pause_panel)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 12)
	_pause_panel.add_child(column)
	var title := Label.new()
	title.text = "Practice paused"
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 28)
	column.add_child(title)
	_pause_status = Label.new()
	_pause_status.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_pause_status.custom_minimum_size.x = 560
	column.add_child(_pause_status)
	for entry in [
		["Resume", _resume], ["Reset Car", _reset_car],
		["Restart", _restart], ["Abandon", _abandon],
		["Return to Menu", return_to_menu],
	]:
		var button := Button.new()
		button.name = String(entry[0])
		button.text = String(entry[0])
		button.custom_minimum_size.y = 44
		button.pressed.connect(entry[1])
		column.add_child(button)
		if button.name == "Resume":
			_resume_button = button
	_pause_cover.visible = false
	_pause_panel.visible = false

	var hint := Label.new()
	hint.name = "BackHint"
	hint.text = "Esc - pause / confirm"
	hint.position = Vector2(16, 12)
	hint.add_theme_font_override("font", FlowSceneScript.font())
	hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_pause_layer.add_child(hint)
	_back_hint = hint

	var diagnostic := Label.new()
	diagnostic.name = "Diagnostic"
	diagnostic.visible = false
	diagnostic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	diagnostic.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	diagnostic.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	diagnostic.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	diagnostic.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	diagnostic.add_theme_font_size_override("font_size", 28)
	diagnostic.add_theme_color_override("font_color", Color(1.0, 0.35, 0.3))
	diagnostic.add_theme_color_override("font_outline_color", Color(0.0, 0.0, 0.0))
	diagnostic.add_theme_constant_override("outline_size", 6)
	_pause_layer.add_child(diagnostic)
	_diagnostic_label = diagnostic


func _update_back_hint(p_preset: BindingPreset) -> void:
	if _back_hint == null:
		return
	var pause_code := int(p_preset.bindings["pause"][0])
	var pause_label := "Esc" if pause_code == Key.KEY_ESCAPE else PracticeKeyboardPresetScript.label_for_physical(pause_code)
	_back_hint.text = pause_label + " - pause / confirm"


func _show_diagnostic(message: String) -> void:
	if _diagnostic_label == null:
		return
	var trimmed := message.strip_edges()
	if trimmed == _diagnostic_shown:
		return
	_diagnostic_shown = trimmed
	_diagnostic_label.text = trimmed
	_diagnostic_label.visible = not trimmed.is_empty()
