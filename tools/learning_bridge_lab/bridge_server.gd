extends SceneTree
## Line-delimited JSON stdin/stdout adapter. No sockets or network listener.

const Fixture := preload("res://tools/learning_bridge_lab/learning_bridge_fixture.gd")
const MAX_LINE_BYTES := 1048576

var bridge: RaceTrainingBridge
var next_id := 0


func _init() -> void:
	var made := Fixture.make_bridge(1000.0, {"max_ticks": 1000000})
	if not bool(made.get("ok", false)):
		print(JSON.stringify({"id": 0, "ok": false, "error": "startup_failed", "detail": made.get("error", "")}))
		quit(1)
		return
	bridge = made["bridge"]
	var input := FileAccess.open("/dev/stdin", FileAccess.READ)
	if input == null:
		print(JSON.stringify({"id": 0, "ok": false, "error": "stdin_unavailable"}))
		quit(1)
		return
	var pending := PackedByteArray()
	while true:
		# Read bounded chunks and reject any line larger than the protocol cap.
		# Godot's FileAccess cannot read interactive pipe stdin on this host;
		# the supplied client uses a private regular-file spool.
		var chunk := input.get_buffer(65536)
		if chunk.is_empty():
			break
		pending.append_array(chunk)
		while true:
			var newline := pending.find(10)
			if newline < 0:
				if pending.size() > MAX_LINE_BYTES:
					_write({"id": next_id, "ok": false, "error": "message_too_large"})
					pending.clear()
				break
				break
			var line := pending.slice(0, newline).get_string_from_utf8()
			pending = pending.slice(newline + 1)
			if newline + 1 > MAX_LINE_BYTES:
				_write({"id": next_id, "ok": false, "error": "message_too_large"})
				continue
			if line.is_empty():
				continue
			next_id += 1
			_write(_handle(JSON.parse_string(line)))
			if _shutdown:
				break
		if _shutdown or pending.is_empty():
			if _shutdown:
				break
			pending.clear()
	quit(0)


var _shutdown := false


func _handle(p_request: Variant) -> Dictionary:
	if not (p_request is Dictionary):
		return {"id": next_id, "ok": false, "error": "invalid_request"}
	var request: Dictionary = p_request
	var id := int(request.get("id", 0))
	match str(request.get("type", "")):
		"hello":
			return {"id": id, "ok": true, "protocol": bridge.PROTOCOL_VERSION,
				"observation_schema": bridge.OBSERVATION_SCHEMA, "observation_layout": bridge.OBSERVATION_LAYOUT,
				"reward_revision": bridge.REWARD_REVISION, "tick_rate_hz": 60,
				"decision_ticks": 12, "action": bridge.ACTION_NAMES,
				"action_encoding": {"steer": [-1, 1], "throttle_brake_handbrake": "bipolar [-1,1] mapped to [0,1]"},
				"transport": "stdin_stdout_jsonl", "network_listener": false}
		"reset":
			var result := bridge.reset(int(request.get("seed", 0)))
			result["id"] = id
			return result
		"step":
			var action: Variant = request.get("action", null)
			if not (action is Array):
				return {"id": id, "ok": false, "error": "invalid_action", "detail": "action must be an array"}
			var result := bridge.step(action)
			result["id"] = id
			return result
		"query":
			return {"id": id, "ok": true, "state_digest": bridge.state_digest(),
				"logical_ticks": bridge.simulation._logical_ticks(),
				"episode_steps": bridge.episode_steps}
		"shutdown":
			_shutdown = true
			return {"id": id, "ok": true, "shutdown": true}
		_:
			return {"id": id, "ok": false, "error": "unknown_type"}


func _write(p_payload: Dictionary) -> void:
	print(JSON.stringify(p_payload))
