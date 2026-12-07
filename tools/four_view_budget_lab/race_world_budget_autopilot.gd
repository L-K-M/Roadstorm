class_name RaceWorldBudgetAutopilot
extends RefCounted
## Deterministic synthetic input for the RaceWorld four-view budget lab.
##
## Every local seat is a gamepad seat with the default slot settings. Each
## committed tick the autopilot reads the seat car's own ClassicPlanner, as
## `RaceWorld._lab_command()` does for the solo lab driver, and turns its
## steer and handbrake decision into a raw gamepad frame with full throttle.
## The frame then goes through the real `LocalRaceControls` path (router,
## slot normalizer, lifecycle), so the simulation sees ordinary local input.
##
## Seats start staggered: seat `k` (panel order) holds neutral input for
## `k * stagger_ticks` running ticks after GO. The four views are therefore
## spread around the lap instead of showing one pack from four angles. Seats
## listed in `rear_seats` hold the rear view for `REAR_HOLD_TICKS` of every
## `REAR_PERIOD_TICKS`, so backward views are sampled as well.
##
## The binding preset deadzone is 0 so the planner's small steering
## corrections survive the router; every other setting is the roster default.
## Nothing here reads a clock, the OS or a random source: equal simulation
## states give equal frames, however ticks are batched into rendered frames.

const SCHEMA := "roadstorm.race_world_budget.autopilot.v1"
const DEFAULT_STAGGER_TICKS := 600
const REAR_PERIOD_TICKS := 1200
const REAR_HOLD_TICKS := 180
const AUTOPILOT_DEADZONE := 0.0

var stagger_ticks := DEFAULT_STAGGER_TICKS
var rear_seats: Array[int] = []
var _slots: Array[int] = []
var _rear_button_mask := 0
var _running_ticks := 0
var _frames_issued := 0


## Builds a validated local exhibition config with `p_players` gamepad seats
## on one course. Returns null and sets `error` in `p_out` on refusal.
static func make_config(p_course_id: String, p_players: int, p_car_id: String, p_camera_modes: Array, p_out: Dictionary) -> LocalRaceConfig:
	var course_revision := ""
	var courses: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/courses/catalog.json"))
	if courses is Dictionary:
		for entry: Dictionary in courses.get("entries", []):
			if str(entry.get("course_id", "")) == p_course_id:
				course_revision = str(entry["revision"])
	var car_revision := ""
	var cars: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/catalog.json"))
	if cars is Dictionary:
		for entry: Dictionary in cars.get("entries", []):
			if str(entry.get("car_id", "")) == p_car_id:
				car_revision = str(entry["revision"])
	if course_revision.is_empty() or car_revision.is_empty():
		p_out["error"] = "catalog has no %s or %s" % [p_course_id, p_car_id]
		return null
	var players: Array = []
	for slot in range(p_players):
		var device := PlayerRoster.Device.gamepad(slot, "budget-pad-%d" % slot, "Budget Pad %d" % slot)
		var settings := PlayerRoster.SlotSettings.new()
		if slot < p_camera_modes.size():
			settings.camera_mode = str(p_camera_modes[slot])
		var preset := BindingPreset.gamepad_default().to_dictionary()
		preset["deadzone"] = AUTOPILOT_DEADZONE
		players.append({
			"slot": slot, "device_id": device.id(), "device_kind": "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": p_car_id, "car_revision": car_revision, "ready": true,
			"settings": settings.to_dictionary(),
			"binding_preset": preset,
			"control_preference": PlayerRoster.ControlPreference.built_in(device.default_mapping_id(), AUTOPILOT_DEADZONE).to_dictionary(),
		})
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": p_course_id, "course_revision": course_revision,
		"host_slot": 0, "players": players, "stock_loaners": true, "career_rewards": false,
	})
	if not checked.ok:
		p_out["error"] = "local config refused: " + checked.message
		return null
	return checked.config


func bind(p_race: RaceWorld) -> void:
	_slots.clear()
	for slot: int in p_race._participant_for_slot:
		_slots.append(slot)
	_slots.sort()
	_rear_button_mask = 0
	for button: int in BindingPreset.gamepad_default().bindings["rear_view"]:
		_rear_button_mask |= 1 << button
	_running_ticks = 0
	_frames_issued = 0


## Raw frames for the next committed tick. Call once per tick, before
## `RaceWorld.advance_fixed_tick(null, frames)`.
func frames_for_next_tick(p_race: RaceWorld) -> Dictionary:
	var out := neutral_frames()
	var simulation := p_race.simulation
	var running := simulation.state.phase == RaceSimulation.RaceState.Phase.RUNNING
	for index in _slots.size():
		var slot := _slots[index]
		var frame: Dictionary = out[slot]
		if running and _running_ticks >= index * stagger_ticks:
			var id := str(p_race._participant_for_slot[slot])
			var participant: RaceSimulation.RaceState.RaceParticipant = simulation.state.participant(id)
			var runtime: RaceSimulation.CarRuntime = simulation.cars[id]
			var plan := runtime.planner.plan(simulation._observation(participant, runtime), runtime.personality)
			if plan.command != null:
				frame["steer"] = clampf(plan.command.steer, -1.0, 1.0)
				frame["throttle"] = 1.0
				frame["handbrake"] = plan.command.handbrake > 0.5
			if rear_seats.has(index) and (_running_ticks % REAR_PERIOD_TICKS) >= REAR_PERIOD_TICKS - REAR_HOLD_TICKS:
				frame["buttons"] = _rear_button_mask
		out[slot] = frame
	if running:
		_running_ticks += 1
	_frames_issued += 1
	return out


func neutral_frames() -> Dictionary:
	var out := {}
	for slot in _slots:
		out[slot] = InputRouter.neutral_frame()
	return out


func running_ticks() -> int:
	return _running_ticks


func snapshot() -> Dictionary:
	return {
		"schema": SCHEMA, "stagger_ticks": stagger_ticks, "rear_seats": rear_seats.duplicate(),
		"rear_period_ticks": REAR_PERIOD_TICKS, "rear_hold_ticks": REAR_HOLD_TICKS,
		"deadzone": AUTOPILOT_DEADZONE, "throttle": 1.0, "steer_source": "seat ClassicPlanner",
		"running_ticks": _running_ticks, "frames_issued": _frames_issued,
	}
