extends SceneTree
## Bounded, offline Classic teacher capture through the committed bridge.

const Contract := preload("res://tools/demonstration_lab/corpus_contract.gd")
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const Planner := preload("res://src/race/classic_planner.gd")

const DEFAULT_OUTPUT := "res://tools/demonstration_lab/classic_demonstrations.jsonl"
const DEFAULT_STEPS := 120
const SEEDS := [1101, 2202, 3303]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const DIFFICULTIES := ["rookie", "racer", "expert"]


class Collector extends RefCounted:
	var records: Array[Dictionary] = []
	var coverage: Dictionary = {}
	var decisions: Dictionary = {}
	var endings: Dictionary = {}
	var refusals := 0
	var rejected_steps := 0

	func scenario(p_seed: int, p_difficulty: String, p_personality: String, p_steps: int) -> Array[Dictionary]:
		var options := {"difficulty": p_difficulty, "max_ticks": 36000,
			"countdown_seconds": 0.0, "safety_cap_seconds": 600.0}
		var made := Fixture.make_bridge(1000.0, options)
		if not bool(made.get("ok", false)):
			push_error("fixture failed: %s" % made.get("error", "unknown"))
			return []
		var bridge: RaceTrainingBridge = made["bridge"]
		var reset := bridge.reset(p_seed)
		if not bool(reset.get("ok", false)):
			push_error("reset failed: %s" % reset)
			return []
		var planner := Planner.new()
		var personality := Planner.Personality.BALANCED
		match p_personality:
			"cautious": personality = Planner.Personality.CAUTIOUS
			"assertive": personality = Planner.Personality.ASSERTIVE
		var runtime: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
		var top_speed := float(bridge.tuning_by_id[bridge.training_id].acceleration_curve.back().speed_m_s)
		var context := {"road_width_m": float(bridge.simulation._frame_at(runtime.station_m)["width_m"]),
			"car_width_m": 1.8, "top_speed_m_s": top_speed, "usable_half_width_m": 0.0}
		var out: Array[Dictionary] = []
		var key := "%s/%s" % [p_difficulty, p_personality]
		coverage[key] = int(coverage.get(key, 0))
		for _index in range(p_steps):
			if bridge.terminal:
				break
			var observation: Dictionary = bridge.observation()
			context["road_width_m"] = float(observation["raw_inputs"]["14"])
			context["usable_half_width_m"] = context["road_width_m"] * 0.5
			var classic := Planner.ClassicObservation.from_record(observation, context)
			var plan := planner.plan(classic, personality)
			if plan.command == null:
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
				push_error("corpus contract: %s refusal=%s detail=%s" % [error, plan.refusal_label, plan.refusal_detail])
				return []
			out.append(record)
			coverage[key] = int(coverage[key]) + 1
			decisions[plan.decision] = int(decisions.get(plan.decision, 0)) + 1
			if bridge.terminal:
				var ending := "finished" if bool(result["terminated"]) else "truncated"
				endings[ending] = int(endings.get(ending, 0)) + 1
		return out


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	var output := DEFAULT_OUTPUT
	var steps := DEFAULT_STEPS
	var index := 0
	while index < args.size():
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
	for seed in SEEDS:
		for difficulty in DIFFICULTIES:
			for personality in PERSONALITIES:
				var records := collector.scenario(seed, difficulty, personality, steps)
				for record in records:
					file.store_line(JSON.stringify(record))
				print("DEMONSTRATION_SCENARIO seed=%d difficulty=%s personality=%s transitions=%d" % [seed, difficulty, personality, records.size()])
	file.close()
	var count := 0
	for key in collector.coverage:
		count += int(collector.coverage[key])
	var generated_hash := Contract.file_sha256(output)
	var summary := {"schema": Contract.SCHEMA, "output": output, "transitions": count,
		"corpus_sha256": generated_hash, "corpus_bytes": FileAccess.get_file_as_bytes(output).size(),
		"steps_per_scenario_cap": steps, "scenario_count": 27, "coverage": collector.coverage,
		"decisions": collector.decisions, "endings": collector.endings,
		"teacher_refusals": collector.refusals, "rejected_steps": collector.rejected_steps,
		"committed_corpus_sha256": committed_hash,
		"godot": Engine.get_version_info()}
	var meta := FileAccess.open(output + ".meta.json", FileAccess.WRITE)
	meta.store_string(JSON.stringify(summary, "\t"))
	meta.close()
	print("DEMONSTRATION_GENERATION_SUMMARY " + JSON.stringify(summary))
	quit(0 if count > 0 and collector.refusals == 0 and collector.rejected_steps == 0 else 1)
