extends SceneTree
## Bounded opt-in decision diagnostic checks against real and controlled commits.

const Probe := preload("res://tools/jolt_bridge_contact_probe/contact_probe.gd")
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Backend := preload("res://src/race/race_jolt_backend.gd")
const MotionTick := preload("res://src/race/race_motion_tick.gd")
const Impact := preload("res://src/simulation/impact_event.gd")
const Feed := preload("res://src/race/race_impact_feed.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const ACTION: Array[float] = [0.0, 1.0, -1.0, -1.0]

var checks := 0
var failures: Array[String] = []

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		failures.append(label)
		printerr("DECISION_IMPACT_FAIL ", label)

func _run() -> void:
	var api_probe: RefCounted = load("res://src/learning/race_training_bridge.gd").new()
	var has_api: bool = api_probe.has_method("set_decision_impact_diagnostic") \
		and api_probe.has_method("decision_impact_diagnostic")
	check(has_api, "opt-in decision diagnostic API is available")
	if not has_api:
		_finish()
		return
	await _real_control(true)
	await _real_control(false)
	_countdown_crossing()
	_ordinary_countdown_running_records()
	_finished_transition_keeps_impact()
	_controlled_cases()
	_production_refused_retry()
	_default_compatibility()
	_finish()

func _real_control(wall_enabled: bool) -> void:
	var probe := Probe.create(self)
	var setup: Dictionary = await probe.setup(wall_enabled)
	check(bool(setup.get("ok", false)), "real control setup:" + str(wall_enabled))
	if not bool(setup.get("ok", false)):
		probe.shutdown()
		return
	var bridge := probe.bridge
	check(bridge.decision_impact_diagnostic().is_empty(), "diagnostic defaults disabled")
	bridge.set_decision_impact_diagnostic(true)
	probe.backend().reset_impact_feed()
	var response: Dictionary = probe.decide()
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	check(bool(response.get("ok", false)), "real decision succeeds:" + str(wall_enabled))
	check(bool(diagnostic.get("enabled", false)), "setter enables diagnostic")
	check(str(diagnostic.get("schema", "")) == "roadstorm.jolt_decision_impact.v1", "exact diagnostic schema")
	check(diagnostic.get("records", []).size() == 12, "one record per committed decision tick")
	check(int(diagnostic.get("start_logical_tick", -1)) == 144 and int(diagnostic.get("end_logical_tick", -1)) == 156, "actual logical decision bounds")
	check(bool(diagnostic.get("complete", false)), "successful running decision attribution complete")
	var found: Array[Dictionary] = []
	for record in diagnostic.get("records", []):
		for event in record.get("published", []):
			if event.get("event_id", "") == "jolt.contact.1:sparrow.0":
				found.append(event)
	check(found.size() == (1 if wall_enabled else 0), "real wall event captured once at its actual tick:" + str(wall_enabled))
	if not found.is_empty():
		check(int(found[0]["tick_index"]) == 144, "omitted boundary event attributed to motion tick 144")
		check(int(found[0]["tick_index"]) < int(probe.backend().last_result.tick_index), "event precedes final boundary result")
	# Mutation of a returned copy cannot change later copies or retained feed events.
	if not found.is_empty():
		found[0]["event_id"] = "mutated"
		diagnostic["records"][0]["published"].clear()
		var again: Dictionary = bridge.decision_impact_diagnostic()
		var ids: Array[String] = []
		for record in again.get("records", []):
			for event in record.get("published", []):
				ids.append(str(event.get("event_id", "")))
		check(ids == ["jolt.contact.1:sparrow.0"], "returned diagnostic has no mutable event aliases")
		check(probe.backend().impact_feed.ledger.all_events().size() == 1, "feed ledger remains independent")
	if not wall_enabled:
		var any_events := false
		for record in diagnostic.get("records", []):
			any_events = any_events or not record.get("published", []).is_empty()
		check(not any_events, "real no-wall decision has no published events")
		for record in diagnostic.get("records", []):
			check(record.get("attribution", "") == "no_contact", "successful no-wall tick is explicit no_contact")
	else:
		var boundary_report = probe.backend().last_impact_report
		check(boundary_report != null and boundary_report.coalesced > 0 and boundary_report.published.is_empty(),
			"real boundary report is sustained coalesced contact")
		var coalesced_ticks := 0
		for record in diagnostic.get("records", []):
			if int(record.get("coalesced", 0)) > 0 and record.get("published", []).is_empty():
				coalesced_ticks += 1
				check(str(record.get("attribution", "")) == "coalesced",
					"sustained coalesced tick has explicit attribution")
		check(coalesced_ticks >= 1, "real coalesced boundary tick is retained")
	# Disabling clears storage and leaves the existing response schema unchanged.
	bridge.set_decision_impact_diagnostic(false)
	var plain: Dictionary = probe.decide()
	check(not plain.has("decision_impact_diagnostic"), "disabled step response keeps prior schema")
	check(bridge.decision_impact_diagnostic().is_empty(), "disabling clears retained diagnostic")
	probe.shutdown()
	await process_frame

class ControlledBackend:
	extends Backend
	var behaviors: Array[String] = []
	var stale_result: MotionTick.Result

	func step(_overrides: Dictionary) -> Dictionary:
		var sim: Simulation = owner_simulation()
		var expected: int = sim.state.race_ticks
		var running: bool = sim.state.phase == sim.state.Phase.RUNNING
		var behavior: String = behaviors[expected % behaviors.size()] if behaviors.is_empty() == false else "no_contact"
		if not running:
			# Deliberately retain a stale result/report: countdown must not reuse it.
			if stale_result == null:
				stale_result = MotionTick.Result.new()
				stale_result.tick_index = 999
				stale_result.status = MotionTick.Status.COMMITTED
				stale_result.ok = true
			last_result = stale_result
			last_impact_report = null
			var countdown: Dictionary = sim.state.advance_tick({})
			return countdown
		if behavior == "failed":
			last_result = MotionTick.Result.new()
			last_result.tick_index = expected
			last_result.reason = "controlled tick failure"
			return {"ok": false, "error": "controlled failure"}
		last_result = MotionTick.Result.new()
		last_result.tick_index = 999 if behavior == "stale" else expected
		last_result.status = MotionTick.Status.COMMITTED
		last_result.ok = true
		if behavior == "refused":
			last_result.wall_witnesses.append(null)
		if behavior != "stale":
			last_impact_report = impact_feed.accept(last_result, true)
		if behavior == "event":
			var builder := Impact.Builder.new()
			builder.event_id = "jolt.contact.1:sparrow.0"
			builder.contact_id = "jolt.contact.1"
			builder.tick_index = expected
			builder.primary_car_id = "sparrow.0"
			builder.contact_point_world_m = Vector3(0, 0, -1.9)
			builder.contact_point_local_m = Vector3(0, 0, -1.9)
			builder.contact_normal_world_m = Vector3(0, 0, 1)
			builder.severity_m_s = 1.0
			builder.post_contact_velocity_world_m_s = Vector3(0, 0, 1)
			builder.imparted_motion_m = Vector3.ZERO
			builder.region = Impact.ContactRegion.FRONT
			builder.source_committed = true
			var event: ImpactEvent = builder.build()
			impact_feed.ledger.publish(event)
			last_impact_report = Feed.Report.new()
			last_impact_report.published.append(event)
		var advanced: Dictionary = sim.state.advance_tick({})
		return advanced

class ProductionRetryBackend:
	extends Backend
	var retry_tick := 0
	var initial_report: Feed.Report
	var retry_report: Feed.Report
	var initial_refusal := ""
	var retry_refusal := ""
	var retry_result_tick := -1
	var retry_report_tick := -1
	var retry_result_committed := false

	func step(_overrides: Dictionary) -> Dictionary:
		var sim: Simulation = owner_simulation()
		var expected: int = sim.state.race_ticks
		var result := MotionTick.Result.new()
		result.tick_index = expected
		result.status = MotionTick.Status.COMMITTED
		result.ok = true
		last_result = result
		if expected == retry_tick:
			initial_report = impact_feed.accept(result, false)
			initial_refusal = impact_feed.last_refusal()
			result.reason = "controlled same-tick retry conflict"
			retry_result_tick = result.tick_index
			retry_result_committed = result.ok and result.status == MotionTick.Status.COMMITTED and not result.rolled_back
			retry_report = impact_feed.accept(result, false)
			retry_report_tick = impact_feed.last_report_tick()
			retry_refusal = impact_feed.last_refusal()
			last_impact_report = retry_report
		else:
			last_impact_report = impact_feed.accept(result, false)
		return sim.state.advance_tick({})

class CountdownCrossingBackend:
	extends Backend
	var stale_result: MotionTick.Result
	var countdown_steps := 0
	var boundary_steps := 3
	var boundary_result_tick := -1

	func step(_overrides: Dictionary) -> Dictionary:
		var sim: Simulation = owner_simulation()
		if sim.state.phase == sim.state.Phase.COUNTDOWN:
			countdown_steps += 1
			if countdown_steps == boundary_steps:
				# Fabricate a stale committed result bound to race tick zero while
				# the pre-step phase is still countdown. Consume the crossing
				# race tick once more so post-step state looks like an ordinary
				# running tick; only the captured pre-step phase distinguishes it.
				stale_result = MotionTick.Result.new()
				stale_result.tick_index = 0
				stale_result.status = MotionTick.Status.COMMITTED
				stale_result.ok = true
				boundary_result_tick = stale_result.tick_index
				last_result = stale_result
				last_impact_report = impact_feed.accept(stale_result, true)
				sim.state.advance_tick({})
				return sim.state.advance_tick({})
			stale_result = MotionTick.Result.new()
			stale_result.tick_index = 999
			stale_result.status = MotionTick.Status.COMMITTED
			stale_result.ok = true
			last_result = stale_result
			last_impact_report = null
			return sim.state.advance_tick({})
		var expected := sim.state.race_ticks
		var result := MotionTick.Result.new()
		result.tick_index = expected
		result.status = MotionTick.Status.COMMITTED
		result.ok = true
		last_result = result
		last_impact_report = impact_feed.accept(result, true)
		return sim.state.advance_tick({})

class CountdownRunningBackend:
	extends Backend
	var stale_result: MotionTick.Result
	var event_tick := -1

	func step(_overrides: Dictionary) -> Dictionary:
		var sim: Simulation = owner_simulation()
		if sim.state.phase == sim.state.Phase.COUNTDOWN:
			if stale_result == null:
				stale_result = MotionTick.Result.new()
				stale_result.tick_index = 999
				stale_result.status = MotionTick.Status.COMMITTED
				stale_result.ok = true
			last_result = stale_result
			last_impact_report = null
			return sim.state.advance_tick({})
		var expected: int = sim.state.race_ticks
		var result := MotionTick.Result.new()
		result.tick_index = expected
		result.status = MotionTick.Status.COMMITTED
		result.ok = true
		last_result = result
		last_impact_report = impact_feed.accept(result, true)
		if expected == event_tick:
			var builder := Impact.Builder.new()
			builder.event_id = "jolt.contact.late:sparrow.0"
			builder.contact_id = "jolt.contact.late"
			builder.tick_index = expected
			builder.primary_car_id = "sparrow.0"
			builder.contact_point_world_m = Vector3(0, 0, -1.9)
			builder.contact_point_local_m = Vector3(0, 0, -1.9)
			builder.contact_normal_world_m = Vector3(0, 0, 1)
			builder.severity_m_s = 1.0
			builder.post_contact_velocity_world_m_s = Vector3(0, 0, 1)
			builder.imparted_motion_m = Vector3.ZERO
			builder.region = Impact.ContactRegion.FRONT
			builder.source_committed = true
			var event: ImpactEvent = builder.build()
			impact_feed.ledger.publish(event)
			last_impact_report = Feed.Report.new()
			last_impact_report.published.append(event)
		return sim.state.advance_tick({})

class FinishTransitionBackend:
	extends Backend
	var event_tick := -1

	func step(_overrides: Dictionary) -> Dictionary:
		var sim: Simulation = owner_simulation()
		var expected: int = sim.state.race_ticks
		var result := MotionTick.Result.new()
		result.tick_index = expected
		result.status = MotionTick.Status.COMMITTED
		result.ok = true
		last_result = result
		last_impact_report = impact_feed.accept(result, true)
		if expected == event_tick:
			var builder := Impact.Builder.new()
			builder.event_id = "jolt.contact.finish:sparrow.0"
			builder.contact_id = "jolt.contact.finish"
			builder.tick_index = expected
			builder.primary_car_id = "sparrow.0"
			builder.contact_point_world_m = Vector3(0, 0, -1.9)
			builder.contact_point_local_m = Vector3(0, 0, -1.9)
			builder.contact_normal_world_m = Vector3(0, 0, 1)
			builder.severity_m_s = 1.0
			builder.post_contact_velocity_world_m_s = Vector3(0, 0, 1)
			builder.imparted_motion_m = Vector3.ZERO
			builder.region = Impact.ContactRegion.FRONT
			builder.source_committed = true
			var event: ImpactEvent = builder.build()
			impact_feed.ledger.publish(event)
			last_impact_report = Feed.Report.new()
			last_impact_report.published.append(event)
		return sim.state.advance_tick({})

func _countdown_crossing() -> void:
	var made: Dictionary = Fixture.make_bridge(1000.0, {"countdown_seconds": 0.05})
	check(bool(made.get("ok", false)), "nonzero countdown fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	check(int(bridge.simulation.state.countdown_ticks) == 3, "nonzero countdown has three ticks")
	var fake := CountdownCrossingBackend.new(bridge.simulation)
	fake.boundary_steps = int(bridge.simulation.state.countdown_ticks)
	fake.impact_feed = Feed.new()
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var response: Dictionary = bridge.step(ACTION)
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	check(bool(response.get("ok", false)), "countdown crossing decision succeeds")
	check(not bool(response.get("terminated", true)), "countdown crossing decision is nonterminal")
	check(int(diagnostic.get("countdown_tick_count", -1)) == 3, "countdown crossing aggregates three countdown calls")
	var records: Array = diagnostic.get("records", [])
	check(records.size() == 11, "countdown crossing keeps every running record")
	if records.size() < 11:
		return
	check(int(fake.boundary_result_tick) == 0, "boundary had a stale matching result that was ignored")
	for index in range(records.size()):
		var record: Dictionary = records[index]
		check(str(record.get("phase", "")) == "running", "running record %d has running pre-step phase" % index)
		check(int(record.get("race_tick", -1)) == index + 1, "running record %d keeps its race tick" % index)
		check(record.get("result_tick", -2) == index + 1, "running record %d result matches captured race tick" % index)
		check(str(record.get("attribution", "")) == "no_contact", "running record %d clean report" % index)
		check(record.get("published", []).is_empty(), "stale boundary report is not published in running record %d" % index)
	check(int(diagnostic.get("overflow_tick_count", -1)) == 0, "countdown crossing does not overflow")
	check(not bool(diagnostic.get("complete", true)), "synthetic double advance is not claimed complete")

func _ordinary_countdown_running_records() -> void:
	var made: Dictionary = Fixture.make_bridge(1000.0, {"countdown_seconds": 0.05})
	check(bool(made.get("ok", false)), "ordinary countdown fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	check(int(bridge.simulation.state.countdown_ticks) == 3, "ordinary countdown has three ticks")
	var fake := CountdownRunningBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.event_tick = 11
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var response: Dictionary = bridge.step(ACTION)
	check(bool(response.get("ok", false)), "ordinary countdown decision succeeds")
	check(int(response.get("consumed_ticks", -1)) == 15, "three countdown calls plus twelve running ticks are consumed")
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	check(int(diagnostic.get("countdown_tick_count", -1)) == 3, "countdown calls are aggregated separately")
	var records: Array = diagnostic.get("records", [])
	check(records.size() == 12, "all twelve running tick records survive")
	for index in range(mini(records.size(), 12)):
		var record: Dictionary = records[index]
		check(str(record.get("phase", "")) == "running", "running record %d has running phase" % index)
		check(int(record.get("race_tick", -1)) == index, "running record %d keeps its race tick" % index)
		check(record.get("result_tick", -2) == index, "running record %d keeps matching result" % index)
		check(str(record.get("attribution", "")) == ("published" if index == 11 else "no_contact"),
			"running record %d keeps its attribution" % index)
	if records.size() == 12:
		var late: Dictionary = records[11]
		check(late.get("published", []).size() == 1, "late tick retains its published impact")
		var published: Array = late.get("published", [])
		if not published.is_empty():
			check(str(published[0].get("event_id", "")) == "jolt.contact.late:sparrow.0", "late impact identity retained")
			check(int(published[0].get("tick_index", -1)) == 11, "late impact bound to its own race tick")
	check(int(diagnostic.get("overflow_tick_count", -1)) == 0, "no running record overflow in an ordinary decision")
	check(bool(diagnostic.get("complete", false)), "ordinary countdown decision completes attribution")

func _finished_transition_keeps_impact() -> void:
	var made: Dictionary = Fixture.make_bridge(1000.0, {"countdown_seconds": 0.0, "safety_cap_seconds": 1.0 / 60.0})
	check(bool(made.get("ok", false)), "finish-transition fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	check(int(bridge.simulation.state.safety_cap_tick) == 1, "safety cap resolves to one running tick")
	var fake := FinishTransitionBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.event_tick = 0
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var response: Dictionary = bridge.step(ACTION)
	check(bool(response.get("ok", false)), "finish-transition decision succeeds")
	check(bool(response.get("terminated", false)), "finish-transition decision terminates")
	check(bridge.simulation.state.is_finished, "terminal tick leaves phase FINISHED")
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	var records: Array = diagnostic.get("records", [])
	check(records.size() == 1, "terminal running tick is recorded once")
	if records.is_empty():
		return
	var record: Dictionary = records[0]
	check(str(record.get("status", "")) == "committed", "successful FINISHED tick retains committed status")
	check(str(record.get("attribution", "")) == "published", "FINISHED tick retains published impact")
	check(record.get("result_tick", -1) == 0, "FINISHED tick retains committed result tick")
	check(record.get("report_tick", -1) == 0, "FINISHED tick retains bound report tick")
	check(record.get("published", []).size() == 1, "final committed impact is retained")
	if not record.get("published", []).is_empty():
		check(str(record["published"][0].get("event_id", "")) == "jolt.contact.finish:sparrow.0", "final impact identity retained")
	check(int(diagnostic.get("unavailable_tick_count", -1)) == 0, "FINISHED tick is not unavailable")
	check(bool(diagnostic.get("complete", false)), "successful FINISHED decision completes attribution")

func _controlled_cases() -> void:
	# Countdown succeeds while last_result is stale; the following running tick
	# must not borrow that report or countdown state as contact evidence.
	var made: Dictionary = Fixture.make_bridge(1000.0, {"countdown_seconds": 0.2})
	check(bool(made.get("ok", false)), "controlled countdown fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	var fake := ControlledBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.behaviors = ["no_contact"]
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var countdown: Dictionary = bridge.step(ACTION)
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	check(bool(countdown.get("ok", false)), "controlled countdown decision succeeds")
	check(int(diagnostic.get("countdown_tick_count", -1)) == 12, "twelve countdown calls aggregated separately")
	check(diagnostic.get("records", []).size() == 12, "countdown produces bounded running records")
	var all_clean := true
	for record in diagnostic.get("records", []):
		all_clean = all_clean and record.get("attribution", "") == "no_contact" \
			and record.get("published", []).is_empty()
	check(all_clean, "countdown stale result is not borrowed by running records")
	var running: Dictionary = bridge.step(ACTION)
	diagnostic = bridge.decision_impact_diagnostic()
	check(bool(running.get("ok", false)), "controlled running decision succeeds")
	check(diagnostic.get("records", []).size() == 12, "running decision bounded records")
	check(diagnostic["records"][0].get("attribution", "") == "no_contact", "matching clean report is no_contact")

	# Earlier successful events survive a later failed tick; stale and refused
	# ticks never appear as published events and refusal reasons stay ordered.
	var mixed: Dictionary = Fixture.make_bridge()
	check(bool(mixed.get("ok", false)), "controlled mixed fixture builds")
	if not bool(mixed.get("ok", false)):
		return
	bridge = mixed["bridge"]
	fake = ControlledBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.behaviors = ["event", "stale", "refused", "failed"]
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var failed: Dictionary = bridge.step(ACTION)
	diagnostic = bridge.decision_impact_diagnostic()
	check(not bool(failed.get("ok", false)), "controlled failed tick refuses decision")
	var records: Array = diagnostic.get("records", [])
	check(records.size() == 4, "failed tick recorded once after three successful commits")
	check(int(diagnostic.get("failed_tick_count", -1)) == 1, "failed tick count explicit")
	check(not bool(diagnostic.get("complete", true)), "failed decision not claimed complete")
	check(records[0].get("attribution", "") == "published", "prior published tick preserved")
	check(records[0]["published"].size() == 1, "prior event preserved on later failure")
	check(records[1].get("attribution", "") == "unavailable", "stale running result not reused")
	check(records[2].get("attribution", "") == "refused" and records[2].get("refused", []) == ["null top-level wall witness"], "feed refusal reason retained in order")
	check(records[2].get("published", []).is_empty(), "feed-refused tick has no published events")
	check(records[3].get("attribution", "") == "failed" and records[3].get("published", []).is_empty(), "failed tick has no events")
	check(records[3].get("reason", "") == "controlled failure", "failed tick reason retained")
	# Only one live decision is retained; disabling is the only other storage state.
	bridge.set_decision_impact_diagnostic(true)
	check(bridge.decision_impact_diagnostic().is_empty(), "re-enabling clears previous decision")

	# A successful nonterminal decision with exactly one controlled feed refusal
	# and no unavailable ticks must not claim complete attribution.
	var refusal: Dictionary = Fixture.make_bridge()
	check(bool(refusal.get("ok", false)), "controlled single-refusal fixture builds")
	if not bool(refusal.get("ok", false)):
		return
	bridge = refusal["bridge"]
	fake = ControlledBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.behaviors = ["no_contact", "no_contact", "no_contact", "refused",
		"no_contact", "no_contact", "no_contact", "no_contact",
		"no_contact", "no_contact", "no_contact", "no_contact"]
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var refused_response: Dictionary = bridge.step(ACTION)
	diagnostic = bridge.decision_impact_diagnostic()
	check(bool(refused_response.get("ok", false)), "single-refusal decision succeeds")
	check(not bool(refused_response.get("terminated", true)), "single-refusal decision is nonterminal")
	check(diagnostic.get("records", []).size() == 12, "single-refusal decision has full records")
	check(int(diagnostic.get("refusal_tick_count", -1)) == 1, "single refusal counted once")
	check(int(diagnostic.get("unavailable_tick_count", -1)) == 0, "no unavailable ticks around single refusal")
	check(str(diagnostic["records"][3].get("attribution", "")) == "refused", "controlled refusal tick explicit")
	check(not bool(diagnostic.get("complete", true)), "single refused tick makes decision incomplete")

func _production_refused_retry() -> void:
	var made: Dictionary = Fixture.make_bridge()
	check(bool(made.get("ok", false)), "production refused-retry fixture builds")
	if not bool(made.get("ok", false)):
		return
	var bridge: RaceTrainingBridge = made["bridge"]
	var fake := ProductionRetryBackend.new(bridge.simulation)
	fake.impact_feed = Feed.new()
	fake.retry_tick = 0
	bridge.simulation.jolt_backend = fake
	bridge.set_decision_impact_diagnostic(true)
	var response: Dictionary = bridge.step(ACTION)
	var diagnostic: Dictionary = bridge.decision_impact_diagnostic()
	check(bool(response.get("ok", false)), "production refused-retry decision succeeds")
	check(not bool(response.get("terminated", true)), "production refused-retry decision is nonterminal")
	check(fake.retry_result_tick == 0 and fake.retry_result_committed, "conflicting retry keeps the committed result and tick")
	check(fake.initial_report == null and fake.initial_refusal.is_empty(), "initial production accept is null and clean")
	check(fake.retry_report == null, "conflicting production retry returns null without allocating a report")
	check(fake.retry_refusal == "conflicting same-tick retry", "conflicting production retry records last_refusal")
	check(fake.retry_report_tick == 0, "null refusal remains bound to the committed tick")
	var records: Array = diagnostic.get("records", [])
	check(records.size() == 12, "production refused-retry decision has full records")
	if records.is_empty():
		return
	var refused: Dictionary = records[0]
	check(str(refused.get("status", "")) == "committed", "null-refusal tick retains committed status")
	check(str(refused.get("attribution", "")) == "refused", "null production report is diagnosed as refused")
	check(str(refused.get("reason", "")) == "conflicting same-tick retry", "null-refusal diagnostic captures last_refusal reason")
	check(refused.get("refused", []) == ["conflicting same-tick retry"], "null-refusal diagnostic captures only the available refusal string")
	check(int(refused.get("result_tick", -1)) == 0 and int(refused.get("report_tick", -1)) == 0, "null-refusal diagnostic keeps result and report tick binding")
	check(refused.get("published", []).is_empty(), "null-refusal diagnostic publishes no events")
	for index in range(1, records.size()):
		check(str(records[index].get("attribution", "")) == "no_contact", "later clean production tick %d remains no_contact" % index)
	check(int(diagnostic.get("refusal_tick_count", -1)) == 1, "null production refusal counted once")
	check(int(diagnostic.get("unavailable_tick_count", -1)) == 0, "null production refusal is not unavailable")
	check(not bool(diagnostic.get("complete", true)), "null production refusal makes decision incomplete")

func _default_compatibility() -> void:
	var disabled: Dictionary = Fixture.make_bridge()
	var enabled: Dictionary = Fixture.make_bridge()
	check(bool(disabled.get("ok", false)) and bool(enabled.get("ok", false)), "compatibility fixtures build")
	if not bool(disabled.get("ok", false)) or not bool(enabled.get("ok", false)):
		return
	var plain: RaceTrainingBridge = disabled["bridge"]
	var diagnostic: RaceTrainingBridge = enabled["bridge"]
	plain.simulation.jolt_backend = ControlledBackend.new(plain.simulation)
	diagnostic.simulation.jolt_backend = ControlledBackend.new(diagnostic.simulation)
	plain.simulation.jolt_backend.impact_feed = Feed.new()
	diagnostic.simulation.jolt_backend.impact_feed = Feed.new()
	diagnostic.set_decision_impact_diagnostic(true)
	var plain_response: Dictionary = plain.step(ACTION)
	var diagnostic_response: Dictionary = diagnostic.step(ACTION)
	check(not plain_response.has("decision_impact_diagnostic"), "default response has no diagnostic key")
	check(diagnostic_response.has("decision_impact_diagnostic"), "opt-in response carries diagnostic copy")
	diagnostic_response.erase("decision_impact_diagnostic")
	check(plain_response == diagnostic_response, "opt-in leaves response protocol fields unchanged")
	check(plain.state_digest() == diagnostic.state_digest(), "opt-in leaves state digest unchanged")
	diagnostic.simulation.jolt_backend = null
	var reset: Dictionary = diagnostic.reset()
	check(bool(reset.get("ok", false)), "diagnostic bridge reset succeeds")
	check(diagnostic.decision_impact_diagnostic().is_empty(), "reset clears diagnostic storage")


func _finish() -> void:
	print("DECISION_IMPACT_SUMMARY ", JSON.stringify({"pass": failures.is_empty(),
		"checks": checks, "failed": failures.size(), "failures": failures}))
	quit(0 if failures.is_empty() else 1)
