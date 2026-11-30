class_name EightCarStressLab
extends RefCounted
## Headless eight-car physics stress laboratory on committed handling-lab road.
##
## The laboratory instantiates eight real `scenes/laboratory/drive_lab.tscn`
## cars, replaces each scene's own `HandlingLab` child with one shared
## committed handling-lab world, configures every car with the same DriveLab
## laboratory motor tuning and adapter config, and steps each real
## `DriveLab.step_once()` exactly once per 60 Hz physics frame. A car-car or
## car-wall contact therefore passes through the committed
## `MotorBodyAdapter` swept prediction/commit path, not a synthetic resolver.
##
## One shared world is deliberate. Eight independent HandlingLab copies would
## overlap exactly and multiply the static broadphase cost; the product runs
## eight cars on one course. The scene's own child is removed after `_ready`
## and the car's private `_lab` handle is pointed at the shared world, then
## the car's private straight-spec/start-pose path is re-run against it.
##
## Scope and limits: this measures the simulation budget of eight real cars on
## a committed route section. It does not render, mix audio, run scenery
## triggers, run per-tick safety, verify a physical controller, or claim M3.4
## or M3.5 acceptance. Provisional deterministic commands are laboratory
## inputs, not product AI or player input.

const DriveLabScene := preload("res://scenes/laboratory/drive_lab.tscn")
const HandlingLabScene := preload("res://scenes/laboratory/handling_lab.tscn")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")

## Fixed grid size. The product's four-player split screen is four humans;
## eight cars is the race grid the M3.4 physics budget names.
const CAR_COUNT := 8
## Frames allowed for the eight `_ready` paths to build their cars and for the
## shared handling lab to publish its manifest.
const READY_WAIT_FRAMES := 10
## Physics frames allowed for a directly written body transform to reach the
## physics server before the first stepped tick.
const SETTLE_PHYSICS_FRAMES := 5
## Collision layer for all laboratory cars. The static handling-lab world
## stays on layer 1 and every car masks `1 | 2`, so cars see the world and
## each other.
const CAR_COLLISION_LAYER := 2
const CAR_COLLISION_MASK := 1 | 2
## Gap between the hull bottom and the road top at placement. Matches the
## one-car DriveLab spawn clearance.
const HULL_REST_CLEARANCE_M := 0.02
## Hard cap on one measured scenario run. Every authored scenario finishes
## well inside this bound; the cap only turns a runaway run into a reported
## failure.
const MAX_TICKS := 1200
## Warmup ticks before the measured run. The first ticks after setup can carry
## one-off physics-server broadphase work; they are stepped and discarded.
const DEFAULT_WARMUP_TICKS := 30

## Stable semantic identities of the eight laboratory cars.
const CAR_IDS := [
	"eight_car_stress_lab.car_0",
	"eight_car_stress_lab.car_1",
	"eight_car_stress_lab.car_2",
	"eight_car_stress_lab.car_3",
	"eight_car_stress_lab.car_4",
	"eight_car_stress_lab.car_5",
	"eight_car_stress_lab.car_6",
	"eight_car_stress_lab.car_7",
]


## One authored eight-car scenario. Placements are metres in the authored road
## plane relative to the selected bay's spawn origin, headings are radians in
## the `CarState` convention, velocities are committed rolling-start road
## plane samples, and commands are ordinary normalized `DriverCommand`s.
## `steer_schedule` entries are `[station_m, steer]` pairs evaluated against
## the car's own road station each tick; the last entry at or below the
## current station wins. An empty schedule uses the constant `steer`.
class Scenario extends RefCounted:
	var label := ""
	var description := ""
	var bay_id := "straight"
	var placements: Array = []
	var throttle: Array = []
	var brake: Array = []
	var steer: Array = []
	var steer_schedule: Array = []
	var max_ticks := 240
	var warmup_ticks := DEFAULT_WARMUP_TICKS
	var expect_contact := false


var holder: Node3D = null
var shared_lab: Node3D = null
var cars: Array[DriveLab] = []
var tuning: ArcadeMotor.MotorTuning = null
var config: MotorBodyAdapter.Config = null

var scenario_label := ""
var tick_index := 0
var measured_ticks := 0
var step_samples_us: Array[float] = []
var per_car_samples_us: Array[float] = []
var step_time_total_us := 0
var run_wall_time_us := 0
var contact_car_ticks := 0
var wall_contact_car_ticks := 0
var ticks_with_contact := 0
var ticks_with_wall_contact := 0
var refusal_ticks := 0
var refusal_reasons: Array[String] = []
var nonfinite_state_ticks := 0
var _min_pair_distance_m := INF
var halted_cars: Array[String] = []
var failed_cars: Array[String] = []
var last_result: Dictionary = {}
var diagnostic := ""
var failed := false


## Builds the shared world and the eight real DriveLab scenes under
## `p_holder`. The caller owns the holder and frees it (with the laboratory)
## when the run is complete. Returns false and records a diagnostic on failure.
func setup(p_holder: Node3D) -> bool:
	holder = p_holder
	shared_lab = HandlingLabScene.instantiate() as Node3D
	if shared_lab == null:
		diagnostic = "the committed handling-lab scene did not instantiate"
		failed = true
		return false
	shared_lab.name = "SharedHandlingLab"
	holder.add_child(shared_lab)
	for index in range(CAR_COUNT):
		var car := DriveLabScene.instantiate() as DriveLab
		if car == null:
			diagnostic = "a DriveLab scene did not instantiate"
			failed = true
			return false
		car.name = "StressCar%d" % index
		holder.add_child(car)
		# The scene builds its own HandlingLab in `_ready`. Replace it with the
		# one shared world and re-run the two `_lab`-dependent construction steps
		# so the car's manifest, straight length and start pose all come from
		# the shared committed lab.
		var own_lab := car.get_node_or_null("HandlingLab")
		if own_lab != null:
			car.remove_child(own_lab)
			own_lab.free()
		car.set("_lab", shared_lab)
		var spec_error: String = car._read_straight_spec()
		if not spec_error.is_empty():
			diagnostic = "car %d straight spec refused: %s" % [index, spec_error]
			failed = true
			return false
		car._apply_start_pose()
		cars.append(car)
	await _await_frames(READY_WAIT_FRAMES)
	if cars.size() != CAR_COUNT:
		diagnostic = "expected %d cars, built %d" % [CAR_COUNT, cars.size()]
		failed = true
		return false
	tuning = cars[0].make_laboratory_tuning()
	config = cars[0].make_laboratory_config()
	if tuning == null or not tuning.is_valid():
		diagnostic = "laboratory motor tuning is invalid"
		failed = true
		return false
	if config == null or not config.is_valid():
		diagnostic = "laboratory adapter config is invalid"
		failed = true
		return false
	for car in cars:
		if not car.configure(tuning, config, []):
			diagnostic = "a laboratory car refused configuration"
			failed = true
			return false
		car.set_auto_tick(false)
		car.body.collision_layer = CAR_COLLISION_LAYER
		car.body.collision_mask = CAR_COLLISION_MASK
	return true


## Runs one scenario end to end and returns a machine-readable result. The
## caller must `await` this method: one tick is one physics frame so the
## committed adapter sweeps see the other cars' synchronized body transforms.
func run_scenario(scenario: EightCarStressLab.Scenario) -> Dictionary:
	scenario_label = scenario.label
	tick_index = 0
	measured_ticks = 0
	step_samples_us = []
	per_car_samples_us = []
	step_time_total_us = 0
	run_wall_time_us = 0
	contact_car_ticks = 0
	wall_contact_car_ticks = 0
	ticks_with_contact = 0
	ticks_with_wall_contact = 0
	refusal_ticks = 0
	refusal_reasons = []
	nonfinite_state_ticks = 0
	_min_pair_distance_m = INF
	halted_cars = []
	failed_cars = []
	last_result = {}
	diagnostic = ""
	failed = false

	var result := _empty_result(scenario)
	if cars.size() != CAR_COUNT:
		result["failure_reason"] = "laboratory cars were not instantiated"
		return result
	if scenario.max_ticks > MAX_TICKS:
		result["failure_reason"] = "scenario tick budget %d exceeds cap %d" % [
			scenario.max_ticks, MAX_TICKS
		]
		return result
	if scenario.placements.size() != CAR_COUNT \
			or scenario.throttle.size() != CAR_COUNT \
			or scenario.brake.size() != CAR_COUNT \
			or scenario.steer.size() != CAR_COUNT:
		result["failure_reason"] = "scenario does not define eight placements/commands"
		return result

	# Reconfigure every car so counters and run state start fresh. The body and
	# the shared world are unchanged.
	for car in cars:
		if not car.configure(tuning, config, []):
			result["failure_reason"] = "a laboratory car refused reconfiguration"
			return result
	_apply_collision_layers()
	if not await _place_scenario(scenario):
		result["failure_reason"] = "scenario placement failed: %s" % diagnostic
		return result

	# Warmup: real committed ticks, discarded from the measured samples.
	for _tick in range(scenario.warmup_ticks):
		var warm_commands := _commands_for_tick(scenario)
		for index in range(CAR_COUNT):
			cars[index].step_once(warm_commands[index])
		await _physics_frame()

	var run_start := Time.get_ticks_usec()
	var limit := scenario.max_ticks
	for _tick in range(limit):
		tick_index += 1
		var commands := _commands_for_tick(scenario)
		var tick_contact := false
		var tick_wall_contact := false
		var tick_refusal := false
		var tick_nonfinite := false
		var t0 := Time.get_ticks_usec()
		for index in range(CAR_COUNT):
			var car := cars[index]
			var c0 := Time.get_ticks_usec()
			var step: MotorBodyAdapter.Result = car.step_once(commands[index])
			per_car_samples_us.append(Time.get_ticks_usec() - c0)
			if index == CAR_COUNT - 1:
				_min_pair_distance_m = minf(
					_min_pair_distance_m, _pair_distance_m()
				)
			if step == null:
				tick_refusal = true
				_record_refusal(
					index, car.halt_reason if car.halted else "null adapter result"
				)
			elif step.status != MotorBodyAdapter.Status.COMMITTED:
				tick_refusal = true
				_record_refusal(index, step.rejection_reason)
			else:
				if step.contact:
					tick_contact = true
					contact_car_ticks += 1
				if step.wall_contact:
					tick_wall_contact = true
					wall_contact_car_ticks += 1
			if car.state == null or not car.state.is_finite():
				tick_nonfinite = true
		var t1 := Time.get_ticks_usec()
		var sample := t1 - t0
		step_samples_us.append(sample)
		step_time_total_us += sample
		if tick_contact:
			ticks_with_contact += 1
		if tick_wall_contact:
			ticks_with_wall_contact += 1
		if tick_refusal:
			refusal_ticks += 1
		if tick_nonfinite:
			nonfinite_state_ticks += 1
		await _physics_frame()
	var run_end := Time.get_ticks_usec()
	measured_ticks = tick_index
	run_wall_time_us = run_end - run_start

	var stuck_cars: Array = []
	for index in range(CAR_COUNT):
		var car := cars[index]
		if car.failed:
			failed_cars.append(CAR_IDS[index])
			stuck_cars.append({
				"car_id": CAR_IDS[index],
				"reason": car.failure_reason,
			})
		if car.halted:
			halted_cars.append(CAR_IDS[index])
			stuck_cars.append({
				"car_id": CAR_IDS[index],
				"reason": car.halt_reason,
			})
		if car.state == null or not car.state.is_finite():
			nonfinite_state_ticks += 1

	result["ticks"] = measured_ticks
	result["warmup_ticks"] = scenario.warmup_ticks
	result["step_samples_us"] = step_samples_us.duplicate()
	result["per_car_samples_us"] = per_car_samples_us.duplicate()
	result["step_time_total_us"] = step_time_total_us
	result["run_wall_time_us"] = run_wall_time_us
	result["p50_us"] = _percentile(step_samples_us, 0.50)
	result["p95_us"] = _percentile(step_samples_us, 0.95)
	result["p99_us"] = _percentile(step_samples_us, 0.99)
	result["max_us"] = _max_int(step_samples_us)
	result["mean_us"] = _mean(step_samples_us)
	result["per_car_mean_us"] = _mean(per_car_samples_us)
	result["contact_car_ticks"] = contact_car_ticks
	result["wall_contact_car_ticks"] = wall_contact_car_ticks
	result["ticks_with_contact"] = ticks_with_contact
	result["ticks_with_wall_contact"] = ticks_with_wall_contact
	result["refusal_ticks"] = refusal_ticks
	result["refusal_reasons"] = refusal_reasons.duplicate()
	result["nonfinite_state_ticks"] = nonfinite_state_ticks
	result["min_pair_distance_m"] = _min_pair_distance_m
	result["halted_cars"] = halted_cars.duplicate()
	result["failed_cars"] = failed_cars.duplicate()
	result["stuck_cars"] = stuck_cars
	result["cars"] = _car_measurements()
	result["final_digest"] = _final_digest()
	result["diagnostic"] = diagnostic
	last_result = result
	return result


## Read-only telemetry of the current scenario for reports.
func get_telemetry() -> Dictionary:
	return {
		"scenario": scenario_label,
		"tick_index": tick_index,
		"measured_ticks": measured_ticks,
		"step_time_total_us": step_time_total_us,
		"run_wall_time_us": run_wall_time_us,
		"contact_car_ticks": contact_car_ticks,
		"wall_contact_car_ticks": wall_contact_car_ticks,
		"ticks_with_contact": ticks_with_contact,
		"ticks_with_wall_contact": ticks_with_wall_contact,
		"refusal_ticks": refusal_ticks,
		"nonfinite_state_ticks": nonfinite_state_ticks,
		"halted_cars": halted_cars.duplicate(),
		"failed_cars": failed_cars.duplicate(),
		"diagnostic": diagnostic,
		"failed": failed,
	}


# --- Placement and lifecycle ------------------------------------------------


func _await_frames(count: int) -> void:
	for _index in range(count):
		await _physics_frame()


func _settle_frames() -> void:
	for _index in range(SETTLE_PHYSICS_FRAMES):
		await _physics_frame()


func _physics_frame() -> void:
	await holder.get_tree().physics_frame


func _apply_collision_layers() -> void:
	for car in cars:
		car.body.collision_layer = CAR_COLLISION_LAYER
		car.body.collision_mask = CAR_COLLISION_MASK


## Places all eight cars through the selected bay's authored spawn origin.
## Both bays use yaw 0, so the road-plane axis is exactly `(0, 1)`.
func _place_scenario(scenario: EightCarStressLab.Scenario) -> bool:
	var spawn_world := Vector3.ZERO
	var spawn_heading := 0.0
	var bay_node := shared_lab.get_node_or_null("Bay_" + scenario.bay_id) as Node3D
	if bay_node == null:
		diagnostic = "bay %s is absent from the shared handling lab" % scenario.bay_id
		return false
	var marker := bay_node.get_node_or_null("Spawn_" + scenario.bay_id) as Marker3D
	if marker == null:
		diagnostic = "bay %s has no authored spawn marker" % scenario.bay_id
		return false
	spawn_world = marker.global_position
	spawn_heading = DriveLabScript.builder_heading_to_state(
		deg_to_rad(float(marker.get_meta("heading_deg")))
	)
	var origin: Vector2 = AdapterScript.world_vector_to_road(spawn_world)
	var axis := Vector2(sin(spawn_heading), cos(spawn_heading))
	for index in range(CAR_COUNT):
		var car := cars[index]
		var placement: Dictionary = scenario.placements[index]
		var position := origin + Vector2(
			float(placement["lateral"]), float(placement["station"])
		)
		var heading := spawn_heading + float(placement["heading"])
		car.start_position_m = origin
		car.set_measurement_axis(axis, origin)
		car.state.position_m = position
		car.state.velocity_m_s = placement["velocity"] as Vector2
		car.state.heading_rad = heading
		car.state.grounded = true
		car.state.reverse_engaged = false
		car.state.reverse_hold_s = 0.0
		car.state.gear_index = 1
		var support_y: float = car.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
		car.body.global_transform = Transform3D(
			AdapterScript.basis_from_heading(heading),
			Vector3(position.x, support_y, -position.y)
		)
		car.body.force_update_transform()
	await _settle_frames()
	return true


# --- Commands ---------------------------------------------------------------


func _commands_for_tick(scenario: EightCarStressLab.Scenario) -> Array:
	var commands: Array = []
	for index in range(CAR_COUNT):
		var steer := _steer_for_car(scenario, index)
		var command := DriverCommandScript.create(
			steer,
			float(scenario.throttle[index]),
			float(scenario.brake[index]),
			0.0
		)
		commands.append(command)
	return commands


func _steer_for_car(scenario: EightCarStressLab.Scenario, index: int) -> float:
	var schedule: Array = scenario.steer_schedule[index]
	if schedule.is_empty():
		return float(scenario.steer[index])
	var station: float = cars[index].get_road_station_m()
	var value := float(scenario.steer[index])
	for entry in schedule:
		if station >= float(entry[0]):
			value = float(entry[1])
		else:
			break
	return value


# --- Measurement helpers ----------------------------------------------------


func _record_refusal(car_index: int, reason: String) -> void:
	var text := String(reason).strip_edges()
	if text.is_empty():
		text = "unspecified adapter refusal"
	var entry := "%s: %s" % [CAR_IDS[car_index], text]
	if refusal_reasons.size() < 32:
		refusal_reasons.append(entry)


func _car_measurements() -> Array:
	var rows: Array = []
	for index in range(CAR_COUNT):
		var car := cars[index]
		var telemetry: Dictionary = car.get_telemetry()
		rows.append({
			"car_id": CAR_IDS[index],
			"collision_layer": car.body.collision_layer,
			"collision_mask": car.body.collision_mask,
			"position_m": car.state.position_m,
			"steps_called": telemetry["steps_called"],
			"ticks_committed": telemetry["ticks_committed"],
			"contact_ticks": telemetry["contact_ticks"],
			"wall_contact_ticks": telemetry["wall_contact_ticks"],
			"max_substeps": telemetry["max_substeps"],
			"road_station_m": telemetry["road_station_m"],
			"speed_m_s": 0.0 if car.state == null else car.state.speed_m_s(),
			"heading_rad": 0.0 if car.state == null else car.state.heading_rad,
			"grounded": true if car.state == null else bool(car.state.grounded),
			"failed": telemetry["failed"],
			"failure_reason": telemetry["failure_reason"],
			"halted": telemetry["halted"],
			"halt_reason": telemetry["halt_reason"],
		})
	return rows


## Exact final-state digest used to compare a same-host repeat run. It covers
## every published road-plane state field and the committed counters, so a
## repeat that differs in any car's pose, velocity, heading or contact count
## cannot compare equal.
func _final_digest() -> String:
	var parts: Array[String] = []
	for index in range(CAR_COUNT):
		var car := cars[index]
		if car.state == null:
			parts.append("%s|missing" % CAR_IDS[index])
			continue
		var state := car.state
		parts.append(
			"%s|%s|%s|%s|%s|%s|%d|%d|%d|%d|%d|%d" % [
				CAR_IDS[index],
				var_to_str(state.position_m.x),
				var_to_str(state.position_m.y),
				var_to_str(state.velocity_m_s.x),
				var_to_str(state.velocity_m_s.y),
				var_to_str(state.heading_rad),
				int(state.grounded),
				int(state.reverse_engaged),
				int(state.gear_index),
				int(car.ticks_committed),
				int(car.contact_ticks),
				int(car.wall_contact_ticks),
			]
		)
	return ";".join(parts)


func _empty_result(scenario: EightCarStressLab.Scenario) -> Dictionary:
	return {
		"label": scenario.label,
		"description": scenario.description,
		"bay_id": scenario.bay_id,
		"pass": false,
		"ticks": 0,
		"warmup_ticks": scenario.warmup_ticks,
		"step_samples_us": [],
		"per_car_samples_us": [],
		"step_time_total_us": 0,
		"run_wall_time_us": 0,
		"p50_us": 0,
		"p95_us": 0,
		"p99_us": 0,
		"max_us": 0,
		"mean_us": 0,
		"per_car_mean_us": 0.0,
		"contact_car_ticks": 0,
		"wall_contact_car_ticks": 0,
		"ticks_with_contact": 0,
		"ticks_with_wall_contact": 0,
		"refusal_ticks": 0,
		"refusal_reasons": [],
		"nonfinite_state_ticks": 0,
		"min_pair_distance_m": INF,
		"halted_cars": [],
		"failed_cars": [],
		"stuck_cars": [],
		"cars": [],
		"final_digest": "",
		"failure_reason": "",
		"diagnostic": "",
	}


# --- Small numeric helpers --------------------------------------------------


func _percentile(samples: Array[float], fraction: float) -> int:
	if samples.is_empty():
		return 0
	var sorted := samples.duplicate()
	sorted.sort()
	var rank := int(ceil(fraction * float(sorted.size())))
	rank = clampi(rank, 1, sorted.size())
	return int(sorted[rank - 1])


func _max_int(samples: Array[float]) -> int:
	var value := 0
	for sample in samples:
		value = maxi(value, int(sample))
	return value


func _mean(samples: Array[float]) -> float:
	if samples.is_empty():
		return 0.0
	var total := 0.0
	for sample in samples:
		total += sample
	return total / float(samples.size())


## Smallest centre-to-centre road-plane distance between any two cars during the
## measured run. Reported as a diagnostic: a value below the 3.8 m hull
## length without a contact tick would mean the collision seam was bypassed.
func _pair_distance_m() -> float:
	var smallest := INF
	for first in range(CAR_COUNT):
		for second in range(first + 1, CAR_COUNT):
			var offset: Vector2 = (
				cars[second].state.position_m - cars[first].state.position_m
			)
			smallest = minf(smallest, offset.length())
	return smallest
