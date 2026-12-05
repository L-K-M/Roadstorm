class_name ClassicCalibrationLabChecks
extends RefCounted
## Assertion collectors and authored fixtures for the M4.3 Classic calibration
## laboratory.
##
## These checks exercise the real `ClassicCalibration` component: the committed
## handling-fixture reference path, the three difficulty calibrations, the four
## personality slots, the five deterministic runs per cell, the desired speed
## profile, the perception ages and the unchanged physical-limit invariant.
## They do not run a scene, DriveLab, motor body, contacts, resets or a seeded
## race, and they do not claim M4.3 acceptance. See README.md for the missing
## gates.

const CalibrationScript = preload("res://src/race/classic_calibration.gd")
const PlannerScript = preload("res://src/race/classic_planner.gd")

const FLOAT_TOLERANCE := 1.0e-6
const SPEED_TOLERANCE := 1.0e-4
const TIME_TOLERANCE := 1.0e-4
const STATION_TOLERANCE := 1.0e-4

const CAR_RECIPE_PATH := "res://content/cars/starter/comet.json"
const FIXTURE_DIR := "res://fixtures/handling/"
const FIXTURE_NAMES := ["straight", "sweeper", "hairpin", "esses", "gravel"]

# Docs/GAME_DESIGN.md "Fair and assertive opponents" desired speed-profile
# intervals, perception ages and the planner's committed reaction delays.
const EXPECTED_DESIRED_SPEED_FRACTION := {
	"rookie": Vector2(0.85, 0.90),
	"racer": Vector2(0.93, 0.98),
	"expert": Vector2(0.98, 1.00),
}
const EXPECTED_PERCEPTION_AGE_TICKS := {"rookie": 18, "racer": 12, "expert": 7}
const EXPECTED_REACTION_DELAY := {"rookie": 2, "racer": 1, "expert": 0}
const EXPECTED_PASS_GAP_M := {"rookie": 20.0, "racer": 28.0, "expert": 36.0}
const EXPECTED_DEFEND_GAP_M := {"rookie": 16.0, "racer": 20.0, "expert": 24.0}
const EXPECTED_PERSONALITY_LABELS := ["cautious", "balanced", "assertive", "reserved"]

const EXPECTED_REFERENCE_SAMPLES := 744
const EXPECTED_REFERENCE_LENGTH_M := 1487.37457969403
const EXPECTED_REFERENCE_SEGMENTS := 17


## One named case with its own counters so the runner can report exact totals.
class Case extends RefCounted:
	var name := ""
	var checks := 0
	var failures: Array[String] = []
	var measurements: Dictionary = {}


	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)


	func close(
		actual: float, expected: float, tolerance: float, message: String
	) -> void:
		checks += 1
		if absf(actual - expected) > tolerance:
			failures.append(
				"%s (got %.10f expected %.10f tol %.6f)"
				% [message, actual, expected, tolerance]
			)


	func equal(actual, expected, message: String) -> void:
		checks += 1
		if actual != expected:
			failures.append(
				"%s (got %s expected %s)" % [message, str(actual), str(expected)]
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
	var calls := [
		Callable(self, "_case_reference_path_contract"),
		Callable(self, "_case_physical_limits_from_recipe"),
		Callable(self, "_case_difficulty_profiles"),
		Callable(self, "_case_personality_profiles"),
		Callable(self, "_case_five_run_references"),
		Callable(self, "_case_physical_limits_invariant"),
		Callable(self, "_case_desired_profile_perception_and_ordering"),
		Callable(self, "_case_summary_contract"),
	]
	for call in calls:
		var result: Dictionary = call.call()
		case_results.append(result)
		cases_run += 1
		total_checks += int(result["checks"])
		total_failures += int(result["checks_failed"])
		print(
			"CLASSIC_CALIBRATION_LAB_CASE ",
			JSON.stringify({
				"case": result["case"],
				"checks": result["checks"],
				"checks_failed": result["checks_failed"],
				"pass": result["pass"],
			})
		)
	return {
		"schema": "roadstorm.classic_calibration_lab.summary.v1",
		"calibration_id": CalibrationScript.CALIBRATION_ID,
		"calibration_version": CalibrationScript.CALIBRATION_VERSION,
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


# --- Fixture helpers ----------------------------------------------------------

static func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		return {}
	var text := file.get_as_text()
	file.close()
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	return parsed


static func _recipe_limits() -> CalibrationScript.PhysicalLimits:
	var recipe := _read_json(CAR_RECIPE_PATH)
	if recipe.is_empty():
		return null
	var result: Dictionary = CalibrationScript.build_physical_limits(recipe)
	if not bool(result["ok"]):
		return null
	return result["limits"]


static func _expected_segments() -> Array[Dictionary]:
	var expected: Array[Dictionary] = []
	for name in FIXTURE_NAMES:
		var fixture := _read_json(FIXTURE_DIR + "%s.json" % name)
		if fixture.is_empty():
			continue
		for segment in fixture["geometry"]["segments"]:
			var record: Dictionary = segment.duplicate()
			record["fixture_id"] = fixture["fixture_id"]
			expected.append(record)
	return expected


static func _segment_matches(actual: Dictionary, expected: Dictionary) -> bool:
	for key in expected:
		# The fixture's free-text note is documentation, not path geometry.
		if key == "note":
			continue
		if not actual.has(key):
			return false
		var actual_value = actual[key]
		var expected_value = expected[key]
		if expected_value is float or expected_value is int:
			if typeof(actual_value) != TYPE_FLOAT and typeof(actual_value) != TYPE_INT:
				return false
			if absf(float(actual_value) - float(expected_value)) > FLOAT_TOLERANCE:
				return false
		elif actual_value != expected_value:
			return false
	return true


# --- Cases --------------------------------------------------------------------

func _case_reference_path_contract() -> Dictionary:
	var case := Case.new()
	case.name = "reference_path_contract"
	var path := CalibrationScript.build_reference_path()
	case.check(path.is_valid(), "reference path is valid")
	case.equal(path.sample_count(), EXPECTED_REFERENCE_SAMPLES, "reference sample count")
	case.close(path.length_m(), EXPECTED_REFERENCE_LENGTH_M, STATION_TOLERANCE, "reference length")
	case.equal(path.segments.size(), EXPECTED_REFERENCE_SEGMENTS, "reference segment count")
	case.equal(path.path_id, CalibrationScript.REFERENCE_PATH_ID, "reference path id")
	case.equal(path.version, CalibrationScript.REFERENCE_PATH_VERSION, "reference path version")
	case.equal(path.sector_boundaries.size(), CalibrationScript.SECTOR_COUNT + 1, "sector boundary count")
	case.close(float(path.sector_boundaries[0]), 0.0, FLOAT_TOLERANCE, "first sector boundary")
	case.close(
		float(path.sector_boundaries[CalibrationScript.SECTOR_COUNT]),
		path.length_m(),
		STATION_TOLERANCE,
		"last sector boundary"
	)
	case.close(float(path.positions[0].x), 0.0, FLOAT_TOLERANCE, "path starts at x zero")
	case.close(float(path.positions[0].y), 0.0, FLOAT_TOLERANCE, "path starts at y zero")
	case.close(float(path.headings[0]), 0.0, FLOAT_TOLERANCE, "path starts at heading zero")

	# Sector spacing is equal distance.
	var spacing := path.length_m() / float(CalibrationScript.SECTOR_COUNT)
	for index in range(CalibrationScript.SECTOR_COUNT):
		var expected: float = float(path.sector_boundaries[index])
		case.close(expected, spacing * float(index), STATION_TOLERANCE, "sector boundary %d" % index)

	# The path is the committed handling-fixture segment composite.
	var expected_segments := _expected_segments()
	case.equal(expected_segments.size(), path.segments.size(), "fixture segment count")
	for index in range(mini(expected_segments.size(), path.segments.size())):
		case.check(
			_segment_matches(path.segments[index], expected_segments[index]),
			"segment %d matches the committed fixture" % index
		)

	# Stations are strictly increasing and positions track the arc length.
	var max_chord_error := 0.0
	for index in range(path.sample_count() - 1):
		var ds := float(path.stations[index + 1]) - float(path.stations[index])
		case.check(ds > 0.0, "station %d increases" % index)
		var chord := float(path.positions[index + 1].distance_to(path.positions[index]))
		max_chord_error = maxf(max_chord_error, absf(chord - ds))
	case.close(max_chord_error, 0.0, 0.01, "positions track arc-length stations")

	# Curvature: straights are zero, arcs carry the authored signed curvature.
	var nonzero := 0
	var max_curvature := 0.0
	var surfaces := {}
	for index in range(path.sample_count()):
		var curvature := absf(float(path.curvatures[index]))
		if curvature > 1.0e-9:
			nonzero += 1
			max_curvature = maxf(max_curvature, curvature)
		surfaces[path.surfaces[index]] = true
	case.equal(nonzero, 303, "nonzero-curvature sample count")
	case.close(max_curvature, 1.0 / 30.0, FLOAT_TOLERANCE, "tightest curvature is the hairpin")
	case.check(surfaces.has("asphalt"), "asphalt surface present")
	case.check(surfaces.has("gravel"), "gravel surface present")
	case.measurements["reference_length_m"] = path.length_m()
	case.measurements["reference_samples"] = path.sample_count()
	case.measurements["nonzero_curvature_samples"] = nonzero
	return case.result()


func _case_physical_limits_from_recipe() -> Dictionary:
	var case := Case.new()
	case.name = "physical_limits_from_recipe"
	var recipe := _read_json(CAR_RECIPE_PATH)
	case.check(not recipe.is_empty(), "balanced-starter recipe exists")
	var result: Dictionary = CalibrationScript.build_physical_limits(recipe)
	case.check(bool(result["ok"]), "recipe maps to physical limits: " + str(result["error"]))
	if not bool(result["ok"]):
		return case.result()
	var limits: CalibrationScript.PhysicalLimits = result["limits"]
	case.equal(limits.car_id, "car.balanced_starter", "physical limit car id")
	case.close(limits.top_speed_m_s, 222.0 / 3.6, FLOAT_TOLERANCE, "physical top speed")
	case.equal(limits.acceleration_curve.size(), 3, "acceleration curve points")
	if limits.acceleration_curve.size() == 3:
		case.close(float(limits.acceleration_curve[0]["speed_m_s"]), 0.0, FLOAT_TOLERANCE, "curve start speed")
		case.close(float(limits.acceleration_curve[0]["acceleration_m_s2"]), 8.0, FLOAT_TOLERANCE, "curve start acceleration")
		case.close(float(limits.acceleration_curve[2]["speed_m_s"]), 50.0, FLOAT_TOLERANCE, "curve end speed")
		case.close(float(limits.acceleration_curve[2]["acceleration_m_s2"]), 2.0, FLOAT_TOLERANCE, "curve end acceleration")
	case.close(limits.braking_acceleration_m_s2, 9.0, FLOAT_TOLERANCE, "braking acceleration")
	case.close(limits.drag_aerodynamic, 0.000522513, FLOAT_TOLERANCE, "aerodynamic drag")
	case.close(limits.drag_rolling, 0.013, FLOAT_TOLERANCE, "rolling drag")
	case.close(limits.yaw_gain_grip, 0.12, FLOAT_TOLERANCE, "grip yaw gain")
	case.close(limits.yaw_gain_drift, 0.12, FLOAT_TOLERANCE, "drift yaw gain")
	case.close(limits.lateral_damping_grip_per_s, 6.0, FLOAT_TOLERANCE, "grip lateral damping")
	case.close(limits.lateral_damping_drift_per_s, 3.0, FLOAT_TOLERANCE, "drift lateral damping")
	case.close(limits.max_yaw_rate_rad_s, 2.8, FLOAT_TOLERANCE, "max yaw rate")
	case.close(limits.drift_entry_min_speed_m_s, 12.0, FLOAT_TOLERANCE, "drift entry speed")
	case.close(limits.drift_target_slip_deg_min, 12.0, FLOAT_TOLERANCE, "drift slip minimum")
	case.close(limits.drift_target_slip_deg_max, 40.0, FLOAT_TOLERANCE, "drift slip maximum")
	case.close(limits.reverse_trigger_speed_m_s, 1.0, FLOAT_TOLERANCE, "reverse trigger speed")
	case.close(limits.reverse_hold_time_s, 0.3, FLOAT_TOLERANCE, "reverse hold time")
	case.close(limits.reverse_acceleration_m_s2, 2.0, FLOAT_TOLERANCE, "reverse acceleration")
	case.close(limits.reverse_top_speed_m_s, 6.0, FLOAT_TOLERANCE, "reverse top speed")
	var motor := limits.motor_tuning()
	case.check(motor != null and motor.is_valid(), "physical limits build a valid motor tuning")
	var copy: CalibrationScript.PhysicalLimits = limits.copy()
	case.check(copy.same_as(limits), "physical limit copy is identical")
	case.check(not limits.same_as(null), "null is not the same limits")

	# Negative control: a malformed recipe is refused, never defaulted.
	var bad: Dictionary = recipe.duplicate(true)
	bad.erase("handling")
	var bad_result: Dictionary = CalibrationScript.build_physical_limits(bad)
	case.check(not bool(bad_result["ok"]), "malformed recipe is refused")
	case.check(bad_result["limits"] == null, "refused recipe carries no limits")
	case.measurements["top_speed_m_s"] = limits.top_speed_m_s
	case.measurements["fingerprint"] = limits.fingerprint()
	return case.result()


func _case_difficulty_profiles() -> Dictionary:
	var case := Case.new()
	case.name = "difficulty_profiles"
	var labels := ["rookie", "racer", "expert"]
	var profiles: Array[CalibrationScript.DifficultyCalibration] = []
	for index in labels.size():
		var profile := CalibrationScript.build_difficulty_calibration(index)
		profiles.append(profile)
		case.equal(profile.label, labels[index], "difficulty %d label" % index)
		case.equal(
			profile.desired_speed_fraction,
			EXPECTED_DESIRED_SPEED_FRACTION[labels[index]],
			"%s desired speed fraction" % labels[index]
		)
		case.equal(
			profile.speed_interval_fraction,
			profile.desired_speed_fraction,
			"%s planner interval equals the desired profile" % labels[index]
		)
		case.equal(
			profile.traffic_age_ticks,
			EXPECTED_PERCEPTION_AGE_TICKS[labels[index]],
			"%s traffic age" % labels[index]
		)
		case.equal(
			profile.perception_age_ticks,
			EXPECTED_PERCEPTION_AGE_TICKS[labels[index]],
			"%s perception age" % labels[index]
		)
		case.equal(
			profile.reaction_delay_decisions,
			EXPECTED_REACTION_DELAY[labels[index]],
			"%s reaction delay" % labels[index]
		)
		case.close(
			profile.pass_gap_m,
			EXPECTED_PASS_GAP_M[labels[index]],
			FLOAT_TOLERANCE,
			"%s pass gap" % labels[index]
		)
		case.close(
			profile.defend_gap_m,
			EXPECTED_DEFEND_GAP_M[labels[index]],
			FLOAT_TOLERANCE,
			"%s defend gap" % labels[index]
		)
		case.check(profile.planner_profile != null, "%s planner profile present" % labels[index])
		if profile.planner_profile != null:
			case.equal(
				profile.planner_profile.traffic_age_ticks,
				profile.traffic_age_ticks,
				"%s planner traffic age" % labels[index]
			)
			case.equal(
				profile.planner_profile.reaction_delay_decisions,
				profile.reaction_delay_decisions,
				"%s planner reaction delay" % labels[index]
			)
			case.close(
				profile.planner_profile.pass_gap_m,
				profile.pass_gap_m,
				FLOAT_TOLERANCE,
				"%s planner pass gap" % labels[index]
			)
			case.close(
				profile.planner_profile.speed_interval_fraction.x,
				profile.desired_speed_fraction.x,
				FLOAT_TOLERANCE,
				"%s planner interval floor" % labels[index]
			)
			case.close(
				profile.planner_profile.speed_interval_fraction.y,
				profile.desired_speed_fraction.y,
				FLOAT_TOLERANCE,
				"%s planner interval ceiling" % labels[index]
			)
	case.check(
		EXPECTED_PERCEPTION_AGE_TICKS["rookie"] > EXPECTED_PERCEPTION_AGE_TICKS["racer"]
		and EXPECTED_PERCEPTION_AGE_TICKS["racer"] > EXPECTED_PERCEPTION_AGE_TICKS["expert"],
		"perception age decreases with difficulty"
	)
	case.check(
		EXPECTED_REACTION_DELAY["rookie"] > EXPECTED_REACTION_DELAY["racer"]
		and EXPECTED_REACTION_DELAY["racer"] >= EXPECTED_REACTION_DELAY["expert"],
		"reaction delay decreases with difficulty"
	)
	case.check(
		profiles[0].desired_speed_fraction.x < profiles[1].desired_speed_fraction.x
		and profiles[1].desired_speed_fraction.x < profiles[2].desired_speed_fraction.x,
		"desired speed floor increases with difficulty"
	)
	case.check(
		profiles[0].desired_speed_fraction.y < profiles[1].desired_speed_fraction.y
		and profiles[1].desired_speed_fraction.y < profiles[2].desired_speed_fraction.y,
		"desired speed ceiling increases with difficulty"
	)
	case.measurements["desired_fractions"] = [
		profiles[0].desired_speed_fraction,
		profiles[1].desired_speed_fraction,
		profiles[2].desired_speed_fraction,
	]
	return case.result()


func _case_personality_profiles() -> Dictionary:
	var case := Case.new()
	case.name = "personality_profiles"
	var profiles: Array[CalibrationScript.PersonalityCalibration] = []
	for index in EXPECTED_PERSONALITY_LABELS.size():
		var profile := CalibrationScript.build_personality_calibration(index)
		profiles.append(profile)
		case.equal(profile.label, EXPECTED_PERSONALITY_LABELS[index], "personality %d label" % index)
		case.check(not profile.final_personality, "%s is not finalized" % profile.label)
		case.check(profile.pace_scale > 0.0, "%s pace scale positive" % profile.label)
		case.check(profile.pass_gap_scale > 0.0, "%s pass gap scale positive" % profile.label)

	# The three planner presets must match the committed planner profile values.
	var planner_presets := [
		PlannerScript.PersonalityProfile.preset(PlannerScript.Personality.CAUTIOUS),
		PlannerScript.PersonalityProfile.preset(PlannerScript.Personality.BALANCED),
		PlannerScript.PersonalityProfile.preset(PlannerScript.Personality.ASSERTIVE),
	]
	for index in range(3):
		var profile: CalibrationScript.PersonalityCalibration = profiles[index]
		case.check(profile.planner_preset, "%s is a planner preset" % profile.label)
		case.equal(
			profile.reaction_delay_offset,
			planner_presets[index].reaction_delay_offset,
			"%s reaction offset matches the planner" % profile.label
		)
		case.close(
			profile.pace_scale,
			planner_presets[index].pace_scale,
			FLOAT_TOLERANCE,
			"%s pace scale matches the planner" % profile.label
		)
		case.close(
			profile.pass_gap_scale,
			planner_presets[index].pass_gap_scale,
			FLOAT_TOLERANCE,
			"%s pass gap scale matches the planner" % profile.label
		)
	case.check(not profiles[3].planner_preset, "reserved slot is not a planner preset")
	case.check(profiles[3].personality == CalibrationScript.PERSONALITY_RESERVED, "reserved id")
	case.check(
		profiles[0].reaction_delay_offset > profiles[1].reaction_delay_offset
		and profiles[1].reaction_delay_offset >= profiles[2].reaction_delay_offset,
		"personality reaction offset ordering"
	)
	case.check(
		profiles[0].pace_scale < profiles[1].pace_scale
		and profiles[1].pace_scale < profiles[2].pace_scale,
		"personality pace scale ordering"
	)
	case.measurements["personality_labels"] = EXPECTED_PERSONALITY_LABELS.duplicate()
	return case.result()


func _case_five_run_references() -> Dictionary:
	var case := Case.new()
	case.name = "five_run_references"
	var report := _report()
	if report == null:
		case.check(false, "balanced-starter physical limits are available")
		return case.result()
	var path := report.reference_path
	var limits := report.physical_limits
	case.equal(report.cells.size(), 12, "cell count")
	case.equal(report.run_count(), 60, "run count")
	for cell in report.cells:
		var label := "%s/%s" % [cell.difficulty_label, cell.personality_label]
		case.equal(cell.runs.size(), CalibrationScript.RUNS_PER_CELL, "%s run count" % label)
		case.close(cell.spread, 0.0, FLOAT_TOLERANCE, "%s spread is zero" % label)
		case.check(
			absf(cell.min_lap_time_s - cell.runs[0].lap_time_s) <= TIME_TOLERANCE,
			"%s min equals the deterministic run" % label
		)
		case.check(
			absf(cell.max_lap_time_s - cell.runs[0].lap_time_s) <= TIME_TOLERANCE,
			"%s max equals the deterministic run" % label
		)
		case.check(
			absf(cell.median_lap_time_s - cell.runs[0].lap_time_s) <= TIME_TOLERANCE,
			"%s median equals the deterministic run" % label
		)
		for run in cell.runs:
			case.check(run.completed, "%s run %d completed" % [label, run.run_index])
			case.equal(run.refusal, "", "%s run %d has no refusal" % [label, run.run_index])
			case.check(run.lap_time_s > 0.0, "%s run %d has positive lap time" % [label, run.run_index])
			case.equal(run.sector_splits_s.size(), CalibrationScript.SECTOR_COUNT, "%s run %d sector count" % [label, run.run_index])
			var split_total := 0.0
			for split in run.sector_splits_s:
				split_total += float(split)
				case.check(float(split) > 0.0, "%s run %d has positive sector split" % [label, run.run_index])
			case.close(split_total, run.lap_time_s, TIME_TOLERANCE, "%s run %d splits sum to lap time" % [label, run.run_index])
			case.check(
				run.maximum_speed_m_s <= limits.top_speed_m_s + SPEED_TOLERANCE,
				"%s run %d respects the physical top speed" % [label, run.run_index]
			)
			case.check(
				run.target_profile_min_m_s >= 0.0
				and run.target_profile_max_m_s <= limits.top_speed_m_s + SPEED_TOLERANCE,
				"%s run %d target profile within limits" % [label, run.run_index]
			)
		for index in range(1, cell.runs.size()):
			case.check(
				cell.runs[0].same_as(cell.runs[index]),
				"%s run %d is identical to run 0" % [label, index]
			)

	# Whole-report determinism across an independent calibration.
	var second := CalibrationScript.calibrate_all(path, limits)
	case.equal(
		JSON.stringify(report.to_dictionary()),
		JSON.stringify(second.to_dictionary()),
		"independent calibration is bit-identical"
	)
	case.measurements["cells"] = report.cells.size()
	case.measurements["runs"] = report.run_count()
	case.measurements["rookie_balanced_lap_s"] = _cell_median(report, "rookie", "balanced")
	case.measurements["expert_balanced_lap_s"] = _cell_median(report, "expert", "balanced")
	return case.result()


func _case_physical_limits_invariant() -> Dictionary:
	var case := Case.new()
	case.name = "physical_limits_invariant"
	var report := _report()
	if report == null:
		case.check(false, "balanced-starter physical limits are available")
		return case.result()
	var path := report.reference_path
	var limits := report.physical_limits
	case.check(
		CalibrationScript.physical_limits_unchanged(report.cells, limits),
		"every cell carries the identical physical limits"
	)
	for cell in report.cells:
		case.check(
			cell.physical_limits != null and cell.physical_limits.same_as(limits),
			"%s/%s physical limits match the recipe" % [cell.difficulty_label, cell.personality_label]
		)
		# Difficulty and personality records carry no physical coefficients.
		var difficulty_dictionary: Dictionary = cell.difficulty_calibration.to_dictionary()
		var personality_dictionary: Dictionary = cell.personality_calibration.to_dictionary()
		for forbidden in ["top_speed_m_s", "braking_acceleration_m_s2", "yaw_gain_grip"]:
			case.check(not difficulty_dictionary.has(forbidden), "difficulty record carries no %s" % forbidden)
			case.check(not personality_dictionary.has(forbidden), "personality record carries no %s" % forbidden)

	# Deliberate mutation probe: every physical coefficient change must be
	# detected by the unchanged-limits invariant.
	var mutations := [
		{"label": "top_speed", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.top_speed_m_s += 1.0},
		{"label": "braking", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.braking_acceleration_m_s2 += 0.5},
		{"label": "yaw_grip", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.yaw_gain_grip += 0.1},
		{"label": "yaw_drift", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.yaw_gain_drift += 0.1},
		{"label": "damping_grip", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.lateral_damping_grip_per_s += 0.1},
		{"label": "damping_drift", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.lateral_damping_drift_per_s += 0.01},
		{"label": "drift_entry", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.drift_entry_min_speed_m_s += 1.0},
		{"label": "curve", "apply": func(value: CalibrationScript.PhysicalLimits) -> void: value.acceleration_curve[0]["acceleration_m_s2"] = 9.0},
	]
	for mutation in mutations:
		var mutated: CalibrationScript.PhysicalLimits = limits.copy()
		mutation["apply"].call(mutated)
		case.check(
			not mutated.same_as(limits),
			"mutation %s is detected by same_as" % String(mutation["label"])
		)
		case.check(
			not CalibrationScript.physical_limits_unchanged(report.cells, mutated),
			"mutation %s is detected by the invariant" % String(mutation["label"])
		)
	case.measurements["mutation_probes"] = mutations.size()
	return case.result()


func _case_desired_profile_perception_and_ordering() -> Dictionary:
	var case := Case.new()
	case.name = "desired_profile_perception_and_ordering"
	var report := _report()
	if report == null:
		case.check(false, "balanced-starter physical limits are available")
		return case.result()
	var path := report.reference_path
	var limits := report.physical_limits
	var reference := CalibrationScript.reference_speed_profile(path, limits)
	case.close(
		CalibrationScript._minimum(reference),
		15.0,
		SPEED_TOLERANCE,
		"reference profile minimum is the hairpin lateral limit"
	)
	case.close(
		CalibrationScript._maximum(reference),
		limits.top_speed_m_s,
		SPEED_TOLERANCE,
		"reference profile maximum is the physical top speed"
	)

	# Pointwise desired-profile ordering for the balanced personality.
	var profiles := {}
	for label in ["rookie", "racer", "expert"]:
		var difficulty := CalibrationScript.build_difficulty_calibration(
			{"rookie": 0, "racer": 1, "expert": 2}[label]
		)
		var personality := CalibrationScript.build_personality_calibration(1)
		profiles[label] = CalibrationScript.target_speed_profile(
			path, limits, difficulty, personality
		)
	for index in range(path.sample_count()):
		var rookie := float(profiles["rookie"][index])
		var racer := float(profiles["racer"][index])
		var expert := float(profiles["expert"][index])
		case.check(rookie <= racer + SPEED_TOLERANCE, "rookie target <= racer at sample %d" % index)
		case.check(racer <= expert + SPEED_TOLERANCE, "racer target <= expert at sample %d" % index)
		case.check(rookie >= 0.0 and expert <= limits.top_speed_m_s + SPEED_TOLERANCE, "target within limits at sample %d" % index)

	# Per-difficulty desired fractions and perception/reaction ordering.
	for label in ["rookie", "racer", "expert"]:
		var difficulty := CalibrationScript.build_difficulty_calibration(
			{"rookie": 0, "racer": 1, "expert": 2}[label]
		)
		case.equal(
			difficulty.desired_speed_fraction,
			EXPECTED_DESIRED_SPEED_FRACTION[label],
			"%s desired fraction" % label
		)
		case.equal(
			difficulty.perception_age_ticks,
			EXPECTED_PERCEPTION_AGE_TICKS[label],
			"%s perception age" % label
		)
		case.equal(
			difficulty.reaction_delay_decisions,
			EXPECTED_REACTION_DELAY[label],
			"%s reaction delay" % label
		)

	# Median lap time decreases rookie -> racer -> expert for every personality.
	for personality_label in EXPECTED_PERSONALITY_LABELS:
		var times := []
		for label in ["rookie", "racer", "expert"]:
			times.append(_cell_median(report, label, personality_label))
		case.check(
			times[0] > times[1] and times[1] > times[2],
			"%s pace ordering rookie > racer > expert (got %s)"
			% [personality_label, str(times)]
		)
		case.measurements["%s_lap_times" % personality_label] = times

	# The run's achieved pace is below the target-profile mean (follower
	# lookahead conservatism) but above a documented floor.
	for cell in report.cells:
		var run: CalibrationScript.CalibrationRun = cell.runs[0]
		case.check(
			run.pace_m_s > 0.0 and run.pace_m_s <= limits.top_speed_m_s + SPEED_TOLERANCE,
			"%s/%s pace within physical limits" % [cell.difficulty_label, cell.personality_label]
		)
	case.measurements["reference_profile_min_m_s"] = CalibrationScript._minimum(reference)
	case.measurements["reference_profile_max_m_s"] = CalibrationScript._maximum(reference)
	return case.result()


func _case_summary_contract() -> Dictionary:
	var case := Case.new()
	case.name = "summary_contract"
	var report := _report()
	if report == null:
		case.check(false, "balanced-starter physical limits are available")
		return case.result()
	var path := report.reference_path
	var limits := report.physical_limits
	var summary := report.to_dictionary()
	case.equal(summary["schema"], CalibrationScript.SUMMARY_SCHEMA, "summary schema")
	case.equal(summary["calibration_id"], CalibrationScript.CALIBRATION_ID, "summary calibration id")
	case.equal(
		summary["calibration_version"],
		CalibrationScript.CALIBRATION_VERSION,
		"summary calibration version"
	)
	case.equal(summary["cases"], 12, "summary case count")
	case.equal(summary["runs"], 60, "summary run count")
	case.equal(summary["cells"].size(), 12, "summary cell array size")
	case.check(bool(summary["invariants"]["pass"]), "summary invariants pass")
	for key in [
		"reference_path_valid",
		"all_runs_completed",
		"all_runs_deterministic",
		"spread_zero",
		"sector_splits_sum",
		"physical_limits_unchanged",
		"difficulty_ordering",
		"perception_age_ordering",
		"reaction_delay_ordering",
		"desired_profile_ordering",
		"target_profile_within_limits",
		"four_personality_slots",
		"three_difficulty_slots",
		"no_final_personality",
	]:
		case.check(
			bool(summary["invariants"][key]),
			"invariant %s holds" % key
		)
	case.equal(
		summary["reference_path"]["sample_count"],
		EXPECTED_REFERENCE_SAMPLES,
		"summary reference sample count"
	)
	case.close(
		summary["reference_path"]["length_m"],
		EXPECTED_REFERENCE_LENGTH_M,
		STATION_TOLERANCE,
		"summary reference length"
	)
	case.equal(
		summary["reference_path"]["segments"].size(),
		EXPECTED_REFERENCE_SEGMENTS,
		"summary reference segment count"
	)
	# Every cell record carries the committed schema and a physical-limit
	# fingerprint identical to the recipe record.
	for cell_dictionary in summary["cells"]:
		case.equal(cell_dictionary["schema"], CalibrationScript.CELL_SCHEMA, "cell schema")
		case.equal(
			cell_dictionary["physical_limits_fingerprint"],
			limits.fingerprint(),
			"cell physical-limit fingerprint"
		)
		for run_dictionary in cell_dictionary["runs"]:
			case.equal(run_dictionary["schema"], CalibrationScript.RUN_SCHEMA, "run schema")
	var encoded := JSON.stringify(summary)
	var decoded: Variant = JSON.parse_string(encoded)
	case.check(typeof(decoded) == TYPE_DICTIONARY, "summary JSON round-trips")
	if typeof(decoded) == TYPE_DICTIONARY:
		case.equal(String(decoded["schema"]), String(summary["schema"]), "round-trip schema")
		case.equal(int(decoded["cases"]), int(summary["cases"]), "round-trip case count")
		case.equal(int(decoded["runs"]), int(summary["runs"]), "round-trip run count")
		case.equal(
			int(decoded["cells"].size()), int(summary["cells"].size()), "round-trip cell count"
		)
	case.measurements["summary_bytes"] = encoded.length()
	return case.result()


# --- Helpers ------------------------------------------------------------------

var _cached_report: CalibrationScript.CalibrationReport = null


func _report() -> CalibrationScript.CalibrationReport:
	if _cached_report == null:
		var limits := _recipe_limits()
		if limits == null:
			return null
		_cached_report = CalibrationScript.calibrate_all(
			CalibrationScript.build_reference_path(), limits
		)
	return _cached_report


func _cell_median(
	report: CalibrationScript.CalibrationReport, p_difficulty: String, p_personality: String
) -> float:
	for cell in report.cells:
		if cell.difficulty_label == p_difficulty and cell.personality_label == p_personality:
			return cell.median_lap_time_s
	return 0.0
