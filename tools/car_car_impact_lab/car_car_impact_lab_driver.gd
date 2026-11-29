extends Node
## Headless M1.8 car-car impact publication validator.
##
## Runs the pure `CarCarImpactProducer` against explicit synthetic witnesses
## and prints one machine-readable `CAR_CAR_IMPACT_LAB_RESULT <json>` per case
## plus a final `CAR_CAR_IMPACT_LAB_SUMMARY`.
##
## Exit 0 means every case passed. This proves the producer's publication
## contract only. The witnesses are synthetic, so this is not proof that a
## real multi-car resolver produced them, and it is not full M1.8 acceptance.

const ProducerScript = preload("res://src/simulation/car_car_impact_producer.gd")
const AdapterScript = preload("res://src/simulation/motor_body_adapter.gd")
const ChecksScript = preload("res://tools/car_car_impact_lab/car_car_impact_lab_checks.gd")

const CASE_IDS: Array[String] = [
	"complementary_records_pair_by_contact",
	"benchmark_contact_pairs",
	"severity_normal_region_derivation",
	"ledger_retains_pair_and_refuses_duplicate_reuse",
	"refusals_fail_closed_and_atomic",
	"deterministic_replay_and_input_nonmutation",
	"producer_source_contract",
]

var d := ChecksScript.new()
var measurements: Dictionary = {}
var _results: Array[Dictionary] = []


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _run() -> void:
	for case_id in CASE_IDS:
		_results.append(_run_case(case_id))
	for case_result in _results:
		print("CAR_CAR_IMPACT_LAB_RESULT ", JSON.stringify(case_result))

	var total_checks := 0
	var total_failures := 0
	var failed_cases := 0
	for result in _results:
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		if not bool(result["pass"]):
			failed_cases += 1
	var summary := {
		"schema": "roadstorm.car_car_impact_lab.summary.v1",
		"cases": _results.size(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"failed_cases": failed_cases,
		"pass": failed_cases == 0,
		"witness_sources": ["synthetic"],
		"physical_authority_verified": false,
		"full_m1_8_acceptance": false,
		"m1_acceptance": false,
	}
	print("CAR_CAR_IMPACT_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", total_checks, " CHECKS_FAILED=", total_failures)
	get_tree().quit(0 if failed_cases == 0 else 1)


func _run_case(case_id: String) -> Dictionary:
	d = ChecksScript.new()
	measurements = {}
	match case_id:
		"complementary_records_pair_by_contact":
			_case_complementary_records()
		"benchmark_contact_pairs":
			_case_benchmark_contact_pairs()
		"severity_normal_region_derivation":
			_case_severity_normal_region()
		"ledger_retains_pair_and_refuses_duplicate_reuse":
			_case_ledger_pair_and_duplicates()
		"refusals_fail_closed_and_atomic":
			_case_refusals()
		"deterministic_replay_and_input_nonmutation":
			_case_replay_and_nonmutation()
		"producer_source_contract":
			_case_source_contract()
		_:
			d.check(false, "unknown case %s" % case_id)
	return {
		"case": case_id,
		"pass": d.failures.is_empty(),
		"checks": d.checks,
		"checks_failed": d.failures.size(),
		"failures": d.failures.duplicate(),
		"measurements": measurements.duplicate(),
	}


# --- Shared helpers -------------------------------------------------------


func _produce(
	witness,
	car_id_a := CarCarImpactLabChecks.CAR_ID_A,
	car_id_b := CarCarImpactLabChecks.CAR_ID_B,
	event_id_a := CarCarImpactLabChecks.EVENT_ID_A,
	event_id_b := CarCarImpactLabChecks.EVENT_ID_B,
	contact_id := CarCarImpactLabChecks.CONTACT_ID,
	tick_index := CarCarImpactLabChecks.TICK_INDEX
) -> CarCarImpactProducer.BuildOutcome:
	return ProducerScript.produce(
		witness, car_id_a, car_id_b, event_id_a, event_id_b, contact_id,
		tick_index
	)


## Valid head-on laboratory witness used as the base for malformed variants.
func _base_witness() -> CarCarImpactProducer.Witness:
	return d.make_simple_witness(
		Vector2(0.0, 0.0), 0.0,
		Vector2(0.0, 3.8), PI,
		Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
		Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -10.0),
		Vector3(0.25, 0.0, 0.1), Vector3(-0.25, 0.0, 0.05)
	)


# --- Cases ----------------------------------------------------------------


func _case_complementary_records() -> void:
	var contact := Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z)
	var witness := _base_witness()
	var outcome := _produce(witness)
	d.check(outcome.is_ok(), "pair.published")
	d.check(outcome.events.size() == 2, "pair.two_records")
	if not outcome.is_ok() or outcome.events.size() != 2:
		return
	var event_a: ImpactEvent = outcome.events[0]
	var event_b: ImpactEvent = outcome.events[1]

	d.check_string(event_a.event_id, CarCarImpactLabChecks.EVENT_ID_A, "pair.a.event_id")
	d.check_string(event_b.event_id, CarCarImpactLabChecks.EVENT_ID_B, "pair.b.event_id")
	d.check(event_a.event_id != event_b.event_id, "pair.distinct_event_ids")
	d.check_string(event_a.primary_car_id, CarCarImpactLabChecks.CAR_ID_A, "pair.a.primary")
	d.check_string(event_a.other_car_id, CarCarImpactLabChecks.CAR_ID_B, "pair.a.other")
	d.check_string(event_b.primary_car_id, CarCarImpactLabChecks.CAR_ID_B, "pair.b.primary")
	d.check_string(event_b.other_car_id, CarCarImpactLabChecks.CAR_ID_A, "pair.b.other")
	d.check_string(event_a.contact_id, CarCarImpactLabChecks.CONTACT_ID, "pair.a.contact_id")
	d.check_string(event_b.contact_id, CarCarImpactLabChecks.CONTACT_ID, "pair.b.contact_id")
	d.check(event_a.tick_index == CarCarImpactLabChecks.TICK_INDEX, "pair.a.tick")
	d.check(event_b.tick_index == CarCarImpactLabChecks.TICK_INDEX, "pair.b.tick")
	d.check(event_a.has_other_car() and event_b.has_other_car(), "pair.both_have_other")
	d.check(event_a.has_contact_link() and event_b.has_contact_link(), "pair.both_linked")
	d.check(event_a.is_opposite_perspective(event_b), "pair.a_pairs_with_b")
	d.check(event_b.is_opposite_perspective(event_a), "pair.b_pairs_with_a")
	d.check(event_a.is_valid() and event_b.is_valid(), "pair.both_valid")
	d.check(event_a.is_committed() and event_b.is_committed(), "pair.both_committed")

	# Identity and geometry rebuild.
	d.check_vector_exact(event_a.contact_point_world_m, contact, "pair.a.world_point")
	d.check_vector_exact(event_b.contact_point_world_m, contact, "pair.b.world_point")
	d.check_vector_close(
		event_a.contact_point_local_m, contact,
		CarCarImpactLabChecks.VECTOR_TOLERANCE, "pair.a.local_front"
	)
	d.check_vector_close(
		event_b.contact_point_local_m, contact,
		CarCarImpactLabChecks.VECTOR_TOLERANCE, "pair.b.local_front"
	)

	# Sign convention: A's response direction is the witness normal, B's is its
	# negation. Both stay in the road plane and unit length.
	d.check_vector_exact(event_a.contact_normal_world_m, Vector3(0.0, 0.0, 1.0), "pair.a.normal")
	d.check_vector_exact(event_b.contact_normal_world_m, Vector3(0.0, 0.0, -1.0), "pair.b.normal")
	d.check_exact_float(
		event_a.contact_normal_world_m.dot(event_b.contact_normal_world_m),
		-1.0, "pair.normals_are_opposite"
	)

	# Severity is the per-car change across the response.
	d.check_exact_float(event_a.severity_m_s, 30.0, "pair.a.severity")
	d.check_exact_float(event_b.severity_m_s, 30.0, "pair.b.severity")
	d.check_vector_exact(
		event_a.post_contact_velocity_world_m_s, Vector3(0.0, 0.0, 10.0),
		"pair.a.post_velocity"
	)
	d.check_vector_exact(
		event_b.post_contact_velocity_world_m_s, Vector3(0.0, 0.0, -10.0),
		"pair.b.post_velocity"
	)
	d.check_vector_exact(
		event_a.imparted_motion_m, Vector3(0.25, 0.0, 0.1), "pair.a.imparted_motion"
	)
	d.check_vector_exact(
		event_b.imparted_motion_m, Vector3(-0.25, 0.0, 0.05), "pair.b.imparted_motion"
	)
	d.check(
		event_a.region == ImpactEvent.ContactRegion.FRONT
			and event_b.region == ImpactEvent.ContactRegion.FRONT,
		"pair.both_front"
	)
	d.check_string(event_a.region_name(), "front", "pair.a.region_name")
	d.check_string(event_b.region_name(), "front", "pair.b.region_name")

	measurements["event_a"] = event_a.to_dict()
	measurements["event_b"] = event_b.to_dict()


func _case_benchmark_contact_pairs() -> void:
	# BENCHMARKS.md Contact fixture families: head-on, rear-end and side pairs.
	var scenarios: Array[Dictionary] = [
		{
			"label": "head_on",
			"witness": d.make_simple_witness(
				Vector2(0.0, 0.0), 0.0,
				Vector2(0.0, 3.8), PI,
				Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
				Vector3(0.0, 0.0, 1.0),
				Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
				Vector3(0.0, 0.0, 10.0), Vector3(0.0, 0.0, -10.0)
			),
			"region_a": ImpactEvent.ContactRegion.FRONT,
			"region_b": ImpactEvent.ContactRegion.FRONT,
			"normal_a": Vector3(0.0, 0.0, 1.0),
			"severity_a": 30.0,
			"severity_b": 30.0,
		},
		{
			"label": "rear_end",
			"witness": d.make_simple_witness(
				Vector2(0.0, 1.9), 0.0,
				Vector2(0.0, -1.9), 0.0,
				Vector3.ZERO,
				Vector3(0.0, 0.0, -1.0),
				Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, -40.0),
				Vector3(0.0, 0.0, -30.0), Vector3(0.0, 0.0, -30.0)
			),
			"region_a": ImpactEvent.ContactRegion.REAR,
			"region_b": ImpactEvent.ContactRegion.FRONT,
			"normal_a": Vector3(0.0, 0.0, -1.0),
			"severity_a": 10.0,
			"severity_b": 10.0,
		},
		{
			"label": "side_struck_right",
			"witness": d.make_simple_witness(
				Vector2(0.0, 0.0), 0.0,
				Vector2(1.8, 0.0), 0.0,
				Vector3(0.9, 0.0, 0.0),
				Vector3(-1.0, 0.0, 0.0),
				Vector3(0.0, 0.0, -20.0), Vector3(-20.0, 0.0, 0.0),
				Vector3(-5.0, 0.0, -20.0), Vector3(-10.0, 0.0, 0.0)
			),
			"region_a": ImpactEvent.ContactRegion.RIGHT,
			"region_b": ImpactEvent.ContactRegion.LEFT,
			"normal_a": Vector3(-1.0, 0.0, 0.0),
			"severity_a": 5.0,
			"severity_b": 10.0,
		},
		{
			"label": "side_struck_left",
			"witness": d.make_simple_witness(
				Vector2(0.0, 0.0), 0.0,
				Vector2(-1.8, 0.0), 0.0,
				Vector3(-0.9, 0.0, 0.0),
				Vector3(1.0, 0.0, 0.0),
				Vector3(0.0, 0.0, -20.0), Vector3(20.0, 0.0, 0.0),
				Vector3(5.0, 0.0, -20.0), Vector3(10.0, 0.0, 0.0)
			),
			"region_a": ImpactEvent.ContactRegion.LEFT,
			"region_b": ImpactEvent.ContactRegion.RIGHT,
			"normal_a": Vector3(1.0, 0.0, 0.0),
			"severity_a": 5.0,
			"severity_b": 10.0,
		},
	]
	for scenario in scenarios:
		var label: String = scenario["label"]
		var witness: CarCarImpactProducer.Witness = scenario["witness"]
		var outcome := _produce(witness)
		d.check(outcome.is_ok(), "%s.published" % label)
		if not outcome.is_ok() or outcome.events.size() != 2:
			continue
		var event_a: ImpactEvent = outcome.events[0]
		var event_b: ImpactEvent = outcome.events[1]
		d.check(
			event_a.is_opposite_perspective(event_b),
			"%s.records_pair" % label
		)
		d.check(
			event_a.region == scenario["region_a"]
				and event_b.region == scenario["region_b"],
			"%s.regions" % label
		)
		d.check_vector_exact(
			event_a.contact_normal_world_m, scenario["normal_a"],
			"%s.normal_a" % label
		)
		d.check_exact_float(
			event_a.severity_m_s, float(scenario["severity_a"]),
			"%s.severity_a" % label
		)
		d.check_exact_float(
			event_b.severity_m_s, float(scenario["severity_b"]),
			"%s.severity_b" % label
		)
		d.check_exact_float(
			event_a.contact_normal_world_m.dot(event_b.contact_normal_world_m),
			-1.0, "%s.opposite_normals" % label
		)
		measurements[label + "_region_a"] = event_a.region_name()
		measurements[label + "_region_b"] = event_b.region_name()
		measurements[label + "_severity_a"] = event_a.severity_m_s
		measurements[label + "_severity_b"] = event_b.severity_m_s


func _case_severity_normal_region() -> void:
	# Rotated committed frames control the local point and region. The frame
	# origin carries a nonzero Y so a producer that reconstructs frames from
	# road-plane positions cannot accidentally pass.
	var contact_local := Vector3(0.3, 0.0, -1.2)
	var frame_a := Transform3D(
		AdapterScript.basis_from_heading(0.4), Vector3(1.0, 0.5, -2.0)
	)
	var frame_b := Transform3D(
		AdapterScript.basis_from_heading(0.4 + PI), Vector3(4.0, 0.5, -6.0)
	)
	var contact_world: Vector3 = frame_a * contact_local
	var state_a := d.make_state(
		Vector2(1.0, 2.0), AdapterScript.world_vector_to_road(Vector3.ZERO), 0.4
	)
	var state_b := d.make_state(
		Vector2(4.0, 6.0), AdapterScript.world_vector_to_road(Vector3.ZERO),
		0.4 + PI
	)
	var rotated := d.make_witness(
		state_a, state_b, frame_a, frame_b, contact_world,
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
		Vector3.ZERO, Vector3.ZERO
	)
	var rotated_outcome := _produce(rotated)
	d.check(rotated_outcome.is_ok(), "derived.rotated.published")
	if rotated_outcome.is_ok() and rotated_outcome.events.size() == 2:
		var event_a: ImpactEvent = rotated_outcome.events[0]
		var event_b: ImpactEvent = rotated_outcome.events[1]
		d.check_vector_close(
			event_a.contact_point_local_m, contact_local,
			CarCarImpactLabChecks.FRAME_ROUND_TRIP_TOLERANCE,
			"derived.rotated.a_local_recovered"
		)
		d.check_vector_exact(
			event_a.contact_point_world_m, contact_world,
			"derived.rotated.world_point"
		)
		d.check(
			event_a.region == ImpactEvent.ContactRegion.FRONT,
			"derived.rotated.a_region_front"
		)
		var expected_local_b: Vector3 = frame_b.affine_inverse() * contact_world
		d.check_vector_close(
			event_b.contact_point_local_m, expected_local_b,
			CarCarImpactLabChecks.FRAME_ROUND_TRIP_TOLERANCE,
			"derived.rotated.b_local_recovered"
		)

	# A tilted witness normal publishes only its normalized road-plane
	# projection on both sides.
	var raw_normal := Vector3(0.5, 0.5, 0.7071067811865476)
	var projected := Vector3(raw_normal.x, 0.0, raw_normal.z)
	var unit_normal := projected.normalized()
	var tilted := d.make_simple_witness(
		Vector2(0.0, 0.0), 0.0, Vector2(0.0, 3.8), PI,
		Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
		raw_normal,
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
		Vector3(0.0, 0.0, 13.0), Vector3(0.0, 0.0, -13.0)
	)
	var tilted_outcome := _produce(tilted)
	d.check(tilted_outcome.is_ok(), "derived.tilt.published")
	if tilted_outcome.is_ok() and tilted_outcome.events.size() == 2:
		var event_a: ImpactEvent = tilted_outcome.events[0]
		var event_b: ImpactEvent = tilted_outcome.events[1]
		d.check_vector_close(
			event_a.contact_normal_world_m, unit_normal,
			CarCarImpactLabChecks.VECTOR_TOLERANCE,
			"derived.tilt.a_projected_unit"
		)
		d.check_vector_close(
			event_b.contact_normal_world_m, -unit_normal,
			CarCarImpactLabChecks.VECTOR_TOLERANCE,
			"derived.tilt.b_opposite_projection"
		)
		d.check_exact_float(
			event_a.contact_normal_world_m.y, 0.0, "derived.tilt.vertical_removed"
		)
		d.check_exact_float(event_a.severity_m_s, 33.0, "derived.tilt.severity_from_velocities")
		measurements["tilt_projected_normal"] = event_a.contact_normal_world_m

	# An oblique finite severity is the stable norm of the per-car difference.
	var oblique_pre := Vector3(0.6, 0.0, -19.2)
	var oblique_post := Vector3(0.0, 0.0, -15.0)
	var oblique_expected := ImpactEvent.stable_norm(oblique_pre - oblique_post)
	var oblique := d.make_simple_witness(
		Vector2(0.0, 0.0), 0.0, Vector2(0.0, 3.8), PI,
		Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
		Vector3(0.0, 0.0, 1.0),
		oblique_pre, Vector3(0.0, 0.0, 15.0),
		oblique_post, Vector3(0.0, 0.0, -15.0)
	)
	var oblique_outcome := _produce(oblique)
	d.check(oblique_outcome.is_ok(), "derived.oblique.published")
	if oblique_outcome.is_ok() and oblique_outcome.events.size() == 2:
		d.check_close(
			oblique_outcome.events[0].severity_m_s, oblique_expected,
			CarCarImpactLabChecks.NORM_TOLERANCE, "derived.oblique.stable_norm"
		)
		d.check_exact_float(
			oblique_outcome.events[1].severity_m_s, 30.0,
			"derived.oblique.b_severity"
		)

	# Exact corner ties resolve deterministically to FRONT/REAR in both
	# quadrants and across repeated builds.
	var corners := {
		"front_right": {
			"point": Vector3(
				CarCarImpactLabChecks.HALF_EXTENTS_M.x, 0.0,
				-CarCarImpactLabChecks.HALF_EXTENTS_M.z
			),
			"region": ImpactEvent.ContactRegion.FRONT,
		},
		"rear_left": {
			"point": Vector3(
				-CarCarImpactLabChecks.HALF_EXTENTS_M.x, 0.0,
				CarCarImpactLabChecks.HALF_EXTENTS_M.z
			),
			"region": ImpactEvent.ContactRegion.REAR,
		},
	}
	for label in corners:
		var point: Vector3 = corners[label]["point"]
		# Both participants share one committed frame here so the exact corner
		# is the same local point for both perspectives; per-frame discrimination
		# is covered by the rotated-frame case above.
		var witness := d.make_simple_witness(
			Vector2(0.0, 0.0), 0.0, Vector2(0.0, 0.0), 0.0,
			point, Vector3(0.0, 0.0, 1.0),
			Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
			Vector3.ZERO, Vector3.ZERO
		)
		var first := _produce(witness)
		var second := _produce(witness)
		d.check(first.is_ok() and second.is_ok(), "derived.corner_%s.published_twice" % label)
		if first.is_ok() and second.is_ok():
			d.check(
				first.events[0].region == corners[label]["region"]
					and first.events[1].region == corners[label]["region"],
				"derived.corner_%s.point_rule" % label
			)
			d.check(
				first.events[0].region == second.events[0].region
					and first.events[1].region == second.events[1].region,
				"derived.corner_%s.deterministic" % label
			)

	# Explicit zero severity is a legal publication.
	var zero := d.make_simple_witness(
		Vector2(0.0, 0.0), 0.0, Vector2(0.0, 3.8), PI,
		Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
		Vector3(0.0, 0.0, 1.0),
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0),
		Vector3(0.0, 0.0, -20.0), Vector3(0.0, 0.0, 20.0)
	)
	var zero_outcome := _produce(zero)
	d.check(zero_outcome.is_ok(), "derived.zero_severity.published")
	if zero_outcome.is_ok() and zero_outcome.events.size() == 2:
		d.check_exact_float(
			zero_outcome.events[0].severity_m_s, 0.0,
			"derived.zero_severity.exactly_zero"
		)
		d.check(zero_outcome.events[0].is_valid(), "derived.zero_severity.valid")

	# A large finite velocity difference stays finite through the scaled norm.
	var large := d.make_simple_witness(
		Vector2(0.0, 0.0), 0.0, Vector2(0.0, 3.8), PI,
		Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
		Vector3(0.0, 0.0, 1.0),
		Vector3(1.5e38, 0.0, 0.0), Vector3.ZERO,
		Vector3(-1.5e38, 0.0, 0.0), Vector3.ZERO
	)
	var large_outcome := _produce(large)
	d.check(large_outcome.is_ok(), "derived.large_finite.published")
	if large_outcome.is_ok() and large_outcome.events.size() == 2:
		d.check(
			is_finite(large_outcome.events[0].severity_m_s),
			"derived.large_finite.finite"
		)
		d.check_close(
			large_outcome.events[0].severity_m_s, 3.0e38, 1.0e30,
			"derived.large_finite.magnitude"
		)


func _case_ledger_pair_and_duplicates() -> void:
	var ledger := ImpactEvent.Ledger.new()
	var witness := _base_witness()
	var first := _produce(witness)
	d.check(first.is_ok() and first.events.size() == 2, "ledger.first.built")
	if not first.is_ok() or first.events.size() != 2:
		return
	var outcomes := ProducerScript.publish(first.events, ledger)
	d.check(outcomes.size() == 2, "ledger.first.two_outcomes")
	var all_published := true
	for outcome in outcomes:
		if not outcome.is_published():
			all_published = false
	d.check(all_published, "ledger.first.both_published")
	d.check(ledger.event_count() == 2, "ledger.first.count")
	d.check(
		ledger.find_by_id(CarCarImpactLabChecks.EVENT_ID_A) != null
			and ledger.find_by_id(CarCarImpactLabChecks.EVENT_ID_B) != null,
		"ledger.first.both_retained"
	)
	var retained_a := ledger.find_by_id(CarCarImpactLabChecks.EVENT_ID_A)
	var retained_b := ledger.find_by_id(CarCarImpactLabChecks.EVENT_ID_B)
	if retained_a != null and retained_b != null:
		d.check(
			retained_a.primary_car_id != retained_b.primary_car_id,
			"ledger.first.distinct_primaries"
		)
		d.check(retained_a.same_payload(first.events[0]), "ledger.first.a_round_trip")
		d.check(retained_b.same_payload(first.events[1]), "ledger.first.b_round_trip")

	# Identical retry coalesces both perspectives without adding records.
	var retry := _produce(witness)
	d.check(retry.is_ok(), "ledger.retry.built")
	if retry.is_ok():
		var retry_outcomes := ProducerScript.publish(retry.events, ledger)
		var all_coalesced := true
		for outcome in retry_outcomes:
			if not outcome.is_coalesced():
				all_coalesced = false
		d.check(all_coalesced, "ledger.retry.coalesced")
		d.check(ledger.coalesced_count == 2, "ledger.retry.coalesced_count")
		d.check(ledger.event_count() == 2, "ledger.retry.count_stable")

	# A new event ID for the same (contact, primary) pair is a duplicate
	# perspective and must be refused while the retained records survive.
	var base_digest := ledger.content_digest()
	# Fresh event IDs for the same physical contact and the same two primaries
	# are a duplicate-perspective reuse, not a retry of either record.
	var perspective := _produce(
		witness, CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		CarCarImpactLabChecks.OTHER_EVENT_ID_A,
		CarCarImpactLabChecks.OTHER_EVENT_ID_B
	)
	d.check(perspective.is_ok(), "ledger.perspective.built")
	if perspective.is_ok():
		var perspective_outcomes := ProducerScript.publish(
			perspective.events, ledger
		)
		var all_refused := true
		for outcome in perspective_outcomes:
			if not outcome.is_refused():
				all_refused = false
		d.check(all_refused, "ledger.perspective.refused")
		d.check(ledger.event_count() == 2, "ledger.perspective.count_stable")
		d.check(ledger.conflict_count == 0, "ledger.perspective.not_id_conflicts")
		d.check(
			ledger.content_digest() == base_digest,
			"ledger.perspective.retained_content_unchanged"
		)

	# Reusing a retained event ID for a different physical payload is a
	# conflicting-payload refusal.
	var other := _produce(
		d.make_simple_witness(
			Vector2(0.0, 0.0), 0.0, Vector2(0.0, 3.8), PI,
			Vector3(0.0, 0.0, -CarCarImpactLabChecks.HALF_EXTENTS_M.z),
			Vector3(0.0, 0.0, 1.0),
			Vector3(0.0, 0.0, -7.0), Vector3(0.0, 0.0, 7.0),
			Vector3.ZERO, Vector3.ZERO
		)
	)
	d.check(other.is_ok(), "ledger.conflict.built")
	if other.is_ok():
		var conflict_outcomes := ProducerScript.publish(other.events, ledger)
		var all_refused := true
		for outcome in conflict_outcomes:
			if not outcome.is_refused():
				all_refused = false
		d.check(all_refused, "ledger.conflict.refused")
		d.check(ledger.conflict_count == 2, "ledger.conflict.counted")
		d.check(ledger.event_count() == 2, "ledger.conflict.count_stable")
		d.check(
			ledger.content_digest() == base_digest,
			"ledger.conflict.retained_content_unchanged"
		)
		var still_a := ledger.find_by_id(CarCarImpactLabChecks.EVENT_ID_A)
		d.check(still_a != null, "ledger.conflict.first_still_retained")
		if still_a != null:
			d.check_exact_float(
				still_a.severity_m_s, 30.0,
				"ledger.conflict.original_payload_kept"
			)

	# Publication order does not change the retained pair.
	var reverse_ledger := ImpactEvent.Ledger.new()
	var reverse_events: Array[ImpactEvent] = [
		first.events[1], first.events[0]
	]
	var reverse_outcomes := ProducerScript.publish(reverse_events, reverse_ledger)
	var reverse_published := true
	for outcome in reverse_outcomes:
		if not outcome.is_published():
			reverse_published = false
	d.check(reverse_published, "ledger.reverse_order.published")
	d.check(reverse_ledger.event_count() == 2, "ledger.reverse_order.count")
	d.check(
		reverse_ledger.content_digest() == ledger.content_digest(),
		"ledger.reverse_order.same_content"
	)

	# A null ledger refuses locally instead of crashing.
	var null_outcomes := ProducerScript.publish(first.events, null)
	d.check(null_outcomes.size() == 2, "ledger.null_ledger.two_outcomes")
	var all_null_refused := true
	for outcome in null_outcomes:
		if not outcome.is_refused() or outcome.reason != "null ledger":
			all_null_refused = false
	d.check(all_null_refused, "ledger.null_ledger.refused")


func _case_refusals() -> void:
	var ledger := ImpactEvent.Ledger.new()
	var seed := _produce(_base_witness())
	if seed.is_ok():
		ProducerScript.publish(seed.events, ledger)
	var digest_before := ledger.content_digest()
	var count_before := ledger.event_count()
	var refused_before := ledger.refused_count

	_expect_refusal(null, "null_witness", "null car-car witness")
	_expect_refusal(
		_base_witness(), "empty_car_a", "empty primary car id a",
		"", CarCarImpactLabChecks.CAR_ID_B
	)
	_expect_refusal(
		_base_witness(), "empty_car_b", "empty primary car id b",
		CarCarImpactLabChecks.CAR_ID_A, ""
	)
	_expect_refusal(
		_base_witness(), "self_contact_id", "self-contact",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_A
	)
	var same_state := _base_witness()
	same_state.car_b = same_state.car_a
	_expect_refusal(same_state, "self_contact_state", "self-contact")
	_expect_refusal(
		_base_witness(), "empty_event_a", "empty event id a",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		"", CarCarImpactLabChecks.EVENT_ID_B
	)
	_expect_refusal(
		_base_witness(), "empty_event_b", "empty event id b",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		CarCarImpactLabChecks.EVENT_ID_A, ""
	)
	_expect_refusal(
		_base_witness(), "duplicate_event_ids",
		"duplicate event id across perspectives",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		CarCarImpactLabChecks.EVENT_ID_A, CarCarImpactLabChecks.EVENT_ID_A
	)
	_expect_refusal(
		_base_witness(), "empty_contact_id", "empty contact id",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		CarCarImpactLabChecks.EVENT_ID_A, CarCarImpactLabChecks.EVENT_ID_B, ""
	)
	_expect_refusal(
		_base_witness(), "negative_tick", "negative tick index",
		CarCarImpactLabChecks.CAR_ID_A, CarCarImpactLabChecks.CAR_ID_B,
		CarCarImpactLabChecks.EVENT_ID_A, CarCarImpactLabChecks.EVENT_ID_B,
		CarCarImpactLabChecks.CONTACT_ID, -1
	)

	# State failures.
	var missing_a := _base_witness()
	missing_a.car_a = null
	_expect_refusal(missing_a, "missing_state_a", "missing committed state a")
	var missing_b := _base_witness()
	missing_b.car_b = null
	_expect_refusal(missing_b, "missing_state_b", "missing committed state b")
	var nan_state_a := _base_witness()
	nan_state_a.car_a.position_m = Vector2(NAN, 0.0)
	_expect_refusal(nan_state_a, "nonfinite_state_a", "nonfinite committed state a")
	var inf_state_b := _base_witness()
	inf_state_b.car_b.velocity_m_s = Vector2(INF, 0.0)
	_expect_refusal(inf_state_b, "nonfinite_state_b", "nonfinite committed state b")
	var airborne_a := _base_witness()
	airborne_a.car_a.grounded = false
	_expect_refusal(airborne_a, "ungrounded_a", "not grounded")
	var airborne_b := _base_witness()
	airborne_b.car_b.grounded = false
	_expect_refusal(airborne_b, "ungrounded_b", "not grounded")

	# Hull sizes.
	var zero_hull_a := _base_witness()
	zero_hull_a.hull_size_a_m = Vector3.ZERO
	_expect_refusal(zero_hull_a, "invalid_hull_a", "invalid hull size a")
	var negative_hull_b := _base_witness()
	negative_hull_b.hull_size_b_m = Vector3(-1.0, 1.0, 1.0)
	_expect_refusal(negative_hull_b, "invalid_hull_b", "invalid hull size b")

	# Frames.
	var nan_frame_a := _base_witness()
	nan_frame_a.frame_a.origin = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_frame_a, "nonfinite_frame_a", "nonfinite or degenerate contact frame a")
	var degenerate_frame_b := _base_witness()
	degenerate_frame_b.frame_b = Transform3D(
		Basis().scaled(Vector3.ZERO), Vector3.ZERO
	)
	_expect_refusal(
		degenerate_frame_b, "degenerate_frame_b",
		"nonfinite or degenerate contact frame b"
	)

	# Contact point and normal.
	var nan_point := _base_witness()
	nan_point.contact_point_world_m = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_point, "nonfinite_point", "nonfinite contact point")
	var nan_normal := _base_witness()
	nan_normal.contact_normal_world_m = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_normal, "nonfinite_normal", "nonfinite contact normal")
	var vertical_normal := _base_witness()
	vertical_normal.contact_normal_world_m = Vector3(0.0, 1.0, 0.0)
	_expect_refusal(
		vertical_normal, "degenerate_normal",
		"degenerate contact normal road-plane projection"
	)

	# Post-velocity failures, including bit-level disagreement.
	var nan_post_a := _base_witness()
	nan_post_a.post_contact_velocity_a_world_m_s = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_post_a, "nonfinite_post_a", "nonfinite post-contact velocity a")
	var inf_post_b := _base_witness()
	inf_post_b.post_contact_velocity_b_world_m_s = Vector3(INF, 0.0, 0.0)
	_expect_refusal(inf_post_b, "nonfinite_post_b", "nonfinite post-contact velocity b")
	var one_ulp_a := _base_witness()
	one_ulp_a.car_a.velocity_m_s = Vector2(1.0, 0.0)
	one_ulp_a.post_contact_velocity_a_world_m_s = Vector3(_next_float32(1.0), 0.0, 0.0)
	_expect_refusal(
		one_ulp_a, "post_a_one_ulp", "disagrees with committed state"
	)
	var small_post_b := _base_witness()
	small_post_b.post_contact_velocity_b_world_m_s = Vector3(0.0, 1.0e-6, 0.0)
	_expect_refusal(
		small_post_b, "post_b_small", "disagrees with committed state"
	)

	# Pre-response velocities and imparted motions.
	var nan_pre_a := _base_witness()
	nan_pre_a.pre_response_velocity_a_world_m_s = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_pre_a, "nonfinite_pre_a", "nonfinite pre-response velocity a")
	var inf_pre_b := _base_witness()
	inf_pre_b.pre_response_velocity_b_world_m_s = Vector3(INF, 0.0, 0.0)
	_expect_refusal(inf_pre_b, "nonfinite_pre_b", "nonfinite pre-response velocity b")
	var nan_motion_a := _base_witness()
	nan_motion_a.imparted_motion_a_m = Vector3(NAN, 0.0, 0.0)
	_expect_refusal(nan_motion_a, "nonfinite_motion_a", "nonfinite imparted motion a")
	var inf_motion_b := _base_witness()
	inf_motion_b.imparted_motion_b_m = Vector3(INF, 0.0, 0.0)
	_expect_refusal(inf_motion_b, "nonfinite_motion_b", "nonfinite imparted motion b")

	# Severity overflow.
	var overflow := _base_witness()
	overflow.pre_response_velocity_a_world_m_s = Vector3(3.0e38, 0.0, 0.0)
	overflow.post_contact_velocity_a_world_m_s = Vector3(-3.0e38, 0.0, 0.0)
	overflow.car_a.velocity_m_s = AdapterScript.world_vector_to_road(
		Vector3(-3.0e38, 0.0, 0.0)
	)
	_expect_refusal(overflow, "nonfinite_severity", "nonfinite severity a")

	# Nonfinite local contact point from an extreme committed frame and point.
	var huge := _base_witness()
	huge.frame_a = Transform3D(
		AdapterScript.basis_from_heading(0.0), Vector3(3.0e38, 0.0, 0.0)
	)
	huge.contact_point_world_m = Vector3(-3.0e38, 0.0, 0.0)
	_expect_refusal(huge, "nonfinite_local_point", "nonfinite local contact point a")

	# Every refusal was atomic: no event added, no retained record changed, no
	# diagnostic counter moved.
	d.check(ledger.event_count() == count_before, "refusal.count_stable")
	d.check(
		ledger.content_digest() == digest_before,
		"refusal.retained_content_unchanged"
	)
	d.check(
		ledger.refused_count == refused_before,
		"refusal.no_counter_mutation"
	)
	measurements["refusal_probes"] = 33


func _expect_refusal(
	witness,
	label: String,
	fragment := "",
	car_id_a := CarCarImpactLabChecks.CAR_ID_A,
	car_id_b := CarCarImpactLabChecks.CAR_ID_B,
	event_id_a := CarCarImpactLabChecks.EVENT_ID_A,
	event_id_b := CarCarImpactLabChecks.EVENT_ID_B,
	contact_id := CarCarImpactLabChecks.CONTACT_ID,
	tick_index := CarCarImpactLabChecks.TICK_INDEX
) -> void:
	var snapshot := d.snapshot_witness(witness)
	var outcome := _produce(
		witness, car_id_a, car_id_b, event_id_a, event_id_b, contact_id,
		tick_index
	)
	d.check(outcome.is_refused(), "refusal.%s.refused" % label)
	d.check(outcome.events.is_empty(), "refusal.%s.no_partial_event" % label)
	d.check(not outcome.reason.is_empty(), "refusal.%s.reason_present" % label)
	if not fragment.is_empty():
		d.check_reason_contains(
			outcome.reason, fragment, "refusal.%s.reason_names_cause" % label
		)
	if witness != null:
		d.check(
			d.snapshot_witness(witness) == snapshot,
			"refusal.%s.input_unmutated" % label
		)


func _case_replay_and_nonmutation() -> void:
	var witness := _base_witness()
	var snapshot := d.snapshot_witness(witness)
	var first := _produce(witness)
	var second := _produce(witness)
	d.check(first.is_ok() and second.is_ok(), "replay.both_built")
	if first.is_ok() and second.is_ok():
		d.check(first.events.size() == 2 and second.events.size() == 2, "replay.two_each")
		for index in range(2):
			var a: ImpactEvent = first.events[index]
			var b: ImpactEvent = second.events[index]
			d.check(a.same_payload(b), "replay.record_%d_identical" % index)
			d.check(
				ImpactEvent.encode_for_digest(a.to_dict())
					== ImpactEvent.encode_for_digest(b.to_dict()),
				"replay.record_%d_digest_identical" % index
			)
		d.check(
			first.events[0].primary_car_id == CarCarImpactLabChecks.CAR_ID_A
				and first.events[1].primary_car_id == CarCarImpactLabChecks.CAR_ID_B,
			"replay.perspective_order_stable"
		)

	# A distinct but value-equal witness produces the same records.
	var rebuilt := _base_witness()
	var third := _produce(rebuilt)
	d.check(third.is_ok(), "replay.rebuilt_built")
	if third.is_ok() and first.is_ok():
		for index in range(2):
			d.check(
				first.events[index].same_payload(third.events[index]),
				"replay.rebuilt_record_%d_identical" % index
			)

	# The producer writes no witness field and constructs no ledger.
	d.check(
		d.snapshot_witness(witness) == snapshot,
		"replay.witness_unmutated"
	)
	var fresh_ledger := ImpactEvent.Ledger.new()
	d.check(fresh_ledger.event_count() == 0, "replay.no_implicit_ledger")
	d.check(fresh_ledger.content_digest().is_empty(), "replay.empty_digest")

	# Publishing the same built pair into two ledgers yields identical content.
	var ledger_a := ImpactEvent.Ledger.new()
	var ledger_b := ImpactEvent.Ledger.new()
	if first.is_ok():
		ProducerScript.publish(first.events, ledger_a)
		ProducerScript.publish(second.events, ledger_b)
		d.check(
			ledger_a.content_digest() == ledger_b.content_digest(),
			"replay.ledger_content_deterministic"
		)
		d.check(ledger_a.event_count() == 2, "replay.ledger_two_records")


func _case_source_contract() -> void:
	var path := "res://src/simulation/car_car_impact_producer.gd"
	var source := _read_source(path)
	d.check(not source.is_empty(), "source.readable")
	if source.is_empty():
		return
	var executable := _strip_full_line_comments(source)
	d.check(
		executable.contains("ImpactEvent.Builder.new()"),
		"source.builds_via_builder"
	)
	d.check(
		executable.contains("ImpactEvent.stable_norm("),
		"source.uses_stable_norm"
	)
	d.check(
		executable.contains("builder.event_id = event_id"),
		"source.assigns_caller_event_id"
	)
	d.check(
		executable.contains("event_id_a: String")
			and executable.contains("event_id_b: String"),
		"source.takes_two_distinct_event_ids"
	)
	d.check(
		executable.contains("builder.contact_id = contact_id"),
		"source.uses_caller_contact_id"
	)
	d.check(
		executable.contains("-contact_normal"),
		"source.negates_other_perspective_normal"
	)
	d.check(
		executable.contains("source_committed = true"),
		"source.asserts_commitment"
	)
	# The producer allocates no identities, randomness or clock state.
	d.check(not executable.contains("Ledger.new"), "source.builds_no_ledger")
	d.check(not executable.contains("randi"), "source.no_random")
	d.check(not executable.contains("randf"), "source.no_random_float")
	d.check(not executable.contains("Time.get_"), "source.no_clock")
	d.check(
		not executable.contains("encode_for_digest")
			and not executable.contains("content_digest"),
		"source.no_duplicate_hashing"
	)


# --- Helpers --------------------------------------------------------------


func _read_source(path: String) -> String:
	if not FileAccess.file_exists(path):
		return ""
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return ""
	return file.get_as_text()


func _strip_full_line_comments(source: String) -> String:
	var kept := ""
	for line in source.split("\n"):
		if line.strip_edges().begins_with("#"):
			continue
		kept += line + "\n"
	return kept


## Next representable engine float32 above `base`, for one-bit mismatch probes.
func _next_float32(base: float) -> float:
	return base + absf(base) * 2.0 ** -23
