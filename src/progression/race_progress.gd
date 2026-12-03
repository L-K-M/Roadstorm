class_name RaceProgress
extends RefCounted
## Applies one accepted solo finish to a detached profile candidate. The
## optimistic ProfileSession still owns publication and competing writers.

const MAX_EVENT_SEQUENCE := 999_999_999_999


static func complete(
	profile: Dictionary,
	result: Dictionary,
	event_id: String,
	laps: int,
	best_lap_us: int,
	style_points: float
) -> Dictionary:
	var checked := ProfileSchemaV2.validate(profile)
	if not checked.ok:
		return _refuse(checked.message)
	profile = checked.profile
	var rule_mode := RewardRules.Mode.QUICK_RACE_SOLO
	if result.get("mode") == GameFlow.Mode.CAREER:
		rule_mode = RewardRules.Mode.CAREER_SOLO
	elif result.get("mode") != GameFlow.Mode.QUICK_RACE:
		return _refuse("This event cannot award solo race progression.")
	if result.get("outcome") != GameFlow.Outcome.COMPLETED or result.get("reward_eligible") != true:
		return _refuse("Only an eligible completion can award race progression.")
	if result.get("profile_id") != profile["profile_id"] or not profile["unlocked_car_ids"].has(result.get("car_id")):
		return _refuse("The race result does not match the profile's selected car.")
	if profile["applied_transaction_ids"].has(event_id):
		return {"ok": true, "already_applied": true, "credits": 0}
	var sequence: int = profile["next_event_sequence"]
	if sequence >= MAX_EVENT_SEQUENCE or event_id != "event-%012d" % sequence:
		return _refuse("The race result does not match the next profile event.")
	if profile["applied_transaction_ids"].size() >= ProfileSchemaV2.MAX_APPLIED_TRANSACTIONS:
		return _refuse("The profile transaction list is full.")
	var place: Variant = result.get("finish_position")
	if not place is int or best_lap_us <= 0 or best_lap_us > ProfileSchemaV2.MAX_SAFE_INT:
		return _refuse("The race result needs a classified place and a completed lap.")
	var payout := RewardRules.race_credits(rule_mode, RewardRules.Outcome.FINISHED, place, laps, style_points)
	if not bool(payout["ok"]):
		return _refuse(payout["error"])
	var next := profile.duplicate(true)
	var progression: Dictionary = next["progress"]
	progression["races_completed"] += 1
	if place == 1:
		progression["wins"] += 1
	var lap_ms := RewardRules.round_half_up_ratio(best_lap_us, 1000)
	if lap_ms > 0 and (progression["best_lap_ms"] == 0 or lap_ms < int(progression["best_lap_ms"])):
		progression["best_lap_ms"] = lap_ms
	next["credits"] += int(payout["credits"])
	next["next_event_sequence"] = sequence + 1
	next["applied_transaction_ids"].append(event_id)
	next["checksum"] = ""
	var sealed := ProfileSchemaV2.seal(next)
	if not sealed.ok:
		return _refuse(sealed.message)
	return {"ok": true, "profile": sealed.profile, "credits": payout["credits"], "breakdown": payout["breakdown"]}


static func _refuse(message: String) -> Dictionary:
	return {"ok": false, "message": message, "credits": 0}
