extends SceneTree
## Full closed-loop M4.5 matrix. Kinematic evidence, not contact/gameplay proof.

const Lab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const RaceSimulation := preload("res://src/race/race_simulation.gd")

const STANDARD_DEADLINE_S := 45.0
const MIN_ACCEPTANCE_SEEDS := 100
const MAX_HOTSPOT_RATE := 0.02
const MAX_MEAN_RESETS := 0.1
const PERSONALITIES := ["cautious", "balanced", "assertive"]
var source_sha := ""
var seed_start := 1000
var seed_count := 1
var mode := "both"
var output_path := ""
var elapsed_ms := 0
var progress: CourseProgress.Progress
var course_identity: Dictionary = {}


func _initialize() -> void:
	source_sha = _value("--source-sha", "private-archive")
	seed_start = int(_value("--seed-start", "1000"))
	seed_count = int(_value("--seeds", "1"))
	mode = _value("--mode", "both")
	output_path = _value("--output", "")
	if seed_start < 0 or seed_count < 1 or seed_count > 100000 or not mode in ["mechanical", "deadline", "both"]:
		printerr("FULL_LOOP_MATRIX refused: invalid range/mode")
		quit(2)
		return
	var started := Time.get_ticks_msec()
	var loaded := Lab.load_full_course()
	if not bool(loaded.get("ok", false)):
		printerr("FULL_LOOP_MATRIX refused: ", loaded.get("error", "course failed"))
		quit(2)
		return
	progress = loaded["progress"]
	course_identity = loaded["identity"]
	var recipes := Lab.load_recipes()
	if not bool(recipes.get("ok", false)):
		printerr("FULL_LOOP_MATRIX refused: ", recipes.get("error", "recipes failed"))
		quit(2)
		return
	var records: Array = []
	var failed := false
	for seed in range(seed_start, seed_start + seed_count):
		var row := _run_seed(progress, recipes["tuning"], seed, mode)
		records.append(row)
		var line := "FULL_LOOP_SEED " + JSON.stringify(row)
		print(line)
		if not bool(row.get("ok", false)):
			failed = true
			break
	var summary := summarize(records, seed_count, mode, seed_start, source_sha, course_identity)
	elapsed_ms = Time.get_ticks_msec() - started
	summary["elapsed_ms"] = elapsed_ms
	summary["input_hashes"] = _hashes()
	if not output_path.is_empty():
		var file := FileAccess.open(output_path, FileAccess.WRITE)
		if file == null:
			printerr("FULL_LOOP_MATRIX refused: cannot write output")
			quit(2)
			return
		file.store_string(JSON.stringify(summary, "\t", true, true))
		file.close()
	print("FULL_LOOP_MATRIX ", JSON.stringify(summary))
	var exit_code := 1
	if not failed and bool(summary.get("run_ok", false)):
		exit_code = 0 if bool(summary.get("acceptance_pass", false)) or bool(summary.get("smoke_pass", false)) else 1
	else:
		exit_code = 2
	print("FULL_LOOP_EXIT ", exit_code)
	quit(exit_code)


func _value(key: String, fallback: String) -> String:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with(key + "="):
			return argument.trim_prefix(key + "=")
	return fallback


func _hashes() -> Dictionary:
	var paths := [
		"res://content/courses/riviera_run.json", "res://src/race/race_simulation.gd",
		"res://tools/seeded_race_lab/seeded_race_lab.gd", "res://tools/seeded_race_lab/full_loop_lab.gd",
	]
	var out := {}
	for path in paths:
		out[path.trim_prefix("res://")] = FileAccess.get_sha256(path)
	for name in ["sparrow", "comet", "slidewinder"]:
		var path := "res://content/cars/starter/%s.json" % name
		out[path.trim_prefix("res://")] = FileAccess.get_sha256(path)
	return out


func _run_seed(p_progress: CourseProgress.Progress, p_tuning: Dictionary, seed: int, pass_mode: String) -> Dictionary:
	var row := {"ok": true, "seed": seed, "participants": Lab.full_participants(seed)}
	var mechanical: Dictionary = {}
	var deadline: Dictionary = {}
	if pass_mode in ["mechanical", "both"]:
		mechanical = _run_pass(p_progress, p_tuning, seed, false)
		row["mechanical"] = mechanical
	if pass_mode == "deadline":
		# A standalone deadline pass still gets its own lab-driver reference run.
		mechanical = _run_pass(p_progress, p_tuning, seed, false)
		row["reference"] = reference_summary(mechanical)
	if pass_mode in ["deadline", "both"]:
		var reference := reference_summary(mechanical)
		deadline = _run_pass(p_progress, p_tuning, seed, true, float(reference["winner_seconds"]))
		deadline["reference"] = reference
		deadline["standard_deadline_seconds"] = STANDARD_DEADLINE_S
		deadline["safety_cap_seconds"] = float(reference["safety_cap_seconds"])
		deadline["standard_pass"] = bool(deadline["ok"])
		deadline["cap_pass"] = bool(deadline["ok"])
		for race in deadline["difficulties"]:
			deadline["standard_pass"] = deadline["standard_pass"] and bool(race.get("completed", false)) and int(race.get("standard_deadline_dnfs", -1)) == 0 and int(race.get("deadlock_cars", -1)) == 0
			deadline["cap_pass"] = deadline["cap_pass"] and bool(race.get("completed", false)) and int(race.get("safety_cap_dnfs", -1)) == 0 and int(race.get("deadlock_cars", -1)) == 0
		row["deadline"] = deadline
	return row


func _run_pass(p_progress: CourseProgress.Progress, p_tuning: Dictionary, seed: int, deadlines: bool, reference_seconds: float = 0.0) -> Dictionary:
	var difficulties: Array = []
	var ok := true
	for difficulty in Lab.DIFFICULTIES:
		# RaceState resolves these policy names at the build boundary.
		var options := {
			"seed": seed, "difficulty": difficulty, "laps": 1, "countdown_seconds": 3.0,
			"finish_policy": "standard" if deadlines else "none",
		}
		options["standard_deadline_seconds"] = STANDARD_DEADLINE_S
		options["reference_event_seconds"] = reference_seconds
		options["safety_cap_seconds"] = maxf(600.0, 3.0 * reference_seconds)
		options["max_ticks"] = int(options["safety_cap_seconds"] * 60.0) + 180
		options["seeded_grid"] = true
		var built := RaceSimulation.build(p_progress, Lab.full_participants(seed), p_tuning, options)
		if not bool(built.get("ok", false)):
			difficulties.append({"difficulty": difficulty, "ok": false, "error": str(built.get("error", "build failed"))})
			ok = false
			continue
		var sim: RaceSimulation = built["simulation"]
		var result := sim.run()
		if not bool(result.get("ok", false)):
			difficulties.append({"difficulty": difficulty, "ok": false, "error": str(result.get("error", "run failed"))})
			ok = false
			continue
		var record := summarize_race(sim, result, p_progress.gate_count)
		record["difficulty"] = difficulty
		record["ok"] = true
		record["digest"] = result["digest"]
		record["reference_event_seconds"] = reference_seconds
		record["safety_cap_seconds"] = options["safety_cap_seconds"]
		record["finish_policy"] = sim.state.finish_policy_name
		record["entries"] = result["results"]["entries"]
		difficulties.append(record)
	return {"ok": ok, "difficulties": difficulties}


func summarize_race(sim: RaceSimulation, result: Dictionary, gate_count: int) -> Dictionary:
	var recovery_by_gate: Array = []
	for index in range(gate_count):
		recovery_by_gate.append(0)
	var resets_by_car := {}
	var proximity_by_car := {}
	var last_resets := {}
	var wrong_way_ticks := 0
	var proximity_pair_ticks := 0
	for id in sim.cars:
		resets_by_car[id] = 0
		proximity_by_car[id] = 0
		last_resets[id] = 0
	for tick in result["telemetry"]:
		proximity_pair_ticks += (tick["proximity_pairs"] as Array).size()
		for pair in tick["proximity_pairs"]:
			for id in pair:
				proximity_by_car[id] += 1
		for id in tick["cars"]:
			var car: Dictionary = tick["cars"][id]
			if bool(car["rules"].get("wrong_way", false)):
				wrong_way_ticks += 1
			var resets := int(car["recovery_count"])
			if resets > last_resets[id]:
				# Use pre-commit rules progress: state.next_gate_index has already
				# advanced when post-race telemetry is scanned.
				var gate_index := _next_gate_at(sim, float(car["rules"].get("progress_m", 0.0)))
				if gate_index >= 0 and gate_index < gate_count:
					recovery_by_gate[gate_index] += resets - last_resets[id]
				resets_by_car[id] += resets - last_resets[id]
				last_resets[id] = resets
	var entries: Array = result["results"]["entries"]
	var deadline_dnfs := 0
	var cap_dnfs := 0
	var deadlock_cars := 0
	var finishers := 0
	var finish_seconds: Array = []
	for entry in entries:
		if entry["status"] == "finished":
			finishers += 1
			finish_seconds.append(float(entry["finish_time_s"]))
		else:
			deadlock_cars += 1
			if str(entry["dnf_reason"]) == "deadline":
				deadline_dnfs += 1
			if str(entry["dnf_reason"]) == "safety_cap":
				cap_dnfs += 1
	finish_seconds.sort()
	var total_resets := 0
	for id in resets_by_car:
		total_resets += resets_by_car[id]
	return {
		"completed": result["completed"], "deadlocked": not result["completed"],
		"finishers": finishers, "finish_rate": float(finishers) / 8.0,
		"dnfs": result["dnf_count"], "standard_deadline_dnfs": deadline_dnfs,
		"safety_cap_dnfs": cap_dnfs, "deadlock_cars": deadlock_cars,
		"total_resets": total_resets, "mean_resets_per_car": float(total_resets) / 8.0,
		"recovery_by_gate": recovery_by_gate, "resets_by_car": resets_by_car,
		"proximity_pair_ticks": proximity_pair_ticks, "proximity_by_car": proximity_by_car,
		"wrong_way_ticks": wrong_way_ticks, "winner_seconds": finish_seconds[0] if not finish_seconds.is_empty() else 0.0,
		"race_ticks": sim.state.race_ticks,
	}


static func _next_gate_at(sim: RaceSimulation, at_progress: float) -> int:
	for index in range(sim.progress.gate_count):
		if float(sim.progress.gate(index).station_s) >= at_progress - 0.001:
			return index
	return -1


func reference_summary(p_mechanical: Dictionary) -> Dictionary:
	var winners: Array = []
	for row in p_mechanical.get("difficulties", []):
		if bool(row.get("ok", false)) and bool(row.get("completed", false)) and int(row.get("finishers", 0)) > 0:
			winners.append(float(row["winner_seconds"]))
	winners.sort()
	if winners.is_empty():
		return {"winner_seconds": 0.0, "safety_cap_seconds": 600.0}
	var reference: float = winners[0]
	return {"winner_seconds": reference, "safety_cap_seconds": maxf(600.0, 3.0 * reference), "basis": "fastest full-loop lab-driver winner across difficulties"}


static func summarize(records: Array, requested: int, pass_mode: String, start_seed: int, sha: String, identity: Dictionary) -> Dictionary:
	var summary := {
		"schema": "roadstorm.m45.full_loop_matrix.v1", "ok": records.size() == requested,
		"run_ok": records.size() == requested and records.all(func(record: Dictionary) -> bool: return bool(record.get("ok", false))),
		"route": "riviera_full", "sampling_m": 8.0, "gate_spacing_m": 80.0,
		"closed": true, "mode": pass_mode, "seed_start": start_seed,
		"requested_seeds_per_difficulty": requested, "source_sha": sha,
		"course": identity, "records": records, "mechanical": aggregate(records, false),
		"kinematic_caveat": "Route-local kinematic simulation; proximity telemetry only, no Jolt/contact forces or gameplay approval.",
	}
	var mechanical: Dictionary = summary["mechanical"]
	var deadline: Dictionary = aggregate(records, true)
	summary["deadline"] = deadline
	summary["standard_deadline_seconds"] = STANDARD_DEADLINE_S
	var acceptance_ready := requested >= MIN_ACCEPTANCE_SEEDS and pass_mode == "both"
	# Metric passes are meaningful for smoke shards too. Acceptance additionally
	# requires 100 seeds and the combined two-pass matrix.
	mechanical["metrics_pass"] = mechanical_gate(mechanical)
	mechanical["gate_pass"] = mechanical["metrics_pass"] and acceptance_ready
	deadline["cap_pass"] = cap_gate(deadline)
	deadline["standard_pass"] = deadline["cap_pass"] and int(deadline["standard_deadline_dnfs"]) == 0
	mechanical["gate_thresholds"] = {"finish_rate": Lab.MIN_MECHANICAL_FINISH_RATE, "hotspot_rate": MAX_HOTSPOT_RATE, "mean_resets_per_car": MAX_MEAN_RESETS}
	summary["acceptance_pass"] = acceptance_ready and bool(mechanical["metrics_pass"]) and bool(deadline["cap_pass"])
	summary["smoke_pass"] = requested < MIN_ACCEPTANCE_SEEDS and bool(summary["run_ok"]) and bool(mechanical["metrics_pass"]) and bool(deadline["cap_pass"])
	summary["standard_pass"] = bool(deadline["standard_pass"])
	summary["cap_pass"] = bool(deadline["cap_pass"])
	return summary


static func aggregate(records: Array, deadline_pass: bool) -> Dictionary:
	var out := {"difficulties": [], "total_recoveries": 0, "total_entries": 0, "total_proximity_pair_ticks": 0, "total_wrong_way_ticks": 0, "standard_deadline_dnfs": 0, "safety_cap_dnfs": 0, "deadlock_cars": 0, "deadlocks": 0}
	for difficulty in Lab.DIFFICULTIES:
		var rows := []
		for record in records:
			if deadline_pass:
				for row in (record.get("deadline", {}).get("difficulties", []) as Array):
					if row.get("difficulty", "") == difficulty:
						rows.append(row)
			else:
				for row in (record.get("mechanical", {}).get("difficulties", []) as Array):
					if row.get("difficulty", "") == difficulty:
						rows.append(row)
		var gate_count := 0
		for row in rows:
			if row.has("recovery_by_gate"):
				gate_count = maxi(gate_count, (row["recovery_by_gate"] as Array).size())
		var histogram: Array = []
		for index in range(gate_count):
			histogram.append(0)
		var car_resets := {}
		var car_proximity := {}
		var completed := 0
		var finishers := 0
		var resets := 0
		var entries := 0
		var deadlines := 0
		var caps := 0
		var deadlocks := 0
		var deadlock_cars := 0
		var proximity := 0
		var wrong_way := 0
		for row in rows:
			if not bool(row.get("ok", false)):
				deadlocks += 1
				continue
			completed += 1 if bool(row.get("completed", false)) else 0
			deadlocks += 0 if bool(row.get("completed", false)) else 1
			finishers += int(row.get("finishers", 0))
			entries += 8
			resets += int(row.get("total_resets", 0))
			deadlines += int(row.get("standard_deadline_dnfs", 0))
			caps += int(row.get("safety_cap_dnfs", 0))
			deadlock_cars += int(row.get("deadlock_cars", 0))
			proximity += int(row.get("proximity_pair_ticks", 0))
			wrong_way += int(row.get("wrong_way_ticks", 0))
			for index in range((row.get("recovery_by_gate", []) as Array).size()):
				histogram[index] += int(row["recovery_by_gate"][index])
			for id in row.get("resets_by_car", {}):
				car_resets[id] = int(car_resets.get(id, 0)) + int(row["resets_by_car"][id])
			for id in row.get("proximity_by_car", {}):
				car_proximity[id] = int(car_proximity.get(id, 0)) + int(row["proximity_by_car"][id])
		var max_hotspot := 0
		for index in range(histogram.size()):
			max_hotspot = maxi(max_hotspot, histogram[index])
		out["difficulties"].append({
			"difficulty": difficulty, "races": rows.size(), "completed": completed,
			"deadlocks": deadlocks, "entries": entries, "finishers": finishers,
			"finish_rate": float(finishers) / float(entries) if entries > 0 else 0.0,
			"total_recoveries": resets, "mean_resets_per_car": float(resets) / float(entries) if entries > 0 else 0.0,
			"recovery_by_gate": histogram, "hotspot_gate": histogram.find(max_hotspot),
			"hotspot_rate_of_entries": float(max_hotspot) / float(entries) if entries > 0 else 0.0,
			"resets_by_car": car_resets, "proximity_pair_ticks": proximity,
			"proximity_by_car": car_proximity, "wrong_way_ticks": wrong_way,
			"standard_deadline_dnfs": deadlines, "safety_cap_dnfs": caps,
			"deadlock_cars": deadlock_cars,
		})
		out["total_recoveries"] += resets
		out["total_entries"] += entries
		out["total_proximity_pair_ticks"] += proximity
		out["total_wrong_way_ticks"] += wrong_way
		out["standard_deadline_dnfs"] += deadlines
		out["safety_cap_dnfs"] += caps
		out["deadlock_cars"] += deadlock_cars
		out["deadlocks"] += deadlocks
	return out


static func mechanical_gate(p_aggregate: Dictionary) -> bool:
	var races := 0
	for row in p_aggregate["difficulties"]:
		races += int(row["races"])
		if int(row["deadlocks"]) != 0 or int(row["finishers"]) < 1:
			return false
		if float(row["finish_rate"]) < Lab.MIN_MECHANICAL_FINISH_RATE:
			return false
		if float(row["mean_resets_per_car"]) >= MAX_MEAN_RESETS:
			return false
		if float(row["hotspot_rate_of_entries"]) > MAX_HOTSPOT_RATE:
			return false
	return races > 0


static func cap_gate(p_aggregate: Dictionary) -> bool:
	var races := 0
	for row in p_aggregate["difficulties"]:
		races += int(row["races"])
		if int(row["deadlocks"]) != 0 or int(row["safety_cap_dnfs"]) != 0 or int(row["deadlock_cars"]) != 0:
			return false
	return races > 0
