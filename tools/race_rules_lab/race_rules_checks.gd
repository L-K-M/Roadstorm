class_name RaceRulesLabChecks
extends RefCounted
## Focused checks for the bounded M4.4 race-rules slice. The fixtures are
## original lab data. These checks exercise wrong-way detection, stuck
## detection, shortcut protection and respawn immunity against a committed
## CourseProgress gate/anchor model and a committed RaceState phase/progress
## input. They do not integrate a scene, physics, contacts, the seeded race
## harness or DriveLab, and they do not claim M4.4 acceptance.

const RaceRules := preload("res://src/race/race_rules.gd")
const RaceState := preload("res://src/race/race_state.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RoadTransportFrame := preload("res://src/course/road_transport_frame.gd")
const CarState := preload("res://src/simulation/car_state.gd")

const TICK_RATE_HZ := 60.0
const DT_S := 1.0 / TICK_RATE_HZ
const STRAIGHT_LENGTH_M := 200.0
const SAMPLE_SPACING_M := 10.0
const ROAD_WIDTH_M := 12.0
const ANCHOR_SPACING_M := 25.0
const GATE_STATIONS := [0.0, 50.0, 100.0, 150.0, 200.0]


class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)

	func equal(actual: Variant, expected: Variant, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append("%s (got %s expected %s)" % [message, str(actual), str(expected)])

	func close(actual: float, expected: float, tolerance: float, message: String) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.9f expected %.9f tol %.9f)" % [message, actual, expected, tolerance]
			)

	func accepts_rules(result: Dictionary, message: String) -> RaceRules:
		checks += 1
		if not bool(result.get("ok", false)):
			failures.append(
				"%s: expected acceptance, got %s (%s)" % [
					message,
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
			return null
		checks += 1
		if not (result.get("rules", null) is RaceRules):
			failures.append(message + ": acceptance returned no RaceRules")
			return null
		return result["rules"]

	func refuses(
		result: Dictionary,
		expected_code: int,
		message: String,
		expected_substring: String = ""
	) -> void:
		checks += 1
		if bool(result.get("ok", true)):
			failures.append(message + ": expected a refusal, got ok")
			return
		checks += 1
		if result.get("rules", null) != null:
			failures.append(message + ": refusal returned a partial rules object")
		checks += 1
		if int(result.get("code", -1)) != expected_code:
			failures.append(
				"%s: expected code %s, got %s (%s)" % [
					message,
					RaceRules.refusal_name(expected_code),
					str(result.get("code_name", "missing")),
					str(result.get("error", "")),
				]
			)
		checks += 1
		if str(result.get("error", "")).strip_edges().is_empty():
			failures.append(message + ": refusal carried no readable error")
		checks += 1
		if typeof(result.get("diagnostic", null)) != TYPE_DICTIONARY:
			failures.append(message + ": refusal carried no structured diagnostic")
		if not expected_substring.is_empty():
			checks += 1
			if not str(result.get("error", "")).contains(expected_substring):
				failures.append(
					"%s: diagnostic %s does not mention %s" % [
						message,
						str(result.get("error", "")),
						expected_substring,
					]
				)

	func result() -> Dictionary:
		return {
			"case": name,
			"pass": failures.is_empty(),
			"checks": checks,
			"checks_failed": failures.size(),
			"failures": failures.duplicate(),
			"measurements": measurements.duplicate(),
		}


var cases_run := 0
var total_checks := 0
var total_failures := 0
var case_results: Array[Dictionary] = []


func run_all() -> Dictionary:
	for call in [
		Callable(self, "_case_wrong_way_sustained"),
		Callable(self, "_case_wrong_way_controls"),
		Callable(self, "_case_stuck_detection"),
		Callable(self, "_case_stuck_grid_and_airborne_controls"),
		Callable(self, "_case_legal_gate_sequence_control"),
		Callable(self, "_case_skipped_gate_shortcut"),
		Callable(self, "_case_off_corridor_reentry"),
		Callable(self, "_case_progress_jump_shortcut"),
		Callable(self, "_case_respawn_immunity_decay"),
		Callable(self, "_case_respawn_clears_shortcut"),
		Callable(self, "_case_configurable_thresholds"),
		Callable(self, "_case_determinism_replay"),
		Callable(self, "_case_malformed_inputs_and_refusals"),
		Callable(self, "_case_course_progress_integration"),
	]:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"RACE_RULES_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.race_rules_lab.summary.v1",
		"pass": total_failures == 0,
		"cases": cases_run,
		"cases_passed": cases_run - _failed_case_count(),
		"checks": total_checks,
		"checks_failed": total_failures,
		"case_results": case_results.duplicate(),
	}


func _failed_case_count() -> int:
	var failed := 0
	for result in case_results:
		if not bool(result["pass"]):
			failed += 1
	return failed


# --- Cases -------------------------------------------------------------------


func _case_wrong_way_sustained() -> Dictionary:
	var c := Case.new()
	c.name = "wrong_way_sustained"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "default rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()

	# Cross gates 1 and 2 legally first, so the reverse excursion below stays
	# between required gates and is not itself a shortcut.
	var steps := [
		{
			"progress_m": 100.0,
			"gate_indices": [1, 2],
			"speed_m_s": 10.0,
			"heading_rad": 0.0,
		},
	]
	for index in range(4):
		steps.append(
			{
				"progress_m": 95.0 - 5.0 * float(index),
				"lateral_m": 0.0,
				"speed_m_s": 5.0,
				"heading_rad": PI,
			}
		)
	var decisions := drive(c, rules, state, "a", steps, "wrong-way")
	c.equal(decisions.size(), 5, "wrong-way produces five decisions")
	if decisions.is_empty():
		return c.result()
	c.equal(decisions[0]["wrong_way"], false, "setup tick has no progress history")
	c.equal(decisions[1]["wrong_way"], true, "wrong-way activates after 5 m of reverse travel")
	c.equal(decisions[4]["wrong_way"], true, "wrong-way stays active while reversing")
	c.close(decisions[4]["wrong_way_distance_m"], 20.0, 1.0e-6, "wrong-way distance accumulates")
	c.close(decisions[4]["wrong_way_time_s"], 4.0 * DT_S, 1.0e-6, "wrong-way evidence time")
	c.close(decisions[4]["progress_delta_m"], -5.0, 1.0e-6, "wrong-way progress delta is negative")
	c.equal(decisions[4]["shortcut"], false, "reverse travel is not a shortcut")
	c.measurements["wrong_way_distance_m"] = decisions[4]["wrong_way_distance_m"]
	return c.result()


func _case_wrong_way_controls() -> Dictionary:
	var c := Case.new()
	c.name = "wrong_way_controls"
	var course := make_course()

	# Stationary but facing backwards: no motion, so no wrong-way warning.
	var stationary_rules := c.accepts_rules(
		RaceRules.build(course, {}), "stationary control rules build"
	)
	var stationary_state := make_race_state(course, ["a"], race_options())
	stationary_state.begin_countdown()
	var stationary_steps := []
	for _index in range(5):
		stationary_steps.append(
			{"progress_m": 100.0, "lateral_m": 0.0, "speed_m_s": 0.0, "heading_rad": PI}
		)
	var stationary := drive(c, stationary_rules, stationary_state, "a", stationary_steps, "stationary")
	c.equal(stationary.size(), 5, "stationary control produces five decisions")
	if not stationary.is_empty():
		c.equal(stationary[4]["wrong_way"], false, "stationary backwards car is not wrong-way")

	# Lateral travel: moving across the route, not against it.
	var lateral_rules := c.accepts_rules(
		RaceRules.build(course, {}), "lateral control rules build"
	)
	var lateral_state := make_race_state(course, ["a"], race_options())
	lateral_state.begin_countdown()
	var lateral_steps := []
	for _index in range(5):
		lateral_steps.append(
			{"progress_m": 100.0, "lateral_m": 5.0, "speed_m_s": 5.0, "heading_rad": PI * 0.5}
		)
	var lateral := drive(c, lateral_rules, lateral_state, "a", lateral_steps, "lateral")
	c.equal(lateral.size(), 5, "lateral control produces five decisions")
	if not lateral.is_empty():
		c.equal(lateral[4]["wrong_way"], false, "lateral car is not wrong-way")

	# Facing backwards but making forward progress (a legal recovery): the
	# progress delta disproves sustained reverse travel.
	var recovery_rules := c.accepts_rules(
		RaceRules.build(course, {}), "recovery control rules build"
	)
	var recovery_state := make_race_state(course, ["a"], race_options())
	recovery_state.begin_countdown()
	var recovery_steps := []
	for index in range(4):
		recovery_steps.append(
			{
				"progress_m": 100.0 + 2.0 * float(index),
				"lateral_m": 0.0,
				"speed_m_s": 2.0,
				"heading_rad": PI,
			}
		)
	var recovery := drive(c, recovery_rules, recovery_state, "a", recovery_steps, "recovery")
	c.equal(recovery.size(), 4, "recovery control produces four decisions")
	if not recovery.is_empty():
		c.equal(recovery[3]["wrong_way"], false, "forward progress is not wrong-way")
	return c.result()


func _case_stuck_detection() -> Dictionary:
	var c := Case.new()
	c.name = "stuck_detection"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "stuck rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()

	var steps := []
	for _index in range(192):
		steps.append(
			{"progress_m": 100.0, "lateral_m": 0.0, "speed_m_s": 0.0, "heading_rad": 0.0}
		)
	var decisions := drive(c, rules, state, "a", steps, "stuck")
	c.equal(decisions.size(), 192, "stuck case produces 192 decisions")
	if decisions.size() < 192:
		return c.result()
	c.equal(decisions[178]["stuck"], false, "stuck is not flagged below the 3 s window")
	c.equal(decisions[179]["stuck"], true, "stuck flags at the 3 s window")
	c.equal(decisions[191]["stuck"], true, "stuck stays flagged while stationary")
	c.close(decisions[191]["stuck_time_s"], 192.0 * DT_S, 1.0e-6, "stuck time accumulates")
	c.measurements["stuck_time_s"] = decisions[191]["stuck_time_s"]

	# A shorter stationary window is a control, not a stuck car.
	var control_rules := c.accepts_rules(RaceRules.build(course, {}), "stuck control rules build")
	var control_state := make_race_state(course, ["a"], race_options())
	control_state.begin_countdown()
	var control_steps := []
	for _index in range(170):
		control_steps.append(
			{"progress_m": 100.0, "lateral_m": 0.0, "speed_m_s": 0.0, "heading_rad": 0.0}
		)
	var control := drive(c, control_rules, control_state, "a", control_steps, "stuck control")
	c.equal(control.size(), 170, "stuck control produces 170 decisions")
	if not control.is_empty():
		c.equal(control[169]["stuck"], false, "a 2.83 s stationary window is not stuck")
	return c.result()


func _case_stuck_grid_and_airborne_controls() -> Dictionary:
	var c := Case.new()
	c.name = "stuck_grid_and_airborne_controls"
	var course := make_course()

	# Deliberately stationary on the grid before GO is excluded.
	var grid_rules := c.accepts_rules(RaceRules.build(course, {}), "grid rules build")
	var grid_state := make_race_state(course, ["a"], race_options())
	c.equal(grid_state.phase_name, "grid", "grid control starts on the grid")
	var grid_steps := []
	for _index in range(5):
		grid_steps.append(
			{"progress_m": 0.0, "lateral_m": 0.0, "speed_m_s": 0.0, "heading_rad": 0.0}
		)
	var grid := drive_without_race_ticks(
		c, grid_rules, grid_state, "a", grid_steps, "grid stationary"
	)
	c.equal(grid.size(), 5, "grid control produces five decisions")
	if not grid.is_empty():
		c.equal(grid[4]["stuck"], false, "stationary grid car is not stuck")

	# Countdown is still pre-GO.
	var countdown_rules := c.accepts_rules(RaceRules.build(course, {}), "countdown rules build")
	var countdown_state := make_race_state(
		course, ["a"], {RaceState.OPTION_COUNTDOWN_SECONDS: 3.0}
	)
	countdown_state.begin_countdown()
	c.equal(countdown_state.phase_name, "countdown", "countdown control enters countdown")
	var countdown_steps := []
	for _index in range(5):
		countdown_steps.append(
			{"progress_m": 0.0, "lateral_m": 0.0, "speed_m_s": 0.0, "heading_rad": 0.0}
		)
	var countdown := drive_without_race_ticks(
		c, countdown_rules, countdown_state, "a", countdown_steps, "countdown stationary"
	)
	c.equal(countdown.size(), 5, "countdown control produces five decisions")
	if not countdown.is_empty():
		c.equal(countdown[4]["stuck"], false, "stationary countdown car is not stuck")

	# Airborne is excluded even while running.
	var airborne_rules := c.accepts_rules(RaceRules.build(course, {}), "airborne rules build")
	var airborne_state := make_race_state(course, ["a"], race_options())
	airborne_state.begin_countdown()
	var airborne_steps := []
	for _index in range(200):
		airborne_steps.append(
			{
				"progress_m": 100.0,
				"lateral_m": 0.0,
				"speed_m_s": 0.0,
				"heading_rad": 0.0,
				"grounded": false,
			}
		)
	var airborne := drive(c, airborne_rules, airborne_state, "a", airborne_steps, "airborne")
	c.equal(airborne.size(), 200, "airborne control produces 200 decisions")
	if not airborne.is_empty():
		c.equal(airborne[199]["stuck"], false, "airborne car is not stuck")
		c.equal(airborne[199]["grounded"], false, "airborne decision records the committed flag")
	return c.result()


func _case_legal_gate_sequence_control() -> Dictionary:
	var c := Case.new()
	c.name = "legal_gate_sequence_control"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "legal sequence rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()

	# Two metres per tick at 60 Hz is 120 m/s, so every tick stays below the
	# 10 m jump threshold while the gates are crossed in order.
	var steps := []
	for index in range(1, 101):
		var progress := 2.0 * float(index)
		var gates: Array = []
		if progress == 50.0:
			gates = [1]
		elif progress == 100.0:
			gates = [2]
		elif progress == 150.0:
			gates = [3]
		elif progress == 200.0:
			gates = [4]
		steps.append(
			{
				"progress_m": progress,
				"gate_indices": gates,
				"speed_m_s": 120.0,
				"heading_rad": 0.0,
			}
		)
	var decisions := drive(c, rules, state, "a", steps, "legal sequence")
	c.equal(decisions.size(), 100, "legal sequence produces 100 decisions")
	for index in range(decisions.size()):
		c.equal(decisions[index]["shortcut"], false, "legal tick %d has no shortcut" % index)
		c.equal(decisions[index]["shortcut_reason"], "", "legal tick %d has no reason" % index)
		c.equal(decisions[index]["shortcut_penalty"], "none", "legal tick %d has no penalty" % index)
		c.equal(decisions[index]["wrong_way"], false, "legal tick %d has no wrong-way" % index)
		c.equal(decisions[index]["stuck"], false, "legal tick %d has no stuck" % index)
		c.equal(decisions[index]["on_corridor"], true, "legal tick %d is on corridor" % index)
	c.equal(state.participant("a").status, RaceState.ParticipantStatus.FINISHED, "legal sequence finishes")
	return c.result()


func _case_skipped_gate_shortcut() -> Dictionary:
	var c := Case.new()
	c.name = "skipped_gate_shortcut"
	var course := make_course()

	# A jump past gate 1 at 50 m without accepting it is a reset refusal.
	var rules := c.accepts_rules(RaceRules.build(course, {}), "skipped gate rules build")
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()
	var steps := [
		{"progress_m": 120.0, "speed_m_s": 20.0, "heading_rad": 0.0},
		{"progress_m": 120.0, "speed_m_s": 20.0, "heading_rad": 0.0},
	]
	var decisions := drive(c, rules, state, "a", steps, "skipped gate")
	c.equal(decisions.size(), 2, "skipped gate produces two decisions")
	if decisions.is_empty():
		return c.result()
	c.equal(decisions[0]["shortcut"], true, "skipped gate is detected")
	c.equal(decisions[0]["shortcut_reason"], "missed_gate", "skipped gate reason is missed_gate")
	c.equal(decisions[0]["shortcut_penalty"], "reset", "skipped gate penalty is reset")
	c.equal(decisions[0]["shortcut_refused"], true, "skipped gate latches a refusal")
	c.check(decisions[0]["reset_anchor_index"] >= 0, "skipped gate names a reset anchor")
	c.check(
		float(decisions[0]["reset_anchor_station_s"]) < 50.0,
		"skipped gate resets behind the missed gate"
	)
	c.equal(decisions[1]["shortcut_refused"], true, "skipped gate refusal persists")
	c.equal(decisions[1]["shortcut_reason"], "missed_gate", "persisted reason is stable")
	c.measurements["reset_anchor_station_s"] = decisions[0]["reset_anchor_station_s"]

	# 15 m past the gate is a warning, not a refusal.
	var warning_rules := c.accepts_rules(RaceRules.build(course, {}), "warning rules build")
	var warning_state := make_race_state(course, ["a"], race_options())
	warning_state.begin_countdown()
	var warning := drive(
		c,
		warning_rules,
		warning_state,
		"a",
		[{"progress_m": 65.0, "speed_m_s": 20.0, "heading_rad": 0.0}],
		"warning ladder"
	)
	c.equal(warning.size(), 1, "warning case produces one decision")
	if not warning.is_empty():
		c.equal(warning[0]["shortcut"], true, "warning ladder detects the missed gate")
		c.equal(warning[0]["shortcut_penalty"], "warning", "15 m overshoot is a warning")
		c.equal(warning[0]["shortcut_refused"], false, "a warning does not latch a refusal")

	# Within the gate tolerance there is no detection.
	var tolerance_rules := c.accepts_rules(RaceRules.build(course, {}), "tolerance rules build")
	var tolerance_state := make_race_state(course, ["a"], race_options())
	tolerance_state.begin_countdown()
	var tolerance := drive(
		c,
		tolerance_rules,
		tolerance_state,
		"a",
		[{"progress_m": 50.2, "speed_m_s": 20.0, "heading_rad": 0.0}],
		"tolerance"
	)
	c.equal(tolerance.size(), 1, "tolerance case produces one decision")
	if not tolerance.is_empty():
		c.equal(tolerance[0]["shortcut"], false, "0.2 m overshoot is within tolerance")

	# A warning-level 15 m overshoot held for more than two seconds is a reset
	# even though it never reaches the 30 m warning-to-reset distance.
	var timed_rules := c.accepts_rules(RaceRules.build(course, {}), "timed rules build")
	var timed_state := make_race_state(course, ["a"], race_options())
	timed_state.begin_countdown()
	var timed_steps := []
	for _index in range(130):
		timed_steps.append({"progress_m": 65.0, "speed_m_s": 0.0, "heading_rad": 0.0})
	var timed := drive(c, timed_rules, timed_state, "a", timed_steps, "timed overshoot")
	c.equal(timed.size(), 130, "timed overshoot produces 130 decisions")
	if timed.size() >= 130:
		c.equal(timed[100]["shortcut_penalty"], "warning", "timed overshoot is still a warning")
		c.equal(timed[129]["shortcut_penalty"], "reset", "timed overshoot resets after two seconds")
		c.equal(timed[129]["shortcut_refused"], true, "timed reset latches a refusal")
	return c.result()


func _case_off_corridor_reentry() -> Dictionary:
	var c := Case.new()
	c.name = "off_corridor_reentry"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "off-corridor rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()

	# Five metres per tick keeps every tick below the 10 m jump threshold.
	var steps := [
		{"progress_m": 50.0, "gate_indices": [1], "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 55.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 60.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 65.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 70.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 75.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 80.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 85.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 90.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 95.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{
			"progress_m": 100.0,
			"gate_indices": [2],
			"lateral_m": 0.0,
			"speed_m_s": 10.0,
			"heading_rad": 0.0,
		},
	]
	var decisions := drive(c, rules, state, "a", steps, "off-corridor")
	c.equal(decisions.size(), 11, "off-corridor produces eleven decisions")
	if decisions.size() < 11:
		return c.result()
	c.equal(decisions[2]["on_corridor"], true, "car is on corridor at 60 m")
	c.equal(decisions[4]["on_corridor"], false, "car leaves the corridor at 70 m")
	c.equal(decisions[9]["on_corridor"], false, "car stays off corridor at 95 m")
	c.equal(decisions[10]["on_corridor"], true, "car re-enters the corridor at 100 m")
	c.equal(decisions[10]["shortcut"], true, "re-entry ahead is a shortcut")
	c.equal(
		decisions[10]["shortcut_reason"],
		"off_corridor_reentry",
		"re-entry reason is off_corridor_reentry"
	)
	c.equal(decisions[10]["shortcut_penalty"], "reset", "re-entry penalty is reset")
	c.check(
		float(decisions[10]["reset_anchor_station_s"]) < 70.0,
		"re-entry resets behind the departure point"
	)
	for index in range(10):
		c.equal(decisions[index]["shortcut"], false, "no shortcut before re-entry tick %d" % index)

	# Re-entering one metre after leaving is not a gain.
	var legal_rules := c.accepts_rules(RaceRules.build(course, {}), "legal rejoin rules build")
	var legal_state := make_race_state(course, ["a"], race_options())
	legal_state.begin_countdown()
	var legal_steps := [
		{"progress_m": 50.0, "gate_indices": [1], "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 55.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 56.0, "lateral_m": 0.0, "speed_m_s": 10.0, "heading_rad": 0.0},
	]
	var legal := drive(c, legal_rules, legal_state, "a", legal_steps, "legal rejoin")
	c.equal(legal.size(), 3, "legal rejoin produces three decisions")
	if legal.size() >= 3:
		c.equal(legal[2]["shortcut"], false, "rejoining one metre later is not a shortcut")

	# Staying off the corridor for more than two seconds is a reset.
	var timeout_rules := c.accepts_rules(RaceRules.build(course, {}), "timeout rules build")
	var timeout_state := make_race_state(course, ["a"], race_options())
	timeout_state.begin_countdown()
	var timeout_steps := [
		{"progress_m": 50.0, "gate_indices": [1], "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 55.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 60.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 65.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 70.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
	]
	for _index in range(130):
		timeout_steps.append(
			{"progress_m": 70.0, "lateral_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0}
		)
	var timeout := drive(c, timeout_rules, timeout_state, "a", timeout_steps, "off-corridor timeout")
	c.equal(timeout.size(), 135, "timeout case produces 135 decisions")
	if timeout.size() >= 135:
		c.equal(timeout[100]["shortcut"], false, "off-corridor timeout has not fired at 1.6 s")
		c.equal(timeout[134]["shortcut"], true, "off-corridor timeout is detected")
		c.equal(
			timeout[134]["shortcut_reason"],
			"off_corridor_timeout",
			"timeout reason is off_corridor_timeout"
		)
		c.equal(timeout[134]["shortcut_penalty"], "reset", "timeout penalty is reset")
	return c.result()


func _case_progress_jump_shortcut() -> Dictionary:
	var c := Case.new()
	c.name = "progress_jump_shortcut"
	var course := make_course()
	var rules := c.accepts_rules(
		RaceRules.build(course, {RaceRules.OPTION_SHORTCUT_MAX_JUMP_M: 10.0}),
		"progress-jump rules build"
	)
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()
	var steps := [
		{"progress_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 10.5, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 35.0, "speed_m_s": 10.0, "heading_rad": 0.0},
	]
	var decisions := drive(c, rules, state, "a", steps, "progress jump")
	c.equal(decisions.size(), 3, "progress jump produces three decisions")
	if decisions.size() < 3:
		return c.result()
	c.equal(decisions[1]["shortcut"], false, "a legal half-metre tick is not a shortcut")
	c.equal(decisions[2]["shortcut"], true, "a 24.5 m jump is a shortcut")
	c.equal(decisions[2]["shortcut_reason"], "progress_jump", "jump reason is progress_jump")
	c.equal(decisions[2]["shortcut_penalty"], "reset", "jump penalty is reset")
	c.equal(decisions[2]["shortcut_refused"], true, "jump latches a refusal")
	c.close(
		decisions[2]["progress_delta_m"],
		24.5,
		1.0e-6,
		"jump progress delta is reported"
	)
	return c.result()


func _case_respawn_immunity_decay() -> Dictionary:
	var c := Case.new()
	c.name = "respawn_immunity_decay"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "immunity rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()

	var respawn_result := rules.note_respawn("a")
	c.check(bool(respawn_result.get("ok", false)), "note_respawn succeeds")
	c.close(rules.immunity_remaining_s("a"), 1.5, 1.0e-9, "respawn grants 1.5 s of immunity")
	c.check(rules.is_immune("a"), "respawn makes the car immune")

	var steps := []
	for _index in range(90):
		steps.append(
			{"progress_m": 100.0, "speed_m_s": 10.0, "heading_rad": 0.0}
		)
	var decisions := drive(c, rules, state, "a", steps, "immunity decay")
	c.equal(decisions.size(), 90, "immunity decay produces 90 decisions")
	if decisions.size() < 90:
		return c.result()
	c.equal(decisions[88]["immune"], true, "immunity is active with one tick remaining")
	c.close(
		decisions[88]["immunity_s"],
		1.5 - 89.0 * DT_S,
		1.0e-6,
		"immunity decays by exactly one tick duration"
	)
	c.equal(decisions[89]["immune"], false, "immunity expires after 1.5 s")
	c.close(decisions[89]["immunity_s"], 0.0, 1.0e-9, "expired immunity is clamped to zero")
	c.check(not rules.is_immune("a"), "is_immune agrees after expiry")
	c.measurements["immunity_s"] = decisions[88]["immunity_s"]

	# A per-tick respawn flag refreshes the timer without writing CarState.
	var refreshed := drive(
		c,
		rules,
		state,
		"a",
		[{"progress_m": 100.0, "speed_m_s": 10.0, "heading_rad": 0.0, "respawned": true}],
		"respawn flag"
	)
	c.equal(refreshed.size(), 1, "respawn flag produces one decision")
	if not refreshed.is_empty():
		c.equal(refreshed[0]["immune"], true, "respawn flag refreshes immunity")
		c.close(refreshed[0]["immunity_s"], 1.5, 1.0e-9, "respawned immunity is full")
	return c.result()


func _case_respawn_clears_shortcut() -> Dictionary:
	var c := Case.new()
	c.name = "respawn_clears_shortcut"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "respawn shortcut rules build")
	if rules == null:
		return c.result()
	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()
	var steps := [
		{"progress_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 35.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 10.0, "speed_m_s": 0.0, "heading_rad": 0.0, "respawned": true},
	]
	var decisions := drive(c, rules, state, "a", steps, "respawn clears shortcut")
	c.equal(decisions.size(), 3, "respawn shortcut case produces three decisions")
	if decisions.size() < 3:
		return c.result()
	c.equal(decisions[1]["shortcut_refused"], true, "shortcut is latched before respawn")
	c.equal(decisions[2]["shortcut"], false, "respawn clears the latched refusal")
	c.equal(decisions[2]["shortcut_reason"], "", "respawn clears the reason")
	c.equal(decisions[2]["immune"], true, "respawn grants immunity with the clear")

	rules.reset()
	c.check(rules.decision_for("a") == null, "reset clears derived decision state")
	c.equal(rules.immunity_remaining_s("a"), 0.0, "reset clears derived immunity state")
	return c.result()


func _case_configurable_thresholds() -> Dictionary:
	var c := Case.new()
	c.name = "configurable_thresholds"
	var course := make_course()

	# A high wrong-way distance threshold suppresses a short reverse excursion.
	var wrong_way_rules := c.accepts_rules(
		RaceRules.build(
			course,
			{
				RaceRules.OPTION_WRONG_WAY_DISTANCE_M: 100.0,
				RaceRules.OPTION_WRONG_WAY_TIME_S: 10.0,
			}
		),
		"high wrong-way threshold rules build"
	)
	var wrong_way_state := make_race_state(course, ["a"], race_options())
	wrong_way_state.begin_countdown()
	var wrong_way_steps := []
	for index in range(4):
		wrong_way_steps.append(
			{
				"progress_m": 100.0 - 5.0 * float(index),
				"speed_m_s": 5.0,
				"heading_rad": PI,
			}
		)
	var wrong_way := drive(c, wrong_way_rules, wrong_way_state, "a", wrong_way_steps, "high threshold")
	c.equal(wrong_way.size(), 4, "high wrong-way threshold produces four decisions")
	if not wrong_way.is_empty():
		c.equal(wrong_way[3]["wrong_way"], false, "15 m is below a 100 m threshold")

	# A low stuck time threshold flags sooner.
	var stuck_rules := c.accepts_rules(
		RaceRules.build(course, {RaceRules.OPTION_STUCK_TIME_S: 0.5}),
		"low stuck threshold rules build"
	)
	var stuck_state := make_race_state(course, ["a"], race_options())
	stuck_state.begin_countdown()
	var stuck_steps := []
	for _index in range(40):
		stuck_steps.append(
			{"progress_m": 100.0, "speed_m_s": 0.0, "heading_rad": 0.0}
		)
	var stuck := drive(c, stuck_rules, stuck_state, "a", stuck_steps, "low stuck threshold")
	c.equal(stuck.size(), 40, "low stuck threshold produces 40 decisions")
	if stuck.size() >= 40:
		c.equal(stuck[28]["stuck"], false, "0.5 s threshold is not met at 0.483 s")
		c.equal(stuck[29]["stuck"], true, "0.5 s threshold flags at 0.5 s")

	# A low jump threshold catches a smaller teleport.
	var jump_rules := c.accepts_rules(
		RaceRules.build(course, {RaceRules.OPTION_SHORTCUT_MAX_JUMP_M: 1.0}),
		"low jump threshold rules build"
	)
	var jump_state := make_race_state(course, ["a"], race_options())
	jump_state.begin_countdown()
	var jump_steps := [
		{"progress_m": 10.0, "speed_m_s": 10.0, "heading_rad": 0.0},
		{"progress_m": 12.0, "speed_m_s": 10.0, "heading_rad": 0.0},
	]
	var jump := drive(c, jump_rules, jump_state, "a", jump_steps, "low jump threshold")
	c.equal(jump.size(), 2, "low jump threshold produces two decisions")
	if jump.size() >= 2:
		c.equal(jump[1]["shortcut_reason"], "progress_jump", "a 2 m jump trips a 1 m threshold")
	return c.result()


func _case_determinism_replay() -> Dictionary:
	var c := Case.new()
	c.name = "determinism_replay"
	var course := make_course()
	var options := {}
	var first_rules := c.accepts_rules(
		RaceRules.build(course, options), "determinism first rules build"
	)
	var second_rules := c.accepts_rules(
		RaceRules.build(course, options), "determinism second rules build"
	)
	if first_rules == null or second_rules == null:
		return c.result()
	var first_state := make_race_state(course, ["a"], race_options())
	var second_state := make_race_state(course, ["a"], race_options())
	first_state.begin_countdown()
	second_state.begin_countdown()

	var steps := [
		{"progress_m": 100.0, "speed_m_s": 5.0, "heading_rad": PI},
		{"progress_m": 95.0, "speed_m_s": 5.0, "heading_rad": PI},
		{"progress_m": 90.0, "speed_m_s": 0.0, "heading_rad": PI},
		{"progress_m": 120.0, "speed_m_s": 20.0, "heading_rad": 0.0},
		{"progress_m": 10.0, "speed_m_s": 0.0, "heading_rad": 0.0, "respawned": true},
	]
	var first := drive(c, first_rules, first_state, "a", steps, "determinism first")
	var second := drive(c, second_rules, second_state, "a", steps, "determinism second")
	c.equal(first.size(), steps.size(), "determinism first run produces every decision")
	c.equal(second.size(), steps.size(), "determinism second run produces every decision")
	c.equal(
		JSON.stringify(first),
		JSON.stringify(second),
		"identical input sequences produce identical decision records"
	)
	return c.result()


func _case_malformed_inputs_and_refusals() -> Dictionary:
	var c := Case.new()
	c.name = "malformed_inputs_and_refusals"
	var course := make_course()

	c.refuses(RaceRules.build(null, {}), RaceRules.Refusal.BAD_COURSE, "null course is refused")
	c.refuses(RaceRules.build({}, {}), RaceRules.Refusal.BAD_COURSE, "empty course is refused")
	c.refuses(
		RaceRules.build(course, {"bogus_option": 1.0}),
		RaceRules.Refusal.BAD_OPTIONS,
		"unknown option is refused"
	)
	c.refuses(
		RaceRules.build(course, {RaceRules.OPTION_STUCK_TIME_S: -1.0}),
		RaceRules.Refusal.BAD_OPTIONS,
		"negative stuck time is refused"
	)
	c.refuses(
		RaceRules.build(course, {RaceRules.OPTION_WRONG_WAY_HEADING_COS_THRESHOLD: 2.0}),
		RaceRules.Refusal.BAD_OPTIONS,
		"out-of-range heading threshold is refused"
	)

	var rules := c.accepts_rules(RaceRules.build(course, {}), "refusal-control rules build")
	if rules == null:
		return c.result()
	c.refuses(rules.advance_tick(null, {}), RaceRules.Refusal.BAD_RACE, "null race is refused")
	c.refuses(
		rules.advance_tick({"phase": "bogus"}, {}),
		RaceRules.Refusal.BAD_RACE,
		"unknown phase is refused"
	)
	var empty := rules.advance_tick({"phase": "running"}, {})
	c.check(bool(empty.get("ok", false)), "an empty car set is accepted")
	c.equal(
		(empty.get("decision_dicts", {}) as Dictionary).size(),
		0,
		"an empty car set produces no decisions"
	)

	var car := make_car(Vector2.ZERO, Vector2.ZERO, 0.0, true)
	c.refuses(
		rules.advance_tick({"phase": "running"}, {"a": car}),
		RaceRules.Refusal.BAD_TICK,
		"car without progress is refused"
	)
	var nonfinite := make_car(Vector2.ZERO, Vector2.ZERO, 0.0, true)
	nonfinite.velocity_m_s = Vector2(NAN, 0.0)
	c.refuses(
		rules.advance_tick({"phase": "running"}, {"a": nonfinite}),
		RaceRules.Refusal.BAD_CARS,
		"nonfinite car is refused"
	)

	var state := make_race_state(course, ["a"], race_options())
	state.begin_countdown()
	c.refuses(
		rules.advance_tick(
			state,
			{"b": {"car": car, "progress_m": 10.0, "next_gate_index": 1}}
		),
		RaceRules.Refusal.UNKNOWN_PARTICIPANT,
		"unknown roster participant is refused"
	)

	var bad_course := {
		"lap_length_m": 200.0,
		"gates": [
			{"station_s": 0.0, "role": "start"},
			{"station_s": 150.0, "role": "checkpoint"},
			{"station_s": 100.0, "role": "checkpoint"},
			{"station_s": 200.0, "role": "finish"},
		],
	}
	c.refuses(
		RaceRules.build(bad_course, {}),
		RaceRules.Refusal.BAD_COURSE,
		"unordered gates are refused"
	)
	var unknown_key_course := {
		"lap_length_m": 200.0,
		"gates": [{"station_s": 0.0}, {"station_s": 200.0}],
		"bogus": 1,
	}
	c.refuses(
		RaceRules.build(unknown_key_course, {}),
		RaceRules.Refusal.BAD_COURSE,
		"unknown course key is refused"
	)
	c.refuses(rules.note_respawn(""), RaceRules.Refusal.BAD_TICK, "empty respawn id is refused")
	c.refuses(
		rules.note_respawn("a", NAN),
		RaceRules.Refusal.BAD_TICK,
		"nonfinite respawn immunity is refused"
	)
	return c.result()


func _case_course_progress_integration() -> Dictionary:
	var c := Case.new()
	c.name = "course_progress_integration"
	var course := make_course()
	var rules := c.accepts_rules(RaceRules.build(course, {}), "integration rules build")
	if rules == null:
		return c.result()
	c.equal(rules.lap_length_m, STRAIGHT_LENGTH_M, "integration preserves lap length")
	c.equal(rules.gate_count, GATE_STATIONS.size(), "integration preserves the gate count")
	c.equal(rules.sample_count, 21, "integration preserves the progress samples")
	c.check(rules.reset_anchor_count > 0, "integration preserves reset anchors")
	c.equal(rules.closed, false, "integration preserves the open-course flag")

	var state := make_race_state(course, ["a", "b"], race_options())
	state.begin_countdown()
	var steps := []
	for index in range(1, 21):
		var progress := 5.0 * float(index)
		var gates: Array = []
		if progress == 50.0:
			gates = [1]
		elif progress == 100.0:
			gates = [2]
		steps.append(
			{
				"progress_m": progress,
				"gate_indices": gates,
				"speed_m_s": 10.0,
				"heading_rad": 0.0,
			}
		)
	var decisions := drive(c, rules, state, "a", steps, "integration drive")
	c.equal(decisions.size(), 20, "integration drive produces 20 decisions")
	for index in range(decisions.size()):
		c.equal(decisions[index]["shortcut"], false, "integration tick %d is legal" % index)
		c.close(
			decisions[index]["lateral_offset_m"],
			0.0,
			1.0e-6,
			"integration tick %d is on the centreline" % index
		)
	c.equal(
		state.participant("a").next_gate_index,
		3,
		"integration consumes the RaceState accepted-gate state"
	)

	# The documented dictionary race input and inline car record are accepted
	# and produce the same legal decision as the typed path.
	var dict_rules := c.accepts_rules(RaceRules.build(course, {}), "dictionary rules build")
	if dict_rules != null:
		var dict_race := {
			"phase": "running",
			"tick_index": 0,
			"participants": {
				"a": {
					"progress_m": 10.0,
					"lap_index": 0,
					"next_gate_index": 1,
					"crossed_gate_indices": [0],
				},
			},
		}
		var dict_car := {
			"position_m": Vector2(0.0, 10.0),
			"velocity_m_s": Vector2(0.0, 10.0),
			"heading_rad": 0.0,
			"grounded": true,
			"progress_m": 10.0,
			"lap_index": 0,
			"next_gate_index": 1,
			"crossed_gate_indices": [0],
		}
		var dict_result := dict_rules.advance_tick(dict_race, {"a": dict_car})
		c.check(bool(dict_result.get("ok", false)), "dictionary input is accepted")
		if bool(dict_result.get("ok", false)):
			var dict_decision: Dictionary = dict_result["decision_dicts"]["a"]
			c.equal(dict_decision["shortcut"], false, "dictionary input legal tick has no shortcut")
			c.equal(dict_decision["wrong_way"], false, "dictionary input legal tick has no wrong-way")
			c.close(
				dict_decision["lateral_offset_m"],
				0.0,
				1.0e-6,
				"dictionary input is on the centreline"
			)
	return c.result()


# --- Helpers -----------------------------------------------------------------


static func make_course() -> CourseProgress.Progress:
	var frames := []
	var count := int(STRAIGHT_LENGTH_M / SAMPLE_SPACING_M) + 1
	for index in range(count):
		var station := SAMPLE_SPACING_M * float(index)
		frames.append(
			{
				"index": index,
				"s": station,
				"position": Vector3(0.0, 0.0, -station),
				"forward": Vector3(0.0, 0.0, -1.0),
				"right": Vector3(1.0, 0.0, 0.0),
				"up": Vector3(0.0, 1.0, 0.0),
				"width_m": ROAD_WIDTH_M,
				"bank_deg": 0.0,
				"grade_dy_ds": 0.0,
				"section_id": "lab.race_rules.straight",
				"surface_id": "asphalt",
				"sample_role": "authored",
			}
		)
	var table := RoadTransportFrame.FrameTable.make(
		"lab.race_rules.straight",
		"0.1.0",
		SAMPLE_SPACING_M,
		STRAIGHT_LENGTH_M,
		{},
		frames,
		false
	)
	var result := CourseProgress.build_progress(
		table,
		{
			CourseProgress.OPTION_GATE_SPACING_M: 50.0,
			CourseProgress.OPTION_SECTOR_COUNT: 4,
			CourseProgress.OPTION_RESET_ANCHOR_SPACING_M: ANCHOR_SPACING_M,
			CourseProgress.OPTION_GRID_COLUMNS: 1,
			CourseProgress.OPTION_GRID_ROWS: 1,
			CourseProgress.OPTION_GRID_MAX_SLOTS: 1,
		}
	)
	assert(result.get("ok", false), "lab course builds: %s" % str(result.get("error", "")))
	return result["progress"]


static func race_options() -> Dictionary:
	return {
		RaceState.OPTION_LAPS: 1,
		RaceState.OPTION_COUNTDOWN_SECONDS: 0.0,
		RaceState.OPTION_SAFETY_CAP_SECONDS: null,
		RaceState.OPTION_FINISH_POLICY: "none",
	}


static func make_race_state(
	p_course: CourseProgress.Progress,
	p_ids: Array,
	p_options: Dictionary = {}
) -> RaceState:
	var roster := []
	for index in range(p_ids.size()):
		roster.append({"participant_id": str(p_ids[index]), "grid_slot": index})
	var options := race_options()
	for key in p_options:
		options[key] = p_options[key]
	var result := RaceState.build_state(p_course, roster, options)
	assert(result.get("ok", false), "lab race state builds: %s" % str(result.get("error", "")))
	return result["state"]


static func make_car(
	p_position: Vector2,
	p_velocity: Vector2,
	p_heading: float,
	p_grounded: bool = true
) -> CarState:
	var car := CarState.new()
	car.position_m = p_position
	car.velocity_m_s = p_velocity
	car.heading_rad = p_heading
	car.grounded = p_grounded
	return car


func drive(
	p_case: Case,
	p_rules: RaceRules,
	p_state: RaceState,
	p_id: String,
	p_steps: Array,
	p_message: String,
	p_dt: float = DT_S
) -> Array:
	var decisions: Array = []
	var index := 0
	for step in p_steps:
		var progress := float(step.get("progress_m", 0.0))
		var lateral := float(step.get("lateral_m", 0.0))
		var speed := float(step.get("speed_m_s", 0.0))
		var heading := float(step.get("heading_rad", 0.0))
		var grounded := bool(step.get("grounded", true))
		var gates: Array = step.get("gate_indices", [])
		var respawned := bool(step.get("respawned", false))
		var car := make_car(
			Vector2(lateral, progress),
			Vector2(sin(heading), cos(heading)) * speed,
			heading,
			grounded
		)
		var inputs := {p_id: {"progress_m": progress, "gate_indices": gates}}
		var race_result := p_state.advance_tick(inputs)
		p_case.check(
			race_result.get("ok", false),
			"%s: race tick %d advances" % [p_message, index]
		)
		var car_record: Dictionary = {p_id: car}
		if respawned:
			car_record = {p_id: {"car": car, "respawned": true}}
		var rules_result := p_rules.advance_tick(p_state, car_record, p_dt)
		p_case.check(
			rules_result.get("ok", false),
			"%s: rules tick %d advances" % [p_message, index]
		)
		if not rules_result.get("ok", false):
			return decisions
		decisions.append(rules_result["decision_dicts"][p_id])
		index += 1
	return decisions


func drive_without_race_ticks(
	p_case: Case,
	p_rules: RaceRules,
	p_state: RaceState,
	p_id: String,
	p_steps: Array,
	p_message: String,
	p_dt: float = DT_S
) -> Array:
	var decisions: Array = []
	var index := 0
	for step in p_steps:
		var progress := float(step.get("progress_m", 0.0))
		var lateral := float(step.get("lateral_m", 0.0))
		var speed := float(step.get("speed_m_s", 0.0))
		var heading := float(step.get("heading_rad", 0.0))
		var grounded := bool(step.get("grounded", true))
		var car := make_car(
			Vector2(lateral, progress),
			Vector2(sin(heading), cos(heading)) * speed,
			heading,
			grounded
		)
		var rules_result := p_rules.advance_tick(p_state, {p_id: car}, p_dt)
		p_case.check(
			rules_result.get("ok", false),
			"%s: rules tick %d advances" % [p_message, index]
		)
		if not rules_result.get("ok", false):
			return decisions
		decisions.append(rules_result["decision_dicts"][p_id])
		index += 1
	return decisions
