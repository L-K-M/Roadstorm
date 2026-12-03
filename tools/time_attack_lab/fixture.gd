extends RefCounted
## Synthetic reference data for pure-rule checks. It is not measured gameplay
## evidence and must never be copied into production medal records.

const SessionCode := preload("res://src/modes/time_attack_session.gd")

const CONFIG := {
	"mode": "time_attack",
	"car_id": "car.balanced_starter",
	"configuration": "stock",
	"configuration_hash": "fixture-stock-000",
	"assists": "standard",
	"course_id": "course.fixture",
	"course_revision": "fixture-course-r1",
	"handling_revision": "fixture-handling-r1",
	"engine_revision": "fixture-engine-r1",
}

const ROUTE := [41, 7, 93, 41]
const REFERENCE := {
	"schema": SessionCode.REFERENCE_SCHEMA,
	"revision": "fixture-measured-flying-r1",
	"provenance": "synthetic regression fixture; not gameplay evidence",
	"measured": true,
	"binding": CONFIG,
	"flying_lap_median_us": 100_001,
}


static func make_session(p_with_reference: bool = true) -> TimeAttackSession:
	var config: Dictionary = CONFIG.duplicate(true)
	var reference: Variant = REFERENCE.duplicate(true) if p_with_reference else null
	if reference != null:
		reference["binding"] = config.duplicate(true)
	var loaded := SessionCode.from_dictionary(config, ROUTE, reference)
	if not loaded["ok"]:
		push_error("fixture refused: " + str(loaded))
	return loaded.get("timer", loaded.get("session"))


static func crossing(p_gate_index: int, p_time_us: int, p_motion_kind: int = 0, p_forward: bool = true) -> Dictionary:
	return {
		"gate_index": p_gate_index,
		"crossing_time_us": p_time_us,
		"motion_kind": p_motion_kind,
		"forward": p_forward,
	}
