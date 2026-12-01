class_name DemonstrationCorpusContract
extends RefCounted
## Schema checks shared by generation and independent corpus validation.

const SCHEMA := "roadstorm.demonstrations.classic.v1"
const ACTION_NAMES := ["steer", "throttle", "brake", "handbrake"]
const DIFFICULTIES := ["rookie", "racer", "expert"]
const PERSONALITIES := ["cautious", "balanced", "assertive"]
const FIELDS := ["schema", "scenario_seed", "scenario_id", "scenario_family", "difficulty", "personality", "tick",
	"episode_step", "observation", "action", "reward", "reward_details",
	"next_observation", "terminated", "truncated", "termination_reason",
	"planner_decision", "planner_refusal", "teacher"]
const FAMILIES := ["slower_lead", "faster_pursuer", "off_line_recovery"]
const SEEDS := [1101, 2202, 3303, 4404, 5505, 6606, 1707, 1808, 1909]


static func _integer(p_value: Variant) -> bool:
	return (typeof(p_value) == TYPE_INT or typeof(p_value) == TYPE_FLOAT) and is_finite(float(p_value)) and float(p_value) == floor(float(p_value))


static func file_sha256(p_path: String) -> String:
	var file := FileAccess.open(p_path, FileAccess.READ)
	if file == null:
		return ""
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	var bytes := file.get_buffer(file.get_length())
	if bytes.is_empty():
		return ""
	context.update(bytes)
	return context.finish().hex_encode()


static func string_sha256(p_text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_text.to_utf8_buffer())
	return context.finish().hex_encode()


static func validate(p_record: Dictionary) -> String:
	for field in FIELDS:
		if not p_record.has(field):
			return "missing field " + field
	if p_record["schema"] != SCHEMA:
		return "unsupported schema"
	if not _integer(p_record["scenario_seed"]):
		return "scenario_seed must be an integer"
	if int(p_record["scenario_seed"]) not in SEEDS:
		return "unknown scenario seed"
	if p_record["difficulty"] not in DIFFICULTIES:
		return "unknown difficulty"
	if p_record["personality"] not in PERSONALITIES:
		return "unknown personality"
	if p_record["scenario_family"] not in FAMILIES:
		return "unknown scenario family"
	if str(p_record["scenario_id"]) != "%d/%s" % [p_record["scenario_seed"], p_record["scenario_family"]]:
		return "scenario identity mismatch"
	if not _integer(p_record["tick"]) or float(p_record["tick"]) < 0.0:
		return "invalid tick"
	if not _integer(p_record["episode_step"]) or float(p_record["episode_step"]) < 0.0:
		return "invalid episode_step"
	var observation: Dictionary = p_record["observation"]
	var next_observation: Dictionary = p_record["next_observation"]
	for obs in [observation, next_observation]:
		if obs.get("schema_version", "") != "1.0.0" or obs.get("feature_count", 0) != 64:
			return "invalid observation contract"
		if obs.get("observation_layout_revision", "") != "ai_shared_v1":
			return "invalid observation layout"
		var features: Array = obs.get("feature_vector", [])
		if features.size() != 64:
			return "invalid feature count"
		if obs.get("difficulty", "") != p_record["difficulty"]:
			return "observation difficulty mismatch"
		if not _integer(obs.get("sampled_tick", -1)) or int(obs["sampled_tick"]) < 0 or str(obs.get("participant_id", "")).is_empty():
			return "invalid observation identity"
		if obs.get("normalization", {}).get("coefficients_revision", "") != "ai_shared_v1_norm":
			return "invalid observation normalization"
		var masks: Dictionary = obs.get("masks", {})
		var neighbor_masks: Array = masks.get("neighbor_slots", [])
		var neighbor_ids: Array = obs.get("neighbor_ids", [])
		if neighbor_masks.size() != 4 or neighbor_ids.size() != 4 - neighbor_masks.count(0.0):
			return "invalid neighbor masks"
		for slot in range(4):
			var base := 27 + slot * 6
			if float(neighbor_masks[slot]) == 0.0:
				for offset in range(6):
					if float(features[base + offset]) != 0.0:
						return "absent neighbor slot %d feature %d is nonzero" % [slot, offset]
			elif float(features[base + 5]) != 1.0:
				return "present neighbor lacks presence feature"
			else:
				if slot >= neighbor_ids.size() or str(neighbor_ids[slot]).is_empty():
					return "present neighbor lacks identity"
		for value in features:
			if (typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT) or not is_finite(float(value)) or absf(float(value)) > 1.0:
				return "invalid feature"
	var action: Array = p_record["action"]
	if action.size() != 4:
		return "action must have four values"
	for value in action:
		if (typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT) or not is_finite(float(value)) or absf(float(value)) > 1.0:
			return "action outside bridge range"
	var reward: Dictionary = p_record["reward_details"]
	if reward.get("revision", "") != "roadstorm.reward.m4b2_spike.v1":
		return "unknown reward revision"
	if not is_finite(float(p_record["reward"])) or absf(float(p_record["reward"]) - float(reward.get("total", INF))) > 1.0e-9:
		return "reward total mismatch"
	if typeof(p_record["terminated"]) != TYPE_BOOL or typeof(p_record["truncated"]) != TYPE_BOOL or p_record["terminated"] and p_record["truncated"]:
		return "invalid terminal flags"
	if p_record["terminated"] and p_record["termination_reason"].is_empty():
		return "terminal record lacks reason"
	if int(next_observation["sampled_tick"]) < int(observation["sampled_tick"]) or not p_record["terminated"] and not p_record["truncated"] and int(next_observation["sampled_tick"]) <= int(observation["sampled_tick"]):
		return "invalid temporal terminal record"
	if p_record["teacher"] != "classic_planner_0.1.0_m4_2_slice_over_race_training_bridge":
		return "unknown teacher"
	if p_record["planner_refusal"] != "none":
		return "teacher refusal"
	if p_record["planner_decision"] not in ["follow_line", "overtake_left", "overtake_right", "defend", "recover", "follow_leader"]:
		return "unknown planner decision"
	return ""
