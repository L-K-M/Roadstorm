extends SceneTree
## Bounded, offline Classic teacher capture through the committed bridge.

const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Planner := preload("res://src/race/classic_planner.gd")

const DEFAULT_OUTPUT := "res://tools/demonstration_lab/classic_demonstrations.jsonl"
const DEFAULT_STEPS := 100
const MIN_TRANSITIONS := 20000
# Nine seeds keep the 24,300-transition corpus below GitHub's 100 MB limit.
const SEEDS := [1101, 2202, 3303, 4404, 5505, 6606, 1707, 1808, 1909]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const SPLIT_NAMES := ["train", "validation", "evaluation"]


class Collector extends RefCounted:
	var coverage: Dictionary = {}
	var decisions: Dictionary = {}
	var endings: Dictionary = {}
	var refusals := 0
	var rejected_steps := 0
	var contract_failures := 0
	var scenario_decisions: Dictionary = {}
	var incomplete_scenarios: Array[Dictionary] = []

	func _place(p_bridge: RaceTrainingBridge, p_station: float, p_lateral: float, p_speed: float) -> void:
		var runtime: RaceSimulation.CarRuntime = p_bridge.simulation.cars[p_bridge.training_id]
		runtime.station_m = p_station
		runtime.distance_m = p_station
		runtime.lateral_m = p_lateral
		runtime.car.position_m = Vector2(p_lateral, p_station)
		runtime.car.velocity_m_s = Vector2(0.0, p_speed)
		runtime.car.heading_rad = 0.0
		runtime.car.valid_progress_m = p_station
		var participant := p_bridge.simulation.state.participant(p_bridge.training_id)
		participant._progress_m = p_station
		while true:
			var gate: CourseProgress.Gate = p_bridge.simulation.progress.gate(participant.next_gate_index)
			if gate == null or float(gate.station_s) > p_station:
				break
			participant._next_gate_index += 1

	## Arrange deterministic, bounded traffic through public committed runtime
	## records. No observations, actions or planner decisions are synthesized.
	func scenario(p_seed: int, p_difficulty: String, p_personality: String, p_family: String, p_steps: int) -> Array[Dictionary]:
		var options := {"difficulty": p_difficulty, "max_ticks": 36000,
			"countdown_seconds": 0.0, "safety_cap_seconds": 600.0}
		var made := Fixture.make_bridge(1000.0, options)
		if not bool(made.get("ok", false)):
			push_error("fixture failed: %s" % made.get("error", "unknown"))
			refusals += 1
			return []
		var bridge: RaceTrainingBridge = made["bridge"]
		var reset := bridge.reset(p_seed)
		if not bool(reset.get("ok", false)):
			push_error("reset failed: %s" % reset)
			refusals += 1
			return []
		var station: float = [180.0, 420.0, 650.0][p_seed % 3]
		var width := float(bridge.simulation._frame_at(station)["width_m"])
		var lateral := 0.0
		match p_family:
			"slower_lead", "faster_pursuer":
				lateral = -1.2 if p_seed % 2 == 0 else 1.2
			"off_line_recovery":
				lateral = (width - 1.8) * 0.5 - 0.5 + 0.8
		_place(bridge, station, lateral, 22.0)
		var others: Array = bridge.simulation.cars.keys()
		others.erase(bridge.training_id)
		others.sort()
		var traffic_index := 0
		for id in others:
			var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[id]
			# Keep at least two neighbours in range to exercise occupied-slot features.
			# The bridge's 100 m road-sample overlap was fixed in e0d0095; absent-slot
			# exposure is not a known product limitation.
			var gap := 24.0 + traffic_index * 6.0
			var speed := 18.0
			var other_lateral := 0.0
			if traffic_index == 0 and p_family == "slower_lead":
				gap = 18.0
				speed = 10.0
				other_lateral = -lateral
			elif p_family == "faster_pursuer":
				# Other traffic stays behind too, leaving the pursuer branch reachable.
				gap = -12.0 - traffic_index * 8.0
				speed = 32.0 if traffic_index == 0 else 24.0
				other_lateral = -lateral if traffic_index == 0 else 0.0
			runtime.station_m = fmod(station + gap, 1000.0)
			runtime.distance_m = station + gap
			runtime.lateral_m = other_lateral
			runtime.car.position_m = Vector2(other_lateral, runtime.station_m)
			runtime.car.velocity_m_s = Vector2(0.0, speed)
			runtime.car.heading_rad = 0.0
			runtime.car.valid_progress_m = runtime.distance_m
			var participant := bridge.simulation.state.participant(str(id))
			participant._progress_m = runtime.distance_m
			traffic_index += 1
		# reset() cached the grid observation before these placements. Refresh the
		# tick-zero traffic snapshot, then read observation() afresh. step() records
		# every subsequent tick itself; never reuse reset()'s cached observation.
		bridge._record_traffic()
		var planner := Planner.new()
		var personality := Planner.Personality.BALANCED
		match p_personality:
			"cautious": personality = Planner.Personality.CAUTIOUS
			"assertive": personality = Planner.Personality.ASSERTIVE
		var top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)
		var context := {"road_width_m": width, "car_width_m": 1.8, "top_speed_m_s": top_speed, "usable_half_width_m": width * 0.5}
		var out: Array[Dictionary] = []
		var key := "%s/%s" % [p_difficulty, p_personality]
		var group := "%d/%s" % [p_seed, p_family]
		coverage[key] = int(coverage.get(key, 0))
		var scenario_key := "%s/%s" % [group, key]
		scenario_decisions[scenario_key] = {}
		for _index in range(p_steps):
			if bridge.terminal:
				break
			var observation: Dictionary = bridge.observation()
			context["road_width_m"] = float(observation["raw_inputs"]["14"])
			context["usable_half_width_m"] = context["road_width_m"] * 0.5
			var classic := Planner.ClassicObservation.from_record(observation, context)
			var plan := planner.plan(classic, personality)
			if plan.command == null or plan.refusal_label != "none":
				push_error("teacher refusal %s: %s" % [plan.refusal_label, plan.refusal_detail])
				refusals += 1
				break
			var command = plan.command
			var action := [command.steer, command.throttle * 2.0 - 1.0,
				command.brake * 2.0 - 1.0, command.handbrake * 2.0 - 1.0]
			var result := bridge.step(action)
			if not bool(result.get("ok", false)):
				rejected_steps += 1
				break
			var record := {
				"schema": Contract.SCHEMA, "scenario_seed": p_seed,
				"scenario_id": group, "scenario_family": p_family,
				"difficulty": p_difficulty, "personality": p_personality,
				"tick": int(observation["sampled_tick"]), "episode_step": bridge.episode_steps - 1,
				"observation": observation, "action": action, "reward": result["reward"],
				"reward_details": result["reward_details"], "next_observation": result["observation"],
				"terminated": result["terminated"], "truncated": result["truncated"],
				"termination_reason": result["termination_reason"],
				"planner_decision": plan.decision, "planner_refusal": plan.refusal_label,
				"teacher": "classic_planner_%s_over_race_training_bridge" % Planner.PLANNER_VERSION,
			}
			var error := Contract.validate(record)
			if not error.is_empty():
				push_error("corpus contract at step %d: %s" % [bridge.episode_steps, error])
				contract_failures += 1
				return []
			out.append(record)
			coverage[key] = int(coverage[key]) + 1
			decisions[plan.decision] = int(decisions.get(plan.decision, 0)) + 1
			var counts: Dictionary = scenario_decisions[scenario_key]
			counts[plan.decision] = int(counts.get(plan.decision, 0)) + 1
			if bridge.terminal:
				var ending := "finished" if bool(result["terminated"]) else "truncated"
				endings[ending] = int(endings.get(ending, 0)) + 1
		if out.size() != p_steps:
			incomplete_scenarios.append({"scenario": scenario_key, "transitions": out.size(), "expected": p_steps})
		return out


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var output := DEFAULT_OUTPUT
	var steps := DEFAULT_STEPS
	var index := 0
	while index < args.size():
		if index + 1 >= args.size():
			push_error("missing argument value")
			quit(2); return
		match args[index]:
			"--output": output = args[index + 1]; index += 2
			"--steps": steps = int(args[index + 1]); index += 2
			_: push_error("unknown argument " + args[index]); quit(2); return
	if steps < 1 or steps > 1000:
		push_error("--steps must be in 1..1000")
		quit(2); return
	var collector := Collector.new()
	var committed_hash := Contract.file_sha256(DEFAULT_OUTPUT)
	var file := FileAccess.open(output, FileAccess.WRITE)
	if file == null:
		push_error("cannot write corpus: " + output)
		quit(1); return
	var groups: Array[Dictionary] = []
	for seed in SEEDS:
		for family in FAMILIES:
			groups.append({"id": "%d/%s" % [seed, family], "seed": seed, "family": family,
				"rank": Contract.string_sha256("%d/%s" % [seed, family])})
	groups.sort_custom(func(a, b): return String(a["rank"]) < String(b["rank"]))
	# Rank whole seeds and assign each seed to exactly one split. Every family
	# stays with its seed, so no scenario seed leaks across split boundaries.
	var seed_groups := {}
	for group in groups:
		if not seed_groups.has(group["seed"]):
			seed_groups[group["seed"]] = {"seed": group["seed"], "rank": Contract.string_sha256(str(group["seed"]))}
	var ranked_seeds := seed_groups.values()
	ranked_seeds.sort_custom(func(a, b): return String(a["rank"]) < String(b["rank"]))
	var seed_splits := {}
	for rank in range(ranked_seeds.size()):
		seed_splits[ranked_seeds[rank]["seed"]] = rank % SPLIT_NAMES.size()
	var assignments := {}
	for group in groups:
		assignments[group["id"]] = SPLIT_NAMES[int(seed_splits[group["seed"]])]
	var manifest := {"schema": "roadstorm.demonstrations.splits.v3", "method": "whole seeds ranked by SHA-256(seed), round-robin split owner, all families kept with their seed; seeds and seed/family groups are split-disjoint",
		"groups": {}, "splits": {}}
	for name in SPLIT_NAMES:
		manifest["splits"][name] = {"path": "res://tools/demonstration_lab/" + output.get_file() + "." + name + ".jsonl", "transitions": 0,
			"groups": [], "scenario_seeds": [], "difficulty_personality_counts": {}, "scenario_family_counts": {}}
	var files := {}
	for name in SPLIT_NAMES:
		files[name] = FileAccess.open(output + "." + name + ".jsonl", FileAccess.WRITE)
		if files[name] == null:
			push_error("cannot write split: " + name)
			quit(1); return
	var count := 0
	var generation_failed := false
	for seed in SEEDS:
		for family in FAMILIES:
			var group := "%d/%s" % [seed, family]
			manifest["groups"][group] = {"scenario_seed": seed, "scenario_family": family,
				"rank_sha256": Contract.string_sha256(group), "split": assignments[group]}
			for difficulty in DIFFICULTIES:
				for personality in PERSONALITIES:
					var records := collector.scenario(seed, difficulty, personality, family, steps)
					var split_name := String(assignments[group])
					var split: Dictionary = manifest["splits"][split_name]
					for record in records:
						var line := JSON.stringify(record, "", true, true)
						file.store_line(line)
						files[split_name].store_line(line)
						count += 1
						split["transitions"] = int(split["transitions"]) + 1
						var pair := "%s/%s" % [difficulty, personality]
						var pairs: Dictionary = split["difficulty_personality_counts"]
						pairs[pair] = int(pairs.get(pair, 0)) + 1
						var families: Dictionary = split["scenario_family_counts"]
						families[family] = int(families.get(family, 0)) + 1
					print("DEMONSTRATION_SCENARIO group=%s difficulty=%s personality=%s transitions=%d split=%s" % [group, difficulty, personality, records.size(), assignments[group]])
	for name in SPLIT_NAMES:
		files[name].close()
	file.close()
	generation_failed = FileAccess.get_file_as_bytes(output).size() >= 100000000 or collector.contract_failures > 0 or collector.refusals > 0 or collector.rejected_steps > 0 or not collector.incomplete_scenarios.is_empty()
	for name in SPLIT_NAMES:
		var split: Dictionary = manifest["splits"][name]
		split["corpus_sha256"] = Contract.file_sha256(String(split["path"]))
		split["corpus_bytes"] = FileAccess.get_file_as_bytes(String(split["path"])).size()
		for group in manifest["groups"]:
			if String(manifest["groups"][group]["split"]) == name:
				split["groups"].append(group)
				split["scenario_seeds"].append(int(manifest["groups"][group]["scenario_seed"]))
		split["groups"].sort()
		var unique_seeds := {}
		for seed in split["scenario_seeds"]:
			unique_seeds[seed] = true
		split["scenario_seeds"] = unique_seeds.keys()
		split["scenario_seeds"].sort()
	var generated_hash := Contract.file_sha256(output)
	var summary := {"schema": Contract.SCHEMA, "output": output, "transitions": count,
		"corpus_sha256": generated_hash, "corpus_bytes": FileAccess.get_file_as_bytes(output).size(),
		"steps_per_scenario_cap": steps, "scenario_group_count": groups.size(),
		"scenario_count": groups.size() * DIFFICULTIES.size() * PERSONALITIES.size(),
		"coverage": collector.coverage, "decisions": collector.decisions, "endings": collector.endings,
		"teacher_refusals": collector.refusals, "rejected_steps": collector.rejected_steps,
		"contract_failures": collector.contract_failures, "committed_corpus_sha256": committed_hash,
		"scenario_decisions": collector.scenario_decisions,
		"incomplete_scenarios": collector.incomplete_scenarios,
		"opportunity_gaps": _opportunity_gaps(collector.scenario_decisions),
		"manifest": manifest, "godot": Engine.get_version_info()}
	var meta := FileAccess.open(output + ".meta.json", FileAccess.WRITE)
	meta.store_string(JSON.stringify(summary, "\t"))
	meta.close()
	print("DEMONSTRATION_GENERATION_SUMMARY " + JSON.stringify(summary))
	quit(0 if count >= MIN_TRANSITIONS and not generation_failed else 1)


func _opportunity_gaps(p_scenario_decisions: Dictionary) -> Array[Dictionary]:
	var expected := {"slower_lead": ["overtake_left", "overtake_right"],
		"faster_pursuer": ["defend"], "off_line_recovery": ["recover"]}
	var gaps: Array[Dictionary] = []
	for scenario in p_scenario_decisions:
		var family: String = String(scenario).split("/")[1]
		var counts: Dictionary = p_scenario_decisions[scenario]
		for decision in expected[family]:
			if int(counts.get(decision, 0)) == 0:
				gaps.append({"scenario": scenario, "family": family, "missing_decision": decision})
	return gaps
