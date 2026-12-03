extends SceneTree
# Development-only regular-file stdin adapter for the committed bridge protocol.
# Godot cannot consume an interactive pipe on this host. The Python parent appends
# one bounded JSONL request at a time and waits for its response before continuing.
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const MAX_LINE_BYTES := 1048576

var bridge: RaceTrainingBridge
var raw_bridge: RaceTrainingBridge
var intent_bridge: RaceTrainingBridge
var next_id := 0
var input: FileAccess
var _shutdown := false
var action_mode := ""


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("usage", "-- spool.jsonl")
		return
	var options := {"max_ticks": 36000, "countdown_seconds": 0.0, "safety_cap_seconds": 600.0}
	var raw_made := Fixture.make_bridge(1000.0, options)
	if not bool(raw_made.get("ok", false)):
		_fail("startup_failed", str(raw_made.get("error", "")))
		return
	raw_bridge = raw_made["bridge"]
	var intent_options := options.duplicate()
	intent_options["observation_layout_revision"] = "ai_shared_v2"
	var intent_made := Fixture.make_bridge(1000.0, intent_options)
	if not bool(intent_made.get("ok", false)):
		_fail("intent_startup_failed", str(intent_made.get("error", "")))
		return
	intent_bridge = intent_made["bridge"]
	bridge = raw_bridge
	input = FileAccess.open(args[0], FileAccess.READ)
	if input == null:
		_fail("spool_unavailable", args[0])
		return
	while not _shutdown:
		var line := input.get_line()
		if line.is_empty():
			input.seek(input.get_position())
			OS.delay_msec(1)
			continue
		if line.length() + 1 > MAX_LINE_BYTES:
			_fail("message_too_large", "")
			return
		next_id += 1
		_write(_handle(JSON.parse_string(line)))
	quit(0)


func _fail(error: String, detail: String) -> void:
	_write({"id": next_id, "ok": false, "error": error, "detail": detail})
	quit(1)


func _handle(request: Variant) -> Dictionary:
	if not request is Dictionary:
		return {"id": next_id, "ok": false, "error": "invalid_request"}
	var id := int(request.get("id", 0))
	match str(request.get("type", "")):
		"hello":
			return {"id": id, "ok": true, "protocol": bridge.PROTOCOL_VERSION,
				"observation_schema": bridge.OBSERVATION_SCHEMA, "observation_layout": bridge.OBSERVATION_LAYOUT,
				"reward_revision": bridge.REWARD_REVISION, "tick_rate_hz": 60, "decision_ticks": 12,
				"action": bridge.ACTION_NAMES, "transport": "stdin_stdout_jsonl", "network_listener": false,
				"action_modes": ["raw", "intent"], "intent_decode_revision": "roadstorm.intent_action.v2",
				"intent_observation_layout": intent_bridge.observation_layout_revision,
				"intent_normalization_revision": intent_bridge.normalization_revision,
				"intent_reward_revision": intent_bridge.reward_revision}
		"reset":
			var seed := int(request.get("seed", 0))
			var family := str(request.get("scenario_family", ""))
			var difficulty := str(request.get("scenario_difficulty", ""))
			var mode := str(request.get("action_mode", "raw"))
			var style := str(request.get("style", "none"))
			var raw_style_inputs: Variant = request.get("style_inputs", [])
			var style_inputs: Array = raw_style_inputs if raw_style_inputs is Array else []
			var raw_recipe: Variant = request.get("recipe", {})
			var recipe: Dictionary = raw_recipe if raw_recipe is Dictionary else {}
			if not mode in ["raw", "intent"] or not style in ["none", "surge", "switch"]:
				return {"id": id, "ok": false, "error": "invalid_action_or_style_mode"}
			if mode == "intent" and not ((style == "surge" and style_inputs == [1.0, 0.0]) \
					or (style == "switch" and style_inputs == [0.0, 1.0])):
				return {"id": id, "ok": false, "error": "intent_requires_matching_one_hot_style"}
			if mode == "intent" and family not in ["slower_lead", "faster_pursuer", "off_line_recovery"]:
				return {"id": id, "ok": false, "error": "intent_requires_known_scenario_family"}
			if mode == "intent" and difficulty not in ["rookie", "racer", "expert"]:
				return {"id": id, "ok": false, "error": "intent_requires_known_scenario_difficulty"}
			var previous_bridge := bridge
			bridge = intent_bridge if mode == "intent" else raw_bridge
			var personality := int(recipe.get("personality_id", 1))
			if not recipe.is_empty():
				bridge.base_options["personality"] = personality
				bridge.initial_capture = {}
			var result := bridge.reset(seed, difficulty)
			if not bool(result.get("ok", false)):
				bridge = previous_bridge
				result["id"] = id
				return result
			bridge.simulation.personality = personality
			if bool(result.get("ok", false)) and family in ["slower_lead", "faster_pursuer", "off_line_recovery"]:
				# Reuse the committed lab's traffic arrangement only on training seeds.
				EvalLab._arrange_traffic(bridge, seed, family)
				if not recipe.is_empty():
					_apply_recipe(bridge, recipe)
				bridge.style = style
				if mode == "intent":
					bridge.action_decode_revision = "roadstorm.intent_action.v2"
				else:
					bridge.action_decode_revision = ""
				action_mode = mode
				result = {"ok": true, "observation": bridge.observation().duplicate(true),
					"elapsed_ticks": 0, "terminated": bridge.terminal, "truncated": bridge.truncated,
					"state_digest": bridge.state_digest(), "scenario_family": family,
					"scenario_difficulty": difficulty, "action_mode": mode, "style": style,
					"style_inputs": style_inputs, "observation_layout_revision": bridge.observation_layout_revision,
					"normalization_revision": bridge.normalization_revision, "reward_revision": bridge.reward_revision,
					"realized_recipe": _realized_recipe(bridge, recipe, family, style, style_inputs)}
			if bool(result.get("ok", false)):
				action_mode = mode
				bridge.style = style
				result["action_mode"] = mode
				result["style"] = style
				result["style_inputs"] = style_inputs
			result["id"] = id
			return result
		"step":
			if action_mode != "raw":
				return {"id": id, "ok": false, "error": "mixed_action_mode"}
			var result := bridge.step(request.get("action", null))
			result["id"] = id
			return result
		"step_intent":
			if action_mode != "intent":
				return {"id": id, "ok": false, "error": "mixed_action_mode"}
			# Exactly one bridge decode and execution; never pre-decode or replay.
			var result := bridge.step_intent(request.get("action", null))
			if bool(result.get("ok", false)):
				result["action_mode"] = action_mode
				result["action_decode_revision"] = bridge.action_decode_revision
				result["executed_command"] = result.get("executed_command", {}).duplicate(true)
				result["intent_telemetry"] = result.get("intent_telemetry", {}).duplicate(true)
			result["id"] = id
			return result
		"query":
			return {"id": id, "ok": true, "state_digest": bridge.state_digest(),
				"logical_ticks": bridge.simulation._logical_ticks(), "episode_steps": bridge.episode_steps}
		"shutdown":
			_shutdown = true
			return {"id": id, "ok": true, "shutdown": true}
		_:
			return {"id": id, "ok": false, "error": "unknown_type"}


func _apply_recipe(bridge: RaceTrainingBridge, recipe: Dictionary) -> void:
	var station := float(recipe.get("station_m", 180))
	var gap := float(recipe.get("gap_m", 18))
	var family := str(recipe.get("family", "slower_lead"))
	var width := float(bridge.simulation._frame_at(station)["width_m"])
	var lateral := float(recipe.get("lateral_fraction", 0.0)) * ((width - 1.8) * 0.5 - 0.5)
	EvalLab._place_participant(bridge, bridge.training_id, station, station, lateral, 22.0)
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var first := str(others[0])
	var signed_gap := -gap if family == "faster_pursuer" else gap
	var opponent_lateral := -lateral if family != "off_line_recovery" else 0.0
	var speed := 10.0 if family == "slower_lead" else (32.0 if family == "faster_pursuer" else 18.0)
	EvalLab._place_participant(bridge, first, fmod(station + signed_gap, 1000.0), station + signed_gap, opponent_lateral, speed)
	for index in range(1, others.size()):
		var other_station := station + 24.0 + index * 6.0
		EvalLab._place_participant(bridge, str(others[index]), fmod(other_station, 1000.0), other_station, 0.0, 18.0)
	bridge._record_traffic()
	bridge._last_observation = bridge.observation()


func _realized_recipe(bridge: RaceTrainingBridge, recipe: Dictionary, family: String, style: String, style_inputs: Array) -> Dictionary:
	var ego: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var opponent: RaceSimulation.CarRuntime = bridge.simulation.cars[str(others[0])]
	var width := float(bridge.simulation._frame_at(ego.station_m)["width_m"])
	return {"seed": bridge.simulation.initial_state().get("seed", 0), "family": family,
		"difficulty": bridge.simulation.difficulty, "personality": bridge.simulation.personality,
		"style": style, "style_inputs": style_inputs, "gap_m": absf(opponent.distance_m - ego.distance_m),
		"lateral_fraction": ego.lateral_m / ((width - 1.8) * 0.5 - 0.5), "station_m": ego.station_m}


func _write(payload: Dictionary) -> void:
	print(JSON.stringify(payload))
