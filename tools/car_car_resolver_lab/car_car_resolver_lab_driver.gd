extends Node
## Headless car-car resolver laboratory (job J23).
##
## Every scenario case runs five variants of the same physical scenario:
## canonical labels and input order, reversed input order, reversed labels
## (so the canonical ID order is reversed), reversed labels with reversed
## input, and a fresh world rebuilt from scratch. It requires:
##   * byte-equal full digests (IDs, events, ledger, every resolver output)
##     for the canonical, reversed-input and fresh-world runs;
##   * byte-equal label-free physical digests for all five runs;
##   * per-tick invariants: finite outputs, unchanged Y position, Y velocity
##     and heading, correction caps, no residual inward relative velocity,
##     momentum conservation where no static world acted, independent overlap
##     and wall-clearance bounds, and paired producer-built ImpactEvents whose
##     severity equals each car's committed velocity change.
##
## Prints one `CAR_CAR_RESOLVER_LAB_RESULT <json>` per case and a final
## `CAR_CAR_RESOLVER_LAB_SUMMARY <json>`. Exit 0 only when every check passes.
## This is a laboratory proof of the resolver seam, not race integration.

const WorldScript := preload("res://tools/car_car_resolver_lab/resolver_lab_world.gd")
const ProbesScript := preload("res://tools/car_car_resolver_lab/resolver_lab_probes.gd")
const ChecksScript := preload("res://tools/car_car_resolver_lab/resolver_lab_checks.gd")

const HULL := Vector3(1.8, 1.0, 3.8)
const Y := 0.5
const DT := 1.0 / 60.0
## Overlap allowed at a committed pose: the resolver's contact slop plus
## float32 commit rounding headroom.
const OVERLAP_TOLERANCE_M := 0.006
const ANALYTIC_WALL_TOLERANCE_M := 1e-4
## Jolt `cast_motion()` safe fractions are conservative; this bounds any
## residual wall penetration measured analytically on the same geometry.
const JOLT_WALL_TOLERANCE_M := 0.002
const MOMENTUM_RELATIVE_TOLERANCE := 1e-6
const SEVERITY_TOLERANCE_M_S := 1e-4

const CASE_IDS: Array[String] = [
	"rear_end",
	"rear_end_mass_weighted",
	"side_swipe",
	"offset_aligned",
	"offset_yawed",
	"three_car_pileup",
	"four_car_squeeze",
	"four_car_squeeze_jolt",
	"separated_controls",
	"max_speed_head_on_offset",
	"max_speed_t_bone",
	"world_recheck_clamps",
	"saturation_and_caps",
	"refusals_and_purity",
	"resolver_cost",
	"source_contract",
]

var d: RefCounted = ChecksScript.new()
var measurements: Dictionary = {}
var _results: Array[Dictionary] = []
var _squeeze_analytic_final := {}


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_run()


func _run() -> void:
	for case_id in CASE_IDS:
		d = ChecksScript.new()
		measurements = {}
		await _run_case(case_id)
		var record := {
			"case": case_id,
			"pass": d.failures.is_empty(),
			"checks": d.checks,
			"checks_failed": d.failures.size(),
			"failures": d.failures.slice(0, 40),
			"measurements": measurements.duplicate(true),
		}
		_results.append(record)
		print("CAR_CAR_RESOLVER_LAB_RESULT ", JSON.stringify(record))
	var total_checks := 0
	var total_failures := 0
	var failed_cases := 0
	for result in _results:
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		if not bool(result["pass"]):
			failed_cases += 1
	var summary := {
		"schema": "roadstorm.car_car_resolver_lab.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics_engine": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"resolver_schema": CarCarResolver.SCHEMA,
		"cases": _results.size(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"failed_cases": failed_cases,
		"pass": failed_cases == 0 and total_failures == 0,
		"world_probes": ["analytic_planes", "pinned_jolt_static_slabs"],
		"motor": "laboratory bounded-acceleration target follower, not ArcadeMotor",
		"race_integration": false,
		"full_m1_8_acceptance": false,
		"m4_4_acceptance": false,
		"cross_platform_determinism": false,
	}
	print("CAR_CAR_RESOLVER_LAB_SUMMARY ", JSON.stringify(summary))
	print("CHECKS_TOTAL=", total_checks, " CHECKS_FAILED=", total_failures)
	get_tree().quit(0 if bool(summary["pass"]) else 1)


func _run_case(case_id: String) -> void:
	match case_id:
		"rear_end":
			_case_rear_end(false)
		"rear_end_mass_weighted":
			_case_rear_end(true)
		"side_swipe":
			_case_side_swipe()
		"offset_aligned":
			_case_offset_aligned()
		"offset_yawed":
			_case_offset_yawed()
		"three_car_pileup":
			_case_three_car_pileup()
		"four_car_squeeze":
			_case_four_car_squeeze()
		"four_car_squeeze_jolt":
			await _case_four_car_squeeze_jolt()
		"separated_controls":
			_case_separated_controls()
		"max_speed_head_on_offset":
			_case_max_speed_head_on_offset()
		"max_speed_t_bone":
			_case_max_speed_t_bone()
		"world_recheck_clamps":
			_case_world_recheck_clamps()
		"saturation_and_caps":
			_case_saturation_and_caps()
		"refusals_and_purity":
			_case_refusals_and_purity()
		"resolver_cost":
			_case_resolver_cost()
		"source_contract":
			_case_source_contract()
		_:
			d.check(false, "unknown case %s" % case_id)


# --- Variant runner ---------------------------------------------------------


func _labels(scenario: WorldScript.Scenario, reversed: bool) -> Dictionary:
	var labels := {}
	var count := scenario.cars.size()
	for index in range(count):
		var slot := count - 1 - index if reversed else index
		labels[scenario.cars[index].key] = "car.%02d" % slot
	return labels


func _analytic_probe(scenario: WorldScript.Scenario) -> CarCarResolver.WorldProbe:
	var probe := ProbesScript.AnalyticWallProbe.new()
	for wall in scenario.walls:
		probe.add_wall(wall[0], wall[1], wall[2])
	return probe


func _new_world(
	scenario: WorldScript.Scenario,
	probe: CarCarResolver.WorldProbe,
	reversed_labels: bool,
	reverse_input: bool
) -> RefCounted:
	var world: RefCounted = WorldScript.new()
	world.setup(scenario, probe, _labels(scenario, reversed_labels), reverse_input)
	world.run()
	return world


## Runs all five variants on fresh analytic probes and checks order
## independence and fresh-world equality. Returns the canonical world.
func _run_variants(scenario: WorldScript.Scenario) -> RefCounted:
	var canonical := _new_world(scenario, _analytic_probe(scenario), false, false)
	var reversed_input := _new_world(scenario, _analytic_probe(scenario), false, true)
	var relabeled := _new_world(scenario, _analytic_probe(scenario), true, false)
	var relabeled_reversed := _new_world(scenario, _analytic_probe(scenario), true, true)
	var fresh := _new_world(scenario, _analytic_probe(scenario), false, false)
	_check_variants(scenario, canonical, reversed_input, relabeled, relabeled_reversed, fresh)
	return canonical


func _check_variants(
	scenario: WorldScript.Scenario,
	canonical: RefCounted,
	reversed_input: RefCounted,
	relabeled: RefCounted,
	relabeled_reversed: RefCounted,
	fresh: RefCounted
) -> void:
	for world: RefCounted in [canonical, reversed_input, relabeled, relabeled_reversed, fresh]:
		d.check(str(world.failure).is_empty(), "%s: world failure '%s'" % [scenario.id, world.failure])
		d.check_equal(int(world.tick), scenario.ticks, "%s: ran every tick" % scenario.id)
	var full := str(canonical.full_digest())
	var physical := str(canonical.physical_digest())
	d.check_equal(str(reversed_input.full_digest()), full, "%s: reversed input order gives the identical full digest" % scenario.id)
	d.check_equal(str(fresh.full_digest()), full, "%s: fresh world gives the identical full digest" % scenario.id)
	d.check_equal(str(relabeled.physical_digest()), physical, "%s: reversed participant order (relabeled) gives the identical physical digest" % scenario.id)
	d.check_equal(str(relabeled_reversed.physical_digest()), physical, "%s: reversed labels and input give the identical physical digest" % scenario.id)
	measurements["full_digest"] = full
	measurements["physical_digest"] = physical


## Per-tick invariants on one world.
func _check_invariants(
	world: RefCounted,
	options: Dictionary = {}
) -> void:
	var scenario: WorldScript.Scenario = world.scenario
	var config: CarCarResolver.Config = scenario.config if scenario.config != null else CarCarResolver.Config.new()
	var allow_recovery := bool(options.get("allow_recovery", false))
	var wall_tolerance := float(options.get("wall_tolerance", ANALYTIC_WALL_TOLERANCE_M))
	var analytic := _analytic_probe(scenario)
	var max_overlap := 0.0
	var min_wall_clearance := INF
	var contacts_total := 0
	var saturated_ticks := 0
	var fallback_modes := {}
	var world_clamps := 0
	var wall_constraints := 0
	var max_correction := 0.0
	var max_pass_correction := 0.0
	var momentum_ticks := 0
	var response_iterations_max := 0
	var correction_passes_max := 0
	var late_overlaps := 0
	var safety_impulses := 0
	var recovery_flags := 0
	for record: Dictionary in world.ticks:
		var tick := int(record["tick"])
		var result: CarCarResolver.Result = record["result"]
		var participants: Array = record["participants"]
		contacts_total += result.contacts.size()
		world_clamps += result.world_clamps
		wall_constraints += result.wall_constraints
		response_iterations_max = maxi(response_iterations_max, result.response_iterations)
		correction_passes_max = maxi(correction_passes_max, result.correction_passes)
		late_overlaps += result.late_overlap_pairs
		safety_impulses += result.final_safety_impulses
		if result.velocity_saturated:
			saturated_ticks += 1
		fallback_modes[result.fallback_mode] = int(fallback_modes.get(result.fallback_mode, 0)) + 1
		d.check(result.response_iterations <= config.max_response_iterations, "tick %d: response iterations within budget" % tick)
		d.check(result.correction_passes <= config.max_correction_passes, "tick %d: correction passes within budget" % tick)
		d.check_equal(result.unresolved_inward_pairs, 0, "tick %d: no unresolved inward pair" % tick)
		d.check_equal(result.probe_faults, 0, "tick %d: no probe faults" % tick)
		var by_id := {}
		for raw: Variant in participants:
			var participant: CarCarResolver.Participant = raw
			by_id[participant.id] = participant
		var momentum := Vector3.ZERO
		var momentum_scale := 0.0
		for outcome in result.outcomes:
			var participant: CarCarResolver.Participant = by_id[outcome.id]
			var ok := (
				ChecksScript.finite3(outcome.accepted_displacement_m)
				and ChecksScript.finite3(outcome.final_velocity_m_s)
				and ChecksScript.finite3(outcome.correction_m)
				and is_finite(outcome.final_heading_rad)
			)
			d.check(ok, "tick %d %s: finite outputs" % [tick, outcome.id])
			d.check_equal(outcome.accepted_displacement_m.y, participant.proposed_displacement_m.y, "tick %d %s: no vertical displacement change" % [tick, outcome.id])
			d.check_equal(outcome.final_velocity_m_s.y, participant.proposed_velocity_m_s.y, "tick %d %s: no vertical velocity change" % [tick, outcome.id])
			d.check_equal(outcome.correction_m.y, 0.0, "tick %d %s: correction is planar" % [tick, outcome.id])
			d.check_equal(outcome.final_heading_rad, participant.proposed_heading_rad, "tick %d %s: heading unchanged" % [tick, outcome.id])
			d.check_at_most(outcome.max_pass_correction_m, config.max_correction_per_pass_m + 1e-9, "tick %d %s: per-pass correction cap" % [tick, outcome.id])
			d.check_at_most(outcome.correction_m.length(), config.max_total_correction_m + 1e-5, "tick %d %s: total correction cap" % [tick, outcome.id])
			max_correction = maxf(max_correction, outcome.correction_m.length())
			max_pass_correction = maxf(max_pass_correction, outcome.max_pass_correction_m)
			if outcome.needs_recovery:
				recovery_flags += 1
			if not allow_recovery:
				d.check(not outcome.needs_recovery, "tick %d %s: no recovery needed" % [tick, outcome.id])
			momentum += (outcome.final_velocity_m_s - outcome.pre_response_velocity_m_s) * participant.mass_kg
			momentum_scale += participant.proposed_velocity_m_s.length() * participant.mass_kg
		if result.wall_constraints == 0 and result.world_clamps == 0:
			momentum_ticks += 1
			d.check_at_most(momentum.length(), MOMENTUM_RELATIVE_TOLERANCE * maxf(momentum_scale, 1.0), "tick %d: resolver conserves planar momentum" % tick)
		for contact in result.contacts:
			d.check_equal(contact.normal_world.y, 0.0, "tick %d: contact normal is planar" % tick)
			d.check_close(contact.normal_world.length(), 1.0, 1e-5, "tick %d: contact normal is unit" % tick)
			d.check_at_most(contact.residual_approach_m_s, config.approach_tolerance_m_s, "tick %d: no residual inward velocity" % tick)
			d.check(contact.toi_fraction >= 0.0 and contact.toi_fraction <= 1.0, "tick %d: contact time in tick" % tick)
		# Independent geometry on the committed snapshot.
		var cars: Array = world.cars
		for i in range(cars.size()):
			var car_a = cars[i]
			var snapshot_a: Array = record["snapshot"][car_a.key]
			if not scenario.walls.is_empty():
				var clearance: float = analytic.min_clearance(snapshot_a[0], snapshot_a[2], car_a.spec.hull)
				min_wall_clearance = minf(min_wall_clearance, clearance)
			for j in range(i + 1, cars.size()):
				var car_b = cars[j]
				if not car_a.spec.contact_enabled or not car_b.spec.contact_enabled:
					continue
				var snapshot_b: Array = record["snapshot"][car_b.key]
				var depth := ChecksScript.overlap_depth(
					snapshot_a[0], snapshot_a[2], car_a.spec.hull,
					snapshot_b[0], snapshot_b[2], car_b.spec.hull
				)
				max_overlap = maxf(max_overlap, depth)
				if not allow_recovery:
					d.check_at_most(depth, OVERLAP_TOLERANCE_M, "tick %d %s/%s: committed overlap within tolerance" % [tick, car_a.key, car_b.key])
		if not scenario.walls.is_empty():
			d.check_at_least(min_wall_clearance, -wall_tolerance, "tick %d: no wall penetration" % tick)
		_check_tick_events(record, result, by_id)
	d.check(world.produce_refusals.is_empty(), "producer accepted every resolver witness %s" % [world.produce_refusals])
	d.check(world.publish_refusals.is_empty(), "ledger accepted every record %s" % [world.publish_refusals])
	d.check_equal(int(world.ledger.event_count()), int(world.events.size()), "ledger retains every published record")
	d.check_equal(int(world.events.size()) % 2, 0, "events come in perspective pairs")
	measurements["ticks"] = world.tick
	measurements["contacts_total"] = contacts_total
	measurements["events"] = world.events.size()
	measurements["contact_epochs"] = world.events.size() / 2
	measurements["max_committed_overlap_m"] = max_overlap
	measurements["min_wall_clearance_m"] = min_wall_clearance if min_wall_clearance != INF else null
	measurements["max_correction_m"] = max_correction
	measurements["max_pass_correction_m"] = max_pass_correction
	measurements["velocity_saturated_ticks"] = saturated_ticks
	measurements["fallback_modes"] = fallback_modes
	measurements["wall_constraints"] = wall_constraints
	measurements["world_clamps"] = world_clamps
	measurements["momentum_checked_ticks"] = momentum_ticks
	measurements["max_response_iterations"] = response_iterations_max
	measurements["max_correction_passes"] = correction_passes_max
	measurements["late_overlap_pairs"] = late_overlaps
	measurements["final_safety_impulses"] = safety_impulses
	measurements["recovery_flags"] = recovery_flags


## Paired records: shared contact ID, opposite perspectives, opposite normals,
## and severity equal to each primary's committed planar velocity change.
func _check_tick_events(record: Dictionary, result: CarCarResolver.Result, by_id: Dictionary) -> void:
	var tick := int(record["tick"])
	var events: Array = record["events"]
	d.check_equal(events.size() % 2, 0, "tick %d: events come in pairs" % tick)
	for index in range(0, events.size() - 1, 2):
		var first: ImpactEvent = events[index]
		var second: ImpactEvent = events[index + 1]
		d.check(first.is_opposite_perspective(second), "tick %d: records are opposite perspectives" % tick)
		d.check(second.is_opposite_perspective(first), "tick %d: perspective relation is symmetric" % tick)
		d.check_equal(first.contact_normal_world_m, -second.contact_normal_world_m, "tick %d: perspective normals are opposite" % tick)
		d.check_equal(first.contact_point_world_m, second.contact_point_world_m, "tick %d: perspectives share the world point" % tick)
		for event: ImpactEvent in [first, second]:
			d.check(event.is_committed() and event.is_valid(), "tick %d %s: committed valid record" % [tick, event.event_id])
			var outcome := result.outcome_for(event.primary_car_id)
			var change := outcome.final_velocity_m_s - outcome.pre_response_velocity_m_s
			change.y = 0.0
			d.check_close(event.severity_m_s, change.length(), SEVERITY_TOLERANCE_M_S, "tick %d %s: severity is the committed velocity change" % [tick, event.event_id])
			d.check_equal(event.post_contact_velocity_world_m_s, Vector3(outcome.final_velocity_m_s.x, 0.0, outcome.final_velocity_m_s.z), "tick %d %s: post velocity is the committed velocity" % [tick, event.event_id])
			d.check_equal(event.imparted_motion_m, outcome.imparted_motion_m, "tick %d %s: imparted motion is the resolver displacement change" % [tick, event.event_id])
			d.check(by_id.has(event.other_car_id), "tick %d %s: other car participates" % [tick, event.event_id])


func _first_contact_record(world: RefCounted) -> Dictionary:
	for record: Dictionary in world.ticks:
		var result: CarCarResolver.Result = record["result"]
		if not result.contacts.is_empty():
			return record
	return {}


func _outcome(record: Dictionary, world: RefCounted, key: String) -> CarCarResolver.ParticipantOutcome:
	var result: CarCarResolver.Result = record["result"]
	return result.outcome_for(world.car_by_key(key).label)


func _participant(record: Dictionary, world: RefCounted, key: String) -> CarCarResolver.Participant:
	var label: String = world.car_by_key(key).label
	for raw: Variant in record["participants"]:
		var participant: CarCarResolver.Participant = raw
		if participant.id == label:
			return participant
	return null


func _event_for(record: Dictionary, world: RefCounted, key: String) -> ImpactEvent:
	var label: String = world.car_by_key(key).label
	for raw: Variant in record["events"]:
		var event: ImpactEvent = raw
		if event.primary_car_id == label:
			return event
	return null


func _pair_keys_with_events(world: RefCounted) -> Dictionary:
	var pairs := {}
	for event: ImpactEvent in world.events:
		var keys := [world.key_by_label[event.primary_car_id], world.key_by_label[event.other_car_id]]
		keys.sort()
		pairs["%s-%s" % keys] = true
	return pairs


# --- Scenario cases --------------------------------------------------------


func _case_rear_end(mass_weighted: bool) -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "rear_end_mass_weighted" if mass_weighted else "rear_end"
	scenario.ticks = 60
	var mass_a := 1800.0 if mass_weighted else 1200.0
	var mass_b := 900.0 if mass_weighted else 1200.0
	scenario.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -30), Vector3(0, 0, -30), mass_a)
	scenario.add_car("p1", Vector3(0, Y, -4.2), 0.0, Vector3(0, 0, -20), Vector3(0, 0, -20), mass_b)
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "rear-end contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	d.check_equal(int(record["tick"]), 3, "first contact on tick 3")
	d.check_equal(result.contacts.size(), 1, "exactly one contact")
	var contact := result.contacts[0]
	d.check(not contact.initially_overlapping, "swept first touch, not a starting overlap")
	d.check_close(contact.toi_fraction, 0.4, 1e-5, "contact time from the relative sweep")
	d.check_equal(contact.normal_world, Vector3(0, 0, 1), "normal points from the leading car into the trailing car")
	var a := _outcome(record, world, "p0")
	var b := _outcome(record, world, "p1")
	var pa := _participant(record, world, "p0")
	var pb := _participant(record, world, "p1")
	var a_front := pa.start_origin_m.z + pa.proposed_displacement_m.z * contact.toi_fraction - HULL.z * 0.5
	var b_rear := pb.start_origin_m.z + pb.proposed_displacement_m.z * contact.toi_fraction + HULL.z * 0.5
	d.check_close(contact.point_world.z, a_front, 1e-5, "point lies on the trailing car's front face")
	d.check_close(contact.point_world.z, b_rear, 1e-5, "point lies on the leading car's rear face")
	d.check_close(contact.point_world.x, 0.0, 1e-6, "point is centred laterally")
	d.check_close(contact.point_world.y, Y, 1e-6, "point at the shared hull mid-height")
	var approach := 10.0
	var bounce := minf(0.15 * approach, 2.0)
	var expected_impulse := (approach + bounce) / (1.0 / mass_a + 1.0 / mass_b)
	d.check_close(contact.normal_impulse_n_s, expected_impulse, 1e-3, "mass-weighted normal impulse")
	var change_a := (a.final_velocity_m_s - a.pre_response_velocity_m_s).z
	var change_b := (b.final_velocity_m_s - b.pre_response_velocity_m_s).z
	d.check_close(change_a, expected_impulse / mass_a, 1e-4, "trailing car slows by impulse / mass")
	d.check_close(change_b, -expected_impulse / mass_b, 1e-4, "leading car speeds up by impulse / mass")
	d.check_close(mass_a * change_a + mass_b * change_b, 0.0, 1e-2, "equal and opposite impulses")
	d.check_close((a.final_velocity_m_s - b.final_velocity_m_s).dot(contact.normal_world), bounce, 1e-4, "capped restitution separation speed")
	if mass_weighted:
		d.check_close(absf(change_b), 2.0 * absf(change_a), 1e-4, "half-mass car takes twice the velocity change")
	var event_a := _event_for(record, world, "p0")
	var event_b := _event_for(record, world, "p1")
	d.check(event_a != null and event_b != null, "both perspectives published on the contact tick")
	if event_a != null and event_b != null:
		d.check_equal(event_a.region, ImpactEvent.ContactRegion.FRONT, "trailing car struck at the front")
		d.check_equal(event_b.region, ImpactEvent.ContactRegion.REAR, "leading car struck at the rear")
		d.check_close(event_b.severity_m_s / maxf(event_a.severity_m_s, 1e-9), mass_a / mass_b, 1e-4, "severity ratio follows inverse mass")
	d.check(world.events.size() >= 4, "separated recontact opens a new epoch")
	measurements["first_contact_tick"] = record["tick"]
	measurements["toi"] = contact.toi_fraction
	measurements["normal_impulse_n_s"] = contact.normal_impulse_n_s
	measurements["delta_v_m_s"] = [change_a, change_b]


func _case_side_swipe() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "side_swipe"
	scenario.ticks = 45
	scenario.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(3, 0, -26), Vector3(3, 0, -26))
	scenario.add_car("p1", Vector3(1.92, Y, -0.5), 0.0, Vector3(0, 0, -22), Vector3(0, 0, -22))
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "side contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	var contact := result.contacts[0]
	d.check_equal(int(record["tick"]), 3, "first side contact on tick 3")
	d.check_close(contact.toi_fraction, 0.4, 1e-5, "lateral contact time")
	d.check_equal(contact.normal_world, Vector3(-1, 0, 0), "normal points from the right car into the left car")
	var a := _outcome(record, world, "p0")
	var b := _outcome(record, world, "p1")
	var normal_change := absf((a.final_velocity_m_s - a.pre_response_velocity_m_s).x)
	var forward_change_a := (a.final_velocity_m_s - a.pre_response_velocity_m_s).z
	var forward_change_b := (b.final_velocity_m_s - b.pre_response_velocity_m_s).z
	d.check(forward_change_a > 0.0, "faster car loses forward speed")
	d.check(forward_change_b < 0.0, "slower car gains forward speed")
	d.check_at_most(absf(forward_change_a), 0.3 * normal_change + 1e-5, "friction speed loss is bounded by mu times the normal change")
	d.check_at_most(absf(contact.tangent_impulse_n_s), 0.3 * contact.normal_impulse_n_s + 1e-6, "Coulomb-limited tangential impulse")
	d.check_at_most(absf(forward_change_a), 2.0, "side contact produces modest speed loss")
	d.check_at_least((a.final_velocity_m_s - b.final_velocity_m_s).dot(contact.normal_world), 0.0, "cars no longer close laterally")
	var event_a := _event_for(record, world, "p0")
	var event_b := _event_for(record, world, "p1")
	if event_a != null and event_b != null:
		d.check_equal(event_a.region, ImpactEvent.ContactRegion.RIGHT, "left car struck on its right side")
		d.check_equal(event_b.region, ImpactEvent.ContactRegion.LEFT, "right car struck on its left side")
	else:
		d.check(false, "side contact publishes both perspectives")
	d.check_equal(world.events.size(), 2, "sustained grinding contact publishes one pair")
	measurements["forward_change_m_s"] = [forward_change_a, forward_change_b]
	measurements["normal_change_m_s"] = normal_change


func _case_offset_aligned() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "offset_aligned"
	scenario.ticks = 40
	scenario.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -28), Vector3(0, 0, -28))
	scenario.add_car("p1", Vector3(1.3, Y, -4.1), 0.0, Vector3(0, 0, -18), Vector3(0, 0, -18))
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "offset contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	var contact := result.contacts[0]
	d.check_equal(contact.normal_world, Vector3(0, 0, 1), "aligned faces give a longitudinal normal")
	d.check_close(contact.point_world.x, 0.65, 1e-5, "point is the midpoint of the shared face span")
	d.check_close(contact.tangent_impulse_n_s, 0.0, 1e-9, "no tangential slip, no friction")
	var event_a := _event_for(record, world, "p0")
	var event_b := _event_for(record, world, "p1")
	if event_a != null and event_b != null:
		d.check_equal(event_a.region, ImpactEvent.ContactRegion.FRONT, "trailing car struck at the front")
		d.check_equal(event_b.region, ImpactEvent.ContactRegion.REAR, "leading car struck at the rear")
		d.check(event_a.contact_point_local_m.x > 0.0, "contact on the trailing car's right half")
		d.check(event_b.contact_point_local_m.x < 0.0, "contact on the leading car's left half")
	else:
		d.check(false, "offset contact publishes both perspectives")
	measurements["contact_point_x"] = contact.point_world.x


func _case_offset_yawed() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "offset_yawed"
	scenario.ticks = 40
	var yaw := 0.2
	var forward := Vector3(sin(yaw), 0.0, -cos(yaw))
	var right := Vector3(cos(yaw), 0.0, sin(yaw))
	var front_left := forward * 1.9 - right * 0.9
	scenario.add_car("p0", Vector3(0, Y, 0), yaw, forward * 28.0, forward * 28.0)
	scenario.add_car("p1", Vector3(-0.3, Y, front_left.z - 0.25 - 1.9), 0.0, Vector3(0, 0, -18), Vector3(0, 0, -18))
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "yawed corner contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	var contact := result.contacts[0]
	var pa := _participant(record, world, "p0")
	var corner := pa.start_origin_m + pa.proposed_displacement_m * contact.toi_fraction + front_left
	d.check_close(contact.normal_world.x, 0.0, 1e-6, "normal is the struck car's rear-face normal (x)")
	d.check_close(contact.normal_world.z, 1.0, 1e-6, "normal is the struck car's rear-face normal (z)")
	d.check_close(contact.point_world.x, corner.x, 1e-4, "point is the striking corner (x)")
	d.check_close(contact.point_world.z, corner.z, 1e-4, "point is the striking corner (z)")
	d.check(absf(contact.tangent_impulse_n_s) > 0.0, "lateral slip produces a friction deflection")
	d.check_at_most(absf(contact.tangent_impulse_n_s), 0.3 * contact.normal_impulse_n_s + 1e-6, "deflection is Coulomb bounded")
	var b := _outcome(record, world, "p1")
	d.check(b.final_velocity_m_s.x > 0.0, "struck car is deflected toward the striker's slip")
	var event_a := _event_for(record, world, "p0")
	var event_b := _event_for(record, world, "p1")
	if event_a != null and event_b != null:
		# The producer classifies in the committed (end-of-tick) frame, per
		# TECHNICAL_DESIGN. The striking corner is an exact front/left tie at
		# contact time; the car's travel after the contact moves the point
		# rearward in its own frame, so front or left are both truthful.
		d.check(
			event_a.region == ImpactEvent.ContactRegion.FRONT
			or event_a.region == ImpactEvent.ContactRegion.LEFT,
			"striking front-left corner classifies as front or left (got %s)" % event_a.region_name()
		)
		d.check_close(event_a.contact_point_local_m.x, -0.9, 0.05, "local point sits on the striker's left edge")
		d.check(event_a.contact_point_local_m.z >= -1.9 - 1e-3 and event_a.contact_point_local_m.z <= -1.9 + 0.6, "local point sits at the striker's nose")
		d.check_equal(event_b.region, ImpactEvent.ContactRegion.REAR, "struck face classifies as rear")
		measurements["striker_region"] = event_a.region_name()
	else:
		d.check(false, "yawed contact publishes both perspectives")
	measurements["struck_lateral_velocity_m_s"] = b.final_velocity_m_s.x
	measurements["tangent_impulse_n_s"] = contact.tangent_impulse_n_s


func _case_three_car_pileup() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "three_car_pileup"
	scenario.ticks = 90
	for spec in [
		["p0", 0.0, -32.0], ["p1", -4.58, -12.0], ["p2", -8.4, -12.0],
	]:
		var car := scenario.add_car(spec[0], Vector3(0, Y, spec[1]), 0.0, Vector3(0, 0, spec[2]), Vector3(0, 0, spec[2]))
		car.max_accel = 6.0
	var world := _run_variants(scenario)
	_check_invariants(world)
	var pairs := _pair_keys_with_events(world)
	d.check(pairs.has("p0-p1"), "trailing car and middle car publish a contact")
	d.check(pairs.has("p1-p2"), "middle car and leading car publish a contact")
	d.check(not pairs.has("p0-p2"), "non-adjacent cars never touch")
	var front_peak := 0.0
	for record: Dictionary in world.ticks:
		var snapshot: Dictionary = record["snapshot"]
		front_peak = maxf(front_peak, -float((snapshot["p2"][1] as Vector3).z))
	d.check(front_peak > 12.5, "the impulse propagates through the pile to the leading car")
	measurements["leading_car_peak_speed_m_s"] = front_peak
	measurements["published_pairs"] = pairs.keys()


func _squeeze_scenario(id: String) -> WorldScript.Scenario:
	var scenario := WorldScript.Scenario.new()
	scenario.id = id
	scenario.ticks = 120
	scenario.walls.append(PackedFloat64Array([1.0, 0.0, -3.7]))
	scenario.walls.append(PackedFloat64Array([-1.0, 0.0, -3.7]))
	scenario.slabs.append(AABB(Vector3(-5.7, -1.0, -400.0), Vector3(2.0, 4.0, 800.0)))
	scenario.slabs.append(AABB(Vector3(3.7, -1.0, -400.0), Vector3(2.0, 4.0, 800.0)))
	var layout := [
		["p0", -2.75, -20.0, 3.0], ["p1", -0.92, -21.0, 2.0],
		["p2", 0.92, -22.0, 1.0], ["p3", 2.75, -20.0, 0.5],
	]
	for spec in layout:
		var velocity := Vector3(spec[3], 0, spec[2])
		var car := scenario.add_car(spec[0], Vector3(spec[1], Y, 0), 0.0, velocity, velocity)
		car.max_accel = 10.0
	return scenario


## Four abreast in a 7.4 m corridor (7.2 m of hulls), all steering right into
## the barrier; they pile against it with the right car squeezed.
func _case_four_car_squeeze() -> void:
	var scenario := _squeeze_scenario("four_car_squeeze")
	var world := _run_variants(scenario)
	_check_invariants(world)
	_check_squeeze_specifics(world)
	for car in world.cars:
		_squeeze_analytic_final[car.key] = car.origin


func _check_squeeze_specifics(world: RefCounted) -> void:
	var pairs := _pair_keys_with_events(world)
	for pair in ["p0-p1", "p1-p2", "p2-p3"]:
		d.check(pairs.has(pair), "squeeze pair %s publishes a contact" % pair)
	d.check_equal(pairs.size(), 3, "only adjacent cars touch")
	d.check(int(measurements.get("wall_constraints", 0)) > 0, "speculative wall constraints engaged")
	var right_car = world.car_by_key("p3")
	d.check(right_car.origin.x + 0.9 <= 3.7 + 1e-4, "squeezed car remains inside the right barrier")
	var span := 0.0
	var left_car = world.car_by_key("p0")
	span = (right_car.origin.x + 0.9) - (left_car.origin.x - 0.9)
	d.check_at_most(span, 7.2 + 3 * 0.02 + 0.05, "the four cars end compressed against each other")
	measurements["final_span_m"] = span
	var slowest := INF
	var fastest := -INF
	for car in world.cars:
		slowest = minf(slowest, -car.velocity.z)
		fastest = maxf(fastest, -car.velocity.z)
	# Friction may grind speeds together, but a squeeze must not glue them.
	d.check(fastest - slowest > 0.1, "squeezed cars keep distinct forward speeds (spread %.3f m/s)" % (fastest - slowest))
	measurements["final_forward_speed_spread_m_s"] = fastest - slowest


func _case_four_car_squeeze_jolt() -> void:
	var scenario := _squeeze_scenario("four_car_squeeze_jolt")
	d.check_equal(str(ProjectSettings.get_setting("physics/3d/physics_engine")), "Jolt Physics", "real probe backend is Jolt Physics")
	var worlds: Array[RefCounted] = []
	var probes: Array = []
	var variants := [[false, false], [false, true], [true, false], [true, true], [false, false]]
	for variant in variants:
		var probe = ProbesScript.JoltWallProbe.build(self, scenario.slabs)
		for _frame in range(3):
			await get_tree().physics_frame
		var world := _new_world(scenario, probe, variant[0], variant[1])
		worlds.append(world)
		probes.append(probe)
	_check_variants(scenario, worlds[0], worlds[1], worlds[2], worlds[3], worlds[4])
	_check_invariants(worlds[0], {"wall_tolerance": JOLT_WALL_TOLERANCE_M})
	_check_squeeze_specifics(worlds[0])
	var probe = probes[0]
	var jolt_overlaps := 0
	for record: Dictionary in worlds[0].ticks:
		for car in worlds[0].cars:
			var snapshot: Array = record["snapshot"][car.key]
			if probe.overlaps(snapshot[0], snapshot[2], car.spec.hull, JOLT_WALL_TOLERANCE_M):
				jolt_overlaps += 1
	d.check_equal(jolt_overlaps, 0, "Jolt reports no hull-wall overlap beyond tolerance at any committed pose")
	d.check(int(probe.calls) > 0, "the Jolt probe answered resolver and proposal queries")
	d.check_equal(int(probe.normal_misses), 0, "every Jolt hit supplied a contact normal")
	var largest_difference := 0.0
	for car in worlds[0].cars:
		if _squeeze_analytic_final.has(car.key):
			largest_difference = maxf(largest_difference, (car.origin - (_squeeze_analytic_final[car.key] as Vector3)).length())
	d.check(not _squeeze_analytic_final.is_empty(), "analytic squeeze ran first for comparison")
	d.check_at_most(largest_difference, 0.05, "Jolt and analytic barriers give the same squeeze outcome within 5 cm")
	measurements["jolt_probe_calls"] = probe.calls
	measurements["jolt_starting_overlaps"] = probe.starting_overlaps
	measurements["jolt_parallel_clears"] = probe.parallel_clears
	measurements["final_position_difference_vs_analytic_m"] = largest_difference
	for item in probes:
		(item.root as Node).queue_free()
	await get_tree().physics_frame


func _case_separated_controls() -> void:
	var controls := {}
	var parallel := WorldScript.Scenario.new()
	parallel.id = "control_parallel_gap"
	parallel.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -25), Vector3(0, 0, -25))
	parallel.add_car("p1", Vector3(2.1, Y, 0), 0.0, Vector3(0, 0, -25), Vector3(0, 0, -25))
	controls[parallel.id] = parallel

	var crossing := WorldScript.Scenario.new()
	crossing.id = "control_time_separated_crossing"
	crossing.ticks = 6
	crossing.add_car("p0", Vector3(-3.1, Y, 2.5), PI * 0.5, Vector3(30, 0, 0), Vector3(30, 0, 0))
	crossing.add_car("p1", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -60), Vector3(0, 0, -60))
	controls[crossing.id] = crossing

	var overpass := WorldScript.Scenario.new()
	overpass.id = "control_overpass"
	overpass.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -30), Vector3(0, 0, -30))
	overpass.add_car("p1", Vector3(-1.0, Y + 6.0, -1.0), PI * 0.5, Vector3(30, 0, 0), Vector3(30, 0, 0))
	controls[overpass.id] = overpass

	var immune := WorldScript.Scenario.new()
	immune.id = "control_immune_overlap"
	immune.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -10), Vector3(0, 0, -10))
	var ghost := immune.add_car("p1", Vector3(0.5, Y, -1.0), 0.0, Vector3(0, 0, -10), Vector3(0, 0, -10))
	ghost.contact_enabled = false
	controls[immune.id] = immune

	var diverging := WorldScript.Scenario.new()
	diverging.id = "control_diverging_touch"
	diverging.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(-2, 0, -20), Vector3(-2, 0, -20))
	diverging.add_car("p1", Vector3(1.8, Y, 0), 0.0, Vector3(2, 0, -20), Vector3(2, 0, -20))
	controls[diverging.id] = diverging

	var near_miss := WorldScript.Scenario.new()
	near_miss.id = "control_max_speed_near_miss"
	near_miss.ticks = 12
	near_miss.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -65), Vector3(0, 0, -65))
	near_miss.add_car("p1", Vector3(2.0, Y, -12.0), PI, Vector3(0, 0, 65), Vector3(0, 0, 65))
	controls[near_miss.id] = near_miss

	var summaries := {}
	for id: String in controls:
		var scenario: WorldScript.Scenario = controls[id]
		var world := _run_variants(scenario)
		_check_invariants(world)
		var contacts := 0
		var touched := 0
		for record: Dictionary in world.ticks:
			var result: CarCarResolver.Result = record["result"]
			contacts += result.contacts.size()
			for outcome in result.outcomes:
				if outcome.touched:
					touched += 1
				var participant := _participant_by_label(record, outcome.id)
				d.check_equal(outcome.accepted_displacement_m, participant.proposed_displacement_m, "%s: accepted displacement is the proposal bit for bit" % id)
				d.check_equal(outcome.final_velocity_m_s, participant.proposed_velocity_m_s, "%s: velocity is the proposal bit for bit" % id)
				d.check_equal(outcome.correction_m, Vector3.ZERO, "%s: no correction" % id)
		d.check_equal(contacts, 0, "%s: no contact detected" % id)
		d.check_equal(touched, 0, "%s: no participant touched" % id)
		d.check_equal(world.events.size(), 0, "%s: no event published" % id)
		summaries[id] = {"ticks": world.tick, "contacts": contacts}

	# The crossing control discriminates: sweeping A against B frozen at its
	# tick-start pose (the forbidden independent-sweep shortcut) finds a hit.
	var naive := CarCarResolver.new()
	var a := _participant_from(crossing.cars[0], "a")
	var b := _participant_from(crossing.cars[1], "b")
	b.proposed_displacement_m = Vector3.ZERO
	var frozen := naive.resolve([a, b], CarCarResolver.WorldProbe.new())
	d.check(frozen.ok and frozen.contacts.size() == 1, "sweeping against a frozen rival reports a false contact (discriminating control)")
	var overpass_planar := ChecksScript.overlap_depth(
		Vector3(0, 0, 0), 0.0, HULL, Vector3(-1.0, 0.0, -1.0), PI * 0.5, HULL
	)
	d.check(overpass_planar > 0.0, "overpass footprints overlap in plan (discriminating control)")
	measurements["controls"] = summaries
	measurements["frozen_rival_contacts"] = frozen.contacts.size()


func _case_max_speed_head_on_offset() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "max_speed_head_on_offset"
	scenario.ticks = 20
	scenario.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -65), Vector3(0, 0, -65))
	scenario.add_car("p1", Vector3(1.5, Y, -4.8), PI, Vector3(0, 0, 65), Vector3(0, 0, 65))
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "max-speed head-on contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	var contact := result.contacts[0]
	d.check_equal(int(record["tick"]), 1, "contact inside the first tick")
	d.check_close(contact.toi_fraction, 1.0 / (130.0 * DT), 1e-5, "swept contact time at 130 m/s closing")
	d.check_at_least(absf(contact.normal_world.z), 0.999999, "normal is longitudinal, not the endpoint's lateral axis")
	d.check(not result.velocity_saturated, "four iterations resolve a 130 m/s closing contact")
	var pa := _participant(record, world, "p0")
	var pb := _participant(record, world, "p1")
	var end_lateral := ChecksScript.overlap_depth(pa.start_origin_m + pa.proposed_displacement_m, 0.0, HULL, pb.start_origin_m + pb.proposed_displacement_m, PI, HULL)
	d.check_close(end_lateral, 0.3, 1e-4, "endpoint-only overlap would resolve along the 0.3 m lateral axis (discriminating control)")
	var a := _outcome(record, world, "p0")
	var b := _outcome(record, world, "p1")
	d.check_close((a.final_velocity_m_s - a.pre_response_velocity_m_s).length(), 66.0, 1e-3, "bounded plastic-plus-capped-bounce change for car A")
	d.check_close((b.final_velocity_m_s - b.pre_response_velocity_m_s).length(), 66.0, 1e-3, "bounded plastic-plus-capped-bounce change for car B")
	for later: Dictionary in world.ticks:
		var snapshot: Dictionary = later["snapshot"]
		var za := float((snapshot["p0"][0] as Vector3).z)
		var zb := float((snapshot["p1"][0] as Vector3).z)
		d.check(za - zb >= HULL.z - OVERLAP_TOLERANCE_M, "tick %d: no pass-through at maximum speed" % int(later["tick"]))
	measurements["toi"] = contact.toi_fraction
	measurements["response_iterations"] = result.response_iterations
	measurements["endpoint_lateral_overlap_m"] = end_lateral


func _case_max_speed_t_bone() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "max_speed_t_bone"
	scenario.ticks = 20
	scenario.add_car("p0", Vector3(-3.0, Y, 0), PI * 0.5, Vector3(65, 0, 0), Vector3(65, 0, 0))
	scenario.add_car("p1", Vector3(0, Y, 0.3), 0.0, Vector3(0, 0, -30), Vector3(0, 0, -30))
	var world := _run_variants(scenario)
	_check_invariants(world)
	var record := _first_contact_record(world)
	d.check(not record.is_empty(), "max-speed T-bone contact occurs")
	if record.is_empty():
		return
	var result: CarCarResolver.Result = record["result"]
	var contact := result.contacts[0]
	d.check_close(contact.normal_world.x, -1.0, 1e-6, "normal points from the struck side into the striker")
	var b := _outcome(record, world, "p1")
	d.check(b.final_velocity_m_s.x > 0.0, "struck car is pushed sideways")
	d.check_at_most(absf(contact.tangent_impulse_n_s), 0.3 * contact.normal_impulse_n_s + 1e-6, "deflection is Coulomb bounded")
	var event_a := _event_for(record, world, "p0")
	var event_b := _event_for(record, world, "p1")
	if event_a != null and event_b != null:
		d.check_equal(event_a.region, ImpactEvent.ContactRegion.FRONT, "striker hit at the front")
		d.check_equal(event_b.region, ImpactEvent.ContactRegion.LEFT, "struck car hit on its left side")
	else:
		d.check(false, "T-bone publishes both perspectives")
	for later: Dictionary in world.ticks:
		var snapshot: Dictionary = later["snapshot"]
		var a_origin := snapshot["p0"][0] as Vector3
		var b_origin := snapshot["p1"][0] as Vector3
		# Only while the striker's nose is alongside the struck flank.
		if absf(a_origin.z - b_origin.z) < 2.8 - OVERLAP_TOLERANCE_M:
			d.check(b_origin.x - a_origin.x >= 2.8 - OVERLAP_TOLERANCE_M, "tick %d: striker never passes through the struck side" % int(later["tick"]))
	measurements["struck_lateral_velocity_m_s"] = b.final_velocity_m_s.x


## The static-world recheck must clamp motion the response would push into a
## barrier: (a) a struck car's post-contact remainder when the speculative wall
## probe is deliberately too short to see the barrier, compared with the same
## hit under the default probe; (b) a positional correction toward a barrier,
## after which the blocked car is immovable and its partner takes the rest.
func _case_world_recheck_clamps() -> void:
	var summaries := {}
	for probe_distance in [0.01, 0.5]:
		var scenario := WorldScript.Scenario.new()
		scenario.id = "struck_car_against_barrier_probe_%s" % str(probe_distance)
		scenario.ticks = 10
		scenario.config = CarCarResolver.Config.new()
		scenario.config.wall_probe_distance_m = probe_distance
		scenario.walls.append(PackedFloat64Array([-1.0, 0.0, -0.95]))
		scenario.add_car("p0", Vector3(-3.0, Y, 0), PI * 0.5, Vector3(40, 0, 0), Vector3(40, 0, 0))
		scenario.add_car("p1", Vector3(0, Y, 0), 0.0, Vector3.ZERO, Vector3.ZERO)
		var world := _run_variants(scenario)
		_check_invariants(world)
		var record := _first_contact_record(world)
		d.check(not record.is_empty(), "%s: contact occurs" % scenario.id)
		if record.is_empty():
			continue
		var result: CarCarResolver.Result = record["result"]
		var struck := _outcome(record, world, "p1")
		var striker := _outcome(record, world, "p0")
		var struck_origin := struck.final_origin_m()
		d.check_at_most(struck_origin.x + 0.9, 0.95 + ANALYTIC_WALL_TOLERANCE_M, "%s: struck car stops at the barrier" % scenario.id)
		d.check_at_most(struck.final_velocity_m_s.x, config_tolerance(), "%s: struck car keeps no velocity into the barrier" % scenario.id)
		d.check_at_most(striker.final_velocity_m_s.x - struck.final_velocity_m_s.x, config_tolerance(), "%s: striker keeps no velocity into the blocked car" % scenario.id)
		if probe_distance < 0.05:
			d.check(result.wall_constraints == 0, "%s: the short probe does not see the barrier" % scenario.id)
			d.check(result.world_clamps >= 1 and struck.world_clamped, "%s: the remainder recheck clamps the struck car" % scenario.id)
			d.check(result.final_safety_impulses >= 1, "%s: the final pass removes the striker's inward velocity" % scenario.id)
			d.check_close(struck.correction_m.length(), 0.0, 1e-9, "%s: the blocked car takes no correction" % scenario.id)
			d.check(striker.correction_m.x < 0.0, "%s: the striker takes the whole correction" % scenario.id)
		else:
			d.check(result.wall_constraints >= 1, "%s: the default probe adds a speculative wall constraint" % scenario.id)
		summaries[scenario.id] = {
			"wall_constraints": result.wall_constraints,
			"world_clamps": result.world_clamps,
			"final_safety_impulses": result.final_safety_impulses,
			"striker_correction_m": striker.correction_m.x,
			"struck_final_x_m": struck_origin.x,
		}

	var squeezed := WorldScript.Scenario.new()
	squeezed.id = "correction_toward_barrier"
	squeezed.ticks = 3
	squeezed.walls.append(PackedFloat64Array([-1.0, 0.0, -2.4]))
	squeezed.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3.ZERO, Vector3.ZERO)
	squeezed.add_car("p1", Vector3(1.5, Y, 0), 0.0, Vector3.ZERO, Vector3.ZERO)
	var squeezed_world := _run_variants(squeezed)
	_check_invariants(squeezed_world, {"allow_recovery": true})
	var first: Dictionary = squeezed_world.ticks[0]
	var first_result: CarCarResolver.Result = first["result"]
	var free_car := _outcome(first, squeezed_world, "p0")
	var wall_car := _outcome(first, squeezed_world, "p1")
	d.check(first_result.world_clamps >= 1 and wall_car.world_clamped, "correction toward the barrier is clamped by the recheck")
	d.check_close(wall_car.correction_m.length(), 0.0, 1e-6, "the barrier-side car does not move into the barrier")
	d.check_close(free_car.correction_m.x, -(0.3 - 0.005), 1e-5, "the free car takes the whole correction in the second pass")
	d.check_at_most(free_car.max_pass_correction_m, 0.25 + 1e-9, "each pass stays within 0.25 m")
	d.check_at_most(free_car.residual_overlap_m, 0.005 + 1e-5, "overlap resolved to the contact slop")
	summaries[squeezed.id] = {
		"world_clamps": first_result.world_clamps,
		"free_car_correction_m": free_car.correction_m.x,
		"correction_passes": first_result.correction_passes,
	}

	# A car pressed on the barrier by a side contact keeps sliding along it:
	# a sub-tolerance inward component must not cost the tick's travel.
	var pressed := WorldScript.Scenario.new()
	pressed.id = "pressed_car_slides_along_barrier"
	pressed.ticks = 60
	pressed.walls.append(PackedFloat64Array([-1.0, 0.0, -0.95]))
	pressed.add_car("p0", Vector3(-1.8, Y, 0), 0.0, Vector3(1.0, 0, -20), Vector3(1.0, 0, -20))
	pressed.add_car("p1", Vector3(0.05, Y, 0), 0.0, Vector3(0.5, 0, -20), Vector3(0.5, 0, -20))
	var pressed_world := _run_variants(pressed)
	_check_invariants(pressed_world)
	var slowest_travel := INF
	var clamped_ticks := 0
	for record: Dictionary in pressed_world.ticks:
		var result: CarCarResolver.Result = record["result"]
		var pressed_car := _outcome(record, pressed_world, "p1")
		var participant := _participant(record, pressed_world, "p1")
		if pressed_car.world_clamped:
			clamped_ticks += 1
		slowest_travel = minf(slowest_travel, -pressed_car.accepted_displacement_m.z / maxf(-participant.proposed_displacement_m.z, 1e-9))
		d.check(result.contacts.size() <= 1, "tick %d: at most the one side contact" % int(record["tick"]))
	d.check_at_least(slowest_travel, 0.99, "pressed car keeps at least 99% of its forward travel every tick")
	summaries[pressed.id] = {"slowest_forward_travel_ratio": slowest_travel, "clamped_ticks": clamped_ticks}
	measurements["clamp_cases"] = summaries


func config_tolerance() -> float:
	return CarCarResolver.Config.new().approach_tolerance_m_s


func _case_saturation_and_caps() -> void:
	# Deep starting overlap: correction caps hold and recovery is flagged.
	var deep := WorldScript.Scenario.new()
	deep.id = "deep_starting_overlap"
	deep.ticks = 4
	deep.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3.ZERO, Vector3.ZERO)
	deep.add_car("p1", Vector3(0, Y, -2.6), 0.0, Vector3.ZERO, Vector3.ZERO)
	var deep_world := _run_variants(deep)
	_check_invariants(deep_world, {"allow_recovery": true})
	var first: Dictionary = deep_world.ticks[0]
	var first_result: CarCarResolver.Result = first["result"]
	d.check(first_result.contacts.size() == 1 and first_result.contacts[0].initially_overlapping, "starting overlap is a contact")
	d.check_close(first_result.contacts[0].initial_depth_m, 1.2, 1e-5, "starting overlap depth")
	d.check(first_result.correction_saturated, "correction saturation is reported")
	d.check_equal(first_result.correction_passes, 2, "both correction passes used")
	for key in ["p0", "p1"]:
		var outcome := _outcome(first, deep_world, key)
		d.check_close(outcome.correction_m.length(), 0.5, 1e-5, "%s: total correction is capped at 0.5 m" % key)
		d.check_close(outcome.max_pass_correction_m, 0.25, 1e-9, "%s: each pass is capped at 0.25 m" % key)
		d.check(outcome.needs_recovery, "%s: residual overlap requests safe recovery" % key)
		d.check_close(outcome.residual_overlap_m, 0.2, 1e-4, "%s: residual overlap reported" % key)
		d.check_equal(outcome.final_velocity_m_s, Vector3.ZERO, "%s: no impulse from a static overlap" % key)
	var last: Dictionary = deep_world.ticks[deep_world.ticks.size() - 1]
	for key in ["p0", "p1"]:
		d.check(not _outcome(last, deep_world, key).needs_recovery, "%s: overlap resolved within the bounded ticks" % key)
	measurements["deep_overlap"] = {
		"residual_m": _outcome(first, deep_world, "p0").residual_overlap_m,
		"events": deep_world.events.size(),
	}

	# Forced velocity saturation: a tiny per-iteration cap leaves inward
	# velocity, which the plastic fallback removes.
	var forced := WorldScript.Scenario.new()
	forced.id = "forced_velocity_saturation"
	forced.ticks = 3
	forced.config = CarCarResolver.Config.new()
	forced.config.max_delta_v_per_iteration_m_s = 0.5
	forced.add_car("p0", Vector3(0, Y, 0), 0.0, Vector3(0, 0, -30), Vector3(0, 0, -30))
	forced.add_car("p1", Vector3(0, Y, -3.9), 0.0, Vector3(0, 0, -20), Vector3(0, 0, -20))
	var forced_world := _run_variants(forced)
	_check_invariants(forced_world)
	var forced_record := _first_contact_record(forced_world)
	var forced_result: CarCarResolver.Result = forced_record["result"]
	d.check(forced_result.velocity_saturated, "capped iterations report velocity saturation")
	d.check_equal(forced_result.fallback_mode, CarCarResolver.FALLBACK_PLASTIC, "plastic fallback removes the residual")
	d.check_close(forced_result.contacts[0].normal_impulse_n_s, 4 * 0.5 * 1200.0, 1e-3, "bounded impulse is exactly the iteration budget")
	d.check_close(forced_result.contacts[0].fallback_impulse_n_s, 3600.0, 1e-2, "fallback impulse is exactly the residual inward momentum")
	for key in ["p0", "p1"]:
		var outcome := _outcome(forced_record, forced_world, key)
		d.check_close((outcome.final_velocity_m_s - outcome.pre_response_velocity_m_s).length(), 5.0, 1e-4, "%s: plastic outcome removes only inward velocity" % key)

	# Island fallback: one capped iteration and one plastic sweep cannot settle
	# a four-car closing chain, so the island takes its common velocity.
	var chain := WorldScript.Scenario.new()
	chain.id = "island_fallback_chain"
	chain.ticks = 2
	chain.config = CarCarResolver.Config.new()
	chain.config.max_response_iterations = 1
	chain.config.max_delta_v_per_iteration_m_s = 0.1
	var speeds := [-30.0, -20.0, -10.0, 0.0]
	for index in range(4):
		chain.add_car("p%d" % index, Vector3(0, Y, -3.801 * index), 0.0, Vector3(0, 0, speeds[index]), Vector3(0, 0, speeds[index]))
	var chain_world := _run_variants(chain)
	_check_invariants(chain_world)
	var chain_record: Dictionary = chain_world.ticks[0]
	var chain_result: CarCarResolver.Result = chain_record["result"]
	d.check_equal(chain_result.fallback_mode, CarCarResolver.FALLBACK_ISLAND, "island collapse is the last resort")
	for index in range(4):
		var outcome := _outcome(chain_record, chain_world, "p%d" % index)
		d.check_close(outcome.final_velocity_m_s.z, -15.0, 1e-4, "p%d: island shares the momentum-preserving velocity" % index)
	measurements["forced_fallback"] = forced_result.fallback_mode
	measurements["chain_fallback"] = chain_result.fallback_mode


func _case_refusals_and_purity() -> void:
	var resolver := CarCarResolver.new()
	var open_world := CarCarResolver.WorldProbe.new()
	var base := func() -> Array:
		var a := _participant_from(_spec(Vector3(0, Y, 0), Vector3(0, 0, -30)), "a")
		var b := _participant_from(_spec(Vector3(0, Y, -3.9), Vector3(0, 0, -20)), "b")
		return [a, b]

	var mutations := {
		"empty participant id": func(list: Array) -> void: list[0].id = "",
		"duplicate participant id": func(list: Array) -> void: list[1].id = "a",
		"mass must be finite and positive": func(list: Array) -> void: list[0].mass_kg = 0.0,
		"hull size must be finite and positive": func(list: Array) -> void: list[1].hull_size_m = Vector3(1.8, 0.0, 3.8),
		"nonfinite start origin": func(list: Array) -> void: list[0].start_origin_m = Vector3(NAN, 0, 0),
		"nonfinite proposed velocity": func(list: Array) -> void: list[0].proposed_velocity_m_s = Vector3(INF, 0, 0),
		"nonfinite start heading": func(list: Array) -> void: list[1].start_heading_rad = NAN,
		"proposed travel exceeds": func(list: Array) -> void: list[0].proposed_displacement_m = Vector3(0, 0, -3.0),
		"proposed speed exceeds": func(list: Array) -> void: list[0].proposed_velocity_m_s = Vector3(0, 0, -200.0),
		"participant must be a CarCarResolver.Participant": func(list: Array) -> void: list[1] = "not a participant",
	}
	for reason: String in mutations:
		var list: Array = base.call()
		(mutations[reason] as Callable).call(list)
		var refused := resolver.resolve(list, open_world)
		d.check(not refused.ok, "refuses: %s" % reason)
		d.check(refused.reason.contains(reason), "stable reason for %s (got '%s')" % [reason, refused.reason])
		d.check(refused.outcomes.is_empty() and refused.contacts.is_empty(), "refusal has no partial output: %s" % reason)
	var crowd: Array = []
	for index in range(CarCarResolver.MAX_PARTICIPANTS + 1):
		crowd.append(_participant_from(_spec(Vector3(index * 10.0, Y, 0), Vector3.ZERO), "c%02d" % index))
	d.check(resolver.resolve(crowd, open_world).reason.begins_with("too many participants"), "participant count is bounded")
	d.check_equal(resolver.resolve(base.call(), null).reason, "missing world probe", "a missing probe is refused, never assumed empty")

	var configs := {
		"max_response_iterations": func(config: CarCarResolver.Config) -> void: config.max_response_iterations = 5,
		"max_correction_passes": func(config: CarCarResolver.Config) -> void: config.max_correction_passes = 3,
		"max_correction_per_pass_m": func(config: CarCarResolver.Config) -> void: config.max_correction_per_pass_m = 0.26,
		"max_total_correction_m must be in": func(config: CarCarResolver.Config) -> void: config.max_total_correction_m = 0.51,
		"max_total_correction_m must be >=": func(config: CarCarResolver.Config) -> void: config.max_total_correction_m = 0.2,
		"restitution": func(config: CarCarResolver.Config) -> void: config.restitution = NAN,
		"friction": func(config: CarCarResolver.Config) -> void: config.friction = -0.1,
		"max_delta_v_per_iteration_m_s": func(config: CarCarResolver.Config) -> void: config.max_delta_v_per_iteration_m_s = 0.0,
		"contact_slop_m": func(config: CarCarResolver.Config) -> void: config.contact_slop_m = 0.2,
	}
	for reason: String in configs:
		var config := CarCarResolver.Config.new()
		(configs[reason] as Callable).call(config)
		var refused := CarCarResolver.new(config).resolve(base.call(), open_world)
		d.check(not refused.ok and refused.reason.begins_with("invalid config") and refused.reason.contains(reason), "config refused: %s (got '%s')" % [reason, refused.reason])

	# Inputs are never written.
	var inputs: Array = base.call()
	var copies: Array = []
	for participant: CarCarResolver.Participant in inputs:
		copies.append(participant.copy())
	var accepted := resolver.resolve(inputs, open_world)
	d.check(accepted.ok and accepted.contacts.size() == 1, "valid rear-end tick resolves with one contact")
	for index in range(inputs.size()):
		d.check_equal(var_to_bytes(_participant_fields(inputs[index])), var_to_bytes(_participant_fields(copies[index])), "participant %d unchanged by resolve()" % index)
	d.check_equal(accepted.digest(), resolver.resolve(inputs, open_world).digest(), "repeat resolve on the same inputs is byte-identical")

	# A faulty world probe is treated as fully blocked, never as clear.
	var faulty := resolver.resolve(base.call(), ProbesScript.FaultProbe.new())
	d.check(faulty.ok, "a faulty probe does not crash the resolver")
	d.check(faulty.probe_faults > 0 and faulty.probe_faults == faulty.probe_calls, "every probe fault is counted")
	for outcome in faulty.outcomes:
		d.check(ChecksScript.finite3(outcome.accepted_displacement_m) and ChecksScript.finite3(outcome.final_velocity_m_s), "%s: finite under probe faults" % outcome.id)
		d.check_at_most(absf(outcome.accepted_displacement_m.z), absf(outcome.proposed_displacement_m.z) + 1e-9, "%s: a blocked probe never extends motion" % outcome.id)

	# Producer fail-closed through the resolver witness.
	var state_a := CarState.new()
	var state_b := CarState.new()
	var outcome_a := accepted.outcomes[0]
	var outcome_b := accepted.outcomes[1]
	state_a.velocity_m_s = Vector2(outcome_a.final_velocity_m_s.x, -outcome_a.final_velocity_m_s.z)
	state_b.velocity_m_s = Vector2(outcome_b.final_velocity_m_s.x, -outcome_b.final_velocity_m_s.z)
	var witness := accepted.witness_for(0, state_a, state_b, outcome_a.committed_frame(), outcome_b.committed_frame())
	var good := CarCarImpactProducer.produce(witness, "a", "b", "e/a", "e/b", "c", 1)
	d.check(good.is_ok(), "producer accepts the resolver witness (%s)" % good.reason)
	state_a.velocity_m_s.y += 0.001
	var tampered := CarCarImpactProducer.produce(
		accepted.witness_for(0, state_a, state_b, outcome_a.committed_frame(), outcome_b.committed_frame()),
		"a", "b", "e/a", "e/b", "c", 1
	)
	d.check(tampered.is_refused() and tampered.reason.contains("disagrees with committed state"), "producer refuses a committed state that differs from the resolver output (%s)" % tampered.reason)
	d.check(accepted.witness_for(5, state_a, state_b, Transform3D(), Transform3D()) == null, "out-of-range contact index yields no witness")
	d.check(resolver.resolve([], null).witness_for(0, state_a, state_b, Transform3D(), Transform3D()) == null, "a refused result yields no witness")

	# Epoch identities are injective and bounded.
	var epochs := CarCarResolver.ContactEpochs.new()
	var left := _synthetic_result("a.b", "c")
	var right := _synthetic_result("a", "b.c")
	var left_onsets := epochs.observe(1, left)
	var right_onsets := epochs.observe(1, right)
	d.check(left_onsets.size() == 1 and right_onsets.size() == 1, "each responded pair opens one epoch")
	if left_onsets.size() == 1 and right_onsets.size() == 1:
		d.check(left_onsets[0].contact_id != right_onsets[0].contact_id, "length-prefixed contact IDs are injective")
		d.check(left_onsets[0].event_id_a != left_onsets[0].event_id_b, "perspective event IDs differ")
	d.check(epochs.observe(3, left).is_empty(), "a continuing contact opens no new epoch")
	d.check_equal(epochs.observe(9, left).size(), 1, "a contact after the separation gap opens a new epoch")
	d.check_equal(epochs.pair_count(), 2, "epoch state is bounded by the pair count")
	epochs.reset()
	d.check_equal(epochs.pair_count(), 0, "reset clears epoch state")


func _case_resolver_cost() -> void:
	var scenario := WorldScript.Scenario.new()
	scenario.id = "resolver_cost_eight_car_pack"
	scenario.ticks = 300
	scenario.walls.append(PackedFloat64Array([1.0, 0.0, -2.0]))
	scenario.walls.append(PackedFloat64Array([-1.0, 0.0, -2.0]))
	for row in range(4):
		for column in range(2):
			var index := row * 2 + column
			var x := -0.95 + 1.9 * column
			var lateral := 1.0 if column == 0 else -1.0
			var speed := -26.0 + 1.5 * row
			var car := scenario.add_car(
				"p%d" % index, Vector3(x, Y, -3.9 * row), 0.0,
				Vector3(lateral, 0, speed - 1.0), Vector3(lateral, 0, speed + 1.0 - 2.0 * column)
			)
			car.mass_kg = 1100.0 + 60.0 * index
			car.max_accel = 9.0
	var world: RefCounted = WorldScript.new()
	world.setup(scenario, _analytic_probe(scenario), _labels(scenario, false), false)
	world.run()
	d.check(str(world.failure).is_empty(), "eight-car pack runs every tick (%s)" % world.failure)
	_check_invariants(world, {"allow_recovery": true})
	var samples: Array = Array(world.resolve_usec)
	samples.sort()
	var count := samples.size()
	var p50 := int(samples[int(count * 0.5)]) if count > 0 else -1
	var p99 := int(samples[mini(count - 1, int(ceil(count * 0.99)) - 1)]) if count > 0 else -1
	var worst := int(samples[count - 1]) if count > 0 else -1
	measurements["resolve_usec_p50"] = p50
	measurements["resolve_usec_p99"] = p99
	measurements["resolve_usec_max"] = worst
	measurements["timing_gated"] = false
	measurements["note"] = "GDScript wall time on the shared host; informational only, not a budget claim"


func _case_source_contract() -> void:
	var source := FileAccess.get_file_as_string("res://src/simulation/car_car_resolver.gd")
	d.check(not source.is_empty(), "resolver source is readable")
	for forbidden in [
		"PhysicsServer3D", "direct_space_state", "CharacterBody3D", "move_and_collide",
		"move_and_slide", "Node3D", "extends Node", "get_tree", "RandomNumberGenerator",
		"randf", "randi", "Time.", "OS.",
	]:
		d.check(not source.contains(forbidden), "resolver is backend agnostic and clock/RNG free: no '%s'" % forbidden)
	var defaults := CarCarResolver.Config.new()
	d.check_equal(defaults.max_response_iterations, 4, "default: four contact-response iterations")
	d.check_equal(defaults.max_correction_passes, 2, "default: two overlap-correction passes")
	d.check_equal(defaults.max_correction_per_pass_m, 0.25, "default: 0.25 m per correction")
	d.check_equal(defaults.max_total_correction_m, 0.5, "default: 0.5 m total correction")
	d.check_equal(defaults.validation_error(), "", "defaults validate")
	d.check(source.contains("CarCarImpactProducer.Witness"), "events go through the existing producer witness")


# --- Small builders --------------------------------------------------------


func _spec(origin: Vector3, velocity: Vector3) -> WorldScript.CarSpec:
	var spec := WorldScript.CarSpec.new()
	spec.origin = origin
	spec.velocity = velocity
	spec.target_velocity = velocity
	return spec


func _participant_from(spec: WorldScript.CarSpec, id: String) -> CarCarResolver.Participant:
	var participant := CarCarResolver.Participant.new()
	participant.id = id
	participant.mass_kg = spec.mass_kg
	participant.hull_size_m = spec.hull
	participant.start_origin_m = spec.origin
	participant.start_heading_rad = spec.heading
	participant.proposed_heading_rad = spec.heading
	participant.proposed_velocity_m_s = spec.velocity
	participant.proposed_displacement_m = spec.velocity * DT
	participant.contact_enabled = spec.contact_enabled
	return participant


func _participant_by_label(record: Dictionary, label: String) -> CarCarResolver.Participant:
	for raw: Variant in record["participants"]:
		var participant: CarCarResolver.Participant = raw
		if participant.id == label:
			return participant
	return null


static func _participant_fields(participant: CarCarResolver.Participant) -> Array:
	return [
		participant.id, participant.mass_kg, participant.hull_size_m,
		participant.start_origin_m, participant.start_heading_rad,
		participant.proposed_displacement_m, participant.proposed_heading_rad,
		participant.proposed_velocity_m_s, participant.contact_enabled,
	]


static func _synthetic_result(id_a: String, id_b: String) -> CarCarResolver.Result:
	var result := CarCarResolver.Result.new()
	result.ok = true
	var contact := CarCarResolver.Contact.new()
	contact.id_a = id_a
	contact.id_b = id_b
	contact.responded = true
	result.contacts.append(contact)
	return result
