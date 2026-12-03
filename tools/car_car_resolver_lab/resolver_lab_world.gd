extends RefCounted
## Minimal kinematic multi-car laboratory backend for `CarCarResolver`.
##
## It plays the coordinator's role for one tick at a time, in the documented
## order: tick-start snapshot; a trivial bounded-acceleration "motor" toward
## each car's authored target velocity; a world-constrained proposal through
## the same static-world probe; one `CarCarResolver.resolve()`; commit of the
## accepted motion into `CarState` records and frames; contact epochs; and
## paired `ImpactEvent` publication through the existing
## `CarCarImpactProducer` into an `ImpactEvent.Ledger`.
##
## The motor is not `ArcadeMotor` and makes no handling claim. It exists so a
## contact can persist (pressed, grinding, squeezed) across ticks.
##
## Cars have a physical key (`p0`, `p1`, ...) and a label (the participant ID
## the resolver sees). Variants relabel cars or reverse the input order; the
## physical digest maps labels back to keys so outcomes can be compared across
## labelings.

const DT := 1.0 / 60.0
const MAX_TRACE_TICKS := 240


class CarSpec extends RefCounted:
	var key := ""
	var mass_kg := 1200.0
	var hull := Vector3(1.8, 1.0, 3.8)
	var origin := Vector3.ZERO
	var heading := 0.0
	var velocity := Vector3.ZERO
	var target_velocity := Vector3.ZERO
	var max_accel := 8.0
	var contact_enabled := true


class Scenario extends RefCounted:
	var id := ""
	var ticks := 30
	var cars: Array[CarSpec] = []
	## Analytic barrier planes `[normal_x, normal_z, offset]`.
	var walls: Array[PackedFloat64Array] = []
	## Equivalent Jolt slabs for the real-engine probe variant.
	var slabs: Array[AABB] = []
	var config: CarCarResolver.Config = null

	func add_car(
		key: String, origin: Vector3, heading: float, velocity: Vector3,
		target_velocity: Vector3, mass_kg := 1200.0
	) -> CarSpec:
		var spec := CarSpec.new()
		spec.key = key
		spec.origin = origin
		spec.heading = heading
		spec.velocity = velocity
		spec.target_velocity = target_velocity
		spec.mass_kg = mass_kg
		cars.append(spec)
		return spec


class Car extends RefCounted:
	var key := ""
	var label := ""
	var spec: CarSpec
	var origin := Vector3.ZERO
	var heading := 0.0
	var velocity := Vector3.ZERO
	var state := CarState.new()


var scenario: Scenario
var probe: CarCarResolver.WorldProbe
var resolver: CarCarResolver
var epochs := CarCarResolver.ContactEpochs.new()
var ledger := ImpactEvent.Ledger.new(64, 512)
var cars: Array[Car] = []
var cars_by_label := {}
var key_by_label := {}
var input_order: Array[Car] = []
var tick := 0
var failure := ""
## Per-tick records: participants (copies), result and committed snapshot.
var ticks: Array[Dictionary] = []
var events: Array[ImpactEvent] = []
var publish_refusals: Array[String] = []
var produce_refusals: Array[String] = []
var result_digests: PackedStringArray = []
var resolve_usec: PackedInt64Array = []


## `labels` maps physical key -> participant ID; `reverse_input` reverses the
## participant array handed to the resolver. Call once before `run()`.
func setup(
	p_scenario: Scenario,
	p_probe: CarCarResolver.WorldProbe,
	labels: Dictionary,
	reverse_input: bool
) -> void:
	scenario = p_scenario
	probe = p_probe
	resolver = CarCarResolver.new(p_scenario.config)
	for spec in scenario.cars:
		var car := Car.new()
		car.key = spec.key
		car.label = str(labels.get(spec.key, spec.key))
		car.spec = spec
		car.origin = spec.origin
		car.heading = spec.heading
		car.velocity = spec.velocity
		car.state.grounded = true
		_sync_state(car)
		cars.append(car)
		cars_by_label[car.label] = car
		key_by_label[car.label] = car.key
	input_order = cars.duplicate()
	if reverse_input:
		input_order.reverse()


func run() -> void:
	for _index in range(scenario.ticks):
		step()
		if not failure.is_empty():
			return


func step() -> CarCarResolver.Result:
	tick += 1
	var participants: Array = []
	for car in input_order:
		participants.append(_propose(car))
	var inputs_before := _participants_digest(participants)
	var started := Time.get_ticks_usec()
	var result := resolver.resolve(participants, probe)
	resolve_usec.append(Time.get_ticks_usec() - started)
	if _participants_digest(participants) != inputs_before:
		failure = "tick %d: resolver mutated its inputs" % tick
	if not result.ok:
		failure = "tick %d: resolver refused: %s" % [tick, result.reason]
		return result
	result_digests.append(result.digest())
	for outcome in result.outcomes:
		var car: Car = cars_by_label[outcome.id]
		car.origin = outcome.final_origin_m()
		car.velocity = outcome.final_velocity_m_s
		car.heading = outcome.final_heading_rad
		_sync_state(car)
	var tick_events := _publish(result)
	var record := {
		"tick": tick,
		"participants": participants,
		"result": result,
		"events": tick_events,
		"snapshot": _snapshot(),
	}
	if ticks.size() < MAX_TRACE_TICKS:
		ticks.append(record)
	return result


## Bounded-acceleration toward the target, then a world-constrained proposal
## through the same probe the resolver uses: sweep, remove the inward velocity
## at a barrier, and slide the remaining time along it (two casts at most).
func _propose(car: Car) -> CarCarResolver.Participant:
	var change := car.spec.target_velocity - car.velocity
	change.y = 0.0
	var limit := car.spec.max_accel * DT
	if change.length() > limit:
		change = change.normalized() * limit
	var velocity := car.velocity + change
	var basis := MotorBodyAdapter.basis_from_heading(car.heading)
	var displacement := velocity * DT
	var hit := probe.cast_hull(car.label, car.spec.hull, Transform3D(basis, car.origin), displacement)
	if hit.is_hit() and is_finite(hit.fraction):
		var fraction := clampf(hit.fraction, 0.0, 1.0)
		var first := displacement * fraction
		velocity = _slide(velocity, hit.normal_world)
		var rest := velocity * (DT * (1.0 - fraction))
		var second := probe.cast_hull(car.label, car.spec.hull, Transform3D(basis, car.origin + first), rest)
		var rest_fraction := clampf(second.fraction, 0.0, 1.0) if is_finite(second.fraction) else 0.0
		if second.is_hit():
			velocity = _slide(velocity, second.normal_world)
		displacement = first + rest * rest_fraction
	var participant := CarCarResolver.Participant.new()
	participant.id = car.label
	participant.mass_kg = car.spec.mass_kg
	participant.hull_size_m = car.spec.hull
	participant.start_origin_m = car.origin
	participant.start_heading_rad = car.heading
	participant.proposed_displacement_m = displacement
	participant.proposed_heading_rad = car.heading
	participant.proposed_velocity_m_s = velocity
	participant.contact_enabled = car.spec.contact_enabled
	return participant


static func _slide(velocity: Vector3, normal_world: Vector3) -> Vector3:
	var normal := Vector3(normal_world.x, 0.0, normal_world.z)
	if normal.length() <= 1e-6:
		return velocity
	normal = normal.normalized()
	var inward := velocity.dot(normal)
	if inward < 0.0:
		return velocity - normal * inward
	return velocity


func _publish(result: CarCarResolver.Result) -> Array[ImpactEvent]:
	var published: Array[ImpactEvent] = []
	for onset in epochs.observe(tick, result):
		var contact := result.contacts[onset.contact_index]
		var car_a: Car = cars_by_label[contact.id_a]
		var car_b: Car = cars_by_label[contact.id_b]
		var witness := result.witness_for(
			onset.contact_index, car_a.state, car_b.state,
			result.outcomes[contact.index_a].committed_frame(),
			result.outcomes[contact.index_b].committed_frame()
		)
		var build := CarCarImpactProducer.produce(
			witness, contact.id_a, contact.id_b, onset.event_id_a,
			onset.event_id_b, onset.contact_id, tick
		)
		if build.is_refused():
			produce_refusals.append("tick %d %s: %s" % [tick, onset.contact_id, build.reason])
			continue
		for outcome in CarCarImpactProducer.publish(build.events, ledger):
			if outcome.is_refused():
				publish_refusals.append(outcome.reason)
		for event in build.events:
			published.append(event)
			events.append(event)
	return published


func _sync_state(car: Car) -> void:
	car.state.position_m = Vector2(car.origin.x, -car.origin.z)
	car.state.velocity_m_s = Vector2(car.velocity.x, -car.velocity.z)
	car.state.heading_rad = car.heading
	car.state.grounded = true


func _snapshot() -> Dictionary:
	var snapshot := {}
	for car in cars:
		snapshot[car.key] = [car.origin, car.velocity, car.heading]
	return snapshot


func car_by_key(key: String) -> Car:
	for car in cars:
		if car.key == key:
			return car
	return null


## Exact digest of everything this run produced, including labels, event IDs,
## contact IDs, per-tick resolver digests and the ledger contents.
func full_digest() -> String:
	var values: Array = [scenario.id, tick, failure, ledger.content_digest()]
	values.append_array(Array(result_digests))
	for record in ticks:
		values.append(record["snapshot"])
	for event in events:
		values.append(event.to_dict())
	values.append(produce_refusals)
	values.append(publish_refusals)
	return _sha256(values)


## Label-free digest: every car and event is keyed by its physical key, and
## contact identity is (physical pair, epoch). Equal across relabelings and
## input orders when the resolver is order independent. The sign of zero is
## canonicalized (IEEE -0.0 == +0.0): negating a normal for the other
## perspective, as `CarCarImpactProducer` does, flips only that bit.
func physical_digest() -> String:
	var values: Array = [scenario.id, tick, failure]
	for record in ticks:
		var result: CarCarResolver.Result = record["result"]
		var per_car := []
		for car in cars:
			var outcome := result.outcome_for(car.label)
			per_car.append([
				car.key, outcome.accepted_displacement_m, outcome.correction_m,
				outcome.max_pass_correction_m, outcome.final_velocity_m_s,
				outcome.imparted_motion_m, outcome.contact_count,
				outcome.world_clamped, outcome.residual_overlap_m,
				outcome.needs_recovery, outcome.touched,
			])
		values.append(per_car)
		values.append([
			result.response_iterations, result.correction_passes,
			result.velocity_saturated, result.fallback_mode,
			result.correction_saturated, result.unresolved_inward_pairs,
			result.final_safety_impulses, result.final_safety_collapses,
			result.late_overlap_pairs,
			result.wall_constraints, result.world_clamps, result.probe_calls,
			result.probe_faults,
		])
		var contacts := []
		for contact in result.contacts:
			# Express each contact from the physical first key's side.
			var key_a: String = key_by_label[contact.id_a]
			var key_b: String = key_by_label[contact.id_b]
			var flip := key_a > key_b
			contacts.append([
				key_b if flip else key_a, key_a if flip else key_b,
				contact.toi_fraction, contact.initially_overlapping,
				contact.initial_depth_m, contact.speculative,
				contact.speculative_gap_m,
				-contact.normal_world if flip else contact.normal_world,
				contact.point_world, contact.approach_speed_m_s,
				# Impulse scalars are role invariant: the tangent flips with
				# the normal, so the physical impulse on each car is unchanged.
				contact.normal_impulse_n_s, contact.tangent_impulse_n_s,
				contact.fallback_impulse_n_s, contact.corrected,
				contact.residual_approach_m_s, contact.responded,
			])
		values.append(contacts)
		values.append(record["snapshot"])
	var event_rows := []
	for event in events:
		var epoch := event.contact_id.substr(event.contact_id.rfind(".e") + 2)
		var primary: String = key_by_label[event.primary_car_id]
		var other: String = key_by_label[event.other_car_id]
		event_rows.append([
			event.tick_index, primary, other, epoch,
			event.contact_point_world_m, event.contact_point_local_m,
			event.contact_normal_world_m, event.severity_m_s,
			event.post_contact_velocity_world_m_s, event.imparted_motion_m,
			event.region, event.committed,
		])
	event_rows.sort_custom(func(left: Array, right: Array) -> bool:
		if left[0] != right[0]:
			return int(left[0]) < int(right[0])
		if left[1] != right[1]:
			return str(left[1]) < str(right[1])
		return str(left[2]) < str(right[2])
	)
	values.append(event_rows)
	values.append(produce_refusals.size())
	values.append(publish_refusals.size())
	return _sha256(_unsigned_zeros(values))


## Recursively replaces -0.0 with +0.0 in floats and vectors.
static func _unsigned_zeros(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return float(value) + 0.0
		TYPE_VECTOR3:
			return (value as Vector3) + Vector3.ZERO
		TYPE_VECTOR2:
			return (value as Vector2) + Vector2.ZERO
		TYPE_ARRAY:
			var items := []
			for item: Variant in value:
				items.append(_unsigned_zeros(item))
			return items
		TYPE_DICTIONARY:
			var mapped := {}
			for key: Variant in value:
				mapped[key] = _unsigned_zeros(value[key])
			return mapped
	return value


static func _participants_digest(participants: Array) -> String:
	var values := []
	for raw: Variant in participants:
		var participant: CarCarResolver.Participant = raw
		values.append([
			participant.id, participant.mass_kg, participant.hull_size_m,
			participant.start_origin_m, participant.start_heading_rad,
			participant.proposed_displacement_m, participant.proposed_heading_rad,
			participant.proposed_velocity_m_s, participant.contact_enabled,
		])
	return _sha256(values)


static func _sha256(values: Variant) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(var_to_bytes(values))
	return context.finish().hex_encode()
