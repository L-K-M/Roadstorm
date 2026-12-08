class_name CourseTutorial
extends PanelContainer
## The opening tutorial on a real course (docs/GAME_DESIGN.md:238; PLAN.md
## M5.3 and M6.5): a short optional sequence over a solo Practice session in
## RaceWorld. Five steps, one action at a time; the first step teaches
## accelerating and then braking:
##
##   1 Accelerate to ACCELERATE_TARGET_KMH, then brake: the committed
##     forward speed drops by BRAKE_SPEED_LOSS_M_S on ticks that executed the
##     brake. Coasting, the handbrake, the throttle and a reset do not count.
##   2 Take a bend: the car's committed route distance passes the exit of a
##     bend whose entry it crossed during this step, on the road the whole
##     way and without a reset. Bends are the course's sections that turn by
##     at least BEND_MIN_TURN_DEG.
##   3 Drift: the committed drift phase (RaceDriftPhase, published by the
##     simulation every tick) is entry or sustained.
##   4 Recover: the drift ends because the player let go of the steering
##     (DriftPhaseModel's STEERING_UNWIND_RECOVERY) and the phase then returns
##     to grip (GRIP_RESTORED). Any other end of the drift sends the player
##     back to step 3, because the taught action did not end it: a reset (it
##     restores grip at once), a major impact, too little speed, leaving the
##     ground, contact with another car, or a transition the tutorial cannot
##     classify. Once the steering was released, an impact during the
##     recovery window (the phase stays RECOVERY) does not undo it.
##   5 Reset: a manual reset is committed (the held reset binding or the
##     pause menu's Reset Car). An automatic recovery does not count.
##
## Every step reads the car's committed state after a fixed tick, never a
## key, so it advances identically whatever the render cadence. The node
## shows the prompt for the bindings of the device used last; RaceWorld
## owns the input, the pause menu (Replay Tutorial, Skip Tutorial) and when
## a tick is observed. This node never changes the simulation.
##
## In the route-locked kinematic backend the car follows the road's
## curvature by itself, so step 2 measures that the bend was driven through
## on the road and cannot measure steering skill; steering moves the car
## across the road. The drift entry speed and steering rules are
## DriftPhaseModel's; the drift is not tied to a place on the course.

const DriftPhase := preload("res://src/simulation/drift_phase_model.gd")
const RaceDrift := preload("res://src/race/race_drift_phase.gd")
const DriftZones := preload("res://src/course/course_drift_zones.gd")
const Labels := preload("res://src/input/binding_labels.gd")

## Riviera Run's opening fits the five steps in its first 1.6 km (section
## data in content/courses/riviera_run.json, measured on the 8 m sampled
## table): 01_start is a flat 350 m straight, 16 m wide, for accelerating and
## braking; 02_coast_sweeper_west, the first bend, turns 88 degrees at a
## 129 m minimum radius and 15 to 16 m wide, the widest bend of the course
## (only 11_cliff_sweeper_north, at 139 m, is gentler) and an authored
## drift zone (content/courses/drift_zones/riviera_run.json); after the
## village corners and the 563 m acceleration straight,
## 08_cliff_sweeper_south is the next drift zone. Every step works on any
## course; only the menu's Tutorial entry picks this one.
const COURSE_ID := "course.riviera_run"
const STEP_COUNT := 5
## Above DriftPhaseModel's 12 m/s (43.2 km/h) entry speed, so a player who
## completes step 1 has felt the speed a drift needs.
const ACCELERATE_TARGET_KMH := 50.0
## About half a second of full braking for the stock cars (about 9 m/s2).
const BRAKE_SPEED_LOSS_M_S := 4.0
const BRAKE_INPUT_MIN := 0.5
const BEND_MIN_TURN_DEG := 30.0
const BEND_STATION_EPSILON_M := 1e-6
const KMH_PER_M_S := 3.6
const MPH_PER_M_S := 2.2369362920544
## Fixed controller axes (BindingPreset remaps buttons only).
const PAD_THROTTLE := "RT"
const PAD_BRAKE := "LT"
const PAD_STEER := "the left stick"
## Panel layout at HUD scale 1 in the 1920x1080 canvas, at the bottom
## centre; set_hud_scale multiplies every value.
const BASE_HALF_WIDTH := 560.0
const BASE_BOTTOM_MARGIN := 36.0
const BASE_LABEL_WIDTH := 1080.0
const BASE_PADDING := 14.0
const BASE_BORDER := 3
const BASE_CORNER_RADIUS := 6
const BASE_SEPARATION := 6
const BASE_OUTLINE := 4
const HEADER_FONT_SIZE := 22
const PROMPT_FONT_SIZE := 30
const HINT_FONT_SIZE := 20
## Tick.drift_event when the phase changed for a reason the tutorial could
## not reproduce (not a DriftPhaseModel.Event value).
const UNCLASSIFIED := -1

enum Stage { ACCELERATE, BRAKE, BEND, DRIFT, RECOVER, RESET, COMPLETE, SKIPPED }

const STAGE_BY_NAME := {
	"accelerate": Stage.ACCELERATE, "brake": Stage.BRAKE, "bend": Stage.BEND,
	"drift": Stage.DRIFT, "recover": Stage.RECOVER, "reset": Stage.RESET,
	"complete": Stage.COMPLETE, "skipped": Stage.SKIPPED,
}
const STEP_TITLES := ["Accelerate and brake", "Take a bend", "Drift", "Recover", "Reset"]


## One committed tick of the tutorial's car, read after the simulation step.
class Tick extends RefCounted:
	var forward_speed_m_s := 0.0
	var brake := 0.0
	var drift_phase: int = DriftPhase.Phase.GRIP
	## Why the drift phase changed on this tick (DriftPhaseModel.Event):
	## NONE when it did not change (or changed without an event, as a contact
	## reset does), UNCLASSIFIED when the tutorial cannot tell.
	var drift_event: int = DriftPhase.Event.NONE
	var distance_m := 0.0
	var on_road := true
	var recoveries := 0
	var manual_resets := 0
	# What the simulation's next drift proposal reads
	# (RaceSimulation._propose_drift): the committed car, drift state, previous
	# forward speed and contact flag. On an ordinary kinematic tick, the car
	# and drift state are replaced, so these references retain the inputs.
	# Recovery can mutate the car in place and is handled before replay.
	var _car: CarState = null
	var _drift_state: DriftPhase.State = null
	var _previous_forward_speed_m_s := 0.0
	var _drift_contact := false

	## `p_previous` is the tick observed just before, or null for a baseline.
	static func read(p_simulation: RaceSimulation, p_participant_id: String, p_previous: Tick = null) -> Tick:
		var runtime: RaceSimulation.CarRuntime = p_simulation.cars[p_participant_id]
		var tick := Tick.new()
		tick.forward_speed_m_s = runtime.car.forward_speed_m_s()
		tick.brake = runtime.executed_command.brake
		tick.drift_phase = runtime.drift_phase
		tick.distance_m = runtime.distance_m
		tick.on_road = bool(runtime.last_rules.get("on_corridor", true))
		tick.recoveries = runtime.recovery_count
		# Solo Practice has one car, so the count is this car's.
		tick.manual_resets = p_simulation.manual_reset_count
		tick._car = runtime.car
		tick._drift_state = runtime.drift_phase_state
		tick._previous_forward_speed_m_s = runtime.previous_forward_speed_m_s
		tick._drift_contact = runtime.drift_contact
		if p_previous != null and p_previous.drift_phase != tick.drift_phase:
			tick.drift_event = p_previous._event_into(runtime)
		return tick

	## The simulation publishes the drift phase but not why it changed, so the
	## reason is recomputed: the same pure proposal from the inputs this tick
	## started with and the command it executed. It counts only if it
	## reproduces the committed phase.
	func _event_into(p_runtime: RaceSimulation.CarRuntime) -> int:
		if _car == null or _drift_state == null or p_runtime.drift_tuning == null:
			return UNCLASSIFIED
		var result := RaceDrift.propose(_car, p_runtime.executed_command, _drift_state,
			_previous_forward_speed_m_s, _drift_contact, p_runtime.drift_tuning)
		if not bool(result.get("ok", false)) or result["proposal"].phase != p_runtime.drift_phase:
			return UNCLASSIFIED
		return result["proposal"].event


## The step rules, pure: committed ticks in, the current stage out.
class Steps extends RefCounted:
	var stage: int = Stage.ACCELERATE
	## Bends as (entry station, exit station) in metres.
	var bends: Array[Vector2] = []
	var lap_length_m := 0.0
	var brake_loss_m_s := 0.0
	## The bend whose entry the car crossed on the road during step 2.
	var active_bend := -1
	## The bend that completed step 2.
	var last_bend := -1
	## Step 4: the drift ended because the steering was released.
	var unwound := false
	var _previous: Tick = null

	func restart(p_baseline: Tick) -> void:
		stage = Stage.ACCELERATE
		brake_loss_m_s = 0.0
		active_bend = -1
		last_bend = -1
		unwound = false
		_previous = p_baseline

	## The tick the next `advance` compares against; the next tick's drift
	## event is read relative to it.
	func previous() -> Tick:
		return _previous

	func skip() -> void:
		stage = Stage.SKIPPED
		active_bend = -1

	## Apply one committed tick; true when the stage changed.
	func advance(p_tick: Tick) -> bool:
		var previous := _previous
		_previous = p_tick
		if previous == null or stage in [Stage.COMPLETE, Stage.SKIPPED]:
			return false
		var reset := p_tick.recoveries != previous.recoveries
		var before := stage
		match stage:
			Stage.ACCELERATE:
				if p_tick.forward_speed_m_s >= ACCELERATE_TARGET_KMH / KMH_PER_M_S:
					stage = Stage.BRAKE
			Stage.BRAKE:
				# Only forward speed lost while the brake was executed; a
				# reset's drop to recovery speed is not braking.
				if not reset and p_tick.brake >= BRAKE_INPUT_MIN and previous.forward_speed_m_s > 0.0:
					brake_loss_m_s += maxf(0.0, previous.forward_speed_m_s - maxf(p_tick.forward_speed_m_s, 0.0))
				if brake_loss_m_s >= BRAKE_SPEED_LOSS_M_S:
					stage = Stage.BEND
			Stage.BEND:
				_advance_bend(previous, p_tick, reset)
			Stage.DRIFT:
				if not reset and p_tick.drift_phase in [DriftPhase.Phase.ENTRY, DriftPhase.Phase.SUSTAINED]:
					stage = Stage.RECOVER
					unwound = false
			Stage.RECOVER:
				_advance_recover(previous, p_tick, reset)
			Stage.RESET:
				if reset and p_tick.manual_resets != previous.manual_resets:
					stage = Stage.COMPLETE
		return stage != before

	## Step 4 accepts one path: the drift continues (entry to sustained), the
	## player lets go of the steering, then grip is restored. Every other
	## phase change, and a reset, is a drift that ended without the taught
	## action, so the player drifts again.
	func _advance_recover(p_previous: Tick, p_tick: Tick, p_reset: bool) -> void:
		if not p_reset and p_tick.drift_phase == p_previous.drift_phase:
			return
		# The phase changed (or the car was reset): why decides.
		var event := p_tick.drift_event
		if not p_reset and event == DriftPhase.Event.DRIFT_SUSTAINED:
			return
		if not p_reset and event == DriftPhase.Event.STEERING_UNWIND_RECOVERY:
			unwound = true
			return
		if not p_reset and unwound and event == DriftPhase.Event.GRIP_RESTORED:
			stage = Stage.RESET
			return
		stage = Stage.DRIFT
		unwound = false

	func _advance_bend(p_previous: Tick, p_tick: Tick, p_reset: bool) -> void:
		if p_reset or not p_tick.on_road:
			active_bend = -1
			return
		if active_bend >= 0 and _crossed(p_previous.distance_m, p_tick.distance_m, bends[active_bend].y):
			last_bend = active_bend
			active_bend = -1
			stage = Stage.DRIFT
			return
		for index in bends.size():
			if _crossed(p_previous.distance_m, p_tick.distance_m, bends[index].x):
				active_bend = index

	## Whether forward travel from `p_from` to `p_to` (continuous race
	## distance) passed `p_station` on some lap.
	func _crossed(p_from: float, p_to: float, p_station: float) -> bool:
		if p_to <= p_from or lap_length_m <= 0.0:
			return false
		var passed := floorf((p_to - p_station) / lap_length_m) * lap_length_m + p_station
		return p_from < passed


var steps := Steps.new()
var error := ""
var _hud_scale := 1.0
var _style: StyleBoxFlat
var _column: VBoxContainer
var _header: Label
var _prompt: Label
var _hint: Label


func _init() -> void:
	name = "CourseTutorial"
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	anchor_left = 0.5
	anchor_right = 0.5
	anchor_top = 1.0
	anchor_bottom = 1.0
	grow_horizontal = Control.GROW_DIRECTION_BOTH
	grow_vertical = Control.GROW_DIRECTION_BEGIN
	_style = StyleBoxFlat.new()
	_style.bg_color = Color(0.04, 0.06, 0.12, 0.82)
	_style.border_color = Color(1.0, 0.78, 0.2)
	add_theme_stylebox_override("panel", _style)
	_column = VBoxContainer.new()
	_column.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_column)
	_header = _line(_column, "Header", Color(1.0, 0.82, 0.3))
	_prompt = _line(_column, "Prompt", Color.WHITE)
	_hint = _line(_column, "Hint", Color(0.8, 0.86, 0.95))
	_apply_layout()


func _line(p_parent: Control, p_name: String, p_color: Color) -> Label:
	var label := Label.new()
	label.name = p_name
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_color_override("font_color", p_color)
	label.add_theme_color_override("font_outline_color", Color.BLACK)
	p_parent.add_child(label)
	return label


## Scales the tutorial prompt's fonts, spacing and borders with the solo HUD
## setting. Returns false for a non-finite or non-positive scale.
func set_hud_scale(p_scale: float) -> bool:
	if not is_finite(p_scale) or p_scale <= 0.0:
		return false
	_hud_scale = p_scale
	_apply_layout()
	return true


func _apply_layout() -> void:
	var factor := _hud_scale
	offset_left = -BASE_HALF_WIDTH * factor
	offset_right = BASE_HALF_WIDTH * factor
	offset_top = -BASE_BOTTOM_MARGIN * factor
	offset_bottom = -BASE_BOTTOM_MARGIN * factor
	_style.set_border_width_all(maxi(1, roundi(BASE_BORDER * factor)))
	_style.set_corner_radius_all(roundi(BASE_CORNER_RADIUS * factor))
	_style.set_content_margin_all(BASE_PADDING * factor)
	_column.add_theme_constant_override("separation", roundi(BASE_SEPARATION * factor))
	for pair: Array in [[_header, HEADER_FONT_SIZE], [_prompt, PROMPT_FONT_SIZE], [_hint, HINT_FONT_SIZE]]:
		var label: Label = pair[0]
		label.custom_minimum_size.x = BASE_LABEL_WIDTH * factor
		label.add_theme_font_size_override("font_size", maxi(1, roundi(int(pair[1]) * factor)))
		label.add_theme_constant_override("outline_size", roundi(BASE_OUTLINE * factor))


## The bends of the course `p_table` samples; false, with `error`, when it
## has none.
func set_course(p_table: RoadArcSampler.Table) -> bool:
	steps.bends = bends_for(p_table)
	steps.lap_length_m = p_table.total_length_m
	error = "" if not steps.bends.is_empty() else "the course has no bend of at least %d degrees" % int(BEND_MIN_TURN_DEG)
	return error.is_empty()


## Start again at step 1 from the car's current committed state.
func restart(p_simulation: RaceSimulation, p_participant_id: String) -> void:
	steps.restart(Tick.read(p_simulation, p_participant_id))


## Read the tick the simulation just committed; true when the stage changed.
func observe(p_simulation: RaceSimulation, p_participant_id: String) -> bool:
	return steps.advance(Tick.read(p_simulation, p_participant_id, steps.previous()))


func skip() -> void:
	steps.skip()


func is_active() -> bool:
	return steps.stage not in [Stage.COMPLETE, Stage.SKIPPED]


func is_complete() -> bool:
	return steps.stage == Stage.COMPLETE


## Show the current stage for `p_preset`, the preset of the device used last.
func show_prompts(p_preset: BindingPreset, p_imperial: bool) -> void:
	var lines := prompt_lines(steps.stage, p_preset, p_imperial)
	_header.text = lines[0]
	_prompt.text = lines[1]
	_hint.text = lines[2]


## Machine-checkable state for tests and labs.
func report() -> Dictionary:
	var bends: Array = []
	for bend in steps.bends:
		bends.append([bend.x, bend.y])
	return {
		"stage": STAGE_BY_NAME.find_key(steps.stage), "step": step_number(steps.stage), "steps": STEP_COUNT,
		"header": _header.text, "prompt": _prompt.text, "hint": _hint.text,
		"bends": bends, "active_bend": steps.active_bend, "last_bend": steps.last_bend,
		"unwound": steps.unwound, "hud_scale": _hud_scale,
		"drift_event": steps.previous().drift_event if steps.previous() != null else DriftPhase.Event.NONE,
	}


## 1 to STEP_COUNT for a step, 0 after the tutorial ended or was skipped.
static func step_number(p_stage: int) -> int:
	match p_stage:
		Stage.ACCELERATE, Stage.BRAKE: return 1
		Stage.BEND: return 2
		Stage.DRIFT: return 3
		Stage.RECOVER: return 4
		Stage.RESET: return 5
	return 0


## Header, prompt and hint for `p_stage` with `p_preset`'s bindings: a
## keyboard preset names its keys, a controller preset its buttons and the
## fixed sticks and triggers.
static func prompt_lines(p_stage: int, p_preset: BindingPreset, p_imperial: bool) -> PackedStringArray:
	var preset := p_preset if p_preset != null else BindingPreset.keyboard_default()
	var pad := preset.device_kind == PlayerRoster.Device.DeviceKind.GAMEPAD
	var pause := Labels.binding_label(preset, "pause")
	var step := step_number(p_stage)
	# Only a step (1 to STEP_COUNT) has a title; COMPLETE and SKIPPED set
	# their own header below.
	var header := ""
	if step > 0:
		header = "TUTORIAL  Step %d of %d: %s" % [step, STEP_COUNT, STEP_TITLES[step - 1]]
	var hint := "Pause (%s) to replay, skip or leave the tutorial." % pause
	var text := ""
	match p_stage:
		Stage.ACCELERATE:
			text = "Accelerate: hold %s until you reach %s." % [
				PAD_THROTTLE if pad else Labels.binding_labels(preset, "throttle", " or "),
				_speed_text(ACCELERATE_TARGET_KMH / KMH_PER_M_S, p_imperial)]
		Stage.BRAKE:
			text = "Brake: hold %s to slow down." % (PAD_BRAKE if pad else Labels.binding_labels(preset, "brake", " or "))
		Stage.BEND:
			text = "Take the next bend and stay on the road all the way through. Steer with %s." % (
				PAD_STEER if pad else _steer_keys(preset))
		Stage.DRIFT:
			text = "Drift: above %s, %s and tap %s (handbrake) or %s (brake)." % [
				_speed_text(DriftPhase.ENTRY_SPEED_DESIGN_MIN_M_S, p_imperial),
				"steer with " + PAD_STEER if pad else "hold a steering key",
				Labels.binding_labels(preset, "handbrake", " or "),
				PAD_BRAKE if pad else Labels.binding_label(preset, "brake")]
		Stage.RECOVER:
			text = "Recover: %s until the tires grip again." % (
				"center " + PAD_STEER if pad else "let go of the steering")
		Stage.RESET:
			text = "Reset: hold %s for one second, or pause (%s) and choose Reset Car." % [
				Labels.binding_labels(preset, "reset", " or "), pause]
		Stage.COMPLETE:
			header = "TUTORIAL COMPLETE"
			text = "All five steps done. Keep driving, replay the tutorial, or return to the menu."
			hint = "Pause (%s) for Replay Tutorial or Return to Menu." % pause
		Stage.SKIPPED:
			header = "TUTORIAL SKIPPED"
			text = "Practice continues without the steps."
			hint = "Pause (%s) for Replay Tutorial or Return to Menu." % pause
	return PackedStringArray([header, text, hint])


## Pairs the steering keys by position: "A / D or Left / Right".
static func _steer_keys(p_preset: BindingPreset) -> String:
	var left: Array = p_preset.bindings.get("steer_left", [])
	var right: Array = p_preset.bindings.get("steer_right", [])
	var pairs: Array[String] = []
	for index in mini(left.size(), right.size()):
		pairs.append("%s / %s" % [Labels.binding_label(p_preset, "steer_left", index), Labels.binding_label(p_preset, "steer_right", index)])
	return " or ".join(pairs) if not pairs.is_empty() else Labels.UNBOUND


## A speed rounded up in the player's units, so the shown value is reached
## no earlier than the real threshold.
static func _speed_text(p_m_s: float, p_imperial: bool) -> String:
	if p_imperial:
		return "%d mph" % ceili(p_m_s * MPH_PER_M_S - 1e-6)
	return "%d km/h" % ceili(p_m_s * KMH_PER_M_S - 1e-6)


## Each section of the road table whose sampled heading turns by at least
## BEND_MIN_TURN_DEG, as (start, end) stations: the turn is measured as
## CourseDriftZones measures drift zones, on the same table RaceWorld uses.
static func bends_for(p_table: RoadArcSampler.Table) -> Array[Vector2]:
	var bends: Array[Vector2] = []
	var samples: Array = p_table.samples
	for record: Dictionary in p_table.span_tables:
		var start := float(record["start_s"])
		var end := float(record["end_s"])
		var turn := 0.0
		var heading := 0.0
		var found := false
		for sample: Dictionary in samples:
			var station := float(sample["s"])
			if station < start - BEND_STATION_EPSILON_M or station > end + BEND_STATION_EPSILON_M:
				continue
			var sample_heading := DriftZones.heading_for_tangent(sample["forward_tangent"])
			if found:
				turn += wrapf(sample_heading - heading, -PI, PI)
			heading = sample_heading
			found = true
		if absf(rad_to_deg(turn)) >= BEND_MIN_TURN_DEG:
			bends.append(Vector2(start, end))
	return bends
