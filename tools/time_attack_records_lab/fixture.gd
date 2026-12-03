extends RefCounted
## Synthetic pure-contract fixtures. These are not measured gameplay evidence.

const Session := preload("res://src/modes/time_attack_session.gd")
const Schema := preload("res://src/save/profile_schema_v2.gd")
const Records := preload("res://src/modes/time_attack_records.gd")

const CONFIG := {
	"mode": "time_attack", "car_id": "car.balanced_starter", "configuration": "stock",
	"configuration_hash": "fixture-stock-000", "assists": "standard",
	"course_id": "course.fixture", "course_revision": "fixture-course-r1",
	"handling_revision": "fixture-handling-r1", "engine_revision": "fixture-engine-r1",
}
const ROUTE := [41, 7, 93, 41]


static func profile() -> Dictionary:
	var value := Schema.default_profile()
	value["checksum"] = Schema.checksum_for(value)
	return value


static func event(p_sequence: int) -> String:
	return "event-%012d" % p_sequence


static func session_state(p_state: String) -> Dictionary:
	var loaded := Session.from_dictionary(CONFIG.duplicate(true), ROUTE.duplicate())
	if p_state == "invalid":
		loaded["session"].consume_tick([{"gate_index": 7, "crossing_time_us": 1}], 1)
	elif p_state == "running":
		loaded["session"].consume_tick([_crossing(41, 1_000)], 1_000)
	return loaded["session"].snapshot()


static func complete(p_lap_us: int, p_config: Variant = null) -> Dictionary:
	var config: Dictionary = CONFIG.duplicate(true) if p_config == null else CONFIG.duplicate(true)
	if p_config != null:
		config.merge(p_config, true)
	var loaded := Session.from_dictionary(config, ROUTE.duplicate())
	if not loaded["ok"]:
		push_error("fixture session refused: " + str(loaded))
		return {}
	var session: TimeAttackSession = loaded["session"]
	session.consume_tick([_crossing(41, 10_000)], 10_000)
	return session.consume_tick([
		_crossing(7, 10_000), _crossing(93, 10_000), _crossing(41, 10_000 + p_lap_us),
	], 10_000 + p_lap_us)


static func complete_with_config(p_lap_us: int, p_config: Dictionary) -> Dictionary:
	return complete(p_lap_us, p_config)


static func full_profile() -> Dictionary:
	var value := profile()
	for index in range(Schema.MAX_RECORDS):
		var config := CONFIG.duplicate(true)
		config["course_id"] = "course.fixture" if index == 0 else "course.full_%02d" % index
		var snapshot := complete(50_000, config)
		value["records"][Records._key_for(Records._binding_for(snapshot["identity"]))] = Records._record_for(
			Records._binding_for(snapshot["identity"]), Records.milliseconds_for(int(snapshot["lap_time_us"])), 1
		)
	value["checksum"] = Schema.checksum_for(value)
	return value


static func _crossing(p_gate: int, p_time_us: int) -> Dictionary:
	return {"gate_index": p_gate, "crossing_time_us": p_time_us, "motion_kind": 0, "forward": true}
