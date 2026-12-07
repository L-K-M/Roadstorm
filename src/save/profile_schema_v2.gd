class_name ProfileSchemaV2
extends RefCounted
## Pure v2 profile contract. No filesystem, clock, catalog loading or purchases.
##
## Integrity covers the canonical UTF-8 JSON body without `checksum`, sorted at
## every depth and followed by one newline. Inconsistent progression is refused;
## it is never repaired by granting cars, credits or upgrades. J45 owns mutation.

const SCHEMA_VERSION := 2
const SCHEMA_ID := "roadstorm.profile.v2"
const MAX_SAFE_INT := 9007199254740991
# Maximum metadata-rich v2 profile with UTF-8 JSON escaping, including
# 320 records, 32 ghosts, receipts, cups, presets and slots.
const MAX_FILE_BYTES := 1048576
const ID_PATTERN := "^[a-z][a-z0-9_]{0,31}$"
const MAX_CREDITS := MAX_SAFE_INT
const MAX_APPLIED_TRANSACTIONS := 128
const MAX_CONTROL_PRESETS := 8
const MAX_BINDING_CODES := 4
# 216 Arcade Rush + 72 Time Attack stock bindings, with revision headroom.
# Existing entries are never evicted to satisfy this bound.
const MAX_RECORDS := 320
const MAX_GHOSTS := 32
const MAX_CUPS := 4
const MAX_CUP_EVENTS := 6
const MAX_CUP_PARTICIPANTS := 8
## Bound for a Career track's `schedule_revision`
## ("roadstorm.career.schedule.v1:<catalog revision>:<course IDs joined by :>").
## Storm Tour names all six courses and is 165 characters today. Every current
## course in one schedule under a catalog revision of up to 11 characters
## (for example 999.999.999) is 171. CupCatalog accepts longer numeric
## revision components, so 171 is not a format maximum: 192 is headroom for
## today's catalog, and a longer revision is refused here, never truncated.
## Saves written under the previous 96-character bound stay valid.
const MAX_SCHEDULE_REVISION_LENGTH := 192
const UPGRADE_CATEGORIES: Array[String] = ["engine", "tires", "chassis"]
const STARTER_CAR_IDS: Array[String] = ["car.sparrow", "car.balanced_starter", "car.slidewinder"]
const CAR_IDS: Array[String] = [
	"car.sparrow", "car.balanced_starter", "car.slidewinder", "car.trailbox",
	"car.longshot", "car.meridian", "car.rook", "car.sandhammer", "car.prism",
	"car.vortex", "car.arrowhead", "car.thunderbrick",
]
# Cup award closure. A car must be reachable through an earned completion or
# podium award; this checks membership, not whether credits were conserved.
const CUP_AWARD_CARS := {
	"cup.coastal": ["car.trailbox", "car.longshot"],
	"cup.highlands": ["car.meridian", "car.rook"],
	"cup.skyline": ["car.sandhammer", "car.prism"],
	"cup.storm_tour": ["car.vortex", "car.arrowhead", "car.thunderbrick"],
}
const CUP_REQUIRES := {
	"cup.coastal": [], "cup.highlands": ["cup.coastal"],
	"cup.skyline": ["cup.highlands"],
	"cup.storm_tour": ["cup.coastal", "cup.highlands", "cup.skyline"],
}
## Scheduled rounds per cup, mirroring content/progression/cups.json. A proper
## `completed` track must hold exactly this many classified results; the
## career_cup_lab cross-checks these constants against the loaded catalog.
const CUP_SCHEDULED_EVENTS := {"cup.coastal": 2, "cup.highlands": 2, "cup.skyline": 2, "cup.storm_tour": 6}
## Car awards by threshold tier (GAME_DESIGN "Career and rewards"). A
## `completed` track earns a tier only when its derived `award_place` is at
## most AWARD_MAX_PLACE[tier]; `CUP_AWARD_CARS` stays the flattened closure
## that historical rows without standings keep.
const CUP_AWARD_TIERS := {
	"cup.coastal": {"completion": "car.trailbox", "podium": "car.longshot"},
	"cup.highlands": {"completion": "car.meridian", "podium": "car.rook"},
	"cup.skyline": {"completion": "car.sandhammer", "podium": "car.prism"},
	"cup.storm_tour": {"completion": "car.vortex", "podium": "car.arrowhead", "victory": "car.thunderbrick"},
}
## Worst final cup place that still earns each tier (CupCatalog thresholds).
const AWARD_MAX_PLACE := {"completion": 8, "podium": 3, "victory": 1}
const LAST_PLACE := MAX_CUP_PARTICIPANTS
const CUP_STATUSES := ["active", "completed", "legacy_completed"]
const CUP_KEYS := ["completed_event_ids", "points", "roster"]
const CUP_TRACK_KEYS := ["completed_event_ids", "points", "roster", "status", "human_id", "difficulty", "seed", "event_results", "pending_token", "schedule_revision", "award_place"]
const CUP_BEST_KEY := "best_completed"
const RECORD_KEYS := ["car_id", "configuration_hash", "assists", "course_revision", "handling_revision", "timer_rule_revision", "style_rule_revision", "time_ms", "event_sequence"]
const GHOST_KEYS := ["path", "course_id", "car_id", "configuration_hash", "assists", "duration_ms"]
## `slot_preferences[HOST_SLOT_PREFERENCE_INDEX]` holds the slot settings the
## host saves in this profile (docs/GAME_DESIGN.md:15). Guests start from
## defaults and are never saved, so the other three entries are kept only for
## the v2 shape: nothing reads or writes them. Before seat assists were applied
## the lobby loaded entry N into roster slot N; no editor ever wrote them.
const HOST_SLOT_PREFERENCE_INDEX := 0
const BindingPresetScript := preload("res://src/input/binding_preset.gd")
const PlayerRosterScript := preload("res://src/input/player_roster.gd")
const CupStandingsScript := preload("res://src/progression/cup_standings.gd")

class Result extends RefCounted:
	var ok := false
	var code := ""
	var message := ""
	var profile: Dictionary = {}
	var migrated := false
	var recovered := false


static func default_profile(profile_id := "player_one", display_name := "Racer One", generation := 1) -> Dictionary:
	var upgraded: Dictionary = {}
	for car_id in STARTER_CAR_IDS:
		upgraded[car_id] = {"purchased": {"engine": 0, "tires": 0, "chassis": 0}, "equipped": {"engine": 0, "tires": 0, "chassis": 0}, "paint_index": 0}
	return {
		"schema_version": SCHEMA_VERSION, "profile_id": profile_id,
		"display_name": display_name, "generation": generation,
		"settings": {"music_volume": 0.75, "effects_volume": 0.5, "units": "metric"},
		"progress": {"races_completed": 0, "wins": 0, "best_lap_ms": 0},
		"credits": 0, "unlocked_car_ids": STARTER_CAR_IDS.duplicate(),
		"upgrades": upgraded, "cups": {}, "records": {}, "ghost_index": {},
		"applied_transaction_ids": [], "next_event_sequence": 1,
		"control_presets": {}, "slot_preferences": _default_slots(),
		"checksum": "",
	}


## The host's saved slot settings from a profile. A profile without a valid
## entry, such as the empty snapshot of a scene started without the menu,
## gives the defaults; loaded profiles were validated already.
static func host_slot_settings(profile: Variant) -> PlayerRosterScript.SlotSettings:
	var slots: Variant = (profile as Dictionary).get("slot_preferences") if profile is Dictionary else null
	if slots is Array and (slots as Array).size() > HOST_SLOT_PREFERENCE_INDEX and slots[HOST_SLOT_PREFERENCE_INDEX] is Dictionary:
		var saved := PlayerRosterScript.SlotSettings.from_dictionary(slots[HOST_SLOT_PREFERENCE_INDEX].get("settings"))
		if saved != null:
			return saved
	return PlayerRosterScript.SlotSettings.new()


## An unsealed next-generation candidate that differs from `profile` only in
## the host slot settings. The caller seals it through ProfileStore and saves
## it through its ProfileSession, like any other profile edit.
static func with_host_slot_settings(profile: Dictionary, settings: PlayerRosterScript.SlotSettings) -> Dictionary:
	var next := profile.duplicate(true)
	next["slot_preferences"][HOST_SLOT_PREFERENCE_INDEX]["settings"] = settings.to_dictionary()
	next["generation"] = int(profile["generation"]) + 1
	next["checksum"] = ""
	return next


static func migrate_v1(value: Dictionary) -> Result:
	# Keep the historical v1 validation local and strict: migration must not
	# become a backdoor for malformed names, settings or progress counters.
	if value.size() != 6 or not value.has("schema_version") or value["schema_version"] != 1:
		return _fail("invalid_schema", "invalid v1 profile shape")
	for key in ["profile_id", "display_name", "generation", "settings", "progress"]:
		if not value.has(key):
			return _fail("invalid_schema", "missing v1 field: " + key)
	if not value["profile_id"] is String or not RegEx.create_from_string(ID_PATTERN).search(value["profile_id"]):
		return _fail("invalid_schema", "invalid v1 profile_id")
	if not value["display_name"] is String or value["display_name"].length() < 1 or value["display_name"].length() > 32 or value["display_name"] != value["display_name"].strip_edges() or _has_control(value["display_name"]):
		return _fail("invalid_schema", "invalid v1 display_name")
	if not _is_int(value["generation"]) or value["generation"] < 1 or value["generation"] > MAX_SAFE_INT:
		return _fail("invalid_schema", "invalid v1 generation")
	if not value["settings"] is Dictionary or _settings_error(value["settings"]) != "":
		return _fail("invalid_schema", "invalid v1 settings")
	if not value["progress"] is Dictionary or _progress_error(value["progress"]) != "":
		return _fail("invalid_schema", "invalid v1 progress")
	var clean := value.duplicate(true)
	clean["schema_version"] = SCHEMA_VERSION
	clean["credits"] = 0
	clean["unlocked_car_ids"] = STARTER_CAR_IDS.duplicate()
	clean["upgrades"] = default_profile()["upgrades"]
	clean["cups"] = {}
	clean["records"] = {}
	clean["ghost_index"] = {}
	clean["applied_transaction_ids"] = []
	clean["next_event_sequence"] = 1
	clean["control_presets"] = {}
	clean["slot_preferences"] = _default_slots()
	clean["checksum"] = ""
	clean["settings"]["music_volume"] = float(clean["settings"]["music_volume"])
	clean["settings"]["effects_volume"] = float(clean["settings"]["effects_volume"])
	var sealed := seal(clean)
	if not sealed.ok:
		return sealed
	var checked := validate(sealed.profile)
	checked.migrated = true
	return checked


static func validate(value: Variant) -> Result:
	if not value is Dictionary:
		return _fail("invalid_schema", "profile must be a JSON object")
	var data: Dictionary = value
	var expected := ["schema_version", "profile_id", "display_name", "generation", "settings", "progress", "credits", "unlocked_car_ids", "upgrades", "cups", "records", "ghost_index", "applied_transaction_ids", "next_event_sequence", "control_presets", "slot_preferences", "checksum"]
	if data.size() != expected.size():
		return _fail("invalid_schema", "profile must contain exactly the 17 v2 fields")
	for key in expected:
		if not data.has(key):
			return _fail("invalid_schema", "missing profile field: " + key)
	if not _is_int(data["schema_version"]):
		return _fail("invalid_schema", "schema_version must be an integer")
	if data["schema_version"] != SCHEMA_VERSION:
		return _fail("unsupported_version", "unsupported schema_version %d; expected %d" % [data["schema_version"], SCHEMA_VERSION])
	if not data["profile_id"] is String or not RegEx.create_from_string(ID_PATTERN).search(data["profile_id"]):
		return _fail("invalid_schema", "invalid profile_id")
	if not data["display_name"] is String or data["display_name"].length() < 1 or data["display_name"].length() > 32 or data["display_name"] != data["display_name"].strip_edges() or _has_control(data["display_name"]):
		return _fail("invalid_schema", "display_name must be 1-32 printable characters without surrounding whitespace")
	if not _is_int(data["generation"]) or data["generation"] < 1 or data["generation"] > MAX_SAFE_INT:
		return _fail("invalid_schema", "generation must be an integer in 1..%d" % MAX_SAFE_INT)
	if not data["settings"] is Dictionary or _settings_error(data["settings"]) != "":
		return _fail("invalid_schema", "invalid settings")
	if not data["progress"] is Dictionary or _progress_error(data["progress"]) != "":
		return _fail("invalid_schema", "invalid progress")
	if not _is_int(data["credits"]) or data["credits"] < 0 or data["credits"] > MAX_CREDITS:
		return _fail("invalid_schema", "credits must be a nonnegative safe integer")
	if not _valid_cups(data["cups"]):
		return _fail("invalid_schema", "inconsistent or oversized cup progress")
	if not _valid_cars(data["unlocked_car_ids"], data["cups"]):
		return _fail("invalid_schema", "unlocked cars must be unique catalog cars including all starters")
	if not _valid_upgrades(data["upgrades"], data["unlocked_car_ids"]):
		return _fail("invalid_schema", "upgrades must describe every unlocked car, no others, with equipped levels no higher than purchased")
	if not _valid_records(data["records"]):
		return _fail("invalid_schema", "invalid or oversized record index")
	if not _valid_ghosts(data["ghost_index"]):
		return _fail("invalid_schema", "invalid or oversized ghost index")
	if not _valid_transactions(data["applied_transaction_ids"], data["next_event_sequence"]):
		return _fail("invalid_schema", "invalid applied transactions or next event sequence")
	if not _valid_presets(data["control_presets"]):
		return _fail("invalid_schema", "invalid control presets")
	if not _valid_slots(data["slot_preferences"]):
		return _fail("invalid_schema", "invalid slot preferences")
	if not data["checksum"] is String or not RegEx.create_from_string("^[0-9a-f]{64}$").search(data["checksum"]):
		return _fail("checksum_mismatch", "checksum must be 64 lowercase hexadecimal digits")
	if data["checksum"] != checksum_for(data):
		return _fail("checksum_mismatch", "SHA-256 integrity check failed; profile is corrupt or modified")
	var result := Result.new()
	result.ok = true
	result.profile = data.duplicate(true)
	result.profile["settings"]["music_volume"] = float(data["settings"]["music_volume"])
	result.profile["settings"]["effects_volume"] = float(data["settings"]["effects_volume"])
	return result


## Accept an unsigned v2 candidate, assign integrity and return a clean copy.
static func seal(value: Dictionary) -> Result:
	if not value.has("checksum") or value["checksum"] != "":
		return _fail("invalid_schema", "seal requires an empty checksum placeholder")
	var clean := value.duplicate(true)
	clean["checksum"] = checksum_for(clean)
	return validate(clean)


static func checksum_for(value: Dictionary) -> String:
	var body := value.duplicate(true)
	body.erase("checksum")
	var text := JSON.stringify(body, "", true, true) + "\n"
	return sha256_text(text)


static func sha256_text(text: String) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(text.to_utf8_buffer())
	return context.finish().hex_encode()


## Record one newly accepted event in the bounded recent receipt window.
## Only actual accepted IDs are retained; pruned IDs remain stale and cannot
## be replayed because they no longer equal next_event_sequence. The caller
## works on a detached candidate and advances next_event_sequence separately.
static func append_receipt(profile: Dictionary, event_id: String) -> void:
	var receipts: Array = profile["applied_transaction_ids"]
	receipts.append(event_id)
	if receipts.size() > MAX_APPLIED_TRANSACTIONS:
		receipts.sort()
		receipts.pop_front()


static func _valid_cars(value: Variant, cups: Dictionary) -> bool:
	if not value is Array or value.size() < STARTER_CAR_IDS.size() or value.size() > CAR_IDS.size():
		return false
	var seen := {}
	for car_id: Variant in value:
		if not car_id is String or not CAR_IDS.has(car_id) or seen.has(car_id):
			return false
		seen[car_id] = true
	for starter in STARTER_CAR_IDS:
		if not seen.has(starter):
			return false
	# Only cup-earned nonstarters may exist; unknown/unearned cars are not
	# synthesized from credits or accepted as a "purchase".
	for car_id in seen:
		if not STARTER_CAR_IDS.has(car_id) and not _car_earned(car_id, cups):
			return false
	return true


## Whether a completed cup justifies one nonstarter car. Historical rows (no
## status, or legacy_completed) have no standings, so their completion keeps
## the whole award closure. A proper completed track earns a tier only when
## its derived award place meets that tier's threshold. During a replay the
## active partial track earns nothing, but its archived best still earns tiers.
static func _car_earned(car_id: String, cups: Dictionary) -> bool:
	for cup_id: String in cups:
		var entry: Dictionary = cups[cup_id]
		if _entry_earned(car_id, cup_id, entry):
			return true
		if entry.has(CUP_BEST_KEY) and _entry_earned(car_id, cup_id, entry[CUP_BEST_KEY]):
			return true
	return false

static func _entry_earned(car_id: String, cup_id: String, entry: Dictionary) -> bool:
	var legacy: bool = not entry.has("status") or entry["status"] == "legacy_completed"
	if legacy:
		return not (entry["completed_event_ids"] as Array).is_empty() and (CUP_AWARD_CARS[cup_id] as Array).has(car_id)
	if entry["status"] != "completed":
		return false
	var tiers: Dictionary = CUP_AWARD_TIERS[cup_id]
	for tier: String in tiers:
		if tiers[tier] == car_id and entry["award_place"] <= AWARD_MAX_PLACE[tier]:
			return true
	return false


static func _valid_upgrades(value: Variant, unlocked: Array) -> bool:
	if not value is Dictionary or value.size() != unlocked.size() or value.size() > CAR_IDS.size():
		return false
	for car_id: Variant in unlocked:
		if not value.has(car_id) or not value[car_id] is Dictionary:
			return false
		var entry: Dictionary = value[car_id]
		if entry.size() != 3:
			return false
		for group in ["purchased", "equipped"]:
			if not entry.has(group) or not entry[group] is Dictionary or entry[group].size() != 3:
				return false
			for category in UPGRADE_CATEGORIES:
				if not entry[group].has(category) or not _is_int(entry[group][category]) or entry[group][category] < 0 or entry[group][category] > 2:
					return false
		for category in UPGRADE_CATEGORIES:
			if entry["equipped"][category] > entry["purchased"][category]:
				return false
		if not _is_int(entry["paint_index"]) or entry["paint_index"] < 0 or entry["paint_index"] > 3:
			return false
	return true


static func _valid_cups(value: Variant, archived := false) -> bool:
	if not value is Dictionary or value.size() > MAX_CUPS:
		return false
	var completed := {}
	for cup_id: Variant in value:
		if not cup_id is String or not CUP_REQUIRES.has(cup_id) or not value[cup_id] is Dictionary:
			return false
		var entry: Dictionary = value[cup_id]
		# Historical standard/legacy entries retain their exact shape and seals.
		var tracked := entry.size() == CUP_TRACK_KEYS.size() or (not archived and entry.size() == CUP_TRACK_KEYS.size() + 1)
		if not tracked and entry.size() != CUP_KEYS.size():
			return false
		for key in CUP_KEYS:
			if not entry.has(key):
				return false
		if tracked:
			for key in CUP_TRACK_KEYS:
				if not entry.has(key):
					return false
			if not entry["status"] in CUP_STATUSES:
				return false
			if entry.size() == CUP_TRACK_KEYS.size() + 1:
				if not entry.has(CUP_BEST_KEY) or not _valid_cups({cup_id: entry[CUP_BEST_KEY]}, true):
					return false
			elif entry.has(CUP_BEST_KEY):
				return false
			if archived and entry["status"] not in ["completed", "legacy_completed"]:
				return false
		# Containers and element shapes are verified before any metadata check
		# indexes them, so malformed input is refused instead of aborting.
		if not entry["completed_event_ids"] is Array or entry["completed_event_ids"].size() > MAX_CUP_EVENTS:
			return false
		var events := {}
		for event_id: Variant in entry["completed_event_ids"]:
			if not _bounded_text(event_id, 96) or events.has(event_id):
				return false
			events[event_id] = true
		if not _is_int(entry["points"]) or entry["points"] < 0 or entry["points"] > MAX_SAFE_INT:
			return false
		if not entry["roster"] is Array or entry["roster"].size() > MAX_CUP_PARTICIPANTS:
			return false
		if tracked and (not entry["event_results"] is Array or entry["event_results"].size() > MAX_CUP_EVENTS):
			return false
		if tracked and entry["status"] != "legacy_completed" and entry["roster"].size() != MAX_CUP_PARTICIPANTS:
			return false
		var roster_seen := {}
		for participant: Variant in entry["roster"]:
			if not participant is Dictionary or (participant.size() != 3 and participant.size() != 7):
				return false
			if not participant.has("participant_id") or not participant.has("car_id") or not participant.has("points"):
				return false
			if tracked:
				if participant.size() != 7 and not (entry["status"] == "legacy_completed" and participant.size() == 3):
					return false
				for key in ["ai_recipe", "personality", "family", "ai_upgrades"]:
					if not participant.has(key):
						if entry["status"] == "legacy_completed" and participant.size() == 3:
							continue
						return false
				if participant.size() == 7:
					for key in ["ai_recipe", "personality", "family"]:
						if not _bounded_text(participant[key], 64):
							return false
					var upgrades: Variant = participant["ai_upgrades"]
					if not upgrades is Dictionary or upgrades.size() != 3:
						return false
					for category in UPGRADE_CATEGORIES:
						if not upgrades.has(category) or not _is_int(upgrades[category]) or upgrades[category] < 0 or upgrades[category] > 2:
							return false
			if not _bounded_text(participant["participant_id"], 32) or roster_seen.has(participant["participant_id"]):
				return false
			if not participant["car_id"] is String or not CAR_IDS.has(participant["car_id"]):
				return false
			if not _is_int(participant["points"]) or participant["points"] < 0 or participant["points"] > MAX_SAFE_INT:
				return false
			roster_seen[participant["participant_id"]] = true
		if tracked and not _valid_track_metadata(entry, cup_id):
			return false
		var current_completed: bool = not events.is_empty() and (not tracked or entry["status"] != "active")
		if archived and not current_completed:
			return false
		if entry.has(CUP_BEST_KEY):
			for prior_id: String in entry[CUP_BEST_KEY]["completed_event_ids"]:
				if events.has(prior_id):
					return false
			# An active replay can still satisfy prerequisites through its archive.
			completed[cup_id] = true
		elif current_completed:
			completed[cup_id] = true
	if archived:
		return true
	for cup_id: String in completed:
		for required: String in CUP_REQUIRES[cup_id]:
			if not completed.has(required):
				return false
	return true


## Career track metadata for one 11-field entry (plus optional archived best).
## Callers have already verified the roster, completed IDs, result containers
## and element shapes.
static func _valid_track_metadata(entry: Dictionary, cup_id: String) -> bool:
	if not _bounded_text(entry["human_id"], 32) or not _bounded_text(entry["difficulty"], 32):
		return false
	if not _is_int(entry["seed"]) or entry["seed"] < 0 or entry["seed"] > MAX_SAFE_INT:
		return false
	if not _bounded_text(entry["schedule_revision"], MAX_SCHEDULE_REVISION_LENGTH):
		return false
	if not _is_int(entry["award_place"]) or entry["award_place"] < 1 or entry["award_place"] > MAX_CUP_PARTICIPANTS:
		return false
	if not _bounded_text(entry["pending_token"], 160):
		return false
	var completed: Array = entry["completed_event_ids"]
	var results: Array = entry["event_results"]
	# A legacy completion keeps historical IDs without inventing results.
	if entry["status"] != "legacy_completed" and completed.size() != results.size():
		return false
	var ids := {}
	var points_by_id := {}
	for participant: Dictionary in entry["roster"]:
		ids[participant["participant_id"]] = true
		points_by_id[participant["participant_id"]] = 0
	if not ids.has(entry["human_id"]) and not (entry["status"] == "legacy_completed" and ids.is_empty()):
		return false
	for event_index in results.size():
		var event_result: Variant = results[event_index]
		if not event_result is Dictionary or event_result.size() != 2 or not event_result.has("event_id") or not event_result.has("classification"):
			return false
		if not _bounded_text(event_result["event_id"], 96):
			return false
		if completed[event_index] != event_result["event_id"]:
			return false
		var classification: Variant = event_result["classification"]
		if not classification is Dictionary or classification.size() != 2 or not classification.has("finish_order") or not classification.has("dnf"):
			return false
		var seen := {}
		for group in ["finish_order", "dnf"]:
			if not classification[group] is Array:
				return false
			var place := 0
			for pid: Variant in classification[group]:
				place += 1
				if not ids.has(pid) or seen.has(pid):
					return false
				seen[pid] = true
				if group == "finish_order" and place <= CupStandingsScript.POINTS_BY_PLACE.size():
					points_by_id[pid] += CupStandingsScript.POINTS_BY_PLACE[place - 1]
		# Every roster participant is classified exactly once across both
		# groups; AI DNFs are valid and earn zero.
		if seen.size() != ids.size():
			return false
		if classification["dnf"].has(entry["human_id"]):
			return false
	if entry["status"] != "legacy_completed" and entry["points"] != points_by_id.get(entry["human_id"], entry["points"]):
		return false
	var scheduled: int = CUP_SCHEDULED_EVENTS[cup_id]
	match entry["status"]:
		"legacy_completed":
			return results.is_empty() and entry["pending_token"] == "legacy-no-placements" and entry["award_place"] == LAST_PLACE
		"completed":
			if results.size() != scheduled or entry["pending_token"] != "complete":
				return false
			return _derived_place(entry) == entry["award_place"]
		"active":
			# Rounds remain and nothing is earned yet.
			if results.size() >= scheduled or entry["award_place"] != LAST_PLACE:
				return false
			return _is_pending_token(entry["pending_token"], cup_id, results.size())
	return false


## `cup_id:event-NNNNNNNNNNNN:round` bound to this cup's pending round.
static func _is_pending_token(token: String, cup_id: String, round_index: int) -> bool:
	var parts := token.split(":")
	if parts.size() != 3 or parts[0] != cup_id or parts[2] != str(round_index):
		return false
	return RegEx.create_from_string("^event-[0-9]{12}$").search(parts[1]) != null


## Human's final shared cup place from the stored classified results, or 0
## when the standings cannot be derived.
static func _derived_place(entry: Dictionary) -> int:
	var ids: Array = []
	var classifications: Array = []
	for participant: Dictionary in entry["roster"]:
		ids.append(participant["participant_id"])
	for event_result: Dictionary in entry["event_results"]:
		classifications.append(event_result["classification"])
	var standings := CupStandingsScript.compute(ids, classifications)
	if not standings["ok"]:
		return 0
	for row: Dictionary in standings["rows"]:
		if row["participant_id"] == entry["human_id"]:
			return int(row["cup_place"])
	return 0


static func _valid_records(value: Variant) -> bool:
	if not value is Dictionary or value.size() > MAX_RECORDS:
		return false
	for key: Variant in value:
		if not _bounded_text(key, 160) or not value[key] is Dictionary:
			return false
		var entry: Dictionary = value[key]
		if entry.size() != RECORD_KEYS.size():
			return false
		for field in RECORD_KEYS:
			if not entry.has(field):
				return false
		if not entry["car_id"] is String or not CAR_IDS.has(entry["car_id"]):
			return false
		for field in ["configuration_hash", "assists", "course_revision", "handling_revision", "timer_rule_revision", "style_rule_revision"]:
			if not _bounded_text(entry[field], 64):
				return false
		if not _is_int(entry["time_ms"]) or entry["time_ms"] <= 0 or entry["time_ms"] > MAX_SAFE_INT:
			return false
		if not _is_int(entry["event_sequence"]) or entry["event_sequence"] < 1 or entry["event_sequence"] > MAX_SAFE_INT:
			return false
	return true


static func _valid_ghosts(value: Variant) -> bool:
	if not value is Dictionary or value.size() > MAX_GHOSTS:
		return false
	for key: Variant in value:
		if not _bounded_text(key, 160) or not value[key] is Dictionary:
			return false
		var entry: Dictionary = value[key]
		if entry.size() != GHOST_KEYS.size():
			return false
		for field in GHOST_KEYS:
			if not entry.has(field):
				return false
		for field in ["path", "course_id", "car_id", "configuration_hash", "assists"]:
			if not _bounded_text(entry[field], 128):
				return false
		if not entry["path"].begins_with("user://ghosts/") or ".." in entry["path"] or "\\" in entry["path"]:
			return false
		if not _is_int(entry["duration_ms"]) or entry["duration_ms"] < 0 or entry["duration_ms"] > 3600000:
			return false
	return true


static func _valid_transactions(value: Variant, next_sequence: Variant) -> bool:
	if not _is_int(next_sequence) or next_sequence < 1 or next_sequence > MAX_SAFE_INT:
		return false
	if not value is Array or value.size() > MAX_APPLIED_TRANSACTIONS:
		return false
	var seen := {}
	for event_id: Variant in value:
		if not event_id is String or not RegEx.create_from_string("^event-[0-9]{12}$").search(event_id) or seen.has(event_id):
			return false
		var sequence: int = event_id.trim_prefix("event-").to_int()
		if sequence < 1 or sequence >= next_sequence:
			return false
		seen[event_id] = true
	return true


static func _valid_presets(value: Variant) -> bool:
	if not value is Dictionary or value.size() > MAX_CONTROL_PRESETS:
		return false
	for fingerprint: Variant in value:
		if not _bounded_text(fingerprint, 96) or not value[fingerprint] is Dictionary:
			return false
		var preset: Dictionary = value[fingerprint]
		if preset.size() != 5:
			return false
		for key in ["schema", "device_kind", "bindings", "deadzone", "sensitivity"]:
			if not preset.has(key):
				return false
		if preset["schema"] != BindingPresetScript.SCHEMA or not preset["device_kind"] in ["keyboard", "gamepad"]:
			return false
		if not preset["bindings"] is Dictionary:
			return false
		for codes: Variant in preset["bindings"].values():
			if not codes is Array or codes.size() > MAX_BINDING_CODES:
				return false
		for field in ["deadzone", "sensitivity"]:
			if not (preset[field] is int or preset[field] is float) or not is_finite(preset[field]):
				return false
		var kind := PlayerRosterScript.Device.DeviceKind.KEYBOARD if preset["device_kind"] == "keyboard" else PlayerRosterScript.Device.DeviceKind.GAMEPAD
		if BindingPresetScript.from_bindings(kind, preset["bindings"], float(preset["deadzone"]), float(preset["sensitivity"])) == null:
			return false
	return true


static func _valid_slots(value: Variant) -> bool:
	if not value is Array or value.size() != 4:
		return false
	for index in range(4):
		var slot: Variant = value[index]
		if not slot is Dictionary or slot.size() != 1 or not slot.has("settings") or not slot["settings"] is Dictionary:
			return false
		var settings: Dictionary = slot["settings"]
		if settings.size() != 6:
			return false
		for key in ["stability_assist", "auto_accelerate", "steering_smoothing", "camera_mode", "fov_deg", "hud_scale"]:
			if not settings.has(key):
				return false
		if not settings["stability_assist"] in PlayerRosterScript.STABILITY_LEVELS or not settings["auto_accelerate"] is bool:
			return false
		if not settings["camera_mode"] in PlayerRosterScript.CAMERA_MODES:
			return false
		for field in ["steering_smoothing", "fov_deg", "hud_scale"]:
			if not (settings[field] is int or settings[field] is float) or not is_finite(settings[field]):
				return false
		if settings["steering_smoothing"] < 0.0 or settings["steering_smoothing"] > 1.0 or settings["fov_deg"] < PlayerRosterScript.MIN_FOV_DEG or settings["fov_deg"] > PlayerRosterScript.MAX_FOV_DEG or settings["hud_scale"] < PlayerRosterScript.MIN_HUD_SCALE or settings["hud_scale"] > PlayerRosterScript.MAX_HUD_SCALE:
			return false
	return true


static func _default_slots() -> Array:
	var slots := []
	for _index in range(4):
		slots.append({"settings": PlayerRosterScript.SlotSettings.new().to_dictionary()})
	return slots


static func _bounded_text(value: Variant, maximum: int) -> bool:
	return value is String and value.length() > 0 and value.length() <= maximum and not _has_control(value)


static func _is_int(value: Variant) -> bool:
	return value is int


static func _has_control(text: String) -> bool:
	for index in range(text.length()):
		var code := text.unicode_at(index)
		if code < 32 or code == 127:
			return true
	return false


static func _settings_error(value: Variant) -> String:
	if not value is Dictionary or value.size() != 3:
		return "settings must contain exactly music_volume, effects_volume and units"
	for key in ["music_volume", "effects_volume"]:
		if not value.has(key) or not (value[key] is int or value[key] is float) or not is_finite(value[key]) or value[key] < 0 or value[key] > 1:
			return "invalid volume"
	if not value.has("units") or not value["units"] is String or not value["units"] in ["metric", "imperial"]:
		return "invalid units"
	return ""


static func _progress_error(value: Variant) -> String:
	if not value is Dictionary or value.size() != 3:
		return "progress must contain exactly races_completed, wins and best_lap_ms"
	for key in ["races_completed", "wins"]:
		if not value.has(key) or not _is_int(value[key]) or value[key] < 0 or value[key] > MAX_SAFE_INT:
			return "invalid progress counter"
	if not value.has("best_lap_ms") or not _is_int(value["best_lap_ms"]) or value["best_lap_ms"] < 0 or value["best_lap_ms"] > MAX_SAFE_INT:
		return "invalid best lap"
	if value["wins"] > value["races_completed"]:
		return "wins exceed races"
	return ""


static func _fail(code: String, message: String) -> Result:
	var result := Result.new()
	result.code = code
	result.message = message
	return result
