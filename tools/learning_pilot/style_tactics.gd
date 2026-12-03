extends SceneTree
## Supplemental tactical instrumentation using the committed lab's scenarios and labels.
## This is not a replacement for learning_eval_lab validation.
const Lab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const Policy := preload("res://src/learning/roadstormer_policy.gd")

## A signed gap is ego distance minus opponent distance. A realized pass is
## its continuous per-tick crossing from nonpositive to positive. Telemetry is
## the committed simulation record, not a decision-boundary reconstruction.
class TacticalMetrics:
	extends RefCounted
	const PRESSURE_DISTANCE_M := 25.0
	const MAX_CONTINUOUS_STEP_M := 25.0
	var previous: Dictionary = {}
	var realized_passes := 0
	var pressure_ticks := 0
	var defensive_pressure_ticks := 0
	var samples := 0

	func observe_tick(p_tick: Dictionary, p_ego_id: String) -> Array[String]:
		var cars: Variant = p_tick.get("cars", {})
		if not (cars is Dictionary) or not (cars as Dictionary).has(p_ego_id):
			return ["telemetry_tick_missing_cars"]
		samples += 1
		var snapshots: Dictionary = {}
		var continuous: Dictionary = {}
		for raw_id in cars:
			var id := str(raw_id)
			var car: Variant = cars[id]
			if not (car is Dictionary):
				return ["telemetry_car_invalid:%s" % id]
			var current := _valid_snapshot(car, id)
			if current.is_empty():
				continue
			snapshots[id] = current
			continuous[id] = true
			if previous.has(id):
				var delta := float(current["distance_m"]) - float(previous[id]["distance_m"])
				continuous[id] = delta >= 0.0 and delta <= MAX_CONTINUOUS_STEP_M
		var forward := false
		var behind := false
		if snapshots.has(p_ego_id):
			for id in snapshots:
				if id == p_ego_id:
					continue
				var new_gap := float(snapshots[p_ego_id]["distance_m"]) - float(snapshots[id]["distance_m"])
				if absf(new_gap) <= PRESSURE_DISTANCE_M:
					if new_gap <= 0.0:
						forward = true
					else:
						behind = true
				if bool(continuous[p_ego_id]) and bool(continuous[id]) \
						and previous.has(id) and previous.has(p_ego_id):
					var old_gap := float(previous[p_ego_id]["distance_m"]) - float(previous[id]["distance_m"])
					if old_gap <= 0.0 and new_gap > 0.0:
						realized_passes += 1
		for id in previous.keys():
			if not snapshots.has(id):
				previous.erase(id)
		for id in snapshots:
			previous[id] = snapshots[id]
		if forward:
			pressure_ticks += 1
		if behind:
			defensive_pressure_ticks += 1
		return []

	## Recovery-count changes drop the old and current snapshots, so the recovery
	## tick is excluded and the following tick cannot form a false crossing.
	func _valid_snapshot(p_car: Dictionary, p_id: String) -> Dictionary:
		var distance: Variant = p_car.get("distance_m", NAN)
		var recovery: Variant = p_car.get("recovery_count", NAN)
		var speed: Variant = p_car.get("speed_m_s", NAN)
		if not _finite_number(distance) or not _finite_number(recovery) or not _finite_number(speed):
			return {}
		if float(recovery) < 0.0:
			return {}
		if previous.has(p_id) and float(previous[p_id]["recovery_count"]) != float(recovery):
			previous.erase(p_id)
			return {}
		return {"distance_m": float(distance), "recovery_count": float(recovery), "speed_m_s": float(speed)}

	static func _finite_number(p_value: Variant) -> bool:
		return (p_value is int or p_value is float) and is_finite(float(p_value))

	static func validate(p_counters: Dictionary) -> Array[String]:
		var errors: Array[String] = []
		for key in ["realized_passes", "pressure_ticks", "defensive_pressure_ticks", "pass_attempts",
				"commit_decisions", "commit_runs", "cutback_commands", "route_local_proximity_ticks",
				"safety_interventions", "samples", "decisions", "opponents"]:
			var value: Variant = p_counters.get(key, NAN)
			if not _finite_number(value) or float(value) < 0.0 or value != floor(float(value)):
				errors.append("tactical_counter_invalid:%s" % key)
		if p_counters.get("pressure_ticks", 0) > p_counters.get("samples", 0) \
				or p_counters.get("defensive_pressure_ticks", 0) > p_counters.get("samples", 0):
			errors.append("tactical_counter_invalid:pressure_exceeds_samples")
		if p_counters.get("commit_runs", 0) * 3 > p_counters.get("commit_decisions", 0):
			errors.append("tactical_counter_invalid:commit_runs_exceed_decisions")
		if p_counters.get("realized_passes", 0) > p_counters.get("samples", 0) * p_counters.get("opponents", 0):
			errors.append("tactical_counter_invalid:passes_exceed_transitions")
		for key in ["pass_attempts", "commit_decisions", "cutback_commands", "safety_interventions"]:
			if p_counters.get(key, 0) > p_counters.get("decisions", 0):
				errors.append("tactical_counter_invalid:%s_exceed_decisions" % key)
		return errors


## Evaluation-only equivalent of the generated style overlay. The inherited
## product validator runs before either style feature is replaced; inference then
## reuses the unmodified RoadstormerPolicy implementation.
class StyledPolicy:
	extends Policy
	var style_name := ""
	var actor_sha256 := ""
	var card_sha256 := ""
	var style_inputs: Array = []
	var last_inference_features: Array = []

	func load_style(p_actor_path: String, p_card_path: String, p_expected_style: String) -> String:
		last_error = ""
		style_name = ""
		actor_sha256 = ""
		card_sha256 = ""
		style_inputs = []
		last_inference_features = []
		if p_expected_style not in ["surge", "switch"]:
			return _style_error("style_card_invalid", "unsupported evaluation style")
		var file := FileAccess.open(p_card_path, FileAccess.READ)
		if file == null:
			return _style_error("style_card_missing", p_card_path)
		var card: Variant = JSON.parse_string(file.get_as_text())
		file.close()
		if not (card is Dictionary):
			return _style_error("style_card_invalid", "model card must be an object")
		if str(card.get("style", "")) != p_expected_style:
			return _style_error("style_card_mismatch", "model card style does not match policy")
		var observed_hash := FileAccess.get_sha256(p_actor_path)
		if observed_hash.is_empty() or observed_hash != str(card.get("model_sha256", "")):
			return _style_error("style_card_mismatch", "model card actor hash does not match actor file")
		var values: Variant = card.get("style_inputs", [])
		if not (values is Array) or values.size() != 2:
			return _style_error("style_card_invalid", "style_inputs must contain two values")
		for value in values:
			if not _finite_style_number(value):
				return _style_error("style_card_invalid", "style_inputs must be finite")
		var expected := [1.0, 0.0] if p_expected_style == "surge" else [0.0, 1.0]
		if float(values[0]) != expected[0] or float(values[1]) != expected[1]:
			return _style_error("style_card_mismatch", "style_inputs do not match the named style")
		var error := load_from_file(p_actor_path)
		if not error.is_empty():
			return error
		style_name = p_expected_style
		actor_sha256 = observed_hash
		card_sha256 = FileAccess.get_sha256(p_card_path)
		style_inputs = values.duplicate()
		return ""

	func predict(observation: Variant, context: Dictionary = {}) -> DriverCommand:
		last_error = ""
		last_inference_features = []
		if style_name.is_empty():
			return _refuse("style_not_loaded", "load and validate a style card before prediction")
		var validation_error := Policy.validate_observation(observation)
		if not validation_error.is_empty():
			return _refuse("invalid_observation", validation_error)
		var styled: Dictionary = observation.duplicate(true)
		styled["style"] = style_name
		var features: Array = styled["feature_vector"]
		features[60] = float(style_inputs[0])
		features[61] = float(style_inputs[1])
		last_inference_features = features.duplicate()
		return super.predict(styled)

	func _style_error(p_code: String, p_detail: String) -> String:
		last_error = "%s: %s" % [p_code, p_detail]
		return last_error

	static func _finite_style_number(p_value: Variant) -> bool:
		return (p_value is int or p_value is float) and is_finite(float(p_value))


## Recovery rows are event-level evidence. Counters alone cannot be audited or
## recomputed into route bins after a batch is summarized.
class RecoveryEventLedger:
	extends RefCounted
	const FIELDS := ["episode_id", "participant_id", "recovery_count", "tick",
		"lap_index", "station_m", "route_bin"]
	var rows: Array[Dictionary] = []

	static func _finite_number(p_value: Variant) -> bool:
		return (p_value is int or p_value is float) and is_finite(float(p_value))

	func observe_ticks(p_episode_id: String, p_participant_id: String, p_ticks: Array) -> Array[String]:
		var errors: Array[String] = []
		var previous := -1
		for raw_tick in p_ticks:
			if not (raw_tick is Dictionary):
				errors.append("recovery_tick_invalid")
				continue
			var tick: Dictionary = raw_tick
			var cars: Variant = tick.get("cars", {})
			if not (cars is Dictionary) or not (cars as Dictionary).has(p_participant_id):
				errors.append("recovery_participant_missing")
				previous = -1
				continue
			var car: Variant = (cars as Dictionary)[p_participant_id]
			if not (car is Dictionary):
				errors.append("recovery_participant_invalid")
				previous = -1
				continue
			var count_value: Variant = car.get("recovery_count", NAN)
			if not _finite_number(count_value) or float(count_value) < 0.0 or count_value != floor(float(count_value)):
				errors.append("recovery_count_invalid")
				previous = -1
				continue
			var count := int(count_value)
			if previous < 0 and count > 0:
				errors.append("recovery_baseline_missing")
			if previous >= 0 and count < previous:
				errors.append("recovery_count_regression")
			if previous >= 0 and count > previous:
				for recovery_index in range(previous + 1, count + 1):
					var station: Variant = car.get("station_m", NAN)
					if not _finite_number(station) or float(station) < 0.0:
						errors.append("recovery_station_invalid")
						continue
					var lap_value: Variant = car.get("lap_index", -1)
					var tick_value: Variant = tick.get("tick", -1)
					if not _finite_number(lap_value) or int(lap_value) < 0:
						errors.append("recovery_lap_invalid")
						continue
					if not _finite_number(tick_value) or int(tick_value) < 0:
						errors.append("recovery_tick_index_invalid")
						continue
					var row := {"episode_id": p_episode_id, "participant_id": p_participant_id,
						"recovery_count": recovery_index, "tick": int(tick_value),
						"lap_index": int(lap_value), "station_m": float(station),
						"route_bin": int(floor(float(station) / 100.0))}
					errors.append_array(validate_row(row))
					if errors.is_empty():
						rows.append(row)
			previous = count
		return errors

	static func validate_row(p_row: Dictionary) -> Array[String]:
		var errors: Array[String] = []
		if p_row.size() != FIELDS.size():
				errors.append("recovery_row_fields_invalid")
		for field in FIELDS:
			if not p_row.has(field):
				errors.append("recovery_row_missing:" + field)
		for field in ["episode_id", "participant_id"]:
			if p_row.has(field) and str(p_row[field]).is_empty():
				errors.append("recovery_row_empty:" + field)
		for field in ["recovery_count", "tick", "lap_index", "route_bin"]:
			if p_row.has(field) and (not _finite_number(p_row[field]) or int(p_row[field]) < 0):
				errors.append("recovery_row_integer_invalid:" + field)
		if p_row.has("station_m") and (not _finite_number(p_row["station_m"]) or float(p_row["station_m"]) < 0.0):
			errors.append("recovery_row_station_invalid")
		if p_row.has("station_m") and p_row.has("route_bin") and _finite_number(p_row["station_m"]):
			if int(p_row["route_bin"]) != int(floor(float(p_row["station_m"]) / 100.0)):
				errors.append("recovery_route_bin_mismatch")
		return errors

	static func cluster_rows(p_rows: Array, p_course_revision: String, p_difficulty: String) -> Dictionary:
		var clusters := {}
		for raw_row in p_rows:
			if not (raw_row is Dictionary):
				continue
			var row: Dictionary = raw_row
			var key := "%s|%s|%d" % [p_course_revision, p_difficulty, int(row.get("route_bin", -1))]
			if not clusters.has(key):
				clusters[key] = {"course_revision": p_course_revision, "difficulty": p_difficulty,
					"route_bin": int(row.get("route_bin", -1)), "recovery_count": 0, "event_rows": []}
			clusters[key]["recovery_count"] += 1
			clusters[key]["event_rows"].append(row.duplicate(true))
		return clusters

	static func cluster_refusals(p_rows: Array, p_course_revision: String, p_difficulty: String, p_learned_batch: bool) -> Array[String]:
		if not p_learned_batch:
			return []
		var errors: Array[String] = []
		var clusters := cluster_rows(p_rows, p_course_revision, p_difficulty)
		for key in clusters:
			var cluster: Dictionary = clusters[key]
			if int(cluster["recovery_count"]) >= 3:
				errors.append("recovery_cluster_hard_refusal:%s" % key)
		return errors


## Wilson score interval for a binomial proportion. A zero denominator is
## represented explicitly rather than as a misleading 0% estimate.
static func wilson_95(p_numerator: int, p_denominator: int) -> Dictionary:
	if p_denominator <= 0 or p_numerator < 0 or p_numerator > p_denominator:
		return {"numerator": p_numerator, "denominator": p_denominator,
			"estimate": null, "lower": null, "upper": null}
	var z := 1.959963984540054
	var n := float(p_denominator)
	var p := float(p_numerator) / n
	var z2 := z * z
	var center := (p + z2 / (2.0 * n)) / (1.0 + z2 / n)
	var half := z * sqrt(p * (1.0 - p) / n + z2 / (4.0 * n * n)) / (1.0 + z2 / n)
	return {"numerator": p_numerator, "denominator": p_denominator, "estimate": p,
		"lower": maxf(0.0, center - half), "upper": minf(1.0, center + half)}


var failures: Array[String] = []


func _init() -> void:
	var seed_args := OS.get_cmdline_user_args()
	if seed_args.has("--self-test"):
		_finish(_self_tests())
		return
	if seed_args.has("--failure-probe"):
		_finish(_failure_probe())
		return
	var loaded := Lab.load_heldout()
	if not bool(loaded.get("ok", false)):
		_finish({"ok": false, "error": str(loaded)})
		return
	var actors := {"surge": "res://tools/learning_pilot/artifacts/styles/surge/actor.json",
		"switch": "res://tools/learning_pilot/artifacts/styles/switch/actor.json"}
	var cards := {"surge": "res://tools/learning_pilot/artifacts/styles/surge/model_card.json",
		"switch": "res://tools/learning_pilot/artifacts/styles/switch/model_card.json"}
	var rows: Array = []
	var selected := PackedStringArray()
	for index in range(seed_args.size()):
		if seed_args[index] == "--seeds" and index + 1 < seed_args.size():
			selected = str(seed_args[index + 1]).split(",", false)
	for policy_name in ["classic", "surge", "switch"]:
		var policy: RoadstormerPolicy
		if policy_name != "classic":
			var styled_policy := StyledPolicy.new()
			var error := styled_policy.load_style(actors[policy_name], cards[policy_name], policy_name)
			if not error.is_empty():
				_finish({"ok": false, "error": error})
				return
			policy = styled_policy
		var scenarios: Dictionary = loaded["scenarios"]
		for id in scenarios:
			if not selected.is_empty() and not selected.has(str(scenarios[id].seed)):
				continue
			var row := _episode(scenarios[id], policy_name, policy)
			rows.append(row)
			if not bool(row.get("ok", false)):
				failures.append("%s: %s" % [id, row.get("error", "failed")])
	if rows.is_empty():
		failures.append("no held-out rows selected")
	if selected.is_empty() and rows.size() != 243:
		failures.append("expected 243 held-out rows, got %d" % rows.size())
	_finish({"ok": failures.is_empty(), "row_count": rows.size(), "heldout_sha256": loaded["sha256"],
		"definitions": {
			"realized_passes": "committed per-tick ego-minus-opponent signed distance gap crossing from <=0 to >0; excludes recovery, wrap, nonfinite and distance steps outside [0,25] m",
			"pass_attempts": "decision with nearest opponent 0-25 m ahead and |lateral separation| <=2.5 m and signed steering toward that opponent of at least 0.15",
			"commit_decisions": "decision with |steer| >=0.35 and throttle >=0.7",
			"commit_runs": "maximal runs of at least three consecutive commit_decisions",
			"pressure_seconds": "committed ticks with an opponent 0-25 m ahead, regardless of closing speed",
			"defensive_pressure_seconds": "committed ticks with an opponent 0-25 m behind (ego-minus-opponent signed gap in (0,25]), regardless of closing speed",
			"cutback_commands": "steering-sign reversal with nearest opponent within 25 m",
			"safety_interventions": "executed non-null Classic commands with planner refusal_label other than none; null commands remain refusals",
			"style_inputs": "Surge [1,0] and Switch [0,1], applied to duplicated observation features 60/61 after product validation; card style, one-hot values and actor SHA-256 must match",
			"contacts": "route_local_proximity_ticks, not a Jolt collision count"},
		"rows": rows, "failures": failures})


func _self_tests() -> Dictionary:
	var checks: Array = []
	var genuine := TacticalMetrics.new()
	genuine.observe_tick(_metric_tick(100.0, 102.0), "ego")
	genuine.observe_tick(_metric_tick(102.2, 102.1), "ego")
	_expect(checks, "genuine_per_tick_pass", genuine.realized_passes, 1)

	var recovery := TacticalMetrics.new()
	recovery.observe_tick(_metric_tick(100.0, 102.0), "ego")
	recovery.observe_tick(_metric_tick(100.0, 99.0, 0, 1), "ego")
	_expect(checks, "recovery_teleport_not_pass", recovery.realized_passes, 0)
	_expect(checks, "recovery_teleport_not_pressure", recovery.pressure_ticks + recovery.defensive_pressure_ticks, 1)

	var wrap := TacticalMetrics.new()
	wrap.observe_tick(_metric_tick(100.0, 102.0), "ego")
	wrap.observe_tick(_metric_tick(1.0, 0.5), "ego")
	_expect(checks, "lap_or_finish_wrap_not_pass", wrap.realized_passes, 0)

	var pressure := TacticalMetrics.new()
	pressure.observe_tick(_metric_tick(100.0, 104.0, 0, 0, 96.0), "ego")
	_expect(checks, "forward_pressure", pressure.pressure_ticks, 1)
	_expect(checks, "behind_pressure", pressure.defensive_pressure_ticks, 1)

	var discontinuous := TacticalMetrics.new()
	discontinuous.observe_tick(_metric_tick(100.0, 102.0), "ego")
	discontinuous.observe_tick(_metric_tick(150.0, 152.0), "ego")
	_expect(checks, "discontinuous_teleport_not_pass", discontinuous.realized_passes, 0)

	var nonfinite := TacticalMetrics.new()
	nonfinite.observe_tick(_metric_tick(100.0, 102.0), "ego")
	nonfinite.observe_tick(_metric_tick(NAN, 101.0), "ego")
	_expect(checks, "nonfinite_state_not_pass", nonfinite.realized_passes, 0)

	var emergency := Planner.PlanResult.new()
	emergency.command = DriverCommand.create(0.0, 0.0, 0.0, 0.0)
	emergency.refusal_label = "emergency_stop"
	var accepted := _classic_plan_command(emergency)
	_expect(checks, "executable_emergency_stop_accepted", int(bool(accepted.get("ok", false))), 1)
	_expect(checks, "executable_emergency_stop_counted", int(bool(accepted.get("safety_intervention", false))), 1)
	var invalid := Planner.PlanResult.new()
	invalid.refusal_label = "invalid_output"
	var rejected := _classic_plan_command(invalid)
	_expect(checks, "null_classic_command_refused", int(bool(rejected.get("ok", false))), 0)

	var observation := _first_observation()
	for style in ["surge", "switch"]:
		var styled := StyledPolicy.new()
		var style_error := styled.load_style(
			"res://tools/learning_pilot/artifacts/styles/%s/actor.json" % style,
			"res://tools/learning_pilot/artifacts/styles/%s/model_card.json" % style, style)
		var style_command := styled.predict(observation) if style_error.is_empty() else null
		_expect(checks, "%s_card_and_actor_accepted" % style, int(style_error.is_empty()), 1)
		_expect(checks, "%s_style_reaches_inference" % style, int(style_command != null), 1)
		var expected := [1.0, 0.0] if style == "surge" else [0.0, 1.0]
		_expect(checks, "%s_one_hot_inputs" % style,
			int(styled.last_inference_features.size() == 64
				and float(styled.last_inference_features[60]) == expected[0]
				and float(styled.last_inference_features[61]) == expected[1]), 1)
	var missing := StyledPolicy.new()
	var missing_error := missing.load_style(
		"res://tools/learning_pilot/artifacts/styles/surge/actor.json",
		"res://tools/learning_pilot/artifacts/styles/surge/missing-model-card.json", "surge")
	_expect(checks, "missing_style_card_refused", int(not missing_error.is_empty()), 1)
	var mismatched := StyledPolicy.new()
	var mismatch_error := mismatched.load_style(
		"res://tools/learning_pilot/artifacts/styles/switch/actor.json",
		"res://tools/learning_pilot/artifacts/styles/surge/model_card.json", "surge")
	_expect(checks, "mismatched_style_card_refused", int(not mismatch_error.is_empty()), 1)

	var broken := _valid_counters()
	broken["realized_passes"] = -1
	_expect(checks, "negative_counter_refused", TacticalMetrics.validate(broken).size(), 1)
	broken = _valid_counters()
	broken["pressure_ticks"] = 3
	_expect(checks, "impossible_pressure_refused", TacticalMetrics.validate(broken).size(), 1)
	var passed := 0
	for check in checks:
		if bool(check.get("pass", false)):
			passed += 1
	return {"schema": "roadstorm.style_tactics.self_test.v1", "pass": passed == checks.size(),
		"passed": passed, "total": checks.size(), "checks": checks}


func _failure_probe() -> Dictionary:
	var refused := 0
	for key in ["realized_passes", "pressure_ticks", "defensive_pressure_ticks", "pass_attempts",
			"commit_decisions", "commit_runs", "cutback_commands", "route_local_proximity_ticks",
			"safety_interventions"]:
		var broken := _valid_counters()
		broken[key] = -1
		if not TacticalMetrics.validate(broken).is_empty():
			refused += 1
	return {"schema": "roadstorm.style_tactics.failure_probe.v1", "pass": refused == 9,
		"negative_counters_refused": refused, "expected_exit_code": 74, "exit_code": 74}


func _first_observation() -> Dictionary:
	var file := FileAccess.open(Lab.EVALUATION_PATH, FileAccess.READ)
	if file == null:
		return {}
	while not file.eof_reached():
		var line := file.get_line()
		if line.is_empty():
			continue
		var record: Variant = JSON.parse_string(line)
		file.close()
		if record is Dictionary and record.get("observation") is Dictionary:
			return record["observation"]
		return {}
	file.close()
	return {}


func _valid_counters() -> Dictionary:
	return {"realized_passes": 0, "pressure_ticks": 1, "defensive_pressure_ticks": 0,
		"pass_attempts": 0, "commit_decisions": 3, "commit_runs": 1,
		"cutback_commands": 0, "route_local_proximity_ticks": 0, "safety_interventions": 0,
		"samples": 2, "decisions": 3, "opponents": 1}


func _metric_tick(p_ego: float, p_opponent: float, p_ego_recovery: int = 0,
		p_opponent_recovery: int = 0, p_third: float = NAN) -> Dictionary:
	var cars := {"ego": _metric_car(p_ego, p_ego_recovery),
		"opponent": _metric_car(p_opponent, p_opponent_recovery)}
	if is_finite(p_third):
		cars["third"] = _metric_car(p_third, 0)
	return {"cars": cars}


func _metric_car(p_distance: float, p_recovery: int) -> Dictionary:
	return {"distance_m": p_distance, "recovery_count": p_recovery, "speed_m_s": 20.0}


func _expect(p_checks: Array, p_name: String, p_actual: int, p_expected: int) -> void:
	p_checks.append({"name": p_name, "actual": p_actual, "expected": p_expected,
		"pass": p_actual == p_expected})


## A non-null Classic emergency command is an executable safety intervention,
## not an evaluator refusal. Only a null command is rejected here.
static func _classic_plan_command(p_plan: Planner.PlanResult) -> Dictionary:
	if p_plan.command == null:
		return {"ok": false, "error": "%s: %s" % [p_plan.refusal_label, p_plan.refusal_detail]}
	return {"ok": true, "command": p_plan.command,
		"safety_intervention": p_plan.refusal_label != "none",
		"label": p_plan.refusal_label, "detail": p_plan.refusal_detail}


func _episode(scenario: Lab.Scenario, policy_name: String, policy: RoadstormerPolicy) -> Dictionary:
	var made := Lab.make_scenario_bridge(scenario)
	if not bool(made.get("ok", false)):
		return {"ok": false, "error": str(made)}
	var bridge: RaceTrainingBridge = made["bridge"]
	var planner := Planner.new()
	var personality := Planner.Personality.BALANCED
	match scenario.personality:
		"cautious": personality = Planner.Personality.CAUTIOUS
		"assertive": personality = Planner.Personality.ASSERTIVE
	var top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)
	var decisions := 0
	var min_ahead_gap := INF
	var initial_ahead_gap := INF
	var metrics := TacticalMetrics.new()
	var attempts := 0
	var commits := 0
	var commit_runs := 0
	var run_length := 0
	var cutbacks := 0
	var safety_interventions := 0
	var last_safety_intervention := ""
	var last_steer := 0.0
	var speed_sum := 0.0
	var samples := 0
	while not bridge.terminal and decisions < Lab.FULL_EPISODE_DECISION_GUARD:
		if bridge.simulation.state.participant(bridge.training_id).status == RaceState.ParticipantStatus.FINISHED:
			break
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
		var nearest_ahead := INF
		var nearest_lateral := INF
		for id in bridge.simulation.cars:
			if id == bridge.training_id:
				continue
			var other: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
			var gap := other.distance_m - runtime.distance_m
			if gap >= 0.0:
				min_ahead_gap = minf(min_ahead_gap, gap)
				if decisions == 0:
					initial_ahead_gap = minf(initial_ahead_gap, gap)
			if gap >= 0.0 and gap < nearest_ahead:
				nearest_ahead = gap
				nearest_lateral = other.lateral_m - runtime.lateral_m
		var observation: Dictionary = bridge.observation()
		var command: DriverCommand
		if policy_name == "classic":
			var context := {"road_width_m": float(observation["raw_inputs"]["14"]), "car_width_m": 1.8,
				"top_speed_m_s": top_speed, "usable_half_width_m": float(observation["raw_inputs"]["14"]) * 0.5}
			var plan := planner.plan(Planner.ClassicObservation.from_record(observation, context), personality)
			var accepted := _classic_plan_command(plan)
			if not bool(accepted.get("ok", false)):
				return {"ok": false, "error": str(accepted.get("error", "Classic command refused"))}
			command = accepted["command"]
			if bool(accepted.get("safety_intervention", false)):
				safety_interventions += 1
				last_safety_intervention = "%s: %s" % [accepted["label"], accepted["detail"]]
		else:
			# Evaluation-only overlay applies the model card's fixed style inputs.
			command = policy.predict(observation)
			if command == null:
				return {"ok": false, "error": policy.last_error}
		if nearest_ahead <= 25.0 and absf(nearest_lateral) <= 2.5 and command.steer * nearest_lateral < 0.0 and absf(command.steer) >= 0.15:
			attempts += 1
		if nearest_ahead <= 25.0 and last_steer * command.steer < -0.0001:
			cutbacks += 1
		last_steer = command.steer
		if absf(command.steer) >= 0.35 and command.throttle >= 0.7:
			commits += 1
			run_length += 1
		else:
			if run_length >= 3:
				commit_runs += 1
			run_length = 0
		var telemetry_start := bridge.simulation.telemetry.size()
		var result := bridge.step(Lab.command_to_action(command))
		if not bool(result.get("ok", false)):
			return {"ok": false, "error": str(result)}
		decisions += 1
		for tick in bridge.simulation.telemetry.slice(telemetry_start):
			var metric_errors := metrics.observe_tick(tick, bridge.training_id)
			if not metric_errors.is_empty():
				return {"ok": false, "error": metric_errors[0]}
			var tick_ego := float(tick["cars"][bridge.training_id]["distance_m"])
			speed_sum += float(tick["cars"][bridge.training_id]["speed_m_s"])
			samples += 1
	if run_length >= 3:
		commit_runs += 1
	var participant := bridge.simulation.state.participant(bridge.training_id)
	var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var counters := {"realized_passes": metrics.realized_passes, "samples": metrics.samples,
		"pressure_ticks": metrics.pressure_ticks, "defensive_pressure_ticks": metrics.defensive_pressure_ticks,
		"pass_attempts": attempts, "commit_decisions": commits, "commit_runs": commit_runs,
		"cutback_commands": cutbacks, "route_local_proximity_ticks": runtime.proximity_ticks,
		"safety_interventions": safety_interventions,
		"decisions": decisions, "opponents": bridge.simulation.cars.size() - 1}
	var counter_errors := TacticalMetrics.validate(counters)
	if not counter_errors.is_empty():
		return {"ok": false, "error": counter_errors[0]}
	var styled_policy := policy as StyledPolicy
	var style_actor_hash := ""
	var style_card_hash := ""
	if styled_policy != null:
		style_actor_hash = styled_policy.actor_sha256
		style_card_hash = styled_policy.card_sha256
	return {"ok": true, "policy": policy_name, "scenario": scenario.id, "seed": scenario.seed,
		"family": scenario.family, "difficulty": scenario.difficulty, "personality": scenario.personality,
		"participant_finished": participant.status == RaceState.ParticipantStatus.FINISHED,
		"style_actor_sha256": style_actor_hash, "style_card_sha256": style_card_hash,
		"decisions": decisions, "consumed_seconds": bridge.simulation._logical_ticks() / 60.0,
		"realized_passes": metrics.realized_passes, "pass_attempts": attempts, "commit_decisions": commits,
		"commit_runs": commit_runs, "cutback_commands": cutbacks,
		"safety_interventions": safety_interventions, "last_safety_intervention": last_safety_intervention,
		"pressure_seconds": metrics.pressure_ticks / 60.0,
		"defensive_pressure_seconds": metrics.defensive_pressure_ticks / 60.0,
		"telemetry_ticks": metrics.samples, "route_local_proximity_ticks": runtime.proximity_ticks,
		"initial_ahead_gap_m": initial_ahead_gap, "min_ahead_gap_m": min_ahead_gap,
		"contact_channel": "route_local_proximity_only_not_jolt_collision_count",
		"mean_speed_m_s": speed_sum / float(maxi(samples, 1)),
		"mean_top_speed_fraction": speed_sum / float(maxi(samples, 1)) / top_speed}


func _finish(document: Dictionary) -> void:
	print("STYLE_TACTICS " + JSON.stringify(document))
	var passed := bool(document.get("pass", document.get("ok", false)))
	quit(int(document.get("exit_code", 0 if passed else 1)))
