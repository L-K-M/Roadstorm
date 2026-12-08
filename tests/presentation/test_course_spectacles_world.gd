extends SceneTree
## ci-timeout: 300
## RaceWorld-level checks of every course's spectacle view (J59 part 2),
## through the real race scene and committed simulation ticks:
## - all six courses: RaceWorld holds one course-agnostic view
##   (`_spectacle_view` declared as CourseSpectacleView) of the course's own
##   class, under the course root, with no collision; engine physics
##   interpolation is off for every piece of geometry the view poses, its own
##   and the landmark parts it drives (left on, Riviera's flags made Godot
##   report "MultiMesh interpolation is being triggered from outside physics
##   process"); presenting again for another camera changes nothing;
## - continuous subjects follow the shared race clock and nothing else: the
##   Alpine cable cars, the Stormpeak rotors and the Metro ship are posed from
##   the state's phase, a frame between ticks from the phase at the render
##   offset, and a paused race freezes them;
## - the Metro ship's whole footprint, raked bow included, stays in
##   CourseHorizon's harbour water, deep enough for its draught, and at least
##   MetroSpectacles.DOCK_CLEARANCE_M from every docks mesh, all the way round
##   its loop; the same docks check rejects round 1's loop, whose last turn
##   put the bow into the quay;
## - Riviera's enlarged sailboats stay over CourseHorizon's sea, with water
##   under their keels, all the way round the regatta loop;
## - Canyon: the human's crossing of the trigger starts the freight train on
##   that tick; it runs along the bridge track at least the authored clearance
##   over the road and is hidden again after the run;
## - Emerald: the human's entry engages the helicopter, which then flies over
##   the road ahead of that car, at least the authored clearance up, inside
##   the spectacle range, and holds when the car leaves the range.
## Views are reached by name (RaceWorld fields, view methods), never by class,
## so the test also runs on a tree without them and reports what is missing.
## Pass `--intentional-failure` to add one failing check; the run must then
## exit 1. Ticks go through `_step`, which lets an engine frame pass after at
## most `Engine.max_physics_steps_per_frame` ticks (see
## tests/presentation/test_riviera_spectacles_world.gd for why).

const RaceScene := preload("res://scenes/race.tscn")
const EventConfig := preload("res://src/modes/event_config.gd")
const Scenery := preload("res://src/course/course_scenery_source.gd")
const VIEW_CLASSES := {
	"course.riviera_run": "RivieraSpectacles",
	"course.alpine_switchback": "AlpineSpectacles",
	"course.canyon_voltage": "CanyonSpectacles",
	"course.emerald_rally": "EmeraldSpectacles",
	"course.metro_sunset": "MetroSpectacles",
	"course.stormpeak_finale": "StormpeakSpectacles",
}
const CABLE_CARS := "alpine_switchback.sp.cable_cars"
const STORMPEAK_TURBINES := "stormpeak_finale.sp.turbines"
const SHIP := "metro_sunset.sp.cargo_ship"
const TRAIN := "canyon_voltage.sp.freight_train"
const HELICOPTER := "emerald_rally.sp.helicopter"
const GRID_TICKS := 181
const MAX_TICKS := 4000
## Ticks committed before the clock checks, and paused steps tried after.
const CLOCK_TICKS := 90
const PAUSED_STEPS := 30
## Hull footprints are the convex outline of the vessel's mesh, sampled
## along its edges at most this far apart for the water checks and for the
## docks check; the margin is kept between the keel and any land under it.
const WATER_SAMPLE_SPACING_M := 4.0
const DOCK_SAMPLE_SPACING_M := 1.0
const SEABED_MARGIN_M := 0.3
## CourseHorizon's sea mesh is flat at its level to within float rounding.
const SEA_TOLERANCE_M := 0.01
## Poses sampled per lap of the Metro loop and of the Riviera regatta.
const SHIP_SAMPLES := 180
const BOAT_SAMPLES := 72
const DOCKS := "metro_sunset.lm.container_cranes"
## Round 1's Metro loop (inner leg ends and lane spacing, docks-local): its
## last turn swung the bow into the quay, so the docks check must reject it.
const ROUND1_LEG_START := Vector3(-34.0, 0.0, -27.0)
const ROUND1_LEG_END := Vector3(-79.0, 0.0, -197.0)
const ROUND1_LANE_SPACING_M := 100.0
## Cell of the terrain height index; a triangle spanning more cells than
## GRID_MAX_CELLS is tested for every lookup instead.
const GRID_CELL_M := 25.0
const GRID_MAX_CELLS := 64
## The helicopter's frame table and the simulation's route samples are two
## tables of the same centreline; this is far inside the road's half width.
const HELICOPTER_ROAD_TOLERANCE_M := 2.0
const MIN_CHECKS := 90

var _checks := 0
var _steps := 0
var _failures: Array[String] = []
var _summary := {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var intentional := false
	for argument in OS.get_cmdline_user_args():
		if argument == "--intentional-failure":
			intentional = true
		else:
			printerr("unknown course spectacles world test argument: " + argument)
			quit(2)
			return
	var started := Time.get_ticks_msec()
	_check(get_root().get_tree().is_physics_interpolation_enabled(),
		"project physics interpolation is on, so the interpolation checks mean something")
	for course_id: String in VIEW_CLASSES:
		await _check_course(course_id)
	if intentional:
		_check(false, "deliberate failure probe")
	_summary["elapsed_ms"] = Time.get_ticks_msec() - started
	var passed := _failures.is_empty() and _checks >= MIN_CHECKS
	print("COURSE_SPECTACLES_WORLD_TEST ", JSON.stringify({"pass": passed, "checks": _checks, "min_checks": MIN_CHECKS,
		"failed": _failures.size(), "failures": _failures, "summary": _summary}))
	AppQuit.request(self, 0 if passed else 1)


## Structure, interpolation and clock checks shared by every course.
func _check_course(p_course_id: String) -> void:
	_phase(p_course_id)
	var race := await _open(p_course_id)
	if race == null:
		return
	var view: Node3D = race.get("_spectacle_view")
	var state: Object = race.get("_spectacle_state")
	var expected: String = VIEW_CLASSES[p_course_id]
	_check(_declared_class(race, "_spectacle_view") == "CourseSpectacleView",
		"%s: RaceWorld declares its view as CourseSpectacleView, not %s" % [p_course_id, _declared_class(race, "_spectacle_view")])
	_check(view != null and state != null, "%s: the race has a spectacle state and view" % p_course_id)
	if view == null or state == null:
		await _close(race)
		return
	_check(_class_of(view) == expected and view.get_parent() == race.course_root,
		"%s: the view is a %s under the course root (%s)" % [p_course_id, expected, _class_of(view)])
	var views := 0
	for node in race.find_children("*", "Node3D", true, false):
		if VIEW_CLASSES.values().has(_class_of(node)):
			views += 1
	_check(views == 1, "%s: one spectacle view in the race (%d)" % [p_course_id, views])
	var driven: Array = view.call("driven_nodes") if view.has_method("driven_nodes") else []
	var posed: Array[Node] = [view]
	posed.append_array(driven)
	var collision := 0
	var interpolated: Array[String] = []
	for root_node: Node in posed:
		collision += root_node.find_children("*", "CollisionObject3D", true, false).size()
		var geometry: Array[Node] = root_node.find_children("*", "GeometryInstance3D", true, false)
		if root_node is GeometryInstance3D:
			geometry.append(root_node)
		for node in geometry:
			if node.is_physics_interpolated_and_enabled():
				interpolated.append(str(view.get_path_to(node)) if view.is_ancestor_of(node) else str(node.name))
	_check(collision == 0, "%s: the spectacles own no collision" % p_course_id)
	_check(interpolated.is_empty(), "%s: no posed geometry is engine-interpolated %s" % [p_course_id, str(interpolated)])
	var summary: Dictionary = view.get_meta(&"course_spectacle_summary", view.get_meta(&"riviera_spectacle_summary", {}))
	_check((summary.get("spectacles", []) as Array).size() == (state.call("subject_ids") as Array).size(),
		"%s: one visual per spectacle subject" % p_course_id)
	for _tick in range(GRID_TICKS + CLOCK_TICKS):
		await _step(race)
	var before := _poses(view)
	view.call("present", 0.0)
	_check(_poses(view) == before, "%s: presenting again for another camera changes nothing" % p_course_id)
	match p_course_id:
		"course.alpine_switchback":
			_check_cable_cars(race, view, state)
		"course.stormpeak_finale":
			_check_stormpeak_rotors(race, view, state)
		"course.metro_sunset":
			_check_ship(race, view, state)
		"course.riviera_run":
			_check_sailboats(race, view)
		"course.canyon_voltage":
			var rotors: Variant = view.call("rotors") if view.has_method("rotors") else null
			_check(rotors is MultiMeshInstance3D and driven.has(rotors) and (rotors as MultiMeshInstance3D).multimesh.instance_count == 10,
				"canyon: the view turns the landmark's ten rotors")
	await _check_pause(race, view, state, p_course_id)
	# The run so far left the human on the grid, so the zone checks start
	# from a car that has not yet reached any trigger.
	if p_course_id == "course.canyon_voltage":
		await _check_train(race, view, state)
	elif p_course_id == "course.emerald_rally":
		await _check_helicopter(race, view, state)
	await _close(race)


## Cabins sit where the shared phase puts them, and a frame between ticks
## uses the phase at the render offset.
func _check_cable_cars(_p_race: RaceWorld, p_view: Node3D, p_state: Object) -> void:
	var cars: Node3D = p_view.call("cable_cars") if p_view.has_method("cable_cars") else null
	_check(cars != null and (p_view.call("driven_nodes") as Array).has(cars), "alpine: the view drives the landmark's cable cars")
	if cars == null:
		return
	var index: int = p_state.call("subject_index", CABLE_CARS)
	var half := float(cars.get_meta(&"travel_half_span_m"))
	var phase: float = p_state.call("phase_at", index, 0.0)
	_check(_cabins_match(cars, phase, half), "alpine: cabins follow the cable-car phase %.4f" % phase)
	var offset := -0.5 / float(p_state.call("tick_rate_hz"))
	p_view.call("present", offset)
	_check(_cabins_match(cars, p_state.call("phase_at", index, offset), half), "alpine: a frame between ticks uses the render offset")
	p_view.call("present", 0.0)
	_summary["alpine_cabins"] = str(cars.call("cabin_positions"))


static func _cabins_match(p_cars: Node3D, p_phase: float, p_half: float) -> bool:
	var positions: Array = p_cars.call("cabin_positions")
	for index in range(positions.size()):
		var expected := -cos(fposmod(p_phase + float(index) * 0.5, 1.0) * TAU) * p_half
		if absf((positions[index] as Vector3).x - expected) > 0.001:
			return false
	return positions.size() == 2


func _check_stormpeak_rotors(_p_race: RaceWorld, p_view: Node3D, p_state: Object) -> void:
	var turbines: Node3D = p_view.call("turbines") if p_view.has_method("turbines") else null
	_check(turbines != null and (p_view.call("driven_nodes") as Array).has(turbines) and turbines.get_child_count() == 3,
		"stormpeak: the view drives the landmark's three rotors")
	if turbines == null:
		return
	var phase: float = p_state.call("phase_at", p_state.call("subject_index", STORMPEAK_TURBINES), 0.0)
	var fixed := [0.34, 0.81, 1.28]
	var matched := true
	for index in range(turbines.get_child_count()):
		var expected := fposmod(rad_to_deg(fixed[index]) + 360.0 * phase, 360.0)
		var angle := fposmod((turbines.get_child(index) as Node3D).rotation_degrees.x, 360.0)
		matched = matched and absf(angle - expected) < 0.01
	_check(matched, "stormpeak: rotors turn one revolution per authored period at phase %.4f" % phase)


## The ship sits on its loop at the shared phase and floats at the horizon's
## sea level. All the way round, its whole footprint stays over that sea with
## more than its draught of water under it, and at least DOCK_CLEARANCE_M
## from the bounding box of every docks mesh; the docks check rejects round
## 1's loop.
func _check_ship(p_race: RaceWorld, p_view: Node3D, p_state: Object) -> void:
	var ship: MeshInstance3D = p_view.call("ship_node") if p_view.has_method("ship_node") else null
	_check(ship != null, "metro: the view has a cargo ship")
	if ship == null:
		return
	var phase: float = p_state.call("phase_at", p_state.call("subject_index", SHIP), 0.0)
	var pose: Dictionary = p_view.call("loop_pose", phase)
	_check(ship.global_position.is_equal_approx(pose["position"]), "metro: the ship sits on its loop at phase %.4f" % phase)
	var water := _horizon_water(p_race)
	var waterline: float = p_view.call("waterline_y")
	_check(bool(water["ok"]) and is_equal_approx(waterline, float(water["level"])),
		"metro: the ship floats at the harbour's sea level (%.3f, %.3f)" % [waterline, float(water["level"])])
	var summary: Dictionary = (p_view.get_meta(&"course_spectacle_summary", {}).get("spectacles", [{}]) as Array)[0]
	var draught := float(summary.get("draught_m", 0.0))
	_check(draught > 0.0, "metro: the ship reports its draught")
	var outline := _outline(ship.mesh)
	var reach := 0.0
	for point in outline:
		reach = maxf(reach, absf(point.y))
	_check(reach > 45.0, "metro: the footprint includes the raked bow (%.1f m from the origin)" % reach)
	var poses: Array[Dictionary] = []
	for step in range(SHIP_SAMPLES):
		poses.append(p_view.call("loop_pose", float(step) / float(SHIP_SAMPLES)))
	if bool(water["ok"]):
		var level := float(water["level"])
		var dry: Array[String] = []
		var shallowest := INF
		for index in range(poses.size()):
			for point in _outline_points(outline, poses[index]["position"], poses[index]["heading"], WATER_SAMPLE_SPACING_M):
				var ground := _grid_height(water["land"], point)
				shallowest = minf(shallowest, level - ground)
				if absf(_grid_height(water["sea"], point) - level) > SEA_TOLERANCE_M or ground > level - draught - SEABED_MARGIN_M:
					dry.append("%d/%d (%.0f, %.0f)" % [index, SHIP_SAMPLES, point.x, point.z])
		_summary["metro_ship_shallowest_m"] = snappedf(shallowest, 0.01) if is_finite(shallowest) else "no land under the hull"
		_check(dry.is_empty(), "metro: the whole hull stays over the harbour sea with %.1f m under it all the way round %s"
			% [draught + SEABED_MARGIN_M, str(dry.slice(0, 6))])
	var docks := _group(p_race, DOCKS)
	var constants: Dictionary = p_view.get_script().get_script_constant_map()
	if docks == null or not constants.has("DOCK_CLEARANCE_M"):
		_check(false, "metro: the docks and the view's dock clearance exist")
		return
	var mapped := true
	for step in range(0, SHIP_SAMPLES, 15):
		var local: Dictionary = p_view.call("loop_local_pose", constants["LEG_START"], constants["LEG_END"],
			constants["LANE_SPACING_M"], float(step) / float(SHIP_SAMPLES))
		var expected := _docks_pose(docks, local, waterline)
		mapped = mapped and (expected["position"] as Vector3).is_equal_approx(poses[step]["position"]) \
			and (expected["heading"] as Vector3).is_equal_approx(poses[step]["heading"])
	_check(mapped, "metro: the loop is the view's docks-local loop mapped through the docks transform")
	var margin := float(constants["DOCK_CLEARANCE_M"])
	var clearance := _dock_clearance(docks, outline, poses)
	_check(float(clearance["least"]) >= margin, "metro: the hull keeps %.0f m from every docks mesh all the way round (least %.2f m at %s)"
		% [margin, float(clearance["least"]), clearance["at"]])
	var round1: Array[Dictionary] = []
	for step in range(SHIP_SAMPLES):
		round1.append(_docks_pose(docks, p_view.call("loop_local_pose", ROUND1_LEG_START, ROUND1_LEG_END,
			ROUND1_LANE_SPACING_M, float(step) / float(SHIP_SAMPLES)), waterline))
	var rejected := _dock_clearance(docks, outline, round1)
	_check(float(rejected["least"]) < 0.0, "metro: the docks check rejects round 1's loop (least %.2f m at %s)"
		% [float(rejected["least"]), rejected["at"]])
	_summary["metro_dock_clearance_m"] = snappedf(float(clearance["least"]), 0.01)
	_summary["metro_round1_dock_clearance_m"] = snappedf(float(rejected["least"]), 0.01)


## Riviera: every sailboat's whole footprint, at its scale and heel, stays
## over CourseHorizon's sea with water under its keel all the way round the
## regatta loop. Poses come from the view's own presenting at each phase.
func _check_sailboats(p_race: RaceWorld, p_view: Node3D) -> void:
	var boats: Array = p_view.call("sailboat_nodes") if p_view.has_method("sailboat_nodes") else []
	var water := _horizon_water(p_race)
	_check(not boats.is_empty() and bool(water["ok"]), "riviera: the view has sailboats and the course a sea")
	if boats.is_empty() or not bool(water["ok"]):
		return
	var level := float(water["level"])
	var dry: Array[String] = []
	var shallowest := INF
	for step in range(BOAT_SAMPLES):
		p_view.call("_present_sailboats", float(step) / float(BOAT_SAMPLES))
		for boat: MeshInstance3D in boats:
			var keel_y := boat.mesh.get_aabb().position.y
			var to_world := boat.global_transform
			var keel := (to_world * Vector3(0.0, keel_y, 0.0)).y
			var outline := _outline(boat.mesh)
			for index in range(outline.size()):
				var a := outline[index]
				var b := outline[(index + 1) % outline.size()]
				var count := maxi(1, ceili(a.distance_to(b) * boat.scale.x / WATER_SAMPLE_SPACING_M))
				for part in range(count):
					var at := a.lerp(b, float(part) / float(count))
					var point := to_world * Vector3(at.x, keel_y, at.y)
					var ground := _grid_height(water["land"], point)
					shallowest = minf(shallowest, level - ground)
					if absf(_grid_height(water["sea"], point) - level) > SEA_TOLERANCE_M or ground > keel - SEABED_MARGIN_M:
						dry.append("%s %d/%d (%.0f, %.0f)" % [boat.name, step, BOAT_SAMPLES, point.x, point.z])
	p_view.call("present", 0.0)
	_summary["riviera_boat_scale"] = (boats[0] as Node3D).scale.x
	_summary["riviera_boat_shallowest_m"] = snappedf(shallowest, 0.01) if is_finite(shallowest) else "no land under the boats"
	_check(dry.is_empty(), "riviera: the sailboats stay over the sea with water under their keels all the way round %s"
		% str(dry.slice(0, 6)))


## A paused race commits no ticks, so every posed node keeps its pose
## through steps and rendered frames; resuming moves them again.
func _check_pause(p_race: RaceWorld, p_view: Node3D, p_state: Object, p_course_id: String) -> void:
	var tick: int = p_state.call("tick")
	var before := _poses(p_view)
	p_race.toggle_pause()
	for _step_index in range(PAUSED_STEPS):
		await _step(p_race)
	p_race._process(0.25)
	_check(p_race.paused and int(p_state.call("tick")) == tick and _poses(p_view) == before,
		"%s: a paused race freezes the spectacles" % p_course_id)
	p_race.toggle_pause()
	for _step_index in range(PAUSED_STEPS):
		await _step(p_race)
	_check(int(p_state.call("tick")) == tick + PAUSED_STEPS, "%s: resuming advances the shared clock again" % p_course_id)
	if p_course_id in ["course.alpine_switchback", "course.stormpeak_finale", "course.metro_sunset"]:
		_check(_poses(p_view) != before, "%s: resumed continuous spectacles move on" % p_course_id)


## Canyon: the human's trigger crossing starts the train; it crosses the
## bridge track over the road and hides after the run.
func _check_train(race: RaceWorld, view: Node3D, state: Object) -> void:
	_phase("canyon train")
	if not view.has_method("locomotive"):
		_check(false, "canyon: the view has a freight train")
		return
	var index: int = state.call("subject_index", TRAIN)
	var trigger := _resolved(race, TRAIN)
	var locomotive: Node3D = view.call("locomotive")
	race.set_lab_driver(true)
	_check(not locomotive.visible, "canyon: the train is hidden before any run")
	var crossing := -1
	var guard := 0
	while guard < MAX_TICKS and int(state.call("run_index", index)) == 0 and _progress(race) < float(trigger["trigger_to_s"]) + 20.0:
		var before := _progress(race)
		await _step(race)
		if crossing < 0 and before < float(trigger["trigger_from_s"]) and _progress(race) >= float(trigger["trigger_from_s"]):
			crossing = state.call("tick")
		guard += 1
	var starts := _events(state, TRAIN, "start")
	_check(starts.size() == 1 and starts[0]["participant_id"] == race.HUMAN_ID and int(starts[0]["tick"]) == crossing,
		"canyon: the human's crossing starts the train on that tick (%s, %d)" % [str(starts), crossing])
	var bridge := _group(race, "canyon_voltage.lm.rail_bridge")
	var anchor := _resolved_landmark(race, "canyon_voltage.lm.rail_bridge")
	var road_y: float = float(race.simulation._route_pose_at(float(anchor.get("anchor_s", 0.0)))["height_m"])
	var track: Dictionary = bridge.get_meta(&"freight_track", {}) if bridge != null else {}
	var track_half := float(track.get("half_length", 0.0))
	var lowest := INF
	var seen := 0
	var off_track := 0
	var duration := int(round(float(state.call("run_duration_s", index)) * float(state.call("tick_rate_hz"))))
	for tick in range(duration + 30):
		await _step(race)
		if locomotive.visible and bridge != null:
			seen += 1
			lowest = minf(lowest, locomotive.global_position.y - road_y)
			var local := bridge.global_transform.affine_inverse() * locomotive.global_position
			if absf(local.x) > track_half or absf(local.z) > 0.01:
				off_track += 1
	_check(seen > 0 and off_track == 0, "canyon: the locomotive runs along the bridge track (%d ticks seen, %d off it)" % [seen, off_track])
	_check(lowest >= float(trigger["clearance_m"]), "canyon: the train stays %.1f m over the road, at least the %s m clearance" % [lowest, str(trigger["clearance_m"])])
	_check(not locomotive.visible and not bool(state.call("sample", TRAIN)["running"]), "canyon: the train is hidden again after its run")
	_summary["canyon_train_start_tick"] = crossing
	_summary["canyon_train_lowest_over_road_m"] = snappedf(lowest, 0.01)


## Emerald: the human's entry engages the helicopter; it then leads that car
## over the road inside the range and holds when the car leaves it.
func _check_helicopter(race: RaceWorld, view: Node3D, state: Object) -> void:
	_phase("emerald helicopter")
	if not view.has_method("helicopter_node"):
		_check(false, "emerald: the view has a helicopter")
		return
	var record := _resolved(race, HELICOPTER)
	var helicopter: Node3D = view.call("helicopter_node")
	_check(not helicopter.visible, "emerald: the helicopter is hidden while idle")
	race.set_lab_driver(true)
	var guard := 0
	while guard < MAX_TICKS and not bool(state.call("sample", HELICOPTER)["engaged"]):
		await _step(race)
		guard += 1
	var engages := _events(state, HELICOPTER, "engage")
	_check(engages.size() == 1 and engages[0]["participant_id"] == race.HUMAN_ID, "emerald: the human's entry engages the helicopter (%s)" % str(engages))
	await _step(race)
	_check(helicopter.visible, "emerald: the helicopter appears once engaged")
	# After it has flown in, it leads the car over the road.
	var leads := 0
	var behind := 0
	var off_road := 0
	var lowest := INF
	guard = 0
	while guard < MAX_TICKS and _progress(race) < float(record["to_s"]) + 30.0:
		await _step(race)
		guard += 1
		var follow: Dictionary = view.call("follow_state")
		if float(follow["presence"]) < 1.0:
			continue
		var station := float(follow["station_m"])
		var road: Dictionary = race.simulation._route_pose_at(station)
		var plan: Vector2 = road["position"]
		var over := Vector2(helicopter.global_position.x, -helicopter.global_position.z)
		lowest = minf(lowest, helicopter.global_position.y - float(road["height_m"]))
		off_road += 1 if over.distance_to(plan) > HELICOPTER_ROAD_TOLERANCE_M else 0
		if station < float(record["from_s"]) - 0.01 or station > float(record["to_s"]) + 0.01:
			off_road += 1
		if _progress(race) <= float(record["to_s"]):
			leads += 1
			behind += 1 if station < _progress(race) else 0
	_check(leads > 0 and behind == 0, "emerald: the helicopter stays ahead of the car it tracks (%d samples, %d behind)" % [leads, behind])
	_check(off_road == 0, "emerald: it flies over the road inside the spectacle range")
	_check(lowest >= float(record["clearance_m"]), "emerald: it keeps at least the %s m clearance (%.1f m)" % [str(record["clearance_m"]), lowest])
	_check(not _events(state, HELICOPTER, "hold").is_empty() and helicopter.visible,
		"emerald: once the car leaves the range the helicopter holds there")
	var before := helicopter.transform
	var follow_before: Dictionary = view.call("follow_state")
	view.call("present", 0.0)
	view.call("present", 0.0)
	_check(helicopter.transform == before and view.call("follow_state") == follow_before,
		"emerald: presenting again does not step the follow motion")
	_summary["emerald_lead_samples"] = leads
	_summary["emerald_lowest_over_road_m"] = snappedf(lowest, 0.01)


func _open(p_course_id: String) -> RaceWorld:
	var race := RaceScene.instantiate() as RaceWorld
	race.event_config = EventConfig.default_config()
	race.event_config.course_id = p_course_id
	race.event_config.mode = "practice"
	race.event_config.participant_count = 1
	race.event_config.finish_policy = "free_run"
	root.add_child(race)
	# Godot enables physics and process callbacks on entering the tree; the
	# test commits every tick itself.
	race.set_physics_process(false)
	race.set_process(false)
	current_scene = race
	await process_frame
	await process_frame
	_check(race._initialized and race.setup_error.is_empty(), "%s: Practice opens: %s" % [p_course_id, race.setup_error])
	if not race._initialized:
		await _close(race)
		return null
	return race


## Transforms and visibility of every Node3D under the view and its driven
## nodes; MultiMesh instance transforms are not readable headless.
static func _poses(p_view: Node3D) -> Array:
	var out: Array = []
	var roots: Array = [p_view]
	if p_view.has_method("driven_nodes"):
		roots.append_array(p_view.call("driven_nodes"))
	for root_node: Node3D in roots:
		out.append([root_node.transform, root_node.visible])
		for node in root_node.find_children("*", "Node3D", true, false):
			out.append([(node as Node3D).transform, (node as Node3D).visible])
	return out


static func _declared_class(p_object: Object, p_property: String) -> String:
	for entry: Dictionary in p_object.get_script().get_script_property_list():
		if entry["name"] == p_property:
			return str(entry["class_name"])
	return ""


static func _class_of(p_node: Node) -> String:
	var script: Script = p_node.get_script()
	return script.get_global_name() if script != null else p_node.get_class()


static func _resolved(p_race: RaceWorld, p_id: String) -> Dictionary:
	var name := str(p_race.course_root.get_meta(&"race_world_course_id", "")).trim_prefix("course.")
	var resolution: Dictionary = Scenery.load_course(
		FileAccess.get_file_as_string("res://content/courses/scenery/%s.json" % name),
		FileAccess.get_file_as_string("res://content/courses/%s.json" % name))["resolution"].to_dictionary()
	for record: Dictionary in resolution["spectacles"]:
		if record["spectacle_id"] == p_id:
			return record
	return {}


static func _resolved_landmark(p_race: RaceWorld, p_id: String) -> Dictionary:
	var name := str(p_race.course_root.get_meta(&"race_world_course_id", "")).trim_prefix("course.")
	var resolution: Dictionary = Scenery.load_course(
		FileAccess.get_file_as_string("res://content/courses/scenery/%s.json" % name),
		FileAccess.get_file_as_string("res://content/courses/%s.json" % name))["resolution"].to_dictionary()
	for record: Dictionary in resolution["landmarks"]:
		if record["landmark_id"] == p_id:
			return record
	return {}


static func _group(p_race: RaceWorld, p_id: String) -> Node3D:
	for node in p_race.course_root.find_children("*", "Node3D", true, false):
		if str(node.get_meta(&"authored_landmark_id", "")) == p_id:
			return node
	return null


static func _progress(p_race: RaceWorld) -> float:
	return p_race.simulation.state.participant(p_race.HUMAN_ID).progress_m


static func _events(p_state: Object, p_id: String, p_name: String) -> Array[Dictionary]:
	var out: Array[Dictionary] = []
	for event: Dictionary in p_state.call("timeline"):
		if event["spectacle_id"] == p_id and event["event"] == p_name:
			out.append(event)
	return out


## World triangles of one mesh instance.
static func _triangles(p_node: Node) -> Array:
	var out: Array = []
	var instance := p_node as MeshInstance3D
	if instance == null:
		return out
	var to_world := instance.global_transform
	for surface in instance.mesh.get_surface_count():
		var arrays := instance.mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var indices: Variant = arrays[Mesh.ARRAY_INDEX]
		var count: int = vertices.size() if indices == null else (indices as PackedInt32Array).size()
		for corner in range(0, count, 3):
			var a := to_world * vertices[corner if indices == null else indices[corner]]
			var b := to_world * vertices[corner + 1 if indices == null else indices[corner + 1]]
			var c := to_world * vertices[corner + 2 if indices == null else indices[corner + 2]]
			out.append([a, b, c])
	return out


## Height of the highest surface straight down through a point, or -INF.
static func _height_at(p_triangles: Array, p_point: Vector3) -> float:
	var from := Vector3(p_point.x, 2000.0, p_point.z)
	var highest := -INF
	for triangle: Array in p_triangles:
		var a: Vector3 = triangle[0]
		var b: Vector3 = triangle[1]
		var c: Vector3 = triangle[2]
		if p_point.x < minf(a.x, minf(b.x, c.x)) or p_point.x > maxf(a.x, maxf(b.x, c.x)) \
				or p_point.z < minf(a.z, minf(b.z, c.z)) or p_point.z > maxf(a.z, maxf(b.z, c.z)):
			continue
		var hit: Variant = Geometry3D.ray_intersects_triangle(from, Vector3.DOWN, a, b, c)
		if hit != null:
			highest = maxf(highest, (hit as Vector3).y)
	return highest


## CourseHorizon's sea level and its land and sea surfaces, indexed for
## height lookups: {ok, level, land, sea}.
func _horizon_water(p_race: RaceWorld) -> Dictionary:
	var horizon := p_race.course_root.get_node_or_null("CourseHorizon")
	if horizon == null or horizon.get_node_or_null("Land") == null or horizon.get_node_or_null("Sea") == null:
		return {"ok": false, "level": NAN}
	var level := float((horizon.get_meta(&"course_horizon_summary", {}) as Dictionary).get("sea", {}).get("level_y", NAN))
	return {"ok": is_finite(level), "level": level,
		"land": _grid(_triangles(horizon.get_node("Land"))), "sea": _grid(_triangles(horizon.get_node("Sea")))}


## Triangles bucketed by GRID_CELL_M cells of their XZ bounds; large ones
## go to the `wide` list every lookup tests.
static func _grid(p_triangles: Array) -> Dictionary:
	var cells := {}
	var wide: Array = []
	for triangle: Array in p_triangles:
		var a: Vector3 = triangle[0]
		var b: Vector3 = triangle[1]
		var c: Vector3 = triangle[2]
		var low := Vector2i(floori(minf(a.x, minf(b.x, c.x)) / GRID_CELL_M), floori(minf(a.z, minf(b.z, c.z)) / GRID_CELL_M))
		var high := Vector2i(floori(maxf(a.x, maxf(b.x, c.x)) / GRID_CELL_M), floori(maxf(a.z, maxf(b.z, c.z)) / GRID_CELL_M))
		if (high.x - low.x + 1) * (high.y - low.y + 1) > GRID_MAX_CELLS:
			wide.append(triangle)
			continue
		for x in range(low.x, high.x + 1):
			for z in range(low.y, high.y + 1):
				var key := Vector2i(x, z)
				if not cells.has(key):
					cells[key] = []
				(cells[key] as Array).append(triangle)
	return {"cells": cells, "wide": wide}


static func _grid_height(p_grid: Dictionary, p_point: Vector3) -> float:
	var key := Vector2i(floori(p_point.x / GRID_CELL_M), floori(p_point.z / GRID_CELL_M))
	return maxf(_height_at((p_grid["cells"] as Dictionary).get(key, []), p_point), _height_at(p_grid["wide"], p_point))


## A mesh's footprint: the convex outline of its vertices in its own XZ
## (x across, y along local Z).
static func _outline(p_mesh: Mesh) -> PackedVector2Array:
	var points := PackedVector2Array()
	for surface in range(p_mesh.get_surface_count()):
		for vertex: Vector3 in p_mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
			points.append(Vector2(vertex.x, vertex.z))
	var hull := Geometry2D.convex_hull(points)
	if hull.size() > 1 and hull[0] == hull[hull.size() - 1]:
		hull.remove_at(hull.size() - 1)
	return hull


## World points along a ship outline (local +Z towards the bow) at a pose,
## at most `p_spacing` apart, plus the pose's origin.
static func _outline_points(p_outline: PackedVector2Array, p_position: Vector3, p_heading: Vector3, p_spacing: float) -> PackedVector3Array:
	var side := Vector3.UP.cross(p_heading)
	var out := PackedVector3Array([p_position])
	for index in range(p_outline.size()):
		var a := p_outline[index]
		var b := p_outline[(index + 1) % p_outline.size()]
		var count := maxi(1, ceili(a.distance_to(b) / p_spacing))
		for part in range(count):
			var at := a.lerp(b, float(part) / float(count))
			out.append(p_position + side * at.x + p_heading * at.y)
	return out


## A docks-local loop pose mapped to the world as MetroSpectacles does.
static func _docks_pose(p_docks: Node3D, p_local: Dictionary, p_waterline_y: float) -> Dictionary:
	var to_world := p_docks.global_transform
	var position := to_world * (p_local["position"] as Vector3)
	position.y = p_waterline_y
	var flat := to_world.basis * (p_local["heading"] as Vector3)
	return {"position": position, "heading": Vector3(flat.x, 0.0, flat.z).normalized()}


## Least distance in metres between the ship's outline, over the poses, and
## the docks-local bounding box of every surface of every docks mesh;
## negative when they overlap. {least, at}.
static func _dock_clearance(p_docks: Node3D, p_outline: PackedVector2Array, p_poses: Array[Dictionary]) -> Dictionary:
	var to_docks := p_docks.global_transform.affine_inverse()
	var basis := p_docks.global_transform.basis
	var boxes: Array[AABB] = []
	for instance: MeshInstance3D in p_docks.find_children("*", "MeshInstance3D", true, false):
		var relative := to_docks * instance.global_transform
		for surface in range(instance.mesh.get_surface_count()):
			var vertices: PackedVector3Array = instance.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]
			var box := AABB(relative * vertices[0], Vector3.ZERO)
			for vertex in vertices:
				box = box.expand(relative * vertex)
			boxes.append(box)
	var least := INF
	var at := ""
	for index in range(p_poses.size()):
		var pose := p_poses[index]
		var points := _outline_points(p_outline, pose["position"], pose["heading"], DOCK_SAMPLE_SPACING_M)
		var hull := PackedVector2Array()
		for corner in p_outline:
			var world: Vector3 = (pose["position"] as Vector3) + Vector3.UP.cross(pose["heading"]) * corner.x + (pose["heading"] as Vector3) * corner.y
			hull.append(Vector2(world.x, world.z))
		var local := PackedVector3Array()
		for point in points:
			local.append(to_docks * point)
		for box in boxes:
			for point in local:
				var dx := maxf(box.position.x - point.x, maxf(0.0, point.x - box.end.x))
				var dz := maxf(box.position.z - point.z, maxf(0.0, point.z - box.end.z))
				var distance := (basis * Vector3(dx, 0.0, dz)).length()
				if dx == 0.0 and dz == 0.0:
					distance = -minf(minf(point.x - box.position.x, box.end.x - point.x), minf(point.z - box.position.z, box.end.z - point.z))
				if distance < least:
					least = distance
					at = "%d/%d" % [index, p_poses.size()]
			# A box corner inside the outline also overlaps.
			for corner in [Vector3(box.position.x, 0.0, box.position.z), Vector3(box.end.x, 0.0, box.position.z),
					Vector3(box.end.x, 0.0, box.end.z), Vector3(box.position.x, 0.0, box.end.z)]:
				var world := p_docks.global_transform * (corner as Vector3)
				if Geometry2D.is_point_in_polygon(Vector2(world.x, world.z), hull) and least >= 0.0:
					least = -0.01
					at = "%d/%d" % [index, p_poses.size()]
	return {"least": least, "at": at}


## Commits one tick, then lets an engine frame pass at the real-race bound.
func _step(p_race: RaceWorld) -> void:
	p_race.advance_fixed_tick()
	_steps += 1
	if _steps % Engine.max_physics_steps_per_frame == 0:
		await process_frame


## Marks progress in the log, so a run stopped by its time limit shows where.
func _phase(p_name: String) -> void:
	print("COURSE_SPECTACLES_WORLD_PHASE %s at %d ms" % [p_name, Time.get_ticks_msec()])


func _close(p_race: RaceWorld) -> void:
	p_race.queue_free()
	for _frame in range(8):
		await process_frame


func _check(p_condition: bool, p_message: String) -> void:
	_checks += 1
	if not p_condition:
		_failures.append(p_message)
		printerr("FAIL: ", p_message)
