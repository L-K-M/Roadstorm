extends SceneTree
## ci-timeout: 120
## Regression: the SessionLifecycle decision log must stay bounded during live
## local input. RaceWorld samples every human seat through
## LocalRaceControls -> InputRouter.tick -> SessionLifecycle.sample_input once
## per fixed tick, and each accepted sample is a logged decision. Before the
## fix the log kept every record (about 0.9 KB each), so four seats grew static
## memory by about 3.7 KB per tick, and a Local Cup kept growing across rounds
## because its controls outlive each RaceWorld.
## Run: godot --headless --path <private-checkout> --script tests/input/session_decision_log_bound.gd

const SEATS := 4
const TICKS := 2000
const DT := 1.0 / 60.0
## Any retained window up to this size keeps a long session flat.
const RETAINED_LIMIT := 1024
## Second-half static growth allowed for 4,000 samples. The unbounded log grew
## by about 3.7 MB here.
const GROWTH_LIMIT_BYTES := 512 * 1024

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	var controls := _controls()
	_check(controls != null, "four-seat local controls build from a validated config")
	if controls == null:
		_finish({})
		return
	var lifecycle := controls.lifecycle()
	var frames := {}
	for slot in controls.configured_slots():
		frames[slot] = InputRouter.neutral_frame()
	var before := lifecycle.decision_count()
	var half_static := 0
	var accepted := true
	for tick in TICKS:
		if tick == TICKS / 2:
			half_static = OS.get_static_memory_usage()
		accepted = accepted and bool(controls.sample_tick(DT, frames).get("ok", false))
	var end_static := OS.get_static_memory_usage()
	var sampled := lifecycle.decision_count() - before
	var retained := lifecycle.decisions()
	_check(accepted, "every neutral four-seat tick is accepted")
	_check(sampled == SEATS * TICKS, "decision_count still counts every sample (%d)" % sampled)
	_check(int(lifecycle.telemetry()["decisions"]) == lifecycle.decision_count(), "telemetry reports the total decision count")
	_check(retained.size() <= RETAINED_LIMIT, "retained decision log is bounded (%d records)" % retained.size())
	_check(not retained.is_empty() and int(retained.back()["sequence"]) == lifecycle.decision_count(),
		"the retained window ends at the newest decision")
	_check(not retained.is_empty() and str(retained.back()["decision"]) == "sample_input", "newest record is the last sample")
	var growth := end_static - half_static
	_check(growth < GROWTH_LIMIT_BYTES, "static memory stays flat over %d samples (%d bytes)" % [SEATS * TICKS / 2, growth])
	_finish({"samples": sampled, "retained": retained.size(), "second_half_static_growth_bytes": growth})


func _controls() -> LocalRaceControls:
	var course_revision := _revision("res://content/courses/catalog.json", "course_id", "course.riviera_run")
	var car_revision := _revision("res://content/cars/catalog.json", "car_id", "car.sparrow")
	if course_revision.is_empty() or car_revision.is_empty():
		return null
	var players: Array = []
	for slot in SEATS:
		var device := PlayerRoster.Device.gamepad(slot, "log-pad-%d" % slot, "Log Pad %d" % slot)
		players.append({
			"slot": slot, "device_id": device.id(), "device_kind": "gamepad",
			"device_index": device.index, "device_guid": device.guid, "device_name": device.name,
			"car_id": "car.sparrow", "car_revision": car_revision, "ready": true,
			"settings": PlayerRoster.SlotSettings.new().to_dictionary(),
			"binding_preset": BindingPreset.gamepad_default().to_dictionary(),
			"control_preference": PlayerRoster.ControlPreference.built_in(device.default_mapping_id(),
				BindingPreset.gamepad_default().deadzone).to_dictionary(),
		})
	var checked := LocalRaceConfig.validate({
		"schema": LocalRaceConfig.SCHEMA, "course_id": "course.riviera_run", "course_revision": course_revision,
		"host_slot": 0, "players": players, "stock_loaners": true, "career_rewards": false,
	})
	if not checked.ok:
		printerr("SESSION_DECISION_LOG_FAIL config: ", checked.message)
		return null
	var made := LocalRaceControls.from_config(checked.config)
	return made.controls if made.ok else null


func _revision(p_path: String, p_key: String, p_id: String) -> String:
	var catalog: Variant = JSON.parse_string(FileAccess.get_file_as_string(p_path))
	if catalog is Dictionary:
		for entry: Dictionary in catalog.get("entries", []):
			if str(entry.get(p_key, "")) == p_id:
				return str(entry["revision"])
	return ""


func _finish(p_measurements: Dictionary) -> void:
	print("SESSION_DECISION_LOG_RESULT ", JSON.stringify({"checks": checks, "failures": failures,
		"measurements": p_measurements}))
	quit(0 if failures.is_empty() else 1)


func _check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("SESSION_DECISION_LOG_FAIL ", label)
