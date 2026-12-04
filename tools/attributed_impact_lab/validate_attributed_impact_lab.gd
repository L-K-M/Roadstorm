extends "res://tools/impact_feed_lab/validate_impact_feed_lab.gd"

const CASE_IDS := [
	"multi_pair",
	"refusal_rollback",
	"replay_coalescing",
	"single_pair_compatibility",
	"trace_parity",
	"conservative_refusals",
	"wall_overlap",
	"same_tick_refusal_binding",
	"sustained_contact_identity",
	"mode_transitions",
	"non_ordered_refusal_binding",
	"mixed_non_ordered_refusal",
	"nullable_fingerprint",
	"null_array_entries",
	"no_epoch_inference",
]

func _ready() -> void:
	await get_tree().physics_frame
	await get_tree().physics_frame
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--fail-case="):
			fail_case = arg.trim_prefix("--fail-case=")
		if arg.begins_with("--case="):
			selected_case = arg.trim_prefix("--case=")
	var selected := CASE_IDS
	if not selected_case.is_empty():
		selected = [selected_case]
	for id in selected:
		case_id = id
		measurements = {}
		var before := failures
		match id:
			"multi_pair":
				_multi_pair()
			"refusal_rollback":
				_refusal_rollback()
			"replay_coalescing":
				_replay_coalescing()
			"single_pair_compatibility":
				_single_pair_compatibility()
			"trace_parity":
				_trace_parity()
			"conservative_refusals":
				_conservative_refusals()
			"wall_overlap":
				_wall_overlap()
			"same_tick_refusal_binding":
				_same_tick_refusal_binding()
			"sustained_contact_identity":
				_sustained_contact_identity()
			"mode_transitions":
				await _mode_transitions()
			"non_ordered_refusal_binding":
				await _non_ordered_refusal_binding()
			"mixed_non_ordered_refusal":
				await _mixed_non_ordered_refusal()
			"nullable_fingerprint":
				await _nullable_fingerprint()
			"null_array_entries":
				await _null_array_entries()
			"no_epoch_inference":
				_no_epoch_inference()
		_clear_world()
		print("ATTRIBUTED_IMPACT_CASE " + JSON.stringify({"id": id, "failed": failures - before, "measurements": measurements}))
	print("ATTRIBUTED_IMPACT_SUMMARY " + JSON.stringify({
		"schema": "roadstorm.attributed_impact_lab.summary.v1",
		"engine": Engine.get_version_info()["string"],
		"physics": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"cases": selected.size(), "checks": checks, "failed": failures,
		"pass": failures == 0, "milestone_acceptance": false,
		"release_acceptance": false,
	}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [checks, failures])
	get_tree().quit(0 if failures == 0 else 1)

func _tick_capture(
	inputs: Array, tick: int, config: CarCarResolver.Config = null,
	probe: CarContactWorldProbe = null
) -> RaceMotionTick.Result:
	if config == null:
		config = CarCarResolver.Config.new()
	config.capture_response_witnesses = true
	var typed: Array[RaceMotionTick.CarInput] = []
	for input in inputs:
		typed.append(input as RaceMotionTick.CarInput)
	return RaceMotionTick.new(_config(), config).tick(typed, tick, probe)

func _multi_pair_inputs() -> Array:
	_world()
	return [
		_car("alpha:a", Vector3(-2, Y, 0), PI * 0.5, Vector3(-0.5, Y, 0), Vector3(30, 0, 0)),
		_car("alpha:b", Vector3(2, Y, 0), -PI * 0.5, Vector3(0.5, Y, 0), Vector3(-30, 0, 0)),
		_car("beta:c", Vector3(-2, Y, 12), PI * 0.5, Vector3(-0.5, Y, 12), Vector3(30, 0, 0)),
		_car("beta:d", Vector3(2, Y, 12), -PI * 0.5, Vector3(0.5, Y, 12), Vector3(-30, 0, 0)),
	]

func _multi_pair() -> void:
	var result := _tick_capture(_multi_pair_inputs(), 10)
	check(result.ok and result.pair_witnesses.size() == 2, "two independent real-Jolt pairs committed: %s" % result.reason)
	check(result.response_witnesses.size() > 0 and not result.response_witness_digest.is_empty(), "committed ordered witnesses are present")
	var attributed := 0
	for operation in result.response_witnesses:
		if operation.attributed:
			attributed += 1
	check(attributed == result.response_witnesses.size(), "multi-pair trace contains only attributed operations")
	var feed := _new_feed()
	var report := feed.accept(result)
	check(report.is_clean() and report.published.size() == 4, "multi-pair publishes four perspectives: %s" % str(report.refused))
	check(feed.ledger.event_count() == 4, "multi-pair ledger retains four events")
	if report.published.size() != 4:
		return
	check(report.published[0].is_opposite_perspective(report.published[1]), "first pair perspectives are reciprocal")
	check(report.published[2].is_opposite_perspective(report.published[3]), "second pair perspectives are reciprocal")
	check(report.published[0].contact_id != report.published[2].contact_id, "distinct pairs have distinct contact ids")
	check(report.published[0].event_id != report.published[1].event_id, "paired perspectives have distinct event ids")
	var expected_order := _first_pair_order(result)
	var actual_order := []
	for event in report.published:
		if actual_order.is_empty() or actual_order[-1] != event.contact_id:
			actual_order.append(event.contact_id)
		var pair := _pair_for_event(result, event)
		check(pair != null, "event maps to a committed pair witness")
		if pair == null:
			continue
		var samples := _pair_samples(result, pair, event.primary_car_id)
		check(not samples.is_empty(), "event has ordered velocity samples")
		if samples.is_empty():
			continue
		var car := result.car_for(event.primary_car_id)
		var pre: Vector3 = samples["pre"]
		var post: Vector3 = samples["post"]
		var expected_normal := pair.contact.normal_world if event.primary_car_id == pair.contact.id_a else -pair.contact.normal_world
		check(event.is_valid() and event.committed, "ordered event is valid and committed")
		check(event.contact_point_world_m == pair.contact.point_world, "event uses the committed contact point")
		check(event.contact_normal_world_m == expected_normal, "event uses the committed response normal")
		check(event.severity_m_s == ImpactEvent.stable_norm(pre - post), "severity uses the ordered pair response delta")
		check(event.post_contact_velocity_world_m_s == post, "post velocity is the final ordered sample")
		check(event.imparted_motion_m == car.resolver_outcome.imparted_motion_m, "exclusive participant uses committed imparted motion")
		var local := car.final_transform.affine_inverse() * event.contact_point_world_m
		check(event.contact_point_local_m.distance_to(local) < 1e-6, "local point uses the committed car frame")
		check(event.region == ImpactEvent.ContactRegion.FRONT, "surface point identifies the front region")
	check(actual_order.size() == expected_order.size(), "pair publication count preserves first-operation order")
	for index in range(mini(actual_order.size(), expected_order.size())):
		var event := report.published[index * 2]
		check(_event_pair_key(event) == expected_order[index], "pair publication follows ordered witness sequence")
	measurements["operations"] = result.response_witnesses.size()
	measurements["events"] = report.published.map(func(event: ImpactEvent): return event.to_dict())
	measurements["first_pair_order"] = expected_order

func _refusal_rollback() -> void:
	var feed := _new_feed()
	var inputs := _multi_pair_inputs()
	var starts := [inputs[0].body.global_transform, inputs[1].body.global_transform]
	var refused := _tick_capture(inputs, 20, null, FailingProbe.new())
	var refused_report := feed.accept(refused)
	check(not refused.ok and refused.response_witnesses.is_empty(), "failed probe publishes no ordered witnesses")
	check(refused_report.published.is_empty() and not refused_report.refused.is_empty(), "failed probe publishes no impact events")
	check(feed.ledger.event_count() == 0, "failed probe leaves ledger empty")
	var sabotage := SabotageProbe.new()
	sabotage.target = inputs[1].body
	var rolled := _tick_capture(inputs, 20, null, sabotage)
	var rolled_report := feed.accept(rolled)
	check(not rolled.ok and rolled.rolled_back and rolled.response_witnesses.is_empty(), "rollback discards ordered witnesses")
	check(rolled_report.published.is_empty() and not rolled_report.refused.is_empty(), "rollback publishes no impact events")
	check(inputs[0].body.global_transform.is_equal_approx(starts[0]) and inputs[1].body.global_transform.is_equal_approx(starts[1]), "rollback restores committed participants")
	check(feed.ledger.event_count() == 0, "rollback leaves ledger empty")
	var retry := _tick_capture(inputs, 20)
	var retry_report := feed.accept(retry)
	check(retry.ok and retry_report.is_clean() and retry_report.published.size() == 4, "clean same-tick retry publishes once")
	measurements["refused_status"] = refused.status
	measurements["rollback_status"] = rolled.status

func _replay_coalescing() -> void:
	var inputs := _multi_pair_inputs()
	var result := _tick_capture(inputs, 30)
	var feed := _new_feed()
	var report := feed.accept(result)
	check(report.is_clean() and report.published.size() == 4, "replay baseline publishes four events")
	if report.published.size() != 4:
		return
	var payload := JSON.stringify(report.published.map(func(event: ImpactEvent): return event.to_dict()))
	var state := feed.ledger.state_digest()
	var retry := feed.accept(result)
	check(retry.is_clean() and retry.published.is_empty() and retry.coalesced == 4, "exact same-tick retry coalesces four events")
	check(feed.ledger.state_digest() == state, "same-tick retry leaves ledger unchanged")
	var operation := result.response_witnesses[0]
	var sample := operation.samples[0]
	var saved_post := sample.post_velocity_world_m_s
	sample.post_velocity_world_m_s += Vector3.RIGHT
	var conflict := feed.accept(result)
	check(conflict.published.is_empty() and not conflict.refused.is_empty(), "witness mutation conflicts with same-tick retry")
	check(feed.ledger.state_digest() == state, "conflicting witness retry leaves ledger unchanged")
	sample.post_velocity_world_m_s = saved_post
	var restored := feed.accept(result)
	check(restored.is_clean() and restored.coalesced == 4, "restored exact witness retry coalesces")
	_clear_world()
	inputs = _multi_pair_inputs()
	inputs.reverse()
	var replayed := _tick_capture(inputs, 30)
	var replay_feed := _new_feed()
	var replay_report := replay_feed.accept(replayed)
	check(replayed.resolver_result.digest() == result.resolver_result.digest(), "replay preserves legacy physics digest")
	check(replayed.response_witness_digest == result.response_witness_digest, "replay preserves ordered witness digest")
	check(JSON.stringify(replay_report.published.map(func(event: ImpactEvent): return event.to_dict())) == payload, "fresh-world replay publishes exact event payloads")
	measurements["event_payload_sha256"] = _sha256(payload)

func _single_pair_compatibility() -> void:
	var inputs := _pair_inputs()
	var plain := _tick(inputs, 40)
	var plain_feed := _new_feed()
	var plain_report := plain_feed.accept(plain)
	check(plain.ok and plain.response_witnesses.is_empty() and plain.resolver_result.response_trace == null, "default single-pair capture remains off")
	check(plain_report.is_clean() and plain_report.published.size() == 2, "legacy single-pair path still publishes two perspectives")
	if plain_report.published.size() != 2:
		return
	var plain_payload := JSON.stringify(plain_report.published.map(func(event: ImpactEvent): return event.to_dict()))
	var plain_retry := plain_feed.accept(plain)
	check(plain_retry.published.is_empty() and plain_retry.coalesced == 2, "legacy exact retry still coalesces")
	_clear_world()
	inputs = _pair_inputs()
	var captured := _tick_capture(inputs, 40)
	var captured_feed := _new_feed()
	var captured_report := captured_feed.accept(captured)
	check(captured.ok and not captured.response_witnesses.is_empty(), "single-pair opt-in witness capture is available")
	check(captured_report.is_clean() and captured_report.published.size() == 2, "captured single-pair path remains backward compatible")
	check(JSON.stringify(captured_report.published.map(func(event: ImpactEvent): return event.to_dict())) == plain_payload, "capture does not alter legacy single-pair event payloads")
	measurements["legacy_payload_sha256"] = _sha256(plain_payload)

func _trace_parity() -> void:
	var plain_inputs := _multi_pair_inputs()
	var plain := _tick(plain_inputs, 50)
	var plain_report := _new_feed().accept(plain)
	check(plain.ok and plain.response_witnesses.is_empty() and plain.resolver_result.response_trace == null, "disabled capture allocates no ordered trace")
	check(plain_report.published.is_empty() and not plain_report.refused.is_empty(), "multi-pair feed refuses without opt-in witnesses")
	var plain_fingerprint := JSON.stringify(_fingerprint(plain))
	_clear_world()
	var captured_inputs := _multi_pair_inputs()
	var captured := _tick_capture(captured_inputs, 50)
	var captured_report := _new_feed().accept(captured)
	check(captured.ok and captured_report.is_clean() and captured_report.published.size() == 4, "enabled capture publishes attributable multi-pair events")
	check(captured.resolver_result.digest() == plain.resolver_result.digest(), "enabled and disabled resolver digests match exactly")
	check(JSON.stringify(_fingerprint(captured)) == plain_fingerprint, "enabled and disabled committed physics traces match exactly")
	measurements["resolver_digest"] = plain.resolver_result.digest()
	measurements["trace_sha256"] = _sha256(plain_fingerprint)

func _conservative_refusals() -> void:
	var result := _tick_capture(_multi_pair_inputs(), 60)
	check(result.ok and result.pair_witnesses.size() == 2, "conservative controls start from committed multi-pair contact")
	var saved_witnesses := result.response_witnesses.duplicate()
	var saved_digest := result.response_witness_digest
	result.response_witnesses = []
	result.response_witness_digest = ""
	_expect_refusal(result, "missing capture")
	result.response_witnesses = saved_witnesses
	result.response_witness_digest = saved_digest
	result.response_witnesses = []
	result.response_witness_digest = "forged"
	_expect_refusal(result, "witness digest without operations")
	result.response_witnesses = saved_witnesses
	result.response_witness_digest = saved_digest
	var limited := Feed.new(3, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var sequence_before := limited._next_contact
	var limited_report := limited.accept(result)
	check(limited_report.published.is_empty() and not limited_report.refused.is_empty(), "per-tick capacity refuses the complete ordered batch")
	check(limited.ledger.event_count() == 0, "ordered capacity refusal is atomic")
	check(limited._next_contact == sequence_before, "ordered capacity refusal does not advance the contact sequence")
	var operation := result.response_witnesses[0]
	var saved_samples := operation.samples.duplicate()
	operation.samples.remove_at(1)
	_expect_refusal(result, "insufficient samples")
	operation.samples = saved_samples
	var saved_attributed := operation.attributed
	operation.attributed = false
	_expect_refusal(result, "unattributed operation")
	operation.attributed = saved_attributed
	var saved_wall_count := result.wall_witnesses.size()
	var wall := RaceMotionTick.WallWitness.new()
	wall.car_id = operation.id_a
	wall.point_world = operation.point_world
	wall.normal_world = operation.normal_world
	result.wall_witnesses.append(wall)
	_expect_refusal(result, "overlapping ambiguous wall")
	result.wall_witnesses.resize(saved_wall_count)
	var pair := result.pair_witnesses[0]
	var saved_point := pair.contact.point_world
	pair.contact.point_world = Vector3(INF, INF, INF)
	_expect_refusal(result, "nonfinite contact geometry")
	pair.contact.point_world = saved_point
	var contact_car := result.car_for(pair.contact.id_a)
	var contact_origin := pair.start_frame_a.origin + (
		contact_car.proposed_transform.origin - pair.start_frame_a.origin
	) * pair.contact.toi_fraction
	pair.contact.point_world = contact_origin
	_expect_refusal(result, "interior contact point cannot identify a region")
	pair.contact.point_world = saved_point
	var sample := operation.samples[0]
	var saved_post := sample.post_velocity_world_m_s
	sample.post_velocity_world_m_s += Vector3.RIGHT
	_expect_refusal(result, "velocity sample mismatch")
	sample.post_velocity_world_m_s = saved_post
	_clear_world()
	_world()
	var shared := [
		_car("shared.a", Vector3(-4, Y, 0), PI * 0.5, Vector3(-3.5, Y, 0), Vector3(30, 0, 0)),
		_car("shared.b", Vector3(-0.1, Y, 0), PI * 0.5, Vector3(-0.1, Y, 0), Vector3.ZERO),
		_car("shared.c", Vector3(3.8, Y, 0), -PI * 0.5, Vector3(3.3, Y, 0), Vector3(-30, 0, 0)),
	]
	var shared_result := _tick_capture(shared, 61)
	check(shared_result.ok and shared_result.pair_witnesses.size() == 2, "real shared-participant multi-pair contact committed: %s" % shared_result.reason)
	_expect_refusal(shared_result, "shared participant displacement")
	measurements["shared_pair_witnesses"] = shared_result.pair_witnesses.size()

func _wall_overlap() -> void:
	_world()
	_wall(Vector3(2.5, Y, 0), Vector3(1, 3, 30))
	var inputs: Array[RaceMotionTick.CarInput] = []
	for index in range(4):
		var x := -3.9 * float(index)
		inputs.append(_car("wallchain.%02d" % index, Vector3(x, Y, 0), PI * 0.5,
			Vector3(x + 1.0, Y, 0), Vector3(24, 0, 0)))
	var result := _tick_capture(inputs, 70)
	check(result.ok and result.pair_witnesses.size() >= 2, "real multi-pair wall chain committed: %s" % result.reason)
	check(not result.wall_witnesses.is_empty(), "real wall overlap has committed wall witnesses")
	var unattributed := 0
	for operation in result.response_witnesses:
		if not operation.attributed:
			unattributed += 1
	check(unattributed > 0, "real wall overlap has unattributed response operations")
	_expect_refusal(result, "real overlapping wall response")
	measurements["pair_witnesses"] = result.pair_witnesses.size()
	measurements["unattributed_operations"] = unattributed

func _same_tick_refusal_binding() -> void:
	var result := _tick_capture(_multi_pair_inputs(), 90)
	var feed := _new_feed()
	var saved_witnesses := result.response_witnesses.duplicate()
	var saved_digest := result.response_witness_digest
	result.response_witnesses = []
	result.response_witness_digest = ""
	var refused := feed.accept(result)
	check(refused.published.is_empty() and not refused.refused.is_empty(), "committed ordered refusal publishes nothing")
	check(feed.ledger.event_count() == 0, "ordered refusal leaves ledger empty")
	var exact := feed.accept(result)
	check(exact.published.is_empty() and exact.refused == refused.refused, "exact refused tick retry preserves the refusal")
	result.response_witnesses = saved_witnesses
	result.response_witness_digest = saved_digest
	var modified := feed.accept(result)
	check(modified.published.is_empty() and not modified.refused.is_empty(), "modified same-tick retry cannot bypass an ordered refusal")
	check(feed.ledger.event_count() == 0, "conflicting ordered retry leaves ledger empty")
	measurements["refusal"] = refused.refused

func _sustained_contact_identity() -> void:
	var inputs := _multi_pair_inputs()
	var first := _tick_capture(inputs, 100)
	var feed := _new_feed()
	var first_report := feed.accept(first)
	check(first_report.published.size() == 4, "sustained baseline publishes four perspectives")
	if first_report.published.size() != 4:
		return
	var first_ids := []
	for event in first_report.published:
		first_ids.append(event.contact_id)
	for input in inputs:
		input.tick_start_transform = input.body.global_transform
		var direction := 1.0 if input.id in ["alpha:a", "beta:c"] else -1.0
		input.proposed_transform = Transform3D(input.body.basis, input.body.global_position + Vector3(direction * 0.5, 0, 0))
		input.proposed_velocity_m_s = Vector3(direction * 30.0, 0, 0)
	var second := _tick_capture(inputs, 101)
	check(second.ok and second.pair_witnesses.size() == 2, "consecutive sustained pair committed: %s" % second.reason)
	var second_report := feed.accept(second)
	check(second_report.is_clean() and second_report.published.is_empty() and second_report.coalesced == 4, "consecutive sustained contact coalesces four perspectives")
	check(second_report.published.is_empty(), "sustained contact publishes no duplicate events")
	var active: Dictionary = feed._ordered_active
	var key := RaceOrderedImpactAdapter.pair_key("alpha:a", "alpha:b")
	check(active.has(key) and active[key]["contact_id"] == first_ids[0], "sustained contact id remains stable")
	var reducer := Reducer.new()
	check(reducer.configure_car("alpha:a"), "sustained reducer car configured")
	var first_event: ImpactEvent = first_report.published[0]
	var repeated := first_event.copy()
	repeated.tick_index = 101
	repeated.event_id = first_event.event_id + ":sustained"
	check(reducer.consume(first_event).is_accepted(), "reducer accepts the first sustained notification")
	check(reducer.consume(repeated).is_coalesced(), "reducer coalesces a repeated sustained notification by contact id")
	measurements["first_contact_ids"] = first_ids
	measurements["active_contact_ids"] = _ordered_active_ids(feed)

func _mode_transitions() -> void:
	var feed := _new_feed()
	var first := _tick_capture(_multi_pair_inputs(), 110)
	var first_report := feed.accept(first)
	check(first_report.published.size() == 4, "ordered transition baseline publishes four events")
	if first_report.published.size() != 4:
		return
	var first_ids := []
	for event in first_report.published:
		first_ids.append(event.contact_id)
	await _clear_world()
	var single := _tick(_pair_inputs(), 111)
	var single_report := feed.accept(single)
	check(single_report.is_clean() and single_report.published.size() == 2, "ordered to single-pair transition commits")
	check(feed._ordered_active.is_empty() and feed._ordered_active_tick == -1, "single-pair commit clears stale ordered identity")
	await _clear_world()
	var second := _tick_capture(_multi_pair_inputs(), 112)
	var second_report := feed.accept(second)
	check(second_report.is_clean() and second_report.published.size() == 4, "single-pair to ordered transition commits without a false gap refusal")
	for index in range(second_report.published.size()):
		check(second_report.published[index].contact_id != first_ids[index], "ordered identity is not carried through a single-pair tick")
	await _clear_world()
	var wall_input := _wall_input()
	var wall := _tick([wall_input], 113)
	var wall_report := feed.accept(wall)
	check(wall_report.is_clean() and wall_report.published.size() == 1, "ordered to wall transition commits")
	check(feed._ordered_active.is_empty() and feed._ordered_active_tick == -1, "wall commit clears stale ordered identity")
	await _clear_world()
	var third := _tick_capture(_multi_pair_inputs(), 114)
	var third_report := feed.accept(third)
	check(third_report.is_clean() and third_report.published.size() == 4, "wall to ordered transition commits without a false gap refusal")
	measurements["transition_contact_ids"] = third_report.published.map(func(event: ImpactEvent): return event.contact_id)

func _non_ordered_refusal_binding() -> void:
	var result := _tick(_pair_inputs(), 120)
	var feed := Feed.new(1, ImpactEvent.Ledger.DEFAULT_MAX_RETAINED_TICKS, HULL)
	var sequence_before := feed._next_contact
	var refused := feed.accept(result)
	check(refused.published.is_empty() and not refused.refused.is_empty(), "non-ordered capacity refusal publishes nothing")
	check(feed.ledger.event_count() == 0, "non-ordered capacity refusal is atomic")
	check(feed._next_contact == sequence_before, "non-ordered capacity refusal does not advance the contact sequence")
	var exact := feed.accept(result)
	check(exact.published.is_empty() and exact.refused == refused.refused, "exact non-ordered refused tick retry preserves the refusal")
	var saved_pairs := result.pair_witnesses
	result.pair_witnesses = []
	var modified := feed.accept(result)
	check(modified.published.is_empty() and not modified.refused.is_empty(), "modified non-ordered same-tick retry cannot bypass refusal")
	check(feed.ledger.event_count() == 0, "conflicting non-ordered retry leaves ledger empty")
	result.pair_witnesses = saved_pairs
	await _clear_world()
	var fallback_result := _tick_capture(_multi_pair_inputs(), 121)
	var fallback_feed := _new_feed()
	fallback_result.pair_witnesses = []
	var fallback := fallback_feed.accept(fallback_result)
	check(fallback.published.is_empty() and not fallback.refused.is_empty(), "non-ordered attribution fallback refuses")
	var fallback_exact := fallback_feed.accept(fallback_result)
	check(fallback_exact.refused == fallback.refused, "exact non-ordered fallback retry preserves the refusal")
	fallback_result.response_witnesses = []
	fallback_result.response_witness_digest = ""
	var fallback_modified := fallback_feed.accept(fallback_result)
	check(fallback_modified.published.is_empty() and not fallback_modified.refused.is_empty(), "modified non-ordered fallback retry cannot bypass refusal")
	measurements["capacity_refusal"] = refused.refused
	measurements["fallback_refusal"] = fallback.refused

func _mixed_non_ordered_refusal() -> void:
	var feed := _new_feed()
	var ordered := _tick_capture(_multi_pair_inputs(), 119)
	var ordered_report := feed.accept(ordered)
	check(ordered_report.published.size() == 4, "mixed refusal baseline commits ordered contacts")
	var active_before := feed._ordered_active.duplicate()
	var active_tick_before := feed._ordered_active_tick
	var sequence_before := feed._next_contact
	var ledger_before := feed.ledger.state_digest()
	await _clear_world()
	var result := _tick(_pair_inputs(), 120)
	var bad := RaceMotionTick.CarResult.new()
	bad.id = "bad.wall"
	bad.wall_witnesses.append(RaceMotionTick.WallWitness.new())
	bad.wall_witnesses.append(RaceMotionTick.WallWitness.new())
	result.cars.append(bad)
	var report := feed.accept(result)
	check(report.published.is_empty() and not report.refused.is_empty(), "mixed non-ordered candidate/refusal fails closed")
	check(feed.ledger.state_digest() == ledger_before, "mixed non-ordered refusal leaves ledger unchanged")
	check(feed._next_contact == sequence_before, "mixed non-ordered refusal preserves contact sequence")
	check(feed._ordered_active == active_before and feed._ordered_active_tick == active_tick_before, "mixed non-ordered refusal preserves ordered identity")
	var exact := feed.accept(result)
	check(exact.published.is_empty() and exact.refused == report.refused, "exact mixed refusal retry preserves the refusal")
	bad.id = "bad.wall.modified"
	var conflict := feed.accept(result)
	check(conflict.published.is_empty() and not conflict.refused.is_empty(), "conflicting mixed refusal retry cannot publish")
	check(feed.ledger.state_digest() == ledger_before, "conflicting mixed retry leaves ledger unchanged")
	measurements["mixed_refusal"] = report.refused

func _nullable_fingerprint() -> void:
	var result := _tick(_pair_inputs(), 130)
	var feed := _new_feed()
	result.pair_witnesses[0].contact = null
	var refused := feed.accept(result)
	check(refused.published.is_empty() and not refused.refused.is_empty(), "null pair contact refuses without crashing")
	var exact := feed.accept(result)
	check(exact.published.is_empty() and exact.refused == refused.refused, "exact null-contact retry preserves the refusal")
	result.pair_witnesses[0].pre_velocity_a_world_m_s += Vector3.RIGHT
	var conflict := feed.accept(result)
	check(conflict.published.is_empty() and not conflict.refused.is_empty(), "conflicting null-contact retry cannot publish")
	check(feed.ledger.event_count() == 0, "null-contact refusals leave ledger empty")
	await _clear_world()
	var wall_result := _tick(_pair_inputs(), 131)
	var wall_feed := _new_feed()
	var baseline := wall_feed.accept(wall_result)
	check(baseline.published.size() == 2, "top-level wall fingerprint baseline publishes")
	var wall := RaceMotionTick.WallWitness.new()
	wall.car_id = "pair.a"
	wall.point_world = Vector3.ZERO
	wall.normal_world = Vector3.LEFT
	wall_result.wall_witnesses.append(wall)
	var wall_conflict := wall_feed.accept(wall_result)
	check(wall_conflict.published.is_empty() and not wall_conflict.refused.is_empty(), "top-level wall mutation conflicts with same-tick retry")
	wall_result.wall_witnesses.clear()
	var restored := wall_feed.accept(wall_result)
	check(restored.published.is_empty() and restored.coalesced == 2, "restored exact retry coalesces after top-level wall control")
	measurements["null_refusal"] = refused.refused

func _null_array_entries() -> void:
	var pair_result := _tick(_pair_inputs(), 140)
	await _null_entry_context(
		pair_result,
		func(): pair_result.pair_witnesses.append(null),
		func(): pair_result.cars[0].id += ".conflict",
		"null pair witness"
	)
	await _clear_world()
	var wall_result := _tick(_pair_inputs(), 141)
	await _null_entry_context(
		wall_result,
		func(): wall_result.cars[0].wall_witnesses.append(null),
		func(): wall_result.cars[0].id += ".conflict",
		"null car wall witness"
	)
	await _clear_world()
	var operation_result := _tick_capture(_pair_inputs(), 142)
	await _null_entry_context(
		operation_result,
		func(): operation_result.response_witnesses.append(null),
		func(): operation_result.response_witnesses[0].stage = "response.conflict",
		"null response operation"
	)
	await _clear_world()
	var sample_result := _tick_capture(_pair_inputs(), 143)
	await _null_entry_context(
		sample_result,
		func(): sample_result.response_witnesses[0].samples[0] = null,
		func(): sample_result.response_witness_digest += ".conflict",
		"null response sample"
	)
	await _clear_world()
	var outcome_result := _tick_capture(_multi_pair_inputs(), 144)
	await _null_entry_context(
		outcome_result,
		func(): outcome_result.resolver_result.outcomes[0] = null,
		func(): outcome_result.probe_calls += 1,
		"null resolver outcome"
	)

func _null_entry_context(
	result: RaceMotionTick.Result,
	add_null: Callable,
	make_conflict: Callable,
	label: String
) -> void:
	var feed := _new_feed()
	var ledger_before := feed.ledger.state_digest()
	var sequence_before := feed._next_contact
	var active_before := feed._active.duplicate()
	var ordered_active_before := feed._ordered_active.duplicate()
	var ordered_tick_before := feed._ordered_active_tick
	add_null.call()
	var report := feed.accept(result)
	check(report != null and report.published.is_empty() and not report.refused.is_empty(), label + " refuses without publication")
	var refusal := ""
	if report != null and not report.refused.is_empty():
		refusal = report.refused[0]
	check(not refusal.is_empty(), label + " records a refusal")
	check(feed.ledger.state_digest() == ledger_before, label + " leaves ledger unchanged")
	check(feed._next_contact == sequence_before, label + " preserves contact sequence")
	check(feed._active == active_before, label + " preserves non-ordered identity")
	check(feed._ordered_active == ordered_active_before and feed._ordered_active_tick == ordered_tick_before, label + " preserves ordered identity")
	check(feed._last_tick == result.tick_index and feed.last_refusal() == refusal, label + " binds its refusal")
	var exact := feed.accept(result)
	check(exact != null and exact.published.is_empty() and exact.refused == report.refused, label + " exact retry repeats refusal")
	make_conflict.call()
	var conflict := feed.accept(result)
	check(conflict != null and conflict.published.is_empty() and conflict.refused.size() == 1 and conflict.refused[0] == "conflicting same-tick retry", label + " conflicting retry conflicts")
	check(feed.ledger.state_digest() == ledger_before, label + " conflicting retry leaves ledger unchanged")
	check(feed._active == active_before and feed._ordered_active == ordered_active_before and feed._ordered_active_tick == ordered_tick_before, label + " conflicting retry preserves identity")
	if not refusal.is_empty():
		measurements[label] = refusal

func _no_epoch_inference() -> void:
	var inputs := _multi_pair_inputs()
	var first := _tick_capture(inputs, 80)
	var feed := _new_feed()
	var first_report := feed.accept(first)
	check(first_report.published.size() == 4, "first committed tick publishes four events")
	if first_report.published.size() != 4:
		return
	var first_ids := []
	for event in first_report.published:
		first_ids.append(event.contact_id)
	for input in inputs:
		input.body.global_transform = input.tick_start_transform
		input.body.collision_mask = 0
		input.respawn_immune = true
	var clear := _tick_capture(inputs, 81)
	check(clear.ok and clear.pair_witnesses.is_empty(), "observed clear tick separates ordered contacts")
	var clear_report := feed.accept(clear)
	check(clear_report.is_clean() and clear_report.published.is_empty(), "clear tick publishes no ordered events")
	for input in inputs:
		input.respawn_immune = false
		input.body.global_transform = input.tick_start_transform
		input.body.collision_mask = 0
	var second := _tick_capture(inputs, 82)
	var second_report := feed.accept(second)
	check(second_report.is_clean() and second_report.published.size() == 4 and second_report.coalesced == 0, "contact after an observed clear tick does not inherit an invented separation epoch")
	for index in range(second_report.published.size()):
		check(second_report.published[index].contact_id != first_ids[index], "post-clear tick receives a distinct committed contact identity")
	measurements["first_contact_ids"] = first_ids
	measurements["second_contact_ids"] = second_report.published.map(func(event: ImpactEvent): return event.contact_id)

func _ordered_active_ids(feed: Feed) -> Array[String]:
	var ids: Array[String] = []
	for key in feed._ordered_active:
		ids.append(str(feed._ordered_active[key]["contact_id"]))
	ids.sort()
	return ids

func _expect_refusal(result: RaceMotionTick.Result, label: String) -> void:
	var feed := _new_feed()
	var report := feed.accept(result)
	check(report.published.is_empty() and not report.refused.is_empty(), label + " refuses without publication")
	check(feed.ledger.event_count() == 0, label + " leaves ledger empty")

func _first_pair_order(result: RaceMotionTick.Result) -> Array[String]:
	var order: Array[String] = []
	var seen := {}
	for operation in result.response_witnesses:
		if not operation.attributed:
			continue
		var key := RaceOrderedImpactAdapter.pair_key(operation.id_a, operation.id_b)
		if not seen.has(key):
			seen[key] = true
			order.append(key)
	return order

func _pair_for_event(result: RaceMotionTick.Result, event: ImpactEvent) -> RaceMotionTick.PairWitness:
	for pair in result.pair_witnesses:
		if pair.contact == null:
			continue
		if (event.primary_car_id == pair.contact.id_a and event.other_car_id == pair.contact.id_b) \
				or (event.primary_car_id == pair.contact.id_b and event.other_car_id == pair.contact.id_a):
			return pair
	return null

func _pair_samples(result: RaceMotionTick.Result, pair: RaceMotionTick.PairWitness, car_id: String) -> Dictionary:
	var found := false
	var pre := Vector3.ZERO
	var post := Vector3.ZERO
	for operation in result.response_witnesses:
		if not operation.attributed or operation.id_a != pair.contact.id_a or operation.id_b != pair.contact.id_b:
			continue
		for sample in operation.samples:
			if sample.car_id != car_id:
				continue
			if not found:
				pre = sample.pre_velocity_world_m_s
				found = true
			post = sample.post_velocity_world_m_s
	return {"pre": pre, "post": post} if found else {}

func _event_pair_key(event: ImpactEvent) -> String:
	var ids := [event.primary_car_id, event.other_car_id]
	ids.sort()
	return RaceOrderedImpactAdapter.pair_key(String(ids[0]), String(ids[1]))

func _sha256(value: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(value.to_utf8_buffer())
	return context.finish().hex_encode()
