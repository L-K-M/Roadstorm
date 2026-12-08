extends SceneTree
## Deterministic actual-world proof for the Alpine cable-car owner, which
## AlpineSpectacles poses from the shared race clock (one round trip per
## authored `alpine_switchback.sp.cable_cars` period).

const RaceScene := preload("res://scenes/race.tscn")
const EventConfig := preload("res://src/modes/event_config.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const Landmarks := preload("res://src/course/course_landmark_builder.gd")
const CableCar := preload("res://src/course/alpine_cable_car_animation.gd")
const CABLE_CARS_ID := "alpine_switchback.sp.cable_cars"

var checks := 0
var failures: Array[String] = []

func check(value: bool, message: String) -> void:
	checks += 1
	if not value:
		failures.append(message)
		push_error(message)

func _initialize() -> void:
	call_deferred("_run")

func _sample_signature(table: Frames.FrameTable) -> Array:
	var signature: Array = []
	for frame: Dictionary in table.frames:
		signature.append([frame["position"], frame["forward"], frame["up"], frame["right"], frame["width_m"], frame["s"]])
	return signature

func _run() -> void:
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = "course.alpine_switchback"
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "actual Alpine world: " + world.setup_error)
	if not world.setup_error.is_empty():
		quit(1)
		return
	var landmarks: Node3D = world.course_root.get_node("AlpineAuthoredLandmarks")
	var owners: Array[Node] = []
	for child: Node in landmarks.get_children():
		if child is CableCar:
			owners.append(child)
	check(owners.size() == 1, "one owner per scenic world")
	if owners.size() != 1:
		quit(1)
		return
	var owner := owners[0] as CableCar
	var view: Node3D = world.get("_spectacle_view")
	var state: CourseSpectacleState = world.get("_spectacle_state")
	check(view is AlpineSpectacles and (view as AlpineSpectacles).cable_cars() == owner, "the race's Alpine spectacle view poses this owner")
	check(not owner.is_processing(), "the owner keeps no clock of its own")
	if not view is AlpineSpectacles or state == null:
		quit(1)
		return
	var resolved := Scenery.load_course(FileAccess.get_file_as_string("res://content/courses/scenery/alpine_switchback.json"), FileAccess.get_file_as_string("res://content/courses/alpine_switchback.json"), 2.0)
	var period_s := 0.0
	for record: Dictionary in resolved["resolution"].to_dictionary()["spectacles"]:
		if record["spectacle_id"] == CABLE_CARS_ID:
			period_s = float(record["period_s"])
	check(period_s == 40.0, "authored cable-car period_s=40.0")
	check(float(owner.get_meta(&"travel_half_span_m")) == 123.8, "resolved authored span is 247.6 m")
	owner.present(0.0)
	var start := owner.cabin_positions()
	owner.present(0.25)
	var passing := owner.cabin_positions()
	check(absf(passing[0].x) < 0.001 and absf(passing[1].x) < 0.001, "cabins pass at quarter cycle")
	check(absf(passing[0].z - passing[1].z - 4.4) < 0.001, "cabins pass on separate authored cables")
	owner.present(0.5)
	var opposite := owner.cabin_positions()
	check(is_equal_approx(opposite[0].x, -start[0].x) and is_equal_approx(opposite[1].x, -start[1].x), "cabins exchange ends at half cycle")
	check(is_equal_approx(opposite[0].x, start[1].x) and is_equal_approx(opposite[1].x, start[0].x), "return cabin remains half a cycle apart")
	owner.present(1.0)
	var full := owner.cabin_positions()
	check(full[0].distance_to(start[0]) < 0.001 and full[1].distance_to(start[1]) < 0.001, "one authored cycle closes exactly")
	# Committed ticks pose the cabins from the shared clock's phase.
	var index := state.subject_index(CABLE_CARS_ID)
	for tick in range(181):
		world.advance_fixed_tick()
	check(world.flow.snapshot()["state"] == world.flow.State.RACING, "actual practice reaches racing state")
	for tick in range(120):
		world.advance_fixed_tick()
	var expected := state.phase_at(index)
	check(is_equal_approx(expected, fposmod(state.clock_s() / period_s, 1.0)), "the cable-car phase is the shared clock over the authored period")
	var ticked := owner.cabin_positions()
	owner.present(expected)
	check(owner.cabin_positions() == ticked, "committed ticks pose the cabins at the shared phase")
	var before_pause := owner.cabin_positions()
	var tick_before := state.tick()
	world.toggle_pause()
	for tick in range(300):
		world.advance_fixed_tick()
	world._process(5.0)
	check(world.paused and state.tick() == tick_before and owner.cabin_positions() == before_pause, "a paused race freezes the cabins")
	world.toggle_pause()
	for tick in range(15):
		world.advance_fixed_tick()
	check(not owner.cabin_positions() == before_pause, "resumed ticks advance cabins")

	var road := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/alpine_switchback.json"))
	var sampled := Sampler.build_uniform_table(road["document"], 2.0)
	var table: Frames.FrameTable = Frames.build_closed_frame_table(sampled["table"])["frame_table"]
	var inverse := owner.global_transform.affine_inverse()
	var min_clearance := INF
	var min_phase := 0.0
	var max_across := 0.0
	for step in range(81):
		owner.present(step * 0.5 / period_s)
		for cabin in owner.get_children():
			var box: AABB = cabin.transform * cabin.mesh.get_aabb()
			max_across = maxf(max_across, maxf(absf(box.position.x), absf(box.end.x)))
			check(box.position.y >= -29.0, "local road clearance at phase %.1f" % (step * 0.5))
			for frame: Dictionary in table.frames:
				var half_width := float(frame["width_m"]) * 0.5 + 3.0
				for side in [-1.0, 1.0]:
					var edge: Vector3 = (frame["position"] as Vector3) + (frame["right"] as Vector3) * half_width * side
					var point := inverse * edge
					if point.x >= box.position.x and point.x <= box.end.x and point.z >= box.position.z - 1.1 and point.z <= box.end.z + 1.1:
						var clearance: float = box.position.y - point.y
						if clearance < min_clearance:
							min_clearance = clearance
							min_phase = step * 0.5
	check(min_clearance >= 6.0, "actual sampled road/shoulder envelope clearance >= 6 m")
	check(max_across <= 150.0, "cabin motion stays inside authored across footprint")
	check(maxf(owner.get_child(0).position.z, owner.get_child(1).position.z) + 1.7 <= 4.0, "both cabin envelopes stay inside authored along footprint")
	var total_nodes := 0
	var meshes := 0
	var surfaces := 0
	var triangles := 0
	for node in landmarks.find_children("*", "Node3D", true, false):
		total_nodes += 1
		if node is MeshInstance3D:
			meshes += 1
			for surface_index in range(node.mesh.get_surface_count()):
				surfaces += 1
				var arrays: Array = node.mesh.surface_get_arrays(surface_index)
				var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
				triangles += (indices.size() if not indices.is_empty() else arrays[Mesh.ARRAY_VERTEX].size()) / 3
	total_nodes += 1
	check(total_nodes == 10 and meshes == 5 and surfaces == 18, "bounded scene cost: 10 nodes, 5 meshes, 18 surfaces")
	check(triangles == 2301, "same triangle bank as baseline 2301")
	check(landmarks.find_children("*", "CollisionShape3D", true, false).is_empty(), "animated cabins add no collision shapes")
	var sample_before := _sample_signature(table)
	var rebuilt := Landmarks.build(resolved["resolution"], table, resolved["recipe"].to_dictionary()["landmarks"])
	check(bool(rebuilt["ok"]), "detached canonical rebuild succeeds")
	check(_sample_signature(table) == sample_before, "canonical samples unchanged by animated rebuild")
	if bool(rebuilt["ok"]):
		rebuilt["root"].free()
	var world_bounds := AABB()
	var first_bound := true
	for node in landmarks.find_children("*", "MeshInstance3D", true, false):
		var bounds: AABB = node.global_transform * node.mesh.get_aabb()
		world_bounds = bounds if first_bound else world_bounds.merge(bounds)
		first_bound = false
	print("ALPINE_LANDMARK_WORLD_BOUNDS ", JSON.stringify({"min": str(world_bounds.position), "max": str(world_bounds.end)}))
	print("ALPINE_CABLE_CAR_COST ", JSON.stringify({"nodes_including_root": total_nodes, "mesh_instances": meshes, "surfaces": surfaces, "triangles": triangles, "process_owners": 0}))
	print("ALPINE_CABLE_CAR_BOUNDS ", JSON.stringify({"across_m": max_across, "along_envelope_m": 7.8, "cabin_along_m": 3.4, "bottom_y_m": -27.1, "top_y_m": 0.0, "travel_half_span_m": 123.8, "minimum_road_shoulder_clearance_m": min_clearance, "phase_s": min_phase}))
	world.return_to_menu()
	for frame in 120:
		await process_frame
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)
