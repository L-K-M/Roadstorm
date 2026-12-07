extends SceneTree
## Exactness of CarCarResolver's no-contact shortcut (`_emit_apart()`) and
## its single-scan overlap correction (`_correct_positions()`).
##
## A frozen reference resolver disables the shortcut and restores the
## two-scan `_correct_positions()` of 6cdd07a (unchanged at 4c1fccf)
## verbatim. Seeded random fields (spread, bunched, layered, near the
## bounding-circle boundary, with and without contact-disabled cars, an
## analytic two-wall world and ordered response witnesses) are solved by
## both; every result must match bit for bit: the physics digest, the
## response witness digest and every outcome field, including the sign of
## zero. Invalid inputs must refuse identically.
## Vertical fields vary hull heights, start heights and vertical travel, and
## two-car cases separate the cars only by height at the end pose (overlapping
## or touching at the start, crossing during the tick, exactly at
## |dy| == half-height sum), placed stacked, inside, at and outside the
## planar cheap reject. Those cases must also take the expected path: the
## full solve whenever the planar cheap reject does not hold.
## Both the shortcut and the full path must be exercised.

const Probes := preload("res://tools/car_car_resolver_lab/resolver_lab_probes.gd")
const SEED := 20261207
const RANDOM_FIELDS := 1200
const VERTICAL_FIELDS := 400
const HULL := Vector3(1.8, 1.0, 3.8)

var _checks := 0
var _failures: Array[String] = []


## Production resolver that counts how often the shortcut answered.
class CountingResolver extends CarCarResolver:
	var shortcuts := 0

	func _emit_apart(participants: Array, result: Result) -> bool:
		var taken := super(participants, result)
		if taken:
			shortcuts += 1
		return taken


## The full solve of 6cdd07a and 4c1fccf: no shortcut, two overlap scans per
## settled pass.
class ReferenceResolver extends CarCarResolver:
	func _emit_apart(_participants: Array, _result: Result) -> bool:
		return false

	func _correct_positions(
		bodies: Array[WorkBody],
		contacts: Array[WorkContact],
		world: CarContactWorldProbe,
		result: Result
	) -> Array[WorkContact]:
		var contact_by_pair := {}
		for contact in contacts:
			contact_by_pair[_pair_key(contact.a, contact.b)] = contact
		for correction_pass in range(config.max_correction_passes):
			var overlaps := _end_overlaps(bodies, config.contact_slop_m)
			if overlaps.is_empty():
				break
			result.correction_passes = correction_pass + 1
			if correction_pass == 0:
				for overlap in overlaps:
					if not contact_by_pair.has(_pair_key(overlap.a, overlap.b)):
						result.late_overlap_pairs += 1
			# Positional sequential solve on the linearized overlaps; no world query.
			for body in bodies:
				body.offset_x = 0.0
				body.offset_z = 0.0
			for iteration in range(POSITION_SOLVER_ITERATIONS):
				var forward := iteration % 2 == 0
				for k in range(overlaps.size()):
					var overlap := overlaps[k if forward else overlaps.size() - 1 - k]
					var a := overlap.a
					var b := overlap.b
					var inverse_a := 0.0 if a.locked else a.inv_mass
					var inverse_b := 0.0 if b.locked else b.inv_mass
					var inverse_sum := inverse_a + inverse_b
					if inverse_sum <= 0.0:
						continue
					var achieved := (
						(a.offset_x - b.offset_x) * overlap.nx
						+ (a.offset_z - b.offset_z) * overlap.nz
					)
					var lambda := (overlap.depth - config.contact_slop_m - achieved) / inverse_sum
					var accumulated := maxf(overlap.position_impulse + lambda, 0.0)
					lambda = accumulated - overlap.position_impulse
					overlap.position_impulse = accumulated
					var step_a := inverse_a * lambda
					var step_b := inverse_b * lambda
					a.offset_x += step_a * overlap.nx
					a.offset_z += step_a * overlap.nz
					b.offset_x -= step_b * overlap.nx
					b.offset_z -= step_b * overlap.nz
			for overlap in overlaps:
				if overlap.position_impulse <= 0.0:
					continue
				var key := _pair_key(overlap.a, overlap.b)
				if contact_by_pair.has(key):
					(contact_by_pair[key] as WorkContact).corrected = true
			for body in bodies:
				var offset_x := body.offset_x
				var offset_z := body.offset_z
				if offset_x == 0.0 and offset_z == 0.0:
					continue
				var length := sqrt(offset_x * offset_x + offset_z * offset_z)
				var allowance := minf(
					config.max_correction_per_pass_m,
					config.max_total_correction_m - body.correction_length
				)
				if allowance <= 0.0:
					result.correction_saturated = true
					continue
				if length > allowance:
					offset_x *= allowance / length
					offset_z *= allowance / length
					length = allowance
					result.correction_saturated = true
				var end := _slide_move(
					world, result, body, MotorBodyAdapter.basis_from_heading(body.h1),
					body.px, body.pz, offset_x, offset_z
				)
				offset_x = end[0] - body.px
				offset_z = end[1] - body.pz
				length = sqrt(offset_x * offset_x + offset_z * offset_z)
				body.px = end[0]
				body.pz = end[1]
				body.correction_x += offset_x
				body.correction_z += offset_z
				body.correction_length += length
				body.max_pass_correction = maxf(body.max_pass_correction, length)
				body.moved = true

		var remaining := _end_overlaps(bodies, 0.0)
		for overlap in remaining:
			overlap.a.residual = maxf(overlap.a.residual, overlap.depth)
			overlap.b.residual = maxf(overlap.b.residual, overlap.depth)
			if overlap.depth > config.contact_slop_m + 1e-6:
				result.correction_saturated = true
		return remaining


func _initialize() -> void:
	call_deferred("_run")


func _check(ok: bool, label: String) -> void:
	_checks += 1
	if not ok:
		_failures.append(label)
		printerr("NO_CONTACT_SHORTCUT_FAIL ", label)


func _participant(id: String, origin: Vector3, heading: float, displacement: Vector3,
		velocity: Vector3, enabled: bool = true, hull: Vector3 = HULL) -> CarCarResolver.Participant:
	var participant := CarCarResolver.Participant.new()
	participant.id = id
	participant.mass_kg = 1200.0
	participant.hull_size_m = hull
	participant.start_origin_m = origin
	participant.start_heading_rad = heading
	participant.proposed_heading_rad = heading
	participant.proposed_displacement_m = displacement
	participant.proposed_velocity_m_s = velocity
	participant.contact_enabled = enabled
	return participant


func _random_field(rng: RandomNumberGenerator, kind: int) -> Array:
	var count: int = [2, 4, 8, 8, 8, 16][rng.randi_range(0, 5)]
	var spacing: float = [14.0, 4.2, 2.6][kind]
	var out := []
	for index in range(count):
		var heading := rng.randf_range(-0.35, 0.35)
		var speed := rng.randf_range(0.0, 45.0)
		var forward := Vector3(sin(heading), 0.0, -cos(heading))
		var velocity := forward * speed + Vector3(rng.randf_range(-3.0, 3.0), 0.0, 0.0)
		var displacement := velocity / 60.0
		if rng.randf() < 0.2:
			displacement += Vector3(rng.randf_range(-0.3, 0.3), 0.0, rng.randf_range(-0.3, 0.3))
		var origin := Vector3((index % 2) * spacing + rng.randf_range(-0.6, 0.6),
			0.5 + (1.4 if rng.randf() < 0.1 else 0.0) + rng.randf_range(-0.05, 0.05),
			-(index / 2) * spacing * 1.8 + rng.randf_range(-0.8, 0.8))
		# Names sort differently from the field order.
		out.append(_participant("car.%02d" % ((index * 7) % 17), origin, heading, displacement,
			velocity, rng.randf() >= 0.1))
	return out


# Two cars exactly at, just inside and just outside the swept bounding-circle
# bound of _sweep_pair(), so the shortcut's comparison is tested at equality.
func _boundary_field(rng: RandomNumberGenerator) -> Array:
	var reach := 2.0 * Vector2(HULL.x * 0.5, HULL.z * 0.5).length()
	var displacement := Vector3(0.0, 0.0, -rng.randf_range(0.0, 0.7))
	var other := Vector3(0.0, 0.0, -rng.randf_range(0.0, 0.7))
	var relative := (other - displacement).length()
	var bound := reach + relative + 0.1
	var gap: float = bound + [-1e-9, 0.0, 1e-9, 1e-6, -1e-6][rng.randi_range(0, 4)]
	var angle := rng.randf_range(0.0, TAU)
	var field := [
		_participant("a", Vector3.ZERO, 0.0, displacement, displacement * 60.0),
		_participant("b", Vector3(cos(angle) * gap, 0.0, sin(angle) * gap), 0.0, other, other * 60.0),
	]
	# The shortcut tests pairs in input order and the full solve in ID order.
	if rng.randf() < 0.5:
		field.reverse()
	return field


# Varied hull sizes, start heights and vertical travel. Spacing 0 stacks the
# cars in plan, so only their heights can keep them apart.
func _vertical_field(rng: RandomNumberGenerator) -> Array:
	var count: int = [2, 3, 4, 8][rng.randi_range(0, 3)]
	var spacing: float = [0.0, 3.0, 9.0][rng.randi_range(0, 2)]
	var out := []
	for index in range(count):
		var hull := Vector3(rng.randf_range(1.6, 2.0), [0.5, 1.0, 1.5, 2.25][rng.randi_range(0, 3)],
			rng.randf_range(3.4, 4.4))
		var heading := rng.randf_range(-0.35, 0.35)
		var rise := 0.0
		var roll := rng.randf()
		if roll < 0.4:
			rise = rng.randf_range(-0.9, 0.9)
		elif roll < 0.6:
			rise = [-1.0, -0.5, 0.5, 1.0, 1.25][rng.randi_range(0, 4)]
		var displacement := Vector3(rng.randf_range(-0.6, 0.6), rise, rng.randf_range(-0.75, 0.0))
		var height: float = [0.0, 0.5, 1.0, 1.25, 2.5][rng.randi_range(0, 4)]
		if rng.randf() < 0.5:
			height += rng.randf_range(-0.05, 0.05)
		var origin := Vector3((index % 2) * spacing + rng.randf_range(-0.3, 0.3), height,
			-(index / 2) * spacing * 1.6 + rng.randf_range(-0.3, 0.3))
		out.append(_participant("v.%02d" % ((index * 5) % 11), origin, heading, displacement,
			displacement * 60.0, rng.randf() >= 0.1, hull))
	return out


# Two cars that only their heights separate at the end pose: label, then
# start height and rise of A, start height and rise of B, hull heights of A
# and B. The values are exact in binary, so "touching" means exactly
# |dy| == half-height sum.
const VERTICAL_PAIRS := [
	["start_overlap_end_apart", 0.0, 0.0, 0.5, 1.0, 1.0, 1.0],
	["start_overlap_end_apart_both_rise", 0.0, -0.25, 0.5, 0.75, 1.0, 1.0],
	["start_overlap_end_touching", 0.0, 0.0, 0.5, 0.5, 1.0, 1.0],
	["start_touching_end_touching", 0.0, 0.0, 1.25, 0.0, 1.0, 1.5],
	["start_apart_end_touching", 0.0, 0.25, 2.0, -0.5, 1.0, 1.5],
	["start_apart_end_apart", 0.0, 0.0, 3.0, 0.0, 1.0, 1.0],
	["crossing_through", 0.0, 0.0, 1.0, -2.0, 0.5, 0.5],
	["unequal_hulls_end_apart", 0.0, 0.0, 0.5, 1.0, 0.5, 2.25],
]
# Planar placements of B relative to the swept bounding-circle bound of
# _sweep_pair() (offset from the bound, or stacked), with the path each must
# take: 1 shortcut, 0 full solve, -1 not asserted (at equality the computed
# distance may round either way).
const PLACEMENTS := [["stacked", NAN, 0], ["inside", -0.05, 0], ["at_bound", 0.0, -1],
	["outside", 0.05, 1]]


func _vertical_pair(row: Array, placement: Array, angle: float, reverse: bool) -> Array:
	var hull_a := Vector3(HULL.x, row[5], HULL.z)
	var hull_b := Vector3(HULL.x, row[6], HULL.z)
	var travel_a := Vector3(0.0, row[2], -0.25)
	var travel_b := Vector3(0.0, row[4], 0.0)
	var reach := 2.0 * Vector2(HULL.x * 0.5, HULL.z * 0.5).length()
	var relative := Vector2(travel_b.x - travel_a.x, travel_b.z - travel_a.z).length()
	var gap := 0.0
	if is_finite(float(placement[1])):
		gap = reach + relative + 0.1 + float(placement[1])
	var field := [
		_participant("a", Vector3(0.0, row[1], 0.0), 0.0, travel_a, travel_a * 60.0, true, hull_a),
		_participant("b", Vector3(cos(angle) * gap, row[3], sin(angle) * gap), 0.0, travel_b,
			travel_b * 60.0, true, hull_b),
	]
	if reverse:
		field.reverse()
	return field


# Enabled pairs that the end-pose height test of _emit_apart() skips.
func _height_rejects(participants: Array) -> int:
	var count := 0
	for i in range(participants.size()):
		var a: CarCarResolver.Participant = participants[i]
		if not a.contact_enabled:
			continue
		for j in range(i + 1, participants.size()):
			var b: CarCarResolver.Participant = participants[j]
			if not b.contact_enabled:
				continue
			var a_y := a.start_origin_m.y + a.proposed_displacement_m.y
			var b_y := b.start_origin_m.y + b.proposed_displacement_m.y
			if absf(b_y - a_y) >= a.hull_size_m.y * 0.5 + b.hull_size_m.y * 0.5:
				count += 1
	return count


func _probe(kind: int) -> CarContactWorldProbe:
	if kind == 0:
		return CarContactWorldProbe.new()
	var walls := Probes.AnalyticWallProbe.new()
	walls.add_wall(1.0, 0.0, -4.0)
	walls.add_wall(-1.0, 0.0, -10.0)
	return walls


static func _outcome_bytes(result: CarCarResolver.Result) -> PackedByteArray:
	var values := []
	for outcome in result.outcomes:
		values.append([outcome.id, outcome.hull_size_m, outcome.start_origin_m,
			outcome.proposed_displacement_m, outcome.accepted_displacement_m, outcome.correction_m,
			outcome.max_pass_correction_m, outcome.pre_response_velocity_m_s, outcome.final_velocity_m_s,
			outcome.final_heading_rad, outcome.imparted_motion_m, outcome.contact_count,
			outcome.world_clamped, outcome.residual_overlap_m, outcome.needs_recovery, outcome.touched])
	return var_to_bytes(values)


func _compare(label: String, participants: Array, world_kind: int, capture: bool,
		production: CountingResolver) -> void:
	var config := CarCarResolver.Config.new()
	config.capture_response_witnesses = capture
	production.config = config
	var reference := ReferenceResolver.new(config)
	var got := production.resolve(participants, _probe(world_kind))
	var want := reference.resolve(participants, _probe(world_kind))
	var same := got.ok == want.ok and got.reason == want.reason and got.digest() == want.digest() \
		and _outcome_bytes(got) == _outcome_bytes(want)
	if same and capture and want.ok:
		same = got.response_trace.digest() == want.response_trace.digest()
	_check(same, "%s matches the reference full solve" % label)


## Compares like _compare() and returns whether the shortcut answered.
func _compare_path(label: String, participants: Array, world_kind: int, capture: bool,
		production: CountingResolver) -> bool:
	var before := production.shortcuts
	_compare(label, participants, world_kind, capture, production)
	return production.shortcuts > before


func _run() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = SEED
	var production := CountingResolver.new()
	var solves := 0
	var contacts := 0
	for index in range(RANDOM_FIELDS):
		var kind := index % 3
		var participants := _random_field(rng, kind)
		_compare("random field %d (kind %d)" % [index, kind], participants, index % 2, index % 4 == 0, production)
		solves += 1
		var probe_result := CarCarResolver.new().resolve(participants, _probe(index % 2))
		if not probe_result.contacts.is_empty():
			contacts += 1
	for index in range(200):
		_compare("boundary field %d" % index, _boundary_field(rng), 0, false, production)
		solves += 1
	var vertical_shortcuts := 0
	var height_rejects := 0
	var pair_contacts := 0
	for index in range(VERTICAL_FIELDS):
		var participants := _vertical_field(rng)
		if _compare_path("vertical field %d" % index, participants, index % 2, index % 4 == 0, production):
			vertical_shortcuts += 1
			height_rejects += _height_rejects(participants)
		solves += 1
		var probe_result := CarCarResolver.new().resolve(participants, _probe(index % 2))
		if not probe_result.contacts.is_empty():
			contacts += 1
	for row: Array in VERTICAL_PAIRS:
		for placement: Array in PLACEMENTS:
			for reverse: bool in [false, true]:
				var participants := _vertical_pair(row, placement, rng.randf_range(0.0, TAU), reverse)
				var label := "vertical pair %s %s%s" % [row[0], placement[0], " reversed" if reverse else ""]
				var took := _compare_path(label, participants, 0, reverse, production)
				if not CarCarResolver.new().resolve(participants, _probe(0)).contacts.is_empty():
					pair_contacts += 1
				if took:
					vertical_shortcuts += 1
					height_rejects += _height_rejects(participants)
				if int(placement[2]) >= 0:
					_check(took == (int(placement[2]) == 1), "%s takes the %s" % [label,
						"shortcut" if int(placement[2]) == 1 else "full solve"])
				solves += 1
	_compare("empty field", [], 0, false, production)
	_compare("single car", [_participant("solo", Vector3.ZERO, 0.0, Vector3(0, 0, -0.5), Vector3(0, 0, -30))], 0, true, production)
	solves += 2
	var duplicate := [_participant("same", Vector3.ZERO, 0.0, Vector3.ZERO, Vector3.ZERO),
		_participant("same", Vector3(50, 0, 0), 0.0, Vector3.ZERO, Vector3.ZERO)]
	_compare("duplicate ids refuse", duplicate, 0, false, production)
	var nonfinite := [_participant("x", Vector3(NAN, 0, 0), 0.0, Vector3.ZERO, Vector3.ZERO),
		_participant("y", Vector3(50, 0, 0), 0.0, Vector3.ZERO, Vector3.ZERO)]
	_compare("nonfinite origin refuses", nonfinite, 0, false, production)
	var too_far := [_participant("x", Vector3.ZERO, 0.0, Vector3(0, 0, -3.0), Vector3.ZERO),
		_participant("y", Vector3(50, 0, 0), 0.0, Vector3.ZERO, Vector3.ZERO)]
	_compare("excess travel refuses", too_far, 0, false, production)
	var mixed := [_participant("a", Vector3.ZERO, 0.0, Vector3.ZERO, Vector3.ZERO), "not a participant"]
	_compare("non-participant refuses", mixed, 0, false, production)
	solves += 4
	_check(production.shortcuts > 100, "shortcut answered %d solves" % production.shortcuts)
	_check(solves - production.shortcuts > 100, "full solve answered %d solves" % (solves - production.shortcuts))
	_check(contacts > 100, "%d random fields had contacts" % contacts)
	_check(height_rejects > 50, "%d height-rejected pairs in vertical shortcut results" % height_rejects)
	print("NO_CONTACT_SHORTCUT_SUMMARY ", JSON.stringify({"solves": solves, "shortcuts": production.shortcuts,
		"fields_with_contacts": contacts, "vertical_shortcuts": vertical_shortcuts,
		"vertical_height_rejects": height_rejects, "vertical_pair_contacts": pair_contacts,
		"checks": _checks, "failed": _failures.size()}))
	print("CHECKS_TOTAL=", _checks, " CHECKS_FAILED=", _failures.size())
	quit(0 if _failures.is_empty() else 1)
