extends Node
## J39 equal-entry, limit-seeking grip versus drift comparison (M1.7 slice).
##
## For each fixture track (sweeper, hairpin, esses, gravel and the mixed chain),
## each starter and each loadout (stock and the maximum representable upgrade),
## the lab runs one bounded parameter search per style with an identical
## budget, then drives ten paired runs whose entry perturbations are identical
## for both styles of a pair. It records elapsed time, exit speed, the next
## 100 m, drift slip-band statistics and the surge candidates, cross-checks the
## paired runs on the real DriveLab/Jolt path, probes the route-local
## kinematic race backend, and optionally measures scratch-only coefficient
## candidates. It tunes no committed coefficient and claims no M1 acceptance.
##
## Modes: `--mode=quick` (CI slice: Comet stock on the sweeper, motor path,
## reduced but still equal search budget, three pairs) and `--mode=full`
## (evidence matrix). `--proposals` adds the scratch candidate runs in full
## mode. `--intentional-failure` runs the input case plus one deliberately
## false check and exits 1. `--summary-out=<path>` writes the full summary.

signal finished(summary: Dictionary)

const Factory := preload("res://tools/grip_drift_comparison/track_factory.gd")
const LineScript := preload("res://tools/grip_drift_comparison/limit_line.gd")
const Runner := preload("res://tools/grip_drift_comparison/fixture_runner.gd")
const Cars := preload("res://tools/grip_drift_comparison/car_setup.gd")
const Ctl := preload("res://tools/grip_drift_comparison/style_controller.gd")
const SimulationScript := preload("res://src/race/race_simulation.gd")
const SeededLab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const RaceStateScript := preload("res://src/race/race_state.gd")

const LAB_VERSION := "1.1.0"
const SUMMARY_SCHEMA := "roadstorm.grip_drift_comparison.summary.v2"
enum Mode { QUICK, FULL }

## Search definition, identical for both styles. Per line usage: the coarse
## grid of the limit parameter `a`, then two refinement pairs around the best
## acceptable candidate. Acceptable = clean with at least SEARCH_MARGIN_M of
## whole-hull road margin.
const FULL_USAGES: Array = [0.0, 0.5, 0.9]
const FULL_COARSE_A: Array = [5.0, 6.0, 7.0, 8.0, 9.0, 10.0, 11.0, 12.0, 14.0, 16.0, 18.0, 21.0, 25.0]
const FULL_REFINE: Array = [0.5, 0.25]
const QUICK_USAGES: Array = [0.0, 0.5]
const QUICK_COARSE_A: Array = [7.0, 8.0, 9.0, 10.0, 12.0, 14.0, 16.0]
const QUICK_REFINE: Array = [0.5]
const SEARCH_MARGIN_M := 0.3
## Pair k uses `Vector3(lateral_m, heading_deg, speed_m_s)` for both styles.
const PAIR_PERTURBATIONS: Array = [
	Vector3(0.0, 0.0, 0.0), Vector3(0.25, 0.0, 0.0), Vector3(-0.25, 0.0, 0.0),
	Vector3(0.0, 0.5, 0.0), Vector3(0.0, -0.5, 0.0), Vector3(0.0, 0.0, 0.3),
	Vector3(0.0, 0.0, -0.3), Vector3(0.25, -0.5, 0.3), Vector3(-0.25, 0.5, -0.3),
	Vector3(0.15, 0.25, -0.15),
]
const QUICK_PAIRS := 3
const PAIR_FALLBACKS := 4
const SURGE_DELTAS: Array = [0.0, 0.5, 1.0, 1.5]
const SWEEPER_AIM_PCT := 5.0
const MIXED_AIM_PCT := 3.0
## Tolerance for the Jolt/DriveLab path against the motor path (seconds and
## m/s). Same-host float32 body transforms are the only expected difference.
const JOLT_ELAPSED_TOLERANCE_S := 1.0 / 60.0
const KINEMATIC_PROBE_TICKS := 1500
const ROUTE_LOCAL_ID := "comet.0"

## Scratch-only coefficient candidates. Each changes drift-only motor fields
## on an in-memory copy; no recipe or `src/` file changes.
const PROPOSALS: Array = [
	{"id": "P1_rotation_base_0p9", "drift_rotation_base": 0.9},
	{"id": "P2_drift_limit_eq_grip", "drift_limit_eq_grip": true},
	{"id": "P3_both", "drift_rotation_base": 0.9, "drift_limit_eq_grip": true},
]

var mode_override := ""
var intentional_failure_override := false
var quit_on_finish := true
var _mode: int = Mode.FULL
var _summary_out := ""
var _intentional_failure := false
var _proposals := false
var _jolt := true
var _holder: Node3D = null
var _cars: Dictionary = {}
var _tracks: Dictionary = {}
var _lines: Dictionary = {}
var _cases: Array = []
var _checks := 0
var _failed := 0
var _observations := 0
var _unmet := 0
var _cells: Array = []
var _findings: Dictionary = {}


## A case's checks count toward pass/fail unless the case is exploratory. An
## exploratory case applies the same criteria but records them as observations
## and unmet observations outside the pass/fail judgement.
class Case extends RefCounted:
	var name := ""
	var exploratory := false
	var checks := 0
	var failures: Array[String] = []
	var data: Dictionary = {}

	func check(condition: bool, message: String) -> void:
		checks += 1
		if not condition:
			failures.append(message)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_holder = Node3D.new()
	_holder.name = "GripDriftHolder"
	add_child(_holder)
	_parse_args()
	_run.call_deferred()


func _parse_args() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg == "--mode=quick":
			_mode = Mode.QUICK
		elif arg == "--mode=full":
			_mode = Mode.FULL
		elif arg.begins_with("--summary-out="):
			_summary_out = arg.substr("--summary-out=".length())
		elif arg == "--intentional-failure":
			_intentional_failure = true
		elif arg == "--proposals":
			_proposals = true
		elif arg == "--no-jolt":
			_jolt = false
	if intentional_failure_override:
		_intentional_failure = true
	if mode_override == "quick":
		_mode = Mode.QUICK
	elif mode_override == "full":
		_mode = Mode.FULL
	if _mode == Mode.QUICK:
		_jolt = false
		_proposals = false


# --- Orchestration ----------------------------------------------------------


func _run() -> void:
	var started := Time.get_ticks_msec()
	var inputs := Case.new()
	inputs.name = "inputs"
	_case_inputs(inputs)
	_record(inputs)
	if _intentional_failure:
		var deliberate := Case.new()
		deliberate.name = "intentional_failure"
		deliberate.check(false, "deliberate failure: the intentional-failure path must exit nonzero")
		_record(deliberate)
		_finish(started)
		return
	if not inputs.failures.is_empty():
		_finish(started)
		return
	var track_ids: Array = ["sweeper"] if _mode == Mode.QUICK else Factory.FIXTURE_ORDER + [Factory.MIXED_ID]
	var car_ids: Array = ["car.balanced_starter"] if _mode == Mode.QUICK else Cars.CAR_ORDER
	var loadouts: Array = ["stock"] if _mode == Mode.QUICK else ["stock", "max"]
	for track_id in track_ids:
		var c := Case.new()
		# The lab-composed mixed chain is an open chain, not a lap, and not a
		# committed fixture. Its leg is an exploratory proxy: the fixture
		# criteria are applied and recorded, but excluded from pass/fail.
		c.exploratory = track_id == Factory.MIXED_ID
		c.name = track_id + ("_exploratory" if c.exploratory else "_comparison")
		for car_id in car_ids:
			for loadout in loadouts:
				await _cell(c, track_id, car_id, loadout)
		_record(c)
	var aims := Case.new()
	aims.name = "aims_report"
	_case_aims(aims)
	_record(aims)
	if _jolt:
		var qual := Case.new()
		qual.name = "drivelab_surge_qualification_probe"
		await _case_qualification(qual)
		_record(qual)
	var kinematic := Case.new()
	kinematic.name = "route_local_kinematic_probe"
	_case_kinematic(kinematic)
	_record(kinematic)
	if _proposals:
		var proposals := Case.new()
		proposals.name = "scratch_coefficient_candidates"
		var proposals_chain := Case.new()
		proposals_chain.name = "scratch_coefficient_candidates_mixed_chain_exploratory"
		proposals_chain.exploratory = true
		_case_proposals(proposals, proposals_chain, track_ids)
		_record(proposals)
		if _mode == Mode.FULL:
			_record(proposals_chain)
	_finish(started)


func _finish(started: int) -> void:
	var summary := {
		"schema": SUMMARY_SCHEMA, "lab_version": LAB_VERSION,
		"controller_version": Ctl.VERSION,
		"status": "bounded_measurement_not_m1_acceptance",
		"mode": "quick" if _mode == Mode.QUICK else "full",
		"intentional_failure": _intentional_failure,
		"engine_version": Engine.get_version_info().get("string", ""),
		"physics_engine": str(ProjectSettings.get_setting("physics/3d/physics_engine")),
		"jolt_cross_check": _jolt, "proposals": _proposals,
		"search": _search_definition(), "pairs": _pair_count(),
		"surge_deltas_m_s": SURGE_DELTAS, "surface_table": _surface_table_json(),
		"surface_source": Cars.SURFACE_SOURCE,
		"checks": _checks, "failed": _failed, "pass": _failed == 0,
		"exploratory_observations": _observations, "exploratory_unmet": _unmet,
		"exploratory_scope": "mixed_chain: open-chain proxy, excluded from pass/fail",
		"elapsed_wall_s": float(Time.get_ticks_msec() - started) / 1000.0,
		"cases": _cases, "cells": _cells, "findings": _findings,
	}
	var clean: Dictionary = _json_safe(summary)
	if not _summary_out.is_empty():
		# A requested summary that cannot be written fails the run.
		var file := FileAccess.open(_summary_out, FileAccess.WRITE)
		if file == null:
			print("GRIP_DRIFT_SUMMARY_WRITE_FAILED ", _summary_out)
			_checks += 1
			_failed += 1
			clean["checks"] = _checks
			clean["failed"] = _failed
			clean["pass"] = false
		else:
			file.store_string(JSON.stringify(clean, "  "))
			file.close()
	var passed := _failed == 0
	print("GRIP_DRIFT_SUMMARY {\"checks\":%d,\"failed\":%d,\"pass\":%s,\"mode\":\"%s\",\"cases\":%d,\"exploratory_observations\":%d,\"exploratory_unmet\":%d}" % [
		_checks, _failed, "true" if passed else "false", summary["mode"], _cases.size(), _observations, _unmet
	])
	finished.emit(clean)
	if quit_on_finish:
		get_tree().quit(0 if passed else 1)


func _record(c: Case) -> void:
	var entry := {}
	if c.exploratory:
		_observations += c.checks
		_unmet += c.failures.size()
		entry = {"case": c.name, "exploratory": true, "in_pass_fail": false,
			"observations": c.checks, "unmet": c.failures.size(), "unmet_list": c.failures.duplicate()}
	else:
		_checks += c.checks
		_failed += c.failures.size()
		entry = {"case": c.name, "checks": c.checks, "failed": c.failures.size(),
			"failures": c.failures.duplicate(), "pass": c.failures.is_empty()}
	_cases.append(entry)
	print("GRIP_DRIFT_CASE ", JSON.stringify(_json_safe(entry)))


func _search_definition() -> Dictionary:
	var usages := QUICK_USAGES if _mode == Mode.QUICK else FULL_USAGES
	var coarse := QUICK_COARSE_A if _mode == Mode.QUICK else FULL_COARSE_A
	var refine := QUICK_REFINE if _mode == Mode.QUICK else FULL_REFINE
	return {
		"line_usages": usages, "coarse_a_m_s2": coarse, "refine_steps_m_s2": refine,
		"budget_per_style": usages.size() * (coarse.size() + 2 * refine.size()),
		"acceptance_margin_m": SEARCH_MARGIN_M,
		"profile_brake_m_s2": LineScript.PROFILE_BRAKE_M_S2,
		"drift_target_slip_deg": Ctl.TARGET_SLIP_DEG,
	}


func _pair_count() -> int:
	return QUICK_PAIRS if _mode == Mode.QUICK else PAIR_PERTURBATIONS.size()


func _surface_table_json() -> Dictionary:
	var out := {}
	for key in Cars.SURFACE_TABLE:
		var value: Vector2 = Cars.SURFACE_TABLE[key]
		out[String(key)] = {"lateral_grip_multiplier": value.x, "rolling_drag_add_m_s2": value.y}
	return out


# --- Inputs -----------------------------------------------------------------


func _case_inputs(c: Case) -> void:
	var loaded := Cars.load_cars()
	c.check(bool(loaded.get("ok", false)), "starter cars map: " + str(loaded.get("error", "")))
	if not bool(loaded.get("ok", false)):
		return
	_cars = loaded["cars"]
	var cars_json := {}
	for car_id in Cars.CAR_ORDER:
		var car: Dictionary = _cars[car_id]
		c.check(car["stock"].is_valid() and car["max"].is_valid(), car_id + " stock and max tunings are valid")
		c.check(is_equal_approx(car["max"].ordinary_speed_cap_m_s, car["top_speed_m_s"] * 1.03), car_id + " Engine 2 raises the ordinary cap by 3%")
		c.check(is_equal_approx(car["max"].lateral_damping_grip_per_s, car["stock"].lateral_damping_grip_per_s * 1.1), car_id + " Tires 2 scales grip lateral damping by 1.1")
		c.check(not bool(car["chassis_refusal"]["ok"]), car_id + " Chassis 2 is refused by the committed loadout rules")
		cars_json[car_id] = {
			"name": car["name"], "recipe_revision": car["recipe_revision"],
			"top_speed_m_s": car["top_speed_m_s"],
			"stock": Cars.describe_tuning(car["stock"]), "max": Cars.describe_tuning(car["max"]),
			"max_levels": Cars.MAX_LEVELS, "chassis_refusal": car["chassis_refusal"],
			"max_scales_grip_lateral_limit": car["max"].lateral_accel_grip_m_s2 != car["stock"].lateral_accel_grip_m_s2,
		}
	_findings["cars"] = cars_json
	var expected := {
		"sweeper": [30.0, 288.4956, 1], "hairpin": [18.0, 154.2478, 1],
		"esses": [25.0, 256.1357, 2], "gravel": [30.0, 288.4956, 1],
		Factory.MIXED_ID: [30.0, 987.3747, 5],
	}
	var tracks_json := {}
	for track_id in Factory.FIXTURE_ORDER + [Factory.MIXED_ID]:
		var built := Factory.build(track_id)
		c.check(bool(built.get("ok", false)), track_id + " track builds: " + str(built.get("error", "")))
		if not bool(built.get("ok", false)):
			continue
		var track = built["track"]
		_tracks[track_id] = track
		var e: Array = expected[track_id]
		c.check(is_equal_approx(track.entry_speed_m_s, float(e[0])), track_id + " entry speed matches the fixture runs")
		c.check(absf(track.finish_s_m - float(e[1])) < 1e-3, track_id + " authored length %.4f" % track.finish_s_m)
		c.check(track.corners.size() == int(e[2]), track_id + " corner count")
		tracks_json[track_id] = track.describe()
	if _tracks.has("gravel"):
		var gravel = _tracks["gravel"]
		c.check(gravel.surface_boundaries.size() == 2, "gravel has two surface boundaries")
		var mid: Vector2 = gravel.surface_response(80.0 + 40.0, Cars.SURFACE_TABLE)
		c.check(mid == Vector2(0.85, 0.4), "gravel sector applies the J07 provisional pair")
		var edge: Vector2 = gravel.surface_response(80.0, Cars.SURFACE_TABLE)
		c.check(absf(edge.x - 0.925) < 1e-4, "surface boundary blends linearly (%.6f)" % edge.x)
	if _tracks.has(Factory.MIXED_ID):
		var mixed = _tracks[Factory.MIXED_ID]
		var sep := _min_separation(mixed, 80.0, mixed.finish_s_m)
		var sep_measured := _min_separation(mixed, 80.0, mixed.finish_s_m + Runner.NEXT_DISTANCE_M)
		c.check(sep > 40.0, "mixed chain does not cross itself (closest %.1f m)" % sep)
		c.check(sep_measured > 12.0, "mixed chain plus its measured 100 m keeps a road width clear (closest %.1f m)" % sep_measured)
		tracks_json[Factory.MIXED_ID]["closest_non_adjacent_approach_m"] = sep
		tracks_json[Factory.MIXED_ID]["closest_including_measured_runoff_m"] = sep_measured
	_findings["tracks"] = tracks_json
	for track_id in _tracks:
		var usages := QUICK_USAGES if _mode == Mode.QUICK else FULL_USAGES
		for usage in usages:
			var line := LineScript.new()
			line.build(_tracks[track_id], float(usage))
			_lines[_line_key(track_id, float(usage))] = line
			c.check(line.max_abs_offset() <= float(usage) * (6.0 - LineScript.LINE_EDGE_MARGIN_M) + 1e-9, "%s line %.2f stays in its band" % [track_id, usage])


func _min_separation(track, arc_gap_m: float, last_s_m: float) -> float:
	var best := INF
	var n: int = track.index_at(last_s_m) + 1
	var step := 2
	for i in range(0, n, step):
		for j in range(i + step, n, step):
			if float(track.s[j]) - float(track.s[i]) < arc_gap_m:
				continue
			best = minf(best, track.position(i).distance_to(track.position(j)))
	return best


func _line_key(track_id: String, usage: float) -> String:
	return "%s@%.2f" % [track_id, usage]


# --- One comparison cell ----------------------------------------------------


func _spec(track_id: String, usage: float, style: int, a: float, tuning, perturbation: Vector3, surge: float, backend: int) -> Runner.RunSpec:
	var spec := Runner.RunSpec.new()
	spec.track = _tracks[track_id]
	spec.line = _lines[_line_key(track_id, usage)]
	spec.style = style
	spec.a_param = a
	spec.tuning = tuning
	spec.drift_tuning = Cars.drift_tuning_for(tuning)
	spec.surface_table = Cars.SURFACE_TABLE
	spec.perturbation = perturbation
	spec.surge_delta_m_s = surge
	spec.backend = backend
	spec.origin_m = Factory.drive_lab_origin(track_id)
	return spec


func _acceptable(r: Dictionary) -> bool:
	return bool(r["clean"]) and float(r["min_margin_m"]) >= SEARCH_MARGIN_M


## Bounded search: identical candidate schedule for both styles.
func _search(track_id: String, style: int, tuning) -> Dictionary:
	var usages := QUICK_USAGES if _mode == Mode.QUICK else FULL_USAGES
	var coarse := QUICK_COARSE_A if _mode == Mode.QUICK else FULL_COARSE_A
	var refine := QUICK_REFINE if _mode == Mode.QUICK else FULL_REFINE
	var evaluations: Array = []
	var best: Dictionary = {}
	var best_clean: Dictionary = {}
	var finite_all := true
	for usage in usages:
		var seen := {}
		var local_best: Dictionary = {}
		var local_fallback: Dictionary = {}
		var candidates: Array = coarse.duplicate()
		var pending := candidates.duplicate()
		var phase_index := -1
		while true:
			for a in pending:
				var key := "%.4f" % float(a)
				if seen.has(key):
					# Keep the schedule length fixed: a repeated candidate still
					# spends its budget slot and records the same result.
					evaluations.append(seen[key].duplicate())
					continue
				var r := Runner.run_motor(_spec(track_id, float(usage), style, float(a), tuning, Vector3.ZERO, 0.0, Runner.Backend.MOTOR))
				var lite := {
					"usage": float(usage), "a": float(a), "clean": r["clean"], "failure": r["failure"],
					"elapsed_s": r["elapsed_s"], "min_margin_m": r["min_margin_m"],
					"min_margin_station_m": r["min_margin_station_m"],
					"min_margin_lateral_m": r["min_margin_lateral_m"],
				}
				if r["clean"] and not is_finite(float(r["elapsed_s"])):
					finite_all = false
				seen[key] = lite
				evaluations.append(lite)
				if _acceptable(r) and (local_best.is_empty() or float(r["elapsed_s"]) < float(local_best["elapsed_s"])):
					local_best = lite
				if local_fallback.is_empty() or float(r["min_margin_m"]) > float(local_fallback["min_margin_m"]):
					local_fallback = lite
				if bool(r["clean"]) and (best_clean.is_empty() or float(r["elapsed_s"]) < float(best_clean["elapsed_s"])):
					best_clean = lite
			phase_index += 1
			if phase_index >= refine.size():
				break
			var center := float((local_best if not local_best.is_empty() else local_fallback)["a"])
			var step := float(refine[phase_index])
			pending = [maxf(1.0, center - step), center + step]
		if not local_best.is_empty() and (best.is_empty() or float(local_best["elapsed_s"]) < float(best["elapsed_s"])):
			best = local_best
	# Ranked fallbacks for the paired stage: acceptable candidates by elapsed
	# time, then clean ones without the margin, each (usage, a) once.
	var ranked: Array = []
	var ranked_keys := {}
	for pool in [true, false]:
		var group: Array = []
		for item in evaluations:
			if not bool(item["clean"]):
				continue
			var with_margin := float(item["min_margin_m"]) >= SEARCH_MARGIN_M
			if with_margin != pool:
				continue
			var key := "%.2f/%.4f" % [float(item["usage"]), float(item["a"])]
			if ranked_keys.has(key):
				continue
			ranked_keys[key] = true
			group.append(item)
		group.sort_custom(func(x, y): return float(x["elapsed_s"]) < float(y["elapsed_s"]))
		ranked.append_array(group)
	var selected: Dictionary = ranked[0] if not ranked.is_empty() else {}
	return {
		"selected": selected, "selected_with_margin": not best.is_empty(),
		"evaluations": evaluations.size(), "finite": finite_all,
		"candidates": evaluations, "ranked": ranked,
	}


func _cell(c: Case, track_id: String, car_id: String, loadout: String) -> void:
	var car: Dictionary = _cars[car_id]
	var tuning = car[loadout]
	var label := "%s/%s/%s" % [track_id, car["name"], loadout]
	var grip_search := _search(track_id, Ctl.Style.GRIP, tuning)
	var drift_search := _search(track_id, Ctl.Style.DRIFT, tuning)
	c.check(int(grip_search["evaluations"]) == int(drift_search["evaluations"]), label + " equal search budget")
	c.check(int(grip_search["evaluations"]) == int(_search_definition()["budget_per_style"]), label + " search spent its declared budget")
	c.check(bool(grip_search["finite"]) and bool(drift_search["finite"]), label + " every clean search run is finite")
	c.check(not grip_search["selected"].is_empty(), label + " grip search found a clean candidate")
	c.check(not drift_search["selected"].is_empty(), label + " drift search found a clean candidate")
	var cell := {
		"track": track_id, "car_id": car_id, "car": car["name"], "loadout": loadout,
		"grip_search": _search_report(grip_search), "drift_search": _search_report(drift_search),
	}
	if grip_search["selected"].is_empty() or drift_search["selected"].is_empty():
		_cells.append(cell)
		return
	var stage := _paired_stage(track_id, tuning, tuning, grip_search["ranked"], drift_search["ranked"])
	var pairs: Array = stage["pairs"]
	var attempts: Array = stage["attempts"]
	var g: Dictionary = stage["grip"]
	var d: Dictionary = stage["drift"]
	var gi := int(stage["grip_fallbacks"])
	var di := int(stage["drift_fallbacks"])
	cell["paired_attempts"] = attempts
	cell["grip_selected"] = g
	cell["drift_selected"] = d
	cell["grip_fallbacks"] = gi
	cell["drift_fallbacks"] = di
	var aggregate := _aggregate_pairs(pairs)
	cell["pairs"] = aggregate
	cell["exploratory"] = c.exploratory
	var grip_traces: Array = []
	for pair in pairs:
		grip_traces.append(pair["grip"]["trace_sha256"])
	cell["grip_trace_sha256"] = grip_traces
	c.check(int(aggregate["clean_pairs"]) == _pair_count(), label + " %d of %d paired runs clean" % [int(aggregate["clean_pairs"]), _pair_count()])
	c.check(bool(aggregate["drift_band_held"]), label + " drift holds the 12-40 degree band (median per corner, 30+ sustained ticks)")
	# Surge candidates on the selected drift parameters.
	var surge := {}
	for delta in SURGE_DELTAS:
		var runs: Array = []
		for k in _pair_count():
			var p: Vector3 = PAIR_PERTURBATIONS[k]
			runs.append(Runner.run_motor(_spec(track_id, float(d["usage"]), Ctl.Style.DRIFT, float(d["a"]), tuning, p, float(delta), Runner.Backend.MOTOR)))
		surge["%.1f" % float(delta)] = _aggregate_surge(runs, float(delta), aggregate)
	cell["surge"] = surge
	for key in surge:
		var leg: Dictionary = surge[key]
		c.check(int(leg["clean_runs"]) == _pair_count(), label + " surge %s m/s legs clean" % key)
		if float(key) > 0.0:
			c.check(int(leg["min_triggers"]) >= 1, label + " surge %s m/s triggers on the clean exit" % key)
	# Jolt/DriveLab cross-check of the paired runs (surge off).
	if _jolt:
		var max_diff := 0.0
		var status_match := true
		var mismatches := 0
		var jolt_pairs := 0
		for k in _pair_count():
			var p: Vector3 = PAIR_PERTURBATIONS[k]
			for style_key in ["grip", "drift"]:
				var sel: Dictionary = g if style_key == "grip" else d
				var style := Ctl.Style.GRIP if style_key == "grip" else Ctl.Style.DRIFT
				var jr: Dictionary = await Runner.run_jolt(_spec(track_id, float(sel["usage"]), style, float(sel["a"]), tuning, p, 0.0, Runner.Backend.JOLT), _holder)
				var mr: Dictionary = pairs[k][style_key]
				if bool(jr["clean"]) != bool(mr["clean"]):
					status_match = false
					mismatches += 1
				if bool(jr["clean"]) and bool(mr["clean"]):
					max_diff = maxf(max_diff, absf(float(jr["elapsed_s"]) - float(mr["elapsed_s"])))
				jolt_pairs += 1
		cell["jolt"] = {"runs": jolt_pairs, "max_abs_elapsed_diff_s": max_diff, "clean_status_match": status_match, "clean_status_mismatches": mismatches}
		c.check(status_match, label + " Jolt/DriveLab clean status matches the motor path")
		c.check(max_diff <= JOLT_ELAPSED_TOLERANCE_S, label + " Jolt/DriveLab elapsed within one tick of the motor path (%.6f s)" % max_diff)
	_cells.append(cell)
	print("GRIP_DRIFT_CELL ", JSON.stringify(_json_safe(_cell_brief(cell))))


## Paired stage. If a style's selected candidate is not clean on every
## declared entry perturbation, that style falls back to its next ranked
## candidate (same rule for both styles, at most PAIR_FALLBACKS times).
func _paired_stage(track_id: String, grip_tuning, drift_tuning, grip_ranked: Array, drift_ranked: Array) -> Dictionary:
	var gi := 0
	var di := 0
	var cache := {}
	var attempts: Array = []
	var pairs: Array = []
	var g: Dictionary = {}
	var d: Dictionary = {}
	while true:
		g = grip_ranked[gi]
		d = drift_ranked[di]
		pairs = []
		var grip_fail := false
		var drift_fail := false
		for k in _pair_count():
			var p: Vector3 = PAIR_PERTURBATIONS[k]
			var gr := _cached_run(cache, track_id, g, Ctl.Style.GRIP, grip_tuning, p, k)
			var dr := _cached_run(cache, track_id, d, Ctl.Style.DRIFT, drift_tuning, p, k)
			grip_fail = grip_fail or not bool(gr["clean"])
			drift_fail = drift_fail or not bool(dr["clean"])
			pairs.append({"perturbation": [p.x, p.y, p.z], "grip": gr, "drift": dr})
		attempts.append({"grip": g, "drift": d, "grip_all_clean": not grip_fail, "drift_all_clean": not drift_fail})
		if not grip_fail and not drift_fail:
			break
		if attempts.size() > PAIR_FALLBACKS:
			break
		var advanced := false
		if grip_fail and gi + 1 < grip_ranked.size():
			gi += 1
			advanced = true
		if drift_fail and di + 1 < drift_ranked.size():
			di += 1
			advanced = true
		if not advanced:
			break
	return {"pairs": pairs, "attempts": attempts, "grip": g, "drift": d, "grip_fallbacks": gi, "drift_fallbacks": di}


func _cached_run(cache: Dictionary, track_id: String, sel: Dictionary, style: int, tuning, p: Vector3, k: int) -> Dictionary:
	var key := "%d/%.2f/%.4f/%d" % [style, float(sel["usage"]), float(sel["a"]), k]
	if not cache.has(key):
		cache[key] = Runner.run_motor(_spec(track_id, float(sel["usage"]), style, float(sel["a"]), tuning, p, 0.0, Runner.Backend.MOTOR))
	return cache[key]


func _search_report(search: Dictionary) -> Dictionary:
	return {
		"selected": search["selected"], "selected_with_margin": search["selected_with_margin"],
		"evaluations": search["evaluations"], "candidates": search["candidates"],
	}


func _aggregate_pairs(pairs: Array) -> Dictionary:
	var clean_pairs := 0
	var deltas: Array = []
	var grip_t: Array = []
	var drift_t: Array = []
	var grip_exit: Array = []
	var drift_exit: Array = []
	var grip_next: Array = []
	var drift_next: Array = []
	var corner_rows: Dictionary = {}
	var band_held := true
	var failures: Array = []
	for pair in pairs:
		var gr: Dictionary = pair["grip"]
		var dr: Dictionary = pair["drift"]
		if not bool(gr["clean"]) or not bool(dr["clean"]):
			failures.append({"perturbation": pair["perturbation"], "grip": gr["failure"], "drift": dr["failure"]})
			continue
		clean_pairs += 1
		var ge := float(gr["elapsed_s"])
		var de := float(dr["elapsed_s"])
		deltas.append((de - ge) / ge * 100.0)
		grip_t.append(ge)
		drift_t.append(de)
		grip_exit.append(float(gr["exit_speed_m_s"]))
		drift_exit.append(float(dr["exit_speed_m_s"]))
		grip_next.append(float(gr["next_100m_s"]))
		drift_next.append(float(dr["next_100m_s"]))
		for corner in dr["corners"]:
			var id := String(corner["id"])
			if not corner_rows.has(id):
				corner_rows[id] = {"median": [], "min": [], "max": [], "band_fraction": [], "sustained": [], "corner_time_drift": [], "corner_time_grip": []}
			var row: Dictionary = corner_rows[id]
			row["median"].append(float(corner["slip_median_deg"]))
			row["min"].append(float(corner["slip_min_deg"]))
			row["max"].append(float(corner["slip_max_deg"]))
			row["band_fraction"].append(float(corner["band_fraction"]))
			row["sustained"].append(int(corner["sustained_ticks"]))
			row["corner_time_drift"].append(float(corner["corner_time_s"]))
			var median := float(corner["slip_median_deg"])
			if int(corner["sustained_ticks"]) < 30 or median < 12.0 or median > 40.0:
				band_held = false
		for corner in gr["corners"]:
			var id := String(corner["id"])
			if corner_rows.has(id):
				corner_rows[id]["corner_time_grip"].append(float(corner["corner_time_s"]))
	var corners := {}
	for id in corner_rows:
		var row: Dictionary = corner_rows[id]
		corners[id] = {
			"slip_median_deg_median": _median(row["median"]),
			"slip_min_deg_min": _min(row["min"]), "slip_max_deg_max": _max(row["max"]),
			"band_fraction_min": _min(row["band_fraction"]),
			"sustained_ticks_min": _min(row["sustained"]),
			"corner_time_drift_median_s": _median(row["corner_time_drift"]),
			"corner_time_grip_median_s": _median(row["corner_time_grip"]),
		}
	if clean_pairs == 0:
		band_held = false
	return {
		"clean_pairs": clean_pairs, "pairs": pairs.size(), "failures": failures,
		"delta_pct_median": _median(deltas), "delta_pct_min": _min(deltas), "delta_pct_max": _max(deltas),
		"grip_elapsed_median_s": _median(grip_t), "drift_elapsed_median_s": _median(drift_t),
		"grip_exit_speed_median_m_s": _median(grip_exit), "drift_exit_speed_median_m_s": _median(drift_exit),
		"grip_next_100m_median_s": _median(grip_next), "drift_next_100m_median_s": _median(drift_next),
		"drift_band_held": band_held, "drift_corners": corners,
		"nominal": {"grip": _run_brief(pairs[0]["grip"]), "drift": _run_brief(pairs[0]["drift"])},
	}


func _aggregate_surge(runs: Array, delta: float, pair_aggregate: Dictionary) -> Dictionary:
	var clean := 0
	var elapsed: Array = []
	var v05: Array = []
	var v10: Array = []
	var v20: Array = []
	var exitv: Array = []
	var next100: Array = []
	var triggers: Array = []
	var shadow_c: Array = []
	var shadow_d: Array = []
	for r in runs:
		triggers.append(int(r["surge_triggers"]))
		shadow_c.append(int(r["shadow_policy_grants_corrected_sign"]))
		shadow_d.append(int(r["shadow_policy_grants_drivelab_sign"]))
		if not bool(r["clean"]):
			continue
		clean += 1
		elapsed.append(float(r["elapsed_s"]))
		v05.append(float(r["speed_after_exit_m_s"]["0.5"]))
		v10.append(float(r["speed_after_exit_m_s"]["1.0"]))
		v20.append(float(r["speed_after_exit_m_s"]["2.0"]))
		exitv.append(float(r["exit_speed_m_s"]))
		next100.append(float(r["drift_next_100m_s"]))
	var grip_median := float(pair_aggregate["grip_elapsed_median_s"])
	var drift_median := _median(elapsed)
	return {
		"delta_m_s": delta, "clean_runs": clean, "runs": runs.size(),
		"min_triggers": _min(triggers), "max_triggers": _max(triggers),
		"elapsed_median_s": drift_median,
		"delta_vs_grip_pct": (drift_median - grip_median) / grip_median * 100.0 if is_finite(grip_median) and grip_median > 0.0 else NAN,
		"speed_after_drift_exit_median_m_s": {"0.5": _median(v05), "1.0": _median(v10), "2.0": _median(v20)},
		"corner_exit_speed_median_m_s": _median(exitv),
		"next_100m_after_drift_exit_median_s": _median(next100),
		"shadow_policy_grants_corrected_sign_min": _min(shadow_c),
		"shadow_policy_grants_drivelab_sign_max": _max(shadow_d),
	}


func _run_brief(r: Dictionary) -> Dictionary:
	var corners: Array = []
	for corner in r["corners"]:
		corners.append({
			"id": corner["id"], "corner_time_s": corner["corner_time_s"],
			"entry_speed_m_s": corner["entry_speed_m_s"], "exit_speed_m_s": corner["exit_speed_m_s"],
			"sustained_ticks": corner["sustained_ticks"], "slip_median_deg": corner["slip_median_deg"],
			"slip_min_deg": corner["slip_min_deg"], "slip_max_deg": corner["slip_max_deg"],
			"band_fraction": corner["band_fraction"],
		})
	return {
		"clean": r["clean"], "failure": r["failure"], "elapsed_s": r["elapsed_s"],
		"exit_speed_m_s": r["exit_speed_m_s"], "next_100m_s": r["next_100m_s"],
		"min_margin_m": r["min_margin_m"], "max_abs_slip_deg": r["max_abs_slip_deg"],
		"min_speed_m_s": r["min_speed_m_s"], "max_speed_m_s": r["max_speed_m_s"],
		"a_param": r["a_param"], "line_usage": r["line_usage"], "corners": corners,
	}


func _cell_brief(cell: Dictionary) -> Dictionary:
	var out := {"track": cell["track"], "car": cell["car"], "loadout": cell["loadout"],
		"exploratory": cell.get("exploratory", false),
		"grip": cell.get("grip_selected", cell["grip_search"]["selected"]),
		"drift": cell.get("drift_selected", cell["drift_search"]["selected"]),
		"fallbacks": [cell.get("grip_fallbacks", 0), cell.get("drift_fallbacks", 0)]}
	if cell.has("pairs"):
		var p: Dictionary = cell["pairs"]
		out["clean_pairs"] = p["clean_pairs"]
		out["delta_pct_median"] = p["delta_pct_median"]
		out["grip_s"] = p["grip_elapsed_median_s"]
		out["drift_s"] = p["drift_elapsed_median_s"]
		out["band_held"] = p["drift_band_held"]
	if cell.has("surge"):
		var s := {}
		for key in cell["surge"]:
			s[key] = cell["surge"][key]["delta_vs_grip_pct"]
		out["surge_delta_vs_grip_pct"] = s
	if cell.has("jolt"):
		out["jolt_max_diff_s"] = cell["jolt"]["max_abs_elapsed_diff_s"]
	return out


# --- Aims -------------------------------------------------------------------


func _case_aims(c: Case) -> void:
	var rows: Array = []
	for cell in _cells:
		if not cell.has("pairs"):
			continue
		var p: Dictionary = cell["pairs"]
		var delta := float(p["delta_pct_median"])
		var aim := NAN
		if cell["track"] == "sweeper":
			aim = SWEEPER_AIM_PCT
		elif cell["track"] == Factory.MIXED_ID:
			aim = MIXED_AIM_PCT
		var exploratory := bool(cell.get("exploratory", false))
		var ten_clean := int(p["clean_pairs"]) == int(p["pairs"])
		rows.append({
			"track": cell["track"], "car": cell["car"], "loadout": cell["loadout"],
			"delta_pct_median": delta, "aim_pct": aim,
			# Not met by any candidate in this bounded controller and search.
			# The chain is an exploratory open-chain proxy: its aim needs ten
			# clean pairs first, so it is never reported as met.
			"aim_met": (absf(delta) <= aim and (ten_clean or not exploratory)) if is_finite(aim) else null,
			"clean_pairs": p["clean_pairs"], "pairs": p["pairs"],
			"ten_clean_pairs_met": ten_clean, "exploratory": exploratory,
		})
		if not exploratory:
			c.check(is_finite(delta), "%s/%s/%s delta is finite" % [cell["track"], cell["car"], cell["loadout"]])
	_findings["aims"] = rows


# --- DriveLab surge qualification probe -------------------------------------


func _case_qualification(c: Case) -> void:
	var cell: Dictionary = {}
	for item in _cells:
		if item["track"] == "sweeper" and item["car_id"] == "car.balanced_starter" and item["loadout"] == "stock" and item.has("pairs"):
			cell = item
	c.check(not cell.is_empty(), "sweeper Comet stock cell exists")
	if cell.is_empty():
		return
	var d: Dictionary = cell["drift_selected"]
	var tuning = _cars["car.balanced_starter"]["stock"]
	var spec := _spec("sweeper", float(d["usage"]), Ctl.Style.DRIFT, float(d["a"]), tuning, Vector3.ZERO, 1.0, Runner.Backend.JOLT)
	spec.jolt_qualification_context = true
	var with_policy: Dictionary = await Runner.run_jolt(spec, _holder)
	var controlled: Dictionary = await Runner.run_jolt(_spec("sweeper", float(d["usage"]), Ctl.Style.DRIFT, float(d["a"]), tuning, Vector3.ZERO, 1.0, Runner.Backend.JOLT), _holder)
	c.check(bool(with_policy["clean"]) and bool(controlled["clean"]), "both DriveLab drift runs are clean")
	c.check(int(controlled["surge_triggers"]) == 1, "clean-exit DriveLab surge triggers once")
	c.check(int(with_policy["shadow_policy_grants_corrected_sign"]) == 1, "the same drift qualifies under SurgePolicy with nose-rotation-positive slip")
	c.check(int(with_policy["surge_triggers"]) == int(with_policy["shadow_policy_grants_corrected_sign"]), "DriveLab's own SurgePolicy grants the clean in-band drift (slip sign fixed)")
	c.check(int(with_policy["shadow_policy_grants_drivelab_sign"]) == 0, "the old CarState-sign sample would not qualify (shadow)")
	_findings["drivelab_surge_qualification"] = {
		"drivelab_policy_triggers": with_policy["surge_triggers"],
		"controlled_triggers": controlled["surge_triggers"],
		"shadow_grants_corrected_sign": with_policy["shadow_policy_grants_corrected_sign"],
		"shadow_grants_drivelab_sign": with_policy["shadow_policy_grants_drivelab_sign"],
		"note": "SurgePolicy expects nose-rotation-positive slip; DriveLab._surge_sample now negates the CarState-convention drift_slip_deg (fixed with tests/handling/drive_lab_surge_qualification.gd). The DriveLab-sign shadow shows the pre-fix convention.",
	}


# --- Route-local kinematic backend probe ------------------------------------


func _case_kinematic(c: Case) -> void:
	var course: Dictionary = SeededLab.load_course()
	c.check(bool(course.get("ok", false)), "committed Riviera slice loads")
	if not bool(course.get("ok", false)):
		return
	var tuning = _cars["car.balanced_starter"]["stock"]
	var built: Dictionary = SimulationScript.build(course["progress"], [{"participant_id": ROUTE_LOCAL_ID, "grid_slot": 0, "is_human": true}], {ROUTE_LOCAL_ID: tuning}, {
		"max_ticks": KINEMATIC_PROBE_TICKS + 10, "countdown_seconds": 0.0, "finish_policy": "standard",
		"safety_cap_seconds": 100.0, "drift_phase_revision": 1,
	})
	c.check(bool(built.get("ok", false)), "route-local RaceSimulation builds")
	if not bool(built.get("ok", false)):
		return
	var sim = built["simulation"]
	if sim.state.phase == RaceStateScript.Phase.GRID:
		sim.state.begin_countdown()
	var runtime = sim.cars[ROUTE_LOCAL_ID]
	runtime.distance_m = 0.5
	runtime.station_m = 0.5
	runtime.lateral_m = 0.0
	runtime.car.position_m = Vector2(0.0, 0.5)
	runtime.car.velocity_m_s = Vector2(0.0, 30.0)
	runtime.previous_forward_speed_m_s = 30.0
	var start_heading := _route_heading(sim, runtime.station_m)
	var max_heading_change := 0.0
	var max_lateral := 0.0
	var max_rel_heading := 0.0
	var over_limit_ticks := 0
	var max_demand := 0.0
	var ok := true
	var ticks := 0
	for tick in KINEMATIC_PROBE_TICKS:
		var result: Dictionary = sim._step_tick({ROUTE_LOCAL_ID: {"steer": 0.0, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}})
		if not bool(result.get("ok", false)):
			ok = false
			break
		ticks += 1
		var station: float = runtime.station_m
		if station >= sim.progress.lap_length_m - 20.0:
			break
		max_heading_change = maxf(max_heading_change, absf(wrapf(_route_heading(sim, station) - start_heading, -PI, PI)))
		max_lateral = maxf(max_lateral, absf(runtime.lateral_m))
		max_rel_heading = maxf(max_rel_heading, absf(runtime.car.heading_rad))
		var curvature := absf(float(sim._curvature_at(station))) / SimulationScript.CURVATURE_SCALE_M
		var demand: float = runtime.car.speed_m_s() * runtime.car.speed_m_s() * curvature
		max_demand = maxf(max_demand, demand)
		if demand > tuning.lateral_accel_grip_m_s2:
			over_limit_ticks += 1
	c.check(ok, "route-local ticks accepted")
	c.check(max_heading_change > deg_to_rad(20.0), "probe crosses curved route (%.1f degrees of route heading)" % rad_to_deg(max_heading_change))
	c.check(max_lateral < 1e-9 and max_rel_heading < 1e-9, "zero steer follows every bend: route curvature never reaches the motor")
	_findings["route_local_kinematic"] = {
		"ticks": ticks, "route_heading_change_deg": rad_to_deg(max_heading_change),
		"max_abs_lateral_m": max_lateral, "max_abs_route_relative_heading_deg": rad_to_deg(max_rel_heading),
		"max_lateral_demand_m_s2": max_demand, "ticks_above_grip_limit": over_limit_ticks,
		"grip_limit_m_s2": tuning.lateral_accel_grip_m_s2,
	}


func _route_heading(sim, station: float) -> float:
	var forward: Vector2 = sim._route_pose_at(station)["forward"]
	return atan2(forward.x, forward.y)


# --- Scratch coefficient candidates -----------------------------------------


## Scratch candidates. `chain` receives the mixed-chain rows' criteria as
## exploratory observations. Each candidate's grip runs must be trace-identical
## to the stock grip runs on all paired entries (drift-only fields).
func _case_proposals(fixtures: Case, chain: Case, track_ids: Array) -> void:
	var rows: Array = []
	for proposal in PROPOSALS:
		for track_id in track_ids:
			var c: Case = chain if track_id == Factory.MIXED_ID else fixtures
			for car_id in Cars.CAR_ORDER:
				var stock = _cars[car_id]["stock"]
				var variant = stock.copy()
				if proposal.has("drift_rotation_base"):
					variant.drift_rotation_base = float(proposal["drift_rotation_base"])
				if bool(proposal.get("drift_limit_eq_grip", false)):
					variant.lateral_accel_drift_m_s2 = variant.lateral_accel_grip_m_s2
				c.check(variant.is_valid(), "%s %s variant is a valid MotorTuning" % [proposal["id"], car_id])
				var base_cell: Dictionary = {}
				for item in _cells:
					if item["track"] == track_id and item["car_id"] == car_id and item["loadout"] == "stock" and item.has("pairs"):
						base_cell = item
				if base_cell.is_empty():
					continue
				var g: Dictionary = base_cell["grip_selected"]
				var stock_traces: Array = base_cell["grip_trace_sha256"]
				var identical := 0
				for k in stock_traces.size():
					var grip_check := Runner.run_motor(_spec(track_id, float(g["usage"]), Ctl.Style.GRIP, float(g["a"]), variant, PAIR_PERTURBATIONS[k], 0.0, Runner.Backend.MOTOR))
					if String(grip_check["trace_sha256"]) == String(stock_traces[k]):
						identical += 1
				c.check(identical == stock_traces.size(), "%s %s %s grip traces identical to stock on %d of %d paired entries" % [proposal["id"], track_id, car_id, identical, stock_traces.size()])
				var search := _search(track_id, Ctl.Style.DRIFT, variant)
				if search["selected"].is_empty():
					rows.append({"proposal": proposal["id"], "track": track_id, "car_id": car_id, "drift_found": false,
						"exploratory": c.exploratory, "grip_traces_identical": identical, "search_candidates": search["candidates"]})
					continue
				var stage := _paired_stage(track_id, stock, variant, [g], search["ranked"])
				var aggregate := _aggregate_pairs(stage["pairs"])
				rows.append({
					"proposal": proposal["id"], "track": track_id, "car_id": car_id, "drift_found": true,
					"exploratory": c.exploratory, "grip_traces_identical": identical,
					"search_candidates": search["candidates"],
					"selected": stage["drift"], "drift_fallbacks": stage["drift_fallbacks"],
					"clean_pairs": aggregate["clean_pairs"], "delta_pct_median": aggregate["delta_pct_median"],
					"stock_delta_pct_median": base_cell["pairs"]["delta_pct_median"],
					"drift_elapsed_median_s": aggregate["drift_elapsed_median_s"],
					"grip_elapsed_median_s": aggregate["grip_elapsed_median_s"],
					"band_held": aggregate["drift_band_held"],
				})
	_findings["scratch_proposals"] = {"definitions": PROPOSALS, "rows": rows}


# --- Helpers ----------------------------------------------------------------


static func _median(values: Array) -> float:
	var finite: Array = []
	for v in values:
		if is_finite(float(v)):
			finite.append(float(v))
	if finite.is_empty():
		return NAN
	finite.sort()
	var mid := finite.size() / 2
	return finite[mid] if finite.size() % 2 == 1 else (finite[mid - 1] + finite[mid]) * 0.5


static func _min(values: Array) -> float:
	var out := INF
	for v in values:
		if is_finite(float(v)):
			out = minf(out, float(v))
	return out if out != INF else NAN


static func _max(values: Array) -> float:
	var out := -INF
	for v in values:
		if is_finite(float(v)):
			out = maxf(out, float(v))
	return out if out != -INF else NAN


static func _json_safe(value: Variant) -> Variant:
	match typeof(value):
		TYPE_FLOAT:
			return value if is_finite(value) else null
		TYPE_DICTIONARY:
			var out := {}
			for key in value:
				out[str(key)] = _json_safe(value[key])
			return out
		TYPE_ARRAY:
			var out: Array = []
			for item in value:
				out.append(_json_safe(item))
			return out
		TYPE_VECTOR2:
			return [_json_safe(value.x), _json_safe(value.y)]
		TYPE_VECTOR3:
			return [_json_safe(value.x), _json_safe(value.y), _json_safe(value.z)]
		TYPE_STRING_NAME:
			return String(value)
		TYPE_OBJECT:
			return "<object>"
	return value
