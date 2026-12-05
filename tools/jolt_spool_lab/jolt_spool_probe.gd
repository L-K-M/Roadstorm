extends "res://tools/jolt_training_host_lab/validate_jolt_training_host.gd"
## Development-only, minimal real-Jolt spool probe. Not the training protocol.

var _spool: FileAccess
var _bytes := PackedByteArray()
var _busy := false
var _stopping := false
var _host: JoltTrainingHost
var _bridge: RaceTrainingBridge
var _scene: CourseSceneBaker.SceneDescription
var _serial := 0


func _initialize() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1:
		printerr("JOLT_SPOOL_ERROR missing spool")
		quit(2)
		return
	_spool = FileAccess.open(args[0], FileAccess.READ)
	if _spool == null:
		printerr("JOLT_SPOOL_ERROR cannot open spool")
		quit(2)
		return
	process_frame.connect(_poll)


func _poll() -> void:
	if _busy or _stopping:
		return
	var newline := _bytes.find(10)
	if newline < 0:
		var available := maxi(0, _spool.get_length() - _spool.get_position())
		if available > 0:
			_bytes.append_array(_spool.get_buffer(mini(available, 16384)))
			newline = _bytes.find(10)
		else:
			OS.delay_msec(1)
	if newline < 0:
		if _bytes.size() >= 1048576:
			printerr("JOLT_SPOOL_ERROR oversized request")
			quit(2)
		return
	if newline + 1 > 1048576:
		printerr("JOLT_SPOOL_ERROR oversized request")
		quit(2)
		return
	var line := _bytes.slice(0, newline).get_string_from_utf8().trim_suffix("\r")
	_bytes = _bytes.slice(newline + 1)
	if line.is_empty():
		return
	_busy = true
	_dispatch(JSON.parse_string(line))


func _dispatch(value: Variant) -> void:
	_serial += 1
	if not value is Dictionary:
		_respond({"id": 0, "ok": false, "error": "invalid_request", "serial": _serial})
		return
	var id := int(value.get("id", 0))
	match str(value.get("type", "")):
		"hello":
			_respond({"id": id, "ok": true, "backend": "jolt_spool_probe", "serial": _serial})
		"reset":
			if _scene == null:
				var course := _build_course()
				if not bool(course.get("ok", false)):
					_respond({"id": id, "ok": false, "error": "course_failed", "serial": _serial})
					return
				var candidate_scene: CourseSceneBaker.SceneDescription = course["scene"]
				var configured := _configure_bridge(candidate_scene.progress)
				if not bool(configured.get("ok", false)):
					_respond({"id": id, "ok": false, "error": "bridge_failed", "serial": _serial})
					return
				_scene = candidate_scene
				_bridge = configured["bridge"]
				_host = Host.new()
			var seed := int(value.get("seed", 73))
			var result: Dictionary
			if _host.is_ready():
				result = await _host.reset(seed)
			else:
				result = await _host.setup(self, _bridge, _scene, seed)
			if not bool(result.get("ok", false)):
				_respond({"id": id, "ok": false, "error": result.get("error", "setup_failed"), "serial": _serial})
				return
			var snapshot := _host.snapshot()
			_respond({"id": id, "ok": true, "body_count": result.get("body_count", 0),
				"logical_ticks": snapshot.get("logical_ticks", -1), "digest": snapshot.get("state_digest", ""), "serial": _serial})
		"step":
			if _host == null or not _host.is_ready():
				_respond({"id": id, "ok": false, "error": "not_ready", "serial": _serial})
				return
			var action: Variant = value.get("action", [])
			if not action is Array:
				_respond({"id": id, "ok": false, "error": "invalid_action", "serial": _serial})
				return
			var result: Dictionary = _host.decide(action)
			_respond({"id": id, "ok": result.get("ok", false), "consumed_ticks": result.get("consumed_ticks", -1),
				"error": result.get("error", ""), "serial": _serial})
		"query":
			if _host == null or not _host.is_ready():
				_respond({"id": id, "ok": false, "error": "not_ready", "serial": _serial})
				return
			var snapshot := _host.snapshot()
			_respond({"id": id, "ok": true, "logical_ticks": snapshot.get("logical_ticks", -1),
				"digest": snapshot.get("state_digest", ""), "serial": _serial})
		"shutdown":
			_stopping = true
			if _host != null:
				_host.shutdown()
			_respond({"id": id, "ok": true, "serial": _serial})
			quit(0)
		_:
			_respond({"id": id, "ok": false, "error": "unknown_type", "serial": _serial})


func _respond(result: Dictionary) -> void:
	print(JSON.stringify(result))
	_busy = false
