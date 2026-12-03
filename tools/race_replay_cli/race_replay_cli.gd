extends SceneTree
## Bounded production capture/verify CLI for the committed RaceReplay format.

const Lab := preload("res://tools/race_replay_lab/race_replay_lab.gd")
const SeededRaceLab := preload("res://tools/seeded_race_lab/seeded_race_lab.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Replay := preload("res://src/race/race_replay.gd")

const EXIT_IO := 64
const EXIT_USAGE := 65
const RESULT_SCHEMA := "roadstorm.race_replay_cli.result.v1"

# Every process path sets this explicitly before quit, including refusals.
var exit_code := EXIT_USAGE


func _initialize() -> void:
	# Godot removes the engine separator from both accessors. The user-args
	# accessor preserves split option values and positional commands.
	var args := OS.get_cmdline_user_args()
	var options := _parse_args(args)
	if not bool(options.get("ok", false)):
		_emit(options)
		quit(int(options["code"]))
		return
	if options["operation"] == "capture":
		_capture(options)
	else:
		_verify(options)
	# Script mode does not necessarily enter an idle iteration when _initialize
	# returns. Quit directly with the explicitly selected process exit code.
	quit(exit_code)


func _parse_args(args: PackedStringArray) -> Dictionary:
	var options := {"ok": true, "operation": "", "output": "", "input": "", "identity_file": ""}
	var index := 0
	while index < args.size():
		var arg := args[index]
		index += 1
		if arg in ["capture", "verify"] and options["operation"].is_empty():
			options["operation"] = arg
			continue
		var key := ""
		var value := ""
		var option_name := arg
		var equals := arg.find("=")
		if equals >= 0:
			option_name = arg.substr(0, equals)
			value = arg.substr(equals + 1)
		if option_name in ["--replay-output", "--replay-input", "--identity-file"]:
			key = {"--replay-output": "output", "--replay-input": "input", "--identity-file": "identity_file"}[option_name]
			if equals < 0:
				if index >= args.size() or args[index].is_empty() or args[index].begins_with("--"):
					return _refuse(EXIT_USAGE, "missing value for %s" % option_name)
				value = args[index]
				index += 1
			if value.is_empty() or not options[key].is_empty():
				return _refuse(EXIT_USAGE, "invalid or repeated %s" % option_name)
			options[key] = value
			continue
		return _refuse(EXIT_USAGE, "unknown argument '%s'" % arg)
	if options["operation"].is_empty() or options["output"].is_empty():
		return _refuse(EXIT_USAGE, "usage: capture|verify --replay-output FILE [--replay-input FILE] [--identity-file FILE]")
	if options["operation"] == "verify" and options["input"].is_empty():
		return _refuse(EXIT_USAGE, "verify requires --replay-input FILE")
	return options


func _capture(options: Dictionary) -> void:
	var inputs := Lab.load_inputs()
	if not bool(inputs.get("ok", false)):
		_refuse_replay(Replay.Refusal.BAD_RECORD, str(inputs.get("error", "committed inputs failed")))
		return
	var built := Simulation.build(inputs["progress"], SeededRaceLab.participants(42), inputs["tuning"], {
		"seed": 42, "difficulty": "racer", "personality": 1, "laps": 1,
		"max_ticks": 6000, "countdown_seconds": 0.0,
		"standard_deadline_seconds": 120.0, "safety_cap_seconds": 100.0,
	})
	if not bool(built.get("ok", false)):
		_refuse_replay(Replay.Refusal.SIMULATION_REFUSED, str(built.get("error", "build failed")))
		return
	var participant_id := str(SeededRaceLab.participants(42)[0]["participant_id"])
	var overrides := {
		0: {participant_id: {"steer": 0.0, "throttle": 0.8, "brake": 0.0, "handbrake": 0.0}},
		1: {participant_id: {"steer": 0.1, "throttle": 0.9, "brake": 0.0, "handbrake": 0.0}},
		2: {participant_id: {"steer": -0.1, "throttle": 1.0, "brake": 0.0, "handbrake": 0.0}},
	}
	var result: Dictionary = built["simulation"].run(overrides)
	if not bool(result.get("ok", false)):
		_refuse_replay(Replay.Refusal.SIMULATION_REFUSED, str(result.get("error", "run failed")))
		return
	var captured := Replay.capture(built["simulation"], result, overrides, inputs["source_identity"], inputs["recipe_identities"])
	if not bool(captured.get("ok", false)):
		_refuse_replay(int(captured["code"]), str(captured.get("error", "capture failed")))
		return
	if not _atomic_write(options["output"], captured["serialized"] + "\n"):
		return
	exit_code = 0
	_emit({
		"schema": RESULT_SCHEMA, "ok": true, "operation": "capture", "code": Replay.Refusal.NONE,
		"code_name": "none", "output": options["output"],
		"record_sha256": captured["record"]["sha256"], "final_digest": captured["record"]["expected_final_digest"],
		"source_sha256": captured["record"]["source"]["sha256"], "recipes_sha256": captured["record"]["recipes"]["sha256"],
		"bytes": captured["serialized"].to_utf8_buffer().size() + 1,
		"scope": "route_local_kinematic_initial_state",
	})


func _verify(options: Dictionary) -> void:
	var probe := FileAccess.open(options["input"], FileAccess.READ)
	if probe == null:
		_refuse_replay(Replay.Refusal.BAD_RECORD, "input is unreadable")
		return
	var size := probe.get_length()
	probe.close()
	if size > Replay.MAX_SERIALIZED_BYTES:
		_refuse_replay(Replay.Refusal.TOO_LARGE, "input exceeds serialized replay bound")
		return
	var text := FileAccess.get_file_as_string(options["input"])
	if text.is_empty():
		_refuse_replay(Replay.Refusal.BAD_RECORD, "input is unreadable or empty")
		return
	var inputs := Lab.load_inputs()
	if not bool(inputs.get("ok", false)):
		_refuse_replay(Replay.Refusal.BAD_RECORD, str(inputs.get("error", "committed inputs failed")))
		return
	if not options["identity_file"].is_empty():
		# This optional test hook accepts only expected plain identities. It never
		# supplies simulation objects, paths inside a record or executable data.
		var identity_text := FileAccess.get_file_as_string(options["identity_file"])
		if identity_text.is_empty() or identity_text.to_utf8_buffer().size() > Replay.MAX_SERIALIZED_BYTES:
			_refuse_replay(Replay.Refusal.BAD_RECORD, "identity file is unreadable or oversized")
			return
		var identities: Variant = JSON.parse_string(identity_text)
		if typeof(identities) != TYPE_DICTIONARY or not _exact_identity_keys(identities, ["source", "recipes"]):
			_refuse_replay(Replay.Refusal.BAD_SHAPE, "identity file must contain only source and recipes objects")
			return
		inputs["source_identity"] = identities["source"]
		inputs["recipe_identities"] = identities["recipes"]
	var restored := Replay.restore(text, inputs["progress"], inputs["tuning"], inputs["source_identity"], inputs["recipe_identities"])
	if not bool(restored.get("ok", false)):
		_refuse_replay(int(restored["code"]), str(restored.get("error", "restore failed")))
		return
	var record: Dictionary = restored["record"]
	var result: Dictionary = restored["result"]
	var verification := {
		"schema": RESULT_SCHEMA, "ok": true, "operation": "verify", "code": Replay.Refusal.NONE,
		"code_name": "none", "input": options["input"], "schema_verified": Replay.SCHEMA,
		"record_sha256": record["sha256"], "initial_digest": record["initial_digest"],
		"expected_final_digest": record["expected_final_digest"], "actual_final_digest": result["digest"],
		"source_sha256": record["source"]["sha256"], "recipes_sha256": record["recipes"]["sha256"],
		"tuning_sha256": record["tuning"]["sha256"], "seed": record["seed"], "duration_ticks": record["duration_ticks"],
		"scope": "route_local_kinematic_initial_state",
	}
	if not _atomic_write(options["output"], JSON.stringify(verification, "", true, true) + "\n"):
		return
	exit_code = 0
	_emit(verification)


func _exact_identity_keys(value: Dictionary, keys: Array) -> bool:
	if value.size() != keys.size():
		return false
	for key in keys:
		if not value.has(key) or typeof(value[key]) != TYPE_DICTIONARY or value[key].is_empty():
			return false
	return true


func _atomic_write(path: String, text: String) -> bool:
	var file := FileAccess.open(path + ".tmp.%d" % OS.get_process_id(), FileAccess.WRITE)
	if file == null:
		_refuse_replay(EXIT_IO, "cannot open output temporary file")
		return false
	file.store_string(text)
	file.flush()
	if file.get_error() != OK:
		file.close()
		DirAccess.remove_absolute(path + ".tmp.%d" % OS.get_process_id())
		_refuse_replay(EXIT_IO, "cannot write output")
		return false
	file.close()
	var dir := DirAccess.open(path.get_base_dir())
	if dir == null or dir.rename_absolute(path + ".tmp.%d" % OS.get_process_id(), path) != OK:
		DirAccess.remove_absolute(path + ".tmp.%d" % OS.get_process_id())
		_refuse_replay(EXIT_IO, "cannot atomically replace output")
		return false
	return true


func _refuse_replay(code: int, message: String) -> void:
	exit_code = code
	var result := {"schema": RESULT_SCHEMA, "ok": false, "operation": "refused", "code": code,
		"code_name": Replay.REFUSAL_NAMES.get(code, "cli_error" if code >= EXIT_IO else "unknown"), "error": message,
		"scope": "route_local_kinematic_initial_state"}
	_emit(result)


func _emit(result: Dictionary) -> void:
	print("RACE_REPLAY_CLI_RESULT ", JSON.stringify(result, "", true, true))


func _refuse(code: int, message: String) -> Dictionary:
	exit_code = code
	return {"ok": false, "code": code, "code_name": "cli_error", "error": message}
