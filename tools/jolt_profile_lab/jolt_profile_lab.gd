extends RefCounted
## Jolt adapter profile laboratory: one world, one measured run.
##
## Measurement only; this is not RaceWorld and changes no production source.
## A run builds a fresh world (real Riviera collision at a chosen strip chunk
## size, or the committed flat HandlingLab bays as a control), places 1 or 8
## canonical hulls on a span, and steps them for a fixed number of 60 Hz ticks
## with the tick structure of the existing Jolt labs:
##
##   1. support   frame-table vertical/bank support for every car
##                (`tools/jolt_full_race_lab` `_align_ground`)
##      control   lab pure-pursuit steer and speed command
##   2. restore   every body restored to its tick-start pose before each car's
##                sweep, plus the post-sweep committed-pose install
##                (`tools/jolt_eight_car_lab` synchronized restore)
##   3. adapter   one adapter step per car: motor, sweep_cast, sweep_test,
##                commit and yaw_probe phases from the instrumented mirror
##   4. progress  post-commit route projection (station tracking)
##   5. engine    one `await physics_frame`: the engine's own Jolt step,
##                including the broadphase update for the moved bodies
##
## Frame access is the variable under test. `PER_QUERY` reads
## `FrameTable.frames` inside every projection and pose lookup, exactly as the
## existing full-race lab does; that getter returns a deep copy of every frame.
## `CACHED` reads one copy taken when the world is built. The math is
## identical, so both modes must produce the same pose digest.

const DT := 1.0 / 60.0
const HULL := Vector3(1.8, 1.0, 3.8)
const REST_CLEARANCE_M := 0.90
const MAX_CARS := 8
const MAX_TICKS := 2000
const CAR_LAYER := 2
const CAR_MASK := 3
## Car that targets a higher cruise speed in 8-car start spans.
const CONTACT_CAR_INDEX := 2
## Bits used only by the post-run query attribution. Course bodies keep layer 1.
const ATTRIBUTION_FIRST_BIT := 8
const ATTRIBUTION_REPS := 40

const RoadSource := preload("res://src/course/road_source.gd")
const ArcSampler := preload("res://src/course/road_arc_sampler.gd")
const TransportFrame := preload("res://src/course/road_transport_frame.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const Progress := preload("res://src/course/course_progress.gd")
const Adapter := preload("res://src/simulation/motor_body_adapter.gd")
const HandlingLabScene := preload("res://scenes/laboratory/handling_lab.tscn")
const HandlingData := preload("res://src/laboratory/handling_lab_data.gd")
const HandlingBuilder := preload("res://src/laboratory/handling_lab_builder.gd")
const Mirror := preload("res://tools/jolt_profile_lab/profiled_adapter.gd")

enum FrameAccess { PER_QUERY, CACHED }
enum AdapterPath { MIRROR, COMMITTED }

const PER_CAR_PHASES := [
	"support", "control", "restore", "motor", "sweep_cast", "sweep_test",
	"commit", "yaw_probe", "adapter_other", "adapter_total", "progress",
]
const PER_TICK_PHASES := ["bookkeeping", "tick_work", "engine_step", "tick_total", "contact_tick_total"]


## One prepared course source. A Riviera source holds the baked scene for one
## chunk size; the flat source holds sampled frames for the HandlingLab bays.
class Course extends RefCounted:
	var id := ""
	var kind := ""
	var chunk := 0
	var table = null
	var scene = null
	var progress = null
	var bake_ms := 0
	var spans: Dictionary = {}
	var failure := ""


## A placement span: frame source plus up to eight [station, lateral, speed]
## placements. `contact_index` names the car given a closing start speed.
class Span extends RefCounted:
	var id := ""
	var frames: Array = []
	var frame_table = null
	var total_length_m := 0.0
	var closed := false
	var placements: Array = []
	var contact_index := -1
	var description := ""


class RunSpec extends RefCounted:
	var label := ""
	var course: Course
	var span_id := ""
	var cars := 1
	var frame_access := FrameAccess.CACHED
	var adapter_path := AdapterPath.MIRROR
	var warmup_ticks := 30
	var measured_ticks := 300
	var target_speed_m_s := 14.0
	var lookahead_m := 12.0
	var steer_gain := 2.8
	var contact_target_speed_m_s := 20.0
	var attribute := false


var root: Node3D
var bodies: Array[CharacterBody3D] = []
var shapes: Array[BoxShape3D] = []
var states: Array[CarState] = []
var statics: Array[StaticBody3D] = []
var static_aabbs: Array[AABB] = []
var static_groups: Array[String] = []
var failure := ""
var _spec: RunSpec
var _span: Span
var _cached_frames: Array = []
var _expected_station: Array[float] = []
var _max_station: Array[float] = []
var _lane: Array[float] = []
var _tuning: ArcadeMotor.MotorTuning
var _config: MotorBodyAdapter.Config
var _tick := 0
var _pose_hash: HashingContext
var _phases: Mirror.Phases = Mirror.Phases.new()


# --- Course preparation -----------------------------------------------------

static func prepare_riviera(chunk: int, spacing_m: float, bend_section: String, bend_lead_m: float, row_m: float, lane_m: float, rolling_m_s: float) -> Course:
	var course := Course.new()
	course.kind = "riviera"
	course.chunk = chunk
	course.id = "riviera_c%d" % chunk
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		course.failure = "Riviera parse refused"
		return course
	var sampled: Dictionary = ArcSampler.build_uniform_table(parsed.document, spacing_m)
	if not bool(sampled.get("ok", false)):
		course.failure = "Riviera arc sampling refused"
		return course
	var built: Dictionary = TransportFrame.build_closed_frame_table(sampled.table)
	if not bool(built.get("ok", false)):
		course.failure = "Riviera frame table refused"
		return course
	course.table = built.frame_table
	var t0 := Time.get_ticks_msec()
	var baked: Dictionary = Baker.bake(course.table, {"strip": {"max_segments_per_chunk": chunk}})
	course.bake_ms = Time.get_ticks_msec() - t0
	if not bool(baked.get("ok", false)):
		course.failure = "Riviera bake refused: " + str(baked.get("error", ""))
		return course
	course.scene = baked.scene
	var progress_result := Progress.build_progress(course.table)
	if not bool(progress_result.get("ok", false)):
		course.failure = "Riviera progress refused"
		return course
	course.progress = progress_result.progress
	var frames: Array = course.table.frames
	var total := float(course.table.total_length_m)

	var start := Span.new()
	start.id = "start"
	start.frame_table = course.table
	start.frames = frames
	start.total_length_m = total
	start.closed = true
	start.contact_index = CONTACT_CAR_INDEX
	start.description = "authored CourseProgress 2x4 start grid behind the seam, from rest; with 8 cars, car 2 targets a higher speed and rear-ends car 0 in the same lane"
	for slot in course.progress.start_grid.slots:
		start.placements.append([float(slot.station_s), float(slot.lateral_m), 0.0])
	course.spans["start"] = start

	var section_start := -1.0
	for frame in frames:
		if str(frame.get("section_id", "")) == bend_section:
			section_start = float(frame.s)
			break
	if section_start < 0.0:
		course.failure = "bend section not found: " + bend_section
		return course
	var bend := Span.new()
	bend.id = "bend"
	bend.frame_table = course.table
	bend.frames = frames
	bend.total_length_m = total
	bend.closed = true
	bend.description = "2x4 rolling pack, front row %.1f m before %s (s=%.1f m)" % [bend_lead_m, bend_section, section_start]
	_append_grid(bend, section_start - bend_lead_m, row_m, lane_m, rolling_m_s)
	course.spans["bend"] = bend
	return course


static func prepare_flat(straight_bay: String, bend_bay: String, front_station_m: float, row_m: float, lane_m: float, rolling_m_s: float) -> Course:
	var course := Course.new()
	course.kind = "flat"
	course.id = "flat_bays"
	for bay in HandlingData.bays():
		var bay_id := str(bay["bay_id"])
		if bay_id != straight_bay and bay_id != bend_bay:
			continue
		var sampled: Dictionary = HandlingBuilder._sample_bay(bay)
		var frames: Array = []
		for sample in sampled["samples"]:
			var right: Vector3 = sample["right"]
			frames.append({
				"s": float(sample["s"]),
				"position": Vector3(sample["pos"]) + right * float(sample["lateral_offset"]),
				"forward": Vector3(sample["tangent"]),
				"right": right,
				"up": Vector3(sample["up"]),
				"width_m": float(sample["width"]),
			})
		var span := Span.new()
		span.id = "start" if bay_id == straight_bay else "bend"
		span.frames = frames
		span.total_length_m = float(frames[frames.size() - 1].s)
		span.closed = false
		if span.id == "start":
			span.contact_index = CONTACT_CAR_INDEX
			span.description = "HandlingLab '%s' bay, 2x4 grid from rest; with 8 cars, car 2 targets a higher speed and rear-ends car 0 in the same lane" % bay_id
			_append_grid(span, front_station_m, row_m, lane_m, 0.0)
		else:
			span.description = "HandlingLab '%s' bay, 2x4 rolling pack into the 120 m arc" % bay_id
			_append_grid(span, front_station_m, row_m, lane_m, rolling_m_s)
		course.spans[span.id] = span
	if course.spans.size() != 2:
		course.failure = "flat bays not found"
	return course


static func _append_grid(span: Span, front_station: float, row_m: float, lane_m: float, speed: float) -> void:
	for row in range(4):
		for column in range(2):
			var lateral := -lane_m if column == 0 else lane_m
			span.placements.append([front_station - row * row_m, lateral, speed])


# --- World ------------------------------------------------------------------

func setup(tree: SceneTree, spec: RunSpec) -> void:
	_spec = spec
	_span = spec.course.spans[spec.span_id]
	root = Node3D.new()
	root.name = "JoltProfileWorld"
	tree.root.add_child(root)
	if spec.course.kind == "riviera":
		var built: Dictionary = Instance.instantiate(spec.course.scene)
		if not bool(built.get("ok", false)):
			failure = "course instance refused: " + str(built.get("error", ""))
			return
		root.add_child(built["root"])
	else:
		var flat := HandlingLabScene.instantiate() as Node3D
		flat.name = "FlatHandlingLab"
		root.add_child(flat)
	_cached_frames = _span.frames
	for node in root.find_children("*", "StaticBody3D", true, false):
		var body := node as StaticBody3D
		statics.append(body)
		static_aabbs.append(_body_aabb(body))
		static_groups.append(_group_of(body))
	for index in range(spec.cars):
		var body := CharacterBody3D.new()
		body.name = "ProfileCar%d" % index
		body.motion_mode = CharacterBody3D.MOTION_MODE_FLOATING
		body.collision_layer = CAR_LAYER
		body.collision_mask = CAR_MASK
		var shape_node := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = HULL
		shape_node.shape = box
		body.add_child(shape_node)
		root.add_child(body)
		bodies.append(body)
		shapes.append(box)
		var state := CarState.new()
		state.grounded = true
		states.append(state)
	_tuning = _make_tuning()
	_config = MotorBodyAdapter.Config.new()
	_config.hull_size_m = HULL


static func _group_of(body: StaticBody3D) -> String:
	var description := str(body.get_meta(&"course_description_name", ""))
	if description.begins_with("Road/"):
		return "road"
	if not description.is_empty():
		return description.get_slice("/", 0).to_lower() + "_" + description.get_slice("/", 1).to_lower()
	var first := body.get_child(0) if body.get_child_count() > 0 else null
	if first is CollisionShape3D and (first as CollisionShape3D).shape is BoxShape3D:
		return "flat_box"
	return "flat_road"


static func _body_aabb(body: StaticBody3D) -> AABB:
	var out := AABB()
	var has := false
	var body_xform := body.global_transform
	for child in body.get_children():
		if not child is CollisionShape3D:
			continue
		var node := child as CollisionShape3D
		var local := AABB()
		if node.shape is ConcavePolygonShape3D:
			var faces := (node.shape as ConcavePolygonShape3D).get_faces()
			if faces.is_empty():
				continue
			local = AABB(faces[0], Vector3.ZERO)
			for point in faces:
				local = local.expand(point)
		elif node.shape is BoxShape3D:
			var size := (node.shape as BoxShape3D).size
			local = AABB(-size * 0.5, size)
		else:
			continue
		var world := (body_xform * node.transform) * local
		out = world if not has else out.merge(world)
		has = true
	return out


func free_world() -> void:
	if root != null and is_instance_valid(root):
		root.get_parent().remove_child(root)
		root.free()
	root = null


# --- Run --------------------------------------------------------------------

func run(tree: SceneTree) -> Dictionary:
	if not failure.is_empty():
		return {"label": _spec.label, "pass": false, "failure": failure}
	_place()
	for _settle in range(5):
		await tree.physics_frame
	var total_ticks := _spec.warmup_ticks + _spec.measured_ticks
	var per_car: Dictionary = {}
	var per_tick: Dictionary = {}
	for phase in PER_CAR_PHASES:
		per_car[phase] = []
		per_tick[phase] = []
	for phase in PER_TICK_PHASES:
		per_tick[phase] = []
	var counters := {
		"contact_car_ticks": 0, "wall_contact_car_ticks": 0, "heading_constrained_car_ticks": 0,
		"ticks_with_car_pair_aabb_overlap": 0, "substeps": 0, "yaw_probe_calls": 0,
		"broadphase_candidates_sum": 0, "broadphase_candidate_samples": 0,
		"broadphase_candidates_max": 0, "physics_frames": 0,
	}
	var start_frames := Engine.get_physics_frames()
	var started_us := Time.get_ticks_usec()
	var car_count := bodies.size()
	var row: Dictionary = {}
	for phase in PER_CAR_PHASES:
		var cells: Array = []
		cells.resize(car_count)
		row[phase] = cells
	var start_transforms: Array[Transform3D] = []
	start_transforms.resize(car_count)
	var commands: Array = []
	commands.resize(car_count)
	var results: Array = []
	results.resize(car_count)
	while _tick < total_ticks:
		for phase in PER_CAR_PHASES:
			row[phase].fill(0)
		var tick_begin := Time.get_ticks_usec()
		for index in range(car_count):
			var t0 := Time.get_ticks_usec()
			_align_ground(index)
			var t1 := Time.get_ticks_usec()
			commands[index] = _command(index)
			var t2 := Time.get_ticks_usec()
			row["support"][index] = t1 - t0
			row["control"][index] = t2 - t1
		for index in range(car_count):
			start_transforms[index] = bodies[index].global_transform
		for index in range(car_count):
			var r0 := Time.get_ticks_usec()
			for restore_index in range(car_count):
				bodies[restore_index].global_transform = start_transforms[restore_index]
				bodies[restore_index].force_update_transform()
			var r1 := Time.get_ticks_usec()
			var result: MotorBodyAdapter.Result
			if _spec.adapter_path == AdapterPath.MIRROR:
				_phases.reset()
				result = Mirror.step(bodies[index], shapes[index], states[index], commands[index], _tuning, _config, _phases)
				row["motor"][index] = _phases.motor
				row["sweep_cast"][index] = _phases.sweep_cast
				row["sweep_test"][index] = _phases.sweep_test
				row["commit"][index] = _phases.commit
				row["yaw_probe"][index] = _phases.yaw_probe
				row["adapter_other"][index] = _phases.other
				counters.substeps += _phases.substeps
				counters.yaw_probe_calls += _phases.yaw_probe_calls
			else:
				result = Adapter.step(bodies[index], shapes[index], states[index], commands[index], _tuning, _config)
			var r2 := Time.get_ticks_usec()
			if result == null or result.status != Adapter.Status.COMMITTED:
				failure = "car %d adapter refused at tick %d: %s" % [
					index, _tick + 1, "null" if result == null else result.rejection_reason]
				break
			states[index] = result.committed_state
			results[index] = result
			bodies[index].force_update_transform()
			var r3 := Time.get_ticks_usec()
			row["restore"][index] += (r1 - r0) + (r3 - r2)
			row["adapter_total"][index] = r2 - r1
		if not failure.is_empty():
			break
		for index in range(car_count):
			var i0 := Time.get_ticks_usec()
			bodies[index].global_transform = results[index].committed_transform
			bodies[index].force_update_transform()
			row["restore"][index] += Time.get_ticks_usec() - i0
		for index in range(car_count):
			var p0 := Time.get_ticks_usec()
			_update_progress(index)
			row["progress"][index] = Time.get_ticks_usec() - p0
		var b0 := Time.get_ticks_usec()
		_tick += 1
		_hash_pose()
		var b1 := Time.get_ticks_usec()
		var tick_work := b1 - tick_begin
		# Diagnostics below are outside every timed window.
		var measured := _tick > _spec.warmup_ticks
		var contact_tick := false
		if measured:
			contact_tick = _count(results, counters)
		var e0 := Time.get_ticks_usec()
		await tree.physics_frame
		var engine := Time.get_ticks_usec() - e0
		if not measured:
			continue
		for phase in PER_CAR_PHASES:
			var tick_sum := 0
			for index in range(car_count):
				var value: int = row[phase][index]
				per_car[phase].append(value)
				tick_sum += value
			per_tick[phase].append(tick_sum)
		per_tick["bookkeeping"].append(b1 - b0)
		per_tick["tick_work"].append(tick_work)
		per_tick["engine_step"].append(engine)
		per_tick["tick_total"].append(tick_work + engine)
		if contact_tick:
			# Ticks where any car's committed sweep reported a contact.
			per_tick["contact_tick_total"].append(tick_work + engine)
	counters.physics_frames = Engine.get_physics_frames() - start_frames
	var wall_us := Time.get_ticks_usec() - started_us
	var attribution: Dictionary = {}
	if failure.is_empty() and _spec.attribute:
		attribution = _attribute_queries()
	var digest: String = _pose_hash.finish().hex_encode()
	return {
		"label": _spec.label, "course": _spec.course.id, "kind": _spec.course.kind,
		"chunk": _spec.course.chunk, "span": _spec.span_id, "cars": car_count,
		"frame_access": "per_query" if _spec.frame_access == FrameAccess.PER_QUERY else "cached",
		"adapter_path": "mirror" if _spec.adapter_path == AdapterPath.MIRROR else "committed",
		"pass": failure.is_empty(), "failure": failure, "ticks": _tick,
		"warmup_ticks": _spec.warmup_ticks, "measured_ticks": per_tick["tick_total"].size(),
		"pose_digest": digest, "wall_ms": wall_us / 1000.0,
		"frame_count": _cached_frames.size(), "static_bodies": statics.size(),
		"counters": counters, "per_tick": per_tick, "per_car": per_car,
		"attribution": attribution, "span_description": _span.description,
	}


func _count(results: Array, counters: Dictionary) -> bool:
	var touching := 0
	var any_contact := false
	for index in range(results.size()):
		var result: MotorBodyAdapter.Result = results[index]
		if result.contact:
			counters.contact_car_ticks += 1
			any_contact = true
		if result.wall_contact:
			counters.wall_contact_car_ticks += 1
		if result.heading_constrained:
			counters.heading_constrained_car_ticks += 1
		var candidates := _broadphase_candidates(index, result)
		counters.broadphase_candidates_sum += candidates
		counters.broadphase_candidate_samples += 1
		counters.broadphase_candidates_max = maxi(counters.broadphase_candidates_max, candidates)
		for other in range(index + 1, results.size()):
			if _hull_aabb(bodies[index].global_transform).grow(0.05).intersects(_hull_aabb(bodies[other].global_transform)):
				touching += 1
	if touching > 0:
		counters.ticks_with_car_pair_aabb_overlap += 1
	return any_contact


## Bodies whose world AABB overlaps this car's swept hull AABB: the candidate
## set Jolt's broadphase hands to the narrow phase for this car's sweep.
func _broadphase_candidates(index: int, result: MotorBodyAdapter.Result) -> int:
	var swept := _hull_aabb(result.start_transform).merge(_hull_aabb(result.committed_transform))
	var count := 0
	for aabb in static_aabbs:
		if aabb.intersects(swept):
			count += 1
	for other in range(bodies.size()):
		if other != index and _hull_aabb(bodies[other].global_transform).intersects(swept):
			count += 1
	return count


static func _hull_aabb(xform: Transform3D) -> AABB:
	return xform * AABB(-HULL * 0.5, HULL)


# --- Placement, support and control ------------------------------------------

func _place() -> void:
	_tick = 0
	_pose_hash = HashingContext.new()
	_pose_hash.start(HashingContext.HASH_SHA256)
	_expected_station.clear()
	_max_station.clear()
	_lane.clear()
	for index in range(bodies.size()):
		var item: Array = _span.placements[index]
		var station := float(item[0])
		var lane := float(item[1])
		var speed := float(item[2])
		_lane.append(lane)
		var origin := _road_pose(station, lane)
		origin.origin += origin.basis.y * REST_CLEARANCE_M
		var road_forward: Vector3 = -origin.basis.z
		states[index].position_m = Vector2(origin.origin.x, -origin.origin.z)
		states[index].heading_rad = atan2(road_forward.x, -road_forward.z)
		states[index].velocity_m_s = states[index].forward_vector() * speed
		states[index].grounded = true
		bodies[index].global_transform = origin
		bodies[index].force_update_transform()
		_expected_station.append(station)
		_max_station.append(station)


func _frames() -> Array:
	if _spec.frame_access == FrameAccess.PER_QUERY:
		# Reproduces the existing labs: every lookup reads the FrameTable
		# property, whose getter deep-copies every frame dictionary.
		return _span.frame_table.frames
	return _cached_frames


func _align_ground(index: int) -> void:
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


func _command(index: int) -> DriverCommand:
	var speed := states[index].speed_m_s()
	var target := _spec.target_speed_m_s
	if index == _span.contact_index and bodies.size() == MAX_CARS:
		# The contact car targets a higher cruise speed, closes on the car
		# ahead in its lane and keeps bumping into it, so real car-car
		# contacts fall inside the measured window.
		target = _spec.contact_target_speed_m_s
	var throttle := 1.0 if speed < target else 0.0
	var brake := 1.0 if speed > target + 1.5 else 0.0
	return DriverCommand.create(_steer(index), throttle, brake, 0.0)


func _steer(index: int) -> float:
	var origin: Vector3 = bodies[index].global_transform.origin
	var projection := _project(origin, _expected_station[index])
	_expected_station[index] = projection.station
	var target_station: float = float(projection.station) + _spec.lookahead_m
	var target := _road_pose(target_station, _lane[index]).origin
	var delta := target - origin
	delta.y = 0.0
	if delta.length_squared() < 1e-8:
		return 0.0
	var desired := atan2(delta.x, -delta.z)
	var error := wrapf(desired - states[index].heading_rad, -PI, PI)
	return clampf(error * _spec.steer_gain, -1.0, 1.0)


func _update_progress(index: int) -> void:
	var projection := _project(bodies[index].global_transform.origin, _expected_station[index])
	_expected_station[index] = float(projection.station)
	_max_station[index] = maxf(_max_station[index], float(projection.station))


func _wrap(station: float) -> float:
	if _span.closed:
		return fposmod(station, _span.total_length_m)
	return clampf(station, 0.0, _span.total_length_m)


func _project(origin: Vector3, expected: float) -> Dictionary:
	var frames: Array = _frames()
	var best_distance := INF
	var best_station := expected
	var best_lateral := 0.0
	var count := frames.size()
	var span := _span.total_length_m
	var wrapped := _wrap(expected)
	var lo := 0
	var hi := count - 1
	while lo < hi:
		var mid := (lo + hi + 1) / 2
		if float(frames[mid].s) <= wrapped:
			lo = mid
		else:
			hi = mid - 1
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
		if _span.closed:
			station += roundf((expected - station) / span) * span
		if distance < best_distance:
			best_distance = distance
			best_station = station
			var right := (Vector3(a.right.x, 0.0, a.right.z)).normalized()
			best_lateral = (p - point).dot(right)
	return {"station": best_station, "lateral": best_lateral}


func _road_pose(station: float, lateral: float) -> Transform3D:
	var wrapped := _wrap(station)
	var frames: Array = _frames()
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


func _hash_pose() -> void:
	var sample: Array = []
	for index in range(bodies.size()):
		var p: Vector3 = bodies[index].global_transform.origin
		sample.append([p.x, p.y, p.z, states[index].velocity_m_s.x, states[index].velocity_m_s.y, states[index].heading_rad, states[index].reverse_engaged])
	_pose_hash.update((JSON.stringify(sample) + "\n").to_utf8_buffer())


# --- Post-run query attribution ----------------------------------------------

## Times each committed adapter query against one collision group at a time,
## at every car's final pose with its last committed motion. Only the query
## mask changes; course bodies keep layer 1 and gain one extra group bit, so
## the run above is unaffected (this runs after its last tick).
func _attribute_queries() -> Dictionary:
	var groups: Array[String] = []
	for group in static_groups:
		if not groups.has(group):
			groups.append(group)
	groups.sort()
	var masks := {"all": CAR_MASK}
	for g in range(groups.size()):
		masks[groups[g]] = 1 << (ATTRIBUTION_FIRST_BIT + g)
	masks["cars"] = CAR_LAYER
	for index in range(statics.size()):
		statics[index].collision_layer = 1 | int(masks[static_groups[index]])
	var probe := BoxShape3D.new()
	probe.size = HULL - Vector3.ONE * (2.0 * _config.orientation_contact_tolerance_m)
	var out := {}
	for key in masks:
		var totals := {"cast_motion": 0, "test_move": 0, "move_and_collide": 0, "intersect_shape": 0, "calls": 0}
		for index in range(bodies.size()):
			var body := bodies[index]
			var pose := body.global_transform
			var motion := Adapter.road_vector_to_world(states[index].velocity_m_s) * DT
			if motion.length() < 1e-4:
				motion = -pose.basis.z * 0.2
			body.collision_mask = int(masks[key])
			var t0 := Time.get_ticks_usec()
			for _rep in range(ATTRIBUTION_REPS):
				Adapter._cast_safe_fraction(body, shapes[index], pose, motion, _config)
			var t1 := Time.get_ticks_usec()
			for _rep in range(ATTRIBUTION_REPS):
				Adapter._test_move_travel(body, pose, motion, _config)
			var t2 := Time.get_ticks_usec()
			for _rep in range(ATTRIBUTION_REPS):
				Adapter._hull_overlaps_at(body, probe, pose.origin, states[index].heading_rad + 0.01)
			var t3 := Time.get_ticks_usec()
			for _rep in range(ATTRIBUTION_REPS):
				body.global_transform = pose
				body.move_and_collide(motion, false, 0.0, false, 8)
			var t4 := Time.get_ticks_usec()
			for _rep in range(ATTRIBUTION_REPS):
				body.global_transform = pose
			var t5 := Time.get_ticks_usec()
			body.global_transform = pose
			body.collision_mask = CAR_MASK
			totals.cast_motion += t1 - t0
			totals.test_move += t2 - t1
			totals.intersect_shape += t3 - t2
			totals.move_and_collide += maxi(0, (t4 - t3) - (t5 - t4))
			totals.calls += ATTRIBUTION_REPS
		var per_call := {}
		for name in ["cast_motion", "test_move", "move_and_collide", "intersect_shape"]:
			per_call[name + "_us"] = float(totals[name]) / float(totals.calls)
		out[key] = per_call
	for index in range(statics.size()):
		statics[index].collision_layer = 1
	return {"groups": groups, "reps_per_car": ATTRIBUTION_REPS, "per_call_us": out}


static func _make_tuning() -> ArcadeMotor.MotorTuning:
	# The existing Jolt labs' laboratory tuning (DriveLab values).
	var curve: Array = [
		ArcadeMotor.SpeedAccelerationPoint.make(0.0, 8.0),
		ArcadeMotor.SpeedAccelerationPoint.make(10.0, 6.5),
		ArcadeMotor.SpeedAccelerationPoint.make(20.0, 4.0),
		ArcadeMotor.SpeedAccelerationPoint.make(32.0, 1.2),
		ArcadeMotor.SpeedAccelerationPoint.make(45.0, 0.0),
	]
	return ArcadeMotor.MotorTuning.make(curve, 12.0, 0.0, 0.05, 0.05, 1.5, 5.0, 1.0, 0.3, 4.0, 8.0)
