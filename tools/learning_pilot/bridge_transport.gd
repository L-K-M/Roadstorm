extends SceneTree
# Development-only regular-file stdin adapter for the committed bridge protocol.
# Godot cannot consume an interactive pipe on this host. The Python parent appends
# one bounded JSONL request at a time and waits for its response before continuing.
const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const EvalLab := preload("res://tools/learning_eval_lab/learning_eval_lab.gd")
const MAX_LINE_BYTES := 1048576

var bridge: RaceTrainingBridge
var next_id := 0
var input: FileAccess
var _shutdown := false


func _init() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		_fail("usage", "-- spool.jsonl")
		return
	var made := Fixture.make_bridge(1000.0, {"max_ticks": 36000, "countdown_seconds": 0.0,
		"safety_cap_seconds": 600.0})
	if not bool(made.get("ok", false)):
		_fail("startup_failed", str(made.get("error", "")))
		return
	bridge = made["bridge"]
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
				"action": bridge.ACTION_NAMES, "transport": "stdin_stdout_jsonl", "network_listener": false}
		"reset":
			var seed := int(request.get("seed", 0))
			var family := str(request.get("scenario_family", ""))
			var difficulty := str(request.get("scenario_difficulty", ""))
			var result := bridge.reset(seed, difficulty)
			if bool(result.get("ok", false)) and family in ["slower_lead", "faster_pursuer", "off_line_recovery"]:
				# Reuse the committed held-out lab's exact traffic arrangement, but
				# only on seeds owned by the training split.
				EvalLab._arrange_traffic(bridge, seed, family)
				result = {"ok": true, "observation": bridge.observation().duplicate(true),
					"elapsed_ticks": 0, "terminated": bridge.terminal, "truncated": bridge.truncated,
					"state_digest": bridge.state_digest(), "scenario_family": family,
					"scenario_difficulty": difficulty}
			result["id"] = id
			return result
		"step":
			var result := bridge.step(request.get("action", null))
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


func _write(payload: Dictionary) -> void:
	print(JSON.stringify(payload))
