class_name DraftingMeasurement
extends RefCounted
## Two-car drafting measurement on the authored 500 m straight.
##
## Each run instantiates two real `scenes/laboratory/drive_lab.tscn` cars,
## configures both with the same stock motor tuning and adapter config, and
## places the leader `gap_m` ahead of the follower with an optional lateral
## offset. Every 60 Hz tick it evaluates the pure `DraftingModel` from the
## committed follower/leader `CarState` pair, applies the returned drag scale
## to a copy of the follower's motor tuning, and calls each laboratory's real
## `step_once()` exactly once. The drag reduction therefore passes through the
## real `ArcadeMotor.propose()` drag computation, not a model-only assertion.
##
## The two cars are put on a separate collision layer from the static world so
## they cannot contact each other; this fixture measures the slipstream, not
## car-car contact, which is out of scope. Both cars keep the identical base
## tuning, so a drafting-off run is an exact no-advantage control.
##
## This is a measurement, not an M1.3/M1.7 acceptance claim. The laboratory
## reports closing distance, closing rate, overtake occurrence and the
## projected catch point; it does not decide the final game tuning.

const DriveLabScene := preload("res://scenes/laboratory/drive_lab.tscn")
const DraftingModel = preload("res://src/simulation/drafting_model.gd")
const CarStateScript = preload("res://src/simulation/car_state.gd")
const DriverCommandScript = preload("res://src/simulation/driver_command.gd")
const ArcadeMotorScript = preload("res://src/simulation/arcade_motor.gd")
const MotorBodyAdapterScript = preload("res://src/simulation/motor_body_adapter.gd")

const DT := 1.0 / 60.0
## Hard cap on one two-car run, 30 s at 60 Hz. The authored straight ends
## well before this.
const MAX_TICKS := 1800
## Collision layer for the two laboratory cars. The static handling-lab world
## stays on layer 1 and both cars keep mask 1, so the cars see the world but
## not each other.
const CAR_COLLISION_LAYER := 2
## Ticks used for the end-of-run closing-rate window.
const RATE_WINDOW_TICKS := 30


## Run one paired two-car case and return a measurement dictionary. `p_case`
## collects construction/liveness failures; the measurement itself is always
## returned so the validator can report the numbers even when a check fails.
func run(
	p_case: DraftingLabDriver.Case,
	p_holder: Node,
	p_name: String,
	p_gap_m: float,
	p_lateral_m: float,
	p_drafting_on: bool,
	p_base_tuning: ArcadeMotorScript.MotorTuning,
	p_draft_tuning: DraftingModel.Tuning
) -> Dictionary:
	var result := {
		"name": p_name,
		"gap_m": p_gap_m,
		"lateral_m": p_lateral_m,
		"drafting_on": p_drafting_on,
		"ticks": 0,
		"elapsed_s": 0.0,
		"initial_gap_m": 0.0,
		"final_gap_m": 0.0,
		"closing_distance_m": 0.0,
		"closing_rate_m_s": 0.0,
		"max_closing_rate_m_s": 0.0,
		"leader_station_m": 0.0,
		"follower_station_m": 0.0,
		"overtake": false,
		"overtake_station_m": 0.0,
		"overtake_time_s": 0.0,
		"projected_catch_time_s": 0.0,
		"projected_catch_leader_station_m": 0.0,
		"drafting_active_ticks": 0,
		"drafting_active_fraction": 0.0,
		"max_drag_reduction": 0.0,
		"completed": false,
		"failure_reason": "",
	}

	var follower := _instantiate_lab(p_case, p_name + "_follower")
	if follower == null:
		result["failure_reason"] = "follower construction failed"
		return result
	var config := follower.make_laboratory_config()
	if not follower.configure(p_base_tuning, config, []):
		result["failure_reason"] = "follower configuration refused"
		_free_lab(follower)
		return result
	p_holder.add_child(follower)
	await _await_ready(p_case, follower, p_name + "_follower")
	var leader := _instantiate_lab(p_case, p_name + "_leader")
	if leader == null:
		result["failure_reason"] = "leader construction failed"
		_free_lab(follower)
		return result
	if not leader.configure(p_base_tuning, config, []):
		result["failure_reason"] = "leader configuration refused"
		_free_lab(follower)
		_free_lab(leader)
		return result
	p_holder.add_child(leader)
	await _await_ready(p_case, leader, p_name + "_leader")

	_place_cars(follower, leader, p_gap_m, p_lateral_m)
	result["initial_gap_m"] = _longitudinal_gap(follower.state, leader.state)

	var draft_state := DraftingModel.State.new()
	var command := DriverCommandScript.create(0.0, 1.0, 0.0, 0.0)
	var gaps: Array[float] = []
	var active_ticks := 0
	var max_reduction := 0.0
	var overtake := false
	var overtake_station := 0.0
	var overtake_time := 0.0
	var ticks := 0
	var failure := ""
	var max_closing_rate := 0.0
	var previous_gap := float(result["initial_gap_m"])

	for tick in range(MAX_TICKS):
		if follower.is_course_limit_reached() or leader.is_course_limit_reached():
			break
		var proposal := DraftingModel.propose(
			follower.state, leader.state, draft_state, p_draft_tuning
		)
		if proposal == null:
			failure = "drafting proposal refused at tick %d" % tick
			break
		var scale := 1.0
		if p_drafting_on:
			scale = proposal.drag_scale
			if proposal.active:
				active_ticks += 1
			max_reduction = maxf(max_reduction, proposal.drag_reduction)
		if scale < 1.0:
			follower.tuning = _scaled_tuning(p_base_tuning, scale)
		else:
			follower.tuning = p_base_tuning

		var leader_result = leader.step_once(command)
		var follower_result = follower.step_once(command)
		if leader_result == null or follower_result == null:
			failure = "a laboratory halted at tick %d" % tick
			break
		if (
			leader_result.status != MotorBodyAdapterScript.Status.COMMITTED
			or follower_result.status != MotorBodyAdapterScript.Status.COMMITTED
		):
			failure = "adapter refused at tick %d: leader=%s follower=%s" % [
				tick,
				leader_result.rejection_reason,
				follower_result.rejection_reason,
			]
			break
		draft_state = proposal.state
		ticks = tick + 1
		var gap := _longitudinal_gap(follower.state, leader.state)
		gaps.append(gap)
		var instant_rate := (previous_gap - gap) / DT
		max_closing_rate = maxf(max_closing_rate, instant_rate)
		previous_gap = gap
		if gap <= 0.0:
			overtake = true
			overtake_station = follower.get_road_station_m()
			overtake_time = ticks * DT
			break

	result["ticks"] = ticks
	result["elapsed_s"] = float(ticks) * DT
	result["failure_reason"] = failure
	result["completed"] = failure.is_empty()
	result["drafting_active_ticks"] = active_ticks
	result["drafting_active_fraction"] = float(active_ticks) / float(maxi(ticks, 1))
	result["max_drag_reduction"] = max_reduction
	result["overtake"] = overtake
	result["overtake_station_m"] = overtake_station
	result["overtake_time_s"] = overtake_time
	result["closing_rate_m_s"] = 0.0
	result["max_closing_rate_m_s"] = max_closing_rate
	result["leader_station_m"] = leader.get_road_station_m()
	result["follower_station_m"] = follower.get_road_station_m()

	if not gaps.is_empty():
		result["final_gap_m"] = gaps[gaps.size() - 1]
		result["closing_distance_m"] = float(result["initial_gap_m"]) - float(result["final_gap_m"])
		var window := mini(RATE_WINDOW_TICKS, gaps.size() - 1)
		if window > 0:
			result["closing_rate_m_s"] = (
				gaps[gaps.size() - 1 - window] - gaps[gaps.size() - 1]
			) / (float(window) * DT)
		if not overtake and float(result["closing_rate_m_s"]) > 0.0 and float(result["final_gap_m"]) > 0.0:
			var catch_time: float = float(result["final_gap_m"]) / float(result["closing_rate_m_s"])
			result["projected_catch_time_s"] = catch_time
			result["projected_catch_leader_station_m"] = (
				float(result["leader_station_m"])
				+ leader.state.forward_speed_m_s() * catch_time
			)

	_free_lab(follower)
	_free_lab(leader)
	return result


static func _instantiate_lab(p_case: DraftingLabDriver.Case, p_label: String) -> DriveLab:
	var packed: PackedScene = DriveLabScene
	var lab: DriveLab = packed.instantiate()
	if lab == null:
		p_case.check(false, p_label + ".instantiate")
		return null
	return lab


## Wait for the laboratory's `_ready` to build its car, camera, HUD and audio
## nodes. A `SceneTree` script adds children before the first frame, so
## `_ready` is deferred; the measurement must not read `body` before it exists.
func _await_ready(p_case: DraftingLabDriver.Case, p_lab: DriveLab, p_label: String) -> void:
	var tries := 0
	while not p_lab.is_node_ready() and tries < 300:
		await p_lab.get_tree().process_frame
		tries += 1
	p_case.check(p_lab.is_node_ready(), p_label + ".ready")
	p_case.check(p_lab.body != null, p_label + ".body_built")


## Place the follower at the authored spawn and the leader `gap_m` ahead plus
## `lateral_m` to its right, in the road plane shared by both laboratories.
## Both start_position values are reset to the follower origin so each
## laboratory's station measurement is directly comparable.
static func _place_cars(
	p_follower: DriveLab,
	p_leader: DriveLab,
	p_gap_m: float,
	p_lateral_m: float
) -> void:
	var origin: Vector2 = p_follower.start_position_m
	var heading := p_follower.state.heading_rad
	var axis := Vector2(sin(heading), cos(heading))
	var right := Vector2(cos(heading), -sin(heading))
	p_follower.start_position_m = origin
	p_leader.start_position_m = origin
	p_follower.state.position_m = origin
	p_leader.state.position_m = origin + axis * p_gap_m + right * p_lateral_m
	var body_y := p_follower.body.global_transform.origin.y
	var basis := p_follower.body.global_transform.basis
	p_follower.body.global_transform = Transform3D(
		basis, Vector3(origin.x, body_y, -origin.y)
	)
	p_leader.body.global_transform = Transform3D(
		basis,
		Vector3(p_leader.state.position_m.x, body_y, -p_leader.state.position_m.y)
	)
	p_follower.body.collision_layer = CAR_COLLISION_LAYER
	p_leader.body.collision_layer = CAR_COLLISION_LAYER


static func _longitudinal_gap(p_follower: CarState, p_leader: CarState) -> float:
	var relative := p_follower.position_m - p_leader.position_m
	return relative.dot(-p_leader.forward_vector())


## Copy the base motor tuning and scale both drag coefficients by `p_scale`.
## Every other field is copied verbatim, so the only physical difference the
## real motor sees is the reduced drag. This is the equivalent committed seam:
## `ArcadeMotor.propose()` computes drag purely from the caller-supplied
## tuning, and the laboratory supplies a reduced-drag tuning copy.
static func _scaled_tuning(
	p_base: ArcadeMotorScript.MotorTuning,
	p_scale: float
) -> ArcadeMotorScript.MotorTuning:
	var tuning := ArcadeMotorScript.MotorTuning.new()
	tuning.acceleration_curve = p_base.acceleration_curve.duplicate()
	tuning.braking_acceleration_m_s2 = p_base.braking_acceleration_m_s2
	tuning.drag_aerodynamic = p_base.drag_aerodynamic * p_scale
	tuning.drag_rolling = p_base.drag_rolling * p_scale
	tuning.yaw_gain_grip = p_base.yaw_gain_grip
	tuning.yaw_gain_drift = p_base.yaw_gain_drift
	tuning.max_yaw_rate_rad_s = p_base.max_yaw_rate_rad_s
	tuning.lateral_damping_grip_per_s = p_base.lateral_damping_grip_per_s
	tuning.lateral_damping_drift_per_s = p_base.lateral_damping_drift_per_s
	tuning.reverse_trigger_speed_m_s = p_base.reverse_trigger_speed_m_s
	tuning.reverse_hold_time_s = p_base.reverse_hold_time_s
	tuning.reverse_acceleration_m_s2 = p_base.reverse_acceleration_m_s2
	tuning.reverse_top_speed_m_s = p_base.reverse_top_speed_m_s
	tuning.surge_delta_m_s = p_base.surge_delta_m_s
	tuning.surge_duration_s = p_base.surge_duration_s
	tuning.surge_cooldown_s = p_base.surge_cooldown_s
	return tuning


static func _free_lab(p_lab) -> void:
	if p_lab == null or not is_instance_valid(p_lab):
		return
	if p_lab.is_inside_tree():
		p_lab.get_parent().remove_child(p_lab)
	p_lab.free()
