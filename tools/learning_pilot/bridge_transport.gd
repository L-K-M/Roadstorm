extends SceneTree
# Development-only regular-file stdin adapter for the committed bridge protocol.
# Godot cannot consume an interactive pipe on this host. The Python parent appends
# one bounded JSONL request at a time and waits for its response before continuing.
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const MAX_LINE_BYTES := 1048576
const READ_BYTES_PER_FRAME := 16384
## Plan sections 8 and 10: off_line_recovery places the ego exactly this far
## beyond the legal corridor edge; the other families use a corridor fraction.
const OFF_LINE_EDGE_M := 0.8
const PLACEMENT_TOLERANCE_M := 1.0e-6
const PLACEMENT_CORRIDOR_FRACTION := "corridor_fraction"
const PLACEMENT_OFF_CORRIDOR_EDGE := "off_corridor_edge"

var bridge: RaceTrainingBridge
var raw_bridge: RaceTrainingBridge
var intent_bridge: RaceTrainingBridge
var next_id := 0
var input: FileAccess
var _shutdown := false
var action_mode := ""
var _pending_bytes := PackedByteArray()
var _request_pending := false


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
	# The engine must keep processing frames while the client is idle: future
	# Jolt host placement needs physics frames. Request handling remains serial.
	process_frame.connect(_poll_spool)


func _poll_spool() -> void:
	if _shutdown or _request_pending:
		return
	# Drain complete buffered lines before reading more, so a fast producer
	# cannot grow memory without bound while we handle one request per frame.
	var newline := _pending_bytes.find(10)
	var available := 0
	if newline < 0:
		available = maxi(0, input.get_length() - input.get_position())
		if available > 0:
			_pending_bytes.append_array(input.get_buffer(mini(available, READ_BYTES_PER_FRAME)))
			newline = _pending_bytes.find(10)
	if newline < 0:
		if _pending_bytes.size() >= MAX_LINE_BYTES:
			_fail("message_too_large", "")
		elif available == 0:
			OS.delay_msec(1)
		return
	if newline + 1 > MAX_LINE_BYTES:
		_fail("message_too_large", "")
		return
	var line := _pending_bytes.slice(0, newline).get_string_from_utf8().trim_suffix("\r")
	_pending_bytes = _pending_bytes.slice(newline + 1)
	if line.is_empty():
		return
	next_id += 1
	_request_pending = true
	_serve_request(JSON.parse_string(line))


func _serve_request(request: Variant) -> void:
	# A future host reset may suspend over physics frames. Keep later requests
	# queued until this response is complete; synchronous handlers also work.
	var response: Dictionary = await _handle(request)
	_write(response)
	_request_pending = false
	if _shutdown:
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
			var recipe_error := _recipe_error(recipe, seed, family, difficulty)
			if not recipe_error.is_empty():
				return {"id": id, "ok": false, "error": recipe_error}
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
				var realized := _realized_recipe(bridge, recipe, family, style, style_inputs)
				var placement_error := _placement_error(realized, recipe, family) if mode == "intent" else ""
				if not placement_error.is_empty():
					# Leave no steppable episode behind a refused reset.
					action_mode = ""
					return {"id": id, "ok": false, "error": "realized_placement_mismatch", "detail": placement_error}
				action_mode = mode
				result = {"ok": true, "observation": bridge.observation().duplicate(true),
					"elapsed_ticks": 0, "terminated": bridge.terminal, "truncated": bridge.truncated,
					"state_digest": bridge.state_digest(), "scenario_family": family,
					"scenario_difficulty": difficulty, "action_mode": mode, "style": style,
					"style_inputs": style_inputs, "observation_layout_revision": bridge.observation_layout_revision,
					"normalization_revision": bridge.normalization_revision, "reward_revision": bridge.reward_revision,
					"realized_recipe": realized, "episode_id": bridge._episode_id}
				if bridge.reward_revision == RaceTrainingBridge.REWARD_REVISION_V2:
					result["reward"] = 0.0
					result["reward_details"] = bridge.reset_reward_details()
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


## Refuses a recipe whose identity disagrees with the reset request. The
## scenario seed (plan section 8 training seeds) is the simulation reset seed;
## it is never the PPO RNG seed.
func _recipe_error(recipe: Dictionary, reset_seed: int, family: String, difficulty: String) -> String:
	if recipe.is_empty():
		return ""
	if recipe.has("scenario_seed"):
		var scenario_seed: Variant = recipe["scenario_seed"]
		if typeof(scenario_seed) not in [TYPE_INT, TYPE_FLOAT] or float(scenario_seed) != float(reset_seed):
			return "recipe_scenario_seed_mismatch"
	if str(recipe.get("family", family)) != family:
		return "recipe_family_mismatch"
	if str(recipe.get("difficulty", difficulty)) != difficulty:
		return "recipe_difficulty_mismatch"
	if recipe.has("off_corridor_edge_m"):
		var edge: Variant = recipe["off_corridor_edge_m"]
		if family != "off_line_recovery" or typeof(edge) not in [TYPE_INT, TYPE_FLOAT] or not is_finite(float(edge)) \
				or absf(absf(float(edge)) - OFF_LINE_EDGE_M) > PLACEMENT_TOLERANCE_M:
			return "recipe_off_corridor_edge_invalid"
	return ""


static func _legal_half_width(bridge: RaceTrainingBridge, station: float) -> float:
	return (float(bridge.simulation._frame_at(station)["width_m"]) - 1.8) * 0.5 - 0.5


func _apply_recipe(bridge: RaceTrainingBridge, recipe: Dictionary) -> void:
	var station := float(recipe.get("station_m", 180))
	var gap := float(recipe.get("gap_m", 18))
	var family := str(recipe.get("family", "slower_lead"))
	var half_width := _legal_half_width(bridge, station)
	var lateral := float(recipe.get("lateral_fraction", 0.0)) * half_width
	if family == "off_line_recovery":
		# Keep the family's defining condition (plan section 10): the arranged
		# ego sits exactly 0.8 m beyond the legal corridor edge at the recipe
		# station. The committed lab arrangement uses the positive side; an
		# explicit signed off_corridor_edge_m selects the side. The in-corridor
		# lateral fraction does not apply to this family.
		var side := signf(float(recipe["off_corridor_edge_m"])) if recipe.has("off_corridor_edge_m") else 1.0
		lateral = side * (half_width + OFF_LINE_EDGE_M)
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


## Realized reset state read back from the simulation, never echoed from the
## request. "seed" and "scenario_seed" are both the simulation reset seed.
## "lateral_fraction" is the realized ego lateral over the legal half-width,
## so it exceeds 1 in magnitude for an off_line_recovery placement.
func _realized_recipe(bridge: RaceTrainingBridge, recipe: Dictionary, family: String, style: String, style_inputs: Array) -> Dictionary:
	var ego: RaceSimulation.CarRuntime = bridge.simulation.cars[bridge.training_id]
	var others: Array = bridge.simulation.cars.keys()
	others.erase(bridge.training_id)
	others.sort()
	var opponent: RaceSimulation.CarRuntime = bridge.simulation.cars[str(others[0])]
	var half_width := _legal_half_width(bridge, ego.station_m)
	var off_corridor := half_width > 0.0 and absf(ego.lateral_m) > half_width
	var realized_seed := int(bridge.simulation.initial_state().get("seed", 0))
	return {"seed": realized_seed, "scenario_seed": realized_seed, "family": family,
		"difficulty": bridge.simulation.difficulty, "personality": bridge.simulation.personality,
		"style": style, "style_inputs": style_inputs, "gap_m": absf(opponent.distance_m - ego.distance_m),
		"lateral_fraction": ego.lateral_m / half_width if half_width > 0.0 else NAN, "station_m": ego.station_m,
		"placement": PLACEMENT_OFF_CORRIDOR_EDGE if off_corridor else PLACEMENT_CORRIDOR_FRACTION,
		"off_corridor_edge_m": signf(ego.lateral_m) * (absf(ego.lateral_m) - half_width) if off_corridor else null,
		"legal_half_width_m": half_width, "ego_lateral_m": ego.lateral_m}


## Empty when the realized placement matches the family contract: in-corridor
## families stay inside the legal corridor at the requested fraction, and
## off_line_recovery sits exactly 0.8 m beyond the edge on the requested side.
func _placement_error(realized: Dictionary, recipe: Dictionary, family: String) -> String:
	var half_width := float(realized["legal_half_width_m"])
	if not is_finite(half_width) or half_width <= 0.0:
		return "legal corridor half-width must be positive"
	if family == "off_line_recovery":
		if realized["placement"] != PLACEMENT_OFF_CORRIDOR_EDGE:
			return "off_line_recovery ego is inside the legal corridor"
		var edge := float(realized["off_corridor_edge_m"])
		if absf(absf(edge) - OFF_LINE_EDGE_M) > PLACEMENT_TOLERANCE_M:
			return "off_line_recovery ego is %.6f m beyond the edge, not %.1f m" % [absf(edge), OFF_LINE_EDGE_M]
		if recipe.has("off_corridor_edge_m") and signf(edge) != signf(float(recipe["off_corridor_edge_m"])):
			return "off_line_recovery ego is on the wrong side"
		return ""
	if realized["placement"] != PLACEMENT_CORRIDOR_FRACTION:
		return "%s ego is outside the legal corridor" % family
	if not recipe.is_empty() and absf(float(realized["lateral_fraction"]) - float(recipe.get("lateral_fraction", 0.0))) > PLACEMENT_TOLERANCE_M:
		return "%s ego lateral fraction differs from the recipe" % family
	return ""


func _write(payload: Dictionary) -> void:
	print(JSON.stringify(payload))
