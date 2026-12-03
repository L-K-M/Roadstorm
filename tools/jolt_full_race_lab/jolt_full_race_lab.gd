class_name JoltFullRaceLab
extends RefCounted
## Bounded full-Riviera, one-car real-Jolt laboratory. This is not RaceWorld
## and makes no production or milestone acceptance claim.

const DT := 1.0 / 60.0
const CAR_COUNT := 1
const MAX_TICKS := 24000
const HULL := Vector3(1.8, 1.0, 3.8)
const REST_CLEARANCE_M := 0.90
const MAX_CONTACTS := 64
const MAX_EVENTS := 128
const POSE_SAMPLE_STRIDE := 300
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")
const Adapter := preload("res://src/simulation/motor_body_adapter.gd")
const Producer := preload("res://src/simulation/car_car_impact_producer.gd")

class Scenario extends RefCounted:
	var id := "full_race"
	var max_ticks := MAX_TICKS
	var collision_enabled := true
	var target_speed_m_s := 10.0
	var lookahead_m := 12.0
	var contact_demo := false
	var expect_contact := true
	var steps_per_frame := 4

var root: Node3D
var bodies: Array[CharacterBody3D] = []
var shapes: Array[BoxShape3D] = []
var states: Array[CarState] = []
var table
var progress: Progress.Progress
var course_digest := ""
var course_summary: Dictionary = {}
var recipe_digest := ""
var ledger: ImpactEvent.Ledger
var events: Array[ImpactEvent] = []
var contacts: Array[Dictionary] = []
var witnesses: Array = []
var pose_samples: Array = []
var completion: Array[Dictionary] = []
var tick := 0
var step_count := 0
var active_epoch := -1
var epoch := 0
var missing_ticks := 0
var failure := ""
var terminal_reason := ""
var started_ms := 0
var elapsed_ms := 0
var _scenario: Scenario
var _last_witnesses: Array = []
var _last_results: Array = []
var _expected_station: Array[float] = []
var _initial_station: Array[float] = []
var _max_station: Array[float] = []
var _next_gate: Array[int] = []
var _gates_crossed: Array = []
var _finished: Array[bool] = []
var _finish_tick: Array[int] = []
var _lane: Array[float] = []
var _pose_hash: HashingContext
var _pose_trace_bytes := 0
var _last_watchdog_progress_m := 0.0


static func build(tree: SceneTree, p_table, p_scene, p_progress, p_recipe_digest: String) -> JoltFullRaceLab:
	var lab := JoltFullRaceLab.new()
	lab.table = p_table
	lab.progress = p_progress
	lab.recipe_digest = p_recipe_digest
	lab.root = Node3D.new()
	lab.root.name = "RivieraFullRaceWorld"
	tree.root.add_child(lab.root)
	var built: Dictionary = Instance.instantiate(p_scene)
	if not bool(built.get("ok", false)):
		lab.failure = "course instance refused: " + str(built.get("error", ""))
		return lab
	lab.course_summary = built["summary"]
	lab.course_digest = lab.course_summary["digest"]
	lab.root.add_child(built["root"])
	for index in range(CAR_COUNT):
		var body := CharacterBody3D.new()
		body.name = "RivieraFullRaceCar%d" % index
		body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
		body.collision_layer = 2
		body.collision_mask = 3
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = HULL
		shape_node.shape = box
		body.add_child(shape_node)
		lab.root.add_child(body)
		lab.bodies.append(body)
		lab.shapes.append(box)
		var state := CarState.new()
		state.grounded = true
		lab.states.append(state)
	lab.ledger = ImpactEvent.Ledger.new()
	return lab


func place(scenario: Scenario) -> bool:
	_scenario = scenario
	if scenario.max_ticks <= 0 or scenario.max_ticks > MAX_TICKS:
		failure = "invalid recipe: max_ticks must be in 1..%d" % MAX_TICKS
		return false
	tick = 0
	step_count = 0
	epoch = 0
	active_epoch = -1
	missing_ticks = 0
	failure = ""
	terminal_reason = ""
	events.clear()
	contacts.clear()
	witnesses.clear()
	pose_samples.clear()
	completion.clear()
	ledger = ImpactEvent.Ledger.new()
	_expected_station.clear()
	_initial_station.clear()
	_max_station.clear()
	_next_gate.clear()
	_gates_crossed.clear()
	_finished.clear()
	_finish_tick.clear()
	_lane.clear()
	_pose_hash = HashingContext.new()
	_pose_hash.start(HashingContext.HASH_SHA256)
	_pose_trace_bytes = 0
	_last_watchdog_progress_m = 0.0
	var slots: Array = progress.start_grid.slots
	if slots.size() < CAR_COUNT:
		failure = "authored start grid does not contain the required slot"
		return false
	for index in range(CAR_COUNT):
		var slot: Progress.GridSlot = slots[index]
		var lane := slot.lateral_m
		_lane.append(lane)
		var origin := _road_pose(slot.station_s, lane)
		origin.origin += slot.up * REST_CLEARANCE_M
		var road_forward: Vector3 = -origin.basis.z
		states[index].position_m = Vector2(origin.origin.x, -origin.origin.z)
		states[index].heading_rad = atan2(road_forward.x, -road_forward.z)
		states[index].velocity_m_s = Vector2.ZERO
		# The same-lane rear car starts faster to create an ordinary physical
		# contact opportunity. It rejoins the common cruise target afterwards.
		if scenario.contact_demo and index == 2:
			states[index].velocity_m_s = states[index].forward_vector() * 12.0
		states[index].grounded = true
		bodies[index].global_transform = origin
		bodies[index].collision_mask = 3 if scenario.collision_enabled else 1
		bodies[index].force_update_transform()
		_expected_station.append(slot.station_s)
		_initial_station.append(slot.station_s)
		_max_station.append(slot.station_s)
		_next_gate.append(0)
		_gates_crossed.append([])
		_finished.append(false)
		_finish_tick.append(-1)
		completion.append({
			"car": index, "finished": false, "finish_tick": -1,
			"gates": 0, "furthest_progress_m": 0.0, "station_s": slot.station_s,
			"blocker": "not_started",
		})
	return true


func run(tree: SceneTree, scenario: Scenario) -> Dictionary:
	started_ms = Time.get_ticks_msec()
	if not place(scenario):
		return _result(scenario)
	for _settle in range(5):
		await tree.physics_frame
	var remaining := scenario.max_ticks
	while remaining > 0:
		var batch := mini(scenario.steps_per_frame, remaining)
		for _substep in range(batch):
			if not _step_and_keep():
				remaining = 0
				break
			remaining -= 1
			if terminal_reason == "human_finished":
				remaining = 0
				break
		await tree.physics_frame
		if terminal_reason == "human_finished":
			break
	elapsed_ms = Time.get_ticks_msec() - started_ms
	if terminal_reason.is_empty():
		terminal_reason = "tick_bound"
	return _result(scenario)


func _step_and_keep() -> bool:
	var commands: Array = []
	for index in range(CAR_COUNT):
		_align_ground(index)
		var speed := states[index].speed_m_s()
		var target := _scenario.target_speed_m_s
		if _scenario.contact_demo and index == 2 and tick < 180:
			target = 12.0
		var throttle := 1.0 if speed < target else 0.0
		var brake := 1.0 if speed > target + 1.5 else 0.0
		commands.append(DriverCommand.create(_steer(index), throttle, brake, 0.0))
	_last_results = []
	_last_witnesses = []
	for index in range(CAR_COUNT):
		_last_witnesses.append({})
		var result: MotorBodyAdapter.Result = Adapter.step(
			bodies[index], shapes[index], states[index], commands[index], _tuning, _config
		)
		step_count += 1
		if result == null or result.status != Adapter.Status.COMMITTED:
			failure = "car %d adapter refused at tick %d: %s" % [
				index, tick + 1, "" if result == null else result.rejection_reason,
			]
			terminal_reason = "adapter_refused"
			_record_blocker(index, failure)
			return false
		states[index] = result.committed_state
		_last_results.append(result)
		_last_witnesses[index] = _result_witness(result, index)
		bodies[index].force_update_transform()
	tick += 1
	for index in range(CAR_COUNT):
		_update_progress(index)
	_collect_contacts(_last_witnesses)
	var pose := _pose_digest_input()
	var encoded := JSON.stringify(pose) + "\n"
	_pose_hash.update(encoded.to_utf8_buffer())
	_pose_trace_bytes += encoded.length()
	if tick == 1 or tick % POSE_SAMPLE_STRIDE == 0:
		pose_samples.append({"tick": tick, "pose": pose})
	if tick % 3000 == 0:
		var human: Dictionary = completion[0]
		print("JOLT_FULL_PROGRESS ", JSON.stringify({
			"id": _scenario.id, "tick": tick,
			"human_progress_m": human.furthest_progress_m,
			"station_m": human.station_s, "lateral_m": human.get("lateral_m", 0.0),
			"center_distance_m": human.get("center_distance_m", 0.0),
			"speed_m_s": states[0].speed_m_s(), "heading_rad": states[0].heading_rad,
			"position": _vec(bodies[0].global_transform.origin),
			"expected_station_m": _expected_station[0], "events": events.size(),
			"contact": _last_results[0].contact if not _last_results.is_empty() else false,
			"wall_contact": _last_results[0].wall_contact if not _last_results.is_empty() else false,
			"wall_normal": _vec(_last_results[0].wall_contact_normal) if not _last_results.is_empty() else [],
			"contact_normal": _vec(_last_results[0].contact_normal) if not _last_results.is_empty() else [],
			"contact_point": _vec(_last_results[0].contact_point) if not _last_results.is_empty() else [],
			"remainder_m": _last_results[0].remainder_m if not _last_results.is_empty() else 0.0,
			"accepted_motion_m": _vec(_last_results[0].accepted_motion_m) if not _last_results.is_empty() else [],
			"committed_origin": _vec(_last_results[0].committed_transform.origin) if not _last_results.is_empty() else [],
			"start_origin": _vec(_last_results[0].start_transform.origin) if not _last_results.is_empty() else [],
		}))
	if tick >= 1200 and tick % 600 == 0:
		if float(completion[0].furthest_progress_m) - _last_watchdog_progress_m < 1.0:
			failure = "human progress stalled below 1 m over 600 ticks"
			terminal_reason = "stalled_progress"
			completion[0].blocker = failure
			return false
		_last_watchdog_progress_m = float(completion[0].furthest_progress_m)
	return true


func _align_ground(index: int) -> void:
	# MotorBodyAdapter is planar. Riviera changes elevation and bank, so align
	# only the support frame before each sweep. X/Z and heading remain owned by
	# the physical adapter; no forward station or progress is written here.
	var origin: Vector3 = bodies[index].global_transform.origin
	var projection := _project(origin, _expected_station[index])
	_expected_station[index] = projection.station
	var support := _road_pose(projection.station, projection.lateral)
	var road_forward: Vector3 = -support.basis.z
	var road_heading := atan2(road_forward.x, -road_forward.z)
	var delta := wrapf(states[index].heading_rad - road_heading, -PI, PI)
	var basis := support.basis * Basis(Vector3.UP, -delta)
	origin.y = support.origin.y + support.basis.y.y * REST_CLEARANCE_M
	bodies[index].global_transform = Transform3D(basis, origin)
	bodies[index].force_update_transform()


func _steer(index: int) -> float:
	var origin: Vector3 = bodies[index].global_transform.origin
	var projection := _project(origin, _expected_station[index])
	_expected_station[index] = projection.station
	var target_station: float = float(projection.station) + _scenario.lookahead_m
	var target := _road_pose(target_station, _lane[index]).origin
	var delta := target - origin
	delta.y = 0.0
	if delta.length_squared() < 1e-8:
		return 0.0
	var desired := atan2(delta.x, -delta.z)
	var error := wrapf(desired - states[index].heading_rad, -PI, PI)
	return clampf(error * 2.8, -1.0, 1.0)


func _project(origin: Vector3, expected: float) -> Dictionary:
	var frames: Array = table.frames
	var best_distance := INF
	var best_station := expected
	var best_lateral := INF
	var width := 0.0
	var count := frames.size()
	var span := float(table.total_length_m)
	var wrapped := fposmod(expected, span)
	var lo := 0
	var hi := count - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if float(frames[mid].s) <= wrapped:
			lo = mid
		else:
			hi = mid - 1
	# Progress is sampled from the prior committed tick, so only the local
	# segments can win. This keeps the controller bounded without scanning the
	# entire authored table for every car twice per tick.
	var first := maxi(0, lo - 3)
	var last := mini(count - 2, lo + 3)
	for index in range(first, last + 1):
		var a: Dictionary = frames[index]
		var b: Dictionary = frames[index + 1]
		var pa := Vector3(a.position.x, 0.0, a.position.z)
		var pb := Vector3(b.position.x, 0.0, b.position.z)
		var segment := pb - pa
		var length_sq := segment.length_squared()
		if length_sq <= 1e-12:
			continue
		var p := Vector3(origin.x, 0.0, origin.z)
		var t := clampf((p - pa).dot(segment) / length_sq, 0.0, 1.0)
		var point := pa + segment * t
		var distance := point.distance_squared_to(p)
		var station := lerpf(float(a.s), float(b.s), t)
		var shift := roundf((expected - station) / span)
		station += shift * span
		if distance < best_distance:
			best_distance = distance
			best_station = station
			var right := (Vector3(a.right.x, 0.0, a.right.z)).normalized()
			best_lateral = (p - point).dot(right)
			width = lerpf(float(a.width_m), float(b.width_m), t)
	return {"station": best_station, "distance": sqrt(best_distance), "lateral": best_lateral, "width": width}


func _update_progress(index: int) -> void:
	var projection := _project(bodies[index].global_transform.origin, _expected_station[index])
	var station := float(projection.station)
	_expected_station[index] = station
	_max_station[index] = maxf(_max_station[index], station)
	var entry: Dictionary = completion[index]
	entry.station_s = station
	entry.furthest_progress_m = maxf(0.0, _max_station[index] - _initial_station[index])
	entry.lateral_m = projection.lateral
	entry.center_distance_m = projection.distance
	var gates: Array = progress.gates
	var span := float(progress.lap_length_m)
	# Grid stations are behind the seam. Absolute gate stations therefore run
	# from span through 2*span for the first complete post-grid lap.
	while int(_next_gate[index]) < gates.size():
		var gate: Progress.Gate = gates[int(_next_gate[index])]
		var gate_station := span + float(gate.station_s)
		if station < gate_station:
			break
		if float(projection.distance) > float(gate.width_m) * 0.5:
			entry.blocker = "missed_gate_%d" % int(_next_gate[index])
			failure = "car %d crossed gate %d outside the road" % [index, int(_next_gate[index])]
			terminal_reason = "illegal_progress"
			return
		_gates_crossed[index].append(int(_next_gate[index]))
		_next_gate[index] += 1
		entry.gates = _gates_crossed[index].size()
	if int(_next_gate[index]) >= gates.size() and station >= 2.0 * span and not _finished[index]:
		_finished[index] = true
		_finish_tick[index] = tick
		entry.finished = true
		entry.finish_tick = tick
		entry.blocker = "finished"
		if index == 0:
			terminal_reason = "human_finished"


func _road_pose(station: float, lateral: float) -> Transform3D:
	var span := float(table.total_length_m)
	var wrapped := fposmod(station, span)
	var frames: Array = table.frames
	var lo := 0
	var hi := frames.size() - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if float(frames[mid].s) <= wrapped:
			lo = mid
		else:
			hi = mid - 1
	var a: Dictionary = frames[lo]
	var b: Dictionary = frames[mini(lo + 1, frames.size() - 1)]
	var denominator := float(b.s) - float(a.s)
	var weight := clampf((wrapped - float(a.s)) / denominator, 0.0, 1.0) if denominator > 0.0 else 0.0
	var right: Vector3 = Vector3(a.right).lerp(Vector3(b.right), weight).normalized()
	var up: Vector3 = Vector3(a.up).lerp(Vector3(b.up), weight).normalized()
	var forward: Vector3 = Vector3(a.forward).lerp(Vector3(b.forward), weight).normalized()
	var position: Vector3 = Vector3(a.position).lerp(Vector3(b.position), weight) + right * lateral
	return Transform3D(Basis(right, up, -forward), position)


func _collect_contacts(car_witnesses: Array) -> void:
	var published := false
	for a in range(CAR_COUNT):
		for b in range(a + 1, CAR_COUNT):
			var pair := _pair(car_witnesses[a], car_witnesses[b])
			if pair.is_empty():
				continue
			if active_epoch < 0:
				epoch += 1
				active_epoch = epoch
				if _publish(pair, a, b):
					published = true
			missing_ticks = 0
	if published:
		pass
	elif has_pair(car_witnesses):
		missing_ticks = 0
	else:
		missing_ticks += 1
		if missing_ticks >= 3:
			active_epoch = -1


func has_pair(car_witnesses: Array) -> bool:
	for a in range(CAR_COUNT):
		for b in range(a + 1, CAR_COUNT):
			if not _pair(car_witnesses[a], car_witnesses[b]).is_empty():
				return true
	return false


func _pair(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.is_empty() or b.is_empty():
		return {}
	var na := Vector3(a.normal.x, 0.0, a.normal.z).normalized()
	var nb := Vector3(b.normal.x, 0.0, b.normal.z).normalized()
	if na == Vector3.ZERO or nb == Vector3.ZERO or na.dot(nb) > -0.98:
		return {}
	for point in [(Vector3(a.point) + Vector3(b.point)) * 0.5, a.point, b.point]:
		var la: Vector3 = a.frame.affine_inverse() * point
		var lb: Vector3 = b.frame.affine_inverse() * point
		if _inside(la) and _inside(lb):
			return {"point": point, "normal": a.normal}
	return {}


func _inside(local: Vector3) -> bool:
	var half := HULL * 0.5 + Vector3.ONE * 0.06
	return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z


func _publish(pair: Dictionary, a: int, b: int) -> bool:
	if contacts.size() >= MAX_CONTACTS or events.size() + 2 > MAX_EVENTS:
		failure = "bounded contact/event capacity reached"
		terminal_reason = "capture_bound"
		return false
	var wa: Dictionary = _last_witnesses[a]
	var wb: Dictionary = _last_witnesses[b]
	if wa.is_empty() or wb.is_empty():
		return false
	var witness := Producer.Witness.new()
	witness.car_a = states[a].copy()
	witness.car_b = states[b].copy()
	witness.frame_a = wa.frame
	witness.frame_b = wb.frame
	witness.hull_size_a_m = HULL
	witness.hull_size_b_m = HULL
	witness.contact_point_world_m = pair.point
	witness.contact_normal_world_m = pair.normal
	witness.pre_response_velocity_a_world_m_s = wa.pre
	witness.pre_response_velocity_b_world_m_s = wb.pre
	witness.post_contact_velocity_a_world_m_s = wa.post
	witness.post_contact_velocity_b_world_m_s = wb.post
	var id := "jolt_full.%s.contact.%d" % [_scenario.id, epoch]
	var outcome := Producer.produce(
		witness, "jolt_full.car_%d" % a, "jolt_full.car_%d" % b,
		id + ".a", id + ".b", id, tick
	)
	if outcome.is_refused():
		failure = "producer refused: " + outcome.reason
		terminal_reason = "producer_refused"
		return false
	var published := Producer.publish(outcome.events, ledger)
	for entry in published:
		if not entry.is_published():
			failure = "ledger refused: " + entry.reason
			terminal_reason = "ledger_refused"
			return false
		events.append(entry.event.copy())
	contacts.append({"tick": tick, "a": a, "b": b, "contact_id": id, "epoch": epoch})
	witnesses.append({"tick": tick, "a": a, "b": b, "pre_a": _vec(wa.pre), "pre_b": _vec(wb.pre), "post_a": _vec(wa.post), "post_b": _vec(wb.post)})
	return true


func _result_witness(result: MotorBodyAdapter.Result, index: int) -> Dictionary:
	if not result.has_wall_response_witness or not result.has_wall_contact_point:
		return {}
	if result.wall_post_response_velocity_world_m_s != Adapter.road_vector_to_world(states[index].velocity_m_s):
		return {}
	return {"index": index, "pre": result.wall_pre_response_velocity_world_m_s,
		"post": result.wall_post_response_velocity_world_m_s,
		"point": result.wall_contact_point, "normal": result.wall_contact_normal,
		"frame": result.wall_contact_transform}


func _pose_digest_input() -> Array:
	var sample: Array = []
	for index in range(CAR_COUNT):
		var p: Vector3 = bodies[index].global_transform.origin
		sample.append([p.x, p.y, p.z, states[index].velocity_m_s.x, states[index].velocity_m_s.y, states[index].heading_rad, states[index].reverse_engaged])
	return sample


func _event_dicts() -> Array[Dictionary]:
	var result: Array[Dictionary] = []
	for event in events:
		result.append(event.to_dict())
	return result


func _result(scenario: Scenario) -> Dictionary:
	var digest: String = str(_pose_hash.finish()) if _pose_hash != null else ""
	var human_progress := 0.0
	if not completion.is_empty():
		human_progress = float(completion[0].furthest_progress_m)
	var passed := failure.is_empty() and not completion.is_empty()
	if scenario.expect_contact:
		passed = passed and bool(completion[0].finished) and not events.is_empty()
	elif not events.is_empty():
		passed = false
	return {
		"id": scenario.id, "pass": passed, "failure": failure,
		"terminal_reason": terminal_reason, "ticks": tick, "steps": step_count,
		"events": _event_dicts(), "contacts": contacts.duplicate(true),
		"witnesses": witnesses.duplicate(true), "completion": completion.duplicate(true),
		"human_finished": not completion.is_empty() and bool(completion[0].finished),
		"human_furthest_progress_m": human_progress,
		"lap_length_m": progress.lap_length_m if progress != null else 0.0,
		"course_gate_count": progress.gate_count if progress != null else 0,
		"pose_samples": pose_samples.duplicate(true), "pose_sample_count": pose_samples.size(),
		"pose_digest": digest, "pose_trace_bytes": _pose_trace_bytes,
		"ledger_digest": ledger.content_digest() if ledger != null else "",
		"event_digest": JSON.stringify(_event_dicts()).sha256_text(),
		"completion_digest": JSON.stringify(completion).sha256_text(),
		"course_digest": course_digest, "course": course_summary,
		"recipe_digest": recipe_digest, "elapsed_ms": elapsed_ms,
		"limits": {"max_ticks": scenario.max_ticks, "max_contacts": MAX_CONTACTS, "max_events": MAX_EVENTS, "pose_sample_stride": POSE_SAMPLE_STRIDE},
	}


func _record_blocker(index: int, reason: String) -> void:
	if completion.size() > index:
		completion[index].blocker = reason


func _vec(value: Vector3) -> Array:
	return [value.x, value.y, value.z]


var _tuning: ArcadeMotor.MotorTuning:
	get:
		var curve: Array = [
			ArcadeMotor.SpeedAccelerationPoint.make(0.0, 8.0),
			ArcadeMotor.SpeedAccelerationPoint.make(10.0, 6.5),
			ArcadeMotor.SpeedAccelerationPoint.make(20.0, 4.0),
			ArcadeMotor.SpeedAccelerationPoint.make(32.0, 1.2),
			ArcadeMotor.SpeedAccelerationPoint.make(45.0, 0.0),
		]
		return ArcadeMotor.MotorTuning.make(curve, 12.0, 0.0, 0.05, 0.05, 1.5, 5.0, 1.0, 0.3, 4.0, 8.0)


var _config: MotorBodyAdapter.Config:
	get:
		var config := MotorBodyAdapter.Config.new()
		config.hull_size_m = HULL
		return config
