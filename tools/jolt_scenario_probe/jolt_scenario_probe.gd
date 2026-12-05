class_name JoltScenarioProbe
extends RefCounted
## Private diagnostic only: production bridge + CourseSceneBaker + real Jolt.
## No runtime code is patched and no training is performed.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Baker := preload("res://src/course/course_scene_baker.gd")
const Instance := preload("res://src/course/course_scene_instance.gd")
const MATCH_STATION_TOLERANCE_M := 0.01
const MATCH_LATERAL_TOLERANCE_M := 0.01

var tree: SceneTree
var viewport: SubViewport
var host: Node3D
var course: Node3D
var bridge: RaceTrainingBridge
var course_summary: Dictionary = {}
var baked_frames: Array = []
var placement_awaited := false
var max_ticks := 12

static func create(p_tree: SceneTree) -> JoltScenarioProbe:
	var probe := JoltScenarioProbe.new()
	probe.tree = p_tree
	return probe

func setup() -> Dictionary:
	if bridge != null or host != null or viewport != null:
		return {"ok": false, "error": "setup_requires_empty_host"}
	var made: Dictionary = Fixture.make_bridge(1000.0, {"countdown_seconds": 0.0,
		"max_ticks": 36000, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0})
	if not bool(made.get("ok", false)):
		return made
	bridge = made["bridge"]
	var reset: Dictionary = bridge.reset(2202)
	if not bool(reset.get("ok", false)):
		return reset
	# Bake the same committed Riviera geometry used by the full-host labs.
	var RoadSource := preload("res://src/course/road_source.gd")
	var RoadSampler := preload("res://src/course/road_arc_sampler.gd")
	var RoadFrames := preload("res://src/course/road_transport_frame.gd")
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not bool(parsed.get("ok", false)):
		return parsed
	var sampled: Dictionary = RoadSampler.build_uniform_table(parsed["document"], 2.0)
	if not bool(sampled.get("ok", false)):
		return sampled
	var framed: Dictionary = RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(framed.get("ok", false)):
		return framed
	var baked: Dictionary = Baker.bake(framed["frame_table"], {"strip": {"max_segments_per_chunk": 1024}})
	if not bool(baked.get("ok", false)):
		return baked
	baked_frames = framed["frame_table"].frames
	var built: Dictionary = Instance.instantiate(baked["scene"])
	if not bool(built.get("ok", false)):
		return built
	course_summary = built["summary"]
	viewport = SubViewport.new()
	viewport.name = "JoltScenarioProbeViewport"
	viewport.world_3d = World3D.new()
	viewport.own_world_3d = true
	tree.root.add_child(viewport)
	host = Node3D.new()
	host.name = "JoltScenarioProbeWorld"
	host.set_physics_process(false)
	host.set_process(false)
	viewport.add_child(host)
	course = built["root"]
	host.add_child(course)
	for body in course.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1
	var attached: Dictionary = bridge.simulation.attach_jolt_backend(host.get_world_3d())
	if not bool(attached.get("ok", false)):
		return attached
	var backend := bridge.simulation.jolt_backend
	backend.install_bodies(host)
	await tree.process_frame
	await tree.physics_frame
	await tree.physics_frame
	placement_awaited = true
	if not backend.setup_error.is_empty():
		return {"ok": false, "error": "deferred_placement:" + backend.setup_error}
	if backend.bodies.size() != 8:
		return {"ok": false, "error": "expected eight real production bodies"}
	return {"ok": true, "body_count": backend.bodies.size()}

static func all_bodies_moved_over_1mm(movements: Dictionary, before_bodies: Dictionary, after_bodies: Dictionary) -> bool:
	if movements.size() != 8 or before_bodies.size() != 8 or after_bodies.size() != 8:
		return false
	for id in movements:
		if not before_bodies.has(id) or not after_bodies.has(id):
			return false
		if not float(movements[id]) > 0.001:
			return false
	return true

func geometry_summary() -> Dictionary:
	# Quantify, rather than hide, the fixture/bake mismatch. Interpolate the
	# complete 2 m baked polyline at each 4 m logical station (0..1000 m).
	var max_center_delta := 0.0
	var max_heading_delta := 0.0
	var max_width_delta := 0.0
	var compared := 0
	var segment := 0
	for station in range(0, 1001, 4):
		var logical_sample: CourseProgress.ProgressSample = bridge.simulation.progress.progress_sample(station / 4)
		while segment + 1 < baked_frames.size() - 1 and float(baked_frames[segment + 1]["s"]) < float(station):
			segment += 1
		var a: Dictionary = baked_frames[segment]
		var b: Dictionary = baked_frames[segment + 1]
		var span := float(b["s"]) - float(a["s"])
		var t := clampf((float(station) - float(a["s"])) / span, 0.0, 1.0)
		var baked_position: Vector3 = (a["position"] as Vector3).lerp(b["position"], t)
		var baked_forward: Vector3 = ((a["forward"] as Vector3).lerp(b["forward"], t)).normalized()
		var logical_position: Vector3 = logical_sample.position
		var logical_forward: Vector3 = logical_sample.forward
		max_center_delta = maxf(max_center_delta, logical_position.distance_to(baked_position))
		max_heading_delta = maxf(max_heading_delta, rad_to_deg(acos(clampf(logical_forward.dot(baked_forward), -1.0, 1.0))))
		max_width_delta = maxf(max_width_delta, absf(logical_sample.width_m - lerpf(float(a["width_m"]), float(b["width_m"]), t)))
		compared += 1
	return {"logical_course": "open 1000 m slice of 4 m Riviera samples",
		"collision_course": "complete closed Riviera, 2 m samples",
		"logical_frame_count": bridge.simulation.progress.progress_sample_count, "baked_frame_count": baked_frames.size(),
		"baked_total_length_m": float(baked_frames.back()["s"]), "logical_stations_compared": compared,
		"max_centerline_delta_m": max_center_delta, "max_heading_delta_deg": max_heading_delta,
		"max_width_delta_m": max_width_delta,
		"matching_geometry_claimed": false,
		"limitation": "4 m sampled logical progress is not the complete 2 m sampled collision geometry; measurements are local lab diagnostics"}

func logical_requested() -> Dictionary:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	return {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m,
		"logical_position_m": [runtime.car.position_m.x, runtime.car.position_m.y]}

func body_pose(id: String) -> Dictionary:
	var backend := bridge.simulation.jolt_backend
	var item := backend.body_for(id)
	if item == null or not is_instance_valid(item.body):
		return {"ok": false, "error": "missing body " + id}
	var transform: Transform3D = item.body.global_transform
	var projection := backend.route.project(float(bridge.simulation.cars[id].station_m), transform.origin)
	return {"ok": projection.status == RaceRouteMotion.Status.OK and projection.error.is_empty(),
		"error": projection.error, "station_m": projection.station_s, "lateral_m": projection.lateral_m,
		"height_m": projection.height_m, "world_origin_m": [transform.origin.x, transform.origin.y, transform.origin.z],
		"safe_anchor_matches_body": item.last_safe_transform == transform}

func actual_place(id: String) -> String:
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
	return bridge.simulation.jolt_backend.place_on_route(id, runtime.station_m, runtime.lateral_m)

func snapshot() -> Dictionary:
	var backend := bridge.simulation.jolt_backend
	var bodies := {}
	for raw_id in backend.bodies:
		var id := str(raw_id)
		var pose: Transform3D = backend.body_for(id).body.global_transform
		bodies[id] = [pose.basis.x.x, pose.basis.x.y, pose.basis.x.z,
			pose.basis.y.x, pose.basis.y.y, pose.basis.y.z,
			pose.basis.z.x, pose.basis.z.y, pose.basis.z.z,
			pose.origin.x, pose.origin.y, pose.origin.z]
	return {"state_digest": bridge.state_digest(), "logical_ticks": bridge.simulation._logical_ticks(),
		"race_ticks": bridge.simulation.state.race_ticks, "bodies": bodies}

func step() -> Dictionary:
	var before := snapshot()
	var result: Dictionary = bridge.step([0.0, 1.0, -1.0, -1.0])
	var after := snapshot()
	var backend := bridge.simulation.jolt_backend
	var movements := {}
	for id in before.bodies:
		var a: Array = before.bodies[id]
		var b: Array = after.bodies[id]
		movements[id] = Vector3(b[9] - a[9], b[10] - a[10], b[11] - a[11]).length()
	var all_moved := all_bodies_moved_over_1mm(movements, before.bodies, after.bodies)
	return {"ok": bool(result.get("ok", false)), "error": str(result.get("detail", result.get("error", ""))),
		"consumed_ticks": int(result.get("consumed_ticks", -1)), "before": before, "after": after,
		"movement_m": movements,
		"all_eight_moved_over_1mm": all_moved,
		"backend_last_tick": -1 if backend.last_result == null else int(backend.last_result.tick_index),
		"simulation_diagnostic": bridge.simulation.diagnostic}

func release() -> void:
	if bridge != null and bridge.simulation != null and bridge.simulation.jolt_backend != null:
		bridge.simulation.jolt_backend.shutdown()
	bridge = null
	if is_instance_valid(course):
		course.free()
	course = null
	if is_instance_valid(host):
		host.free()
	host = null
	if is_instance_valid(viewport):
		viewport.free()
	viewport = null
