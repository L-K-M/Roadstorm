extends "res://tools/learning_pilot/bridge_transport.gd"
## Private prototype only. It is not selected by the training client.

const HostLab := preload("res://src/learning/jolt_training_host.gd")
const RoadSourceLab := preload("res://src/course/road_source.gd")
const RoadSamplerLab := preload("res://src/course/road_arc_sampler.gd")
const RoadFramesLab := preload("res://src/course/road_transport_frame.gd")
const BakerLab := preload("res://src/course/course_scene_baker.gd")

var _jolt_host: JoltTrainingHost
var _jolt_bridge: RaceTrainingBridge
var _jolt_bridge_sequence := 0
var _jolt_scene: CourseSceneBaker.SceneDescription
var _jolt_mode := ""
var _jolt_seed := 0
var _jolt_family := ""
var _jolt_difficulty := ""
var _jolt_style := ""
var _jolt_recipe: Dictionary = {}
var _jolt_style_inputs: Array = []
var _jolt_personality := 1
var _jolt_preparation_error := ""


func _jolt_course() -> Dictionary:
	var parsed: Dictionary = RoadSourceLab.parse_json(FileAccess.get_file_as_string("res://content/courses/riviera_run.json"))
	if not parsed.get("ok", false):
		return {"ok": false, "error": "course_parse"}
	var sampled: Dictionary = RoadSamplerLab.build_uniform_table(parsed["document"], 2.0)
	if not sampled.get("ok", false):
		return {"ok": false, "error": "course_sample"}
	var framed: Dictionary = RoadFramesLab.build_closed_frame_table(sampled["table"])
	if not framed.get("ok", false):
		return {"ok": false, "error": "course_frames"}
	return BakerLab.bake(framed["frame_table"], {"strip": {"max_segments_per_chunk": 1024}})


func _jolt_configure(mode: String, difficulty: String, personality: int, p_namespace: String) -> Dictionary:
	if _jolt_scene == null:
		var baked := _jolt_course()
		if not baked.get("ok", false):
			return baked
		_jolt_scene = baked["scene"]
	var tuning := Fixture.load_tuning()
	if not tuning.get("ok", false):
		return tuning
	var options := {"laps": 1, "difficulty": difficulty, "personality": personality, "episode_namespace": p_namespace,
		"max_ticks": 36000, "countdown_seconds": 0.0, "safety_cap_seconds": 600.0, "tick_rate_hz": 60.0}
	if mode == "intent":
		options["observation_layout_revision"] = "ai_shared_v2"
	return RaceTrainingBridge.configure(_jolt_scene.progress, Fixture.participants(), tuning["tuning"], "sparrow.0", options)


func _prepare_jolt(prepared: RaceTrainingBridge) -> Dictionary:
	prepared.simulation.personality = _jolt_personality
	if not _jolt_family.is_empty():
		EvalLab._arrange_traffic(prepared, _jolt_seed, _jolt_family)
	if not _jolt_recipe.is_empty():
		_apply_recipe(prepared, _jolt_recipe)
	prepared.style = _jolt_style
	prepared.action_decode_revision = "roadstorm.intent_action.v2" if _jolt_mode == "intent" else ""
	var realized := _realized_recipe(prepared, _jolt_recipe, _jolt_family, _jolt_style, _jolt_style_inputs)
	_jolt_preparation_error = _placement_error(realized, _jolt_recipe, _jolt_family) if _jolt_mode == "intent" else ""
	if _jolt_preparation_error.is_empty():
		_jolt_preparation_error = _realized_identity_error(realized)
	if not _jolt_preparation_error.is_empty():
		return {"ok": false, "detail": _jolt_preparation_error}
	return {"ok": true}


func _realized_identity_error(realized: Dictionary) -> String:
	if realized.get("seed") != _jolt_seed or realized.get("scenario_seed") != _jolt_seed:
		return "realized scenario seed differs from the request"
	if realized.get("family") != _jolt_family or realized.get("difficulty") != _jolt_difficulty:
		return "realized family or difficulty differs from the request"
	if realized.get("personality") != _jolt_personality or realized.get("style") != _jolt_style \
			or realized.get("style_inputs") != _jolt_style_inputs:
		return "realized personality or style differs from the request"
	for key in ["station_m", "gap_m"]:
		if _jolt_recipe.has(key):
			var value: Variant = realized.get(key)
			if not _finite_number(value) or absf(float(value) - float(_jolt_recipe[key])) > PLACEMENT_TOLERANCE_M:
				return "realized %s differs from the recipe" % key
	return ""


func _finite_number(value: Variant) -> bool:
	return typeof(value) in [TYPE_INT, TYPE_FLOAT] and is_finite(float(value))


func _whole_number(value: Variant, minimum: float, maximum: float) -> bool:
	if not _finite_number(value):
		return false
	var number := float(value)
	return number >= minimum and number <= maximum and floorf(number) == number


func _raw_style_inputs_valid(style: String, inputs: Array) -> bool:
	if inputs.is_empty():
		return true
	if style == "none" or inputs.size() != 2:
		return false
	for value in inputs:
		if not _finite_number(value) or absf(float(value)) > 1.0:
			return false
	return true


func _recipe_fields_valid(recipe: Dictionary, family: String, style: String, inputs: Array) -> bool:
	if recipe.is_empty():
		return true
	var station: Variant = recipe.get("station_m", 180)
	var gap: Variant = recipe.get("gap_m", 18)
	var fraction: Variant = recipe.get("lateral_fraction", 0.0)
	var personality: Variant = recipe.get("personality_id", 1)
	if not _finite_number(station) or not _finite_number(gap) or not _finite_number(fraction):
		return false
	if not _whole_number(personality, 0.0, 2.0):
		return false
	var station_m := float(station)
	var gap_m := float(gap)
	if station_m < 0.0 or gap_m <= 0.0 or absf(float(fraction)) > 1.0:
		return false
	# The inherited recipe helper wraps at 1,000 m. Restrict this prototype
	# to placements that never wrap until full-course semantics are established.
	if station_m + maxf(gap_m, 60.0) >= 1000.0:
		return false
	if family == "faster_pursuer" and station_m - gap_m < 0.0:
		return false
	if recipe.has("style") and (not recipe["style"] is String or recipe["style"] != style):
		return false
	if recipe.has("style_inputs") and (not recipe["style_inputs"] is Array or recipe["style_inputs"] != inputs):
		return false
	if recipe.has("personality"):
		var names := ["cautious", "balanced", "assertive"]
		if not recipe["personality"] is String or recipe["personality"] != names[int(personality)]:
			return false
	return true


func _handle(request: Variant) -> Dictionary:
	if not request is Dictionary:
		return {"id": next_id, "ok": false, "error": "invalid_request"}
	var raw_id: Variant = request.get("id", 0)
	if not _whole_number(raw_id, 0.0, 9007199254740991.0):
		return {"id": next_id, "ok": false, "error": "invalid_id"}
	var id := int(raw_id)
	var kind := str(request.get("type", ""))
	if kind == "hello":
		var hello: Dictionary = super._handle(request)
		hello["backend"] = "jolt_experimental"
		return hello
	if kind == "shutdown":
		if _jolt_host != null:
			_jolt_host.shutdown()
		return super._handle(request)
	if kind == "query":
		if _jolt_host == null or not _jolt_host.is_ready():
			return {"id": id, "ok": false, "error": "not_ready"}
		var include_physics: Variant = request.get("include_physics", false)
		if typeof(include_physics) != TYPE_BOOL:
			return {"id": id, "ok": false, "error": "invalid_query_option"}
		var result: Dictionary = super._handle(request)
		var snapshot: Dictionary = _jolt_host.snapshot()
		result["backend"] = "jolt_experimental"
		result["body_count"] = snapshot.get("body_count", 0)
		if include_physics:
			result["physics_snapshot"] = snapshot
		return result
	if kind == "step" or kind == "step_intent":
		if _jolt_host == null or not _jolt_host.is_ready():
			return {"id": id, "ok": false, "error": "not_ready"}
		if (kind == "step" and action_mode != "raw") or (kind == "step_intent" and action_mode != "intent"):
			return {"id": id, "ok": false, "error": "mixed_action_mode"}
		var action: Variant = request.get("action", null)
		if not action is Array:
			return {"id": id, "ok": false, "error": "invalid_action"}
		var result: Dictionary = _jolt_host.decide(action) if kind == "step" else _jolt_host.decide_intent(action)
		if bool(result.get("ok", false)) and kind == "step_intent":
			result["action_mode"] = action_mode
			result["action_decode_revision"] = bridge.action_decode_revision
			result["executed_command"] = result.get("executed_command", {}).duplicate(true)
			result["intent_telemetry"] = result.get("intent_telemetry", {}).duplicate(true)
		result["id"] = id
		return result
	if kind != "reset":
		return {"id": id, "ok": false, "error": "unknown_type"}
	var raw_seed: Variant = request.get("seed", 0)
	if not _whole_number(raw_seed, -9007199254740991.0, 9007199254740991.0):
		return {"id": id, "ok": false, "error": "invalid_seed"}
	var seed := int(raw_seed)
	var family := str(request.get("scenario_family", ""))
	var difficulty := str(request.get("scenario_difficulty", ""))
	var mode := str(request.get("action_mode", "raw"))
	var style := str(request.get("style", "none"))
	var inputs: Variant = request.get("style_inputs", [])
	var recipe: Variant = request.get("recipe", {})
	# The raw client represents absent style inputs as JSON null.
	if inputs == null and mode == "raw":
		inputs = []
	if not inputs is Array or not recipe is Dictionary:
		return {"id": id, "ok": false, "error": "invalid_recipe_or_style"}
	if mode not in ["raw", "intent"] or style not in ["none", "surge", "switch"]:
		return {"id": id, "ok": false, "error": "invalid_action_or_style_mode"}
	if mode == "raw":
		if not _raw_style_inputs_valid(style, inputs):
			return {"id": id, "ok": false, "error": "invalid_style_inputs"}
		if difficulty.is_empty():
			difficulty = "racer"
		if family.is_empty() and not recipe.is_empty():
			return {"id": id, "ok": false, "error": "recipe_requires_scenario"}
	if (family not in ["slower_lead", "faster_pursuer", "off_line_recovery"] and not (mode == "raw" and family.is_empty())) \
			or difficulty not in ["rookie", "racer", "expert"]:
		return {"id": id, "ok": false, "error": "invalid_scenario"}
	if mode == "intent" and not ((style == "surge" and inputs == [1.0, 0.0]) or (style == "switch" and inputs == [0.0, 1.0])):
		return {"id": id, "ok": false, "error": "intent_requires_matching_one_hot_style"}
	if not _recipe_fields_valid(recipe, family, style, inputs):
		return {"id": id, "ok": false, "error": "invalid_recipe_field"}
	var recipe_error := _recipe_error(recipe, seed, family, difficulty)
	if not recipe_error.is_empty():
		return {"id": id, "ok": false, "error": recipe_error}
	var personality := int(recipe.get("personality_id", 1))
	var needs_setup := _jolt_host == null or not _jolt_host.is_ready() or mode != _jolt_mode
	if needs_setup:
		_jolt_bridge_sequence += 1
		var configured := _jolt_configure(mode, difficulty, personality, "jolt_%d" % _jolt_bridge_sequence)
		if not bool(configured.get("ok", false)):
			return {"id": id, "ok": false, "error": "jolt_configuration_failed"}
		if _jolt_host != null:
			_jolt_host.shutdown()
		_jolt_bridge = configured["bridge"]
		_jolt_host = HostLab.new()
	else:
		_jolt_bridge.base_options["personality"] = personality
		_jolt_bridge.initial_capture = {}
	_jolt_mode = mode
	_jolt_seed = seed
	_jolt_family = family
	_jolt_difficulty = difficulty
	_jolt_style = style
	_jolt_style_inputs = inputs.duplicate()
	_jolt_recipe = recipe.duplicate(true)
	_jolt_personality = personality
	_jolt_preparation_error = ""
	var policy := HostLab.PreparationPolicy.OFF_LINE_RECOVERY if family == "off_line_recovery" else HostLab.PreparationPolicy.IN_CORRIDOR
	var result: Dictionary
	if needs_setup:
		result = await _jolt_host.setup(self, _jolt_bridge, _jolt_scene, seed, Callable(self, "_prepare_jolt"), difficulty, policy)
	else:
		result = await _jolt_host.reset(seed, difficulty, policy)
	if not bool(result.get("ok", false)):
		action_mode = ""
		var error: String = "realized_placement_mismatch" if not _jolt_preparation_error.is_empty() else str(result.get("error", "jolt_setup_failed"))
		return {"id": id, "ok": false, "error": error, "detail": result.get("detail", "")}
	bridge = _jolt_bridge
	action_mode = mode
	var realized := _realized_recipe(bridge, recipe, family, style, inputs)
	var response := {"id": id, "ok": true, "observation": bridge.observation().duplicate(true),
		"elapsed_ticks": 0, "terminated": bridge.terminal, "truncated": bridge.truncated,
		"state_digest": bridge.state_digest(), "scenario_family": family, "scenario_difficulty": difficulty,
		"action_mode": mode, "style": style, "style_inputs": inputs, "observation_layout_revision": bridge.observation_layout_revision,
		"normalization_revision": bridge.normalization_revision, "reward_revision": bridge.reward_revision,
		"realized_recipe": realized, "episode_id": bridge._episode_id, "backend": "jolt_experimental"}
	if bridge.reward_revision == RaceTrainingBridge.REWARD_REVISION_V2:
		response["reward"] = 0.0
		response["reward_details"] = bridge.reset_reward_details()
	return response
