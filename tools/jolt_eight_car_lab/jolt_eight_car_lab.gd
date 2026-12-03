class_name JoltEightCarLab
extends RefCounted
## Bounded, isolated real-Jolt eight-car Riviera integration laboratory.
## This is not RaceWorld and makes no production or milestone acceptance claim.

const DT := 1.0 / 60.0
const CAR_COUNT := 8
const MAX_TICKS := 120
const HULL := Vector3(1.8, 1.0, 3.8)
const IDS := [
	"jolt_eight.car_0", "jolt_eight.car_1", "jolt_eight.car_2", "jolt_eight.car_3",
	"jolt_eight.car_4", "jolt_eight.car_5", "jolt_eight.car_6", "jolt_eight.car_7",
]
const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Adapter := preload("res://src/simulation/motor_body_adapter.gd")
const Producer := preload("res://src/simulation/car_car_impact_producer.gd")

class Scenario extends RefCounted:
	var id := "rear_end"
	var max_ticks := MAX_TICKS
	var collision_enabled := true
	var expect_contact := true
	var sweep_reverse := true
	# Eight [lateral, station, speed] records, in metres and m/s.
	var grid: Array = [
		[0.0, 30.0, -4.0], [0.0, 24.2, 16.0],
		[-3.2, 30.0, 8.0], [-3.2, 24.2, 8.0],
		[3.2, 30.0, 8.0], [3.2, 24.2, 8.0],
		[-3.2, 18.4, 8.0], [3.2, 18.4, 8.0],
	]
	# Scripted throttle/brake overrides by tick, inclusive.
	var brake_schedule: Dictionary = {}
	var throttle_schedule: Dictionary = {}

var root: Node3D
var bodies: Array[CharacterBody3D] = []
var shapes: Array[BoxShape3D] = []
var states: Array[CarState] = []
var table
var course_digest := ""
var course_summary: Dictionary = {}
var ledger: ImpactEvent.Ledger
var events: Array[ImpactEvent] = []
var contacts: Array[Dictionary] = []
var witness_debug: Array = []
var poses: Array = []
var tick := 0
var step_count := 0
var active_epoch := -1
var epoch := 0
var missing_ticks := 0
var failure := ""
var _scenario: Scenario


static func build(tree: SceneTree, p_table, p_scene) -> JoltEightCarLab:
	var lab := JoltEightCarLab.new()
	lab.table = p_table
	lab.root = Node3D.new()
	lab.root.name = "RivieraEightCarWorld"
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
		body.name = "RivieraCar%d" % index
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


func place(scenario: Scenario) -> void:
	_scenario = scenario
	tick = 0
	step_count = 0
	epoch = 0
	active_epoch = -1
	missing_ticks = 0
	events.clear()
	contacts.clear()
	witness_debug.clear()
	poses.clear()
	ledger = ImpactEvent.Ledger.new()
	for index in range(CAR_COUNT):
		var item: Array = scenario.grid[index]
		var origin := _road_pose(float(item[1]), float(item[0]))
		states[index].position_m = Vector2(origin.origin.x, -origin.origin.z)
		var road_forward: Vector3 = -origin.basis.z
		states[index].heading_rad = atan2(road_forward.x, -road_forward.z) + float(item[3]) if item.size() > 3 else atan2(road_forward.x, -road_forward.z)
		states[index].velocity_m_s = Vector2(0.0, float(item[2]))
		states[index].grounded = true
		bodies[index].global_transform = origin
		bodies[index].collision_mask = 3 if scenario.collision_enabled else 1
		bodies[index].force_update_transform()


func _road_pose(station: float, lateral: float) -> Transform3D:
	var frames: Array = table.frames
	var best: Dictionary = frames[0]
	var distance := INF
	for frame in frames:
		var d := absf(float(frame["s"]) - station)
		if d < distance:
			distance = d
			best = frame
	# The recipe stays on the flat, straight first span; exact authored
	# tangents and road axes are used rather than a second course geometry.
	var forward: Vector3 = best["forward"]
	var right: Vector3 = best["right"]
	var position: Vector3 = best["position"] + right * lateral + forward * (station - float(best["s"]))
	return Transform3D(Basis(right, Vector3.UP, -forward), position)


func _steer(index: int) -> float:
	# The authored recipe remains on the first straight. Zero steer is a
	# deterministic route command, not a fabricated route follower.
	return 0.0


func _throttle(index: int) -> float:
	return float(_scenario.throttle_schedule.get("%d:%d" % [index, tick], _scenario.throttle_schedule.get(tick, 1.0)))


func _brake(index: int) -> float:
	return float(_scenario.brake_schedule.get("%d:%d" % [index, tick], _scenario.brake_schedule.get(tick, 0.0)))


func _collect_contacts(witnesses: Array) -> void:
	var published := false
	for a in range(CAR_COUNT):
		for b in range(a + 1, CAR_COUNT):
			var pair := _pair(witnesses[a], witnesses[b])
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
	elif has_pair(witnesses):
		missing_ticks = 0
	else:
		missing_ticks += 1
		if missing_ticks >= 3:
			active_epoch = -1


func has_pair(witnesses: Array) -> bool:
	for a in range(CAR_COUNT):
		for b in range(a + 1, CAR_COUNT):
			if not _pair(witnesses[a], witnesses[b]).is_empty():
				return true
	return false


func _pair(a: Dictionary, b: Dictionary) -> Dictionary:
	if a.is_empty() or b.is_empty():
		return {}
	var na := Vector3(a.normal.x, 0.0, a.normal.z).normalized()
	var nb := Vector3(b.normal.x, 0.0, b.normal.z).normalized()
	if na == Vector3.ZERO or nb == Vector3.ZERO or na.dot(nb) > -0.98:
		return {}
	for point in [
		(Vector3(a.point) + Vector3(b.point)) * 0.5,
		a.point, b.point,
	]:
		var la: Vector3 = a.frame.affine_inverse() * point
		var lb: Vector3 = b.frame.affine_inverse() * point
		if _inside(la) and _inside(lb):
			return {"point": point, "normal": a.normal}
	return {}


func _inside(local: Vector3) -> bool:
	var half := HULL * 0.5 + Vector3.ONE * 0.06
	return absf(local.x) <= half.x and absf(local.y) <= half.y and absf(local.z) <= half.z


func _publish(pair: Dictionary, a: int, b: int) -> bool:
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
	var id := "jolt_eight.%s.contact.%d" % [_scenario.id, epoch]
	var outcome := Producer.produce(
		witness, IDS[a], IDS[b], id + ".a", id + ".b", id, tick
	)
	if outcome.is_refused():
		failure = "producer refused: " + outcome.reason
		return false
	var published := Producer.publish(outcome.events, ledger)
	for entry in published:
		if not entry.is_published():
			failure = "ledger refused: " + entry.reason
			return false
		events.append(entry.event.copy())
	contacts.append({"tick": tick, "a": a, "b": b, "contact_id": id, "epoch": epoch})
	return true


var _last_witnesses: Array = []


func run(tree: SceneTree, scenario: Scenario) -> Dictionary:
	_scenario = scenario
	place(scenario)
	for settle in range(5):
		await tree.physics_frame
	for index in range(mini(scenario.max_ticks, MAX_TICKS)):
		_last_witnesses = []
		for car in range(CAR_COUNT):
			_last_witnesses.append({})
		if not await _step_and_keep():
			break
		await tree.physics_frame
	return {
		"id": scenario.id, "pass": failure.is_empty() and (
			not events.is_empty() if scenario.expect_contact else events.is_empty()
		), "failure": failure, "ticks": tick, "steps": step_count,
		"events": _event_dicts(), "contacts": contacts.duplicate(true),
		"poses": poses.duplicate(true), "ledger_digest": ledger.content_digest(),
		"event_digest": JSON.stringify(_event_dicts()).sha256_text(),
		"pose_digest": JSON.stringify(poses).sha256_text(),
		"course_digest": course_digest, "course": course_summary, "witness_debug": witness_debug,
	}


func _step_and_keep() -> bool:
	# Wrap the existing adapter path to retain the exact result witnesses used
	# for publication; never infer or manufacture a contact record.
	var commands: Array = []
	var start_transforms: Array = []
	for index in range(CAR_COUNT):
		commands.append(DriverCommand.create(_steer(index), _throttle(index), _brake(index), 0.0))
		start_transforms.append(bodies[index].global_transform)
	var results: Array = []
	results.resize(CAR_COUNT)
	var sweep_order := range(CAR_COUNT)
	if _scenario.sweep_reverse:
		sweep_order.reverse()
	for index in sweep_order:
		# Adapter.step() commits its body transform. Restore every participant
		# to the same tick-start pose before each sweep so processing order
		# cannot change another car's collision query.
		for restore_index in range(CAR_COUNT):
			bodies[restore_index].global_transform = start_transforms[restore_index]
			bodies[restore_index].force_update_transform()
		var result: MotorBodyAdapter.Result = Adapter.step(
			bodies[index], shapes[index], states[index], commands[index], _tuning, _config
		)
		step_count += 1
		if result == null or result.status != Adapter.Status.COMMITTED:
			failure = "car %d adapter refused at tick %d: %s" % [index, tick + 1, "" if result == null else result.rejection_reason]
			return false
		states[index] = result.committed_state
		results[index] = result
		bodies[index].force_update_transform()
	# All sweeps above queried the synchronized tick-start poses. Restore each
	# committed pose only after every query, so neither participant can erase
	# the other's same-tick contact witness by moving first.
	for index in range(CAR_COUNT):
		bodies[index].global_transform = results[index].committed_transform
		bodies[index].force_update_transform()
	for index in range(CAR_COUNT):
		_last_witnesses[index] = _result_witness(results[index], index)
	tick += 1
	var wd := {"tick": tick, "ids": []}
	for w in _last_witnesses:
		wd.ids.append(int(w.get("index", -1)))
	witness_debug.append(wd)
	_collect_contacts(_last_witnesses)
	poses.append(_pose_digest_input())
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
