extends RefCounted
## Synthetic integer-arithmetic fixture, NOT a measured production reference.

const TimerCode := preload("res://src/modes/arcade_rush_timer.gd")

const CONFIG := {
	"mode": "arcade_rush",
	"course_id": "course.fixture",
	"car_id": "car.fixture",
	"laps": 1,
	"configuration": "stock",
	"difficulty": "rookie",
	"start": "standing",
	"assists": "standard",
	"engine_revision": "fixture-engine",
	"handling_revision": "fixture-handling",
	"course_revision": "fixture-course",
	"reference_driver_revision": "fixture-driver",
}

const REFERENCE := {
	"schema": TimerCode.REFERENCE_SCHEMA,
	"revision": "fixture-measured-revision-1",
	"provenance": "synthetic regression fixture; not gameplay evidence",
	"binding": CONFIG,
	"sector_us": [1_000_400, 2_000_400, 3_000_400, 4_000_400],
	"mistake_margin_us": [100, 200, 300, 400],
}

const EXPECTED_MS := {
	"rookie": [1201, 2401, 3601, 4801],
	"racer": [1101, 2201, 3301, 4401],
	"expert": [1021, 2041, 3061, 4081],
}


static func make_timer(p_difficulty: String = "rookie") -> ArcadeRushTimer:
	var config: Dictionary = CONFIG.duplicate(true)
	config["difficulty"] = p_difficulty
	var reference_record: Dictionary = REFERENCE.duplicate(true)
	reference_record["binding"] = config.duplicate(true)
	var loaded := TimerCode.from_dictionary(config, reference_record)
	if not loaded["ok"]:
		push_error("fixture refused: " + str(loaded))
	return loaded.get("timer")


static func crossing(p_gate: int, p_time_us: int, p_motion_kind: int = 0) -> Dictionary:
	return {"gate_index": p_gate, "crossing_time_us": p_time_us, "motion_kind": p_motion_kind}
