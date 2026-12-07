extends "res://tools/race_motion_tick_lab/heading_reuse_lab.gd"
## Final-phase slide-leg reuse across a resubmission after REFUSED_FINAL_PLAN
## on one RaceMotionTick with plan reuse enabled, as the Jolt backend uses it.
##
## Car `a.mover` yaws while it moves in the open, so its travel and
## correction legs are planned. Car `b.stuck` starts inside a wall and is
## refused in the final phase after `a.mover` was planned. Before the
## resubmission `b.stuck` is deactivated and `a.mover` is edited in place, on
## the same CarInput objects, as the backend edits a refused car. `a.mover`
## may reuse its earlier legs (the same Plan objects) only when nothing they
## were planned from changed, including the sign of a zero. Every
## resubmitted result must equal, byte for byte, a fresh coordinator's
## result for the same edited inputs in an identical new world.
##
## The matcher is also checked directly with resolver outcomes that differ
## from the planned one only in travel, correction or final heading,
## including signed-zero-only differences.
##
## The `initial_plan_exact_match` case checks the initial-plan cache the
## same way: a cached plan is returned only while the body pose, proposed
## transform and hull size are bit-identical to those it was planned from.

const MOVER := "a.mover"
const STUCK := "b.stuck"
const MOVER_START := Vector3(0.0, Y, 0.0)
const MOVER_TARGET := Vector3(0.0, Y, -0.5)
const MOVER_YAW := 0.125
const STUCK_X := 10.0
const SHIFT := Vector3(0.5, 0.0, 0.0)

var _cases_run := 0


func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for edit in ["unchanged", "pose_shift", "pose_signed_zero", "start_heading_change",
			"start_heading_signed_zero", "travel_change"]:
		await _run_reuse_case(edit)
	await _run_initial_plan_case()
	print("FINAL_REUSE_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.final_reuse.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": _cases_run, "checks": checks, "failed": failures,
		"pass": failures == 0, "performance_claim": false,
	}))
	get_tree().quit(1 if failures > 0 else 0)


func check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures += 1
		printerr("FINAL_REUSE_FAIL [%s] %s" % [case_id, message])


## Unchanged edits keep every input the mover's legs are planned from; the
## other edits change exactly one of them. "Isolated" edits leave the
## resolver outcome bit-identical, so only the pose or heading part of the
## match can refuse the reuse.
func _expectation(edit: String) -> Dictionary:
	return {
		"reuse": edit == "unchanged",
		"isolated": edit != "travel_change",
	}


func _build_world() -> Array[RaceMotionTick.CarInput]:
	current_world = Node3D.new()
	current_world.name = "FinalReuseWorld"
	get_tree().root.add_child(current_world)
	collider_ordinals = {}
	var wall := _wall(current_world, STUCK_X + 1.0)
	collider_ordinals[wall.get_instance_id()] = 0
	var inputs: Array[RaceMotionTick.CarInput] = []
	inputs.append(_car(current_world, MOVER, MOVER_START, 0.0, MOVER_TARGET, MOVER_YAW,
		Vector3(0.0, 0.0, -30.0), 1200.0, false, true, true))
	# The heading_reuse_lab start_overlap_tangent_yaw car, refused in the
	# final phase.
	inputs.append(_car(current_world, STUCK, Vector3(STUCK_X, Y, 0.0), PI * 0.5,
		Vector3(STUCK_X, Y, 0.5), 0.0, Vector3(0.0, 0.0, 1.0), 1200.0, false, true, true))
	return inputs


func _free_world() -> void:
	current_world.queue_free()
	await get_tree().physics_frame
	await get_tree().physics_frame


## The edit a backend could make between submissions, applied in place.
func _apply_edit(edit: String, inputs: Array[RaceMotionTick.CarInput]) -> void:
	var mover := inputs[0]
	inputs[1].active = false
	match edit:
		"pose_shift":
			mover.body.position += SHIFT
			mover.tick_start_transform = mover.body.global_transform
			mover.proposed_transform.origin += SHIFT
		"pose_signed_zero":
			mover.tick_start_transform.origin.x = negative_zero()
		"start_heading_change":
			mover.start_heading_rad = 1e-9
		"start_heading_signed_zero":
			mover.start_heading_rad = negative_zero()
		"travel_change":
			mover.proposed_transform.origin = Vector3(0.0, Y, -0.375)
			mover.proposed_velocity_m_s = Vector3(0.0, 0.0, -22.5)


func _fresh_result(edit: String) -> Array:
	var inputs := _build_world()
	_apply_edit(edit, inputs)
	var result := RaceMotionTick.new(_config()).tick(inputs, 1)
	var bytes := var_to_bytes(_result_fingerprint(result))
	await _free_world()
	return [result, bytes]


func _run_reuse_case(edit: String) -> void:
	case_id = edit
	_cases_run += 1
	var expect := _expectation(edit)
	var fresh: Array = await _fresh_result(edit)
	var fresh_result: RaceMotionTick.Result = fresh[0]
	check(fresh_result.ok, "fresh submission commits: %s" % fresh_result.reason)

	var inputs := _build_world()
	var coordinator := RaceMotionTick.new(_config())
	coordinator.set_initial_plan_reuse(true)
	var refused := coordinator.tick(inputs, 1)
	check(refused.status == RaceMotionTick.Status.REFUSED_FINAL_PLAN
		and refused.reason.begins_with(STUCK),
		"first submission is refused in the final phase by %s: %s %s" % [STUCK, refused.status, refused.reason])
	var kept: Variant = null
	for item in coordinator._refused_final_items:
		if item.input.id == MOVER:
			kept = item
	check(kept != null and kept.final_planned and not kept.travel_plans.is_empty()
		and not kept.correction_plans.is_empty(),
		"refused submission kept %s with planned travel and correction legs" % MOVER)
	if kept == null:
		await _free_world()
		return
	var kept_outcome: CarCarResolver.ParticipantOutcome = kept.car_result.resolver_outcome
	var kept_travel: Array = kept.travel_plans.duplicate()
	var kept_correction: Array = kept.correction_plans.duplicate()
	if edit == "unchanged":
		_check_matcher(coordinator, kept, kept_outcome)

	_apply_edit(edit, inputs)
	if edit == "pose_signed_zero":
		check(signbit_of(inputs[0].tick_start_transform.origin.x), "the edit sets -0.0")
	elif edit == "start_heading_signed_zero":
		check(signbit_of(inputs[0].start_heading_rad), "the edit sets -0.0")
	var result := coordinator.tick(inputs, 1)
	check(result.ok, "resubmission commits: %s" % result.reason)
	var car := result.car_for(MOVER)
	if car != null:
		var same_plans := car.travel_plans.size() == kept_travel.size() \
			and car.correction_plans.size() == kept_correction.size()
		for index in range(mini(car.travel_plans.size(), kept_travel.size())):
			same_plans = same_plans and is_same(car.travel_plans[index], kept_travel[index])
		for index in range(mini(car.correction_plans.size(), kept_correction.size())):
			same_plans = same_plans and is_same(car.correction_plans[index], kept_correction[index])
		check(same_plans == bool(expect["reuse"]),
			("%s reuses its earlier legs" if expect["reuse"] else "%s plans its legs again") % MOVER)
		if bool(expect["isolated"]):
			check(_outcome_key(car.resolver_outcome) == _outcome_key(kept_outcome),
				"the edit leaves the resolver outcome bit-identical")
		else:
			check(_outcome_key(car.resolver_outcome) != _outcome_key(kept_outcome),
				"the edit changes the resolver outcome")
	check(var_to_bytes(_result_fingerprint(result)) == fresh[1],
		"resubmitted result equals a fresh plan byte for byte")
	await _free_world()


## Each edit is made in place on the same CarInput, body and hull, so only
## the pose and size part of the cache match can refuse the cached plan.
## `==` treats -0.0 as 0.0, so a signed-zero edit is planned again only
## with a byte-exact match.
func _run_initial_plan_case() -> void:
	case_id = "initial_plan_exact_match"
	_cases_run += 1
	var inputs := _build_world()
	var mover := inputs[0]
	var coordinator := RaceMotionTick.new(_config())
	coordinator.set_initial_plan_reuse(true)
	var cached := coordinator._initial_plan(mover)
	check(cached.status == RaceWorldPhysics.Status.PLANNED, "the mover's initial plan is planned")
	check(is_same(coordinator._initial_plan(mover), cached), "an unchanged input reuses the cached plan")

	mover.proposed_transform.origin.x = negative_zero()
	check(signbit_of(mover.proposed_transform.origin.x), "the edit sets proposed x to -0.0")
	cached = _check_replanned(coordinator, mover, cached, "proposed x 0.0 to -0.0")
	mover.proposed_transform.origin.x = 0.0
	cached = _check_replanned(coordinator, mover, cached, "proposed x -0.0 to 0.0")
	mover.proposed_transform.basis.x.y = negative_zero()
	check(signbit_of(mover.proposed_transform.basis.x.y), "the edit sets a proposed basis entry to -0.0")
	cached = _check_replanned(coordinator, mover, cached, "proposed basis x.y 0.0 to -0.0")

	# A top-level body's global pose is its own, so the -0.0 survives
	# instead of being summed with the parent's +0.0 terms.
	mover.body.top_level = true
	mover.body.position.x = negative_zero()
	check(signbit_of(mover.body.global_transform.origin.x), "the edit sets the body pose x to -0.0")
	cached = _check_replanned(coordinator, mover, cached, "body pose x 0.0 to -0.0")

	mover.proposed_transform.origin.z = float32_step_toward_zero(mover.proposed_transform.origin.z)
	cached = _check_replanned(coordinator, mover, cached, "proposed z one step")
	mover.hull_shape.size.x = float32_step_toward_zero(HULL.x)
	check(mover.hull_shape.size.x != HULL.x, "the edit narrows the hull by one step")
	cached = _check_replanned(coordinator, mover, cached, "hull width one step")
	await _free_world()


func _check_replanned(coordinator: RaceMotionTick, mover: RaceMotionTick.CarInput,
		previous: RaceWorldPhysics.Plan, edit: String) -> RaceWorldPhysics.Plan:
	var plan := coordinator._initial_plan(mover)
	check(not is_same(plan, previous), "%s is planned again" % edit)
	check(plan.status == RaceWorldPhysics.Status.PLANNED, "%s plans" % edit)
	check(is_same(coordinator._initial_plan(mover), plan), "the new plan is reused while %s holds" % edit)
	return plan


## Bytes of the resolver outcome fields the legs are planned from.
func _outcome_key(outcome: CarCarResolver.ParticipantOutcome) -> PackedByteArray:
	if outcome == null:
		return PackedByteArray()
	return var_to_bytes([outcome.accepted_displacement_m - outcome.correction_m,
		outcome.correction_m, outcome.final_heading_rad])


func _outcome_like(source: CarCarResolver.ParticipantOutcome, accepted: Vector3,
		correction: Vector3, heading: float) -> CarCarResolver.ParticipantOutcome:
	var outcome := CarCarResolver.ParticipantOutcome.new()
	outcome.id = source.id
	outcome.accepted_displacement_m = accepted
	outcome.correction_m = correction
	outcome.final_heading_rad = heading
	return outcome


## The matcher on the kept record with resolver outcomes that differ only in
## the fields the legs are planned from.
func _check_matcher(coordinator: RaceMotionTick, kept: Variant,
		planned: CarCarResolver.ParticipantOutcome) -> void:
	var accepted := planned.accepted_displacement_m
	var correction := planned.correction_m
	var heading := planned.final_heading_rad
	check(accepted.x == 0.0 and not signbit_of(accepted.x) and correction == Vector3.ZERO
		and not signbit_of(correction.x), "planned outcome has +0.0 travel x and zero correction")
	var same := _outcome_like(planned, accepted, correction, heading)
	check(coordinator._matching_refused_final(kept, same) == kept, "an identical outcome matches")
	var variants := {
		"travel x -0.0": _outcome_like(planned, Vector3(negative_zero(), accepted.y, accepted.z),
			correction, heading),
		"correction x -0.0": _outcome_like(planned, accepted, Vector3(negative_zero(), 0.0, 0.0), heading),
		"travel z one step": _outcome_like(planned,
			Vector3(accepted.x, accepted.y, accepted.z + 1e-7), correction, heading),
		"final heading one step": _outcome_like(planned, accepted, correction, heading + 1e-12),
	}
	for label: String in variants:
		check(coordinator._matching_refused_final(kept, variants[label]) == null,
			"an outcome differing only in %s does not match" % label)


static func signbit_of(value: float) -> bool:
	return var_to_bytes(value) != var_to_bytes(absf(value))


## -0.0 built at run time. GDScript merges equal constants within a function,
## so a `-0.0` literal comes out as 0.0 when `0.0` is also written there.
static func negative_zero() -> float:
	var value: float = bytes_to_var(PackedByteArray([3, 0, 0, 0, 0, 0, 0, 128]))
	assert(signbit_of(value))
	return value


## The adjacent single-precision value toward zero of a nonzero value, the
## smallest change a Vector3 component can carry.
static func float32_step_toward_zero(value: float) -> float:
	assert(value != 0.0)
	var bytes := PackedByteArray()
	bytes.resize(4)
	bytes.encode_float(0, value)
	bytes.encode_u32(0, bytes.decode_u32(0) - 1)
	return bytes.decode_float(0)
