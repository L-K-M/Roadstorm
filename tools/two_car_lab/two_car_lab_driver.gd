extends Node
## Headless M1.8 two-car integration validator.
##
## Runs two real DriveLab cars through the committed adapter into three
## authored contact scenarios plus a no-contact control, feeds the committed
## `CarCarImpactProducer` from the same-tick adapter witnesses, and prints one
## machine-readable `TWO_CAR_LAB_RESULT <json>` per case plus a final
## `TWO_CAR_LAB_SUMMARY`.
##
## Scope: two-car integration and impact publication only. The adapter still
## resolves each car independently, so this is not a mutual-impulse resolver,
## not cosmetic damage, and not M1.8 or M1 acceptance.

const TwoCarLabScript = preload("res://src/laboratory/two_car_lab.gd")
const ChecksScript = preload("res://tools/two_car_lab/two_car_lab_checks.gd")
const ProducerScript = preload("res://src/simulation/car_car_impact_producer.gd")
const AdapterScript = preload("res://src/simulation/motor_body_adapter.gd")
const ImpactEventScript = preload("res://src/simulation/impact_event.gd")

const VECTOR_TOLERANCE := 1.0e-5
const NORMAL_TOLERANCE := 1.0e-4

var checks := ChecksScript.new()
var scenarios: Array[TwoCarLab.Scenario] = []
var _results: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _run() -> void:
	scenarios = checks.make_scenarios()
	await _case_contact_pairs()
	await _case_no_contact_control()
	await _case_witness_authority()
	await _case_deterministic_replay()
	await _case_ledger_retention()
	for case_result in _results:
		print("TWO_CAR_LAB_RESULT ", JSON.stringify(case_result))
	var total_checks := 0
	var total_failures := 0
	var failed_cases := 0
	for result in _results:
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		if not bool(result["pass"]):
			failed_cases += 1
	var summary := {
		"schema": "roadstorm.two_car_lab.summary.v1",
		"cases": _results.size(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"failed_cases": failed_cases,
		"pass": failed_cases == 0,
		"witness_sources": ["real_drive_lab_adapter"],
		"synthetic_witnesses": false,
		"same_tick_two_adapter_witnesses": true,
		"multi_car_resolver": false,
		"full_m1_8_acceptance": false,
		"m1_acceptance": false,
	}
	print("TWO_CAR_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", total_checks, " CHECKS_FAILED=", total_failures)
	get_tree().quit(0 if failed_cases == 0 else 1)


# --- Cases ------------------------------------------------------------------


func _case_contact_pairs() -> void:
	var labels := [
		ChecksScript.HEAD_ON,
		ChecksScript.REAR_END,
		ChecksScript.SIDE,
	]
	for label in labels:
		checks = ChecksScript.new()
		var scenario := _find(label)
		var entry := await _execute(scenario)
		var result: Dictionary = entry["result"]
		_check_contact_pair(result, scenario)
		_results.append(_case_result(label, result, entry))
		await _teardown(entry)


func _case_no_contact_control() -> void:
	checks = ChecksScript.new()
	var scenario := _find(ChecksScript.NO_CONTACT)
	var entry := await _execute(scenario)
	var result: Dictionary = entry["result"]
	checks.check(bool(result["pass"]), "control.pass")
	checks.check(
		result["failure_reason"].is_empty(),
		"control.no_failure_reason"
	)
	checks.check(
		int(result["ledger_events"]) == 0,
		"control.no_published_events"
	)
	checks.check(
		int(result["ticks"]) >= 100,
		"control.ran_the_authored_tick_budget"
	)
	checks.check(
		int(result["publishable_ticks"]) == 0,
		"control.no_adapter_witness_tick"
	)
	var telemetry: Dictionary = result["telemetry"]
	checks.check(
		not bool(telemetry.get("any_control_witness", true)),
		"control.no_witness_flag"
	)
	_results.append(_case_result(ChecksScript.NO_CONTACT, result, entry))
	await _teardown(entry)


func _case_witness_authority() -> void:
	checks = ChecksScript.new()
	var labels := [
		ChecksScript.HEAD_ON,
		ChecksScript.REAR_END,
		ChecksScript.SIDE,
	]
	var last_entry := {}
	var last_result := {}
	for label in labels:
		var scenario := _find(label)
		var entry := await _execute(scenario)
		var result: Dictionary = entry["result"]
		var lab = entry["lab"]
		var prefix := "authority.%s" % label
		checks.check(bool(result["pass"]), prefix + ".scenario_pass")
		if not bool(result["pass"]) or lab == null:
			await _teardown(entry)
			continue
		last_entry = entry
		last_result = result
		var adapter_a = lab.car_a.last_result
		var adapter_b = lab.car_b.last_result
		var event_a: ImpactEvent = lab.published_a
		var event_b: ImpactEvent = lab.published_b
		checks.check(
			adapter_a != null and adapter_b != null,
			prefix + ".both_adapter_results"
		)
		if adapter_a == null or adapter_b == null:
			await _teardown(entry)
			continue
		checks.check(
			bool(adapter_a.has_wall_response_witness)
			and bool(adapter_b.has_wall_response_witness),
			prefix + ".both_response_witnesses"
		)
		var severity_a := ImpactEventScript.stable_norm(
			adapter_a.wall_pre_response_velocity_world_m_s
			- adapter_a.wall_post_response_velocity_world_m_s
		)
		var severity_b := ImpactEventScript.stable_norm(
			adapter_b.wall_pre_response_velocity_world_m_s
			- adapter_b.wall_post_response_velocity_world_m_s
		)
		checks.check_exact_float(
			event_a.severity_m_s, severity_a,
			prefix + ".a_severity_from_adapter"
		)
		checks.check_exact_float(
			event_b.severity_m_s, severity_b,
			prefix + ".b_severity_from_adapter"
		)
		checks.check_vector_exact(
			event_a.post_contact_velocity_world_m_s,
			AdapterScript.road_vector_to_world(lab.car_a.state.velocity_m_s),
			prefix + ".a_post_velocity_committed"
		)
		checks.check_vector_exact(
			event_b.post_contact_velocity_world_m_s,
			AdapterScript.road_vector_to_world(lab.car_b.state.velocity_m_s),
			prefix + ".b_post_velocity_committed"
		)
		var projected_a := _road_plane_unit(adapter_a.wall_contact_normal)
		checks.check_vector_close(
			event_a.contact_normal_world_m, projected_a, NORMAL_TOLERANCE,
			prefix + ".a_normal_is_projected_adapter_normal"
		)
		checks.check_vector_close(
			event_b.contact_normal_world_m, -projected_a, NORMAL_TOLERANCE,
			prefix + ".b_normal_is_negated_projection"
		)
		checks.check(
			int(event_a.tick_index) == int(lab.tick_index)
			and int(event_b.tick_index) == int(lab.tick_index),
			prefix + ".records_use_commit_tick"
		)
		await _teardown(entry)
	_results.append(_case_result("witness_authority", last_result, last_entry))


func _case_deterministic_replay() -> void:
	checks = ChecksScript.new()
	var scenario := _find(ChecksScript.HEAD_ON)
	var first := await _execute(scenario)
	await _teardown(first)
	var second := await _execute(scenario)
	var first_result: Dictionary = first["result"]
	var second_result: Dictionary = second["result"]
	checks.check(bool(first_result["pass"]), "replay.first_run_pass")
	checks.check(bool(second_result["pass"]), "replay.second_run_pass")
	if not bool(first_result["pass"]):
		checks.check(false, "replay.first_failure:%s" % first_result["failure_reason"])
	if not bool(second_result["pass"]):
		checks.check(false, "replay.second_failure:%s" % second_result["failure_reason"])
	checks.check(
		int(first_result["contact_tick"]) == int(second_result["contact_tick"]),
		"replay.same_contact_tick"
	)
	checks.check(
		first_result["events"] == second_result["events"],
		"replay.identical_event_payloads"
	)
	checks.check_exact_float(
		float(first_result["contact_tick"]), float(second_result["contact_tick"]),
		"replay.contact_tick_numeric"
	)
	checks.check(
		first_result["witness"] == second_result["witness"],
		"replay.identical_witness_payloads"
	)
	checks.check(
		first_result["ledger_digest"] == second_result["ledger_digest"],
		"replay.identical_ledger_content"
	)
	checks.check_exact_float(
		float(first_result["severity_a"]), float(second_result["severity_a"]),
		"replay.exact_severity_a"
	)
	checks.check_exact_float(
		float(first_result["severity_b"]), float(second_result["severity_b"]),
		"replay.exact_severity_b"
	)
	_results.append(_case_result("deterministic_replay", second_result, second))
	await _teardown(second)


func _case_ledger_retention() -> void:
	checks = ChecksScript.new()
	var scenario := _find(ChecksScript.HEAD_ON)
	var entry := await _execute(scenario)
	var result: Dictionary = entry["result"]
	var lab = entry["lab"]
	checks.check(bool(result["pass"]), "ledger.scenario_pass")
	if not bool(result["pass"]) or lab == null or lab.ledger == null:
		_results.append(_case_result("ledger_retention", result, entry))
		await _teardown(entry)
		return
	var ledger: ImpactEvent.Ledger = lab.ledger
	checks.check(int(ledger.event_count()) == 2, "ledger.retains_two_records")
	checks.check(
		ledger.find_by_id(lab.event_id_a) != null
		and ledger.find_by_id(lab.event_id_b) != null,
		"ledger.retains_both_ids"
	)
	var retained_a := ledger.find_by_id(lab.event_id_a)
	var retained_b := ledger.find_by_id(lab.event_id_b)
	if retained_a != null and retained_b != null:
		checks.check(
			retained_a.primary_car_id != retained_b.primary_car_id,
			"ledger.distinct_primary_perspectives"
		)
		checks.check(
			retained_a.is_opposite_perspective(retained_b)
			and retained_b.is_opposite_perspective(retained_a),
			"ledger.records_are_complementary"
		)
		checks.check(
			retained_a.same_payload(lab.published_a)
			and retained_b.same_payload(lab.published_b),
			"ledger.round_trips_both_payloads"
		)
	# An identical retry coalesces both perspectives without adding records.
	var retry_outcomes := ProducerScript.publish(
		[lab.published_a.copy(), lab.published_b.copy()], ledger
	)
	var all_coalesced := true
	for outcome in retry_outcomes:
		if not outcome.is_coalesced():
			all_coalesced = false
	checks.check(all_coalesced, "ledger.identical_retry_coalesces")
	checks.check(int(ledger.event_count()) == 2, "ledger.retry_keeps_two_records")
	# A fresh event ID for the same contact/primary pair is a duplicate
	# perspective and must be refused while the retained records survive.
	var digest_before := ledger.content_digest()
	if lab.last_witness != null:
		var reused := ProducerScript.produce(
			lab.last_witness, TwoCarLabScript.CAR_ID_A, TwoCarLabScript.CAR_ID_B,
			"two_car_lab.reuse.a", "two_car_lab.reuse.b", lab.contact_id,
			lab.tick_index
		)
		checks.check(reused.is_ok(), "ledger.reuse_builds")
		if reused.is_ok():
			var reuse_outcomes := ProducerScript.publish(reused.events, ledger)
			var all_refused := true
			for outcome in reuse_outcomes:
				if not outcome.is_refused():
					all_refused = false
			checks.check(all_refused, "ledger.duplicate_perspective_refused")
			checks.check(
				int(ledger.event_count()) == 2,
				"ledger.duplicate_refusal_keeps_two_records"
			)
			checks.check(
				ledger.content_digest() == digest_before,
				"ledger.duplicate_refusal_preserves_content"
			)
	_results.append(_case_result("ledger_retention", result, entry))
	await _teardown(entry)


# --- Shared assertions ------------------------------------------------------


func _check_contact_pair(result: Dictionary, scenario: TwoCarLab.Scenario) -> void:
	var prefix := scenario.label
	checks.check(bool(result["pass"]), prefix + ".pass")
	checks.check(
		result["failure_reason"].is_empty(), prefix + ".no_failure_reason"
	)
	checks.check(result["diagnostic"].is_empty(), prefix + ".no_diagnostic")
	checks.check(
		int(result["contact_tick"]) > 0, prefix + ".contacted_after_start"
	)
	checks.check(
		int(result["ledger_events"]) == 2, prefix + ".ledger_retains_pair"
	)
	checks.check(
		not String(result["contact_id"]).is_empty(), prefix + ".shared_contact_id"
	)
	var events: Array = result["events"]
	checks.check(events.size() == 2, prefix + ".exactly_two_records")
	if events.size() != 2:
		return
	var event_a: Dictionary = events[0]
	var event_b: Dictionary = events[1]
	checks.check(
		String(event_a["event_id"]) != String(event_b["event_id"]),
		prefix + ".distinct_event_ids"
	)
	checks.check(
		String(event_a["contact_id"]) == String(event_b["contact_id"]),
		prefix + ".same_contact_id"
	)
	checks.check(
		String(event_a["other_car_id"]) == TwoCarLabScript.CAR_ID_B
		and String(event_b["other_car_id"]) == TwoCarLabScript.CAR_ID_A,
		prefix + ".reciprocal_other_ids"
	)
	checks.check(
		int(event_a["tick_index"]) == int(event_b["tick_index"]),
		prefix + ".same_tick"
	)
	checks.check(
		int(event_a["tick_index"]) == int(result["contact_tick"]),
		prefix + ".record_tick_matches_contact"
	)
	checks.check(
		bool(event_a["committed"]) and bool(event_b["committed"]),
		prefix + ".records_committed"
	)
	# The scenario stores enum ordinals; compare through the published names.
	checks.check_string(
		String(event_a["region"]), _region_name(scenario.expected_region_a),
		prefix + ".region_a"
	)
	checks.check_string(
		String(event_b["region"]), _region_name(scenario.expected_region_b),
		prefix + ".region_b"
	)
	_check_grounding(result, scenario, prefix)
	var normal_a := event_a["contact_normal_world_m"] as Vector3
	var normal_b := event_b["contact_normal_world_m"] as Vector3
	checks.check_vector_finite(normal_a, prefix + ".normal_a_finite")
	checks.check_vector_finite(normal_b, prefix + ".normal_b_finite")
	checks.check_close(
		ImpactEvent.stable_norm(normal_a) - 1.0, 0.0, 1.0e-4,
		prefix + ".normal_a_unit"
	)
	checks.check_close(
		ImpactEvent.stable_norm(normal_b) - 1.0, 0.0, 1.0e-4,
		prefix + ".normal_b_unit"
	)
	checks.check_close(normal_a.y, 0.0, 1.0e-6, prefix + ".normal_a_road_plane")
	checks.check_close(normal_b.y, 0.0, 1.0e-6, prefix + ".normal_b_road_plane")
	checks.check_close(
		normal_a.dot(normal_b) + 1.0, 0.0, 1.0e-4,
		prefix + ".normals_opposite"
	)
	checks.check(
		float(event_a["severity_m_s"]) >= 0.0
		and is_finite(float(event_a["severity_m_s"])),
		prefix + ".severity_a_nonnegative_finite"
	)
	checks.check(
		float(event_b["severity_m_s"]) >= 0.0
		and is_finite(float(event_b["severity_m_s"])),
		prefix + ".severity_b_nonnegative_finite"
	)


func _check_grounding(
	result: Dictionary, scenario: TwoCarLab.Scenario, prefix: String
) -> void:
	var witness: Dictionary = result["witness"]
	if not witness.has("contact_point_local_a") \
			or not witness.has("contact_point_local_b"):
		checks.check(false, prefix + ".local_points_reported")
		return
	var local_a := witness["contact_point_local_a"] as Vector3
	var local_b := witness["contact_point_local_b"] as Vector3
	_check_one_grounding(
		local_a, scenario.expected_region_a, prefix + ".a"
	)
	_check_one_grounding(
		local_b, scenario.expected_region_b, prefix + ".b"
	)


func _check_one_grounding(local: Vector3, region: int, prefix: String) -> void:
	# Hull envelope of both laboratory cars.
	var half := Vector3(0.9, 0.5, 1.9)
	var tolerance := 0.03
	checks.check(
		absf(local.x) <= half.x + tolerance
		and absf(local.y) <= half.y + tolerance
		and absf(local.z) <= half.z + tolerance,
		prefix + "_point_inside_hull"
	)
	var lateral := absf(local.x) / half.x
	var longitudinal := absf(local.z) / half.z
	match region:
		ImpactEvent.ContactRegion.FRONT:
			checks.check(local.z < 0.0, prefix + "_front_sign")
			checks.check(longitudinal >= lateral, prefix + "_front_dominant")
		ImpactEvent.ContactRegion.REAR:
			checks.check(local.z > 0.0, prefix + "_rear_sign")
			checks.check(longitudinal >= lateral, prefix + "_rear_dominant")
		ImpactEvent.ContactRegion.RIGHT:
			checks.check(local.x > 0.0, prefix + "_right_sign")
			checks.check(lateral > longitudinal, prefix + "_right_dominant")
		ImpactEvent.ContactRegion.LEFT:
			checks.check(local.x < 0.0, prefix + "_left_sign")
			checks.check(lateral > longitudinal, prefix + "_left_dominant")


func _region_name(region: int) -> String:
	match region:
		ImpactEvent.ContactRegion.FRONT:
			return "front"
		ImpactEvent.ContactRegion.REAR:
			return "rear"
		ImpactEvent.ContactRegion.LEFT:
			return "left"
		ImpactEvent.ContactRegion.RIGHT:
			return "right"
	return "invalid"


# --- Execution helpers ------------------------------------------------------


func _find(label: String) -> TwoCarLab.Scenario:
	for scenario in scenarios:
		if scenario.label == label:
			return scenario
	return null


func _execute(scenario: TwoCarLab.Scenario) -> Dictionary:
	var holder := Node3D.new()
	holder.name = "TwoCarLabHolder_" + scenario.label
	add_child(holder)
	var lab = TwoCarLabScript.new()
	if not lab.setup(holder):
		var failed := {
			"label": scenario.label,
			"pass": false,
			"failure_reason": "laboratory setup failed",
			"ticks": 0,
			"contact_tick": -1,
			"contact_id": "",
			"event_id_a": "",
			"event_id_b": "",
			"events": [],
			"region_a": "",
			"region_b": "",
			"severity_a": 0.0,
			"severity_b": 0.0,
			"normal_a": Vector3.ZERO,
			"normal_b": Vector3.ZERO,
			"ledger_digest": "",
			"ledger_events": 0,
			"witness": {},
			"diagnostic": "",
			"telemetry": {},
		}
		holder.free()
		return {"result": failed, "lab": null, "holder": null}
	var result: Dictionary = await lab.run_scenario(scenario)
	result["telemetry"] = lab.get_telemetry()
	return {"result": result, "lab": lab, "holder": holder}


func _teardown(entry: Dictionary) -> void:
	var holder = entry.get("holder")
	if holder != null and is_instance_valid(holder):
		holder.free()
	await get_tree().process_frame


func _case_result(label: String, result: Dictionary, entry: Dictionary) -> Dictionary:
	var telemetry: Dictionary = result.get("telemetry", {})
	var control_witness := bool(telemetry.get("any_control_witness", false))
	return {
		"case": label,
		"pass": checks.failures.is_empty() and bool(result["pass"]),
		"checks": checks.checks,
		"checks_failed": checks.failures.size(),
		"failures": checks.failures.duplicate(),
		"measurements": {
			"scenario": result.get("label", label),
			"description": result.get("description", ""),
			"ticks": result.get("ticks", 0),
			"contact_tick": result.get("contact_tick", -1),
			"contact_id": result.get("contact_id", ""),
			"event_id_a": result.get("event_id_a", ""),
			"event_id_b": result.get("event_id_b", ""),
			"region_a": result.get("region_a", ""),
			"region_b": result.get("region_b", ""),
			"severity_a": result.get("severity_a", 0.0),
			"severity_b": result.get("severity_b", 0.0),
			"normal_a": result.get("normal_a", Vector3.ZERO),
			"normal_b": result.get("normal_b", Vector3.ZERO),
			"ledger_events": result.get("ledger_events", 0),
			"ledger_digest": result.get("ledger_digest", ""),
			"ticks_evaluated": telemetry.get("ticks_evaluated", 0),
			"publishable_ticks": telemetry.get("publishable_ticks", 0),
			"skipped_ticks": telemetry.get("skipped_ticks", 0),
			"diagnostic": result.get("diagnostic", ""),
			"failure_reason": result.get("failure_reason", ""),
			"control_saw_witness": control_witness,
		},
		"events": result.get("events", []),
		"witness": result.get("witness", {}),
	}


func _road_plane_unit(normal: Vector3) -> Vector3:
	var projected := Vector3(normal.x, 0.0, normal.z)
	return projected.normalized()
