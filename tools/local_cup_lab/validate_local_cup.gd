extends SceneTree
## Focused pinned-Godot contract checks for the stock Local Cup session core.
## No scenes, physics, profiles, rewards or shared caches are used.

const Cup := preload("res://src/progression/local_cup.gd")
const Catalog := preload("res://src/progression/cup_catalog.gd")
const Cars := preload("res://src/data/car_catalog.gd")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var loaded := Catalog.load_default()
	_check(loaded["ok"], "cup catalog loads")
	if loaded["ok"]:
		_availability(loaded["catalog"])
		for cup_id in Catalog.cup_ids(loaded["catalog"]):
			for humans in range(2, 5):
				_full_schedule(loaded["catalog"], cup_id, humans)
		_dnf_withdrawal_and_refusals(loaded["catalog"])
		_stock_snapshot(loaded["catalog"])
		_binding_refusals(loaded["catalog"])
	print("LOCAL_CUP_LAB_SUMMARY ", JSON.stringify({"checks": checks, "failures": failures}))
	print("CHECKS_TOTAL=", checks, " CHECKS_FAILED=", failures.size())
	quit(0 if failures.is_empty() else 1)


func _availability(catalog: Dictionary) -> void:
	var ids := Catalog.local_cup_available_cup_ids(catalog)
	_check(ids.size() == 4 and ids == Catalog.cup_ids(catalog), "all four local schedules ignore career gates")
	var invalid := Cup.create(catalog, "cup.missing", {}, null, "rookie", 0)
	_check(invalid["code"] == "invalid_shape", "config is validated before cup selection")
	_check(Cup.create(catalog, "cup.coastal", {}, null, "rookie", 0)["code"] == "invalid_shape", "valid config is required")


func _fixture(catalog: Dictionary, cup_id: String, humans: int) -> Dictionary:
	var roster := PlayerRoster.new()
	var players: Array = []
	for slot in humans:
		var device := PlayerRoster.Device.keyboard() if slot == 0 else PlayerRoster.Device.gamepad(slot, "lab-guid-%d" % slot, "Lab pad %d" % slot)
		_check(roster.join(device, slot) == PlayerRoster.Refusal.NONE, "fixture joins slot %d" % slot)
		var player := {
			"slot": slot, "device_id": device.id(), "device_kind": "keyboard" if slot == 0 else "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": Cars.CURRENT_IDS[slot], "car_revision": "lab", "ready": true,
			"settings": roster.slot_settings(slot).to_dictionary(),
			"binding_preset": BindingPreset.for_device(device.kind).to_dictionary(),
			"control_preference": roster.preference_for(device).to_dictionary(),
		}
		players.append(player)
	var config := {
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run",
		"course_revision": "lab", "host_slot": 0, "players": players,
		"stock_loaners": true, "career_rewards": false,
	}
	var validated := LocalRaceConfig.validate(config)
	_check(validated.ok, "fixture uses real LocalRaceConfig contract")
	var lifecycle := SessionLifecycle.new(roster)
	for slot in humans:
		_check(lifecycle.bind_participant(slot, "cup.slot.%d" % slot)["ok"], "human participant is bound")
	var started := Cup.create(catalog, cup_id, config, lifecycle, "expert", 17)
	_check(started["ok"], "cup starts: %s" % started.get("error", started.get("code")))
	return {"cup": started, "lifecycle": lifecycle, "roster": roster, "catalog": catalog, "config": config}


func _full_schedule(catalog: Dictionary, cup_id: String, humans: int) -> void:
	var fixture := _fixture(catalog, cup_id, humans)
	var cup: LocalCup = fixture["cup"]["session"]
	var lifecycle: SessionLifecycle = fixture["lifecycle"]
	var ids: Array = cup.participant_ids()
	_check(ids.size() == 8, "fixed field holds eight for %d humans" % humans)
	_check(cup.snapshot()["standings"].size() == 8, "zero standings are available at start")
	var scheduled: Array = Catalog.cup_by_id(catalog, cup_id)["course_ids"]
	for round in scheduled.size():
		var pending := cup.event()
		_check(pending["ok"], "round %d has a pending event" % round)
		var bound: Dictionary = pending["event"]
		_check(bound["course_id"] == scheduled[round] and bound["laps"] == 3, "round binds catalog course and three laps")
		_check(bound["difficulty"] == "expert" and bound["seed"] == 17, "difficulty and seed remain frozen")
		var grid: Array = bound["grid"]
		_check(grid.size() == 8 and grid.filter(func(e: Dictionary) -> bool: return e["controller"] == "human").size() == humans, "fixed human count plus AI fills grid")
		_check(grid.all(func(e: Dictionary) -> bool: return e["upgrades"] == {"engine": 0, "tires": 0, "chassis": 0}), "stock upgrades remain zero")
		_check(grid.slice(0, humans).all(func(e: Dictionary) -> bool: return int(e["slot"]) >= 0), "initial human slots stay fixed")
		_check(grid.slice(humans).all(func(e: Dictionary) -> bool: return int(e["slot"]) == -1), "AI remain fixed non-human entrants")
		var families := grid.filter(func(e: Dictionary) -> bool: return e["family"] == "roadstormer").size()
		_check(families == 2, "default mixed field includes two Roadstormers")
		var frozen := grid.duplicate(true)
		_check(lifecycle.request_pause()["ok"] and not lifecycle.can_advance_race(), "pause suppresses advancement")
		_check(lifecycle.request_resume()["ok"], "resume restores lifecycle")
		var before := cup.snapshot()
		_check(cup.complete("tap.%d" % round, bound["course_id"], {"finish_order": ids, "dnf": []})["code"] == "stale-event", "tap cannot advance progress")
		_check(cup.complete(bound["event_id"], bound["course_id"], {"finish_order": ids.slice(0, 7), "dnf": ["cup.unknown"]})["code"] == "event-unknown-participant", "unknown participant is refused")
		_check(cup.snapshot() == before, "tap leaves every progress byte unchanged")
		var result: Dictionary = cup.complete(bound["event_id"], bound["course_id"], {"finish_order": ids, "dnf": []})
		_check(result["ok"] and result["completed_rounds"] == round + 1, "event commits exactly once")
		var replay: Dictionary = cup.complete(bound["event_id"], bound["course_id"], {"finish_order": ids, "dnf": []})
		_check(replay["ok"] and replay["code"] == "already-applied" and cup.completed_rounds() == round + 1, "identical replay is a no-op")
		_check(replay["standings"] == result["standings"], "replay preserves standings")
		var reversed_ids: Array = ids.duplicate()
		reversed_ids.reverse()
		_check(cup.complete(bound["event_id"], bound["course_id"], {"finish_order": reversed_ids, "dnf": []})["code"] == "conflicting-event-result", "conflicting replay is refused")
		var next := cup.event()
		if next["ok"]:
			var fixed_after: Array = []
			for entry: Dictionary in next["event"]["grid"]:
				fixed_after.append({"participant_id": entry["participant_id"], "car_id": entry["car_id"], "family": entry["family"], "personality": entry["personality"]})
			var fixed_before: Array = []
			for entry: Dictionary in frozen:
				fixed_before.append({"participant_id": entry["participant_id"], "car_id": entry["car_id"], "family": entry["family"], "personality": entry["personality"]})
			_check(fixed_after == fixed_before, "AI assignments and frozen roster survive rounds")
			_check((next["event"]["grid"] as Array)[0]["points"] == 10 * (round + 1), "grid carries cumulative fixed-roster points")
	_check(cup.is_complete(), "full schedule completes")
	_check(cup.event()["code"] == "cup-complete", "completed cup has no extra event")
	_check(cup.snapshot()["standings"][0]["points"] == 10 * scheduled.size(), "existing points and tie-breaker govern full schedule")


func _dnf_withdrawal_and_refusals(catalog: Dictionary) -> void:
	var fixture := _fixture(catalog, "cup.coastal", 2)
	var cup: LocalCup = fixture["cup"]["session"]
	var lifecycle: SessionLifecycle = fixture["lifecycle"]
	var ids: Array = cup.participant_ids()
	var first: Dictionary = cup.event()["event"]
	var order: Array = ids.duplicate()
	order.remove_at(0)
	var before := cup.snapshot()
	_check(cup.complete(first["event_id"], first["course_id"], {"finish_order": [ids[0], ids[0]], "dnf": order})["code"] == "event-duplicate-participant", "duplicate classification is refused")
	_check(cup.snapshot() == before, "malformed result changes nothing")
	_check(cup.complete(first["event_id"], first["course_id"], {"finish_order": order, "dnf": []})["code"] == "event-incomplete", "incomplete classification is refused")
	_check(cup.complete(first["event_id"], "course.metro_sunset", {"finish_order": order, "dnf": [ids[0]]})["code"] == "course-mismatch", "wrong course is refused")
	var result := cup.complete(first["event_id"], first["course_id"], {"finish_order": order, "dnf": [ids[0]]})
	_check(result["ok"], "ordinary human DNF commits")
	_check(cup.event()["event"]["grid"][0]["controller"] == "human", "ordinary DNF keeps human on next grid")
	_check(cup.snapshot()["standings"].filter(func(r: Dictionary) -> bool: return r["participant_id"] == ids[0])[0]["points"] == 0, "DNF earns zero")
	_check(cup.withdraw(0)["ok"], "explicit withdrawal is accepted")
	_check(cup.withdraw(0)["code"] == "already-withdrawn", "duplicate withdrawal is refused")
	var second: Dictionary = cup.event()["event"]
	_check(second["grid"][0]["controller"] == "human", "withdrawal does not change the live event early")
	var committed := cup.complete(second["event_id"], second["course_id"], {"finish_order": ids, "dnf": []})
	_check(committed["ok"] and committed["standings"].filter(func(r: Dictionary) -> bool: return r["participant_id"] == ids[0])[0]["points"] == 10, "withdrawn entrant keeps previous standings and can score as AI")
	_check(cup.completed_rounds() == 2 and cup.is_complete(), "withdrawal still completes the schedule")
	var after := cup.snapshot()
	_check(after["results"][0]["dnf"] == [ids[0]], "committed DNF remains immutable")
	_check(lifecycle.is_slot_ai(0), "SessionLifecycle confirms conversion at the boundary")


func _stock_snapshot(catalog: Dictionary) -> void:
	var fixture := _fixture(catalog, "cup.skyline", 4)
	var cup: LocalCup = fixture["cup"]["session"]
	_check(Cup.create(catalog, "cup.not_real", fixture["config"], fixture["lifecycle"], "rookie", 1)["code"] == "unknown-cup", "unknown cup is refused")
	_check(Cup.create(catalog, "cup.skyline", fixture["config"], fixture["lifecycle"], "hard", 1)["code"] == "invalid-difficulty", "unknown difficulty is refused")
	_check(Cup.create(catalog, "cup.skyline", fixture["config"], fixture["lifecycle"], "rookie", -1)["code"] == "invalid-seed", "negative seed is refused")
	var classic := Cup.create(catalog, "cup.skyline", fixture["config"], fixture["lifecycle"],
		"rookie", 0, Catalog.AiFamilyPreference.CLASSIC_ONLY)
	_check(classic["ok"], "Classic Only uses the same stock cup rules")
	var classic_grid: Array = classic["session"].event()["event"]["grid"]
	_check(classic_grid.slice(4).all(func(entry: Dictionary) -> bool: return entry["family"] == "classic_racer"),
		"Classic Only contains no learned entrants")
	var snap := cup.snapshot()
	_check(snap["stock_pool"] == Cars.CURRENT_IDS, "all twelve stock loaners are snapshotted")
	_check(cup.select_car(0, Cars.CURRENT_IDS[11])["ok"], "human selects within stock snapshot between rounds")
	_check(cup.event()["event"]["grid"][0]["car_id"] == Cars.CURRENT_IDS[11], "selected loaner reaches frozen next grid")
	_check(cup.select_car(1, "car.not_real")["code"] == "car-not-in-snapshot", "unknown loaner is refused")
	_check(cup.select_car(7, Cars.CURRENT_IDS[0])["code"] == "unknown-participant", "AI slot cannot be casually replaced")
	snap["roster"][0]["car_id"] = "car.tampered"
	snap["results"].append({"event_id": "tap"})
	_check(cup.snapshot()["roster"][0]["car_id"] != "car.tampered" and cup.completed_rounds() == 0, "snapshots cannot mutate the session")
	var event := cup.event()
	event["event"]["grid"][0]["car_id"] = "car.tampered"
	_check(cup.event()["event"]["grid"][0]["car_id"] == Cars.CURRENT_IDS[11], "event handoffs are defensive copies")


func _binding_refusals(catalog: Dictionary) -> void:
	var a := _fixture(catalog, "cup.coastal", 2)
	var b := _fixture(catalog, "cup.coastal", 2)
	var first: LocalCup = a["cup"]["session"]
	var other: LocalCup = b["cup"]["session"]
	var pending: Dictionary = first.event()["event"]
	var result := {"finish_order": first.participant_ids(), "dnf": []}
	_check(other.complete(pending["event_id"], pending["course_id"], result)["code"] == "stale-event",
		"an earlier room's identical seed and schedule cannot commit this room")
	_check(first.complete(pending["event_id"], pending["course_id"], result)["ok"], "correct room commits")
	_check(first.complete(pending["event_id"], "course.stormpeak_finale", result)["code"] == "course-mismatch",
		"a committed result remains bound to its original course")
	var solo_config: Dictionary = a["config"].duplicate(true)
	solo_config["players"].pop_back()
	var solo_roster := PlayerRoster.new()
	solo_roster.join(PlayerRoster.Device.keyboard(), 0)
	var solo := SessionLifecycle.new(solo_roster)
	solo.bind_participant(0, "cup.slot.0")
	_check(Cup.create(catalog, "cup.coastal", solo_config, solo, "expert", 17)["code"] == "invalid-player-count",
		"one player enters solo Career instead of Local Cup")
	var mismatched: Dictionary = a["config"].duplicate(true)
	mismatched["players"][1]["device_guid"] = "different-pad-fingerprint"
	_check(Cup.create(catalog, "cup.coastal", mismatched, a["lifecycle"], "expert", 17)["code"] == "device-mismatch",
		"the handoff device must own its frozen roster slot")


func _check(condition: bool, message: String) -> void:
	checks += 1
	if not condition:
		failures.append(message)
		printerr("LOCAL_CUP_FAIL ", message)
