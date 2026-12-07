extends SceneTree
## Real menu -> RaceWorld -> real-menu checks for all twelve catalog selections,
## each with a full-lap Riviera top-speed sanity drive by the lab driver.
## Negative controls mutate only the runner's disposable source snapshot.

const MENU_PATH := "res://scenes/main_menu.tscn"
const RACE_PATH := "res://scenes/race.tscn"
const CAR_CATALOG_PATH := "res://content/cars/catalog.json"
const RaceWorldScript := preload("res://src/presentation/race_world.gd")
const CarCatalog := preload("res://src/data/car_catalog.gd")
const Flow := preload("res://src/presentation/flow_scene.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")

## Top-speed sanity gate. The lab driver keeps Classic's steering at full
## throttle, so a correctly scaled recipe clears 150 km/h on Riviera's opening
## straight and finishes the one-lap race inside the standard deadline. A
## dimensionless drag coefficient stored where the motor expects k (1/m)
## settles near 15 km/h instead and fails both conditions.
const HANDLING_SCHEMA_PATH := "res://schemas/handling_config_v1_1.schema.json"
const DRAG_SCHEMA_KEYS := ["properties", "handling", "properties", "drag", "properties", "aerodynamic"]
const RIVIERA_ID := "course.riviera_run"
const RIVIERA_SOURCE_PATH := "res://content/courses/riviera_run.json"
const OPENING_SECTION_TAG := "speed_straight"
const MIN_RUNNING_TICKS := 600
const OPENING_MIN_SPEED_KMH := 150.0
const KMH_PER_M_S := 3.6
## Countdown ticks that may remain after the shared 180-tick entry step.
const MAX_COUNTDOWN_TICKS := 600
const REGRESSION_CAR_ID := "car.longshot"
const REGRESSION_SOURCE_PATH := "res://content/cars/rewards_a/longshot.json"
## The dimensionless drag coefficient Longshot carried before the unit fix.
const REGRESSION_AUTHORED_DRAG := "0.42"

var checks := 0
var failures: Array[String] = []
var summary: Dictionary = {}
var _catalog: Array = []
var _manifest: Dictionary = {}
var _drag_maximum := -1.0
var _opening_end_m := -1.0


func _initialize() -> void:
	call_deferred("_run")


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("[race-world-car] FAIL: ", label)


func _run() -> void:
	var loaded := CarCatalog.load_catalog(FileAccess.get_file_as_string(CAR_CATALOG_PATH), "res://")
	_check(bool(loaded.get("ok", false)), "committed twelve-car catalog loads")
	if not bool(loaded.get("ok", false)):
		_finish()
		return
	_catalog = loaded["entries"]
	_check(_catalog.size() == 12, "exactly twelve entries")
	_drag_maximum = _schema_drag_maximum()
	_check(_drag_maximum > 0.0, "handling schema declares an aerodynamic drag maximum")
	_opening_end_m = _riviera_opening_end_m()
	_check(_opening_end_m > 0.0, "Riviera opening straight resolved from the course source")
	summary["sanity_gate"] = {
		"schema_drag_maximum": _drag_maximum, "opening_end_m": _opening_end_m,
		"min_running_ticks": MIN_RUNNING_TICKS, "opening_min_speed_kmh": OPENING_MIN_SPEED_KMH,
	}
	if not failures.is_empty():
		_finish()
		return
	_manifest = JSON.parse_string(FileAccess.get_file_as_string("res://assets/cars/starter/manifest.json"))
	var car_reports: Array = []
	for index in _catalog.size():
		var entry: Dictionary = _catalog[index]
		var passed := await _positive_selection(index, entry)
		if not passed:
			break
		car_reports.append(summary.get("car_report", {}))
	summary["cars"] = car_reports
	summary["negative_controls"] = []
	if failures.is_empty():
		await _negative("unknown-car", "car.does_not_exist", "unknown-id")
		await _negative("missing-selection", "", "car_id must be a car.* catalog id")
		await _negative("stale-hash", "car.sparrow", "stale-hash", _stale_hash)
		await _negative("missing-source", "car.sparrow", "source-missing", _missing_source)
		await _negative("provisional-release-included", "car.sparrow", "release-included", _provisional_release)
		await _garage_locked_car()
		await _invalid_menu_catalog()
		await _drag_unit_regression()
	_finish()


func _positive_selection(index: int, entry: Dictionary) -> bool:
	var car_id := str(entry["car_id"])
	change_scene_to_file(MENU_PATH)
	if not await _wait_for_scene(MENU_PATH):
		_check(false, car_id + ": real menu loaded")
		return false
	var menu := current_scene
	var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
	var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	_check(option != null and button != null, car_id + ": menu car controls exist")
	if option == null or button == null:
		return false
	_check(option.item_count == 12 and not option.disabled, car_id + ": twelve enabled choices")
	if index == 0:
		_check(option.selected == 0 and option.get_item_metadata(0) == "car.sparrow", "Sparrow is default")
		_check(Flow.selected_car_id == "car.sparrow", "Sparrow published before entry")
	_check(option.get_item_text(index) == entry["display_name"], car_id + ": display name in declared order")
	_check(option.get_item_metadata(index) == car_id, car_id + ": stable ID metadata")
	if not _apply_garage_profile(menu, car_id):
		return false
	option.select(index)
	button.pressed.emit()
	if not await _wait_for_scene(RACE_PATH):
		_check(false, car_id + ": race scene loaded (menu status: " + _menu_status(menu) + ")")
		return false
	var world := current_scene as RaceWorldScript
	_check(world != null, car_id + ": real RaceWorld root")
	if world == null:
		return false
	world.set_physics_process(false)
	if not world._initialized:
		_check(false, car_id + ": RaceWorld initialized before assertions")
		return false
	world.set_lab_driver(true)
	var ticks_before := world._ticks_advanced
	for _i in range(180):
		world.advance_fixed_tick()
	_check(world._ticks_advanced - ticks_before == 180, car_id + ": exactly 180 shared-path ticks")
	var ownership := world.ownership_report()
	_check(ownership["initialized"], car_id + ": setup initialized")
	_check(ownership["setup_error"].is_empty(), car_id + ": setup has no error")
	_check(ownership["human_car_id"] == car_id, car_id + ": human car identity")
	_check(ownership["human_display_name"] == entry["display_name"], car_id + ": human display name")
	_check(ownership["human_source_sha256"] == entry["file_sha256"], car_id + ": catalog source SHA-256")
	var source_bytes := FileAccess.get_file_as_bytes("res://" + str(entry["source_path"]))
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(source_bytes)
	_check(digest.finish().hex_encode() == entry["file_sha256"], car_id + ": actual source bytes match hash")
	var source: Dictionary = JSON.parse_string(source_bytes.get_string_from_utf8())
	_check(source["car_id"] == car_id and source["revision"] == entry["revision"], car_id + ": source identity")
	_check_tuning(world, source, car_id)
	var expected_kind := _expected_visual(car_id)
	_check(ownership["human_visual_kind"] == expected_kind, car_id + ": visual kind " + expected_kind)
	var human := world._car_nodes[world.HUMAN_ID] as MeshInstance3D
	_check(human != null and human.get_meta(&"participant_id") == world.HUMAN_ID, car_id + ": human participant visual")
	if expected_kind == "dimension_graybox":
		var size: Vector3 = (human.mesh as BoxMesh).size
		var dims: Dictionary = source["dimensions"]
		_check(size.is_equal_approx(Vector3(float(dims["width_m"]), float(dims["height_m"]), float(dims["length_m"]))), car_id + ": BoxMesh dimensions match recipe")
		_check(str(human.get_meta(&"graybox_label", "")).contains("NOT FINAL ART"), car_id + ": graybox explicitly not final art")
	else:
		var record: Dictionary = _manifest_record(car_id)
		_check(record["lods"][0]["path"] == human.get_meta(&"mesh_path"), car_id + ": committed starter LOD0 path")
		_check(human.mesh is ArrayMesh, car_id + ": starter LOD0 ArrayMesh")
	_check_ownership(world, car_id)
	_check(world.flow.snapshot()["car_id"] == car_id, car_id + ": FlowScene selection carried into flow")
	var drag := float(source["handling"]["drag"]["aerodynamic"])
	_check(drag <= _drag_maximum, car_id + ": aerodynamic drag within the schema maximum")
	_check(ownership["course_id"] == RIVIERA_ID, car_id + ": sanity drive runs on Riviera")
	var drive := _drive(world, true)
	drive["drag_aerodynamic"] = drag
	drive["declared_top_speed_kmh"] = float(source["engine"]["top_speed_kmh"])
	var gate := _gate_failures(drive, true)
	drive["gate_failures"] = gate
	print("[race-world-car] ", car_id, " sanity drive ", JSON.stringify(drive))
	_check(not gate.has("step-error"), car_id + ": sanity drive has no step error")
	_check(not gate.has("too-few-running-ticks"), car_id + ": at least %d running ticks driven" % MIN_RUNNING_TICKS)
	_check(not gate.has("opening-not-above-150-kmh"), car_id + ": exceeds 150 km/h on the Riviera opening")
	_check(not gate.has("lap-not-finished"), car_id + ": lab driver finishes the Riviera lap")
	_check(not gate.has("finish-after-standard-deadline"), car_id + ": finish inside the standard deadline")
	summary["car_report"] = {
		"car_id": car_id, "display_name": str(entry["display_name"]),
		"source_sha256": str(entry["file_sha256"]), "visual_kind": expected_kind,
		"dimensions": ownership["human_visual_dimensions"], "ownership": ownership,
		"sanity_drive": drive,
	}
	_check(world.return_to_menu(), car_id + ": menu transition accepted")
	if not await _wait_for_scene(MENU_PATH):
		_check(false, car_id + ": returned to real menu")
		return false
	await _settle(4)
	_check(_collect_worlds(root).is_empty(), car_id + ": no RaceWorld survives teardown")
	_check(_collect_cameras(root).is_empty(), car_id + ": no camera survives teardown")
	return true


## Quick Race only races cars the profile owns (0bb37a7, J49,
## docs/evidence/j49-quick-race-20261203.md). Every catalog car is a selection
## under test here, so each menu visit gets a synthesized in-memory profile:
## legacy cup completion rows and the nine reward car IDs are written directly,
## and ProfileSchemaV2.seal must accept every car as earned. This tests
## selection, not award application. The menu runs it as Guest, so the lab
## driver writes no progression (as in tools/play_check_lab).
func _apply_garage_profile(menu: Node, car_id: String) -> bool:
	var profile := ProfileSchemaV2.default_profile()
	for cup_id: String in ProfileSchemaV2.CUP_AWARD_CARS:
		profile["cups"][cup_id] = {"completed_event_ids": ["race-world-car-lab-" + cup_id.trim_prefix("cup.")], "points": 10, "roster": []}
		for award_id: String in ProfileSchemaV2.CUP_AWARD_CARS[cup_id]:
			profile["unlocked_car_ids"].append(award_id)
			profile["upgrades"][award_id] = profile["upgrades"]["car.sparrow"].duplicate(true)
	var sealed := ProfileSchemaV2.seal(profile)
	_check(sealed.ok and sealed.profile["unlocked_car_ids"].size() == _catalog.size(), car_id + ": sealed lab garage owns all twelve cars" + ("" if sealed.ok else " (" + sealed.message + ")"))
	if not sealed.ok:
		return false
	menu._apply_profile(sealed.profile)
	menu._publish_profile_snapshot(false)
	menu._guest = true
	return true


## The visible menu refusal, so a race entry that never loads names its reason.
func _menu_status(menu: Node) -> String:
	if not is_instance_valid(menu):
		return "menu freed"
	var texts: Array[String] = []
	for path in ["Center/Panel/Content/RaceCourses/CarStatus", "Center/Panel/Content/RaceCourses/CourseStatus"]:
		var label := menu.get_node_or_null(path) as Label
		if label != null and label.visible and not label.text.is_empty():
			texts.append(label.text)
	return "none visible" if texts.is_empty() else " / ".join(texts)


func _check_tuning(world: RaceWorldScript, source: Dictionary, car_id: String) -> void:
	var tuning: Motor.MotorTuning = world.simulation.tuning_by_id[world.HUMAN_ID]
	var h: Dictionary = source["handling"]
	_check(tuning.braking_acceleration_m_s2 == float(h["braking_acceleration_m_s2"]), car_id + ": real recipe braking")
	_check(tuning.drag_aerodynamic == float(h["drag"]["aerodynamic"]), car_id + ": real recipe aerodynamic drag")
	_check(tuning.drag_rolling == float(h["drag"]["rolling"]), car_id + ": real recipe rolling drag")
	_check(tuning.yaw_gain_grip == float(h["yaw_gain"]["grip"]), car_id + ": real recipe grip yaw")
	_check(tuning.yaw_gain_drift == float(h["yaw_gain"]["drift"]), car_id + ": real recipe drift yaw")
	_check(tuning.max_yaw_rate_rad_s == float(h["max_yaw_rate_rad_s"]), car_id + ": real recipe yaw cap")
	_check(tuning.lateral_damping_grip_per_s == float(h["lateral_damping"]["grip_per_s"]), car_id + ": real recipe grip damping")
	_check(tuning.lateral_damping_drift_per_s == float(h["lateral_damping"]["drift_per_s"]), car_id + ": real recipe drift damping")
	if h.has("lateral_grip"):
		var limits: Dictionary = h["lateral_grip"]
		var rotation: Dictionary = h["drift"]["rotation"]
		_check(tuning.lateral_accel_grip_m_s2 == float(limits["grip_m_s2"]), car_id + ": real recipe lateral grip limit")
		_check(tuning.lateral_accel_drift_m_s2 == float(limits["drift_m_s2"]), car_id + ": real recipe lateral drift limit")
		_check(tuning.understeer_scrub_m_s2 == float(limits["understeer_scrub_m_s2"]), car_id + ": real recipe scrub force")
		_check(tuning.drift_rotation_base == float(rotation["base"]), car_id + ": real recipe base drift rotation")
		_check(tuning.drift_rotation_steer_gain == float(rotation["steer_gain"]), car_id + ": real recipe steering gain in drift")
		_check(tuning.drift_rotation_throttle_gain == float(rotation["throttle_gain"]), car_id + ": real recipe throttle gain in drift")
		_check(tuning.drift_rotation_min == float(rotation["min"]), car_id + ": real recipe minimum drift rotation")
		_check(tuning.stability_slip_ceiling_deg == float(h["drift"]["stability_assist_max_slip_deg"]), car_id + ": real recipe stability ceiling")
		var recipe_key: String = world._recipe_for_id[world.HUMAN_ID]
		for rival_id in world._recipe_for_id:
			if rival_id == world.HUMAN_ID or world._recipe_for_id[rival_id] != recipe_key:
				continue
			var rival: Motor.MotorTuning = world.simulation.tuning_by_id[rival_id]
			var fields := [
				"lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2", "understeer_scrub_m_s2",
				"drift_rotation_base", "drift_rotation_steer_gain", "drift_rotation_throttle_gain",
				"drift_rotation_min", "stability_slip_ceiling_deg",
			]
			var equal := true
			for field in fields:
				equal = equal and tuning.get(field) == rival.get(field)
			_check(equal, car_id + ": same starter friction tuning for rival " + str(rival_id))
	_check(tuning.reverse_trigger_speed_m_s == float(h["reverse_trigger_speed_m_s"]), car_id + ": real recipe reverse trigger")
	_check(tuning.reverse_hold_time_s == float(h["reverse_hold_time_s"]), car_id + ": real recipe reverse hold")
	_check(tuning.reverse_acceleration_m_s2 == float(h["reverse_acceleration_m_s2"]), car_id + ": real recipe reverse acceleration")
	_check(tuning.reverse_top_speed_m_s == float(h["reverse_top_speed_m_s"]), car_id + ": real recipe reverse top speed")
	_check(tuning.acceleration_curve.size() == h["acceleration_curve"].size(), car_id + ": real recipe curve length")
	if tuning.acceleration_curve.size() == h["acceleration_curve"].size():
		for index in tuning.acceleration_curve.size():
			var point: Motor.SpeedAccelerationPoint = tuning.acceleration_curve[index]
			var expected: Dictionary = h["acceleration_curve"][index]
			_check(point.speed_m_s == float(expected["speed_m_s"]) and point.acceleration_m_s2 == float(expected["acceleration_m_s2"]), car_id + ": real recipe curve point %d" % index)


func _check_ownership(world: RaceWorldScript, car_id: String) -> void:
	var report := world.ownership_report()
	_check(report["course_instances"] == 1, car_id + ": one course")
	_check(report["course_id"] == Flow.selected_course_id, car_id + ": selected course retained")
	_check(report["simulations"] == 1, car_id + ": one simulation")
	_check(report["cars"] == 8 and report["unique_ids"] == 8, car_id + ": eight unique cars")
	_check(report["cameras"] == 1 and report["current_cameras"] == 1, car_id + ": one current camera")
	_check(report["physics_objects"] == 0, car_id + ": zero physics objects")
	_check(report["hud_present"], car_id + ": HUD present")
	_check(report["participants"].size() == 8, car_id + ": eight participants reported")
	for participant in report["participants"]:
		var id := str(participant["participant_id"])
		if id == world.HUMAN_ID:
			_check(bool(participant["is_human"]), car_id + ": stable human participant")
		else:
			_check(participant["car_id"] == id.get_slice(".ai", 0), car_id + ": unchanged AI starter recipe " + id)


## Drives the human with the lab driver through RaceWorld's shared fixed-step
## path for the opening. After MIN_RUNNING_TICKS, pass the same lab command
## to the same simulation tick directly. The rest of the lap checks handling
## and race classification and does not need per-tick HUD or audio updates.
func _drive(world: RaceWorldScript, full_lap: bool) -> Dictionary:
	world.set_lab_driver(true)
	var sim := world.simulation
	var options: Dictionary = sim.initial_state()["options"]
	var deadline_s := float(options["standard_finish_deadline_seconds"])
	var limit := sim.state.safety_cap_tick + 1 if full_lap else MIN_RUNNING_TICKS
	var running_ticks := 0
	var countdown_ticks := 0
	var start_distance := -1.0
	var opening_max := 0.0
	var overall_max := 0.0
	var first_fast_tick := -1
	var first_fast_distance := -1.0
	var step_error := ""
	while running_ticks < limit and countdown_ticks <= MAX_COUNTDOWN_TICKS and not sim.state.is_finished:
		if sim.state.participant(world.HUMAN_ID).status != RaceState.ParticipantStatus.ACTIVE:
			break
		var was_running := sim.state.phase == RaceState.Phase.RUNNING
		if running_ticks < MIN_RUNNING_TICKS:
			world.advance_fixed_tick()
			step_error = world.last_step_error
		else:
			var step := sim._step_tick({
				world.HUMAN_ID: world._command_record(world._lab_command()),
			})
			if not bool(step.get("ok", false)):
				step_error = str(step.get("error", "step refused"))
		if not step_error.is_empty():
			break
		if not was_running:
			countdown_ticks += 1
			continue
		running_ticks += 1
		var runtime: RaceSimulation.CarRuntime = sim.cars[world.HUMAN_ID]
		var speed := runtime.car.speed_m_s()
		if start_distance < 0.0:
			start_distance = runtime.distance_m
		overall_max = maxf(overall_max, speed)
		if runtime.distance_m <= _opening_end_m:
			opening_max = maxf(opening_max, speed)
		if first_fast_tick < 0 and speed * KMH_PER_M_S > OPENING_MIN_SPEED_KMH:
			first_fast_tick = running_ticks
			first_fast_distance = runtime.distance_m
	var human := _human_result(sim)
	var human_runtime: RaceSimulation.CarRuntime = sim.cars[world.HUMAN_ID]
	return {
		"running_ticks": running_ticks, "extra_countdown_ticks": countdown_ticks,
		"start_distance_m": start_distance, "opening_end_m": _opening_end_m,
		"opening_max_speed_kmh": opening_max * KMH_PER_M_S, "max_speed_kmh": overall_max * KMH_PER_M_S,
		"first_150_kmh_running_tick": first_fast_tick, "first_150_kmh_distance_m": first_fast_distance,
		"lap_length_m": sim.progress.lap_length_m,
		"human_status": str(human.get("status", "missing")), "finish_time_s": human.get("finish_time_s"),
		"place": human.get("place"), "recoveries": human_runtime.recovery_count,
		"standard_deadline_s": deadline_s, "deadline_tick": sim.state.deadline_tick,
		"finish_tick": int(human.get("finish_tick", -1)), "step_error": step_error,
	}


## Gate codes a drive fails. Pure so the positive cars and the negative control
## are judged by the same rule.
func _gate_failures(drive: Dictionary, full_lap: bool) -> Array[String]:
	var found: Array[String] = []
	if not str(drive["step_error"]).is_empty():
		found.append("step-error")
	if int(drive["running_ticks"]) < MIN_RUNNING_TICKS:
		found.append("too-few-running-ticks")
	if float(drive["opening_max_speed_kmh"]) <= OPENING_MIN_SPEED_KMH:
		found.append("opening-not-above-150-kmh")
	if not full_lap:
		return found
	if drive["human_status"] != "finished":
		found.append("lap-not-finished")
	elif int(drive["deadline_tick"]) >= 0 and int(drive["finish_tick"]) > int(drive["deadline_tick"]):
		found.append("finish-after-standard-deadline")
	return found


func _human_result(sim: RaceSimulation) -> Dictionary:
	for result in sim.state.results()["entries"]:
		if bool(result["is_human"]):
			return result
	return {}


## The bound the lab enforces is read from the schema, so the schema stays the
## single declaration. A schema without the maximum fails the lab.
func _schema_drag_maximum() -> float:
	var node: Variant = JSON.parse_string(FileAccess.get_file_as_string(HANDLING_SCHEMA_PATH))
	for key in DRAG_SCHEMA_KEYS:
		if not node is Dictionary or not (node as Dictionary).has(key):
			return -1.0
		node = node[key]
	if not node is Dictionary or not (node as Dictionary).has("maximum"):
		return -1.0
	return float(node["maximum"])


## Riviera's first section is the tagged start straight between knots 0 and 1.
## The handles are checked collinear, so the straight ends at the anchor
## distance from station 0.
func _riviera_opening_end_m() -> float:
	var source: Variant = JSON.parse_string(FileAccess.get_file_as_string(RIVIERA_SOURCE_PATH))
	if not source is Dictionary or source.get("course_id") != RIVIERA_ID:
		return -1.0
	var sections: Array = source.get("sections", [])
	var knots: Array = source.get("knots", [])
	if sections.is_empty() or knots.size() < 2:
		return -1.0
	if not OPENING_SECTION_TAG in sections[0].get("feature_tags", []):
		return -1.0
	var start := _vector3(knots[0]["anchor"])
	var end := _vector3(knots[1]["anchor"])
	var direction := (end - start).normalized()
	for handle in [_vector3(knots[0]["handle_out"]), _vector3(knots[1]["handle_in"])]:
		if (handle - start).cross(direction).length() > 1e-6:
			return -1.0
	return start.distance_to(end)


func _vector3(values: Array) -> Vector3:
	return Vector3(float(values[0]), float(values[1]), float(values[2]))


## Negative control: put Longshot's former dimensionless drag back in the
## disposable stage and re-pin only its staged catalog hash, so selection still
## loads. The schema maximum and the driven gate must both refuse it.
func _drag_unit_regression() -> void:
	var label := "drag-unit-regression"
	var catalog_text := FileAccess.get_file_as_string(CAR_CATALOG_PATH)
	var source_text := FileAccess.get_file_as_string(REGRESSION_SOURCE_PATH)
	var pattern := RegEx.create_from_string("\"aerodynamic\":\\s*[0-9.eE+-]+")
	var mutated := pattern.sub(source_text, "\"aerodynamic\": " + REGRESSION_AUTHORED_DRAG)
	_check(mutated != source_text, label + ": staged drag literal replaced")
	_write(REGRESSION_SOURCE_PATH, mutated)
	var digest := HashingContext.new()
	digest.start(HashingContext.HASH_SHA256)
	digest.update(mutated.to_utf8_buffer())
	var mutated_sha := digest.finish().hex_encode()
	_mutate_catalog_entry(REGRESSION_CAR_ID, func(entry: Dictionary) -> void: entry["file_sha256"] = mutated_sha)
	Flow.selected_car_id = REGRESSION_CAR_ID
	var world := _standalone_world()
	var report := {"name": label, "initialized": world._initialized, "setup_error": world.setup_error}
	_check(world._initialized, label + ": regressed recipe still loads through the real catalog")
	if world._initialized:
		var source: Dictionary = JSON.parse_string(mutated)
		var drag := float(source["handling"]["drag"]["aerodynamic"])
		_check(drag > _drag_maximum, label + ": schema maximum refuses the dimensionless value")
		var drive := _drive(world, false)
		var gate := _gate_failures(drive, false)
		drive["gate_failures"] = gate
		report["drag_aerodynamic"] = drag
		report["sanity_drive"] = drive
		_check(int(drive["running_ticks"]) == MIN_RUNNING_TICKS, label + ": drove exactly %d running ticks" % MIN_RUNNING_TICKS)
		_check(gate.has("opening-not-above-150-kmh"), label + ": sanity gate refuses the regressed car")
	summary["negative_controls"].append(report)
	world.queue_free()
	await _settle(3)
	_check(_collect_worlds(root).is_empty() and _collect_cameras(root).is_empty(), label + ": world and camera torn down")
	_write(CAR_CATALOG_PATH, catalog_text)
	_write(REGRESSION_SOURCE_PATH, source_text)


func _negative(label: String, car_id: String, code: String, mutation: Callable = Callable()) -> void:
	Flow.selected_car_id = car_id
	var catalog_text := FileAccess.get_file_as_string(CAR_CATALOG_PATH)
	var source_text := FileAccess.get_file_as_string("res://content/cars/starter/sparrow.json")
	if mutation.is_valid():
		mutation.call()
	var world := _standalone_world()
	_check(not world._initialized, label + ": setup refused")
	_check(world.simulation == null and world._car_nodes.is_empty(), label + ": no silent fallback simulation or roster")
	_check(world.setup_error.contains(code), label + ": explicit " + code + " error")
	summary["negative_controls"].append({"name": label, "setup_error": world.setup_error, "initialized": world._initialized})
	world.queue_free()
	await _settle(3)
	_check(_collect_cameras(root).is_empty(), label + ": failed setup leaves no camera")
	_write(CAR_CATALOG_PATH, catalog_text)
	_write("res://content/cars/starter/sparrow.json", source_text)
	var moved := ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json.missing-source-control")
	if FileAccess.file_exists(moved):
		_check(DirAccess.rename_absolute(moved, ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json")) == OK, label + ": source restored")


func _standalone_world() -> RaceWorldScript:
	var world := load(RACE_PATH).instantiate() as RaceWorldScript
	root.add_child(world)
	world.set_physics_process(false)
	return world


func _stale_hash() -> void:
	_mutate_catalog(func(entry: Dictionary) -> void: entry["file_sha256"] = "0".repeat(64))


func _provisional_release() -> void:
	_mutate_catalog(func(entry: Dictionary) -> void: entry["release_included"] = true)


func _mutate_catalog(mutator: Callable) -> void:
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CAR_CATALOG_PATH))
	mutator.call(document["entries"][0])
	_write(CAR_CATALOG_PATH, JSON.stringify(document))


func _mutate_catalog_entry(car_id: String, mutator: Callable) -> void:
	var document: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(CAR_CATALOG_PATH))
	var found := false
	for entry: Dictionary in document["entries"]:
		if entry["car_id"] == car_id:
			mutator.call(entry)
			found = true
	_check(found, "control catalog entry exists: " + car_id)
	_write(CAR_CATALOG_PATH, JSON.stringify(document))


func _missing_source() -> void:
	var path := ProjectSettings.globalize_path("res://content/cars/starter/sparrow.json")
	var moved := path + ".missing-source-control"
	_check(DirAccess.rename_absolute(path, moved) == OK, "missing-source: source moved")
	summary["missing_source_path"] = path
	summary["missing_source_moved"] = moved


## Negative control for the Quick Race garage gate (0bb37a7): with the default
## profile, which owns only the three starters, the real menu refuses a reward
## car with a visible reason and stays on the menu.
func _garage_locked_car() -> void:
	var label := "garage-locked-car"
	var locked_id := "car.trailbox"
	change_scene_to_file(MENU_PATH)
	var loaded := await _wait_for_scene(MENU_PATH)
	_check(loaded, label + ": real menu loaded")
	if not loaded:
		return
	var menu := current_scene
	var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
	var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
	var status := menu.get_node_or_null("Center/Panel/Content/RaceCourses/CarStatus") as Label
	var index := -1
	if option != null:
		for item in option.item_count:
			if option.get_item_metadata(item) == locked_id:
				index = item
	_check(index >= 0 and button != null and status != null, label + ": menu car controls exist")
	if index < 0 or button == null or status == null:
		return
	var sealed := ProfileSchemaV2.seal(ProfileSchemaV2.default_profile())
	_check(sealed.ok and not sealed.profile["unlocked_car_ids"].has(locked_id), label + ": default profile does not own " + locked_id)
	if not sealed.ok:
		return
	menu._apply_profile(sealed.profile)
	menu._publish_profile_snapshot(false)
	menu._guest = true
	option.select(index)
	button.pressed.emit()
	await _settle(10)
	_check(current_scene == menu and _collect_worlds(root).is_empty(), label + ": Quick Race stays on the menu")
	_check(status.visible and status.text.contains("cars in your garage"), label + ": visible garage refusal: " + status.text)
	summary["negative_controls"].append({"name": label, "car_id": locked_id, "status": status.text})


func _invalid_menu_catalog() -> void:
	var path := ProjectSettings.globalize_path(CAR_CATALOG_PATH)
	var moved := path + ".invalid-menu-control"
	_check(DirAccess.rename_absolute(path, moved) == OK, "invalid-menu: catalog moved")
	change_scene_to_file(MENU_PATH)
	var loaded := await _wait_for_scene(MENU_PATH)
	_check(loaded, "invalid-menu: real menu still loads")
	if loaded:
		var menu := current_scene
		var option := menu.get_node_or_null("Center/Panel/Content/RaceCourses/Car") as OptionButton
		var button := menu.get_node_or_null("Center/Panel/RaceGrayboxButton") as Button
		var status := menu.get_node_or_null("Center/Panel/Content/RaceCourses/CarStatus") as Label
		_check(option != null and option.disabled and option.item_count == 0, "invalid-menu: selection visibly disabled")
		_check(button != null and button.disabled, "invalid-menu: race entry disabled")
		_check(status != null and status.visible and status.text.contains("Car catalog unavailable"), "invalid-menu: visible failure reason")
		_check(DirAccess.rename_absolute(moved, path) == OK, "invalid-menu: catalog restored")
	summary["negative_controls"].append({"name": "invalid-menu-catalog", "initialized": false})


func _expected_visual(car_id: String) -> String:
	return "starter_lod" if not _manifest_record(car_id).is_empty() else "dimension_graybox"


func _manifest_record(car_id: String) -> Dictionary:
	for record in _manifest["cars"]:
		if record["asset_id"] == car_id:
			return record
	return {}


func _write(path: String, text: String) -> void:
	var file := FileAccess.open(path, FileAccess.WRITE)
	_check(file != null, "control write opened: " + path)
	if file != null:
		file.store_string(text)
		file.close()


func _collect_worlds(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	if node.get_script() == RaceWorldScript:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_worlds(child))
	return found


func _collect_cameras(node: Node) -> Array[Node]:
	var found: Array[Node] = []
	if node is Camera3D:
		found.append(node)
	for child in node.get_children():
		found.append_array(_collect_cameras(child))
	return found


func _wait_for_scene(path: String) -> bool:
	for _i in range(240):
		if current_scene != null and current_scene.scene_file_path == path:
			return true
		await process_frame
	return false


func _settle(frames: int) -> void:
	for _i in range(frames):
		await process_frame


func _finish() -> void:
	summary.merge({
		"schema": "roadstorm.race_world_car_selection.v1", "pass": failures.is_empty(),
		"checks": checks, "checks_failed": failures.size(), "failures": failures,
		"user_data_path": ProjectSettings.globalize_path("user://"),
		"limitations": [
			"Headless dummy renderer/audio; synthetic menu signals and lab driver, not human input.",
			"Kinematic graybox only; no handling, final-art, M5/M7 or release acceptance.",
			"Top-speed sanity gate: full-throttle lab driver on Riviera only; a unit-error tripwire, not pace, balance or handling evidence.",
		],
	})
	print("RACE_WORLD_CAR_RESULT ", JSON.stringify(summary))
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--summary-out="):
			_write(argument.trim_prefix("--summary-out="), JSON.stringify(summary))
	quit(0 if failures.is_empty() else 1)
