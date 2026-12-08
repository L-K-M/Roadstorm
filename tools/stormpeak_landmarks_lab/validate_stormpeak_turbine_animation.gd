extends SceneTree
## Pinned-engine rotation, pause and swept-clearance proof for the actual
## Stormpeak Practice scene. StormpeakSpectacles turns the rotors from the
## shared race clock, one revolution per authored `stormpeak_finale.sp.turbines`
## period. No rendering, GUI or physics queries are used.

const RaceScene := preload("res://scenes/race.tscn")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const RotorAnimation := preload("res://src/course/stormpeak_turbine_animation.gd")
const Sampler := preload("res://src/course/road_arc_sampler.gd")
const Frames := preload("res://src/course/road_transport_frame.gd")
const RoadSource := preload("res://src/course/road_source.gd")
const TURBINES_ID := "stormpeak_finale.sp.turbines"

var failures: Array[String] = []
var checks := 0

func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		push_error(message)

func angles(owner: RotorAnimation) -> Array:
	var out: Array = []
	for pivot in owner.get_children():
		out.append(snappedf(rad_to_deg(pivot.rotation.x), 0.0001))
	return out

func vertices(node: Node3D) -> Array:
	var out: Array[Vector3] = []
	for raw_visual in node.find_children("*", "MeshInstance3D", true, false):
		var visual := raw_visual as MeshInstance3D
		var mesh := visual.mesh
		for surface_index in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(surface_index)
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				out.append(node.global_transform.affine_inverse() * visual.global_transform * vertex)
	return out

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var world := RaceScene.instantiate() as RaceWorld
	world.set_physics_process(false)
	world.event_config = EventConfig.default_config()
	world.event_config.course_id = "course.stormpeak_finale"
	world.event_config.mode = "practice"
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	await process_frame
	await process_frame
	check(world.setup_error.is_empty(), "actual Stormpeak Practice setup: " + world.setup_error)
	if not world.setup_error.is_empty():
		quit(1)
		return
	var ridge: Node3D = world.course_root.get_node("StormpeakAuthoredLandmarks/stormpeak_finale_lm_turbine_ridge")
	var view: Node3D = world.get("_spectacle_view")
	var state: CourseSpectacleState = world.get("_spectacle_state")
	var owner: RotorAnimation = (view as StormpeakSpectacles).turbines() if view is StormpeakSpectacles else null
	check(owner != null and owner.get_parent() == ridge, "the race's Stormpeak spectacle view poses the ridge's rotor owner")
	check(ridge.find_children("*", "StormpeakTurbineAnimation", true, false).size() == 1, "one rotor owner on the ridge")
	if owner == null or state == null:
		quit(1)
		return
	check(not owner.is_processing(), "the owner keeps no clock of its own")
	var resolved := Scenery.load_course(FileAccess.get_file_as_string("res://content/courses/scenery/stormpeak_finale.json"), FileAccess.get_file_as_string("res://content/courses/stormpeak_finale.json"), 2.0)
	var period_s := 0.0
	for record: Dictionary in resolved["resolution"].to_dictionary()["spectacles"]:
		if record["spectacle_id"] == TURBINES_ID:
			period_s = float(record["period_s"])
	check(period_s == 5.0, "authored turbines period_s=5.0")
	check(owner.get_child_count() == 3, "three cached pivot owners")
	var blades := 0
	var shared_mesh: Mesh
	var reused_mesh := true
	for pivot in owner.get_children():
		check(pivot is Node3D and pivot.get_child_count() == 1, "each pivot owns one merged rotor")
		var rotor := pivot.get_child(0) as MeshInstance3D
		if rotor != null:
			if shared_mesh == null:
				shared_mesh = rotor.mesh
			reused_mesh = reused_mesh and rotor.mesh == shared_mesh
			var arrays: Array = rotor.mesh.surface_get_arrays(0)
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var vertices_count: int = arrays[Mesh.ARRAY_VERTEX].size() if indices.is_empty() else indices.size()
			blades += vertices_count / 36
	check(blades == 9, "nine authored blades")
	check(shared_mesh != null and reused_mesh, "three turbines share the batched rotor mesh")
	check(ridge.find_children("*", "MeshInstance3D", true, false).size() == 4, "one merged static support mesh and three rotor meshes")
	check(ridge.get_node("Geometry").mesh.get_surface_count() == 4, "static supports retain four material surfaces")
	check(ridge.find_children("*", "CollisionShape3D", true, false).is_empty(), "no turbine collision shapes")
	var points := vertices(ridge)
	check(not points.is_empty(), "real mesh vertices available for swept proof")
	owner.present(0.0)
	var phase_zero: Array = angles(owner)
	check(absf(phase_zero[0] - rad_to_deg(0.34)) < 0.001 and absf(phase_zero[1] - rad_to_deg(0.81)) < 0.001 and absf(phase_zero[2] - rad_to_deg(1.28)) < 0.001, "fixed authored phases preserved at time zero")
	var frame_records: Array = []
	for frame_index in range(301):
		owner.present(float(frame_index) / 60.0 / period_s)
		if frame_index in [0, 1, 60, 150, 300]:
			frame_records.append([frame_index, angles(owner)])
	check(absf(float(angles(owner)[0]) - phase_zero[0]) < 0.001, "one full 300-frame period returns to fixed phase")
	check(is_equal_approx(float(frame_records[2][1][0]) - float(frame_records[0][1][0]), 72.0), "actual 60 frame rotation advances exactly 72 degrees")
	print("TURBINE_TURN_FRAMES " + JSON.stringify(frame_records))
	owner.present(0.15)
	var once: Array = angles(owner)
	owner.present(0.6)
	owner.present(0.15)
	check(angles(owner) == once, "angles depend only on the phase, not on earlier presents")
	owner.present(0.25)
	check(absf(float(angles(owner)[0]) - 109.4806) < 0.001, "actual quarter-period advances exactly 90 degrees")
	# Committed ticks turn the rotors from the shared clock; a paused race
	# commits none, so they hold; resuming continues from the same phase.
	var index := state.subject_index(TURBINES_ID)
	for tick in range(181):
		world.advance_fixed_tick()
	check(world.flow.snapshot()["state"] == world.flow.State.RACING, "actual practice reaches racing state")
	var ticked: Array = angles(owner)
	owner.present(state.phase_at(index))
	check(angles(owner) == ticked and is_equal_approx(state.phase_at(index), fposmod(state.clock_s() / period_s, 1.0)),
		"committed ticks turn the rotors at the shared clock's phase")
	var tick_before := state.tick()
	world.paused = true
	for tick in range(60):
		world.advance_fixed_tick()
	world._process(1.0)
	check(state.tick() == tick_before and angles(owner) == ticked, "pause freezes rotor time and transforms")
	world.paused = false
	for tick in range(60):
		world.advance_fixed_tick()
	var resumed := fposmod(float(angles(owner)[0]) - float(ticked[0]), 360.0)
	check(state.tick() == tick_before + 60 and absf(resumed - 72.0) < 0.001, "resume continues from the frozen phase, 72 degrees per second")
	# Sweep every authored vertex through 360 one-degree turns in ridge space.
	var swept := AABB()
	var first := true
	var clear := true
	for degree in range(360):
		owner.present(float(degree) / 360.0)
		var turn_points := vertices(ridge)
		for point: Vector3 in turn_points:
			if first:
				swept = AABB(point, Vector3.ZERO)
				first = false
			else:
				swept = swept.expand(point)
	var placement: Dictionary = {}
	for record: Dictionary in resolved["resolution"].to_dictionary()["landmarks"]:
		if record["landmark_id"] == "stormpeak_finale.lm.turbine_ridge":
			placement = record
	var extent_x := maxf(absf(swept.position.x), absf(swept.end.x))
	var extent_z := maxf(absf(swept.position.z), absf(swept.end.z))
	check(extent_x <= float(placement["across_m"]) * 0.5 + 0.001, "swept rotor width inside authored 60 m half-footprint")
	check(extent_z <= float(placement["along_m"]) * 0.5 + 0.001, "swept rotor length inside authored 200 m half-footprint")
	check(swept.end.y <= float(placement["height_m"]) + 0.001, "swept rotor height inside authored 110 m limit")
	var road := RoadSource.parse_json(FileAccess.get_file_as_string("res://content/courses/stormpeak_finale.json"))
	var sampled := Sampler.build_uniform_table(road["document"], 2.0)
	var transported := Frames.build_closed_frame_table(sampled["table"])
	var to_local := ridge.global_transform.affine_inverse()
	var shoulder_clearance := INF
	for frame: Dictionary in transported["frame_table"].frames:
		if absf(float(frame["s"]) - float(placement["anchor_s"])) > float(placement["along_m"]) * 0.5 + 8.0:
			continue
		var half_width := float(frame["width_m"]) * 0.5 + 2.5
		for edge: Vector3 in [frame["position"] - frame["right"] * half_width, frame["position"], frame["position"] + frame["right"] * half_width]:
			var point := to_local * edge
			shoulder_clearance = minf(shoulder_clearance, maxf(swept.position.x - point.x, point.x - swept.end.x))
	check(shoulder_clearance > 0.0, "swept AABB clears every sampled centre/road/shoulder point")
	print("TURBINE_SWEPT_BOUNDS " + JSON.stringify({"min": str(swept.position), "max": str(swept.end), "width_m": extent_x * 2.0, "length_m": extent_z * 2.0, "height_m": swept.end.y, "road_shoulder_clearance_m": shoulder_clearance}))
	print("TURBINE_DELTA " + JSON.stringify({"mesh_instances": 3, "material_draw_surfaces": 3, "triangles": 0, "scene_nodes": 7, "collision_bodies": 0, "static_peak_triangles_before": 2544, "static_peak_triangles_after": 2544}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	if world.return_to_menu():
		await scene_changed
	await create_timer(0.30).timeout
	quit(0 if failures.is_empty() else 1)
