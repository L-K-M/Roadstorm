extends SceneTree
## Headless black-box runner for the M1.1 pure-motor slice and the M1.3
## drift-influence/lateral-grip kernel seam.
##
## Run with the pinned Godot 4.7.2 from an isolated scratch project copy. A
## headless import must run first so global script classes are registered:
##   godot --headless --path <scratch> --import
##   godot --headless --path <scratch> --script res://tests/handling/pure_motor_entry.gd
## or use tools/motor_test_support/run_pure_motor_entry.sh, which imports first,
## requires a `SLICE_SUMMARY` line containing `"pass":true`, rejects engine
## `ERROR`/`SCRIPT ERROR` lines, and enforces a wall-clock timeout.
##
## Optional `--case=<id>` selects one case; the default runs every case.
## On this engine the argument must follow the script path directly
## (`... --script res://... --case=<id>`); arguments after a bare `--` are not
## visible to `OS.get_cmdline_args()`.
## `--case=intentional_failure` always exits nonzero to demonstrate failure
## detection. Each case prints one machine-readable `SLICE_RESULT <json>` line;
## the runner prints one `SLICE_SUMMARY <json>` line and calls `quit` on every
## path. Exit status alone is not proof of success: the pinned engine can exit
## 0 after a parse error, so the wrapper also gates the log and summary marker.
##
## These are pure-kernel checks only: no scene, body, physics query, clock or
## gameplay claim. They use explicit test tuning values and assert invariants,
## paired direction, immutability and replay equality rather than re-implementing
## motor formulas.
##
## The J15 cases (from `j07_tuning_validation` on) implement the predicates of
## docs/evidence/m1-handling-model-decision-20261203.md with its provisional
## values. The 29 earlier cases keep their expectations unchanged: every J07
## tuning field defaults to an inert value, and the stability assist acts only
## on a factor below 1, which those cases pass solely to the immutability,
## replay and refusal checks.

const DriverCommandScript = preload("res://src/simulation/driver_command.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")
const ArcadeMotorScript = preload("res://src/simulation/arcade_motor.gd")
const DriftPhaseModelScript = preload("res://src/simulation/drift_phase_model.gd")
const PureMotorDriverScript = preload("res://tools/motor_test_support/pure_motor_driver.gd")

const CASE_IDS := [
	"command_validation",
	"invalid_refusal",
	"car_state_helpers",
	"acceleration_from_rest",
	"coast_drag_decrease",
	"lateral_drag",
	"brake_and_reverse",
	"reverse_input_priority",
	"reverse_hold_timing",
	"reverse_road_speed",
	"reverse_top_speed",
	"steering_symmetry",
	"signed_longitudinal_steering",
	"lateral_damping",
	"input_immutability",
	"deterministic_replay",
	"nonfinite_refusal",
	"drift_blend_endpoints",
	"drift_immutability",
	"drift_deterministic_replay",
	"drift_invalid_refusal",
	"lateral_grip_slip",
	"lateral_grip_immutability_replay",
	"surge_grant_curve",
	"surge_grant_applied",
	"surge_invalid_refusal",
	"surge_immutability",
	"surge_deterministic_replay",
	"surge_default_legacy",
	"j07_tuning_validation",
	"zero_steer_bit_identical",
	"grip_limit_full_lock_60",
	"grip_corner_30m_at_18",
	"drift_rotation_steer_monotonic",
	"stability_full_lock_ceiling",
	"surge_speed_cap",
	"surface_tuning_transform",
]

var d := PureMotorDriverScript.new()
var measurements: Dictionary = {}


func _initialize() -> void:
	var requested := _requested_case()
	if requested == "all":
		var results := []
		for case_id in CASE_IDS:
			results.append(_run_case(case_id))
		var failed := 0
		var total_checks := 0
		for result in results:
			total_checks += int(result["checks"])
			if not result["pass"]:
				failed += 1
		var summary := {
			"cases": results.size(),
			"checks": total_checks,
			"failed_cases": failed,
			"pass": failed == 0,
		}
		print("SLICE_SUMMARY " + JSON.stringify(summary))
		quit(0 if failed == 0 else 1)
	elif CASE_IDS.has(requested):
		var result := _run_case(requested)
		var summary := {
			"cases": 1,
			"checks": result["checks"],
			"failed_cases": 0 if result["pass"] else 1,
			"pass": result["pass"],
		}
		print("SLICE_SUMMARY " + JSON.stringify(summary))
		quit(0 if result["pass"] else 1)
	elif requested == "intentional_failure":
		var result := _run_intentional_failure()
		var summary := {
			"cases": 1,
			"checks": result["checks"],
			"failed_cases": 0 if result["pass"] else 1,
			"pass": result["pass"],
		}
		print("SLICE_SUMMARY " + JSON.stringify(summary))
		quit(1)
	else:
		printerr("unknown case '%s'; use all, one of %s, or intentional_failure" % [requested, str(CASE_IDS)])
		quit(2)


func _requested_case() -> String:
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--case="):
			return argument.substr(7)
	var from_environment := OS.get_environment("PURE_MOTOR_CASE")
	if from_environment != "":
		return from_environment
	return "all"


func _run_case(case_id: String) -> Dictionary:
	d = PureMotorDriverScript.new()
	measurements = {}
	match case_id:
		"command_validation":
			_case_command_validation()
		"invalid_refusal":
			_case_invalid_refusal()
		"car_state_helpers":
			_case_car_state_helpers()
		"acceleration_from_rest":
			_case_acceleration_from_rest()
		"coast_drag_decrease":
			_case_coast_drag_decrease()
		"lateral_drag":
			_case_lateral_drag()
		"brake_and_reverse":
			_case_brake_and_reverse()
		"reverse_input_priority":
			_case_reverse_input_priority()
		"reverse_hold_timing":
			_case_reverse_hold_timing()
		"reverse_road_speed":
			_case_reverse_road_speed()
		"reverse_top_speed":
			_case_reverse_top_speed()
		"steering_symmetry":
			_case_steering_symmetry()
		"signed_longitudinal_steering":
			_case_signed_longitudinal_steering()
		"lateral_damping":
			_case_lateral_damping()
		"input_immutability":
			_case_input_immutability()
		"deterministic_replay":
			_case_deterministic_replay()
		"nonfinite_refusal":
			_case_nonfinite_refusal()
		"drift_blend_endpoints":
			_case_drift_blend_endpoints()
		"drift_immutability":
			_case_drift_immutability()
		"drift_deterministic_replay":
			_case_drift_deterministic_replay()
		"drift_invalid_refusal":
			_case_drift_invalid_refusal()
		"lateral_grip_slip":
			_case_lateral_grip_slip()
		"lateral_grip_immutability_replay":
			_case_lateral_grip_immutability_replay()
		"surge_grant_curve":
			_case_surge_grant_curve()
		"surge_grant_applied":
			_case_surge_grant_applied()
		"surge_invalid_refusal":
			_case_surge_invalid_refusal()
		"surge_immutability":
			_case_surge_immutability()
		"surge_deterministic_replay":
			_case_surge_deterministic_replay()
		"surge_default_legacy":
			_case_surge_default_legacy()
		"j07_tuning_validation":
			_case_j07_tuning_validation()
		"zero_steer_bit_identical":
			_case_zero_steer_bit_identical()
		"grip_limit_full_lock_60":
			_case_grip_limit_full_lock_60()
		"grip_corner_30m_at_18":
			_case_grip_corner_30m_at_18()
		"drift_rotation_steer_monotonic":
			_case_drift_rotation_steer_monotonic()
		"stability_full_lock_ceiling":
			_case_stability_full_lock_ceiling()
		"surge_speed_cap":
			_case_surge_speed_cap()
		"surface_tuning_transform":
			_case_surface_tuning_transform()
	var result := {
		"case": case_id,
		"pass": d.failures.is_empty(),
		"checks": d.checks,
		"failures": d.failures.duplicate(),
		"measurements": measurements.duplicate(),
	}
	print("SLICE_RESULT " + JSON.stringify(result))
	return result


## First tick (1-based) whose state reports reverse engaged, or -1.
func _first_engaged_tick(states: Array) -> int:
	for index in range(states.size()):
		if states[index].reverse_engaged:
			return index + 1
	return -1


func _run_intentional_failure() -> Dictionary:
	d = PureMotorDriverScript.new()
	measurements = {"intentional": true}
	d.check(false, "intentional failure mode: this assertion always fails")
	d.check(true, "intentional-failure control check")
	var result := {
		"case": "intentional_failure",
		"pass": d.failures.is_empty(),
		"checks": d.checks,
		"failures": d.failures.duplicate(),
		"measurements": measurements.duplicate(),
	}
	print("SLICE_RESULT " + JSON.stringify(result))
	return result


# ---------------------------------------------------------------------------
# Cases
# ---------------------------------------------------------------------------


func _case_command_validation() -> void:
	var clamped = DriverCommandScript.create(2.0, -0.5, 7.0, -1.0)
	d.check(clamped != null, "finite out-of-range command is accepted")
	if clamped != null:
		d.check_close(clamped.steer, 1.0, 1e-12, "steer clamped high")
		d.check_close(clamped.throttle, 0.0, 1e-12, "throttle clamped low")
		d.check_close(clamped.brake, 1.0, 1e-12, "brake clamped high")
		d.check_close(clamped.handbrake, 0.0, 1e-12, "handbrake clamped low")

	d.check(DriverCommandScript.create(NAN, 0.0, 0.0, 0.0) == null, "NaN steer refused")
	d.check(DriverCommandScript.create(0.0, INF, 0.0, 0.0) == null, "Inf throttle refused")
	d.check(DriverCommandScript.create(0.0, 0.0, NAN, 0.0) == null, "NaN brake refused")
	d.check(DriverCommandScript.create(0.0, 0.0, 0.0, NAN) == null, "NaN handbrake refused")

	var preset = DriverCommandScript.create(0.25, 0.0, 0.0, 0.0)
	var applied = preset.set_from_raw(NAN, 1.0, 1.0, 1.0, false)
	d.check(not applied, "nonfinite set_from_raw reports failure")
	d.check_close(preset.steer, 0.25, 1e-12, "rejected update leaves stored command intact")
	d.check_close(preset.throttle, 0.0, 1e-12, "rejected update does not set later fields")

	var tuning = d.handling_tuning()
	var state = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 10.0))
	var proposal = d.advance(state, clamped, tuning)
	d.check(proposal != null and proposal.state.is_finite(), "clamped command reaches the motor")

	var unnormalized = DriverCommandScript.new()
	unnormalized.steer = 1.5
	d.check(d.advance(state, unnormalized, tuning) == null, "directly assigned out-of-range steer refused")
	unnormalized.steer = 0.0
	unnormalized.throttle = -0.25
	d.check(d.advance(state, unnormalized, tuning) == null, "directly assigned negative throttle refused")

	# Zero drag and no throttle mean a correctly inert reset flag cannot move a
	# stationary car; equality is observable, unlike the old position-length
	# check that any coasting motion would satisfy.
	var quiet = d.make_tuning(
		[[0.0, 9.0], [20.0, 9.0]], 12.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 4.0, 8.0
	)
	var still = d.make_state(Vector2(3.0, 4.0), Vector2(0.0, 0.0))
	var reset_only = DriverCommandScript.create(0.0, 0.0, 0.0, 0.0, true)
	var reset_proposal = d.advance(still, reset_only, quiet)
	d.check(reset_proposal != null, "reset-only command reaches the motor")
	if reset_proposal != null:
		d.check(
			reset_proposal.state.position_m == still.position_m,
			"reset_requested does not move the car"
		)
		d.check(
			reset_proposal.state.velocity_m_s == still.velocity_m_s,
			"reset_requested does not change velocity"
		)
		d.check(
			reset_proposal.state.heading_rad == still.heading_rad,
			"reset_requested does not rotate the car"
		)
	measurements["clamped_steer"] = clamped.steer if clamped != null else null


func _case_invalid_refusal() -> void:
	var tuning = d.handling_tuning()
	var command = DriverCommandScript.create(0.0, 0.5, 0.0, 0.0)
	var good_state = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 5.0))

	d.check(
		ArcadeMotorScript.propose(good_state, command, tuning, 0.0) == null,
		"zero dt refused"
	)
	d.check(
		ArcadeMotorScript.propose(good_state, command, tuning, -ArcadeMotorScript.DT) == null,
		"negative dt refused"
	)
	d.check(
		ArcadeMotorScript.propose(good_state, command, tuning, NAN) == null,
		"NaN dt refused"
	)
	d.check(
		ArcadeMotorScript.propose(good_state, command, tuning, 1.0 / 30.0) == null,
		"non-60 Hz dt refused"
	)

	var nan_velocity = d.make_state(Vector2(0.0, 0.0), Vector2(NAN, 0.0))
	d.check(ArcadeMotorScript.propose(nan_velocity, command, tuning) == null, "NaN velocity refused")
	var inf_heading = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 0.0), INF)
	d.check(ArcadeMotorScript.propose(inf_heading, command, tuning) == null, "Inf heading refused")

	var nan_drag = d.handling_tuning()
	nan_drag.drag_aerodynamic = NAN
	d.check(ArcadeMotorScript.propose(good_state, command, nan_drag) == null, "NaN drag refused")
	var unsorted_curve = d.make_tuning(
		[[0.0, 9.0], [20.0, 6.0], [20.0, 3.0]],
		12.0, 0.0009, 0.25, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0
	)
	d.check(ArcadeMotorScript.propose(good_state, command, unsorted_curve) == null, "unsorted curve refused")
	var empty_curve = d.make_tuning(
		[], 12.0, 0.0009, 0.25, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0
	)
	d.check(ArcadeMotorScript.propose(good_state, command, empty_curve) == null, "empty curve refused")
	var mistyped_curve = ArcadeMotorScript.MotorTuning.make(
		[Vector2(0.0, 9.0), Vector2(20.0, 6.0)]
	)
	d.check(
		not mistyped_curve.is_valid(),
		"mistyped curve elements refused without typed-array engine errors"
	)

	d.check(ArcadeMotorScript.propose(null, command, tuning) == null, "null state refused")
	d.check(ArcadeMotorScript.propose(good_state, null, tuning) == null, "null command refused")
	d.check(ArcadeMotorScript.propose(good_state, command, null) == null, "null tuning refused")


func _case_acceleration_from_rest() -> void:
	var tuning = d.handling_tuning()
	var command = DriverCommandScript.create(0.0, 1.0, 0.0, 0.0)
	var states = d.trace_states(d.make_state(), command, tuning, 300)
	d.check(states.size() == 300, "acceleration trace has 300 ticks")
	var speeds = d.forward_speeds(states)
	var previous := 0.0
	var strict_early := 0
	for index in range(speeds.size()):
		var speed = speeds[index]
		d.check_finite(speed, "finite acceleration speed at tick %d" % (index + 1))
		d.check(speed >= previous - 1e-9, "nondecreasing speed at tick %d" % (index + 1))
		if index < 120 and speed > previous + 1e-12:
			strict_early += 1
		d.check(absf(states[index].lateral_speed_m_s()) < 1e-9, "no lateral motion without steer")
		previous = speed
	d.check(strict_early >= 115, "speed increases strictly through early acceleration")
	d.check(previous > 1.0, "car accelerates from rest")

	var target := 100.0 / 3.6
	var crossing_tick := -1
	for index in range(speeds.size()):
		if speeds[index] >= target:
			crossing_tick = index + 1
			break
	measurements["ticks"] = states.size()
	measurements["final_speed_mps"] = previous
	measurements["strict_increase_ticks_first_120"] = strict_early
	measurements["time_to_100_kmh_s"] = crossing_tick * ArcadeMotorScript.DT if crossing_tick > 0 else null


func _case_coast_drag_decrease() -> void:
	# Explicit test-only coast tuning with stronger drag so a 15 s coast shows a
	# clear decrease; not a project coefficient.
	var tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]],
		12.0, 0.002, 1.0, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0
	)
	var initial_speed := 30.0
	var states = d.trace_states(
		d.make_state(Vector2(0.0, 0.0), Vector2(0.0, initial_speed)),
		DriverCommandScript.create(),
		tuning,
		900
	)
	d.check(states.size() == 900, "coast trace has 900 ticks")
	var previous := initial_speed
	for index in range(states.size()):
		var speed = states[index].speed_m_s()
		d.check_finite(speed, "finite coast speed at tick %d" % (index + 1))
		d.check(speed <= previous + 1e-9, "coast speed nonincreasing at tick %d" % (index + 1))
		d.check(speed >= 0.0, "coast never reverses direction")
		previous = speed
	d.check(previous < initial_speed * 0.5, "coast/drag reduces speed substantially")
	measurements["initial_speed_mps"] = initial_speed
	measurements["final_speed_mps"] = previous
	measurements["fraction_remaining"] = previous / initial_speed


func _case_brake_and_reverse() -> void:
	var tuning = d.handling_tuning()
	var brake_command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)
	var current = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 12.0))
	var engaged_tick := -1
	var engagement_previous_speed := INF
	var first_negative_tick := -1
	for index in range(300):
		var previous_state = current
		var proposal = d.advance(current, brake_command, tuning)
		if proposal == null:
			d.check(false, "brake/reverse proposal returned null at tick %d" % (index + 1))
			break
		var state = proposal.state
		d.check_state_finite(state, "finite brake/reverse state at tick %d" % (index + 1))
		if state.reverse_engaged and not previous_state.reverse_engaged:
			engaged_tick = index + 1
			engagement_previous_speed = previous_state.forward_speed_m_s()
		if first_negative_tick < 0 and state.forward_speed_m_s() < -1.0:
			first_negative_tick = index + 1
		d.check(
			state.forward_speed_m_s() >= -tuning.reverse_top_speed_m_s - 1e-9,
			"reverse speed stays within declared top"
		)
		current = state
	d.check(engaged_tick > 0, "brake hold engages reverse below the trigger speed")
	if engaged_tick > 0:
		d.check(
			engagement_previous_speed <= tuning.reverse_trigger_speed_m_s + 1e-9,
			"reverse engagement never happens above the trigger speed"
		)
	d.check(first_negative_tick > 0, "reverse drives the car backward")
	d.check(current.forward_speed_m_s() <= -7.9, "reverse approaches its declared top speed")

	var fast = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 20.0))
	var fast_states = d.trace_states(fast, brake_command, tuning, 12)
	d.check(
		not fast_states[-1].reverse_engaged,
		"reversing never initiates at road speed"
	)
	measurements["reverse_engagement_s"] = engaged_tick * ArcadeMotorScript.DT if engaged_tick > 0 else null
	measurements["engagement_speed_mps"] = engagement_previous_speed
	measurements["first_negative_tick"] = first_negative_tick
	measurements["final_forward_speed_mps"] = current.forward_speed_m_s()


func _case_steering_symmetry() -> void:
	var tuning = d.handling_tuning()
	var left_initial = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 20.0))
	var right_initial = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 20.0))
	var left_command = DriverCommandScript.create(-1.0, 0.0, 0.0, 0.0)
	var right_command = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var left_states = d.trace_states(left_initial, left_command, tuning, 60)
	var right_states = d.trace_states(right_initial, right_command, tuning, 60)
	d.check(left_states.size() == 60 and right_states.size() == 60, "steering traces complete")
	var tolerance := 1e-8
	for index in range(left_states.size()):
		var left = left_states[index]
		var right = right_states[index]
		d.check_state_finite(left, "finite left steering state")
		d.check_state_finite(right, "finite right steering state")
		d.check_close(left.forward_speed_m_s(), right.forward_speed_m_s(), tolerance, "paired forward speed")
		d.check_close(left.lateral_speed_m_s(), -right.lateral_speed_m_s(), tolerance, "paired mirrored lateral speed")
		d.check_close(left.speed_m_s(), right.speed_m_s(), tolerance, "paired total speed")
		d.check_close(left.heading_rad, -right.heading_rad, tolerance, "paired mirrored heading")
	var last_left = left_states[-1]
	var last_right = right_states[-1]
	d.check(last_left.heading_rad < -0.1 and last_right.heading_rad > 0.1, "positive steer turns right")
	d.check_close(last_left.position_m.x, -last_right.position_m.x, 1e-7, "mirrored lateral displacement")
	d.check_close(last_left.position_m.y, last_right.position_m.y, 1e-7, "equal forward displacement")
	measurements["left_final_heading_rad"] = last_left.heading_rad
	measurements["right_final_heading_rad"] = last_right.heading_rad


func _case_signed_longitudinal_steering() -> void:
	# Explicit yaw-only tuning: unit yaw gain, no force, drag or damping, so
	# one tick of steer 1 at signed forward speed v gives yaw v*DT.
	var tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 0.0]], 0.0, 0.0, 0.0, 1.0, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var right = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var expected_full := 10.0 * ArcadeMotorScript.DT

	var forward = d.make_state(Vector2.ZERO, Vector2(0.0, 10.0))
	var forward_proposal = d.advance(forward, right, tuning)
	d.check(forward_proposal != null, "forward steering produced a proposal")
	if forward_proposal != null:
		d.check_close(
			forward_proposal.yaw_delta_rad,
			expected_full,
			1e-12,
			"right steer while moving forward yaws the nose right"
		)
		d.check(
			forward_proposal.state.heading_rad > forward.heading_rad,
			"positive yaw increases heading while moving forward"
		)

	var backward = d.make_state(Vector2.ZERO, Vector2(0.0, -10.0))
	var backward_proposal = d.advance(backward, right, tuning)
	d.check(backward_proposal != null, "backward steering produced a proposal")
	if backward_proposal != null:
		d.check_close(
			backward_proposal.yaw_delta_rad,
			-expected_full,
			1e-12,
			"right steer while reversing yaws the nose left"
		)
		d.check(
			backward_proposal.state.heading_rad < backward.heading_rad,
			"negative yaw decreases heading while reversing"
		)
		# The rear points opposite the nose; a left-rotating nose in reverse
		# swings the rear right (positive road-plane x).
		d.check(
			-sin(backward_proposal.state.heading_rad) > 0.0,
			"left-rotating nose in reverse puts the rear to the right"
		)
		if forward_proposal != null:
			d.check_close(
				forward_proposal.yaw_delta_rad,
				-backward_proposal.yaw_delta_rad,
				1e-12,
				"equal forward and backward magnitudes give mirrored yaw"
			)
			d.check_close(
				forward_proposal.state.heading_rad - forward.heading_rad,
				-(backward_proposal.state.heading_rad - backward.heading_rad),
				1e-12,
				"equal forward and backward magnitudes give mirrored heading delta"
			)

	# Zero forward projection: lateral travel alone must not yaw, even with
	# full right steer.
	var lateral = d.make_state(Vector2.ZERO, Vector2(10.0, 0.0))
	var lateral_proposal = d.advance(lateral, right, tuning)
	d.check(lateral_proposal != null, "lateral steering produced a proposal")
	if lateral_proposal != null:
		d.check_close(
			lateral_proposal.yaw_delta_rad,
			0.0,
			1e-12,
			"pure lateral motion supplies no steering yaw"
		)
		d.check_close(
			lateral_proposal.state.heading_rad,
			lateral.heading_rad,
			1e-12,
			"pure lateral motion does not rotate the car"
		)

	# A small positive longitudinal component keeps the normal sign and scales
	# linearly toward zero.
	var slow_forward = d.make_state(Vector2.ZERO, Vector2(0.0, 1.0))
	var slow_proposal = d.advance(slow_forward, right, tuning)
	d.check(slow_proposal != null, "slow forward steering produced a proposal")
	if slow_proposal != null:
		d.check_close(
			slow_proposal.yaw_delta_rad,
			1.0 * ArcadeMotorScript.DT,
			1e-12,
			"small forward speed still steers right proportionally"
		)

	measurements["forward_yaw_delta_rad"] = (
		forward_proposal.yaw_delta_rad if forward_proposal != null else null
	)
	measurements["backward_yaw_delta_rad"] = (
		backward_proposal.yaw_delta_rad if backward_proposal != null else null
	)
	measurements["lateral_yaw_delta_rad"] = (
		lateral_proposal.yaw_delta_rad if lateral_proposal != null else null
	)


func _case_lateral_damping() -> void:
	# M1.3 replaced the exponential lateral-velocity decay with a bounded
	# tire-grip rotation: the tires rotate the momentum velocity toward the
	# nose by at most `grip_rate * dt` per tick and preserve speed. The old
	# invariant (`lateral *= exp(-damping * dt)` with forward speed unchanged)
	# no longer holds and is intentionally not asserted.
	var curve_pairs := [[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]]
	var damped = d.make_tuning(
		curve_pairs, 12.0, 0.0, 0.0, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0
	)
	var drift_damped = d.make_tuning(
		curve_pairs, 12.0, 0.0, 0.0, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0,
		0.12, 1.0
	)
	var undamped = d.make_tuning(
		curve_pairs, 12.0, 0.0, 0.0, 0.12, 1.6, 0.0, 1.0, 0.3, 4.0, 8.0
	)
	var initial = d.make_state(Vector2(0.0, 0.0), Vector2(5.0, 10.0))
	var command = DriverCommandScript.create()
	var states = d.trace_states(initial, command, damped, 10)
	d.check(states.size() == 10, "lateral damping trace complete")
	var initial_slip_deg := absf(initial.slip_deg())
	var expected_first_slip_deg := initial_slip_deg - rad_to_deg(4.0 * ArcadeMotorScript.DT)
	var previous_lateral := 5.0
	for index in range(states.size()):
		var state = states[index]
		var lateral = state.lateral_speed_m_s()
		d.check_finite(lateral, "finite lateral speed at tick %d" % (index + 1))
		d.check(lateral <= previous_lateral + 1e-12, "lateral speed does not grow")
		d.check(lateral >= 0.0, "lateral sign is preserved while gripping")
		d.check_close(
			state.speed_m_s(),
			initial.speed_m_s(),
			1e-5,
			"grip rotation preserves speed at tick %d" % (index + 1)
		)
		d.check(
			absf(state.slip_deg()) <= initial_slip_deg + 1e-6,
			"slip magnitude does not grow at tick %d" % (index + 1)
		)
		previous_lateral = lateral
	d.check_close(
		absf(states[0].slip_deg()),
		expected_first_slip_deg,
		1e-3,
		"first-tick grip rotation equals grip_rate * dt"
	)
	d.check(previous_lateral < 0.5, "lateral velocity decays substantially")
	d.check(
		states[-1].forward_speed_m_s() > 10.0,
		"grip rotation moves velocity toward the nose"
	)
	# The drift blend lowers the grip rate, so the same slide retains more
	# lateral velocity over the same window.
	var drift_states = d.trace_states_drift(initial, command, drift_damped, 10, 1.0)
	d.check(drift_states.size() == 10, "drift damping trace complete")
	d.check(
		drift_states[-1].lateral_speed_m_s() > previous_lateral + 1e-6,
		"drift blend retains more lateral velocity than grip"
	)
	var undamped_states = d.trace_states(initial, command, undamped, 60)
	d.check_close(
		undamped_states[-1].lateral_speed_m_s(),
		5.0,
		1e-9,
		"zero-grip control preserves lateral velocity"
	)
	measurements["final_lateral_damped_mps"] = previous_lateral
	measurements["final_lateral_drift_mps"] = drift_states[-1].lateral_speed_m_s()
	measurements["final_lateral_undamped_mps"] = undamped_states[-1].lateral_speed_m_s()


func _case_input_immutability() -> void:
	var state = d.make_state(Vector2(1.5, 2.5), Vector2(3.0, 8.0), 0.3)
	state.surface_id = &"gravel"
	state.gear_index = 2
	state.reverse_engaged = true
	state.drift_active = true
	state.drift_timer_s = 0.25
	state.drift_slip_deg = 12.5
	state.reverse_hold_s = 0.1
	state.surge_cooldown_s = 0.75
	state.drafting_active = true
	state.contact_immunity_s = 0.5
	state.valid_progress_m = 12.5
	var command = DriverCommandScript.create(0.4, 0.7, 0.2, 0.1, true)
	var snapshot := {
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
		"surface_id": state.surface_id,
		"gear_index": state.gear_index,
		"reverse_engaged": state.reverse_engaged,
		"drift_active": state.drift_active,
		"drift_timer_s": state.drift_timer_s,
		"drift_slip_deg": state.drift_slip_deg,
		"reverse_hold_s": state.reverse_hold_s,
		"surge_cooldown_s": state.surge_cooldown_s,
		"drafting_active": state.drafting_active,
		"contact_immunity_s": state.contact_immunity_s,
		"valid_progress_m": state.valid_progress_m,
	}
	var command_snapshot := {
		"steer": command.steer,
		"throttle": command.throttle,
		"brake": command.brake,
		"handbrake": command.handbrake,
		"reset_requested": command.reset_requested,
	}
	var proposal = d.advance(state, command, d.handling_tuning())
	d.check(proposal != null, "immutability scenario produced a proposal")
	if proposal != null:
		d.check(proposal.state != state, "proposal returns a new state object")
		d.check(state.position_m == snapshot["position_m"], "input position unchanged")
		d.check(state.velocity_m_s == snapshot["velocity_m_s"], "input velocity unchanged")
		d.check(state.heading_rad == snapshot["heading_rad"], "input heading unchanged")
		d.check(state.grounded == snapshot["grounded"], "input grounded unchanged")
		d.check(state.surface_id == snapshot["surface_id"], "input surface unchanged")
		d.check(state.gear_index == snapshot["gear_index"], "input gear seam unchanged")
		d.check(
			state.reverse_engaged == snapshot["reverse_engaged"],
			"input reverse flag unchanged"
		)
		d.check(state.drift_active == snapshot["drift_active"], "input drift seam unchanged")
		d.check(state.drift_timer_s == snapshot["drift_timer_s"], "input drift timer unchanged")
		d.check(state.drift_slip_deg == snapshot["drift_slip_deg"], "input slip seam unchanged")
		d.check(state.reverse_hold_s == snapshot["reverse_hold_s"], "input reverse hold unchanged")
		d.check(
			state.surge_cooldown_s == snapshot["surge_cooldown_s"],
			"input surge seam unchanged"
		)
		d.check(
			state.drafting_active == snapshot["drafting_active"],
			"input drafting seam unchanged"
		)
		d.check(
			state.contact_immunity_s == snapshot["contact_immunity_s"],
			"input contact immunity seam unchanged"
		)
		d.check(state.valid_progress_m == snapshot["valid_progress_m"], "input progress seam unchanged")
	d.check(command.steer == command_snapshot["steer"], "input steer unchanged")
	d.check(command.throttle == command_snapshot["throttle"], "input throttle unchanged")
	d.check(command.brake == command_snapshot["brake"], "input brake unchanged")
	d.check(command.handbrake == command_snapshot["handbrake"], "input handbrake unchanged")
	d.check(
		command.reset_requested == command_snapshot["reset_requested"],
		"input reset flag unchanged"
	)
	measurements["state_object_reused"] = proposal != null and proposal.state == state


func _case_deterministic_replay() -> void:
	var tuning = d.handling_tuning()
	var initial = d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 15.0), 0.1)
	var schedule := [
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		DriverCommandScript.create(0.6, 1.0, 0.0, 0.0),
		DriverCommandScript.create(-0.4, 0.0, 0.8, 0.0),
	]
	var first = d.trace_schedule_proposals(initial, schedule, tuning, 60)
	var second = d.trace_schedule_proposals(initial, schedule, tuning, 60)
	var third = d.trace_schedule_proposals(initial, schedule, tuning, 60)
	d.check(first.size() == 180 and second.size() == 180 and third.size() == 180, "replay traces complete")
	var mismatches := 0
	var first_mismatch := ""
	for index in range(min(first.size(), second.size())):
		var a = first[index]
		var b = second[index]
		var same = (
			a.displacement_m == b.displacement_m
			and a.yaw_delta_rad == b.yaw_delta_rad
			and a.state.position_m == b.state.position_m
			and a.state.velocity_m_s == b.state.velocity_m_s
			and a.state.heading_rad == b.state.heading_rad
			and a.state.reverse_engaged == b.state.reverse_engaged
			and a.state.reverse_hold_s == b.state.reverse_hold_s
			and a.state.grounded == b.state.grounded
			and a.state.surface_id == b.state.surface_id
		)
		if not same:
			mismatches += 1
			if first_mismatch == "":
				first_mismatch = "tick %d differs" % (index + 1)
	d.check(mismatches == 0, "deterministic replay is bit-identical (%s)" % first_mismatch)
	# A third run after unrelated allocations must still match the first.
	var third_matches := true
	for index in range(min(first.size(), third.size())):
		if first[index].state.velocity_m_s != third[index].state.velocity_m_s:
			third_matches = false
			break
	d.check(third_matches, "later replay still matches")
	measurements["ticks"] = first.size()
	measurements["mismatches"] = mismatches
	measurements["final_position_m"] = [first[-1].state.position_m.x, first[-1].state.position_m.y]


func _case_car_state_helpers() -> void:
	var headings := [0.0, 0.3, -0.7, 1.9, -2.5]
	for heading in headings:
		var state = d.make_state(Vector2.ZERO, Vector2.ZERO, heading)
		var forward = state.forward_vector()
		var right = state.right_vector()
		# Vector2 stores 32-bit components, so compare against that precision.
		d.check_close(forward.x, sin(heading), 1e-6, "forward x follows sin(heading)")
		d.check_close(forward.y, cos(heading), 1e-6, "forward y follows cos(heading)")
		d.check_close(right.x, cos(heading), 1e-6, "right x follows cos(heading)")
		d.check_close(right.y, -sin(heading), 1e-6, "right y follows -sin(heading)")
		d.check_close(forward.length(), 1.0, 1e-6, "forward unit length")
		d.check_close(right.length(), 1.0, 1e-6, "right unit length")
		d.check_close(forward.dot(right), 0.0, 1e-6, "forward and right are orthogonal")

	var axis_state = d.make_state(Vector2.ZERO, Vector2(3.0, 4.0), 0.0)
	d.check_close(axis_state.speed_m_s(), 5.0, 1e-12, "ground speed magnitude")
	d.check_close(axis_state.forward_speed_m_s(), 4.0, 1e-12, "longitudinal component")
	d.check_close(axis_state.lateral_speed_m_s(), 3.0, 1e-12, "lateral component")
	d.check_close(
		axis_state.slip_deg(),
		rad_to_deg(atan2(3.0, 4.0)),
		1e-9,
		"slip angle of (3,4) at zero heading"
	)
	var zero_velocity = d.make_state(Vector2.ZERO, Vector2.ZERO, 0.4)
	d.check_close(zero_velocity.slip_deg(), 0.0, 1e-12, "zero velocity has zero slip")
	var reverse_travel = d.make_state(Vector2.ZERO, Vector2(0.0, -10.0), 0.0)
	d.check(absf(reverse_travel.slip_deg()) > 179.9, "reversing travel reports about 180 degrees")
	var right_travel = d.make_state(Vector2.ZERO, Vector2(10.0, 0.0), 0.0)
	d.check_close(right_travel.slip_deg(), 90.0, 1e-9, "rightward travel is +90 degrees of slip")
	var left_travel = d.make_state(Vector2.ZERO, Vector2(-10.0, 0.0), 0.0)
	d.check_close(left_travel.slip_deg(), -90.0, 1e-9, "leftward travel is -90 degrees of slip")

	var original = d.make_state(Vector2(1.5, 2.5), Vector2(3.0, 8.0), 0.3)
	original.surface_id = &"gravel"
	original.gear_index = 2
	original.reverse_engaged = true
	original.drift_active = true
	original.drift_timer_s = 0.25
	original.drift_slip_deg = 12.5
	original.surge_cooldown_s = 0.75
	original.drafting_active = true
	original.contact_immunity_s = 0.5
	original.valid_progress_m = 12.5
	var duplicate = original.copy()
	d.check(duplicate != original, "copy returns a new object")
	d.check(duplicate.position_m == original.position_m, "copy position")
	d.check(duplicate.velocity_m_s == original.velocity_m_s, "copy velocity")
	d.check(duplicate.heading_rad == original.heading_rad, "copy heading")
	d.check(duplicate.grounded == original.grounded, "copy grounded")
	d.check(duplicate.surface_id == original.surface_id, "copy surface")
	d.check(duplicate.reverse_engaged == original.reverse_engaged, "copy reverse flag")
	d.check(duplicate.gear_index == original.gear_index, "copy gear seam")
	d.check(duplicate.drift_slip_deg == original.drift_slip_deg, "copy slip seam")
	d.check(duplicate.valid_progress_m == original.valid_progress_m, "copy progress seam")
	duplicate.position_m = Vector2(9.0, 9.0)
	duplicate.velocity_m_s = Vector2(1.0, 1.0)
	duplicate.heading_rad = 1.0
	duplicate.gear_index = 7
	d.check(original.position_m == Vector2(1.5, 2.5), "mutating the copy leaves original position")
	d.check(original.velocity_m_s == Vector2(3.0, 8.0), "mutating the copy leaves original velocity")
	d.check(original.heading_rad == 0.3, "mutating the copy leaves original heading")
	d.check(original.gear_index == 2, "mutating the copy leaves original seams")


func _case_lateral_drag() -> void:
	var curve_pairs := [[0.0, 9.0], [20.0, 0.0], [60.0, 0.0]]
	var aero = d.make_tuning(curve_pairs, 12.0, 1.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 4.0, 8.0)
	var rolling = d.make_tuning(curve_pairs, 12.0, 0.0, 1.0, 0.0, INF, 0.0, 1.0, 0.3, 4.0, 8.0)
	var no_drag = d.make_tuning(curve_pairs, 12.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 4.0, 8.0)
	var idle = DriverCommandScript.create()

	var lateral_initial = d.make_state(Vector2.ZERO, Vector2(10.0, 0.0))
	var lateral_proposal = d.advance(lateral_initial, idle, aero)
	d.check(lateral_proposal != null, "lateral drag produced a proposal")
	var straight_proposal = d.advance(
		d.make_state(Vector2.ZERO, Vector2(0.0, 10.0)), idle, aero
	)
	d.check(straight_proposal != null, "straight drag produced a proposal")
	if lateral_proposal != null and straight_proposal != null:
		var expected := 10.0 - 1.0 * 10.0 * 10.0 * ArcadeMotorScript.DT
		d.check_close(
			lateral_proposal.state.speed_m_s(),
			expected,
			1e-6,
			"aerodynamic drag decays pure lateral velocity"
		)
		d.check_close(
			lateral_proposal.state.forward_speed_m_s(),
			0.0,
			1e-9,
			"lateral drag does not create longitudinal motion"
		)
		d.check_close(
			lateral_proposal.state.lateral_speed_m_s(),
			expected,
			1e-6,
			"drag opposes lateral velocity without reversing it"
		)
		d.check_close(
			straight_proposal.state.speed_m_s(),
			lateral_proposal.state.speed_m_s(),
			1e-9,
			"equal-speed lateral and straight states decay equally"
		)

	var roll_proposal = d.advance(
		d.make_state(Vector2.ZERO, Vector2(0.0, 10.0)), idle, rolling
	)
	d.check(roll_proposal != null, "rolling drag produced a proposal")
	if roll_proposal != null:
		d.check_close(
			roll_proposal.state.speed_m_s(),
			10.0 - 1.0 * ArcadeMotorScript.DT,
			1e-6,
			"rolling drag decays pure longitudinal velocity"
		)

	# The curve takes ground-speed magnitude, not the longitudinal component:
	# at 20 m/s ground speed this curve is zero, so lateral-only 20 m/s gains
	# no engine force.
	var throttle = DriverCommandScript.create(0.0, 1.0, 0.0, 0.0)
	var ground_keyed = d.advance(
		d.make_state(Vector2.ZERO, Vector2(20.0, 0.0)), throttle, no_drag
	)
	d.check(ground_keyed != null, "ground-speed curve probe produced a proposal")
	if ground_keyed != null:
		d.check_close(
			ground_keyed.state.forward_speed_m_s(),
			0.0,
			1e-9,
			"curve is keyed to ground speed, not the zero longitudinal component"
		)
		d.check_close(
			ground_keyed.state.speed_m_s(),
			20.0,
			1e-9,
			"zero ground-speed acceleration adds no speed"
		)

	var trace = d.trace_states(lateral_initial, idle, aero, 60)
	d.check(trace.size() == 60, "lateral decay trace complete")
	var previous := 10.0
	for index in range(trace.size()):
		var speed = trace[index].speed_m_s()
		d.check_finite(speed, "finite lateral decay speed at tick %d" % (index + 1))
		d.check(speed <= previous + 1e-9, "lateral speed never grows under drag")
		d.check(speed >= 0.0, "drag never reverses the car")
		previous = speed
	d.check(previous < 1.0, "sustained drag decays lateral velocity substantially")
	measurements["lateral_after_one_tick_mps"] = (
		lateral_proposal.state.speed_m_s() if lateral_proposal != null else null
	)
	measurements["lateral_after_60_ticks_mps"] = previous


func _case_reverse_input_priority() -> void:
	var tuning = d.handling_tuning()
	var paired = DriverCommandScript.create(0.0, 1.0, 1.0, 0.0)
	var current = d.make_state()
	var flag_changes := 0
	var observed_engaged := false
	for index in range(90):
		var previous = current
		var proposal = d.advance(current, paired, tuning)
		if proposal == null:
			d.check(false, "paired input produced null at tick %d" % (index + 1))
			break
		current = proposal.state
		if current.reverse_engaged != previous.reverse_engaged:
			flag_changes += 1
		if current.reverse_engaged:
			observed_engaged = true
	d.check(not observed_engaged, "throttle+brake together never engages reverse")
	d.check(flag_changes == 0, "reverse flag stays stable under paired input for 90 ticks")

	var brake_only = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)
	var brake_states = d.trace_states(d.make_state(), brake_only, tuning, 60)
	var brake_engaged := false
	for state in brake_states:
		if state.reverse_engaged:
			brake_engaged = true
			break
	d.check(brake_engaged, "control: brake alone engages reverse")

	var engaged = d.make_state(Vector2.ZERO, Vector2(0.0, -3.0))
	engaged.reverse_engaged = true
	var released = d.advance(engaged, paired, tuning)
	d.check(
		released != null and not released.state.reverse_engaged,
		"throttle releases an engaged reverse"
	)
	measurements["paired_flag_changes_90_ticks"] = flag_changes


func _case_reverse_hold_timing() -> void:
	var tuning = d.handling_tuning()
	d.check(
		tuning.reverse_hold_time_s >= ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S - 1e-9,
		"test tuning respects the design minimum hold"
	)
	var zero_hold = d.reverse_tuning(tuning.reverse_trigger_speed_m_s, 0.0)
	d.check(not zero_hold.is_valid(), "zero reverse hold refused by validation")
	var below_minimum = d.reverse_tuning(
		tuning.reverse_trigger_speed_m_s,
		ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S - 1e-3
	)
	d.check(not below_minimum.is_valid(), "hold below 0.3 s refused by validation")
	var minimum = d.reverse_tuning(
		tuning.reverse_trigger_speed_m_s, ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S
	)
	d.check(minimum.is_valid(), "exactly 0.3 s hold accepted")

	var brake_command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)
	var states = d.trace_states(d.make_state(), brake_command, tuning, 60)
	d.check(states.size() == 60, "timing trace complete")
	var engaged_tick := -1
	for index in range(states.size()):
		if states[index].reverse_engaged:
			engaged_tick = index + 1
			break
	d.check(engaged_tick > 0, "brake hold eventually engages reverse")
	var min_ticks := int(
		ceil((ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S - 1e-9) / ArcadeMotorScript.DT)
	)
	if engaged_tick > 0:
		d.check(
			engaged_tick >= min_ticks,
		"engagement waits at least the %.3fs hold (tick %d, min %d)" % [
				ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S, engaged_tick, min_ticks
			]
		)
		d.check(
			not states[min_ticks - 2].reverse_engaged,
			"no engagement on the tick before the hold elapses"
		)
	d.check(not states[0].reverse_engaged, "brake does not engage reverse on the first tick")
	measurements["hold_engaged_tick"] = engaged_tick
	measurements["hold_engagement_time_s"] = (
		engaged_tick * ArcadeMotorScript.DT if engaged_tick > 0 else null
	)
	measurements["hold_min_ticks"] = min_ticks

	# Hold continuity across an airborne branch. A released brake must clear a
	# partial hold in the air so a later press starts fresh on landing; a
	# continuous brake hold carries across the hop without advancing.
	var continuity_tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 0.0]], 0.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var interrupted = d.make_state()
	for _index in range(min_ticks - 6):
		var proposal = d.advance(interrupted, brake_command, continuity_tuning)
		if proposal == null:
			d.check(false, "continuity setup returned null")
			break
		interrupted = proposal.state
	d.check(
		interrupted.reverse_hold_s > 0.0 and not interrupted.reverse_engaged,
		"partial hold accumulated before airtime"
	)
	var airborne = interrupted.copy()
	airborne.grounded = false
	var released_command = DriverCommandScript.create()
	for _index in range(5):
		var proposal = d.advance(airborne, released_command, continuity_tuning)
		if proposal == null:
			d.check(false, "airborne release returned null")
			break
		airborne = proposal.state
	d.check(not airborne.reverse_engaged, "release during airtime does not engage reverse")
	d.check(
		airborne.reverse_hold_s == 0.0,
		"releasing the brake in airtime clears the partial hold"
	)
	var landed = airborne.copy()
	landed.grounded = true
	var landed_states = d.trace_states(landed, brake_command, continuity_tuning, 60)
	var landed_engaged_tick := -1
	for index in range(landed_states.size()):
		if landed_states[index].reverse_engaged:
			landed_engaged_tick = index + 1
			break
	d.check(landed_engaged_tick > 0, "brake hold after landing eventually engages reverse")
	if landed_engaged_tick > 0:
		d.check(
			landed_engaged_tick >= min_ticks,
		"landing engagement waits for a fresh full hold (tick %d, min %d)" % [landed_engaged_tick, min_ticks]
		)
		measurements["airborne_interrupted_engaged_tick"] = landed_engaged_tick

	var continuous = d.make_state()
	for _index in range(min_ticks - 6):
		var proposal = d.advance(continuous, brake_command, continuity_tuning)
		if proposal == null:
			d.check(false, "continuous-hold setup returned null")
			break
		continuous = proposal.state
	var carried_hold_s = continuous.reverse_hold_s
	var continuous_air = continuous.copy()
	continuous_air.grounded = false
	for _index in range(5):
		var proposal = d.advance(continuous_air, brake_command, continuity_tuning)
		if proposal == null:
			d.check(false, "airborne continuous hold returned null")
			break
		continuous_air = proposal.state
	d.check(
		is_equal_approx(continuous_air.reverse_hold_s, carried_hold_s),
		"a brake held through airtime preserves the accumulated hold"
	)
	var continuous_landed = continuous_air.copy()
	continuous_landed.grounded = true
	var continuous_states = d.trace_states(
		continuous_landed, brake_command, continuity_tuning, 60
	)
	var continuous_engaged_tick := -1
	for index in range(continuous_states.size()):
		if continuous_states[index].reverse_engaged:
			continuous_engaged_tick = index + 1
			break
	d.check(
		continuous_engaged_tick > 0 and continuous_engaged_tick < min_ticks,
		"a carried hold completes sooner than a fresh one (tick %d, min %d)" % [continuous_engaged_tick, min_ticks]
	)
	measurements["airborne_carried_hold_s"] = carried_hold_s


func _case_reverse_road_speed() -> void:
	var tuning = d.handling_tuning()
	d.check(
		tuning.reverse_trigger_speed_m_s <= ArcadeMotorScript.REVERSE_TRIGGER_SPEED_MAX_M_S + 1e-9,
		"test tuning respects the design trigger bound"
	)
	var road_trigger = d.reverse_tuning(20.0, tuning.reverse_hold_time_s)
	d.check(not road_trigger.is_valid(), "20 m/s reverse trigger refused by validation")
	var over_trigger = d.reverse_tuning(
		ArcadeMotorScript.REVERSE_TRIGGER_SPEED_MAX_M_S + 0.001, tuning.reverse_hold_time_s
	)
	d.check(not over_trigger.is_valid(), "trigger above 1 m/s refused by validation")
	var at_trigger = d.reverse_tuning(
		ArcadeMotorScript.REVERSE_TRIGGER_SPEED_MAX_M_S, tuning.reverse_hold_time_s
	)
	d.check(at_trigger.is_valid(), "exactly 1 m/s trigger accepted")

	var brake_command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)
	var current = d.make_state(Vector2.ZERO, Vector2(0.0, 20.0))
	var engaged_tick := -1
	var engagement_previous_speed := INF
	for index in range(300):
		var previous = current
		var proposal = d.advance(current, brake_command, tuning)
		if proposal == null:
			d.check(false, "road-speed probe returned null at tick %d" % (index + 1))
			break
		current = proposal.state
		if current.reverse_engaged and not previous.reverse_engaged:
			engaged_tick = index + 1
			engagement_previous_speed = previous.forward_speed_m_s()
			break
	d.check(engaged_tick > 0, "braking from 20 m/s eventually engages reverse")
	if engaged_tick > 0:
		d.check(
			engagement_previous_speed <= ArcadeMotorScript.REVERSE_TRIGGER_SPEED_MAX_M_S + 1e-9,
			"engagement happens at or below 1 m/s (previous speed %s)" % engagement_previous_speed
		)
	var high_states = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, 20.0)), brake_command, tuning, 30
	)
	var high_engaged := false
	for state in high_states:
		if state.reverse_engaged:
			high_engaged = true
			break
	d.check(not high_engaged, "one second of braking from 20 m/s does not engage reverse")

	# New engagement is gated by road-plane speed magnitude, not signed
	# longitudinal speed: a backward roll and a lateral-dominant slide at road
	# speed are both above the trigger and must not engage. An already-engaged
	# reverse is unaffected by the new gate.
	var inert = d.make_tuning(
		[[0.0, 9.0], [20.0, 0.0]], 0.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var backward_fast = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, -5.0)), brake_command, inert, 60
	)
	d.check(not backward_fast[-1].reverse_engaged, "-5 m/s backward roll does not engage reverse")
	var lateral_dominant = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(-20.0, 0.0)), brake_command, inert, 60
	)
	d.check(
		not lateral_dominant[-1].reverse_engaged,
		"pure lateral slide at 20 m/s does not engage reverse"
	)
	var already_engaged = d.make_state(Vector2.ZERO, Vector2(0.0, -5.0))
	already_engaged.reverse_engaged = true
	var kept = d.advance(already_engaged, brake_command, tuning)
	d.check(
		kept != null and kept.state.reverse_engaged,
		"an already-engaged reverse at -5 m/s stays engaged"
	)

	# With braking, a backward roll decelerates into the allowed range and
	# engages only after a full hold measured from that crossing.
	var min_ticks := int(
		ceil((ArcadeMotorScript.REVERSE_HOLD_TIME_MIN_S - 1e-9) / ArcadeMotorScript.DT)
	)
	var rolling_back = d.make_state(Vector2.ZERO, Vector2(0.0, -5.0))
	var decel_states = d.trace_states(rolling_back, brake_command, tuning, 300)
	var gate_open_tick := -1
	for index in range(decel_states.size()):
		var pre_state = rolling_back if index == 0 else decel_states[index - 1]
		if pre_state.speed_m_s() <= tuning.reverse_trigger_speed_m_s + 1e-9:
			gate_open_tick = index + 1
			break
	var decel_engaged_tick := -1
	for index in range(decel_states.size()):
		if decel_states[index].reverse_engaged:
			decel_engaged_tick = index + 1
			break
	d.check(gate_open_tick > 0, "backward roll reaches the allowed speed range")
	d.check(
		decel_engaged_tick > gate_open_tick,
		"backward roll engages only after entering the range"
	)
	if gate_open_tick > 0 and decel_engaged_tick > 0:
		var pre_engagement = (
			rolling_back if decel_engaged_tick == 1 else decel_states[decel_engaged_tick - 2]
		)
		d.check(
			pre_engagement.speed_m_s() <= tuning.reverse_trigger_speed_m_s + 1e-9,
			"engagement pre-state is at or below 1 m/s"
		)
		d.check(
			decel_engaged_tick >= gate_open_tick + min_ticks - 1,
		"backward engagement waits for the full hold after deceleration (tick %d, gate tick %d, min %d)" % [
				decel_engaged_tick, gate_open_tick, min_ticks
			]
		)

	# Strict threshold boundary with zero forces keeps the speed fixed at its
	# initial value, so these probes isolate the comparison itself: exactly
	# 1 m/s in either travel direction must not even accumulate hold, just below
	# must wait the full configured uninterrupted hold, and just above never
	# engages.
	var offset := 1e-6
	var boundary_hold_ticks := int(
		ceil((inert.reverse_hold_time_s - 1e-9) / ArcadeMotorScript.DT)
	)
	var exact_forward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, 1.0)), brake_command, inert, 60
	)
	var exact_backward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, -1.0)), brake_command, inert, 60
	)
	var below_forward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, 1.0 - offset)), brake_command, inert, 60
	)
	var below_backward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, -(1.0 - offset))), brake_command, inert, 60
	)
	var above_forward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, 1.0 + offset)), brake_command, inert, 60
	)
	var above_backward = d.trace_states(
		d.make_state(Vector2.ZERO, Vector2(0.0, -(1.0 + offset))), brake_command, inert, 60
	)

	var exact_forward_max_hold := 0.0
	for state in exact_forward:
		d.check(not state.reverse_engaged, "exactly +1 m/s forward never engages reverse")
		exact_forward_max_hold = maxf(exact_forward_max_hold, state.reverse_hold_s)
	var exact_backward_max_hold := 0.0
	for state in exact_backward:
		d.check(not state.reverse_engaged, "exactly -1 m/s backward never engages reverse")
		exact_backward_max_hold = maxf(exact_backward_max_hold, state.reverse_hold_s)
	d.check(exact_forward_max_hold == 0.0, "exactly +1 m/s forward accumulates no reverse hold")
	d.check(exact_backward_max_hold == 0.0, "exactly -1 m/s backward accumulates no reverse hold")

	var below_forward_tick := _first_engaged_tick(below_forward)
	var below_backward_tick := _first_engaged_tick(below_backward)
	d.check(
		below_forward_tick == boundary_hold_ticks,
		"just below +1 m/s engages only after the configured hold (tick %d, expected %d)" % [
			below_forward_tick, boundary_hold_ticks
		]
	)
	d.check(
		below_backward_tick == boundary_hold_ticks,
		"just below -1 m/s engages only after the configured hold (tick %d, expected %d)" % [
			below_backward_tick, boundary_hold_ticks
		]
	)
	d.check(not above_forward[-1].reverse_engaged, "just above +1 m/s never engages reverse")
	d.check(not above_backward[-1].reverse_engaged, "just above -1 m/s never engages reverse")

	measurements["road_speed_engaged_tick"] = engaged_tick
	measurements["road_speed_at_engagement_mps"] = engagement_previous_speed
	measurements["backward_decel_gate_open_tick"] = gate_open_tick
	measurements["backward_decel_engaged_tick"] = decel_engaged_tick
	measurements["boundary_exact_forward_max_hold_s"] = exact_forward_max_hold
	measurements["boundary_exact_backward_max_hold_s"] = exact_backward_max_hold
	measurements["boundary_below_forward_tick"] = below_forward_tick
	measurements["boundary_below_backward_tick"] = below_backward_tick


func _case_reverse_top_speed() -> void:
	var tuning = d.handling_tuning()
	var brake_command = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)

	var committed = d.make_state(Vector2.ZERO, Vector2(0.0, -20.0))
	committed.reverse_engaged = true
	var committed_proposal = d.advance(committed, brake_command, tuning)
	d.check(committed_proposal != null, "committed fast reverse produced a proposal")
	if committed_proposal != null:
		var speed = committed_proposal.state.forward_speed_m_s()
		d.check(
			speed < -tuning.reverse_top_speed_m_s - 1.0,
			"committed -20 m/s is not snapped toward the %.1f m/s cap" % tuning.reverse_top_speed_m_s
		)
		d.check(speed > -20.0 - 1e-6, "committed -20 m/s only decays under drag")
		measurements["committed_reverse_after_mps"] = speed

	# The cap still limits newly applied reverse drive when approaching the top.
	var strong = d.handling_tuning()
	strong.reverse_acceleration_m_s2 = 40.0
	var approaching = d.make_state(Vector2.ZERO, Vector2(0.0, -7.99))
	approaching.reverse_engaged = true
	var capped_proposal = d.advance(approaching, brake_command, strong)
	d.check(capped_proposal != null, "capped approach produced a proposal")
	if capped_proposal != null:
		var capped_speed = capped_proposal.state.forward_speed_m_s()
		d.check(
			capped_speed >= -strong.reverse_top_speed_m_s - 1e-9,
			"newly applied reverse drive never exceeds the cap"
		)
		d.check(
			capped_speed > -strong.reverse_top_speed_m_s - 0.1,
			"the cap holds a strong approach near the top instead of allowing %s" % capped_speed
		)
		measurements["capped_reverse_speed_mps"] = capped_speed


func _case_nonfinite_refusal() -> void:
	var tuning = d.handling_tuning()
	# Exact coordinator negative control: finite extreme inputs validate, but
	# the uncapped yaw math overflows to Inf/NaN.
	var extreme = tuning
	extreme.yaw_gain_grip = 1e300
	extreme.max_yaw_rate_rad_s = INF
	extreme.drag_aerodynamic = 0.0
	extreme.drag_rolling = 0.0
	d.check(extreme.is_valid(), "negative-control tuning validates")
	var huge_velocity = d.make_state(Vector2.ZERO, Vector2(0.0, 1e20))
	var steering = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var overflow = ArcadeMotorScript.propose(huge_velocity, steering, extreme)
	d.check(overflow == null, "nonfinite yaw proposal from finite extreme inputs refused")

	var extreme_curve = d.make_tuning(
		[[0.0, 1e308], [60.0, 0.0]], 12.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 4.0, 8.0
	)
	d.check(extreme_curve.is_valid(), "extreme curve tuning validates")
	var curve_overflow = ArcadeMotorScript.propose(
		d.make_state(), DriverCommandScript.create(0.0, 1.0, 0.0, 0.0), extreme_curve
	)
	d.check(curve_overflow == null, "overflowing acceleration-curve proposal refused")

	var normal = ArcadeMotorScript.propose(
		d.make_state(Vector2.ZERO, Vector2(0.0, 10.0)),
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		d.handling_tuning()
	)
	d.check(normal != null and normal.state.is_finite(), "ordinary proposal remains available")
	measurements["overflow_refused"] = overflow == null
	measurements["curve_overflow_refused"] = curve_overflow == null


func _case_drift_blend_endpoints() -> void:
	# Explicit yaw-only/damping tuning: no force or drag, so one tick isolates
	# the yaw gain and lateral damping selected by the drift blend.
	var tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 0.0]],
		0.0, 0.0, 0.0,
		0.12, INF, 4.0,
		1.0, 0.3, 0.0, 0.0,
		0.30, 1.0
	)
	var steer_right = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var idle = DriverCommandScript.create()

	# Blend 0 must be byte-for-byte the legacy four-argument grip result.
	var legacy_state = d.make_state(Vector2(0.0, 0.0), Vector2(5.0, 10.0), 0.25)
	var legacy = ArcadeMotorScript.propose(
		legacy_state, steer_right, tuning, ArcadeMotorScript.DT
	)
	var neutral = d.advance_drift(legacy_state, steer_right, tuning, 0.0, 1.0)
	d.check(legacy != null and neutral != null, "blend endpoint proposals exist")
	if legacy != null and neutral != null:
		d.check(neutral.state.position_m == legacy.state.position_m, "blend 0 position exact")
		d.check(neutral.state.velocity_m_s == legacy.state.velocity_m_s, "blend 0 velocity exact")
		d.check(neutral.state.heading_rad == legacy.state.heading_rad, "blend 0 heading exact")
		d.check(
			neutral.state.reverse_engaged == legacy.state.reverse_engaged,
			"blend 0 reverse flag exact"
		)
		d.check(
			neutral.state.reverse_hold_s == legacy.state.reverse_hold_s,
			"blend 0 reverse hold exact"
		)
		d.check(neutral.displacement_m == legacy.displacement_m, "blend 0 displacement exact")
		d.check(neutral.yaw_delta_rad == legacy.yaw_delta_rad, "blend 0 yaw delta exact")
		var defaulted = d.advance(legacy_state, steer_right, tuning)
		d.check(defaulted != null, "default-argument proposal exists")
		if defaulted != null:
			d.check(
				defaulted.yaw_delta_rad == neutral.yaw_delta_rad,
				"default drift arguments match explicit neutral"
			)
			d.check(
				defaulted.displacement_m == neutral.displacement_m,
				"default drift arguments match neutral displacement"
			)

	# Yaw gain: steer 1 at 10 m/s forward gives yaw_delta = gain * 10 * DT.
	var forward = d.make_state(Vector2.ZERO, Vector2(0.0, 10.0))
	var grip_yaw = d.advance_drift(forward, steer_right, tuning, 0.0)
	var drift_yaw = d.advance_drift(forward, steer_right, tuning, 1.0)
	var quarter_yaw = d.advance_drift(forward, steer_right, tuning, 0.25)
	d.check(grip_yaw != null and drift_yaw != null and quarter_yaw != null, "yaw blend proposals exist")
	if grip_yaw != null and drift_yaw != null and quarter_yaw != null:
		var expected_grip := 0.12 * 10.0 * ArcadeMotorScript.DT
		var expected_drift := 0.30 * 10.0 * ArcadeMotorScript.DT
		var expected_quarter := lerpf(0.12, 0.30, 0.25) * 10.0 * ArcadeMotorScript.DT
		d.check_close(grip_yaw.yaw_delta_rad, expected_grip, 1e-12, "blend 0 yaw uses grip gain")
		d.check_close(drift_yaw.yaw_delta_rad, expected_drift, 1e-12, "blend 1 yaw uses drift gain")
		d.check_close(
			quarter_yaw.yaw_delta_rad,
			expected_quarter,
			1e-12,
			"intermediate yaw interpolates"
		)
		# Exact endpoint identity: a tuning whose grip and drift values are equal
		# gives the same yaw at blend 0 and blend 1.
		var symmetric = d.make_tuning(
			[[0.0, 9.0], [20.0, 0.0]],
			0.0, 0.0, 0.0,
			0.2, INF, 3.0,
			1.0, 0.3, 0.0, 0.0,
			0.2, 3.0
		)
		var sym_zero = d.advance_drift(forward, steer_right, symmetric, 0.0)
		var sym_one = d.advance_drift(forward, steer_right, symmetric, 1.0)
		if sym_zero != null and sym_one != null:
			d.check(
				sym_zero.yaw_delta_rad == sym_one.yaw_delta_rad,
				"equal grip/drift tuning yaw is blend-independent"
			)
			d.check(
				sym_zero.state.velocity_m_s == sym_one.state.velocity_m_s,
				"equal grip/drift tuning velocity is blend-independent"
			)

	# Lateral grip (M1.3): the tires rotate the momentum velocity toward the
	# nose by exactly `grip_rate * dt` on the first tick, preserving speed. The
	# old exponential-decay invariant was replaced by this bounded rotation.
	var sliding = d.make_state(Vector2.ZERO, Vector2(5.0, 10.0))
	var initial_slip_deg := absf(sliding.slip_deg())
	var grip_damp = d.advance_drift(sliding, idle, tuning, 0.0)
	var drift_damp = d.advance_drift(sliding, idle, tuning, 1.0)
	var half_damp = d.advance_drift(sliding, idle, tuning, 0.5)
	d.check(grip_damp != null and drift_damp != null and half_damp != null, "damping blend proposals exist")
	if grip_damp != null and drift_damp != null and half_damp != null:
		var expected_grip_slip := initial_slip_deg - rad_to_deg(4.0 * ArcadeMotorScript.DT)
		var expected_drift_slip := initial_slip_deg - rad_to_deg(1.0 * ArcadeMotorScript.DT)
		var expected_half_slip := initial_slip_deg - rad_to_deg(
			lerpf(4.0, 1.0, 0.5) * ArcadeMotorScript.DT
		)
		# CarState stores Vector2 components in 32-bit floats, so the measured
		# slip carries that quantization; 1e-3 is far tighter than the grip-rate
		# separation being asserted.
		d.check_close(
			absf(grip_damp.state.slip_deg()),
			expected_grip_slip,
			1e-3,
			"blend 0 grip rotates by the grip rate"
		)
		d.check_close(
			absf(drift_damp.state.slip_deg()),
			expected_drift_slip,
			1e-3,
			"blend 1 grip rotates by the drift rate"
		)
		d.check_close(
			absf(half_damp.state.slip_deg()),
			expected_half_slip,
			1e-3,
			"intermediate grip rate interpolates"
		)
		d.check_close(
			grip_damp.state.speed_m_s(),
			sliding.speed_m_s(),
			1e-5,
			"grip rotation preserves speed"
		)
		d.check(
			absf(drift_damp.state.slip_deg()) > absf(grip_damp.state.slip_deg()),
			"drift grip rate is weaker than grip"
		)
		d.check(
			grip_damp.state.forward_speed_m_s() > sliding.forward_speed_m_s(),
			"grip rotation moves velocity toward the nose"
		)
		measurements["blend0_yaw_delta_rad"] = grip_yaw.yaw_delta_rad
		measurements["blend1_yaw_delta_rad"] = drift_yaw.yaw_delta_rad
		measurements["blend0_slip_deg"] = absf(grip_damp.state.slip_deg())
		measurements["blend1_slip_deg"] = absf(drift_damp.state.slip_deg())


func _case_drift_immutability() -> void:
	var tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]],
		12.0, 0.0009, 0.25, 0.12, 1.6, 4.0,
		1.0, 0.3, 4.0, 8.0,
		0.28, 1.5
	)
	var tuning_snapshot := {
		"yaw_gain_grip": tuning.yaw_gain_grip,
		"yaw_gain_drift": tuning.yaw_gain_drift,
		"max_yaw_rate_rad_s": tuning.max_yaw_rate_rad_s,
		"lateral_damping_grip_per_s": tuning.lateral_damping_grip_per_s,
		"lateral_damping_drift_per_s": tuning.lateral_damping_drift_per_s,
	}
	var state = d.make_state(Vector2(1.5, 2.5), Vector2(5.0, 12.0), 0.3)
	var state_snapshot := {
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
	}
	var command = DriverCommandScript.create(0.6, 0.4, 0.0, 0.0)
	var proposal = d.advance_drift(state, command, tuning, 0.5, 0.75)
	d.check(proposal != null, "drift immutability proposal exists")
	if proposal != null:
		d.check(proposal.state != state, "drift proposal returns a new state object")
		d.check(state.position_m == state_snapshot["position_m"], "drift input position unchanged")
		d.check(state.velocity_m_s == state_snapshot["velocity_m_s"], "drift input velocity unchanged")
		d.check(state.heading_rad == state_snapshot["heading_rad"], "drift input heading unchanged")
		d.check(state.grounded == state_snapshot["grounded"], "drift input grounded unchanged")
	d.check(tuning.yaw_gain_grip == tuning_snapshot["yaw_gain_grip"], "tuning grip yaw unchanged")
	d.check(tuning.yaw_gain_drift == tuning_snapshot["yaw_gain_drift"], "tuning drift yaw unchanged")
	d.check(
		tuning.max_yaw_rate_rad_s == tuning_snapshot["max_yaw_rate_rad_s"],
		"tuning yaw clamp unchanged"
	)
	d.check(
		tuning.lateral_damping_grip_per_s == tuning_snapshot["lateral_damping_grip_per_s"],
		"tuning grip damping unchanged"
	)
	d.check(
		tuning.lateral_damping_drift_per_s == tuning_snapshot["lateral_damping_drift_per_s"],
		"tuning drift damping unchanged"
	)
	# A refused drift input must also leave every input untouched.
	var refused = d.advance_drift(state, command, tuning, 2.0, 1.0)
	d.check(refused == null, "out-of-range drift input refused")
	d.check(
		tuning.yaw_gain_drift == tuning_snapshot["yaw_gain_drift"],
		"refused drift input leaves tuning unchanged"
	)
	measurements["drift_yaw_gain_grip"] = tuning.yaw_gain_grip
	measurements["drift_yaw_gain_drift"] = tuning.yaw_gain_drift


func _case_drift_deterministic_replay() -> void:
	var tuning = d.make_tuning(
		[[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]],
		12.0, 0.0009, 0.25, 0.12, 1.6, 4.0,
		1.0, 0.3, 4.0, 8.0,
		0.30, 1.0
	)
	var initial = d.make_state(Vector2(0.0, 0.0), Vector2(4.0, 15.0), 0.1)
	var schedule := [
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		DriverCommandScript.create(0.6, 1.0, 0.0, 0.0),
		DriverCommandScript.create(-0.4, 0.0, 0.8, 0.0),
	]
	var first = d.trace_schedule_proposals(initial, schedule, tuning, 60, 0.5, 0.8)
	var second = d.trace_schedule_proposals(initial, schedule, tuning, 60, 0.5, 0.8)
	var third = d.trace_schedule_proposals(initial, schedule, tuning, 60, 0.5, 0.8)
	d.check(first.size() == 180 and second.size() == 180 and third.size() == 180, "drift replay traces complete")
	var mismatches := 0
	var first_mismatch := ""
	for index in range(first.size()):
		var a = first[index]
		var b = second[index]
		var same = (
			a.displacement_m == b.displacement_m
			and a.yaw_delta_rad == b.yaw_delta_rad
			and a.state.position_m == b.state.position_m
			and a.state.velocity_m_s == b.state.velocity_m_s
			and a.state.heading_rad == b.state.heading_rad
			and a.state.reverse_engaged == b.state.reverse_engaged
			and a.state.reverse_hold_s == b.state.reverse_hold_s
		)
		if not same:
			mismatches += 1
			if first_mismatch == "":
				first_mismatch = "tick %d differs" % (index + 1)
	d.check(mismatches == 0, "drift replay is bit-identical (%s)" % first_mismatch)
	var third_matches := true
	for index in range(first.size()):
		if first[index].state.velocity_m_s != third[index].state.velocity_m_s:
			third_matches = false
			break
	d.check(third_matches, "later drift replay still matches")
	measurements["drift_replay_ticks"] = first.size()
	measurements["drift_replay_mismatches"] = mismatches
	measurements["drift_final_position_m"] = [first[-1].state.position_m.x, first[-1].state.position_m.y]


func _case_drift_invalid_refusal() -> void:
	var tuning = d.handling_tuning()
	var state = d.make_state(Vector2(0.0, 0.0), Vector2(5.0, 12.0))
	var command = DriverCommandScript.create(0.4, 0.6, 0.0, 0.0)
	d.check(d.advance_drift(state, command, tuning, -0.01, 1.0) == null, "negative drift blend refused")
	d.check(d.advance_drift(state, command, tuning, 1.01, 1.0) == null, "drift blend above 1 refused")
	d.check(d.advance_drift(state, command, tuning, NAN, 1.0) == null, "NaN drift blend refused")
	d.check(d.advance_drift(state, command, tuning, INF, 1.0) == null, "Inf drift blend refused")
	d.check(d.advance_drift(state, command, tuning, 0.5, -0.01) == null, "negative stability factor refused")
	d.check(d.advance_drift(state, command, tuning, 0.5, 1.01) == null, "stability factor above 1 refused")
	d.check(d.advance_drift(state, command, tuning, 0.5, NAN) == null, "NaN stability factor refused")
	d.check(d.advance_drift(state, command, tuning, 0.5, INF) == null, "Inf stability factor refused")
	d.check(d.advance_drift(state, command, tuning, 0.0, 0.0) != null, "lower stability boundary accepted")
	d.check(d.advance_drift(state, command, tuning, 1.0, 1.0) != null, "upper drift/stability boundary accepted")
	d.check(d.advance_drift(state, command, tuning, 0.5, 0.5) != null, "interior drift/stability accepted")
	measurements["drift_refusals"] = 8


# ---------------------------------------------------------------------------
# Lateral grip (M1.3) cases
# ---------------------------------------------------------------------------


func _case_lateral_grip_slip() -> void:
	# Explicit slip-demonstration tuning: no drag and no longitudinal force, so
	# the speed stays constant and the slip dynamics are isolated. The grip and
	# drift yaw gains are equal; only the grip rate changes with the blend.
	var tuning = d.make_tuning(
		[[0.0, 0.0], [60.0, 0.0]],
		0.0, 0.0, 0.0,
		0.12, INF, 4.0,
		1.0, 0.3, 0.0, 0.0,
		0.12, 1.0
	)
	var initial = d.make_state(Vector2.ZERO, Vector2(0.0, 10.0))
	var steer_right = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	d.check(steer_right.handbrake == 0.0, "slip demonstration uses no handbrake")

	var grip_states = d.trace_states_drift(initial, steer_right, tuning, 120, 0.0)
	var drift_states = d.trace_states_drift(initial, steer_right, tuning, 120, 1.0)
	d.check(grip_states.size() == 120 and drift_states.size() == 120, "slip traces complete")

	var drift_slips := []
	for state in drift_states:
		var slip = state.slip_deg()
		drift_slips.append(slip)
		d.check_finite(slip, "finite drift slip")
		d.check(absf(slip) < 45.0, "drift slip stays bounded below 45 degrees")
		d.check_close(state.speed_m_s(), 10.0, 1e-4, "slip demonstration preserves speed")
	var sustained := 0
	for index in range(60, drift_slips.size()):
		if absf(drift_slips[index]) > 5.0:
			sustained += 1
	d.check(sustained == 60, "drift blend holds a slip above 5 degrees for 1 s")
	d.check(drift_slips[-1] < -5.0, "right steer puts the velocity left of the nose")

	var grip_slips := []
	for state in grip_states:
		grip_slips.append(state.slip_deg())
	d.check(
		absf(grip_slips[-1]) < absf(drift_slips[-1]) - 5.0,
		"grip blend slip is smaller than drift blend slip"
	)
	d.check(absf(grip_slips[-1]) < 1.0, "grip blend corrects the slip")

	# Unwinding the steer removes the yaw input; the grip rotates the velocity
	# back to the nose and the slip recovers to zero.
	var unwind = DriverCommandScript.create()
	var recovered = d.trace_states_drift(drift_states[-1], unwind, tuning, 60, 1.0)
	d.check(recovered.size() == 60, "recovery trace complete")
	d.check(absf(recovered[-1].slip_deg()) < 0.01, "slip recovers after the steer unwinds")
	d.check(
		absf(recovered[-1].slip_deg()) < absf(drift_slips[-1]),
		"recovery reduces the slip"
	)
	measurements["drift_final_slip_deg"] = drift_slips[-1]
	measurements["grip_final_slip_deg"] = grip_slips[-1]
	measurements["recovered_slip_deg"] = recovered[-1].slip_deg()
	measurements["sustained_slip_ticks"] = sustained


func _case_lateral_grip_immutability_replay() -> void:
	var tuning = d.make_tuning(
		[[0.0, 0.0], [60.0, 0.0]],
		0.0, 0.0, 0.0,
		0.12, INF, 4.0,
		1.0, 0.3, 0.0, 0.0,
		0.12, 1.0
	)
	var state = d.make_state(Vector2(1.5, 2.5), Vector2(2.0, 10.0), 0.3)
	var state_snapshot := {
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
	}
	var command = DriverCommandScript.create(0.8, 0.0, 0.0, 0.0)
	var schedule := [
		DriverCommandScript.create(0.8, 0.0, 0.0, 0.0),
		DriverCommandScript.create(-0.5, 0.0, 0.0, 0.0),
		DriverCommandScript.create(0.0, 0.0, 0.0, 0.0),
	]
	var first = d.trace_schedule_proposals(state, schedule, tuning, 40, 1.0, 1.0)
	var second = d.trace_schedule_proposals(state, schedule, tuning, 40, 1.0, 1.0)
	d.check(first.size() == 120 and second.size() == 120, "grip replay traces complete")
	var mismatches := 0
	for index in range(first.size()):
		var a = first[index]
		var b = second[index]
		if (
			a.displacement_m != b.displacement_m
			or a.yaw_delta_rad != b.yaw_delta_rad
			or a.state.position_m != b.state.position_m
			or a.state.velocity_m_s != b.state.velocity_m_s
			or a.state.heading_rad != b.state.heading_rad
		):
			mismatches += 1
	d.check(mismatches == 0, "grip replay is bit-identical")
	d.check(state.position_m == state_snapshot["position_m"], "grip input position unchanged")
	d.check(state.velocity_m_s == state_snapshot["velocity_m_s"], "grip input velocity unchanged")
	d.check(state.heading_rad == state_snapshot["heading_rad"], "grip input heading unchanged")
	d.check(state.grounded == state_snapshot["grounded"], "grip input grounded unchanged")
	d.check(command.steer == 0.8, "grip input command unchanged")
	# The default four-argument call uses the grip coefficients. Copying the
	# drift coefficients into the grip slots must match an explicit blend-1
	# call, so the slip path is not hidden behind the drift seam.
	var copied = d.make_tuning(
		[[0.0, 0.0], [60.0, 0.0]],
		0.0, 0.0, 0.0,
		0.12, INF, 1.0,
		1.0, 0.3, 0.0, 0.0
	)
	var default_path = d.advance(state, command, copied)
	var explicit_path = d.advance_drift(state, command, tuning, 1.0)
	d.check(default_path != null and explicit_path != null, "default/explicit slip proposals exist")
	if default_path != null and explicit_path != null:
		d.check(
			default_path.state.velocity_m_s == explicit_path.state.velocity_m_s,
			"default-argument grip tuning matches explicit drift tuning"
		)
	measurements["grip_replay_mismatches"] = mismatches


# ---------------------------------------------------------------------------
# Surge kernel cases
# ---------------------------------------------------------------------------


func _case_surge_grant_curve() -> void:
	var delta := 1.0
	var duration := 0.5
	var cooldown := 2.0

	# Cooldown gate: no grant at or before the trigger, or inside the cooldown.
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, 0.0) == 0.0, "surge grant is zero at the trigger")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown - 1e-9) == 0.0, "surge grant is zero inside the cooldown")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, -1.0) == 0.0, "negative since-trigger refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, -1.0, 0.0) == 0.0, "negative cooldown refused")

	# Ramp endpoints and the documented smoothstep interior.
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown) == 0.0, "surge grant starts at zero")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + duration) == delta, "surge grant reaches the delta")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 2.0 * duration) == delta, "surge grant holds the delta")
	d.check_close(
		ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.5 * duration),
		0.5 * delta,
		1e-12,
		"surge smoothstep midpoint is half the delta"
	)
	for fraction: float in [0.25, 0.75]:
		var expected := delta * fraction * fraction * (3.0 - 2.0 * fraction)
		d.check_close(
			ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + fraction * duration),
			expected,
			1e-12,
			"surge grant follows the documented smoothstep at %.2f" % fraction
		)

	# Smoothness: monotone, bounded, and C1 (near-zero slope at both ends).
	var samples := 21
	var previous := 0.0
	for index in range(samples + 1):
		var since := cooldown + float(index) / float(samples) * duration
		var grant := ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, since)
		d.check_finite(grant, "finite surge grant at ramp sample %d" % index)
		d.check(grant >= previous - 1e-12, "surge ramp is monotone at sample %d" % index)
		d.check(grant >= 0.0 and grant <= delta + 1e-12, "surge grant stays within [0, delta] at sample %d" % index)
		previous = grant
	var mid_slope := (
		ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.5 * duration + 1e-3)
		- ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.5 * duration - 1e-3)
	) / 2e-3
	var start_slope := (
		ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 1e-3)
		- ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown)
	) / 1e-3
	var end_slope := (
		ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + duration)
		- ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + duration - 1e-3)
	) / 1e-3
	d.check(absf(start_slope) < 0.1 * mid_slope + 1e-9, "surge ramp has zero slope at the start")
	d.check(absf(end_slope) < 0.1 * mid_slope + 1e-9, "surge ramp has zero slope at the end")

	# Zero cooldown removes the gate and starts the ramp at the trigger.
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, 0.0, 0.0) == 0.0, "zero cooldown still starts at zero")
	d.check_close(
		ArcadeMotorScript.surge_grant_m_s(delta, duration, 0.0, 0.5 * duration),
		0.5 * delta,
		1e-12,
		"zero cooldown midpoint"
	)
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, 0.0, duration) == delta, "zero cooldown endpoint")

	# Invalid inputs return zero rather than a nonfinite grant.
	d.check(ArcadeMotorScript.surge_grant_m_s(0.0, duration, cooldown, cooldown + duration) == 0.0, "zero delta refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(-1.0, duration, cooldown, cooldown + duration) == 0.0, "negative delta refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, 0.0, cooldown, cooldown + duration) == 0.0, "zero duration refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, -1.0, cooldown, cooldown + duration) == 0.0, "negative duration refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(NAN, duration, cooldown, cooldown + duration) == 0.0, "NaN delta refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, NAN, cooldown, cooldown + duration) == 0.0, "NaN duration refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, NAN, cooldown + duration) == 0.0, "NaN cooldown refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, NAN) == 0.0, "NaN since-trigger refused")
	d.check(ArcadeMotorScript.surge_grant_m_s(INF, duration, cooldown, cooldown + duration) == 0.0, "Inf delta refused")

	# Pure deterministic function: repeated calls agree exactly.
	var replay := true
	for _index in range(10):
		if (
			ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.37 * duration)
			!= ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.37 * duration)
		):
			replay = false
	d.check(replay, "surge helper is deterministic")
	measurements["surge_midpoint_mps"] = ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + 0.5 * duration)
	measurements["surge_endpoint_mps"] = ArcadeMotorScript.surge_grant_m_s(delta, duration, cooldown, cooldown + duration)


func _case_surge_grant_applied() -> void:
	var tuning = d.make_tuning(
		[[0.0, 0.0], [20.0, 0.0]], 0.0, 0.0, 0.0, 0.0, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var idle = DriverCommandScript.create()
	var state = d.make_state(Vector2.ZERO, Vector2.ZERO)
	var grant := 2.0
	var proposal = d.advance_surge(state, idle, tuning, grant)
	d.check(proposal != null, "surge grant proposal exists")
	# CarState stores Vector2 components in 32-bit floats, so displacement and
	# the post-drag speed carry that quantization; 1e-6 is far tighter than the
	# effect being asserted.
	if proposal != null:
		d.check_close(proposal.state.forward_speed_m_s(), grant, 1e-12, "surge grant adds to forward speed")
		d.check_close(proposal.state.lateral_speed_m_s(), 0.0, 1e-12, "surge grant adds no lateral speed")
		d.check_close(proposal.state.speed_m_s(), grant, 1e-12, "surge grant is the ground speed from rest")
		d.check_close(proposal.displacement_m.y, grant * 0.5 * ArcadeMotorScript.DT, 1e-6, "surge grant moves the car forward")
		d.check_close(proposal.displacement_m.x, 0.0, 1e-12, "surge grant displaces no lateral motion")
		var control = d.advance(state, idle, tuning)
		d.check(control != null, "no-grant control exists")
		if control != null:
			d.check_close(control.state.forward_speed_m_s(), 0.0, 1e-12, "no-grant control stays at rest")
			d.check_close(control.displacement_m.length(), 0.0, 1e-12, "no-grant control does not move")

	# The grant is applied before yaw, so steering authority sees the granted
	# speed: yaw_delta = steer * yaw_gain * grant * DT.
	var yaw_tuning = d.make_tuning(
		[[0.0, 0.0], [20.0, 0.0]], 0.0, 0.0, 0.0, 0.5, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var steering = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var yaw_proposal = d.advance_surge(state, steering, yaw_tuning, grant)
	d.check(yaw_proposal != null, "surge yaw proposal exists")
	if yaw_proposal != null:
		d.check_close(
			yaw_proposal.yaw_delta_rad,
			0.5 * grant * ArcadeMotorScript.DT,
			1e-12,
			"surge grant is visible to yaw"
		)
		var yaw_control = d.advance(state, steering, yaw_tuning)
		d.check(yaw_control != null, "yaw control exists")
		if yaw_control != null:
			d.check_close(yaw_control.yaw_delta_rad, 0.0, 1e-12, "no-grant yaw control has no authority at rest")

	# The grant is applied before drag: rolling drag decays the granted speed
	# in the same tick instead of ignoring it.
	var drag_tuning = d.make_tuning(
		[[0.0, 0.0], [20.0, 0.0]], 0.0, 0.0, 1.0, 0.0, INF, 0.0, 1.0, 0.3, 0.0, 0.0
	)
	var drag_proposal = d.advance_surge(state, idle, drag_tuning, grant)
	d.check(drag_proposal != null, "surge drag proposal exists")
	if drag_proposal != null:
		d.check_close(
			drag_proposal.state.forward_speed_m_s(),
			grant - ArcadeMotorScript.DT,
			1e-6,
			"surge grant is added before drag"
		)
	measurements["surge_grant_speed_mps"] = proposal.state.forward_speed_m_s() if proposal != null else null
	measurements["surge_grant_yaw_delta_rad"] = yaw_proposal.yaw_delta_rad if yaw_proposal != null else null
	measurements["surge_grant_after_drag_mps"] = drag_proposal.state.forward_speed_m_s() if drag_proposal != null else null


func _case_surge_invalid_refusal() -> void:
	var tuning = d.handling_tuning()
	var state = d.make_state(Vector2.ZERO, Vector2(0.0, 10.0))
	var command = DriverCommandScript.create(0.0, 0.5, 0.0, 0.0)
	d.check(d.advance_surge(state, command, tuning, -0.01) == null, "negative surge grant refused")
	d.check(d.advance_surge(state, command, tuning, -1.0) == null, "large negative surge grant refused")
	d.check(d.advance_surge(state, command, tuning, NAN) == null, "NaN surge grant refused")
	d.check(d.advance_surge(state, command, tuning, INF) == null, "Inf surge grant refused")
	d.check(d.advance_surge(state, command, tuning, -INF) == null, "-Inf surge grant refused")
	d.check(d.advance_surge(state, command, tuning, 0.0) != null, "zero surge grant accepted")
	d.check(d.advance_surge(state, command, tuning, 1.0) != null, "positive surge grant accepted")

	var negative_delta = d.handling_tuning()
	negative_delta.surge_delta_m_s = -1.0
	d.check(not negative_delta.is_valid(), "negative surge delta refused by tuning validation")
	var nan_duration = d.handling_tuning()
	nan_duration.surge_duration_s = NAN
	d.check(not nan_duration.is_valid(), "NaN surge duration refused by tuning validation")
	var inf_cooldown = d.handling_tuning()
	inf_cooldown.surge_cooldown_s = INF
	d.check(not inf_cooldown.is_valid(), "Inf surge cooldown refused by tuning validation")
	var valid = d.handling_tuning()
	valid.surge_delta_m_s = 1.0
	valid.surge_duration_s = 0.5
	valid.surge_cooldown_s = 2.0
	d.check(valid.is_valid(), "finite non-negative surge tuning accepted")

	var defaults = ArcadeMotorScript.MotorTuning.make(
		d.make_curve([[0.0, 9.0], [20.0, 0.0]])
	)
	d.check(defaults.is_valid(), "default surge tuning stays valid")
	d.check(defaults.surge_delta_m_s == 0.0, "surge delta defaults to zero")
	d.check(defaults.surge_duration_s == 0.0, "surge duration defaults to zero")
	d.check(defaults.surge_cooldown_s == 0.0, "surge cooldown defaults to zero")
	measurements["surge_refusals"] = 5


func _case_surge_immutability() -> void:
	var tuning = d.handling_tuning()
	tuning.surge_delta_m_s = 1.0
	tuning.surge_duration_s = 0.5
	tuning.surge_cooldown_s = 2.0
	var tuning_snapshot := {
		"surge_delta_m_s": tuning.surge_delta_m_s,
		"surge_duration_s": tuning.surge_duration_s,
		"surge_cooldown_s": tuning.surge_cooldown_s,
	}
	var state = d.make_state(Vector2(1.5, 2.5), Vector2(3.0, 8.0), 0.3)
	var state_snapshot := {
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
		"surge_cooldown_s": state.surge_cooldown_s,
	}
	var command = DriverCommandScript.create(0.4, 0.7, 0.2, 0.1)
	var proposal = d.advance_surge(state, command, tuning, 1.5)
	d.check(proposal != null, "surge immutability proposal exists")
	if proposal != null:
		d.check(proposal.state != state, "surge proposal returns a new state object")
		d.check(state.position_m == state_snapshot["position_m"], "surge input position unchanged")
		d.check(state.velocity_m_s == state_snapshot["velocity_m_s"], "surge input velocity unchanged")
		d.check(state.heading_rad == state_snapshot["heading_rad"], "surge input heading unchanged")
		d.check(state.grounded == state_snapshot["grounded"], "surge input grounded unchanged")
		d.check(state.surge_cooldown_s == state_snapshot["surge_cooldown_s"], "surge input cooldown seam unchanged")
	d.check(tuning.surge_delta_m_s == tuning_snapshot["surge_delta_m_s"], "surge tuning delta unchanged")
	d.check(tuning.surge_duration_s == tuning_snapshot["surge_duration_s"], "surge tuning duration unchanged")
	d.check(tuning.surge_cooldown_s == tuning_snapshot["surge_cooldown_s"], "surge tuning cooldown unchanged")
	var refused = d.advance_surge(state, command, tuning, -1.0)
	d.check(refused == null, "refused surge grant returns null")
	d.check(state.position_m == state_snapshot["position_m"], "refused surge leaves position unchanged")
	d.check(state.velocity_m_s == state_snapshot["velocity_m_s"], "refused surge leaves velocity unchanged")
	d.check(tuning.surge_delta_m_s == tuning_snapshot["surge_delta_m_s"], "refused surge leaves tuning unchanged")


func _case_surge_deterministic_replay() -> void:
	var tuning = d.handling_tuning()
	var initial = d.make_state(Vector2(0.0, 0.0), Vector2(4.0, 15.0), 0.1)
	var schedule := [
		DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
		DriverCommandScript.create(0.6, 1.0, 0.0, 0.0),
		DriverCommandScript.create(-0.4, 0.0, 0.8, 0.0),
	]
	var first := _trace_surge_proposals(initial, schedule, tuning, 60, 0.5)
	var second := _trace_surge_proposals(initial, schedule, tuning, 60, 0.5)
	var third := _trace_surge_proposals(initial, schedule, tuning, 60, 0.5)
	d.check(first.size() == 180 and second.size() == 180 and third.size() == 180, "surge replay traces complete")
	var mismatches := 0
	var first_mismatch := ""
	for index in range(first.size()):
		var a = first[index]
		var b = second[index]
		var same = (
			a.displacement_m == b.displacement_m
			and a.yaw_delta_rad == b.yaw_delta_rad
			and a.state.position_m == b.state.position_m
			and a.state.velocity_m_s == b.state.velocity_m_s
			and a.state.heading_rad == b.state.heading_rad
			and a.state.reverse_engaged == b.state.reverse_engaged
			and a.state.reverse_hold_s == b.state.reverse_hold_s
		)
		if not same:
			mismatches += 1
			if first_mismatch == "":
				first_mismatch = "tick %d differs" % (index + 1)
	d.check(mismatches == 0, "surge replay is bit-identical (%s)" % first_mismatch)
	var third_matches := true
	for index in range(first.size()):
		if first[index].state.velocity_m_s != third[index].state.velocity_m_s:
			third_matches = false
			break
	d.check(third_matches, "later surge replay still matches")
	measurements["surge_replay_ticks"] = first.size()
	measurements["surge_replay_mismatches"] = mismatches
	measurements["surge_final_position_m"] = [first[-1].state.position_m.x, first[-1].state.position_m.y]


func _case_surge_default_legacy() -> void:
	var tuning = d.handling_tuning()
	var state = d.make_state(Vector2(1.0, 2.0), Vector2(3.0, 12.0), 0.2)
	var command = DriverCommandScript.create(0.3, 0.8, 0.0, 0.0)
	var legacy = ArcadeMotorScript.propose(state, command, tuning, ArcadeMotorScript.DT)
	var explicit_zero = ArcadeMotorScript.propose(
		state, command, tuning, ArcadeMotorScript.DT, 0.0, 1.0, 0.0
	)
	var defaulted = d.advance(state, command, tuning)
	d.check(legacy != null and explicit_zero != null and defaulted != null, "legacy comparison proposals exist")
	if legacy != null and explicit_zero != null and defaulted != null:
		d.check(explicit_zero.state.position_m == legacy.state.position_m, "default surge grant keeps position exact")
		d.check(explicit_zero.state.velocity_m_s == legacy.state.velocity_m_s, "default surge grant keeps velocity exact")
		d.check(explicit_zero.state.heading_rad == legacy.state.heading_rad, "default surge grant keeps heading exact")
		d.check(explicit_zero.state.reverse_engaged == legacy.state.reverse_engaged, "default surge grant keeps reverse flag exact")
		d.check(explicit_zero.state.reverse_hold_s == legacy.state.reverse_hold_s, "default surge grant keeps reverse hold exact")
		d.check(explicit_zero.displacement_m == legacy.displacement_m, "default surge grant keeps displacement exact")
		d.check(explicit_zero.yaw_delta_rad == legacy.yaw_delta_rad, "default surge grant keeps yaw delta exact")
		d.check(defaulted.state.velocity_m_s == legacy.state.velocity_m_s, "default-argument proposal matches legacy")

	# A full legacy trace and a trace with the explicit zero grant must agree
	# tick for tick, including the reverse transition.
	var brake = DriverCommandScript.create(0.0, 0.0, 1.0, 0.0)
	var start = d.make_state(Vector2.ZERO, Vector2(0.0, 12.0))
	var legacy_trace = d.trace_states(start, brake, tuning, 120)
	var surge_trace := []
	var current = start
	for _index in range(120):
		var proposal = d.advance_surge(current, brake, tuning, 0.0)
		if proposal == null:
			break
		surge_trace.append(proposal.state)
		current = proposal.state
	d.check(legacy_trace.size() == surge_trace.size(), "legacy and zero-grant traces have equal length")
	var trace_mismatches := 0
	for index in range(min(legacy_trace.size(), surge_trace.size())):
		if (
			legacy_trace[index].position_m != surge_trace[index].position_m
			or legacy_trace[index].velocity_m_s != surge_trace[index].velocity_m_s
			or legacy_trace[index].heading_rad != surge_trace[index].heading_rad
			or legacy_trace[index].reverse_engaged != surge_trace[index].reverse_engaged
			or legacy_trace[index].reverse_hold_s != surge_trace[index].reverse_hold_s
		):
			trace_mismatches += 1
	d.check(trace_mismatches == 0, "zero surge grant reproduces the legacy trace exactly")
	measurements["legacy_trace_ticks"] = legacy_trace.size()
	measurements["legacy_trace_mismatches"] = trace_mismatches


func _trace_surge_proposals(
	initial_state,
	schedule: Array,
	tuning,
	ticks_each: int,
	surge_grant_m_s: float
) -> Array:
	var proposals := []
	var current = initial_state
	for command in schedule:
		for _tick in ticks_each:
			var proposal = d.advance_surge(current, command, tuning, surge_grant_m_s)
			if proposal == null:
				return proposals
			proposals.append(proposal)
			current = proposal.state
	return proposals


# ---------------------------------------------------------------------------
# J15: J07 handling model (docs/evidence/m1-handling-model-decision-20261203.md)
# ---------------------------------------------------------------------------

## J07 provisional grip and drift lateral limits, m/s^2 (mirrors J07_FIELDS).
const J07_A_GRIP := 14.0
const J07_A_DRIFT := 12.0
const J07_SCRUB := 4.0
const J07_CEILING_DEG := 65.0
## Inert default slip ceiling (ArcadeMotor.SLIP_CEILING_MAX_DEG). A literal, so
## the file still parses against the 3e3061f motor and its cases fail one by one.
const INERT_SLIP_CEILING_DEG := 180.0
## Relative tolerance for limits measured from 32-bit Vector2 velocities.
const LIMIT_TOLERANCE := 1e-3
## J07 section 3 recorded minimum: each 0.5 steer step adds at least this
## fraction of `A_drift / v` to the drift travel-rotation rate.
const DRIFT_STEER_STEP_MIN_FRACTION := 0.15
## J07 section 3: full throttle adds at least this fraction of `A_drift / v`.
const DRIFT_THROTTLE_MIN_FRACTION := 0.05


## Bit-exact record of one proposal: every committed motor output as float64
## (Vector2 components widen exactly), so `-0.0` and `+0.0` differ.
func _proposal_bits(proposal) -> PackedByteArray:
	var state = proposal.state
	var values := PackedFloat64Array([
		state.position_m.x,
		state.position_m.y,
		state.velocity_m_s.x,
		state.velocity_m_s.y,
		state.heading_rad,
		1.0 if state.reverse_engaged else 0.0,
		state.reverse_hold_s,
		1.0 if state.grounded else 0.0,
		proposal.displacement_m.x,
		proposal.displacement_m.y,
		proposal.yaw_delta_rad,
	])
	return values.to_byte_array()


## Run the live motor and the frozen 3e3061f oracle side by side, each on its
## own chain of states, and report the first tick whose outputs differ in any
## bit. `digest` is the SHA-256 of the oracle trace (measurement only).
func _compare_with_legacy(
	initial, command, tuning, legacy_tuning, ticks: int,
	drift_blend: float, stability_factor: float, surge_grant_m_s: float
) -> Dictionary:
	var current = initial
	var legacy_current = initial
	var mismatch_tick := -1
	var completed := 0
	var hashing := HashingContext.new()
	hashing.start(HashingContext.HASH_SHA256)
	for tick in range(ticks):
		var live = d.advance_full(
			current, command, tuning, drift_blend, stability_factor, surge_grant_m_s
		)
		var legacy = d.legacy_advance_full(
			legacy_current, command, legacy_tuning, drift_blend, stability_factor, surge_grant_m_s
		)
		if live == null or legacy == null:
			break
		var legacy_bits := _proposal_bits(legacy)
		hashing.update(legacy_bits)
		if mismatch_tick < 0 and _proposal_bits(live) != legacy_bits:
			mismatch_tick = tick + 1
		current = live.state
		legacy_current = legacy.state
		completed += 1
	return {
		"completed": completed,
		"mismatch_tick": mismatch_tick,
		"final": current,
		"digest": hashing.finish().hex_encode(),
	}


## Legacy oracle tuning with the `handling_tuning()` values.
func _legacy_handling_tuning():
	return d.make_legacy_tuning(
		[[0.0, 9.0], [20.0, 6.0], [45.0, 3.0], [60.0, 0.0]],
		12.0, 0.0009, 0.25, 0.12, 1.6, 4.0, 1.0, 0.3, 4.0, 8.0
	)


## Record a failed check for every J07 tuning member the motor lacks, so an
## older motor fails these cases one by one instead of raising script errors.
## Returns true when the whole J07 tuning API is present.
func _require_j07_tuning_api(tuning) -> bool:
	var present := true
	for field_name in PureMotorDriverScript.J07_FIELDS.keys() + ["surge_speed_cap_m_s"]:
		var declared: bool = field_name in tuning
		d.check(declared, "MotorTuning declares %s" % field_name)
		present = present and declared
	for method_name in ["has_lateral_limits", "copy", "for_surface"]:
		var declared: bool = tuning.has_method(method_name)
		d.check(declared, "MotorTuning declares %s()" % method_name)
		present = present and declared
	return present


func _case_j07_tuning_validation() -> void:
	var defaults = ArcadeMotorScript.MotorTuning.make(d.make_curve([[0.0, 9.0], [20.0, 0.0]]))
	if not _require_j07_tuning_api(defaults):
		return
	d.check(defaults.is_valid(), "default tuning stays valid")
	d.check(not defaults.has_lateral_limits(), "friction model is off by default")
	d.check(is_inf(defaults.lateral_accel_grip_m_s2), "grip lateral limit defaults to INF")
	d.check(is_inf(defaults.lateral_accel_drift_m_s2), "drift lateral limit defaults to INF")
	d.check(defaults.understeer_scrub_m_s2 == 0.0, "scrub defaults to zero")
	d.check(defaults.drift_rotation_base == 1.0, "drift modulation base defaults to 1")
	d.check(defaults.drift_rotation_steer_gain == 0.0, "drift steer gain defaults to 0")
	d.check(defaults.drift_rotation_throttle_gain == 0.0, "drift throttle gain defaults to 0")
	d.check(defaults.drift_rotation_min == 1.0, "drift modulation floor defaults to 1")
	d.check(
		defaults.stability_slip_ceiling_deg == INERT_SLIP_CEILING_DEG,
		"slip ceiling defaults to the inert 180 degrees"
	)
	d.check(is_inf(defaults.surge_speed_cap_m_s), "surge cap defaults to INF")

	var active = d.j07_tuning()
	d.check(active.is_valid(), "J07 provisional tuning is valid")
	d.check(active.has_lateral_limits(), "J07 provisional tuning activates the friction model")

	var refusals := [
		["lateral_accel_grip_m_s2", 14.0, "finite grip limit with INF drift limit"],
		["lateral_accel_grip_m_s2", 0.0, "zero grip limit"],
		["lateral_accel_grip_m_s2", -1.0, "negative grip limit"],
		["lateral_accel_grip_m_s2", NAN, "NaN grip limit"],
		["lateral_accel_grip_m_s2", -INF, "-INF grip limit"],
		["lateral_accel_drift_m_s2", 12.0, "finite drift limit with INF grip limit"],
		["understeer_scrub_m_s2", -0.1, "negative scrub"],
		["understeer_scrub_m_s2", INF, "INF scrub"],
		["understeer_scrub_m_s2", NAN, "NaN scrub"],
		["drift_rotation_base", -0.1, "negative modulation base"],
		["drift_rotation_base", 1.1, "modulation base above 1"],
		["drift_rotation_base", NAN, "NaN modulation base"],
		["drift_rotation_steer_gain", -0.1, "negative steer gain"],
		["drift_rotation_steer_gain", INF, "INF steer gain"],
		["drift_rotation_throttle_gain", -0.1, "negative throttle gain"],
		["drift_rotation_min", 0.0, "zero modulation floor"],
		["drift_rotation_min", 1.1, "modulation floor above 1"],
		["stability_slip_ceiling_deg", 0.0, "zero slip ceiling"],
		["stability_slip_ceiling_deg", 180.5, "slip ceiling above 180 degrees"],
		["stability_slip_ceiling_deg", INF, "INF slip ceiling"],
		["surge_speed_cap_m_s", -1.0, "negative surge cap"],
		["surge_speed_cap_m_s", NAN, "NaN surge cap"],
		["surge_speed_cap_m_s", -INF, "-INF surge cap"],
	]
	var state = d.make_state(Vector2.ZERO, Vector2(0.0, 20.0))
	var command = DriverCommandScript.create(0.5, 0.5, 0.0, 0.0)
	for refusal in refusals:
		var tuning = ArcadeMotorScript.MotorTuning.make(d.make_curve([[0.0, 9.0], [20.0, 0.0]]))
		tuning.set(refusal[0], refusal[1])
		d.check(not tuning.is_valid(), "%s refused by validation" % refusal[2])
		d.check(d.advance(state, command, tuning) == null, "%s refused by propose" % refusal[2])
	var zero_cap = d.j07_tuning()
	zero_cap.surge_speed_cap_m_s = 0.0
	d.check(zero_cap.is_valid(), "a zero surge cap is valid (no surge ever)")

	# copy() is field-equal and independent of the original.
	var copied = active.copy()
	var fields := [
		"braking_acceleration_m_s2", "drag_aerodynamic", "drag_rolling", "yaw_gain_grip",
		"yaw_gain_drift", "max_yaw_rate_rad_s", "lateral_damping_grip_per_s",
		"lateral_damping_drift_per_s", "reverse_trigger_speed_m_s", "reverse_hold_time_s",
		"reverse_acceleration_m_s2", "reverse_top_speed_m_s", "surge_delta_m_s",
		"surge_duration_s", "surge_cooldown_s", "lateral_accel_grip_m_s2",
		"lateral_accel_drift_m_s2", "understeer_scrub_m_s2", "drift_rotation_base",
		"drift_rotation_steer_gain", "drift_rotation_throttle_gain", "drift_rotation_min",
		"stability_slip_ceiling_deg", "surge_speed_cap_m_s",
	]
	for field_name in fields:
		d.check(copied.get(field_name) == active.get(field_name), "copy keeps %s" % field_name)
	d.check(copied != active, "copy is a new object")
	d.check(copied.acceleration_curve.size() == active.acceleration_curve.size(), "copy keeps the curve length")
	copied.acceleration_curve[0].acceleration_m_s2 = 99.0
	d.check(active.acceleration_curve[0].acceleration_m_s2 == 9.0, "mutating the copied curve leaves the original")
	measurements["refusals"] = refusals.size()


func _case_zero_steer_bit_identical() -> void:
	# J07 section 7: zero steer and zero lateral velocity give exactly the
	# 3e3061f result with the friction model active at the provisional values,
	# and with the inert defaults.
	var legacy_tuning = _legacy_handling_tuning()
	var inert = d.handling_tuning()
	var active = d.j07_tuning()
	d.with_fields(active, {"surge_speed_cap_m_s": 222.0 / 3.6})
	var scenarios := [
		{
			"label": "full throttle from rest",
			"state": d.make_state(Vector2(0.0, 0.0), Vector2(0.0, 0.0), 0.0),
			"command": DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
			"ticks": 600, "blend": 0.0, "factor": 1.0, "grant": 0.0,
		},
		{
			"label": "partial throttle at a rotated heading",
			"state": d.make_state(Vector2(3.0, -2.0), Vector2(5.0 * sin(0.7), 5.0 * cos(0.7)), 0.7),
			"command": DriverCommandScript.create(0.0, 0.6, 0.0, 0.0),
			"ticks": 300, "blend": 0.0, "factor": 1.0, "grant": 0.0,
		},
		{
			"label": "coast",
			"state": d.make_state(Vector2.ZERO, Vector2(40.0 * sin(-1.2), 40.0 * cos(-1.2)), -1.2),
			"command": DriverCommandScript.create(),
			"ticks": 600, "blend": 0.0, "factor": 1.0, "grant": 0.0,
		},
		{
			"label": "brake into reverse and reverse drive",
			"state": d.make_state(Vector2.ZERO, Vector2(25.0 * sin(2.4), 25.0 * cos(2.4)), 2.4),
			"command": DriverCommandScript.create(0.0, 0.0, 1.0, 0.0),
			"ticks": 420, "blend": 0.0, "factor": 1.0, "grant": 0.0,
		},
		{
			"label": "surge grants below the cap",
			"state": d.make_state(Vector2.ZERO, Vector2(20.0 * sin(0.3), 20.0 * cos(0.3)), 0.3),
			"command": DriverCommandScript.create(0.0, 1.0, 0.0, 0.0),
			"ticks": 120, "blend": 0.0, "factor": 1.0, "grant": 0.02,
		},
		{
			"label": "drift blend 1 with stability factor 0.5",
			"state": d.make_state(Vector2.ZERO, Vector2(30.0 * sin(-0.4), 30.0 * cos(-0.4)), -0.4),
			"command": DriverCommandScript.create(0.0, 0.5, 0.0, 0.0),
			"ticks": 240, "blend": 1.0, "factor": 0.5, "grant": 0.0,
		},
		{
			"label": "partial brake at blend 0.5 and factor 0.8",
			"state": d.make_state(Vector2.ZERO, Vector2(15.0 * sin(3.0), 15.0 * cos(3.0)), 3.0),
			"command": DriverCommandScript.create(0.0, 0.0, 0.4, 0.0),
			"ticks": 240, "blend": 0.5, "factor": 0.8, "grant": 0.0,
		},
	]
	var digests := {}
	var reverse_seen := false
	for scenario in scenarios:
		var label: String = scenario["label"]
		var ticks: int = scenario["ticks"]
		for variant in [["inert", inert], ["J07 active", active]]:
			var outcome := _compare_with_legacy(
				scenario["state"], scenario["command"], variant[1], legacy_tuning, ticks,
				scenario["blend"], scenario["factor"], scenario["grant"]
			)
			d.check(
				outcome["completed"] == ticks,
				"%s (%s): trace completes %d ticks (got %d)" % [label, variant[0], ticks, outcome["completed"]]
			)
			d.check(
				outcome["mismatch_tick"] < 0,
				"%s (%s): bit-identical to the 3e3061f motor (first mismatch tick %d)" % [
					label, variant[0], outcome["mismatch_tick"]
				]
			)
			var final_state = outcome["final"]
			d.check(final_state.speed_m_s() > 0.5, "%s (%s): the trace moves" % [label, variant[0]])
			if final_state.reverse_engaged:
				reverse_seen = true
			digests[label] = outcome["digest"]
	d.check(reverse_seen, "the brake scenario reaches reverse")
	measurements["scenarios"] = scenarios.size()
	measurements["legacy_trace_sha256"] = digests


func _case_grip_limit_full_lock_60() -> void:
	# J07 G1: grip at 60 m/s and full lock is friction limited (path radius at
	# least v^2 / A_grip) and the excess steer scrubs speed.
	var tuning = d.j07_tuning()
	var start = d.make_state(Vector2.ZERO, Vector2(0.0, 60.0))
	var turn = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var straight = DriverCommandScript.create()
	var current = start
	var control = start
	var max_lateral := 0.0
	var min_radius_ratio := INF
	var max_abs_slip := 0.0
	var previous_speed: float = start.speed_m_s()
	var speed_monotone := true
	var ticks := 120
	for tick in range(ticks):
		var proposal = d.advance(current, turn, tuning)
		var control_proposal = d.advance(control, straight, tuning)
		if proposal == null or control_proposal == null:
			d.check(false, "full-lock trace produced null at tick %d" % (tick + 1))
			return
		var next = proposal.state
		var omega := absf(d.wrapped_delta(d.travel_angle(current), d.travel_angle(next))) / ArcadeMotorScript.DT
		var speed: float = next.speed_m_s()
		var lateral := speed * omega
		max_lateral = maxf(max_lateral, lateral)
		if omega > 0.0:
			min_radius_ratio = minf(min_radius_ratio, (speed / omega) / (speed * speed / J07_A_GRIP))
		max_abs_slip = maxf(max_abs_slip, absf(next.slip_deg()))
		if speed >= previous_speed:
			speed_monotone = false
		previous_speed = speed
		current = next
		control = control_proposal.state
	d.check(
		max_lateral <= J07_A_GRIP * (1.0 + LIMIT_TOLERANCE),
		"full-lock lateral acceleration stays within A_grip (max %.4f)" % max_lateral
	)
	d.check(
		max_lateral >= J07_A_GRIP * 0.95,
		"full lock actually reaches the grip limit (max %.4f)" % max_lateral
	)
	d.check(
		min_radius_ratio >= 1.0 - LIMIT_TOLERANCE,
		"path radius is at least v^2 / A_grip every tick (min ratio %.6f)" % min_radius_ratio
	)
	d.check(max_abs_slip < 0.5, "grip turning keeps the velocity on the nose (max slip %.4f deg)" % max_abs_slip)
	d.check(speed_monotone, "speed falls on every full-lock tick")
	var scrub_loss: float = control.speed_m_s() - current.speed_m_s()
	var required_loss := 0.75 * J07_SCRUB * float(ticks) * ArcadeMotorScript.DT
	d.check(
		scrub_loss >= required_loss,
		"full lock scrubs at least %.2f m/s more than zero steer (got %.4f)" % [required_loss, scrub_loss]
	)
	# The 3e3061f motor turns this input at its 1.6 rad/s yaw cap.
	var legacy = d.legacy_advance_full(start, turn, _legacy_handling_tuning(), 0.0, 1.0, 0.0)
	if legacy != null:
		var legacy_omega := absf(d.wrapped_delta(d.travel_angle(start), d.travel_angle(legacy.state))) / ArcadeMotorScript.DT
		measurements["legacy_first_tick_radius_m"] = legacy.state.speed_m_s() / legacy_omega if legacy_omega > 0.0 else null
	measurements["max_lateral_accel_m_s2"] = max_lateral
	measurements["min_radius_ratio"] = min_radius_ratio
	measurements["final_speed_m_s"] = current.speed_m_s()
	measurements["control_final_speed_m_s"] = control.speed_m_s()
	measurements["scrub_loss_m_s"] = scrub_loss
	measurements["heading_change_rad"] = current.heading_rad - start.heading_rad


## Drive one steady command from `start` and return path statistics. The path
## radius is the arc length over the travel-direction change.
func _arc_run(start, command, tuning, ticks: int, stop_after_turn_rad: float = INF) -> Dictionary:
	var current = start
	var arc_m := 0.0
	var turned_rad := 0.0
	var max_lateral := 0.0
	var completed := 0
	for _tick in range(ticks):
		var proposal = d.advance(current, command, tuning)
		if proposal == null:
			break
		var next = proposal.state
		var delta := d.wrapped_delta(d.travel_angle(current), d.travel_angle(next))
		var speed: float = next.speed_m_s()
		max_lateral = maxf(max_lateral, speed * absf(delta) / ArcadeMotorScript.DT)
		arc_m += proposal.displacement_m.length()
		turned_rad += delta
		current = next
		completed += 1
		if absf(turned_rad) >= stop_after_turn_rad:
			break
	return {
		"final": current,
		"arc_m": arc_m,
		"turned_rad": turned_rad,
		"radius_m": arc_m / absf(turned_rad) if turned_rad != 0.0 else INF,
		"max_lateral_m_s2": max_lateral,
		"ticks": completed,
	}


func _case_grip_corner_30m_at_18() -> void:
	# J07 G2: a 30 m corner is feasible in grip at 18 m/s (10.8 m/s^2 < A_grip).
	# yaw_gain is curvature per unit steer (rad/m), so steer 1 / (R * yaw_gain)
	# asks for radius R.
	var tuning = d.j07_force_free_tuning()
	var steer: float = 1.0 / (30.0 * tuning.yaw_gain_grip)
	var command = DriverCommandScript.create(steer, 0.0, 0.0, 0.0)
	var start = d.make_state(Vector2.ZERO, Vector2(0.0, 18.0))
	var run := _arc_run(start, command, tuning, 900, PI)
	var final_state = run["final"]
	d.check(absf(run["turned_rad"]) >= PI, "the 18 m/s run turns 180 degrees (%.4f rad)" % run["turned_rad"])
	d.check(run["radius_m"] <= 30.0 * 1.01, "mean path radius is within 30.3 m (%.4f)" % run["radius_m"])
	d.check(run["radius_m"] >= 30.0 * 0.99, "the requested 30 m radius is honored (%.4f)" % run["radius_m"])
	d.check(final_state.speed_m_s() >= 18.0 - 1e-3, "no scrub below the limit (%.6f m/s)" % final_state.speed_m_s())
	d.check(
		run["max_lateral_m_s2"] <= J07_A_GRIP * (1.0 + LIMIT_TOLERANCE),
		"lateral acceleration stays within A_grip (%.4f)" % run["max_lateral_m_s2"]
	)
	# Sub-limit grip turning is unchanged from the 3e3061f motor.
	var legacy_tuning = d.make_legacy_tuning(
		[[0.0, 0.0], [60.0, 0.0]], 0.0, 0.0, 0.0, 0.12, 2.8, 6.0, 1.0, 0.3, 0.0, 0.0, 0.12, 3.0
	)
	var outcome := _compare_with_legacy(start, command, tuning, legacy_tuning, int(run["ticks"]), 0.0, 1.0, 0.0)
	d.check(
		outcome["mismatch_tick"] < 0,
		"sub-limit grip turning is bit-identical to the 3e3061f motor (first mismatch tick %d)" % outcome["mismatch_tick"]
	)
	# Control: the same steer at 24 m/s demands 19.2 m/s^2 and must run wide
	# and scrub.
	var fast_start = d.make_state(Vector2.ZERO, Vector2(0.0, 24.0))
	var fast := _arc_run(fast_start, command, tuning, 30)
	d.check(fast["radius_m"] >= 30.0 * 1.2, "24 m/s cannot hold the 30 m radius (%.4f m)" % fast["radius_m"])
	d.check(fast["final"].speed_m_s() < 24.0 - 0.25, "24 m/s over-demand scrubs speed (%.4f)" % fast["final"].speed_m_s())
	d.check(
		fast["max_lateral_m_s2"] <= J07_A_GRIP * (1.0 + LIMIT_TOLERANCE),
		"over-demand lateral acceleration stays within A_grip (%.4f)" % fast["max_lateral_m_s2"]
	)
	measurements["steer"] = steer
	measurements["radius_m"] = run["radius_m"]
	measurements["ticks"] = run["ticks"]
	measurements["final_speed_m_s"] = final_state.speed_m_s()
	measurements["max_lateral_m_s2"] = run["max_lateral_m_s2"]
	measurements["fast_radius_m"] = fast["radius_m"]
	measurements["fast_final_speed_m_s"] = fast["final"].speed_m_s()


func _case_drift_rotation_steer_monotonic() -> void:
	# J07 D1: in a drift the travel-rotation rate rises with steer into the turn
	# by at least the recorded minimum, rises with throttle, and stays within
	# the drift lateral limit. The force-free tuning makes every velocity
	# rotation the tires'.
	var tuning = d.j07_force_free_tuning()
	var speed := 20.0
	var slip_rad := deg_to_rad(-20.0)
	# Slip -20 degrees: the velocity is left of the nose, so the tires turn it
	# right (positive heading direction).
	var start = d.make_state(Vector2.ZERO, Vector2(speed * sin(slip_rad), speed * cos(slip_rad)), 0.0)
	var limit_rate := J07_A_DRIFT / speed
	var steers := [-1.0, -0.5, 0.0, 0.5, 1.0]
	var throttles := [0.0, 0.5, 1.0]
	var rates := {}
	var max_lateral := 0.0
	for throttle in throttles:
		var row := []
		for steer in steers:
			var proposal = d.advance_drift(start, DriverCommandScript.create(steer, throttle, 0.0, 0.0), tuning, 1.0)
			if proposal == null:
				d.check(false, "drift proposal at steer %s throttle %s is null" % [steer, throttle])
				row.append(NAN)
				continue
			var rate := d.wrapped_delta(d.travel_angle(start), d.travel_angle(proposal.state)) / ArcadeMotorScript.DT
			row.append(rate)
			var lateral: float = proposal.state.speed_m_s() * absf(rate)
			max_lateral = maxf(max_lateral, lateral)
			d.check(rate > 0.0, "the drift turns toward the nose at steer %s throttle %s" % [steer, throttle])
			d.check(
				lateral <= J07_A_DRIFT * (1.0 + LIMIT_TOLERANCE),
				"drift lateral acceleration within A_drift at steer %s throttle %s (%.4f)" % [steer, throttle, lateral]
			)
		for index in range(1, row.size()):
			var step: float = row[index] - row[index - 1]
			d.check(
				step >= DRIFT_STEER_STEP_MIN_FRACTION * limit_rate,
				"steer %s to %s at throttle %s adds at least %.4f rad/s (got %.6f)" % [
					steers[index - 1], steers[index], throttle,
					DRIFT_STEER_STEP_MIN_FRACTION * limit_rate, step
				]
			)
		rates[str(throttle)] = row
	for index in range(steers.size()):
		var gain: float = rates["1.0"][index] - rates["0.0"][index]
		d.check(
			gain >= DRIFT_THROTTLE_MIN_FRACTION * limit_rate,
			"full throttle tightens the drift at steer %s (gain %.6f rad/s)" % [steers[index], gain]
		)
	var full_rate: float = rates["1.0"][steers.size() - 1]
	d.check(
		speed * full_rate >= J07_A_DRIFT * 0.99,
		"full steer-in and full throttle reach the drift lateral limit (%.4f)" % (speed * full_rate)
	)
	# Holding steer for half a second: steering in tightens the drift path
	# relative to countersteer.
	var held_in := _arc_run_drift(start, DriverCommandScript.create(0.5, 0.5, 0.0, 0.0), tuning, 30)
	var held_out := _arc_run_drift(start, DriverCommandScript.create(-0.5, 0.5, 0.0, 0.0), tuning, 30)
	d.check(held_in > held_out, "held steer-in turns the travel direction more than countersteer (%.4f vs %.4f rad)" % [held_in, held_out])
	measurements["rates_rad_s_by_throttle"] = rates
	measurements["limit_rate_rad_s"] = limit_rate
	measurements["max_lateral_m_s2"] = max_lateral
	measurements["held_steer_in_turn_rad"] = held_in
	measurements["held_countersteer_turn_rad"] = held_out


## Travel-direction change over `ticks` of one command at full drift blend.
func _arc_run_drift(start, command, tuning, ticks: int) -> float:
	var current = start
	var turned := 0.0
	for _tick in range(ticks):
		var proposal = d.advance_drift(current, command, tuning, 1.0)
		if proposal == null:
			return NAN
		turned += d.wrapped_delta(d.travel_angle(current), d.travel_angle(proposal.state))
		current = proposal.state
	return turned


## Drive the real DriftPhaseModel and motor together: a handbrake tap with full
## lock at `speed`, then full lock and full throttle. Returns slip and phase
## statistics over `sustained_ticks` of SUSTAINED.
func _stability_run(
	tuning, assist_mode: DriftPhaseModelScript.AssistMode, speed: float, sustained_ticks: int
) -> Dictionary:
	var drift_tuning := DriftPhaseModelScript.Tuning.new()
	drift_tuning.assist_mode = assist_mode
	var drift_state := DriftPhaseModelScript.State.new()
	var car = d.make_state(Vector2.ZERO, Vector2(0.0, speed))
	var tap = DriverCommandScript.create(1.0, 1.0, 0.0, 1.0)
	var hold = DriverCommandScript.create(1.0, 1.0, 0.0, 0.0)
	var max_abs_slip := 0.0
	var min_factor := 1.0
	var sustained := 0
	var left_sustained := false
	var airborne := false
	var refused := false
	var ticks := 0
	while sustained < sustained_ticks and ticks < sustained_ticks + 120:
		var command = tap if ticks == 0 else hold
		var phase_proposal = DriftPhaseModelScript.propose(car, command, drift_state, drift_tuning)
		if phase_proposal == null:
			refused = true
			break
		var proposal = d.advance_drift(
			car, command, tuning, phase_proposal.drift_blend, phase_proposal.stability_factor
		)
		if proposal == null:
			refused = true
			break
		min_factor = minf(min_factor, phase_proposal.stability_factor)
		car = proposal.state
		drift_state = phase_proposal.state
		ticks += 1
		if not car.grounded:
			airborne = true
		max_abs_slip = maxf(max_abs_slip, absf(car.slip_deg()))
		if phase_proposal.phase == DriftPhaseModelScript.Phase.SUSTAINED:
			sustained += 1
		elif sustained > 0:
			left_sustained = true
	return {
		"max_abs_slip_deg": max_abs_slip,
		"min_factor": min_factor,
		"sustained_ticks": sustained,
		"left_sustained": left_sustained,
		"airborne": airborne,
		"refused": refused,
		"ticks": ticks,
		"final_speed_m_s": car.speed_m_s(),
	}


func _case_stability_full_lock_ceiling() -> void:
	# J07 S: with Standard assist the applied stability factor and slip ceiling
	# keep a sustained full-lock, full-throttle drift under the ceiling for 5 s.
	var tuning = d.j07_tuning()
	var ticks := 300
	var assisted := _stability_run(tuning, DriftPhaseModelScript.AssistMode.STANDARD, 25.0, ticks)
	d.check(not assisted["refused"], "assisted run is never refused")
	d.check(assisted["sustained_ticks"] >= ticks, "assisted run sustains for 5 s (%d ticks)" % assisted["sustained_ticks"])
	d.check(not assisted["left_sustained"], "assisted run never leaves SUSTAINED")
	d.check(not assisted["airborne"], "assisted run stays grounded")
	d.check(assisted["min_factor"] < 1.0, "the stability factor engages (min %.4f)" % assisted["min_factor"])
	d.check(
		assisted["max_abs_slip_deg"] <= J07_CEILING_DEG + 1e-3,
		"slip stays under the %.0f degree ceiling (max %.6f)" % [J07_CEILING_DEG, assisted["max_abs_slip_deg"]]
	)
	d.check(
		assisted["max_abs_slip_deg"] >= 50.0,
		"the run is a real stability test: slip passes the 50 degree onset (max %.4f)" % assisted["max_abs_slip_deg"]
	)
	# Negative control: assist off leaves the factor at 1 and the slip grows
	# past the ceiling.
	var unassisted := _stability_run(tuning, DriftPhaseModelScript.AssistMode.OFF, 25.0, ticks)
	d.check(not unassisted["refused"], "unassisted control is never refused")
	d.check(unassisted["min_factor"] == 1.0, "assist off never reduces rotation")
	d.check(
		unassisted["max_abs_slip_deg"] > J07_CEILING_DEG + 5.0,
		"assist off exceeds the ceiling by more than 5 degrees (max %.4f)" % unassisted["max_abs_slip_deg"]
	)
	# Reverse steering is not a slide. DriftPhaseModel reports its floor factor
	# (0.2) for a reversing car's ~180 degree slip, so the motor must ignore
	# the factor there: steered reverse with factor 0.2 is bit-identical to the
	# 3e3061f motor.
	var reversing = d.make_state(Vector2(1.0, -3.0), Vector2(5.0 * -sin(0.4), 5.0 * -cos(0.4)), 0.4)
	reversing.reverse_engaged = true
	var reverse_steer = DriverCommandScript.create(0.7, 0.0, 1.0, 0.0)
	var reverse_outcome := _compare_with_legacy(
		reversing, reverse_steer, tuning, _legacy_handling_tuning(), 90, 0.0, 0.2, 0.0
	)
	d.check(reverse_outcome["completed"] == 90, "steered reverse trace completes")
	d.check(
		reverse_outcome["mismatch_tick"] < 0,
		"steered reverse with factor 0.2 is unaffected by the assist (first mismatch tick %d)" % reverse_outcome["mismatch_tick"]
	)
	d.check(
		absf(reverse_outcome["final"].heading_rad - reversing.heading_rad) > 0.1,
		"the steered reverse control actually turns"
	)
	measurements["reverse_heading_change_rad"] = reverse_outcome["final"].heading_rad - reversing.heading_rad
	measurements["assisted"] = assisted
	measurements["unassisted"] = unassisted


func _case_surge_speed_cap() -> void:
	# J07 U: the surge grant never lifts forward speed above the cap and never
	# reduces a speed already above it.
	var cap := 30.0
	var capped = d.j07_force_free_tuning()
	d.with_fields(capped, {"surge_speed_cap_m_s": cap})
	var uncapped = d.j07_force_free_tuning()
	var idle = DriverCommandScript.create()
	var grant := 0.5

	var below = d.make_state(Vector2.ZERO, Vector2(0.0, 20.0))
	var below_capped = d.advance_surge(below, idle, capped, grant)
	var below_uncapped = d.advance_surge(below, idle, uncapped, grant)
	d.check(below_capped != null and below_uncapped != null, "below-cap proposals exist")
	if below_capped != null and below_uncapped != null:
		d.check(
			_proposal_bits(below_capped) == _proposal_bits(below_uncapped),
			"below the cap the full grant applies, bit-identical to an INF cap"
		)
		d.check_close(below_capped.state.forward_speed_m_s(), 20.5, 1e-5, "below the cap the grant is added")

	var near = d.make_state(Vector2.ZERO, Vector2(0.0, cap - 0.3))
	var near_proposal = d.advance_surge(near, idle, capped, grant)
	d.check(near_proposal != null, "near-cap proposal exists")
	if near_proposal != null:
		d.check_close(near_proposal.state.forward_speed_m_s(), cap, 1e-5, "a grant that would cross the cap lands on it")

	var above = d.make_state(Vector2.ZERO, Vector2(0.0, cap + 1.0))
	var above_proposal = d.advance_surge(above, idle, capped, grant)
	var above_none = d.advance(above, idle, capped)
	d.check(above_proposal != null and above_none != null, "above-cap proposals exist")
	if above_proposal != null and above_none != null:
		d.check(
			_proposal_bits(above_proposal) == _proposal_bits(above_none),
			"above the cap the grant is zero and speed is not reduced"
		)
		d.check_close(above_proposal.state.forward_speed_m_s(), cap + 1.0, 1e-5, "a faster car keeps its speed")

	var at_cap = d.make_state(Vector2.ZERO, Vector2(0.0, cap))
	var at_proposal = d.advance_surge(at_cap, idle, capped, grant)
	if at_proposal != null:
		d.check_close(at_proposal.state.forward_speed_m_s(), cap, 1e-5, "at the cap the grant is zero")
	measurements["near_cap_speed_m_s"] = near_proposal.state.forward_speed_m_s() if near_proposal != null else null
	measurements["above_cap_speed_m_s"] = above_proposal.state.forward_speed_m_s() if above_proposal != null else null


func _case_surface_tuning_transform() -> void:
	# J07 F: the surface transform scales both lateral limits and adds rolling
	# drag; the identity transform is a field-equal copy.
	var base = d.j07_tuning()
	if not _require_j07_tuning_api(base):
		return
	var base_grip: float = base.lateral_accel_grip_m_s2
	var base_drift: float = base.lateral_accel_drift_m_s2
	var base_rolling: float = base.drag_rolling
	var identity = base.for_surface(1.0, 0.0)
	d.check(identity != null and identity != base, "identity surface returns a new tuning")
	if identity == null:
		return
	d.check(identity.is_valid(), "identity surface tuning is valid")
	var start = d.make_state(Vector2.ZERO, Vector2(2.0, 25.0), 0.2)
	var schedule := [
		DriverCommandScript.create(0.8, 1.0, 0.0, 0.0),
		DriverCommandScript.create(-0.6, 0.3, 0.0, 0.0),
		DriverCommandScript.create(0.0, 0.0, 0.7, 0.0),
	]
	var base_trace = d.trace_schedule_proposals(start, schedule, base, 40, 0.5, 0.9)
	var identity_trace = d.trace_schedule_proposals(start, schedule, identity, 40, 0.5, 0.9)
	var identical: bool = base_trace.size() == 120 and identity_trace.size() == 120
	for index in range(mini(base_trace.size(), identity_trace.size())):
		if _proposal_bits(base_trace[index]) != _proposal_bits(identity_trace[index]):
			identical = false
			break
	d.check(identical, "identity surface traces are bit-identical to the base tuning")

	var gravel = base.for_surface(0.85, 0.4)
	d.check(gravel != null and gravel.is_valid(), "gravel tuning is valid")
	if gravel == null:
		return
	d.check_close(gravel.lateral_accel_grip_m_s2, 0.85 * base_grip, 1e-12, "gravel scales the grip limit")
	d.check_close(gravel.lateral_accel_drift_m_s2, 0.85 * base_drift, 1e-12, "gravel scales the drift limit")
	d.check_close(
		gravel.lateral_accel_drift_m_s2 / gravel.lateral_accel_grip_m_s2,
		base_drift / base_grip,
		1e-12,
		"gravel keeps the drift/grip limit ratio"
	)
	d.check_close(gravel.drag_rolling, base_rolling + 0.4, 1e-12, "gravel adds rolling drag")
	d.check(gravel.yaw_gain_grip == base.yaw_gain_grip, "gravel leaves the yaw gain")
	d.check(gravel.lateral_damping_drift_per_s == base.lateral_damping_drift_per_s, "gravel leaves the alignment rate")
	d.check(base.lateral_accel_grip_m_s2 == base_grip and base.drag_rolling == base_rolling, "the transform leaves its input unchanged")

	var lock = DriverCommandScript.create(1.0, 0.0, 0.0, 0.0)
	var lock_start = d.make_state(Vector2.ZERO, Vector2(0.0, 40.0))
	var gravel_run := _arc_run(lock_start, lock, gravel, 30)
	var asphalt_run := _arc_run(lock_start, lock, base, 30)
	var gravel_limit := 0.85 * base_grip
	d.check(
		gravel_run["max_lateral_m_s2"] <= gravel_limit * (1.0 + LIMIT_TOLERANCE),
		"gravel full lock stays within 0.85 A_grip (%.4f)" % gravel_run["max_lateral_m_s2"]
	)
	d.check(
		gravel_run["max_lateral_m_s2"] >= gravel_limit * 0.98,
		"gravel full lock reaches its reduced limit (%.4f)" % gravel_run["max_lateral_m_s2"]
	)
	d.check(gravel_run["radius_m"] > asphalt_run["radius_m"], "gravel broadens the full-lock radius")

	var coast = DriverCommandScript.create()
	var straight_start = d.make_state(Vector2.ZERO, Vector2(0.0, 25.0))
	var gravel_coast = d.trace_states(straight_start, coast, gravel, 60)
	var asphalt_coast = d.trace_states(straight_start, coast, base, 60)
	d.check(
		gravel_coast[-1].speed_m_s() < asphalt_coast[-1].speed_m_s(),
		"gravel rolling drag slows a coasting car"
	)

	var legacy_inert = d.handling_tuning().for_surface(0.85, 0.0)
	d.check(
		legacy_inert != null and legacy_inert.is_valid() and not legacy_inert.has_lateral_limits(),
		"an inert tuning stays inert on a surface"
	)
	var invalid := [
		[0.0, 0.0], [-0.5, 0.0], [2.5, 0.0], [NAN, 0.0], [INF, 0.0],
		[1.0, -0.1], [1.0, NAN], [1.0, INF],
	]
	for pair in invalid:
		d.check(base.for_surface(pair[0], pair[1]) == null, "surface (%s, %s) refused" % [pair[0], pair[1]])
	measurements["gravel_max_lateral_m_s2"] = gravel_run["max_lateral_m_s2"]
	measurements["gravel_radius_m"] = gravel_run["radius_m"]
	measurements["asphalt_radius_m"] = asphalt_run["radius_m"]
