class_name RaceReplay
extends RefCounted
## Versioned, bounded replay records for the route-local RaceSimulation.
##
## A record contains identities and hashes for the caller's source and recipe
## metadata, an exact resolved MotorTuning identity, the diagnostic initial
## state, sparse command overrides and the expected RaceSimulation result
## digest. Restore never deserializes Godot objects or executes record content.
## The caller supplies the already committed CourseProgress and MotorTuning
## objects; their identities must match before a fresh simulation is run.

const Simulation := preload("res://src/race/race_simulation.gd")
const Planner := preload("res://src/race/classic_planner.gd")
const State := preload("res://src/race/race_state.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")

const SCHEMA := "roadstorm.race_replay.v2"
const VERSION := 2
const SCOPE := "route_local_kinematic_initial_state"
const MAX_SERIALIZED_BYTES := 1048576
const MAX_OVERRIDE_TICKS := 4096
const MAX_COMMANDS_PER_TICK := 64
# Includes the countdown and the normal 10-minute race safety cap.
const MAX_DURATION_TICKS := 45000
const MAX_EXACT_JSON_INTEGER := 9007199254740991
const MAX_JSON_DEPTH := 64
const MAX_JSON_NODES := 100000

const RECORD_KEYS := [
	"schema", "version", "scope", "source", "recipes", "tuning", "initial",
	"initial_digest", "seed", "laps", "difficulty", "personality",
	"duration_ticks", "overrides", "expected_final_digest", "sha256",
]
const INITIAL_KEYS := [
	"schema", "seed", "difficulty", "personality", "finish_policy", "seeded_grid", "participants",
	"options", "tuning_identity", "course", "grid",
]
const OPTION_KEYS := [
	"seed", "laps", "max_ticks", "tick_rate_hz", "difficulty",
	"personality", "countdown_seconds", "finish_policy", "seeded_grid",
	"standard_finish_deadline_seconds", "wait_for_humans_deadline_seconds",
	"reference_event_seconds", "safety_cap_seconds",
]
const PARTICIPANT_KEYS := [
	"participant_id", "display_name", "is_human", "grid_slot",
	"requested_grid_slot", "personality",
]
const COMMAND_KEYS := ["steer", "throttle", "brake", "handbrake"]
const TUNING_KEYS := [
	"acceleration_curve", "braking_acceleration_m_s2", "drag_aerodynamic",
	"drag_rolling", "yaw_gain_grip", "yaw_gain_drift", "max_yaw_rate_rad_s",
	"lateral_damping_grip_per_s", "lateral_damping_drift_per_s",
	"reverse_trigger_speed_m_s", "reverse_hold_time_s",
	"reverse_acceleration_m_s2", "reverse_top_speed_m_s", "surge_delta_m_s",
	"surge_duration_s", "surge_cooldown_s", "surge_speed_cap_m_s",
	"lateral_accel_grip_m_s2", "lateral_accel_drift_m_s2", "understeer_scrub_m_s2",
	"drift_rotation_base", "drift_rotation_steer_gain", "drift_rotation_throttle_gain",
	"drift_rotation_min", "stability_slip_ceiling_deg",
]
## Optional only when upgraded. Omitting stock defaults preserves the previous
## replay identity and accepts existing stock records.
const UPGRADED_TUNING_KEYS := ["ordinary_speed_cap_m_s", "drift_exit_blend_time_s"]

enum Refusal {
	NONE,
	BAD_RECORD,
	BAD_SCHEMA,
	BAD_HASH,
	BAD_SHAPE,
	BAD_RANGE,
	BAD_OVERRIDE,
	IDENTITY_MISMATCH,
	SIMULATION_REFUSED,
	DIGEST_MISMATCH,
	TOO_LARGE,
}

const REFUSAL_NAMES := {
	Refusal.BAD_RECORD: "bad_record",
	Refusal.BAD_SCHEMA: "bad_schema",
	Refusal.BAD_HASH: "bad_hash",
	Refusal.BAD_SHAPE: "bad_shape",
	Refusal.BAD_RANGE: "bad_range",
	Refusal.BAD_OVERRIDE: "bad_override",
	Refusal.IDENTITY_MISMATCH: "identity_mismatch",
	Refusal.SIMULATION_REFUSED: "simulation_refused",
	Refusal.DIGEST_MISMATCH: "digest_mismatch",
	Refusal.TOO_LARGE: "too_large",
}


## Capture a completed or tick-capped run. Identity metadata is caller-owned
## plain JSON data; it is hashed, never interpreted as a path or command.
static func capture(
	p_simulation: Simulation,
	p_result: Dictionary,
	p_overrides: Dictionary = {},
	p_source_identity: Dictionary = {},
	p_recipe_identities: Dictionary = {}
) -> Dictionary:
	if p_simulation == null or typeof(p_result) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_RECORD, "capture requires a simulation and result dictionary")
	if p_simulation.state == null:
		return _refuse(Refusal.BAD_RECORD, "capture requires a built simulation")
	if p_simulation.jolt_backend != null:
		return _refuse(Refusal.BAD_SCHEMA, "capture supports the route-local kinematic simulation only")
	if not bool(p_result.get("ok", false)) or not _is_digest(str(p_result.get("digest", ""))):
		return _refuse(Refusal.BAD_RECORD, "capture requires a successful result with a SHA-256 digest")
	if not p_simulation.has_replay_telemetry():
		return _refuse(Refusal.BAD_SCHEMA, "capture requires the standalone replay trace")
	if not _valid_identity(p_source_identity):
		return _refuse(Refusal.BAD_SHAPE, "source identity must be a non-empty plain JSON object")
	var ids: Array = p_simulation.cars.keys()
	ids.sort()
	var expected_recipes := {}
	for id in ids:
		if not p_recipe_identities.has(id) or not _valid_identity(p_recipe_identities[id]):
			return _refuse(Refusal.BAD_SHAPE, "recipe identity missing or invalid for '%s'" % id)
		expected_recipes[id] = p_recipe_identities[id]
	if p_recipe_identities.size() != expected_recipes.size():
		return _refuse(Refusal.BAD_SHAPE, "recipe identities contain unknown participants")
	var duration := p_simulation.state.countdown_ticks + p_simulation.state.race_ticks
	var normalized_overrides := _normalize_overrides(p_overrides, ids, duration)
	if not bool(normalized_overrides.get("ok", false)):
		return normalized_overrides
	var initial: Variant = _plain_value(p_result.get("initial_state", {}))
	if not _valid_json(initial):
		return _refuse(Refusal.BAD_SHAPE, "initial state is not finite plain JSON data")
	var tuning := _tuning_identity(p_simulation.tuning_by_id, ids)
	var record := {
		"schema": SCHEMA,
		"version": VERSION,
		"scope": SCOPE,
		"source": {"identity": _plain_value(p_source_identity), "sha256": content_digest(p_source_identity)},
		"recipes": {"identity": _plain_value(expected_recipes), "sha256": content_digest(expected_recipes)},
		"tuning": {"identity": tuning, "sha256": content_digest(tuning)},
		"initial": initial,
		"initial_digest": Simulation.digest(initial),
		"seed": p_simulation.seed_value,
		"laps": p_simulation.state.laps,
		"difficulty": p_simulation.difficulty,
		"personality": p_simulation.personality,
		"duration_ticks": duration,
		"overrides": normalized_overrides["overrides"],
		"expected_final_digest": str(p_result["digest"]),
		"sha256": "",
	}
	record["sha256"] = _record_digest(record)
	var serialized := serialize(record)
	if not bool(serialized.get("ok", false)):
		return serialized
	return {"ok": true, "record": record, "serialized": serialized["text"]}


## Parse and restore in one call. Input size is checked before JSON parsing.
static func restore(
	p_text: String,
	p_progress: CourseProgress.Progress,
	p_tuning_by_id: Dictionary,
	p_source_identity: Dictionary,
	p_recipe_identities: Dictionary
) -> Dictionary:
	var parsed := deserialize(p_text)
	if not bool(parsed.get("ok", false)):
		return parsed
	return restore_record(parsed["record"], p_progress, p_tuning_by_id, p_source_identity, p_recipe_identities)


## Restore an already parsed record. All record and identity validation happens
## before RaceSimulation.build; a refusal cannot mutate caller-owned objects.
static func restore_record(
	p_record: Dictionary,
	p_progress: CourseProgress.Progress,
	p_tuning_by_id: Dictionary,
	p_source_identity: Dictionary,
	p_recipe_identities: Dictionary
) -> Dictionary:
	var validated := _validate_record(p_record)
	if not bool(validated.get("ok", false)):
		return validated
	var record: Dictionary = validated["record"]
	if p_progress == null or typeof(p_tuning_by_id) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_RECORD, "restore requires committed progress and resolved tuning")
	if not _valid_identity(p_source_identity) or not _valid_identity(p_recipe_identities):
		return _refuse(Refusal.BAD_SHAPE, "expected source and recipe identities must be non-empty plain JSON objects")
	if content_digest(p_source_identity) != str(record["source"]["sha256"]):
		return _refuse(Refusal.IDENTITY_MISMATCH, "source identity does not match the replay")
	if content_digest(p_recipe_identities) != str(record["recipes"]["sha256"]):
		return _refuse(Refusal.IDENTITY_MISMATCH, "recipe identities do not match the replay")
	var initial: Dictionary = record["initial"]
	var built := Simulation.build(p_progress, initial["participants"], p_tuning_by_id, initial["options"])
	if not bool(built.get("ok", false)):
		return _refuse(Refusal.SIMULATION_REFUSED, "committed inputs do not rebuild: %s" % str(built.get("error", "build failed")))
	var simulation: Simulation = built["simulation"]
	var actual_initial: Variant = _plain_value(simulation.initial_state())
	if actual_initial != initial:
		return _refuse(Refusal.IDENTITY_MISMATCH, "initial state does not reproduce from committed inputs")
	if Simulation.digest(actual_initial) != str(record["initial_digest"]):
		return _refuse(Refusal.BAD_HASH, "initial-state digest does not match")
	var actual_tuning: Variant = _plain_value(_tuning_identity(simulation.tuning_by_id, simulation.cars.keys()))
	if actual_tuning != record["tuning"]["identity"]:
		return _refuse(Refusal.IDENTITY_MISMATCH, "resolved MotorTuning does not match the replay")
	var overrides: Dictionary = validated["overrides"]
	var result: Dictionary = simulation.run(overrides)
	if not bool(result.get("ok", false)):
		return _refuse(Refusal.SIMULATION_REFUSED, "replay simulation refused: %s" % str(result.get("error", "unknown refusal")))
	var duration := simulation.state.countdown_ticks + simulation.state.race_ticks
	if duration != int(record["duration_ticks"]):
		return _refuse(Refusal.DIGEST_MISMATCH, "replay duration differs from the capture")
	if str(result.get("digest", "")) != str(record["expected_final_digest"]):
		return _refuse(Refusal.DIGEST_MISMATCH, "final race-state digest differs from the capture")
	return {"ok": true, "record": record, "result": result, "simulation": simulation}


## Stable SHA-256 over canonical plain JSON. Integral floats normalize to
## integers so an in-memory record and its JSON round trip hash identically.
static func content_digest(p_value: Variant) -> String:
	if not _valid_source_json(p_value):
		return ""
	var plain: Variant = _plain_value(p_value)
	if not _valid_json(plain):
		return ""
	var bytes := JSON.stringify(plain, "", true, true).to_utf8_buffer()
	return _sha256(bytes)


static func serialize(p_record: Dictionary) -> Dictionary:
	var validated := _validate_record(p_record)
	if not bool(validated.get("ok", false)):
		return validated
	var text := JSON.stringify(validated["record"], "", true, true)
	var byte_count := text.to_utf8_buffer().size()
	if byte_count > MAX_SERIALIZED_BYTES:
		return _refuse(Refusal.TOO_LARGE, "serialized replay exceeds %d bytes" % MAX_SERIALIZED_BYTES)
	return {"ok": true, "text": text, "bytes": byte_count}


static func deserialize(p_text: String) -> Dictionary:
	var bytes := p_text.to_utf8_buffer()
	if bytes.size() > MAX_SERIALIZED_BYTES:
		return _refuse(Refusal.TOO_LARGE, "serialized replay exceeds %d bytes" % MAX_SERIALIZED_BYTES)
	var parsed: Variant = JSON.parse_string(p_text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_RECORD, "replay text must contain one JSON object")
	var record: Dictionary = parsed
	var validated := _validate_record(record)
	if not bool(validated.get("ok", false)):
		return validated
	return {"ok": true, "record": validated["record"]}


static func _validate_record(p_record: Dictionary) -> Dictionary:
	if typeof(p_record) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_RECORD, "replay record must be a dictionary")
	if not _valid_json(p_record):
		return _refuse(Refusal.BAD_SHAPE, "replay record must be finite plain JSON data")
	var encoded_record := JSON.stringify(_plain_value(p_record), "", true, true)
	if encoded_record.to_utf8_buffer().size() > MAX_SERIALIZED_BYTES:
		return _refuse(Refusal.TOO_LARGE, "replay record exceeds %d bytes" % MAX_SERIALIZED_BYTES)
	if p_record.get("schema") == "roadstorm.race_replay.v1":
		return _refuse(Refusal.BAD_SCHEMA, "version 1 requires its original simulation source")
	if p_record.get("schema") != SCHEMA or _as_int(p_record.get("version"), -1) != VERSION:
		return _refuse(Refusal.BAD_SCHEMA, "unsupported replay schema or version")
	if not _exact_keys(p_record, RECORD_KEYS):
		return _refuse(Refusal.BAD_SHAPE, "replay record keys do not match schema %s" % SCHEMA)
	if p_record["scope"] != SCOPE:
		return _refuse(Refusal.BAD_SCHEMA, "unsupported simulation scope")
	var record: Variant = _plain_value(p_record)
	if not _is_digest(str(record["sha256"])):
		return _refuse(Refusal.BAD_HASH, "record sha256 must be a lowercase SHA-256 digest")
	if str(record["sha256"]) != _record_digest(record):
		return _refuse(Refusal.BAD_HASH, "record content hash does not match")
	for identity_key in ["source", "recipes", "tuning"]:
		if typeof(record[identity_key]) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_SHAPE, "%s identity block must be an object" % identity_key)
		var identity: Dictionary = record[identity_key]
		if not _exact_keys(identity, ["identity", "sha256"]) or not _is_digest(str(identity["sha256"])):
			return _refuse(Refusal.BAD_SHAPE, "%s identity block is malformed" % identity_key)
		if content_digest(identity["identity"]) != str(identity["sha256"]):
			return _refuse(Refusal.BAD_HASH, "%s identity hash does not match" % identity_key)
	if not _valid_identity(record["source"]["identity"]):
		return _refuse(Refusal.BAD_SHAPE, "source identity must be a non-empty object")
	if not _valid_recipe_map(record["recipes"]["identity"]):
		return _refuse(Refusal.BAD_SHAPE, "recipe identities must map participant IDs to non-empty objects")
	if typeof(record["tuning"]["identity"]) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_SHAPE, "tuning identity must be a participant map")
	for tuning_id in record["tuning"]["identity"]:
		if typeof(record["tuning"]["identity"][tuning_id]) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_SHAPE, "tuning identity must be an object")
		var tuning_keys: Array = record["tuning"]["identity"][tuning_id].keys()
		for optional_key in UPGRADED_TUNING_KEYS:
			if tuning_keys.has(optional_key):
				tuning_keys.erase(optional_key)
		if not _exact_keys_array(tuning_keys, TUNING_KEYS):
			return _refuse(Refusal.BAD_SHAPE, "tuning identity keys do not match MotorTuning")
	var initial_check := _validate_initial(record["initial"])
	if not bool(initial_check.get("ok", false)):
		return initial_check
	var initial: Dictionary = record["initial"]
	if not _is_digest(str(record["initial_digest"])):
		return _refuse(Refusal.BAD_HASH, "initial_digest must be a lowercase SHA-256 digest")
	if Simulation.digest(initial) != str(record["initial_digest"]):
		return _refuse(Refusal.BAD_HASH, "initial-state digest does not match its content")
	for key in ["seed", "difficulty", "personality"]:
		if initial[key] != record[key]:
			return _refuse(Refusal.BAD_SHAPE, "top-level '%s' differs from initial state" % key)
	if initial["options"]["laps"] != record["laps"]:
		return _refuse(Refusal.BAD_SHAPE, "top-level 'laps' differs from initial options")
	var duration := _as_int(record["duration_ticks"], -1)
	var max_ticks := _as_int(initial["options"]["max_ticks"], -1)
	var countdown_ticks := int(round(float(initial["options"]["countdown_seconds"]) * float(initial["options"]["tick_rate_hz"])))
	if duration < countdown_ticks or duration > max_ticks:
		return _refuse(Refusal.BAD_RANGE, "replay duration is outside the simulation tick cap")
	if not _is_digest(str(record["expected_final_digest"])):
		return _refuse(Refusal.BAD_HASH, "expected_final_digest must be a lowercase SHA-256 digest")
	var ids: Array = []
	for participant in initial["participants"]:
		ids.append(participant["participant_id"])
	if not _exact_keys(record["recipes"]["identity"], ids) or not _exact_keys(record["tuning"]["identity"], ids):
		return _refuse(Refusal.BAD_SHAPE, "recipe and resolved tuning identities must match participants")
	var normalized := _normalize_overrides(_override_array_to_dict(record["overrides"]), ids, duration)
	if not bool(normalized.get("ok", false)):
		return normalized
	record["overrides"] = normalized["overrides"]
	record["sha256"] = _record_digest(record)
	return {"ok": true, "record": record, "overrides": normalized["dictionary"]}


static func _validate_initial(p_initial: Variant) -> Dictionary:
	if typeof(p_initial) != TYPE_DICTIONARY or not _exact_keys(p_initial, INITIAL_KEYS):
		return _refuse(Refusal.BAD_SHAPE, "initial state has an invalid shape")
	var initial: Dictionary = p_initial
	if str(initial["schema"]) != Simulation.SCHEMA:
		return _refuse(Refusal.BAD_SCHEMA, "initial state uses an unsupported simulation schema")
	var difficulty := str(initial["difficulty"])
	var personality := _as_int(initial["personality"], -1)
	if difficulty not in ["rookie", "racer", "expert"] or personality < Planner.Personality.CAUTIOUS or personality > Planner.Personality.ASSERTIVE:
		return _refuse(Refusal.BAD_RANGE, "initial difficulty or personality is invalid")
	if typeof(initial["participants"]) != TYPE_ARRAY or initial["participants"].is_empty() or initial["participants"].size() > MAX_COMMANDS_PER_TICK:
		return _refuse(Refusal.BAD_RANGE, "initial participant count is outside replay bounds")
	var ids := {}
	var slots := {}
	var requested_slots := {}
	for raw in initial["participants"]:
		if typeof(raw) != TYPE_DICTIONARY or not _exact_keys(raw, PARTICIPANT_KEYS):
			return _refuse(Refusal.BAD_SHAPE, "initial participant has an invalid shape")
		var participant: Dictionary = raw
		if typeof(participant["participant_id"]) != TYPE_STRING or typeof(participant["display_name"]) != TYPE_STRING or typeof(participant["is_human"]) != TYPE_BOOL:
			return _refuse(Refusal.BAD_SHAPE, "initial participant field types are invalid")
		var id: String = participant["participant_id"]
		var slot := _as_int(participant["grid_slot"], -1)
		var requested := _as_int(participant["requested_grid_slot"], -1)
		if id.is_empty() or ids.has(id) or slot < 0 or slots.has(slot) or requested < 0 or requested_slots.has(requested):
			return _refuse(Refusal.BAD_SHAPE, "participant IDs and both grid slot maps must be unique and valid")
		var participant_personality := _as_int(participant["personality"], -1)
		if participant_personality < Planner.Personality.CAUTIOUS or participant_personality > Planner.Personality.ASSERTIVE:
			return _refuse(Refusal.BAD_RANGE, "initial participant personality is invalid")
		ids[id] = true
		slots[slot] = true
		requested_slots[requested] = true
	if typeof(initial["options"]) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_SHAPE, "initial options must be a dictionary")
	var options: Dictionary = initial["options"]
	var option_keys := OPTION_KEYS.duplicate()
	if options.has("drift_phase_revision"):
		option_keys.append("drift_phase_revision")
		if _as_int(options["drift_phase_revision"], -1) != RaceDriftPhase.RULE_REVISION:
			return _refuse(Refusal.BAD_SCHEMA, "replay drift phase revision is unsupported")
	if not _exact_keys(options, option_keys):
		return _refuse(Refusal.BAD_SHAPE, "initial options have an invalid shape")
	var seed_value := _as_int(initial["seed"], MAX_EXACT_JSON_INTEGER + 1)
	if seed_value < -MAX_EXACT_JSON_INTEGER or seed_value > MAX_EXACT_JSON_INTEGER:
		return _refuse(Refusal.BAD_RANGE, "initial seed is outside the exact JSON integer range")
	if _as_int(options["seed"], MAX_EXACT_JSON_INTEGER + 1) != seed_value or _as_int(options["personality"], -1) != personality or options["difficulty"] != difficulty:
		return _refuse(Refusal.BAD_SHAPE, "top-level and option identities differ")
	if typeof(initial["seeded_grid"]) != TYPE_BOOL or typeof(options["seeded_grid"]) != TYPE_BOOL or options["seeded_grid"] != initial["seeded_grid"]:
		return _refuse(Refusal.BAD_SHAPE, "seeded grid flag differs from initial options")
	if initial["finish_policy"] not in State.FINISH_POLICY_NAMES_MAP.values() or options["finish_policy"] != initial["finish_policy"]:
		return _refuse(Refusal.BAD_SHAPE, "finish policy is invalid or differs from initial options")
	var laps := _as_int(options["laps"], -1)
	var max_ticks := _as_int(options["max_ticks"], -1)
	var tick_rate := _as_number(options["tick_rate_hz"], NAN)
	if laps < State.MIN_LAPS or laps > State.MAX_LAPS or max_ticks < 1 or max_ticks > MAX_DURATION_TICKS:
		return _refuse(Refusal.BAD_RANGE, "initial laps or max_ticks is outside replay bounds")
	if not is_finite(tick_rate) or tick_rate < State.MIN_TICK_RATE_HZ or tick_rate > State.MAX_TICK_RATE_HZ:
		return _refuse(Refusal.BAD_RANGE, "initial tick rate is outside replay bounds")
	for key in ["countdown_seconds", "standard_finish_deadline_seconds", "wait_for_humans_deadline_seconds", "reference_event_seconds", "safety_cap_seconds"]:
		var value := _as_number(options[key], NAN)
		if not is_finite(value) or value < 0.0 or value > State.MAX_DEADLINE_SECONDS:
			return _refuse(Refusal.BAD_RANGE, "initial %s is outside replay bounds" % key)
	if typeof(initial["tuning_identity"]) != TYPE_DICTIONARY or not _exact_keys(initial["tuning_identity"], ids.keys()):
		return _refuse(Refusal.BAD_SHAPE, "initial tuning identity participants do not match")
	if typeof(initial["course"]) != TYPE_DICTIONARY or typeof(initial["grid"]) != TYPE_DICTIONARY or not _exact_keys(initial["grid"], ids.keys()):
		return _refuse(Refusal.BAD_SHAPE, "initial course or grid shape is invalid")
	return {"ok": true}


static func _normalize_overrides(p_overrides: Dictionary, p_ids: Array, p_duration: int) -> Dictionary:
	if typeof(p_overrides) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_OVERRIDE, "overrides must be a dictionary keyed by logical tick")
	if p_overrides.size() > MAX_OVERRIDE_TICKS:
		return _refuse(Refusal.TOO_LARGE, "override tick count exceeds %d" % MAX_OVERRIDE_TICKS)
	for raw_tick in p_overrides:
		if typeof(raw_tick) != TYPE_INT:
			return _refuse(Refusal.BAD_OVERRIDE, "override tick keys must be integers")
	var ticks: Array = p_overrides.keys()
	ticks.sort()
	var seen_ticks := {}
	var out: Array = []
	for raw_tick in ticks:
		var tick := _as_int(raw_tick, -1)
		if tick < 0 or tick >= p_duration or seen_ticks.has(tick):
			return _refuse(Refusal.BAD_OVERRIDE, "override ticks must be unique, non-negative and inside the captured duration")
		seen_ticks[tick] = true
		if typeof(p_overrides[raw_tick]) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_OVERRIDE, "override tick %d must contain a command dictionary" % tick)
		var tick_commands: Dictionary = p_overrides[raw_tick]
		if tick_commands.is_empty() or tick_commands.size() > MAX_COMMANDS_PER_TICK:
			return _refuse(Refusal.BAD_RANGE, "override tick %d must contain 1..%d commands" % [tick, MAX_COMMANDS_PER_TICK])
		for raw_id in tick_commands:
			if typeof(raw_id) != TYPE_STRING:
				return _refuse(Refusal.BAD_OVERRIDE, "override participant IDs must be strings")
		var command_ids: Array = tick_commands.keys()
		command_ids.sort()
		var commands: Array = []
		var seen_ids := {}
		for raw_id in command_ids:
			var id := str(raw_id)
			if not p_ids.has(id) or seen_ids.has(id):
				return _refuse(Refusal.BAD_OVERRIDE, "override participant '%s' is unknown or duplicated at tick %d" % [id, tick])
			seen_ids[id] = true
			var raw_command: Variant = tick_commands[raw_id]
			if typeof(raw_command) != TYPE_DICTIONARY or not _exact_keys(raw_command, COMMAND_KEYS):
				return _refuse(Refusal.BAD_OVERRIDE, "override command for '%s' must contain exactly %s" % [id, str(COMMAND_KEYS)])
			var command: Dictionary = raw_command
			for key in COMMAND_KEYS:
				var value := _as_number(command[key], NAN)
				if not is_finite(value):
					return _refuse(Refusal.BAD_OVERRIDE, "override command values must be finite")
				if key == "steer":
					if value < -1.0 or value > 1.0:
						return _refuse(Refusal.BAD_OVERRIDE, "override steer is outside [-1, 1]")
				elif value < 0.0 or value > 1.0:
					return _refuse(Refusal.BAD_OVERRIDE, "override %s is outside [0, 1]" % key)
			commands.append({"participant_id": id, "command": _plain_value(command)})
		out.append({"tick": tick, "commands": commands})
	return {"ok": true, "overrides": out, "dictionary": p_overrides.duplicate(true)}


static func _override_array_to_dict(p_entries: Variant) -> Dictionary:
	if typeof(p_entries) != TYPE_ARRAY:
		return {"invalid": true}
	if p_entries.size() > MAX_OVERRIDE_TICKS:
		return {"invalid": true}
	var out := {}
	for raw in p_entries:
		if typeof(raw) != TYPE_DICTIONARY or not _exact_keys(raw, ["tick", "commands"]):
			return {"invalid": true}
		var entry: Dictionary = raw
		var tick := _as_int(entry["tick"], -1)
		if tick < 0 or out.has(tick) or typeof(entry["commands"]) != TYPE_ARRAY or entry["commands"].is_empty() or entry["commands"].size() > MAX_COMMANDS_PER_TICK:
			return {"invalid": true}
		var commands := {}
		for raw_command in entry["commands"]:
			if typeof(raw_command) != TYPE_DICTIONARY or not _exact_keys(raw_command, ["participant_id", "command"]):
				return {"invalid": true}
			var wrapped: Dictionary = raw_command
			var id := str(wrapped["participant_id"])
			if id.is_empty() or commands.has(id):
				return {"invalid": true}
			commands[id] = wrapped["command"]
		out[tick] = commands
	return out


static func _tuning_identity(p_tuning: Dictionary, p_ids: Variant) -> Dictionary:
	var ids: Array = p_ids
	ids.sort()
	var out := {}
	for id in ids:
		var tuning: Motor.MotorTuning = p_tuning[id]
		var curve: Array = []
		for point in tuning.acceleration_curve:
			curve.append({"speed_m_s": point.speed_m_s, "acceleration_m_s2": point.acceleration_m_s2})
		out[id] = {
			"acceleration_curve": curve,
			"braking_acceleration_m_s2": tuning.braking_acceleration_m_s2,
			"drag_aerodynamic": tuning.drag_aerodynamic,
			"drag_rolling": tuning.drag_rolling,
			"yaw_gain_grip": tuning.yaw_gain_grip,
			"yaw_gain_drift": tuning.yaw_gain_drift,
			"max_yaw_rate_rad_s": _tuning_limit(tuning.max_yaw_rate_rad_s),
			"lateral_damping_grip_per_s": tuning.lateral_damping_grip_per_s,
			"lateral_damping_drift_per_s": tuning.lateral_damping_drift_per_s,
			"reverse_trigger_speed_m_s": tuning.reverse_trigger_speed_m_s,
			"reverse_hold_time_s": tuning.reverse_hold_time_s,
			"reverse_acceleration_m_s2": tuning.reverse_acceleration_m_s2,
			"reverse_top_speed_m_s": tuning.reverse_top_speed_m_s,
			"surge_delta_m_s": tuning.surge_delta_m_s,
			"surge_duration_s": tuning.surge_duration_s,
			"surge_cooldown_s": tuning.surge_cooldown_s,
			"surge_speed_cap_m_s": _tuning_limit(tuning.surge_speed_cap_m_s),
			"lateral_accel_grip_m_s2": _tuning_limit(tuning.lateral_accel_grip_m_s2),
			"lateral_accel_drift_m_s2": _tuning_limit(tuning.lateral_accel_drift_m_s2),
			"understeer_scrub_m_s2": tuning.understeer_scrub_m_s2,
			"drift_rotation_base": tuning.drift_rotation_base,
			"drift_rotation_steer_gain": tuning.drift_rotation_steer_gain,
			"drift_rotation_throttle_gain": tuning.drift_rotation_throttle_gain,
			"drift_rotation_min": tuning.drift_rotation_min,
			"stability_slip_ceiling_deg": tuning.stability_slip_ceiling_deg,
		}
		if not is_inf(tuning.ordinary_speed_cap_m_s):
			out[id]["ordinary_speed_cap_m_s"] = tuning.ordinary_speed_cap_m_s
		if tuning.drift_exit_blend_time_s != 0.35:
			out[id]["drift_exit_blend_time_s"] = tuning.drift_exit_blend_time_s
	return out


static func _exact_keys_array(p_keys: Array, p_expected: Array) -> bool:
	if p_keys.size() != p_expected.size():
		return false
	for key: Variant in p_expected:
		if not p_keys.has(key):
			return false
	return true


static func _tuning_limit(p_limit: float) -> Variant:
	return "infinity" if p_limit == INF else p_limit


static func _record_digest(p_record: Dictionary) -> String:
	var body := p_record.duplicate(true)
	body.erase("sha256")
	return content_digest(body)


static func _plain_value(p_value: Variant, p_depth: int = 0) -> Variant:
	if p_depth > MAX_JSON_DEPTH:
		return null
	match typeof(p_value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return p_value
		TYPE_FLOAT:
			if not is_finite(float(p_value)):
				return null
			# Godot's JSON text form is the canonical precision boundary. Round
			# trip it now so capture and parse produce identical hash inputs.
			var encoded := JSON.stringify(float(p_value), "", false, true)
			var number := float(JSON.parse_string(encoded))
			if number == floor(number) and number >= -9223372036854775808.0 and number < 9223372036854775807.0:
				return int(number)
			return number
		TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4:
			return str(p_value)
		TYPE_ARRAY:
			var array: Array = []
			for value in p_value:
				array.append(_plain_value(value, p_depth + 1))
			return array
		TYPE_DICTIONARY:
			var object := {}
			for key in p_value:
				if typeof(key) != TYPE_STRING:
					return null
				object[key] = _plain_value(p_value[key], p_depth + 1)
			return object
	return null


static func _valid_json(p_value: Variant, p_depth: int = 0) -> bool:
	if p_depth > MAX_JSON_DEPTH:
		return false
	match typeof(p_value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING:
			return true
		TYPE_FLOAT:
			return is_finite(float(p_value))
		TYPE_ARRAY:
			for value in p_value:
				if not _valid_json(value, p_depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in p_value:
				if typeof(key) != TYPE_STRING or not _valid_json(p_value[key], p_depth + 1):
					return false
			return true
	return false


static func _valid_source_json(p_value: Variant, p_depth: int = 0) -> bool:
	if p_depth > MAX_JSON_DEPTH:
		return false
	match typeof(p_value):
		TYPE_NIL, TYPE_BOOL, TYPE_INT, TYPE_STRING, TYPE_VECTOR2, TYPE_VECTOR3, TYPE_VECTOR4:
			return true
		TYPE_FLOAT:
			return is_finite(float(p_value))
		TYPE_ARRAY:
			for value in p_value:
				if not _valid_source_json(value, p_depth + 1):
					return false
			return true
		TYPE_DICTIONARY:
			for key in p_value:
				if typeof(key) != TYPE_STRING or not _valid_source_json(p_value[key], p_depth + 1):
					return false
			return true
	return false


static func _valid_identity(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_DICTIONARY and not p_value.is_empty() and _valid_json(p_value)


static func _valid_recipe_map(p_value: Variant) -> bool:
	if typeof(p_value) != TYPE_DICTIONARY or p_value.is_empty() or p_value.size() > MAX_COMMANDS_PER_TICK:
		return false
	for id in p_value:
		if typeof(id) != TYPE_STRING or id.is_empty() or not _valid_identity(p_value[id]):
			return false
	return true


static func _exact_keys(p_value: Dictionary, p_keys: Array) -> bool:
	if p_value.size() != p_keys.size():
		return false
	for key in p_keys:
		if not p_value.has(key):
			return false
	return true


static func _as_int(p_value: Variant, p_fallback: int) -> int:
	if typeof(p_value) == TYPE_INT:
		return int(p_value)
	if typeof(p_value) == TYPE_FLOAT and is_finite(float(p_value)):
		var number := float(p_value)
		if number == floor(number) and number >= -9223372036854775808.0 and number < 9223372036854775807.0:
			return int(number)
	return p_fallback


static func _as_number(p_value: Variant, p_fallback: float) -> float:
	if typeof(p_value) in [TYPE_INT, TYPE_FLOAT]:
		return float(p_value)
	return p_fallback


static func _is_digest(p_value: String) -> bool:
	if p_value.length() != 64:
		return false
	for index in range(64):
		if not "0123456789abcdef".contains(p_value[index]):
			return false
	return true


static func _sha256(p_bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_bytes)
	return context.finish().hex_encode()


static func _refuse(p_code: int, p_error: String) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": REFUSAL_NAMES.get(p_code, "unknown"),
		"error": p_error,
	}
