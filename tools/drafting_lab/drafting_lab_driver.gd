class_name DraftingLabDriver
extends RefCounted
## Black-box helpers and pure-model checks for the M1.3/M1.7 drafting slice.
##
## This driver never re-implements drafting math. It builds explicit
## `CarState`, `DriverCommand`, `DraftingModel.State` and `Tuning` values,
## calls the real `DraftingModel.propose()`, and compares measured
## invariants, paired runs and replays. Failures are collected rather than
## pushed through engine errors so the validator can emit machine-readable
## results and control its exit code.

const DraftingModel = preload("res://src/simulation/drafting_model.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")
const ArcadeMotorScript = preload("res://src/simulation/arcade_motor.gd")

const FLOAT_TOLERANCE := 1e-9
const VECTOR_TOLERANCE := 1e-7

## One named case with its own counters so the runner can report exact totals.
class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}


	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)


	func check_eq(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append(
				"%s (actual=%s expected=%s)" % [message, str(actual), str(expected)]
			)


	func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
			failures.append(
				"%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance]
			)


	func check_between(value: float, low: float, high: float, message: String) -> void:
		checks += 1
		if is_nan(value) or is_inf(value) or value < low - 1e-9 or value > high + 1e-9:
			failures.append(
				"%s (value=%s range=[%s,%s])" % [message, value, low, high]
			)


	func measure(key: String, value) -> void:
		measurements[key] = value


	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


# --- Input builders ---------------------------------------------------------


func default_tuning() -> DraftingModel.Tuning:
	return DraftingModel.Tuning.new()


## Build a model tuning from one starter car `handling.drafting` block. The
## block is the authored source of the geometry/timing values; this helper is
## the lab's explicit mapping and refuses a missing or malformed member by
## leaving the corresponding design default in place only when the member is
## absent. A present but non-finite member makes the tuning invalid, which the
## caller observes through `is_valid()`.
func tuning_from_drafting_block(block: Dictionary) -> DraftingModel.Tuning:
	var tuning := DraftingModel.Tuning.new()
	if block.is_empty():
		return tuning
	tuning.min_gap_m = float(block.get("min_gap_m", tuning.min_gap_m))
	tuning.max_gap_m = float(block.get("max_gap_m", tuning.max_gap_m))
	tuning.cone_deg = float(block.get("cone_deg", tuning.cone_deg))
	tuning.lateral_separation_m = float(
		block.get("lateral_separation_m", tuning.lateral_separation_m)
	)
	tuning.eligible_s = float(block.get("eligible_s", tuning.eligible_s))
	tuning.fade_s = float(block.get("fade_s", tuning.fade_s))
	tuning.max_drag_reduction = float(
		block.get("max_drag_reduction", tuning.max_drag_reduction)
	)
	tuning.stackable = bool(block.get("stackable", tuning.stackable))
	return tuning


## Build one real motor tuning from a starter car recipe's `handling` block.
## This is the laboratory's explicit stock-car mapping: the acceleration
## curve, braking, drag, yaw and damping values come from the authored
## content, and the drafting block is deliberately not read here. The result
## is validated by `ArcadeMotor.MotorTuning.is_valid()` before use.
func motor_tuning_from_recipe(recipe: Dictionary) -> ArcadeMotorScript.MotorTuning:
	var handling: Dictionary = recipe.get("handling", {})
	var curve: Array = []
	for point in handling.get("acceleration_curve", []):
		if typeof(point) != TYPE_DICTIONARY:
			continue
		curve.append(
			ArcadeMotorScript.SpeedAccelerationPoint.make(
				float(point.get("speed_m_s", 0.0)),
				float(point.get("acceleration_m_s2", 0.0))
			)
		)
	var drag: Dictionary = handling.get("drag", {})
	var yaw: Dictionary = handling.get("yaw_gain", {})
	var damping: Dictionary = handling.get("lateral_damping", {})
	return ArcadeMotorScript.MotorTuning.make(
		curve,
		float(handling.get("braking_acceleration_m_s2", 0.0)),
		float(drag.get("aerodynamic", 0.0)),
		float(drag.get("rolling", 0.0)),
		float(yaw.get("grip", 0.0)),
		float(handling.get("max_yaw_rate_rad_s", INF)),
		float(damping.get("grip_per_s", 0.0)),
		float(handling.get("reverse_trigger_speed_m_s", 1.0)),
		float(handling.get("reverse_hold_time_s", 0.3)),
		float(handling.get("reverse_acceleration_m_s2", 0.0)),
		float(handling.get("reverse_top_speed_m_s", 0.0)),
		float(yaw.get("drift", 0.0)),
		float(damping.get("drift_per_s", 0.0)),
		0.0,
		0.0,
		0.0
	)


func make_car(
	position_m: Vector2,
	heading_rad: float = 0.0,
	velocity_m_s: Vector2 = Vector2.ZERO,
	grounded: bool = true
) -> CarState:
	var state := CarStateScript.new()
	state.position_m = position_m
	state.heading_rad = heading_rad
	state.velocity_m_s = velocity_m_s
	state.grounded = grounded
	return state


## Leader at the origin with a heading, used as the wake reference.
func make_leader(heading_rad: float = 0.0) -> CarState:
	return make_car(Vector2.ZERO, heading_rad)


## Follower `gap_m` behind and `lateral_m` to the right of a heading-0 leader
## at the origin. Negative gap places the follower ahead of the leader.
func make_follower(gap_m: float, lateral_m: float = 0.0) -> CarState:
	return make_car(Vector2(lateral_m, -gap_m))


func fresh_state() -> DraftingModel.State:
	return DraftingModel.State.new()


func new_case(p_name: String) -> Case:
	var lab_case := Case.new()
	lab_case.name = p_name
	return lab_case


## One real model evaluation.
func advance(follower: CarState, leader: CarState, state: DraftingModel.State, tuning: DraftingModel.Tuning) -> DraftingModel.Proposal:
	return DraftingModel.propose(follower, leader, state, tuning, DraftingModel.DT)


## Drive one follower/leader pair through a list of (gap, lateral) positions,
## feeding each proposal state into the next call. Returns every proposal.
func run_positions(
	follower: CarState,
	leader: CarState,
	positions: Array,
	state: DraftingModel.State,
	tuning: DraftingModel.Tuning
) -> Array:
	var proposals := []
	for position in positions:
		follower.position_m = position
		var proposal = advance(follower, leader, state, tuning)
		proposals.append(proposal)
		if proposal != null:
			state = proposal.state
	return proposals


# --- Snapshots --------------------------------------------------------------


func snapshot_state(state) -> Dictionary:
	if state == null:
		return {}
	return {
		"eligible_time_s": state.eligible_time_s,
		"active": state.active,
		"fade_time_s": state.fade_time_s,
		"drag_reduction": state.drag_reduction,
	}


func snapshot_tuning(tuning) -> Dictionary:
	if tuning == null:
		return {}
	return {
		"min_gap_m": tuning.min_gap_m,
		"max_gap_m": tuning.max_gap_m,
		"cone_deg": tuning.cone_deg,
		"lateral_separation_m": tuning.lateral_separation_m,
		"eligible_s": tuning.eligible_s,
		"fade_s": tuning.fade_s,
		"max_drag_reduction": tuning.max_drag_reduction,
		"stackable": tuning.stackable,
	}


func snapshot_car(car) -> Dictionary:
	if car == null:
		return {}
	return {
		"position_m": car.position_m,
		"velocity_m_s": car.velocity_m_s,
		"heading_rad": car.heading_rad,
		"grounded": car.grounded,
	}


func snapshot_proposal(proposal) -> Dictionary:
	if proposal == null:
		return {}
	return {
		"eligible": proposal.eligible,
		"active": proposal.active,
		"fading": proposal.fading,
		"drag_reduction": proposal.drag_reduction,
		"drag_scale": proposal.drag_scale,
		"gap_m": proposal.gap_m,
		"lateral_m": proposal.lateral_m,
		"cone_angle_deg": proposal.cone_angle_deg,
		"event": int(proposal.event),
		"state": snapshot_state(proposal.state),
	}


func snapshots_equal(a: Dictionary, b: Dictionary) -> bool:
	return a == b


# --- Pure model cases -------------------------------------------------------


func run_geometry_gap_window(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var specs := [
		{"gap": 4.999, "eligible": false},
		{"gap": 5.0, "eligible": true},
		{"gap": 10.0, "eligible": true},
		{"gap": 20.0, "eligible": true},
		{"gap": 20.001, "eligible": false},
		{"gap": -5.0, "eligible": false},
	]
	for spec in specs:
		var label := str(spec["gap"])
		var follower := make_follower(float(spec["gap"]))
		var proposal = advance(follower, leader, fresh_state(), tuning)
		if proposal == null:
			case.check(false, "gap %s: proposal is null" % label)
			continue
		case.check_eq(proposal.eligible, bool(spec["eligible"]), "gap %s: eligible" % label)
		case.check_eq(proposal.active, false, "gap %s: fresh state is not active" % label)
		case.check_close(proposal.drag_reduction, 0.0, 1e-12, "gap %s: fresh reduction" % label)
		case.check_close(proposal.gap_m, float(spec["gap"]), 1e-5, "gap %s: gap telemetry" % label)

	# Exact boundary values are eligible/ineligible as documented; the design
	# window is inclusive at both ends.
	var at_min = advance(make_follower(5.0), leader, fresh_state(), tuning)
	var at_max = advance(make_follower(20.0), leader, fresh_state(), tuning)
	case.check(at_min != null and at_min.eligible, "exact 5 m minimum is eligible")
	case.check(at_max != null and at_max.eligible, "exact 20 m maximum is eligible")

	# Ground contact is required: an airborne follower or leader is ineligible.
	var airborne_follower := make_follower(10.0)
	airborne_follower.grounded = false
	var air_follower = advance(airborne_follower, leader, fresh_state(), tuning)
	case.check(air_follower != null and not air_follower.eligible, "airborne follower is ineligible")
	var airborne_leader := make_leader(0.0)
	airborne_leader.grounded = false
	var air_leader = advance(make_follower(10.0), airborne_leader, fresh_state(), tuning)
	case.check(air_leader != null and not air_leader.eligible, "airborne leader is ineligible")


func run_geometry_cone_and_lateral(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var tan10 := tan(deg_to_rad(10.0))

	# Cone boundary at a 5 m gap, where the 1.5 m lateral cap is not binding.
	var on_cone := make_follower(5.0, tan10 * 5.0)
	var on_proposal = advance(on_cone, leader, fresh_state(), tuning)
	case.check(on_proposal != null and on_proposal.eligible, "exact 10 degree cone is eligible")
	case.check_close(on_proposal.cone_angle_deg, 10.0, 1e-4, "cone angle telemetry at boundary")
	var past_cone := make_follower(5.0, tan10 * 5.0 + 0.01)
	var past_proposal = advance(past_cone, leader, fresh_state(), tuning)
	case.check(past_proposal != null and not past_proposal.eligible, "beyond 10 degrees is ineligible")

	# Lateral boundary at a 10 m gap, where the cone allows up to 1.76 m.
	var at_lateral := make_follower(10.0, 1.5)
	var lateral_proposal = advance(at_lateral, leader, fresh_state(), tuning)
	case.check(lateral_proposal != null and lateral_proposal.eligible, "exact 1.5 m lateral is eligible")
	var past_lateral := make_follower(10.0, 1.51)
	var past_lateral_proposal = advance(past_lateral, leader, fresh_state(), tuning)
	case.check(
		past_lateral_proposal != null and not past_lateral_proposal.eligible,
		"beyond 1.5 m lateral is ineligible"
	)

	# The cone and lateral axes follow the leader's heading, not world axes.
	var rotated_leader := make_leader(deg_to_rad(90.0))
	var behind = advance(make_car(Vector2(-10.0, 0.0)), rotated_leader, fresh_state(), tuning)
	case.check(behind != null and behind.eligible, "rotated leader: follower behind is eligible")
	case.check_close(behind.gap_m, 10.0, 1e-5, "rotated leader: gap telemetry")
	var rotated_lateral := advance(
		make_car(Vector2(-10.0, 1.5)), rotated_leader, fresh_state(), tuning
	)
	case.check(
		rotated_lateral != null and rotated_lateral.eligible,
		"rotated leader: leader-frame lateral is eligible"
	)
	var rotated_ahead := advance(
		make_car(Vector2(10.0, 0.0)), rotated_leader, fresh_state(), tuning
	)
	case.check(
		rotated_ahead != null and not rotated_ahead.eligible,
		"rotated leader: follower ahead is ineligible"
	)

	# A follower beside the leader (zero rear projection) is outside the cone.
	var beside := advance(make_car(Vector2(10.0, 0.0)), leader, fresh_state(), tuning)
	case.check(beside != null and not beside.eligible, "zero rear projection is ineligible")


func run_timing_eligibility(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var follower := make_follower(10.0)

	# 0.7 s at 60 Hz is 42 ticks. The reduction is granted on that tick.
	var state := fresh_state()
	var proposal = null
	for tick in range(41):
		proposal = advance(follower, leader, state, tuning)
		if proposal == null:
			case.check(false, "eligibility tick %d proposal is null" % tick)
			return
		state = proposal.state
	case.check(not proposal.active, "0.6833 s is below the 0.7 s qualification")
	case.check_close(proposal.drag_reduction, 0.0, 1e-12, "below qualification applies no reduction")
	case.check_close(state.eligible_time_s, 41.0 * DraftingModel.DT, 1e-6, "eligibility accumulator")
	proposal = advance(follower, leader, state, tuning)
	case.check(proposal != null and proposal.active, "0.7 s qualifies the wake")
	case.check_eq(int(proposal.event), int(DraftingModel.Event.QUALIFIED), "qualification event")
	case.check_close(proposal.drag_reduction, tuning.max_drag_reduction, 1e-12, "qualified reduction")
	case.check_close(proposal.drag_scale, 0.98, 1e-12, "qualified drag scale")
	case.measure("qualification_ticks", 42)

	# A custom short qualification time matures on its own schedule.
	var short = default_tuning()
	short.eligible_s = 0.1
	var short_state := fresh_state()
	var short_proposal = null
	for tick in range(5):
		short_proposal = advance(follower, leader, short_state, short)
		short_state = short_proposal.state
	case.check(not short_proposal.active, "0.0833 s is below a 0.1 s qualification")
	short_proposal = advance(follower, leader, short_state, short)
	case.check(short_proposal != null and short_proposal.active, "0.1 s qualifies on the 6th tick")

	# Leaving before qualification resets the accumulator.
	var reset_state := fresh_state()
	for _index in range(30):
		var reset_proposal = advance(follower, leader, reset_state, tuning)
		reset_state = reset_proposal.state
	var away_proposal = advance(make_follower(25.0), leader, reset_state, tuning)
	case.check(away_proposal != null and not away_proposal.eligible, "leaving the wake is ineligible")
	case.check_close(away_proposal.state.eligible_time_s, 0.0, 1e-12, "leaving resets eligibility")
	var reset_proposal = null
	for _index in range(41):
		reset_proposal = advance(follower, leader, away_proposal.state, tuning)
	case.check(
		reset_proposal != null and not reset_proposal.active,
		"a fresh 0.6833 s after re-entry is not qualified"
	)

	# Zero qualification time matures on the first eligible tick.
	var immediate = default_tuning()
	immediate.eligible_s = 0.0
	var immediate_proposal = advance(follower, leader, fresh_state(), immediate)
	case.check(
		immediate_proposal != null and immediate_proposal.active,
		"zero qualification time matures immediately"
	)


func run_timing_fade(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var follower := make_follower(10.0)
	var state := fresh_state()
	for _index in range(42):
		var proposal = advance(follower, leader, state, tuning)
		state = proposal.state
	case.check(state.active, "fade case reaches active")

	# Leaving the wake starts the fade and decays smoothly.
	var first_away = advance(make_follower(25.0), leader, state, tuning)
	case.check(first_away != null and first_away.fading, "leaving the wake starts the fade")
	case.check(not first_away.active, "fading is not full active")
	case.check_eq(int(first_away.event), int(DraftingModel.Event.FADE_STARTED), "fade start event")
	case.check_between(
		first_away.drag_reduction,
		0.0,
		tuning.max_drag_reduction,
		"first fade tick is between zero and full"
	)
	case.check(first_away.drag_reduction < tuning.max_drag_reduction, "first fade tick is already decaying")

	var current = first_away
	for _index in range(14):
		current = advance(make_follower(25.0), leader, current.state, tuning)
	case.check_close(
		current.drag_reduction,
		tuning.max_drag_reduction * 0.5,
		1e-6,
		"fade midpoint is half the reduction"
	)
	case.check(current.fading, "fade midpoint is still fading")

	# 30 ineligible ticks complete the 0.5 s fade.
	for _index in range(15):
		current = advance(make_follower(25.0), leader, current.state, tuning)
	case.check(not current.active, "fade completes with the reduction gone")
	case.check(not current.fading, "fade completes with fading cleared")
	case.check_close(current.drag_reduction, 0.0, 1e-12, "fade completes at zero reduction")
	case.check_eq(int(current.event), int(DraftingModel.Event.FADE_FINISHED), "fade finish event")
	case.measure("fade_ticks", 30)

	# Re-entry during the fade cancels it and restores the full reduction.
	var reentry_state := fresh_state()
	for _index in range(42):
		var proposal = advance(follower, leader, reentry_state, tuning)
		reentry_state = proposal.state
	for _index in range(10):
		var proposal = advance(make_follower(25.0), leader, reentry_state, tuning)
		reentry_state = proposal.state
	case.check(reentry_state.active, "re-entry case is mid-fade")
	var resumed = advance(follower, leader, reentry_state, tuning)
	case.check(resumed != null and resumed.active, "re-entry restores full active")
	case.check(not resumed.fading, "re-entry clears fading")
	case.check_eq(int(resumed.event), int(DraftingModel.Event.RESUMED), "re-entry event")
	case.check_close(resumed.drag_reduction, tuning.max_drag_reduction, 1e-12, "re-entry reduction")

	# Zero fade time drops the reduction on the first ineligible tick.
	var instant = default_tuning()
	instant.fade_s = 0.0
	var instant_state := fresh_state()
	for _index in range(42):
		var proposal = advance(follower, leader, instant_state, instant)
		instant_state = proposal.state
	var instant_away = advance(make_follower(25.0), leader, instant_state, instant)
	case.check(instant_away != null and not instant_away.active, "zero fade time drops immediately")
	case.check_close(instant_away.drag_reduction, 0.0, 1e-12, "zero fade time applies no reduction")
	case.check_eq(
		int(instant_away.event),
		int(DraftingModel.Event.FADE_FINISHED),
		"zero fade time reports completion"
	)


func run_cap_and_no_stacking(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var follower := make_follower(10.0)
	var state := fresh_state()
	var max_seen := 0.0
	for _index in range(200):
		var proposal = advance(follower, leader, state, tuning)
		state = proposal.state
		max_seen = maxf(max_seen, proposal.drag_reduction)
	case.check_close(max_seen, tuning.max_drag_reduction, 1e-12, "active reduction is the cap")
	case.check(max_seen <= DraftingModel.MAX_DRAG_REDUCTION_DESIGN + 1e-12, "reduction never exceeds 2%")

	# The design ceiling is a validation floor for tuning, not a clamp: a
	# tuning that asks for more is refused rather than silently reduced.
	var excessive = default_tuning()
	excessive.max_drag_reduction = 0.05
	case.check(not excessive.is_valid(), "max_drag_reduction above 2% is refused")
	case.check(
		advance(follower, leader, fresh_state(), excessive) == null,
		"propose refuses an excessive reduction tuning"
	)

	# Stacking is refused in tuning and impossible in the API.
	var stacking = default_tuning()
	stacking.stackable = true
	case.check(not stacking.is_valid(), "stackable=true is refused")
	case.check(
		advance(follower, leader, fresh_state(), stacking) == null,
		"propose refuses a stackable tuning"
	)
	var single = advance(follower, leader, fresh_state(), tuning)
	case.check(
		single != null and single.drag_reduction <= tuning.max_drag_reduction + 1e-12,
		"a single leader never stacks a second wake"
	)


func run_tuning_validation(case: Case) -> void:
	var good := default_tuning()
	case.check(good.is_valid(), "default design tuning is valid")

	var boundaries := [
		{"field": "min_gap_m", "value": 0.0},
		{"field": "max_gap_m", "value": 5.001},
		{"field": "cone_deg", "value": 90.0},
		{"field": "lateral_separation_m", "value": 0.0},
		{"field": "eligible_s", "value": 0.0},
		{"field": "fade_s", "value": 0.0},
		{"field": "max_drag_reduction", "value": 0.02},
	]
	for spec in boundaries:
		var tuning := default_tuning()
		tuning.set(str(spec["field"]), float(spec["value"]))
		case.check(tuning.is_valid(), "boundary %s=%s is valid" % [str(spec["field"]), str(spec["value"])])

	var bad_values := [
		{"field": "min_gap_m", "value": -0.1},
		{"field": "max_gap_m", "value": 5.0},
		{"field": "cone_deg", "value": 0.0},
		{"field": "cone_deg", "value": 90.1},
		{"field": "lateral_separation_m", "value": -0.1},
		{"field": "eligible_s", "value": -0.1},
		{"field": "fade_s", "value": -0.1},
		{"field": "max_drag_reduction", "value": -0.01},
		{"field": "max_drag_reduction", "value": 0.021},
	]
	for spec in bad_values:
		var tuning := default_tuning()
		tuning.set(str(spec["field"]), float(spec["value"]))
		case.check(
			not tuning.is_valid(),
			"invalid %s=%s refused" % [str(spec["field"]), str(spec["value"])]
		)

	var nan_fields := ["min_gap_m", "max_gap_m", "cone_deg", "lateral_separation_m", "eligible_s", "fade_s", "max_drag_reduction"]
	for field in nan_fields:
		var tuning := default_tuning()
		tuning.set(str(field), NAN)
		case.check(not tuning.is_valid(), "nonfinite %s refused" % str(field))


func run_invalid_input_atomicity(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var follower := make_follower(10.0)
	var state := fresh_state()
	var state_before := snapshot_state(state)
	var tuning_before := snapshot_tuning(tuning)
	var follower_before := snapshot_car(follower)
	var leader_before := snapshot_car(leader)

	case.check(advance(null, leader, state, tuning) == null, "null follower is refused")
	case.check(advance(follower, null, state, tuning) == null, "null leader is refused")
	case.check(advance(follower, leader, null, tuning) == null, "null state is refused")
	case.check(advance(follower, leader, state, null) == null, "null tuning is refused")

	var nan_follower := make_follower(10.0)
	nan_follower.position_m = Vector2(NAN, -10.0)
	case.check(advance(nan_follower, leader, state, tuning) == null, "nonfinite follower is refused")
	var inf_leader := make_leader(0.0)
	inf_leader.velocity_m_s = Vector2(INF, 0.0)
	case.check(advance(follower, inf_leader, state, tuning) == null, "nonfinite leader is refused")

	var bad_state := fresh_state()
	bad_state.eligible_time_s = -1.0
	case.check(advance(follower, leader, bad_state, tuning) == null, "negative state time is refused")
	var nan_state := fresh_state()
	nan_state.fade_time_s = NAN
	case.check(advance(follower, leader, nan_state, tuning) == null, "nonfinite state time is refused")
	var high_state := fresh_state()
	high_state.drag_reduction = 1.1
	case.check(advance(follower, leader, high_state, tuning) == null, "out-of-range state reduction is refused")

	var bad_tuning := default_tuning()
	bad_tuning.min_gap_m = NAN
	case.check(advance(follower, leader, state, bad_tuning) == null, "nonfinite tuning is refused")

	case.check(
		DraftingModel.propose(follower, leader, state, tuning, 0.0) == null,
		"zero dt is refused"
	)
	case.check(
		DraftingModel.propose(follower, leader, state, tuning, 1.0 / 30.0) == null,
		"30 Hz dt is refused"
	)
	case.check(
		DraftingModel.propose(follower, leader, state, tuning, INF) == null,
		"infinite dt is refused"
	)
	case.check(
		DraftingModel.propose(follower, leader, state, tuning, NAN) == null,
		"nonfinite dt is refused"
	)

	case.check(
		snapshots_equal(state_before, snapshot_state(state)),
		"refusals leave the prior state unchanged"
	)
	case.check(
		snapshots_equal(tuning_before, snapshot_tuning(tuning)),
		"refusals leave the supplied tuning unchanged"
	)
	case.check(
		snapshots_equal(follower_before, snapshot_car(follower)),
		"refusals leave the follower unchanged"
	)
	case.check(
		snapshots_equal(leader_before, snapshot_car(leader)),
		"refusals leave the leader unchanged"
	)

	var valid = advance(follower, leader, state, tuning)
	case.check(valid != null, "valid input still evaluates after refusals")


func run_deterministic_replay(case: Case) -> void:
	var tuning := default_tuning()
	var leader := make_leader(0.0)
	var follower := make_follower(10.0)
	var positions := [
		Vector2(0.0, -10.0),
		Vector2(0.0, -10.0),
		Vector2(0.0, -10.0),
		Vector2(0.0, -25.0),
		Vector2(0.0, -25.0),
		Vector2(0.0, -10.0),
		Vector2(0.0, -10.0),
		Vector2(1.0, -5.0),
		Vector2(0.0, -10.0),
	]
	var first := run_positions(follower, leader, positions, fresh_state(), tuning)
	var second := run_positions(follower, leader, positions, fresh_state(), tuning)
	case.check(first.size() == second.size(), "replay produced the same number of proposals")
	var equal := first.size() == second.size()
	if equal:
		for index in range(first.size()):
			if not snapshots_equal(snapshot_proposal(first[index]), snapshot_proposal(second[index])):
				equal = false
				break
	case.check(equal, "identical schedules replay identically")

	var state_snapshot := snapshot_state(fresh_state())
	var proposal = advance(follower, leader, fresh_state(), tuning)
	case.check(proposal != null, "replay immutability probe evaluates")
	case.check(
		snapshots_equal(state_snapshot, snapshot_state(fresh_state())),
		"fresh states are independent copies"
	)
	var replay_again = advance(follower, leader, fresh_state(), tuning)
	case.check(
		snapshots_equal(snapshot_proposal(proposal), snapshot_proposal(replay_again)),
		"repeated identical evaluations are identical"
	)


func run_content_recipe_mapping(case: Case) -> void:
	var paths := [
		"res://content/cars/starter/comet.json",
		"res://content/cars/starter/slidewinder.json",
		"res://content/cars/starter/sparrow.json",
	]
	var blocks: Array = []
	var recipes: Array = []
	for path in paths:
		var file := FileAccess.open(path, FileAccess.READ)
		if file == null:
			case.check(false, "content recipe open failed: %s" % path)
			continue
		var text := file.get_as_text()
		file.close()
		var parsed = JSON.parse_string(text)
		if typeof(parsed) != TYPE_DICTIONARY:
			case.check(false, "content recipe did not parse: %s" % path)
			continue
		recipes.append(parsed)
		var handling: Dictionary = parsed.get("handling", {})
		var block: Dictionary = handling.get("drafting", {})
		blocks.append(block)
		var tuning := tuning_from_drafting_block(block)
		case.check(tuning.is_valid(), "content drafting block maps to valid tuning: %s" % path)
		case.check_close(tuning.min_gap_m, 5.0, 1e-9, "content min gap: %s" % path)
		case.check_close(tuning.max_gap_m, 20.0, 1e-9, "content max gap: %s" % path)
		case.check_close(tuning.cone_deg, 10.0, 1e-9, "content cone: %s" % path)
		case.check_close(
			tuning.lateral_separation_m, 1.5, 1e-9, "content lateral separation: %s" % path
		)
		case.check_close(tuning.eligible_s, 0.7, 1e-9, "content eligible time: %s" % path)
		case.check_close(tuning.fade_s, 0.5, 1e-9, "content fade time: %s" % path)
		case.check_close(
			tuning.max_drag_reduction, 0.02, 1e-9, "content max drag reduction: %s" % path
		)
		case.check(not tuning.stackable, "content drafting is not stackable: %s" % path)

	case.check_eq(blocks.size(), 3, "all three starter recipes were read")
	if blocks.size() == 3:
		case.check(blocks[0] == blocks[1] and blocks[1] == blocks[2], "starter drafting blocks agree")

	if not recipes.is_empty():
		var motor := motor_tuning_from_recipe(recipes[0])
		case.check(motor.is_valid(), "starter recipe maps to a valid motor tuning")
		case.check_close(motor.drag_aerodynamic, 0.000522513, 1e-12, "stock aerodynamic drag")
		case.check_close(motor.drag_rolling, 0.013, 1e-12, "stock rolling drag")
		case.check_eq(motor.acceleration_curve.size(), 3, "stock acceleration curve points")
		case.measure("stock_drag_aerodynamic", motor.drag_aerodynamic)
		case.measure("stock_drag_rolling", motor.drag_rolling)
