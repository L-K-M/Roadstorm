extends SceneTree
const Policy := preload("res://src/simulation/surge_policy.gd")
const Drift := preload("res://src/simulation/drift_phase_model.gd")
const Controls := preload("res://src/input/one_slot_controls.gd")
const Lab := preload("res://src/laboratory/drive_lab.gd")

var checks := 0
var failures := 0
func check(ok: bool, name: String) -> void:
	checks += 1
	if not ok:
		failures += 1
		printerr("FAIL ", name)

func sample(turn: String, zone: int, heading: float, speed: float = 20.0) -> Dictionary:
	return {"lap": 0, "turn_key": turn, "zone_sign": zone, "grounded": true,
		"speed": speed, "slip_deg": 25.0 * zone, "drift_sign": zone,
		"phase": Drift.Phase.SUSTAINED, "event": Drift.Event.NONE,
		"forward_travel": 0.5, "valid_travel": true, "course_heading": heading}

func _initialize() -> void:
	if "--deliberate-failure" in OS.get_cmdline_user_args():
		check(false, "deliberate failure control")
		print("surge_policy checks=", checks, " failures=", failures)
		quit(3)
		return
	var state := Policy.State.new()
	# Recovery/immunity needs 10 m and 0.5 s before any attempt can qualify.
	for i in range(31):
		var warm := sample("", 0, 0.0)
		warm["phase"] = Drift.Phase.GRIP
		warm["drift_sign"] = 0
		warm["slip_deg"] = 0.0
		state = Policy.evaluate(state, warm).state
	check(not state.suppressed, "recovery eligibility rearms")
	for i in range(35):
		state = Policy.evaluate(state, sample("sweeper.right", 1, 0.0)).state
	var decision := Policy.evaluate(state, sample("sweeper.right", 1, 9.0))
	var good_exit := sample("sweeper.right", 1, 9.0)
	good_exit["event"] = Drift.Event.STEERING_UNWIND_RECOVERY
	decision = Policy.evaluate(state, good_exit)
	check(bool(decision.grant), "qualifying drift grants exactly once")
	check(state.qualifying_time >= 0.5 and decision.state.grounded_time >= 0.6, "timing thresholds")
	var denied := Policy.evaluate(decision.state, good_exit)
	check(not bool(denied.grant), "same exit cannot stack")
	# Untagged straight weave never grants.
	var straight := Policy.State.new()
	straight.suppressed = false
	for i in range(40):
		straight = Policy.evaluate(straight, sample("", 0, float(i))).state
	check(not straight.granted_turns.size(), "straight weave grants zero")
	# Matching signed slip is required.
	var mismatch := Policy.State.new()
	mismatch.suppressed = false
	var wrong := sample("hairpin.left", 1, 0.0)
	wrong["drift_sign"] = -1
	wrong["slip_deg"] = -25.0
	for i in range(40):
		mismatch = Policy.evaluate(mismatch, wrong).state
	check(not mismatch.granted_turns.size(), "mismatched sign grants zero")
	# Insufficient heading change and insufficient speed deny.
	for bad_name in ["heading", "speed"]:
		var bad_state := Policy.State.new()
		bad_state.suppressed = false
		for i in range(31):
			var bad := sample("hairpin.right", 1, 0.0 if bad_name == "heading" else float(i), 11.9 if bad_name == "speed" else 20.0)
			bad_state = Policy.evaluate(bad_state, bad).state
		var exit_sample := sample("hairpin.right", 1, 0.0 if bad_name == "heading" else 9.0, 11.9 if bad_name == "speed" else 20.0)
		exit_sample["event"] = Drift.Event.STEERING_UNWIND_RECOVERY
		var bad_exit := Policy.evaluate(bad_state, exit_sample)
		check(not bad_exit.grant, "negative " + bad_name)
	# Contact cancels the attempt.
	var contact_state := Policy.State.new()
	contact_state.suppressed = false
	contact_state = Policy.evaluate(contact_state, sample("contact.right", 1, 0.0)).state
	var contact_sample := sample("contact.right", 1, 1.0)
	contact_sample["contact"] = true
	contact_state = Policy.evaluate(contact_state, contact_sample).state
	check(contact_state.suppressed and not contact_state.attempt_active, "contact cancels and suppresses")
	# Digital steering is bounded and focus clears it.
	var controls := Controls.new()
	var command := controls.sample(0.0, 1.0, 0.0, 1.0, false, 1.0, false, true)
	check(command.steer == 1.0 and command.handbrake == 1.0, "handbrake separate and steering bounded")
	controls.clear_lifecycle_state()
	command = controls.sample(0.0, 1.0, 0.0, 0.0, false, 1.0 / 60.0)
	check(command.steer == 0.0, "focus edge clears steering")
	var recipe = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/sparrow.json"))
	var mapper = load("res://src/data/handling_recipe_mapper.gd")
	var mapped = mapper.map_handling(recipe)
	check(mapped.ok, "selected recipe maps")
	if mapped.ok:
		var tuning = load("res://src/race/race_recipe_tuning.gd").from_handling(mapped.handling)
		check(tuning != null and tuning.is_valid(), "complete normal mapper produces valid motor tuning")
		check(is_equal_approx(tuning.lateral_accel_drift_m_s2, mapped.handling.lateral_accel_drift_m_s2), "drift friction field retained")
	check(not Controls.new().sample(INF, 0.0, 0.0, 0.0, false, 1.0 / 60.0), "nonfinite live input rejected")
	_rearm_after_contact(contact_state)
	_route_witness_and_seam()
	_ramp_completion_and_stock_ceiling()
	print("surge_policy checks=", checks, " failures=", failures)
	quit(1 if failures else 0)



func _rearm_after_contact(state: Policy.State) -> void:
	var next := state
	for i in range(31):
		var clean := sample("contact.right", 1, 0.0)
		clean["slip_deg"] = 0.0
		next = Policy.evaluate(next, clean).state
	for i in range(35):
		next = Policy.evaluate(next, sample("contact.right", 1, 0.0)).state
	var exit := sample("contact.right", 1, 9.0)
	exit["event"] = Drift.Event.STEERING_UNWIND_RECOVERY
	check(bool(Policy.evaluate(next, exit).grant), "eligible driver can rearm in the same turn after clean travel")


func _route_witness_and_seam() -> void:
	for scenario in ["heading seam", "invalid travel", "invalid turn sign"]:
		var next := Policy.State.new()
		next.suppressed = false
		var sign_value := 2 if scenario == "invalid turn sign" else 1
		var first_heading := 176.0 if scenario == "heading seam" else 0.0
		for i in range(35):
			var observed := sample("bounded", sign_value, first_heading)
			observed["slip_deg"] = 25.0
			next = Policy.evaluate(next, observed).state
		var last := sample("bounded", sign_value, -174.0 if scenario == "heading seam" else 10.0)
		last["slip_deg"] = 25.0
		last["valid_travel"] = scenario != "invalid travel"
		last["event"] = Drift.Event.STEERING_UNWIND_RECOVERY
		check(bool(Policy.evaluate(next, last).grant) == (scenario == "heading seam"), scenario)


func _ramp_completion_and_stock_ceiling() -> void:
	var lab := Lab.new()
	check(lab.apply_selected_car("car.sparrow"), "actual Practice method applies selected car")
	if lab.tuning != null:
		check(is_equal_approx(lab.tuning.surge_speed_cap_m_s, 212.0 / 3.6), "actual Practice surge cap uses declared stock top speed")
	lab.state = CarState.new()
	lab._surge_policy.active = true
	lab._surge_policy.cooldown = 2.0
	var proposal := Drift.Proposal.new()
	for i in range(32):
		lab._advance_surge(proposal)
	check(not lab._surge_policy.active and not lab._surge_active, "completed ramp releases active policy")
	lab.free()
