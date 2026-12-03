extends SceneTree
## Real-Jolt paired-contact validator. No motor or adapter is instantiated.
## Optional one user argument is a bounded JSON capture path.

const LabScript = preload("res://src/laboratory/two_car_lab.gd")
const ProducerScript = preload("res://src/simulation/car_car_impact_producer.gd")
const EventScript = preload("res://src/simulation/impact_event.gd")
const CAPTURE_LIMIT := 262144

var checks := 0
var failures: Array[String] = []
var captures: Array[Dictionary] = []
var recipes: Array[Dictionary] = []
var case_count := 0
var negative_controls := 0
var first_runs: Dictionary = {}


func _initialize() -> void:
	_run.call_deferred()


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)


func _run() -> void:
	check(str(ProjectSettings.get_setting("physics/3d/physics_engine")) == "Jolt Physics", "backend is Jolt Physics")
	var scenarios := _scenarios()
	for scenario in scenarios:
		case_count += 1
		var lab = LabScript.JoltPairedContactLab.build(self)
		var result: Dictionary = await lab.run(self, scenario)
		_check_scenario(lab, scenario, result)
		first_runs[scenario.id] = result
		if scenario.id == "offset":
			_check_negative_controls(lab)
		recipes.append(_recipe(scenario))
		captures.append(result)
		lab.root.free()
		await physics_frame
	case_count += 1
	await _suppressed_control()
	await _replay_control(scenarios)
	_check_capture()
	_write_capture()
	for capture in captures:
		print("JOLT_PAIRED_RESULT ", JSON.stringify(capture))
	var summary := {
		"schema": "roadstorm.jolt_paired_contact.summary.v1",
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"engine": Engine.get_version_info()["string"],
		"cases": case_count,
		"negative_controls": negative_controls,
		"checks": checks,
		"checks_failed": failures.size(),
		"pass": failures.is_empty(),
		"world_count": 1,
		"bodies_per_world": 2,
		"adapters": 0,
		"motors": 0,
		"witness_sources": ["pinned_jolt_swept_character_body"],
		"capture_bytes": JSON.stringify(captures).length(),
		"full_m1_8_acceptance": false,
		"full_m4_5_acceptance": false,
		"cross_platform_determinism": false,
		"gameplay_fairness": false,
		"release_readiness": false,
	}
	print("JOLT_PAIRED_SUMMARY ", JSON.stringify(summary))
	print("JOLT_PAIRED_FAILURES ", JSON.stringify(failures))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)


func _scenarios() -> Array:
	var result: Array = []
	result.append(_scenario("rear_end", Vector2(0, 0), Vector2(0, 4.6), Vector2(0, 12), Vector2(0, -4), 0, 1, 24))
	result.append(_scenario("side_swipe", Vector2(-1.3, 0), Vector2(1.3, 0), Vector2(10, 0), Vector2(-10, 0), 3, 2, 24))
	result.append(_scenario("offset", Vector2(-0.55, 0), Vector2(0.55, 4.9), Vector2(0, 12), Vector2(0, -4), 0, 1, 12))
	result.append(_scenario("persistent", Vector2(0, 0), Vector2(0, 4.5), Vector2(0, 12), Vector2(0, -4), 0, 1, 36))
	var repeated = _scenario("repeated", Vector2(0, 0), Vector2(0, 4.6), Vector2(0, 12), Vector2(0, -4), 0, 1, 40)
	repeated.release_tick = 14
	repeated.release_ticks = 10
	repeated.release_velocity_a = Vector2(0, -12)
	repeated.release_velocity_b = Vector2(0, 4)
	result.append(repeated)
	return result


func _scenario(id: String, a: Vector2, b: Vector2, va: Vector2, vb: Vector2, ra: int, rb: int, ticks: int):
	var scenario = LabScript.JoltPairedContactLab.Scenario.new()
	scenario.id = id
	scenario.origin_a = a
	scenario.origin_b = b
	scenario.velocity_a = va
	scenario.velocity_b = vb
	scenario.region_a = ra
	scenario.region_b = rb
	scenario.ticks = ticks
	return scenario


func _check_scenario(lab, scenario, result: Dictionary) -> void:
	var prefix: String = scenario.id
	check(bool(result["pass"]), prefix + ".pass:" + String(result["failure"]))
	check(lab.bodies.size() == 2, prefix + ".exactly_two_bodies")
	check(int(result["contact_ticks"]) > 0, prefix + ".real_contact")
	var expected_epochs := 2 if scenario.id == "repeated" else 1
	var expected_events := 4 if scenario.id == "repeated" else 2
	check(int(result["contact_epochs"]) == expected_epochs, prefix + ".contact_epochs")
	check(lab.ledger.event_count() == expected_events, prefix + ".record_count")
	var events: Array = result["events"]
	check(events.size() == expected_events, prefix + ".event_count")
	if events.size() == 2:
		var a: Dictionary = events[0]
		var b: Dictionary = events[1]
		check(a["event_id"] != b["event_id"], prefix + ".distinct_event_ids")
		check(a["contact_id"] == b["contact_id"], prefix + ".shared_contact_id")
		check(a["region"] == EventScript.REGION_NAMES[scenario.region_a], prefix + ".region_a")
		check(b["region"] == EventScript.REGION_NAMES[scenario.region_b], prefix + ".region_b")
		check(a["committed"] and b["committed"], prefix + ".committed")
		check(float(a["severity_m_s"]) > 0.1 and is_finite(float(a["severity_m_s"])), prefix + ".severity_a")
		check(float(b["severity_m_s"]) > 0.1 and is_finite(float(b["severity_m_s"])), prefix + ".severity_b")
		check(_finite_array(a["post_contact_velocity_world_m_s"]), prefix + ".finite_post_a")
		check(_finite_array(b["post_contact_velocity_world_m_s"]), prefix + ".finite_post_b")
		check(_finite_array(a["contact_normal_world_m"]), prefix + ".finite_normal")
		check(LabScript.JoltPairedContactLab.witness_control_error(lab.control_witness()).is_empty(), prefix + ".point_inside_both_hulls")
	var samples: Array = result["samples"]
	check(samples.size() == mini(int(result["ticks"]), 64), prefix + ".bounded_samples")
	var first: Dictionary = samples[0] if samples.size() > 0 else {}
	check(Vector2(float(first.get("a", {}).get("position", [0, 0, 100])[0]), float(first.get("a", {}).get("position", [0, 0, 100])[2])).distance_to(Vector2(scenario.origin_a.x, -scenario.origin_a.y)) > 0.001, prefix + ".a_advanced")
	check(Vector2(float(first.get("b", {}).get("position", [0, 0, 100])[0]), float(first.get("b", {}).get("position", [0, 0, 100])[2])).distance_to(Vector2(scenario.origin_b.x, -scenario.origin_b.y)) > 0.001, prefix + ".b_advanced")
	for sample in samples:
		var pa: Array = sample["a"]["position"]
		var pb: Array = sample["b"]["position"]
		check(_finite_array(pa) and _finite_array(pb), prefix + ".finite_pose")
		var distance := Vector2(float(pa[0]) - float(pb[0]), float(pa[2]) - float(pb[2])).length()
		var intentional_release: bool = scenario.id == "repeated" and int(sample["tick"]) > 14 and int(sample["tick"]) <= 25
		check(intentional_release or distance < 6.1, prefix + ".no_tunneling")
		check(absf(float(pa[1]) - 0.5) < 0.02 and absf(float(pb[1]) - 0.5) < 0.02, prefix + ".ground_envelope")
	if scenario.id == "persistent":
		check(int(result["contact_ticks"]) >= 12, "persistent.sustained_contact")
		check(lab.contact_ticks > lab.events.size() / 2, "persistent.coalesced_publication")
		check(int(result["contact_epochs"]) == 1, "persistent.no_duplicate_ids")
	if scenario.id == "repeated":
		check(int(result["contact_epochs"]) == 2, "repeated.two_contact_epochs")
		check(events.size() == 4, "repeated.four_records")
		var ids := {}
		if events.size() == 4:
			for event in events:
				ids[event["contact_id"]] = true
		check(ids.size() == 2, "repeated.distinct_contact_ids")
		check(events[0]["contact_id"] != events[2]["contact_id"], "repeated.stable_distinct_ids")


func _check_negative_controls(lab) -> void:
	var witness = lab.control_witness()
	check(witness != null, "negative.real_witness_available")
	if witness == null:
		return
	check(not LabScript.JoltPairedContactLab.witness_control_error(null).is_empty(), "negative.missing_witness_detected")
	negative_controls += 1
	check(not LabScript.JoltPairedContactLab.witness_control_error(witness, true, 0, 1).is_empty(), "negative.swapped_bodies_detected")
	negative_controls += 1
	var nonfinite = lab.control_witness()
	nonfinite.frame_a.origin.x = INF
	check(not LabScript.JoltPairedContactLab.witness_control_error(nonfinite).is_empty(), "negative.nonfinite_transform_detected")
	negative_controls += 1
	var duplicate = ProducerScript.produce(witness, LabScript.JoltPairedContactLab.CAR_A, LabScript.JoltPairedContactLab.CAR_B, "same", "same", "duplicate", 1)
	check(duplicate.is_refused() and duplicate.events.is_empty(), "negative.duplicate_ids_refused")
	negative_controls += 1
	var before := _simulation_digest(lab)
	var scratch := EventScript.Ledger.new()
	var outcome := ProducerScript.produce(witness, LabScript.JoltPairedContactLab.CAR_A, LabScript.JoltPairedContactLab.CAR_B, "cosmetic.a", "cosmetic.b", "cosmetic", lab.tick)
	var published := ProducerScript.publish(outcome.events, scratch)
	check(published.size() == 2 and all_published(published), "cosmetic.presentation_only_publication")
	check(_simulation_digest(lab) == before, "cosmetic.no_simulation_mutation")
	for event in scratch.all_events():
		var copy = event.copy()
		copy.severity_m_s = 999.0
	check(_simulation_digest(lab) == before, "cosmetic.consumer_copy_isolated")


func _replay_control(scenarios: Array) -> void:
	for scenario in scenarios:
		case_count += 1
		var lab = LabScript.JoltPairedContactLab.build(self)
		var result: Dictionary = await lab.run(self, scenario)
		var first: Dictionary = first_runs[scenario.id]
		check(bool(result["pass"]), scenario.id + ".replay_pass")
		check(result["events"] == first["events"], scenario.id + ".replay_events_exact")
		check(result["samples"] == first["samples"], scenario.id + ".replay_samples_exact")
		check(result["ledger_digest"] == first["ledger_digest"], scenario.id + ".replay_ledger_exact")
		lab.root.free()
		await physics_frame


func _suppressed_control() -> void:
	var scenario = _scenario("suppressed", Vector2(0, 0), Vector2(0, 4.6), Vector2(0, 12), Vector2.ZERO, 0, 1, 8)
	scenario.collision_enabled = false
	scenario.expect_contact = false
	var lab = LabScript.JoltPairedContactLab.build(self)
	var result: Dictionary = await lab.run(self, scenario)
	check(bool(result["pass"]), "negative.suppressed_contact_no_events")
	check(int(result["contact_ticks"]) == 0 and lab.events.is_empty(), "negative.suppressed_contact_detected")
	negative_controls += 1
	captures.append(result)
	lab.root.free()


func _simulation_digest(lab) -> String:
	var values := []
	for index in range(2):
		values.append([lab.bodies[index].global_transform, lab.states[index].position_m, lab.states[index].velocity_m_s])
	return str(values)


func _recipe(scenario) -> Dictionary:
	return {
		"id": scenario.id, "dt": 1.0 / 60.0,
		"origin_a": [scenario.origin_a.x, scenario.origin_a.y],
		"origin_b": [scenario.origin_b.x, scenario.origin_b.y],
		"velocity_a": [scenario.velocity_a.x, scenario.velocity_a.y],
		"velocity_b": [scenario.velocity_b.x, scenario.velocity_b.y],
		"hull": [1.8, 1.0, 3.8], "ticks": scenario.ticks,
		"substep_max_m": 0.25, "collision_enabled": scenario.collision_enabled,
		"release_tick": scenario.release_tick, "release_ticks": scenario.release_ticks,
		"release_velocity_a": [scenario.release_velocity_a.x, scenario.release_velocity_a.y],
		"release_velocity_b": [scenario.release_velocity_b.x, scenario.release_velocity_b.y],
	}


func _check_capture() -> void:
	check(captures.size() == 6, "capture.all_cases")
	check(JSON.stringify(captures).length() <= CAPTURE_LIMIT, "capture.bounded_size")
	for result in captures:
		check((result["samples"] as Array).size() <= 64, "capture.per_case_sample_bound")
		check((result["events"] as Array).size() <= 4, "capture.per_case_event_bound")


func _write_capture() -> void:
	var args := OS.get_cmdline_user_args()
	if args.is_empty():
		return
	var path := ProjectSettings.globalize_path(args[0])
	var sources := {}
	for source in [
		"src/laboratory/two_car_lab.gd",
		"src/simulation/car_car_impact_producer.gd",
		"src/simulation/impact_event.gd",
		"tools/car_car_impact_lab/validate_jolt_paired_contact_lab.gd",
	]:
		sources[source] = FileAccess.get_sha256(source)
	var recipe_text := JSON.stringify(recipes)
	var document := {
		"schema": "roadstorm.jolt_paired_contact.capture.v1",
		"engine": Engine.get_version_info()["string"],
		"backend": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"sources_sha256": sources,
		"recipe_sha256": recipe_text.sha256_text(),
		"recipes": recipes,
		"results": captures,
		"limits": {"max_cases": 6, "samples_per_case": 64, "events_per_case": 4, "bytes": CAPTURE_LIMIT},
	}
	var text := JSON.stringify(document, "\t")
	check(text.length() <= CAPTURE_LIMIT, "capture.document_bounded")
	if text.length() > CAPTURE_LIMIT:
		return
	var file := FileAccess.open(path, FileAccess.WRITE)
	check(file != null, "capture.file_opened")
	if file != null:
		file.store_string(text)
		file.close()
		check(FileAccess.get_file_as_string(path) == text, "capture.exact_round_trip")


func _finite_array(value) -> bool:
	if value is Vector3:
		return is_finite(value.x) and is_finite(value.y) and is_finite(value.z)
	for item in value:
		if not is_finite(float(item)):
			return false
	return true


func all_published(outcomes: Array) -> bool:
	for outcome in outcomes:
		if not outcome.is_published():
			return false
	return true
