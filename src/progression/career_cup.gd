extends RefCounted
## Bounded solo Career cup transactions. This service never performs I/O.
## The caller publishes every returned candidate through ProfileSession.

const Schema := preload("res://src/save/profile_schema_v2.gd")
const Standings := preload("res://src/progression/cup_standings.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Progress := preload("res://src/progression/race_progress.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const MAX_SEQUENCE := 999_999_999_999

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var changed := false
	var already_applied := false
	var credits := 0
	var awarded_cars: Array[String] = []
	var standings: Array[Dictionary] = []
	var cup_place := 0

static func start(profile: Dictionary, catalog: Dictionary, cup_id: String,
		human_id: String, roster: Array, difficulty: String, seed: int) -> Result:
	var checked := Schema.validate(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	var cup := Catalog.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _failure("unknown-cup", "Unknown cup " + cup_id)
	var available := Catalog.career_available_cup_ids(catalog, _completed_cups(checked.profile))
	if not available.has(cup_id):
		return _failure("blocked-prerequisite", "Complete the required regional cups first")
	var existing: Dictionary = checked.profile["cups"].get(cup_id, {})
	if not existing.is_empty():
		if existing.has("status") and existing["status"] == "active":
			return _failure("cup-already-active", "Resume the active cup instead of replacing its roster")
	var next := checked.profile.duplicate(true)
	# Archive the best proven completion before replacing the raced track. The
	# active retry must continue to justify prerequisites and earned cars.
	var archived: Dictionary = {}
	if existing.get("status", "") in ["completed", "legacy_completed"] or (existing.has("completed_event_ids") and not existing["completed_event_ids"].is_empty()):
		_retain_best(next["cups"][cup_id])
		archived = next["cups"][cup_id].get(Schema.CUP_BEST_KEY, {})
	next["cups"].erase(cup_id)
	var normalized := _normalize_roster(roster, cup, human_id, catalog)
	if not normalized["ok"]:
		return _failure(normalized["code"], normalized["error"])
	if not _valid_text(difficulty, 32) or seed < 0 or seed > Schema.MAX_SAFE_INT:
		return _failure("invalid-cup-options", "Difficulty must be bounded text and seed a nonnegative safe integer")
	if int(next["next_event_sequence"]) >= MAX_SEQUENCE:
		return _failure("event-sequence-exhausted", "No event sequences remain")
	var event_id := "event-%012d" % int(next["next_event_sequence"])
	var track := _new_track(cup, normalized["roster"], human_id, difficulty, seed, catalog)
	track["pending_token"] = _token(cup_id, event_id, 0)
	if not archived.is_empty():
		track[Schema.CUP_BEST_KEY] = archived
	next["cups"][cup_id] = track
	return _publish(next, "cup-started", "New cup is active; publish this candidate before racing")

static func resume(profile: Dictionary, catalog: Dictionary, cup_id: String) -> Result:
	var checked := Schema.validate(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if not checked.profile["cups"].has(cup_id):
		return _failure("cup-not-started", "No saved cup track exists")
	var track: Dictionary = checked.profile["cups"][cup_id]
	if not track.has("status"):
		return _legacy(checked.profile, track)
	if track["status"] != "active":
		return _legacy(checked.profile, track)
	var cup := Catalog.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _failure("unknown-cup", "Unknown cup " + cup_id)
	if track["schedule_revision"] != _schedule_revision(cup, catalog):
		return _failure("schedule-changed", "Saved cup schedule no longer matches the catalog")
	var problem := _track_problem(track, cup)
	if not problem.is_empty():
		return _failure(problem["code"], problem["error"])
	if track["pending_token"] != _expected_token(checked.profile, cup_id, track["event_results"].size()):
		return _failure("stale-pending-token", "Another result advanced the event sequence; rebind the pending token and publish it before racing")
	var rows := _standings(track)
	var result := Result.new()
	result.ok = true
	result.code = "cup-active"
	result.message = "Resume the pending event"
	result.profile = checked.profile
	result.standings = rows
	return result

## Refreshes a stale pending token after another consumer (a solo Quick Race
## finish or a Time Attack record) advanced the global event sequence while this
## cup was saved. Points, round, roster and completed results are preserved;
## only the pending token, generation and checksum change. Publish the returned
## candidate through ProfileSession before the next race. The previous token is
## refused from then on because it no longer equals the stored one.
static func rebind_pending(profile: Dictionary, catalog: Dictionary, cup_id: String) -> Result:
	var checked := Schema.validate(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if not checked.profile["cups"].has(cup_id):
		return _failure("cup-not-started", "No saved cup track exists")
	var track: Dictionary = checked.profile["cups"][cup_id]
	if not track.has("status") or track["status"] == "legacy_completed":
		return _legacy(checked.profile, track)
	if track["status"] != "active":
		return _failure("cup-complete", "This cup is already completed")
	var cup := Catalog.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _failure("unknown-cup", "Unknown cup " + cup_id)
	if track["schedule_revision"] != _schedule_revision(cup, catalog):
		return _failure("schedule-changed", "Saved cup schedule no longer matches the catalog")
	var problem := _track_problem(track, cup)
	if not problem.is_empty():
		return _failure(problem["code"], problem["error"])
	var round_index: int = track["event_results"].size()
	var expected := _expected_token(checked.profile, cup_id, round_index)
	if track["pending_token"] == expected:
		var current := Result.new()
		current.ok = true
		current.code = "pending-token-current"
		current.message = "Pending token already names the next event sequence"
		current.profile = checked.profile
		current.standings = _standings(track)
		return current
	# _track_problem verified the shape; only an older sequence may be rebound.
	var stored := _parse_token(track["pending_token"])
	if int(stored["sequence"]) > int(checked.profile["next_event_sequence"]):
		return _failure("invalid-pending-token", "Pending token names a future event sequence")
	var next := checked.profile.duplicate(true)
	next["cups"][cup_id]["pending_token"] = expected
	var result := _publish(next, "pending-token-rebound", "Pending token now names %s; publish this candidate before racing" % expected.get_slice(":", 1))
	result.standings = _standings(track)
	return result

## `pending_token` is the exact token `resume` or `rebind_pending` returned for
## this profile; it names the event ID and pending round. `course_id` is the
## RaceWorld course the integration owner actually raced, compared with the
## round's scheduled course. Both the supplied and stored tokens must equal the
## token derived from the profile's current event sequence.
static func complete(profile: Dictionary, catalog: Dictionary, cup_id: String,
		pending_token: String, course_id: String, classification: Dictionary, race_result: Dictionary,
		laps: int, best_lap_us: int, style_points: float) -> Result:
	var checked := Schema.validate(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if not checked.profile["cups"].has(cup_id):
		return _failure("cup-not-started", "No saved cup track exists")
	var track: Dictionary = checked.profile["cups"][cup_id]
	if not track.has("status") or track["status"] == "legacy_completed":
		return _legacy(checked.profile, track)
	var supplied := _parse_token(pending_token)
	if not supplied["ok"] or not pending_token.begins_with(cup_id + ":"):
		return _failure("stale-event-token", "Reload and use the current pending event token")
	var event_id: String = supplied["event_id"]
	if checked.profile["applied_transaction_ids"].has(event_id):
		var duplicate := _duplicate(checked.profile, track, event_id, classification)
		duplicate.profile = checked.profile
		return duplicate
	var cup := Catalog.cup_by_id(catalog, cup_id)
	if cup.is_empty():
		return _failure("unknown-cup", "Unknown cup " + cup_id)
	if track["status"] != "active":
		return _failure("cup-complete", "This cup is already completed")
	var problem := _track_problem(track, cup)
	if not problem.is_empty():
		return _failure(problem["code"], problem["error"])
	var round_index: int = track["event_results"].size()
	if round_index >= cup["course_ids"].size():
		return _failure("cup-complete", "No pending event remains")
	if pending_token != track["pending_token"] or pending_token != _expected_token(checked.profile, cup_id, round_index):
		return _failure("stale-event-token", "Reload and use the current pending event token")
	var scheduled_course: String = cup["course_ids"][round_index]
	if course_id != scheduled_course:
		return _failure("course-mismatch", "Round %d is scheduled on %s, not %s" % [round_index + 1, scheduled_course, course_id])
	if laps != int(cup["laps"]):
		return _failure("lap-count-mismatch", "Career events run %d laps, not %d" % [int(cup["laps"]), laps])
	var validated := Standings.validate_event(_participant_ids(track), classification)
	if not validated["ok"]:
		return _failure(validated["code"], validated["error"])
	if int(validated["places"][track["human_id"]]) == Standings.DNF_SENTINEL_PLACE:
		return _failure("human-dnf-event-pending", "DNF/withdrawal changes no cup results, points, credits or pending token")
	if race_result.get("mode") != Flow.Mode.CAREER or race_result.get("outcome") != Flow.Outcome.COMPLETED or race_result.get("reward_eligible") != true:
		return _failure("invalid-human-finish", "Career completion requires an eligible human finish")
	if race_result.get("profile_id") != checked.profile["profile_id"]:
		return _failure("result-profile-mismatch", "Race result belongs to another profile")
	if race_result.get("finish_position") != int(validated["places"][track["human_id"]]):
		return _failure("result-classification-mismatch", "Human finish position must match the ordered cup classification")
	var next_track: Dictionary = track.duplicate(true)
	next_track["event_results"].append({"event_id": event_id, "classification": classification.duplicate(true)})
	next_track["completed_event_ids"].append(event_id)
	var rows := _standings(next_track)
	next_track["points"] = _human_points(rows, track["human_id"])
	# RaceProgress will advance the sequence by one for this event, so the next
	# round's token names the following event ID.
	var next_event_id := "event-%012d" % (int(checked.profile["next_event_sequence"]) + 1)
	next_track["pending_token"] = _token(cup_id, next_event_id, round_index + 1) if round_index + 1 < cup["course_ids"].size() else "complete"
	var awarded: Array[String] = []
	var cup_place := 0
	if round_index + 1 == cup["course_ids"].size():
		var outcome := Standings.career_outcome(catalog, cup_id, _participant_ids(track), track["human_id"], _classifications(next_track))
		if not outcome["ok"]:
			return _failure(outcome["code"], outcome["error"])
		cup_place = outcome["cup_place"]
		var awards := Catalog.apply_cup_awards(catalog, cup_id, cup_place, checked.profile["unlocked_car_ids"])
		if not awards["ok"]:
			return _failure(awards["code"], awards["error"])
		awarded.assign(awards["granted"])
		next_track["status"] = "completed"
		next_track["award_place"] = cup_place
		if next_track.has(Schema.CUP_BEST_KEY):
			var best: Dictionary = next_track[Schema.CUP_BEST_KEY]
			var best_legacy: bool = best.get("status", "") in ["", "legacy_completed"]
			if not best_legacy and cup_place < int(best["award_place"]):
				next_track.erase(Schema.CUP_BEST_KEY)
	var base := checked.profile.duplicate(true)
	base["cups"][cup_id] = next_track
	base["checksum"] = ""
	var base_sealed := Schema.seal(base)
	if not base_sealed.ok:
		return _failure(base_sealed.code, base_sealed.message)
	var progressed := Progress.complete(base_sealed.profile, race_result, event_id, laps, best_lap_us, style_points)
	if not progressed.get("ok", false):
		return _failure("race-progress-refused", str(progressed.get("message", "RaceProgress refused the finish")))
	progressed["profile"]["generation"] = int(progressed["profile"]["generation"]) + 1
	if not awarded.is_empty():
		progressed["profile"]["unlocked_car_ids"] = Catalog.apply_cup_awards(catalog, cup_id, cup_place, progressed["profile"]["unlocked_car_ids"])["unlocked"]
		progressed["profile"]["upgrades"] = _upgrades_for(progressed["profile"]["unlocked_car_ids"], progressed["profile"]["upgrades"])
	progressed["profile"]["checksum"] = ""
	var sealed := Schema.seal(progressed["profile"])
	if not sealed.ok:
		return _failure(sealed.code, sealed.message)
	progressed["profile"] = sealed.profile
	var result := Result.new()
	result.ok = true
	result.code = "event-completed" if cup_place == 0 else "cup-completed"
	result.message = "Publish this atomic profile candidate through ProfileSession"
	result.profile = progressed["profile"]
	result.changed = true
	result.credits = int(progressed.get("credits", 0))
	result.awarded_cars = awarded
	result.standings = rows
	result.cup_place = cup_place
	return result

## Explicit compatibility policy: a pre-v2-track cup with completed event IDs
## remains completed and earns no historical placements or race credits. The
## caller may persist the conservative completion-only (place 8) award once.
static func accept_legacy_completion(profile: Dictionary, catalog: Dictionary, cup_id: String) -> Result:
	var checked := Schema.validate(profile)
	if not checked.ok:
		return _failure(checked.code, checked.message)
	if not checked.profile["cups"].has(cup_id):
		return _failure("cup-not-started", "No saved cup track exists")
	var old: Dictionary = checked.profile["cups"][cup_id]
	if old.has("status"):
		return _failure("not-legacy-track", "Track already has explicit v2 career state")
	if old["completed_event_ids"].is_empty():
		return _failure("cup-incomplete", "Legacy cup has no completed events")
	var next := checked.profile.duplicate(true)
	var track := _new_track(Catalog.cup_by_id(catalog, cup_id), old["roster"], old["roster"][0]["participant_id"] if not old["roster"].is_empty() else "legacy-human", "legacy", 0, catalog)
	track["event_results"] = []
	track["completed_event_ids"] = old["completed_event_ids"].duplicate()
	track["points"] = old["points"]
	track["status"] = "legacy_completed"
	track["pending_token"] = "legacy-no-placements"
	track["award_place"] = 8
	next["cups"][cup_id] = track
	var awards := Catalog.apply_cup_awards(catalog, cup_id, 8, next["unlocked_car_ids"])
	if not awards["ok"]:
		return _failure(awards["code"], awards["error"])
	next["unlocked_car_ids"] = awards["unlocked"]
	next["upgrades"] = _upgrades_for(next["unlocked_car_ids"], next["upgrades"])
	return _publish(next, "legacy-completion-accepted", "Historical completion retained; no placements or race credits invented", awards["granted"])

static func _normalize_roster(roster: Array, cup: Dictionary, human_id: String, catalog: Dictionary) -> Dictionary:
	if roster.size() != Catalog.FIELD_SIZE:
		return {"ok": false, "code": "invalid-roster", "error": "A solo cup requires exactly eight fixed participants"}
	var ids := {}
	var humans := 0
	var normalized: Array[Dictionary] = []
	for raw: Variant in roster:
		if not raw is Dictionary or raw.size() != 7:
			return {"ok": false, "code": "invalid-roster", "error": "New roster entries require participant, car, points and AI metadata"}
		for key in ["participant_id", "car_id", "points", "ai_recipe", "personality", "family", "ai_upgrades"]:
			if not raw.has(key):
				return {"ok": false, "code": "invalid-roster", "error": "Missing roster field " + key}
		if not _valid_text(raw["participant_id"], 32) or ids.has(raw["participant_id"]) or not Schema.CAR_IDS.has(raw["car_id"]) or raw["points"] != 0:
			return {"ok": false, "code": "invalid-roster", "error": "Participant IDs must be unique; cars known; initial points zero"}
		for key in ["ai_recipe", "personality", "family"]:
			if not _valid_text(raw[key], 64):
				return {"ok": false, "code": "invalid-roster", "error": "AI metadata must be bounded text"}
		if raw["ai_upgrades"] != cup["career_ai_upgrades"]:
			return {"ok": false, "code": "invalid-ai-upgrades", "error": "AI upgrades must equal the fixed cup preset"}
		ids[raw["participant_id"]] = true
		if raw["participant_id"] == human_id:
			humans += 1
		normalized.append(raw.duplicate(true))
	if humans != 1:
		return {"ok": false, "code": "invalid-human", "error": "Exactly one fixed participant must be the profile human"}
	return {"ok": true, "code": "none", "error": "", "roster": normalized}

static func _new_track(cup: Dictionary, roster: Array, human_id: String, difficulty: String, seed: int, catalog: Dictionary) -> Dictionary:
	return {"completed_event_ids": [], "points": 0, "roster": roster.duplicate(true),
		"status": "active", "human_id": human_id, "difficulty": difficulty, "seed": seed,
		"event_results": [], "pending_token": "", "schedule_revision": _schedule_revision(cup, catalog), "award_place": 8}

## Only called for active tracks: the stored token must name this cup's
## pending round. Whether its event sequence is still current is checked by the
## caller against the profile (resume, rebind) or the supplied token (complete).
static func _track_problem(track: Dictionary, cup: Dictionary) -> Dictionary:
	if track["completed_event_ids"].size() != track["event_results"].size():
		return {"code": "track-inconsistent", "error": "Completed IDs and ordered results differ"}
	var stored := _parse_token(track["pending_token"])
	if not stored["ok"] or int(stored["round"]) != track["event_results"].size() or not track["pending_token"].begins_with(cup["cup_id"] + ":"):
		return {"code": "invalid-pending-token", "error": "Pending token is not bound to this cup's pending round"}
	var rows := _standings(track)
	if rows.is_empty():
		return {"code": "track-inconsistent", "error": "Standings could not be derived"}
	return {}

static func _duplicate(profile: Dictionary, track: Dictionary, event_id: String, classification: Dictionary) -> Result:
	for entry: Dictionary in track["event_results"]:
		if entry["event_id"] == event_id:
			if entry["classification"] == classification:
				var same := Result.new()
				same.ok = true
				same.code = "already-applied"
				same.message = "Identical completed result; no additional credits or awards"
				same.already_applied = true
				return same
			return _failure("conflicting-result-id", "This event ID already has a different immutable result")
	return _failure("stale-event-id", "Event was applied outside this cup; reload before continuing")

static func _standings(track: Dictionary) -> Array[Dictionary]:
	var computed := Standings.compute(_participant_ids(track), _classifications(track))
	return computed["rows"] if computed["ok"] else []

static func _classifications(track: Dictionary) -> Array:
	var values := []
	for entry: Dictionary in track["event_results"]:
		values.append(entry["classification"])
	return values

static func _participant_ids(track: Dictionary) -> Array:
	var ids := []
	for participant: Dictionary in track["roster"]:
		ids.append(participant["participant_id"])
	return ids

static func _human_points(rows: Array, human_id: String) -> int:
	for row: Dictionary in rows:
		if row["participant_id"] == human_id:
			return row["points"]
	return 0

static func _completed_cups(profile: Dictionary) -> Array:
	var completed := []
	for cup_id: String in profile["cups"]:
		var track: Dictionary = profile["cups"][cup_id]
		if _is_completed(track) or (track.has(Schema.CUP_BEST_KEY) and _is_completed(track[Schema.CUP_BEST_KEY])):
			completed.append(cup_id)
	return completed

static func _is_completed(track: Dictionary) -> bool:
	return track.get("status", "") in ["completed", "legacy_completed"] or (not track.has("status") and not track["completed_event_ids"].is_empty())

## Keep exactly one archived completion: the best current result, unless an
## existing archived result dominates it. Legacy rows retain their full closure.
static func _retain_best(track: Dictionary) -> void:
	var current: Dictionary = track.duplicate(true)
	current.erase(Schema.CUP_BEST_KEY)
	if not track.has(Schema.CUP_BEST_KEY):
		track[Schema.CUP_BEST_KEY] = current
		return
	var best: Dictionary = track[Schema.CUP_BEST_KEY]
	var best_legacy: bool = best.get("status", "") in ["", "legacy_completed"]
	var current_legacy: bool = current.get("status", "") in ["", "legacy_completed"]
	if best_legacy:
		return
	if current_legacy or int(current["award_place"]) <= int(best["award_place"]):
		track[Schema.CUP_BEST_KEY] = current

static func _schedule_revision(cup: Dictionary, catalog: Dictionary) -> String:
	return "roadstorm.career.schedule.v1:%s:%s" % [str(catalog.get("revision", "legacy")), ":".join(cup["course_ids"])]

## The token for the round after `round_index` completed events under the
## profile's current event sequence.
static func _expected_token(profile: Dictionary, cup_id: String, round_index: int) -> String:
	return _token(cup_id, "event-%012d" % int(profile["next_event_sequence"]), round_index)

static func _token(cup_id: String, event_id: String, round_index: int) -> String:
	return "%s:%s:%d" % [cup_id, event_id, round_index]

static func _parse_token(token: String) -> Dictionary:
	var parts := token.split(":")
	if parts.size() != 3 or not RegEx.create_from_string("^event-[0-9]{12}$").search(parts[1]) or not parts[2].is_valid_int():
		return {"ok": false, "event_id": "", "sequence": 0, "round": -1}
	return {"ok": true, "event_id": parts[1], "sequence": parts[1].trim_prefix("event-").to_int(), "round": parts[2].to_int()}

static func _upgrades_for(unlocked: Array, existing: Dictionary) -> Dictionary:
	var upgrades := {}
	for car_id: String in unlocked:
		if existing.has(car_id):
			upgrades[car_id] = existing[car_id].duplicate(true)
		else:
			var template: Dictionary = Schema.default_profile()["upgrades"][Schema.STARTER_CAR_IDS[0]]
			upgrades[car_id] = template.duplicate(true)
	return upgrades

static func _publish(profile: Dictionary, code: String, message: String, awarded: Array = []) -> Result:
	profile["generation"] = int(profile["generation"]) + 1
	profile["checksum"] = ""
	var sealed := Schema.seal(profile)
	if not sealed.ok:
		return _failure(sealed.code, sealed.message)
	var result := Result.new()
	result.ok = true
	result.code = code
	result.message = message
	result.profile = sealed.profile
	result.changed = true
	result.awarded_cars.assign(awarded)
	return result

static func _legacy(profile: Dictionary, track: Dictionary) -> Result:
	if not track["completed_event_ids"].is_empty():
		var result := Result.new()
		result.ok = true
		result.code = "legacy-completed"
		result.message = "Completed legacy track; no full placements exist, so standings are not invented"
		result.profile = profile
		return result
	return _failure("legacy-partial", "Legacy partial cup lacks a fixed roster and pending token; start a new cup")

static func _valid_text(value: Variant, maximum: int) -> bool:
	return value is String and value.length() > 0 and value.length() <= maximum and value.strip_edges() == value and not RegEx.create_from_string("[\\x00-\\x1f\\x7f]").search(value)

static func _failure(code: String, message: String) -> Result:
	var result := Result.new()
	result.code = code
	result.message = message
	return result
