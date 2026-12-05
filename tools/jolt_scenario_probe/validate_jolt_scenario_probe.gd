extends SceneTree
## Bounded positive diagnostic and deliberate false-pass control.

const Probe := preload("res://tools/jolt_scenario_probe/jolt_scenario_probe.gd")
const Transport := preload("res://tools/learning_pilot/bridge_transport.gd")
const OFF_LINE_EDGE_M := 0.8
var probe: JoltScenarioProbe
var control := ""
var checks := 0
var failures: Array[String] = []
var cases: Array[Dictionary] = []
var geometry: Dictionary = {}

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--control="):
			control = argument.trim_prefix("--control=")
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("JOLT_SCENARIO_FAIL ", label)

func max_delta(a: Dictionary, b: Dictionary) -> float:
	var result := 0.0
	for id in a.bodies:
		var before: Array = a.bodies[id]
		var after: Array = b.bodies[id]
		result = maxf(result, Vector3(after[9] - before[9], after[10] - before[10], after[11] - before[11]).length())
	return result

func scenario(name: String, seed: int, family: String) -> Dictionary:
	var sim := probe.bridge.simulation
	var backend := sim.jolt_backend
	var before_logical := probe.snapshot()
	# This is exactly the committed M4B arrangement seam, after real bodies exist.
	# It only writes logical simulation state.
	preload("res://tools/learning_eval_lab/learning_eval_lab.gd")._arrange_traffic(probe.bridge, seed, family)
	var requested := probe.logical_requested()
	var after_logical := probe.snapshot()
	await physics_frame
	await physics_frame
	var after_idle := probe.snapshot()
	var idle_movement := max_delta(after_logical, after_idle)
	var logical_movement := max_delta(before_logical, after_logical)
	var case := {"name": name, "family": family, "seed": seed, "requested": requested,
		"logical_ticks_before": before_logical.logical_ticks, "logical_ticks_after_arrange": after_logical.logical_ticks,
		"logical_body_max_delta_m": logical_movement, "idle_body_max_delta_m": idle_movement,
		"logical_placement_moved_bodies": logical_movement > 1.0e-9}
	check(idle_movement <= 1.0e-9, name + ": logical arrangement plus idle physics does not move any body")
	check(case.logical_ticks_before == case.logical_ticks_after_arrange, name + ": logical arrangement advances no simulation clock")
	# Actual production placement, separately invoked, for all eight participants.
	var placement_errors := {}
	var observed := {}
	var requested_all := {}
	for raw_id in sim.cars:
		var id := str(raw_id)
		var runtime: RaceSimulation.CarRuntime = sim.cars[id]
		requested_all[id] = {"station_m": runtime.station_m, "lateral_m": runtime.lateral_m}
		var error := probe.actual_place(id)
		if not error.is_empty():
			placement_errors[id] = error
		observed[id] = probe.body_pose(id)
	case["placement_errors"] = placement_errors
	case["requested_all"] = requested_all
	case["observed_all"] = observed
	check(placement_errors.is_empty(), name + ": production place_on_route accepts all eight actual bodies")
	check(observed.size() == 8, name + ": eight actual body poses projected into route coordinates")
	var ego := str(probe.bridge.training_id)
	var actual: Dictionary = observed[ego]
	var station_error := absf(float(actual.get("station_m", INF)) - float(requested.station_m))
	var lateral_error := float(actual.get("lateral_m", NAN)) - float(requested.lateral_m)
	case["ego_observed"] = actual
	case["ego_station_error_m"] = station_error
	case["ego_lateral_error_m"] = lateral_error
	case["ego_station_match"] = station_error <= Probe.MATCH_STATION_TOLERANCE_M
	case["ego_lateral_match"] = absf(lateral_error) <= Probe.MATCH_LATERAL_TOLERANCE_M
	var half_width := Transport._legal_half_width(probe.bridge, float(requested.station_m))
	case["legal_half_width_m"] = half_width
	case["requested_beyond_legal_edge_m"] = absf(float(requested.lateral_m)) - half_width
	# The negative control intentionally substitutes the logical request for the
	# observed pose. The same real measurements must then fail, not silently pass.
	var compared_lateral := float(requested.lateral_m) if control == "trust-logical-only" else float(actual.get("lateral_m", NAN))
	var compared_station := float(requested.station_m) if control == "trust-logical-only" else float(actual.get("station_m", NAN))
	if family == "off_line_recovery":
		check(absf(float(requested.lateral_m)) - half_width > 0.0, name + ": requested logical pose is beyond the legal corridor")
		check(absf((absf(float(requested.lateral_m)) - half_width) - OFF_LINE_EDGE_M) <= 1.0e-6,
			name + ": requested logical pose is exactly 0.8 m beyond the legal corridor")
		check(absf(compared_station - float(requested.station_m)) > Probe.MATCH_STATION_TOLERANCE_M \
			or absf(compared_lateral - float(requested.lateral_m)) > Probe.MATCH_LATERAL_TOLERANCE_M,
			name + ": actual production body pose does not match requested corridor-edge pose")
		check(absf(absf(lateral_error) - (OFF_LINE_EDGE_M - 0.5)) <= Probe.MATCH_LATERAL_TOLERANCE_M,
			name + ": measured physical lateral shortfall is 0.3 m (0.8 m logical offset minus distinct 0.5 m bounds)")
		var road_hull_center_bound := float(probe.bridge.simulation._frame_at(float(requested.station_m))["width_m"]) * 0.5 - 0.9
		case["road_hull_center_bound_m"] = road_hull_center_bound
		check(absf(compared_lateral - signf(float(requested.lateral_m)) * road_hull_center_bound) <= Probe.MATCH_LATERAL_TOLERANCE_M,
			name + ": observed body is at the clamped road hull-center bound")
	else:
		check(absf(compared_station - float(requested.station_m)) <= Probe.MATCH_STATION_TOLERANCE_M,
			name + ": actual body station matches requested route station")
		check(absf(compared_lateral - float(requested.lateral_m)) <= Probe.MATCH_LATERAL_TOLERANCE_M,
			name + ": actual body lateral matches requested route lateral")
		check(absf(float(requested.lateral_m)) < half_width, name + ": requested pose is inside the legal corridor")
	# Meaningful real 8-car control: one production decision, twelve committed ticks.
	var motion := await step()
	case["motion"] = motion
	check(bool(motion.ok), name + ": production bridge decision succeeds: " + motion.error)
	check(motion.consumed_ticks == 12, name + ": production decision consumes exactly twelve ticks")
	check(motion.before.logical_ticks == motion.after.logical_ticks - 12, name + ": logical clock advances twelve ticks")
	check(motion.before.race_ticks == motion.after.race_ticks - 12, name + ": race clock advances twelve ticks")
	check(motion.backend_last_tick == motion.after.race_ticks - 1, name + ": actual Jolt backend result covers final tick")
	check(motion.all_eight_moved_over_1mm, name + ": all eight actual bodies move more than 1 mm")
	for id in motion.movement_m:
		check(float(motion.movement_m[id]) > 0.001, name + ": actual body " + id + " moves more than 1 mm")
	check(motion.simulation_diagnostic.is_empty(), name + ": simulation diagnostic remains empty")
	cases.append(case)
	return case

func step() -> Dictionary:
	return probe.step()

func _run() -> void:
	# Metric regression: eight keys alone are insufficient; every listed body
	# must exceed the threshold, including a single exactly-1-mm body.
	var metric_movement := {}
	var metric_bodies := {}
	for id in range(8):
		metric_movement[str(id)] = 0.002
		metric_bodies[str(id)] = []
	check(Probe.all_bodies_moved_over_1mm(metric_movement, metric_bodies, metric_bodies), "metric accepts eight bodies over 1 mm")
	metric_movement["3"] = 0.001
	check(not Probe.all_bodies_moved_over_1mm(metric_movement, metric_bodies, metric_bodies), "metric rejects one listed body at exactly 1 mm")
	if control not in ["", "trust-logical-only"]:
		printerr("JOLT_SCENARIO_FAIL unknown control")
		_finish()
		return
	probe = Probe.create(self)
	var setup: Dictionary = await probe.setup()
	check(bool(setup.get("ok", false)), "setup:" + str(setup.get("error", "")))
	if bool(setup.get("ok", false)):
		var sim := probe.bridge.simulation
		var backend := sim.jolt_backend
		check(ProjectSettings.get_setting("physics/3d/physics_engine") == "Jolt Physics", "production project uses Jolt Physics")
		check(backend.BACKEND_ID == "roadstorm.race_jolt.v1", "actual production Jolt backend identity")
		check(backend.get_script().resource_path == "res://src/race/race_jolt_backend.gd", "unpatched production backend script")
		check(probe.bridge.get_script().resource_path == "res://src/learning/race_training_bridge.gd", "unpatched production bridge script")
		check(backend.bodies.size() == 8, "eight real production Jolt hulls")
		check(probe.host.get_world_3d().space != null, "live real Jolt world space")
		check(probe.placement_awaited, "deferred production placement awaited")
		check(probe.course_summary.get("collision_body_count", 0) > 0, "CourseSceneBaker static collision retained")
		geometry = probe.geometry_summary()
		check(geometry.logical_frame_count == 251 and geometry.baked_frame_count > geometry.logical_frame_count,
			"geometry limitation measured: 1000 m logical slice versus complete baked course")
		check(not bool(geometry.matching_geometry_claimed), "geometry mismatch explicitly disclosed, not claimed as matching")
		print("JOLT_SCENARIO_GEOMETRY ", JSON.stringify(geometry))
		await scenario("off_line_after_body_setup", 2202, "off_line_recovery")
		await scenario("in_corridor_control", 2202, "slower_lead")
		await scenario("off_line_repeat", 3303, "off_line_recovery")
		await scenario("faster_pursuer_in_corridor", 3303, "faster_pursuer")
	probe.release()
	probe = null
	await process_frame
	check(root.find_children("JoltScenarioProbe*", "", true, false).is_empty(), "lab viewport and host released")
	check(root.find_children("JoltRacer_*", "", true, false).is_empty(), "all actual lab racer nodes released")
	_finish()

func _finish() -> void:
	print("JOLT_SCENARIO_SUMMARY ", JSON.stringify({"schema": "roadstorm.jolt_scenario_probe.validator.v1",
		"checks": checks, "failed": failures.size(), "pass": failures.is_empty(), "failures": failures,
		"control": control, "deliberate_violation": not control.is_empty(), "cases": cases,
		"station_tolerance_m": Probe.MATCH_STATION_TOLERANCE_M, "lateral_tolerance_m": Probe.MATCH_LATERAL_TOLERANCE_M,
		"production_fix": false, "training": false, "parity_claim": false,
		"geometry": geometry}))
	quit(0 if failures.is_empty() else 1)
