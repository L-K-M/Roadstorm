class_name TutorialPrompts
extends Control
## Optional, non-blocking driving prompts over the existing DriveLab.
##
## Every advancement is based on measured laboratory telemetry. Reset uses the
## laboratory's committed-reset signal, not the availability of a menu button.

const DriftPhase := preload("res://src/simulation/drift_phase_model.gd")

const STEPS := [
	"Accelerate: hold %s or %s",
	"Brake: hold %s or %s",
	"Take a bend: steer with %s / %s",
	"Initiate drift above 12 m/s: steer and tap %s (handbrake) or brake",
	"Recover: let the car return to grip",
	"Reset: hold %s for one second, or choose Reset Car from Escape",
]

var lab: DriveLab
var step := 0
var completed_steps := 0
var skipped := false
var status_label: Label
var replay_button: Button
var skip_button: Button
var _last_speed := 0.0
var _last_heading := 0.0
var _drift_seen := false
var _initialized := false
var _last_reset_count := 0


func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_TOP_WIDE)
	offset_right = -32.0
	offset_bottom = 154.0
	offset_left = 32.0
	offset_top = 24.0
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	var panel := PanelContainer.new()
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	add_child(panel)
	var column := VBoxContainer.new()
	column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(column)
	status_label = Label.new()
	status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	column.add_child(status_label)
	var row := HBoxContainer.new()
	column.add_child(row)
	replay_button = Button.new()
	replay_button.text = "Replay"
	replay_button.pressed.connect(replay)
	row.add_child(replay_button)
	skip_button = Button.new()
	skip_button.text = "Skip"
	skip_button.pressed.connect(_skip)
	row.add_child(skip_button)
	if lab != null:
		_last_reset_count = lab.reset_count
		lab.reset_committed.connect(_on_reset_committed)
		lab.drift_phase_committed.connect(_observe_drift_phase)
	refresh()


func _key_label(code: Key) -> String:
	return OS.get_keycode_string(code)


func refresh() -> void:
	if status_label == null:
		return
	if skipped:
		status_label.text = "Tutorial skipped. Driving continues."
		return
	if step >= STEPS.size():
		status_label.text = "Tutorial complete: 6 measured steps."
		return
	var text: String = STEPS[step]
	if step == 0:
		text = text % [_key_label(Key.KEY_W), _key_label(Key.KEY_UP)]
	elif step == 1:
		text = text % [_key_label(Key.KEY_S), _key_label(Key.KEY_DOWN)]
	elif step == 2:
		text = text % [_key_label(Key.KEY_A), _key_label(Key.KEY_D)]
	elif step == 3:
		text = text % _key_label(Key.KEY_SPACE)
	elif step == 5:
		text = text % _key_label(Key.KEY_R)
	status_label.text = "%d/%d  %s" % [step + 1, STEPS.size(), text]


func _skip() -> void:
	skipped = true
	refresh()


func replay() -> void:
	skipped = false
	step = 0
	completed_steps = 0
	_drift_seen = false
	_initialized = false
	if lab != null:
		_last_reset_count = lab.reset_count
	refresh()


func _process(_delta: float) -> void:
	if lab == null or skipped or step >= STEPS.size():
		return
	if not _initialized:
		_last_speed = lab.state.speed_m_s()
		_last_heading = lab.state.heading_rad
		_initialized = true
		return
	var speed := lab.state.speed_m_s()
	var heading_delta := absf(angle_difference(_last_heading, lab.state.heading_rad))
	match step:
		0:
			if speed > _last_speed + 0.01:
				_advance()
		1:
			if speed < _last_speed - 0.05:
				_advance()
		2:
			if speed > 1.0 and heading_delta > 0.001:
				_advance()
		3, 4:
			_observe_drift_phase(lab.drift_phase)
		5:
			if lab.reset_count > _last_reset_count:
				_advance()
	_last_speed = speed
	_last_heading = lab.state.heading_rad


# Committed transition signals preserve drift and grip even when render frames
# are delayed; sampling the current phase also handles an already active drift.
func _observe_drift_phase(phase: int) -> void:
	if skipped:
		return
	if step == 3 and phase in [DriftPhase.Phase.ENTRY, DriftPhase.Phase.SUSTAINED]:
		_drift_seen = true
		_advance()
	elif step == 4 and _drift_seen and phase == DriftPhase.Phase.GRIP:
		_advance()


func _on_reset_committed(reset_count: int) -> void:
	_last_reset_count = reset_count
	# A reset changes speed and heading without the action being taught.
	_initialized = false
	if skipped:
		return
	if step == 4:
		# A reset restores grip without a driving recovery; require another drift.
		_drift_seen = false
		step = 3
		completed_steps = mini(completed_steps, step)
		refresh()
	elif step == 5:
		_advance()


func _advance() -> void:
	step += 1
	completed_steps += 1
	refresh()
