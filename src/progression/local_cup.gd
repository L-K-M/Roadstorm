class_name LocalCup
extends RefCounted
## Pure, in-memory Local Cup session core with frozen Stock/Garage snapshots.
##
## CupCatalog owns the schedule and points. The validated LocalRaceConfig
## owns the device and car selections. Garage cups also freeze one saved
## loadout per unlocked car and share it with every entrant using that car.
## This service keeps the season in memory and performs no profile writes.

const Catalog := preload("res://src/progression/cup_catalog.gd")
const Standings := preload("res://src/progression/cup_standings.gd")
const LocalConfig := preload("res://src/presentation/local_race_config.gd")
const Cars := preload("res://src/data/car_catalog.gd")
const Event := preload("res://src/modes/event_config.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const SNAPSHOT_SCHEMA := "roadstorm.local_cup.v1"
const AI_NAMES := ["Pip", "Nova", "Brick", "Sable", "Comet", "Rook", "Juno", "Dash"]
const CLASSIC_PERSONALITIES := ["cautious", "balanced", "assertive"]

var _cup: Dictionary
var _roster: Array[Dictionary] = []
var _results: Array[Dictionary] = []
var _lifecycle: SessionLifecycle = null
var _car_pool: Array[String] = []
var _garage_mode := "stock"
var _loadouts: Dictionary = {}
var _difficulty := ""
var _seed := 0
var _withdrawn: Dictionary = {}
var _pending_withdrawals: Dictionary = {}
var _ended_without_scoring := false
var _session_id := ""

## `config_data` must pass LocalRaceConfig.validate. The lifecycle must own
## the same PlayerRoster and have each human bound to slot.participant_id.
## Explicit difficulty/seed are the frozen event settings from the lobby.
static func create(catalog: Dictionary, cup_id: String, config_data: Variant,
		lifecycle: SessionLifecycle, difficulty: String, seed: int,
		ai_preference: int = Catalog.AiFamilyPreference.MIXED,
		garage_mode := "stock", selected_profile: Dictionary = {}) -> Dictionary:
	## The lobby must first build and validate an ordinary v1 LocalRaceConfig,
	## then choose garage_mode (stock/garage). Garage requires the selected,
	## schema-valid profile. Its checksum and unlocked pool are validated here;
	## this service never retains or writes the caller's profile.
	if garage_mode not in ["stock", "garage"]:
		return _fail("invalid-garage-mode", "Garage mode must be stock or garage")
	var checked := LocalConfig.validate(config_data)
	if not checked.ok:
		return {"ok": false, "code": checked.code, "error": checked.message, "changed": false}
	if checked.config.players.size() < 2:
		return _fail("invalid-player-count", "Local Cup requires two to four players")
	if not Catalog.local_cup_available_cup_ids(catalog).has(cup_id):
		return _fail("unknown-cup", "Unknown local cup " + cup_id)
	if lifecycle == null or lifecycle.roster() == null:
		return _fail("lifecycle-required", "A bound local SessionLifecycle is required")
	if difficulty not in Event.DIFFICULTIES:
		return _fail("invalid-difficulty", "Difficulty must be rookie, racer or expert")
	if seed < 0 or seed > 9_999_999_999:
		return _fail("invalid-seed", "Seed must be a nonnegative bounded integer")
	var service := LocalCup.new()
	service._cup = Catalog.cup_by_id(catalog, cup_id)
	service._lifecycle = lifecycle
	service._difficulty = difficulty
	service._seed = seed
	service._garage_mode = garage_mode
	var loadouts := _frozen_loadouts(garage_mode, selected_profile)
	if not loadouts["ok"]:
		return loadouts
	service._car_pool.assign(loadouts["pool"])
	service._loadouts = loadouts["loadouts"]
	for player: Dictionary in checked.config.players:
		if not service._car_pool.has(player["car_id"]):
			return _fail("car-not-in-snapshot", "Selected car is outside the frozen cup pool")
	return _finish_start(service, checked.config, ai_preference)


static func _frozen_loadouts(mode: String, selected_profile: Dictionary) -> Dictionary:
	if mode == "stock":
		return {"ok": true, "pool": Cars.CURRENT_IDS, "loadouts": {}}
	var checked := Schema.validate(selected_profile)
	if not checked.ok:
		return _fail("invalid-profile:" + checked.code, checked.message)
	var pool: Array[String] = []
	var loadouts := {}
	for car_id: String in (checked.profile["unlocked_car_ids"] as Array):
		var resolved := Loadout.resolve(checked.profile, car_id, Loadout.Context.CAREER)
		if not resolved.ok:
			return _fail(resolved.code, resolved.message)
		pool.append(car_id)
		loadouts[car_id] = resolved.loadout.duplicate(true)
	if pool.is_empty():
		return _fail("empty-garage", "The selected profile has no unlocked cars")
	return {"ok": true, "pool": pool, "loadouts": loadouts}



static func _finish_start(service: LocalCup, config: LocalRaceConfig, ai_preference: int) -> Dictionary:
	var roster := service._lifecycle.roster()
	if roster.host_slot() != config.host_slot:
		return _fail("host-mismatch", "The handoff host must match the local room host")
	var occupied := 0
	for index in range(roster.slot_count()):
		if roster.device_at(index) != null:
			occupied += 1
	if occupied != config.players.size():
		return _fail("roster-mismatch", "The fixed roster must match the ready local slots")
	var humans: Array[int] = []
	for player: Dictionary in config.players:
		var slot := int(player["slot"])
		var device := roster.device_at(slot)
		if device == null or device.id() != player["device_id"] or device.guid != player["device_guid"]:
			return _fail("device-mismatch", "Slot %d is not owned by the handoff device" % slot)
		if service._lifecycle.participant_for_slot(slot) != "cup.slot.%d" % slot:
			return _fail("participant-mismatch", "Slot %d is not bound to its fixed participant" % slot)
		humans.append(slot)
	humans.sort()
	var families := Catalog.roster_families(humans.size(), ai_preference)
	if not families["ok"]:
		return _fail(families["code"], families["error"])
	for slot in humans:
		var id := "cup.slot.%d" % slot
		var player := _player(config, slot)
		service._roster.append({
			"participant_id": id, "slot": slot, "family": "human", "personality": "human",
			"name": "Player %d" % (slot + 1), "car_id": player["car_id"], "upgrades": _stock_upgrades(),
		})
	var roadstormers := int(families["roadstormer"])
	var ai_index := 0
	while service._roster.size() < Catalog.FIELD_SIZE:
		var family := "roadstormer" if ai_index < roadstormers else "classic_racer"
		var id := "cup.ai.%d" % ai_index
		var personality: String = CLASSIC_PERSONALITIES[ai_index % CLASSIC_PERSONALITIES.size()]
		if ai_index < roadstormers:
			personality = "surge" if ai_index == 0 else "switch"
		var car_id := service._car_pool[(service._seed + ai_index * 5) % service._car_pool.size()]
		service._roster.append({
			"participant_id": id, "slot": -1, "family": family,
			"personality": personality,
			"name": AI_NAMES[ai_index % AI_NAMES.size()],
			"car_id": car_id, "upgrades": _stock_upgrades(),
		})
		ai_index += 1
	# Distinguish repeated local rooms even if course, seed and roster repeat.
	service._session_id = "%s:%d" % [service._cup["cup_id"], service.get_instance_id()]
	var result := service.snapshot()
	result["ok"] = true
	result["code"] = "cup-started"
	result["session"] = service
	return result


static func _player(config: LocalRaceConfig, slot: int) -> Dictionary:
	for player: Dictionary in config.players:
		if int(player["slot"]) == slot:
			return player
	return {}


static func _stock_upgrades() -> Dictionary:
	return {"engine": 0, "tires": 0, "chassis": 0}


func is_garage() -> bool:
	return _garage_mode == "garage"


func car_pool() -> Array[String]:
	return _car_pool.duplicate()


func frozen_loadout(car_id: String) -> Dictionary:
	var saved: Dictionary = _loadouts.get(car_id, {})
	return saved.duplicate(true)


## The next immutable event handoff. Callers must race exactly this grid,
## course and lap count, then pass event_id back to complete().
func event() -> Dictionary:
	if _ended_without_scoring:
		return _fail("cup-ended", "The cup ended without scoring the current round")
	if _cup.is_empty() or _results.size() >= (_cup["course_ids"] as Array).size():
		return _fail("cup-complete", "No pending round remains")
	var round := _results.size()
	var rows := _standings()
	var grid: Array[Dictionary] = []
	for entry: Dictionary in _roster:
		var item := entry.duplicate(true)
		item["controller"] = controller_for(item["participant_id"])
		item["points"] = _points(rows, item["participant_id"])
		if is_garage():
			item["loadout"] = frozen_loadout(item["car_id"])
		grid.append(item)
	var handoff := {
		"event_id": "%s:event.%d" % [_session_id, round], "round": round,
		"course_id": (_cup["course_ids"] as Array)[round], "laps": int(_cup["laps"]),
		"grid": grid, "difficulty": _difficulty, "seed": _seed,
	}
	return {"ok": true, "code": "event-ready", "cup_id": _cup["cup_id"], "event": handoff}


## Commit a full eight-entry classification. An identical replay is a no-op;
## a conflicting replay, stale round/course or malformed classification changes
## nothing. Ordinary DNF commits zero points without withdrawing the human.
func complete(event_id: String, course_id: String, classification: Dictionary) -> Dictionary:
	if _ended_without_scoring:
		return _fail("cup-ended", "The cup ended without scoring the current round")
	if _cup.is_empty():
		return _fail("cup-not-started", "No local cup is active")
	for prior: Dictionary in _results:
		if prior["event_id"] == event_id:
			if prior["course_id"] != course_id:
				return _fail("course-mismatch", "Result course does not match the committed round")
			if prior["finish_order"] == classification.get("finish_order") and prior["dnf"] == classification.get("dnf"):
				var same := snapshot()
				same["ok"] = true
				same["code"] = "already-applied"
				same["changed"] = false
				return same
			return _fail("conflicting-event-result", "This event ID already has a different immutable result")
	if _results.size() >= (_cup["course_ids"] as Array).size():
		return _fail("cup-complete", "No pending round remains")
	var pending := event()
	if not pending["ok"]:
		return pending
	var bound: Dictionary = pending["event"]
	if event_id != bound["event_id"]:
		return _fail("stale-event", "Result does not name the pending round token")
	if course_id != bound["course_id"]:
		return _fail("course-mismatch", "Round %d is scheduled on %s" % [int(bound["round"]) + 1, bound["course_id"]])
	var validated := Standings.validate_event(participant_ids(), classification)
	if not validated["ok"]:
		return _fail(validated["code"], validated["error"])
	# Lifecycle owns withdrawal conversion. Applying the boundary here keeps
	# conversion out of the event just completed and takes effect on the next grid.
	for id: String in _pending_withdrawals:
		if id not in classification["dnf"]:
			return _fail("withdrawal-must-dnf", "Classification must mark the withdrawn participant DNF")
	var boundary := _apply_withdrawal_boundary()
	if not boundary["ok"]:
		return boundary
	var stored := {
		"event_id": event_id, "course_id": course_id,
		"finish_order": classification["finish_order"].duplicate(),
		"dnf": classification["dnf"].duplicate(),
	}
	_results.append(stored)
	var result := snapshot()
	result["ok"] = true
	result["code"] = "cup-complete" if is_complete() else "event-completed"
	result["changed"] = true
	return result


## Explicit withdrawal is permanent for this fixed slot. SessionLifecycle
## queues the conversion; this service applies it only after that event commits.
func withdraw(slot: int) -> Dictionary:
	if _ended_without_scoring:
		return _fail("cup-ended", "The cup has ended")
	if is_complete():
		return _fail("cup-complete", "The cup has no remaining rounds")
	if _lifecycle == null or not _lifecycle.roster().is_slot_index_valid(slot):
		return _fail("invalid-slot", "Slot is not in the fixed roster")
	var id := "cup.slot.%d" % slot
	if _withdrawn.has(id) or _pending_withdrawals.has(id) or _lifecycle.is_slot_ai(slot):
		return _fail("already-withdrawn", "The fixed participant is already AI-driven")
	var decision := _lifecycle.withdraw_to_ai(slot)
	if not decision["ok"]:
		return _fail(decision["code_name"], decision["error"])
	_pending_withdrawals[id] = true
	return {"ok": true, "code": "withdrawal-pending", "participant_id": id, "changed": true}


## True while a fixed roster seat remains human-owned and has not explicitly
## withdrawn. Disconnected and retired slots still own their cup seat.
func has_non_withdrawn_human() -> bool:
	for entry: Dictionary in _roster:
		var id := str(entry["participant_id"])
		if controller_for(id) == "human" and not _pending_withdrawals.has(id):
			return true
	return false


## End an in-memory cup when no active human remains. Previously committed
## rounds and standings remain readable; the uncommitted round gains no result.
func end_without_scoring() -> Dictionary:
	if _ended_without_scoring:
		var same := snapshot()
		same["ok"] = true
		same["code"] = "already-ended"
		same["changed"] = false
		return same
	if has_non_withdrawn_human():
		return _fail("active-humans-remain", "A human still owns a seat in this cup")
	_ended_without_scoring = true
	var result := snapshot()
	result["ok"] = true
	result["code"] = "cup-ended-without-scoring"
	result["changed"] = true
	return result


func _apply_withdrawal_boundary() -> Dictionary:
	if _lifecycle == null:
		return _fail("withdrawal-boundary-failed", "SessionLifecycle is unavailable")
	var boundary := _lifecycle.apply_event_boundary()
	if not boundary["ok"]:
		return _fail("withdrawal-boundary-failed", boundary["error"])
	for slot: int in boundary["converted_slots"]:
		var id := "cup.slot.%d" % slot
		_withdrawn[id] = true
		_pending_withdrawals.erase(id)
	return {"ok": true, "changed": not boundary["converted_slots"].is_empty(),
		"converted_slots": boundary["converted_slots"], "host_slot": boundary["host_slot"]}



## Human selection between rounds only. The car must be in the frozen pool.
func select_car(slot: int, car_id: String) -> Dictionary:
	if is_complete():
		return _fail("cup-complete", "The cup has no remaining rounds")
	if not _car_pool.has(car_id):
		return _fail("car-not-in-snapshot", "Car is outside the frozen cup pool")
	var id := "cup.slot.%d" % slot
	if _pending_withdrawals.has(id):
		return _fail("withdrawal-pending", "Withdrawn slots keep their current car until the accepted boundary")
	for entry: Dictionary in _roster:
		if entry["participant_id"] != id:
			continue
		if controller_for(id) != "human":
			return _fail("slot-not-human", "Withdrawn slots keep their assigned car")
		entry["car_id"] = car_id
		return {"ok": true, "code": "car-selected", "changed": true, "participant_id": id}
	return _fail("unknown-participant", "Slot is not an initial human participant")


func controller_for(participant_id: String) -> String:
	for entry: Dictionary in _roster:
		if entry["participant_id"] != participant_id:
			continue
		if int(entry["slot"]) < 0 or _withdrawn.has(participant_id):
			return "ai"
		if _lifecycle != null and _lifecycle.is_slot_ai(int(entry["slot"])):
			return "ai"
		return "human"
	return "ai"


func participant_ids() -> Array:
	var ids: Array = []
	for entry: Dictionary in _roster:
		ids.append(entry["participant_id"])
	return ids


func is_complete() -> bool:
	return _ended_without_scoring or (not _cup.is_empty() and _results.size() == (_cup["course_ids"] as Array).size())


func completed_rounds() -> int:
	return _results.size()


## A defensive snapshot: mutating it cannot change this session.
func snapshot() -> Dictionary:
	var result := {
		"schema": SNAPSHOT_SCHEMA, "ok": false, "code": "snapshot", "changed": false,
		"cup_id": _cup.get("cup_id", ""), "session_id": _session_id,
		"schedule": (_cup.get("course_ids", []) as Array).duplicate(),
		"laps": int(_cup.get("laps", 0)), "difficulty": _difficulty, "seed": _seed,
		"stock_pool": car_pool(), "roster": _roster.duplicate(true),
		"completed_rounds": _results.size(), "complete": is_complete(),
		"ended_without_scoring": _ended_without_scoring,
		"results": _results.duplicate(true), "standings": _standings(),
		"participant_ids": participant_ids(),
	}
	if is_garage():
		result["garage_mode"] = _garage_mode
		result["loadouts"] = _loadouts.duplicate(true)
	return result


func _standings() -> Array:
	if _cup.is_empty():
		return []
	var computed := Standings.compute(participant_ids(), _classifications())
	return computed["rows"] if computed["ok"] else []


func _classifications() -> Array:
	var values: Array = []
	for result: Dictionary in _results:
		values.append({"finish_order": result["finish_order"], "dnf": result["dnf"]})
	return values


func _points(rows: Array, participant_id: String) -> int:
	for row: Dictionary in rows:
		if row["participant_id"] == participant_id:
			return int(row["points"])
	return 0


static func _fail(code: String, message: String) -> Dictionary:
	return {"ok": false, "code": code, "error": message, "changed": false}
