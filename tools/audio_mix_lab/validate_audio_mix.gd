extends SceneTree
## Headless behavioral validator for AudioDirector. No synthesis or audio
## backend is used. Run by tools/audio_mix_lab/run_validation.sh in an isolated
## source copy. `--case=intentional_failure` must exit nonzero.

const Director = preload("res://src/audio/audio_director.gd")
const CASE_IDS := [
	"deterministic_repeat", "eight_car_voices", "priority_eviction",
	"listener_attenuation", "pause_mute", "atomic_refusals",
	"extreme_limiting", "steady_state", "teardown_reset",
	"unsorted_tie_break", "multi_listener_layouts", "multi_normalization_pan_mono",
	"multi_smoothing_admission", "multi_atomic_ties", "multi_steady_warmup",
	"limited_transition_capture",
]
var _requested_case := "all"
var _checks := 0
var _failures: Array[String] = []
var _measured := {}


func _initialize() -> void:
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--case="):
			_requested_case = argument.substr(7)


func _process(_delta: float) -> bool:
	_run()
	return true


func _run() -> void:
	if _requested_case == "intentional_failure":
		# Distinctive negative control: the actual full-eight mix is proven
		# active, then deliberately asserted inactive. The checker must fail.
		var director: Director = _make_director()
		check(director.get_active_voice_count() == 16, "failure control sees sixteen active voices")
		check_eq(director.get_active_voice_count(), 0, "deliberate failure: sixteen voices asserted zero")
		var multi := Director.new()
		check(multi.setup_multi(_multi([_listener()], false), _cars()), "J36 failure control sees multi setup")
		check_eq(multi.get_voice(0).pan, 2.0, "deliberate J36 failure: real pan asserted out of range")
		print("INTENTIONAL_FAILURE_PROOF " + JSON.stringify({
			"schema": "roadstorm.audio_mix.failure_proof.v1", "pass": _failures.is_empty(),
			"checks": _checks, "failures": _failures.duplicate(),
		}))
		print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
		quit(3)
		return
	var case_ids: Array = CASE_IDS.duplicate() if _requested_case == "all" else [_requested_case]
	if not CASE_IDS.has(_requested_case) and _requested_case != "all":
		printerr("unknown case: ", _requested_case)
		quit(2)
		return
	var results := []
	for case_id in case_ids:
		var before := _failures.size()
		var before_checks := _checks
		match String(case_id):
			"deterministic_repeat": _case_deterministic_repeat()
			"eight_car_voices": _case_eight_car_voices()
			"priority_eviction": _case_priority_eviction()
			"listener_attenuation": _case_listener_attenuation()
			"pause_mute": _case_pause_mute()
			"atomic_refusals": _case_atomic_refusals()
			"extreme_limiting": _case_extreme_limiting()
			"steady_state": _case_steady_state()
			"teardown_reset": _case_teardown_reset()
			"unsorted_tie_break": _case_unsorted_tie_break()
			"multi_listener_layouts": _case_multi_layouts()
			"multi_normalization_pan_mono": _case_multi_pan_mono()
			"multi_smoothing_admission": _case_multi_smoothing()
			"multi_atomic_ties": _case_multi_atomic_ties()
			"multi_steady_warmup": _case_multi_steady()
			"limited_transition_capture": _case_limited_transition_capture()
		var failures: Array[String] = []
		for i in range(before, _failures.size()):
			failures.append(_failures[i])
		results.append({
			"id": case_id, "pass": failures.is_empty(),
			"checks": _checks - before_checks, "failures": failures,
		})
	var failed_cases := 0
	for result in results:
		if not bool(result["pass"]):
			failed_cases += 1
	print("AUDIO_MIX_RESULT " + JSON.stringify({
		"schema": "roadstorm.audio_mix.validation.v1", "engine": Engine.get_version_info(),
		"cases": results.size(), "failed_cases": failed_cases,
		"checks_total": _checks, "checks_failed": _failures.size(),
		"case_results": results, "measured": _measured,
		"limits": {
			"global_voices": Director.GLOBAL_VOICE_BUDGET,
			"audio_voices": Director.AUDIO_VOICE_BUDGET,
			"other_reserved_voices": Director.RESERVED_OTHER_VOICES,
			"max_input_gain": Director.MAX_INPUT_GAIN,
			"max_position_component": Director.MAX_POSITION_MAGNITUDE,
			"max_speed": Director.MAX_SPEED_M_S, "max_slip_deg": Director.MAX_SLIP_DEG,
			"source_peak_assumption": Director.SOURCE_PEAK_ASSUMPTION,
			"peak_ceiling": Director.PEAK_CEILING,
		},
	}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() and failed_cases == 0 else 1)


func _case_deterministic_repeat() -> void:
	var first: Director = _make_director()
	var second: Director = _make_director()
	var listener: Director.ListenerRecord = _listener(Vector3(2, 3, 4), Vector3(1, 0, 0))
	var cars: Array = _cars()
	check(first.update(listener, cars), "first mix accepted")
	check(second.update(listener, cars), "second equal mix accepted")
	check_eq(JSON.stringify(first.get_snapshot()), JSON.stringify(second.get_snapshot()), "equal inputs give identical complete targets")
	var snapshot := first.get_snapshot()
	for i in range(120):
		check(first.update(listener, cars), "repeat %d accepted" % i)
	check(_targets_equal(first.get_snapshot(), snapshot), "120 repeated updates reproduce every target and counter")
	check_eq(first.get_revision(), 122, "each accepted repeat advances revision exactly once")
	_measured["repeat_updates"] = 120
	_measured["deterministic_targets"] = JSON.stringify(snapshot)


func _case_eight_car_voices() -> void:
	var director: Director = _make_director()
	check(director.setup(_listener(), _cars()), "setup accepts eight cars")
	check(director.get_active_voice_count() == 16, "full participation uses sixteen voices")
	check_eq(director.get_active_voice_count(), 8 * Director.VOICES_PER_CAR, "eight cars contribute two voices each")
	check_eq(director.get_total_voice_headroom(), 16, "global 32-voice ceiling exposes sixteen headroom")
	check_eq(director.get_reserved_other_headroom(), 16, "all headroom remains reserved for other audio")
	check_eq(director.get_unused_slot_count(), 0, "default audio pool has no unused slots")
	var engine_count := 0
	var tire_count := 0
	var ids := {}
	for i in range(Director.GLOBAL_VOICE_BUDGET):
		var voice: Director.VoiceTarget = director.get_voice(i)
		if not voice.active:
			continue
		ids[voice.car_id] = true
		if voice.kind == Director.VoiceKind.ENGINE:
			engine_count += 1
		else:
			tire_count += 1
		check(voice.gain >= 0.0 and voice.gain <= Director.PEAK_CEILING, "voice gain bounded")
		check(not is_nan(voice.gain) and not is_inf(voice.gain), "voice gain finite")
	check_eq(engine_count, 8, "eight engine voices")
	check_eq(tire_count, 8, "eight tire voices")
	check_eq(ids.size(), 8, "all eight cars participate")
	check_eq(director.get_evicted_request_count(), 0, "no default-pool eviction")
	check(director.get_voice(15).active, "slot fifteen is used")
	check(not director.get_voice(16).active, "slot sixteen remains outside audio pool")
	check(director.get_voice(32) == null, "out-of-range slot refused")
	_measured["full_active_voices"] = director.get_active_voice_count()
	_measured["full_total_headroom"] = director.get_total_voice_headroom()


func _case_priority_eviction() -> void:
	var director: Director = _make_director(5)
	var cars: Array = _cars()
	for i in range(8):
		cars[i].priority = 100 - i
	_measured["priority_probe_inputs"] = str(cars.map(func(car): return car.priority))
	check(director.update(_listener(), cars), "bounded priority mix accepted")
	check_eq(director.get_active_voice_count(), 5, "configured pool admits five voices")
	check_eq(director.get_evicted_request_count(), 11, "eleven lower-priority requests evicted")
	check_eq(director.get_total_voice_headroom(), 27, "unused audio slots return to global headroom")
	var expected := [
		Vector2i(0, Director.VoiceKind.ENGINE), Vector2i(0, Director.VoiceKind.TIRE),
		Vector2i(1, Director.VoiceKind.ENGINE), Vector2i(1, Director.VoiceKind.TIRE),
		Vector2i(2, Director.VoiceKind.ENGINE),
	]
	for i in range(5):
		var voice: Director.VoiceTarget = director.get_voice(i)
		check_eq(Vector2i(voice.car_id, voice.kind), expected[i], "rank %d follows priority/id/kind order" % i)
		var snapshot := director.get_snapshot()
		check(director.update(_listener(), cars), "priority repeat accepted")
		check(_targets_equal(director.get_snapshot(), snapshot), "eviction selection is deterministic")
	# Ties resolve by attenuated loudness, then ID. Silence the tires and give
	# car zero zero priority; car one at full throttle is louder than car two.
	for car in cars:
		car.priority = 0
		car.tire_requested = false
		car.throttle = 0.0
		car.speed_m_s = 0.0
	cars[1].throttle = 1.0
	check(director.update(_listener(), cars), "tie mix accepted")
	check_eq(director.get_voice(0).car_id, 1, "louder equal-priority car wins first")
	check_eq(director.get_voice(1).car_id, 0, "remaining ties use lower car ID")
	# Moving car zero far away lets the louder but farther car lose the tie.
	cars[0].position_m = Vector3(0, 0, 1.0e6)
	cars[1].position_m = Vector3(0, 0, 1.0e5)
	for i in range(2, 8):
		cars[i].position_m = Vector3(0, 0, 1.0e6)
	check(director.update(_listener(), cars), "distance tie mix accepted")
	check_eq(director.get_voice(0).car_id, 1, "distance decides otherwise equal priority/loudness")
	_measured["priority_probe_voice"] = str([director.get_voice(0).car_id, director.get_voice(0).priority])
	_measured["bounded_pool_active"] = 5
	_measured["bounded_pool_evicted"] = 11


func _case_listener_attenuation() -> void:
	var director: Director = _make_director()
	var cars: Array = _cars()
	for car in cars:
		car.engine_requested = car.car_id == 0
		car.tire_requested = false
		car.speed_m_s = 0.0
		car.throttle = 0.0
	var listener: Director.ListenerRecord = _listener(Vector3.ZERO, Vector3.BACK)
	check(director.setup(listener, cars), "attenuation fixture setup")
	var expected_gains := {
		"near": 0.18, "far": 0.18 * Director.FAR_GAIN,
		"behind": 0.18 * Director.BEHIND_GAIN,
		"side": 0.18 * Director.SIDE_GAIN,
		"extreme": 0.18 * Director.FAR_GAIN * Director.BEHIND_GAIN,
	}
	var positions := {
		"near": Vector3.ZERO, "far": Vector3(0, 0, Director.ROLLOFF_DISTANCE_M),
		"behind": Vector3(0, 0, -Director.REFERENCE_DISTANCE_M),
		"side": Vector3(Director.REFERENCE_DISTANCE_M, 0, 0),
		"extreme": Vector3(1.0e6, 1.0e6, -1.0e6),
	}
	for label in positions:
		cars[0].position_m = positions[label]
		check(director.update(listener, cars), "%s listener position accepted" % label)
		var voice: Director.VoiceTarget = director.get_voice(0)
		check_close(voice.gain, float(expected_gains[label]), 1.0e-6, "%s attenuation matches documented policy" % label)
		check(not is_nan(voice.gain) and not is_inf(voice.gain), "%s attenuation finite" % label)
	# Rotating the listener to face the rear car increases its gain.
	cars[0].position_m = Vector3(0, 0, -10)
	check(director.update(listener, cars), "rear-facing-away mix accepted")
	var away: float = director.get_voice(0).gain
	check(director.update(_listener(Vector3.ZERO, Vector3.FORWARD), cars), "turned listener accepted")
	check_close(director.get_voice(0).gain, 0.18, 1.0e-6, "same car becomes near/front after listener turn")
	check(director.get_voice(0).gain > away, "orientation changes gain without changing distance")
	_measured["attenuation_expected_gains"] = expected_gains


func _case_pause_mute() -> void:
	var director: Director = _make_director()
	var cars: Array = _cars()
	check(director.setup(_listener(), cars), "pause fixture setup")
	var first_targets: Director.VoiceTarget = director.get_voice(0)
	var before_pause := director.get_snapshot()
	var initial_revision: int = director.get_revision()
	director.set_paused(true)
	check(director.is_paused(), "pause reports paused")
	check_eq(director.get_active_voice_count(), 16, "pause retains admitted voices")
	check_eq(director.get_voice(0), first_targets, "pause does not allocate replacement voice")
	check_eq(director.get_revision(), initial_revision, "pause does not change accepted mix revision")
	for i in range(16):
		check_eq(director.get_voice(i).gain, 0.0, "paused voice %d has zero target" % i)
		check_eq(director.get_voice(i).volume_db, Director.MIN_VOLUME_DB, "paused voice %d is finite silent dB" % i)
	var paused := JSON.stringify(director.get_snapshot())
	director.set_paused(true)
	check_eq(JSON.stringify(director.get_snapshot()), paused, "repeated pause leaves targets stable")
	check(director.update(_listener(), cars), "update while paused still validates and stores input")
	for i in range(16):
		check_eq(director.get_voice(i).gain, 0.0, "paused update remains silent")
	director.set_paused(false)
	check(_targets_equal(director.get_snapshot(), before_pause), "unpause restores the exact accepted targets")
	var before_mute := director.get_snapshot()
	director.set_muted(true)
	var muted := director.get_snapshot()
	for i in range(16):
		check_eq(director.get_voice(i).gain, 0.0, "muted voice %d silent" % i)
	check_eq(director.get_active_voice_count(), 16, "mute does not change admission")
	check(director.update(_listener(), cars), "muted update accepted")
	check(_targets_equal(director.get_snapshot(), muted), "muted target is stable across identical update")
	director.set_muted(false)
	check(_targets_equal(director.get_snapshot(), before_mute), "unmute restores the exact accepted targets")
	_measured["pause_target"] = "all gains 0; volume_db -80; same 16 objects"


func _case_atomic_refusals() -> void:
	var director: Director = _make_director()
	var good_listener: Director.ListenerRecord = _listener()
	var good_cars: Array = _cars()
	check(director.setup(good_listener, good_cars), "atomic fixture setup")
	good_cars[3].speed_m_s = 22.0
	check(director.update(good_listener, good_cars), "atomic baseline accepted")
	var baseline := JSON.stringify(director.get_snapshot())
	var refusals := 0
	var bad_car := Director.CarMixRecord.new()
	bad_car.car_id = 3
	bad_car.position_m = Vector3(NAN, 0, 0)
	var inf_car := Director.CarMixRecord.new()
	inf_car.car_id = 3
	inf_car.speed_m_s = INF
	var overflow_car := Director.CarMixRecord.new()
	overflow_car.car_id = 3
	overflow_car.position_m = Vector3(1.0e308, 0, 0)
	var range_car := Director.CarMixRecord.new()
	range_car.car_id = 3
	range_car.engine_input_gain = Director.MAX_INPUT_GAIN * 2.0
	var zero_listener: Director.ListenerRecord = _listener(Vector3.ZERO, Vector3.ZERO)
	var nonfinite_listener: Director.ListenerRecord = _listener(Vector3(INF, 0, 0), Vector3.FORWARD)
	var wrong_type_listener := RefCounted.new()
	var missing_cars: Array = good_cars.duplicate()
	missing_cars.remove_at(7)
	var wrong_entry: Array = good_cars.duplicate()
	wrong_entry[2] = RefCounted.new()
	var duplicate: Array = good_cars.duplicate()
	duplicate[2] = duplicate[1]
	var bad_last: Array = good_cars.duplicate()
	bad_last[7] = bad_car
	var invalid_cases := [
		[null, good_cars], [wrong_type_listener, good_cars], [zero_listener, good_cars],
		[nonfinite_listener, good_cars], [good_listener, null], [good_listener, missing_cars],
		[good_listener, wrong_entry], [good_listener, duplicate], [good_listener, bad_last],
	]
	for entry in invalid_cases:
		check(not director.update(entry[0], entry[1]), "invalid complete mix refused")
		refusals += 1
		check(director.get_last_error() != "", "invalid mix refusal has actionable reason")
		check_eq(JSON.stringify(director.get_snapshot()), baseline, "invalid mix preserves complete output")
	for bad in [bad_car, inf_car, overflow_car, range_car]:
		var entries: Array = good_cars.duplicate()
		entries[3] = bad
		check(not director.update(good_listener, entries), "bad car field refused: " + director.get_last_error())
		refusals += 1
		check_eq(JSON.stringify(director.get_snapshot()), baseline, "bad car preserves all voices")
	# The caller's rejected record is not repaired or retained.
	check(is_nan(bad_car.position_m.x), "rejected NaN remains untouched")
	check(director.update(good_listener, good_cars), "valid update succeeds after refusals")
	var small := Director.new()
	check(not small.setup(good_listener, good_cars, 17), "setup refuses audio budget above reservation")
	check(not small.setup(good_listener, good_cars, 0), "setup refuses zero voice budget")
	check(not small.is_setup_complete(), "failed setup remains inert")
	check(small.update(good_listener, good_cars) == false, "update before setup refused")
	_measured["atomic_refusals"] = refusals


func _case_extreme_limiting() -> void:
	var director: Director = _make_director()
	var cars: Array = _cars()
	for car in cars:
		car.position_m = Vector3.ZERO
		car.engine_input_gain = Director.MAX_INPUT_GAIN
		car.tire_input_gain = Director.MAX_INPUT_GAIN
		car.speed_m_s = Director.MAX_SPEED_M_S
		car.slip_deg = Director.MAX_SLIP_DEG
		car.throttle = 1.0
	check(director.update(_listener(), cars), "extreme finite mix accepted")
	check(director.get_limiter_gain() < 1.0, "limiter engages under extreme finite overdrive")
	check(director.get_peak_estimate() <= Director.PEAK_CEILING + 1.0e-9, "worst-case bounded sum stays below ceiling")
	var measured_peak := 0.0
	for i in range(16):
		var voice: Director.VoiceTarget = director.get_voice(i)
		check(not is_nan(voice.gain) and not is_inf(voice.gain), "extreme voice %d finite" % i)
		check(voice.gain >= 0.0 and voice.gain <= Director.PEAK_CEILING, "extreme voice %d bounded" % i)
		check(voice.volume_db >= Director.MIN_VOLUME_DB and voice.volume_db <= 0.0, "extreme dB bounded")
		measured_peak += voice.gain * Director.SOURCE_PEAK_ASSUMPTION
	check_close(measured_peak, director.get_peak_estimate(), 1.0e-9, "reported peak matches actual target sum")
	check(measured_peak <= Director.PEAK_CEILING + 1.0e-9, "actual worst-case peak cannot silently clip")
	var stable := director.get_snapshot()
	for i in range(50):
		check(director.update(_listener(), cars), "extreme repeat %d accepted" % i)
	check(_targets_equal(director.get_snapshot(), stable), "extreme limiting deterministic")
	_measured["extreme_peak"] = director.get_peak_estimate()
	_measured["extreme_limiter_gain"] = director.get_limiter_gain()
	_measured["extreme_unlimited_input_sum"] = 16.0 * Director.MAX_INPUT_GAIN


func _case_steady_state() -> void:
	var director: Director = _make_director()
	var listener: Director.ListenerRecord = _listener()
	var cars: Array = _cars()
	for i in range(8):
		cars[i].engine_input_gain = 1.0
		cars[i].tire_input_gain = 1.0
	check(director.setup(listener, cars), "steady fixture setup")
	var refs: Array = []
	for i in range(32):
		refs.append(director.get_voice(i))
	# Warm up, then measure real engine object/orphan counters across updates.
	for i in range(20):
		check(director.update(listener, cars), "steady warmup accepted")
	Performance.get_monitor(Performance.OBJECT_COUNT)
	Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var object_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphan_before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i in range(1000):
		cars[i % 8].speed_m_s = 5.0 + float(i % 50)
		cars[i % 8].slip_deg = float(i % 40)
		if not director.update(listener, cars):
			check(false, "steady update %d accepted" % i)
			break
	var object_after := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphan_after := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	check_eq(object_after, object_before, "1000 updates allocate no retained engine objects")
	check_eq(orphan_after, orphan_before, "1000 updates leak no orphan nodes")
	for i in range(32):
		check_eq(director.get_voice(i), refs[i], "voice %d object identity stable" % i)
	check_eq(director.get_active_voice_count(), 16, "steady-state voice count stable")
	check(director.get_last_error() == "", "steady-state last error clear")
	_measured["steady_updates"] = 1000
	_measured["object_count_before"] = object_before
	_measured["object_count_after"] = object_after
	_measured["orphan_count_before"] = orphan_before
	_measured["orphan_count_after"] = orphan_after


func _case_teardown_reset() -> void:
	var director: Director = _make_director()
	director.set_paused(true)
	director.set_muted(true)
	var old_voice: Director.VoiceTarget = director.get_voice(0)
	director.teardown()
	check(not director.is_setup_complete(), "teardown clears setup")
	check(not director.is_paused() and not director.is_muted(), "teardown clears pause and mute")
	check_eq(director.get_active_voice_count(), 0, "teardown clears active count")
	check_eq(director.get_total_voice_headroom(), 32, "teardown restores total headroom")
	check_eq(director.get_limiter_gain(), 1.0, "teardown resets limiter")
	check_eq(director.get_evicted_request_count(), 0, "teardown resets eviction count")
	check_eq(director.get_voice(0), old_voice, "teardown reuses fixed slots")
	check(not old_voice.active and old_voice.stream_token == -1, "teardown clears target")
	check(not director.update(_listener(), _cars()), "post-teardown update refused")
	check(director.get_last_error() != "", "post-teardown refusal reason present")
	director.teardown()
	check_eq(director.get_active_voice_count(), 0, "repeated teardown safe")
	check(director.setup(_listener(), _cars()), "setup after teardown succeeds")
	check_eq(director.get_active_voice_count(), 16, "fresh setup restores sixteen voices")
	check(not director.is_paused() and not director.is_muted(), "fresh setup unpaused and unmuted")


func _case_unsorted_tie_break() -> void:
	var director: Director = _make_director(5)
	var cars: Array = _cars()
	# Reverse caller order deliberately. Every engine has the same priority and
	# attenuated loudness, so five voices must admit car 0 engine/tire, car 1
	# engine/tire, then car 2 engine. Vary pitch to expose the admitted record.
	cars.reverse()
	for car in cars:
		car.priority = 0
		car.position_m = Vector3.ZERO
		car.speed_m_s = 0.0
		car.slip_deg = 0.0
		car.throttle = float(car.car_id) / 7.0
		# Zero input gain makes loudness exactly equal for every car.
		car.engine_input_gain = 0.0
	_measured["unsorted_tie_input_ids"] = str(cars.map(func(car): return car.car_id))
	check(director.update(_listener(), cars), "unsorted equal-rank mix accepted")
	check_eq(director.get_active_voice_count(), 5, "unsorted five-voice pool is full")
	check_eq(director.get_evicted_request_count(), 11, "unsorted five-voice pool evicts eleven requests")
	var expected_ids := [0, 0, 1, 1, 2]
	var expected_kinds := [
		Director.VoiceKind.ENGINE, Director.VoiceKind.TIRE,
		Director.VoiceKind.ENGINE, Director.VoiceKind.TIRE, Director.VoiceKind.ENGINE,
	]
	for i in range(5):
		var voice: Director.VoiceTarget = director.get_voice(i)
		check_eq(voice.car_id, expected_ids[i], "unsorted rank %d admits lower car ID" % i)
		check_eq(voice.kind, expected_kinds[i], "unsorted rank %d keeps ID-before-kind order" % i)
		check_eq(voice.stream_token, expected_ids[i] * Director.VOICES_PER_CAR + expected_kinds[i], "unsorted rank %d exposes matching car identity" % i)
		var expected_pitch := 1.0
		if expected_kinds[i] == Director.VoiceKind.ENGINE:
			expected_pitch += 0.25 * float(expected_ids[i]) / 7.0
		check_close(voice.pitch, expected_pitch, 1.0e-6, "unsorted rank %d uses admitted car pitch" % i)
	var snapshot := director.get_snapshot()
	for i in range(20):
		check(director.update(_listener(), cars), "unsorted repeat %d accepted" % i)
	check(_targets_equal(director.get_snapshot(), snapshot), "unsorted admission is deterministic")
	# Caller order is not part of the ranking contract.
	cars.reverse()
	check(director.update(_listener(), cars), "sorted equal-rank mix accepted")
	check(_targets_equal(director.get_snapshot(), snapshot), "caller order does not change equal-rank admission")
	_measured["unsorted_tie_admitted_ids"] = str(range(5).map(
		func(i): return director.get_voice(i).car_id
	))


func _case_multi_layouts() -> void:
	var cars: Array = _cars()
	for count in range(1, 5):
		var mix := _multi(_divergent_listeners(), false)
		while mix.listeners.size() > count:
			mix.listeners.pop_back()
		var first := Director.new()
		var second := Director.new()
		check(first.setup_multi(mix, cars), "%d listener setup accepted" % count)
		check(second.setup_multi(_multi(_divergent_listeners(), false), cars), "second setup accepted")
		var snapshot := first.get_multi_snapshot()
		check_eq(snapshot["active_voices"], 16, "%d listeners retain eight-car pool" % count)
		check_eq(snapshot["total_headroom"], 16, "%d listeners retain global budget" % count)
		check_eq(snapshot["listeners"].size(), count, "%d listeners introspected" % count)
		for i in range(16):
			check(snapshot["targets"][i].has("pan"), "multi target exposes pan")
		var swapped := _multi(_divergent_listeners(), false)
		while swapped.listeners.size() > count:
			swapped.listeners.pop_back()
		swapped.listeners.reverse()
		check(second.update_multi(swapped, cars), "swapped update accepted")
		check(second.advance_multi(0.25), "swapped settles")
		check(_targets_equal(first.get_multi_snapshot(), second.get_multi_snapshot()), "%d listener slot swap is identical" % count)
		var revision: int = first.get_revision()
		check(first.setup_multi(mix, cars), "idempotent setup_multi accepted")
		check_eq(first.get_revision(), revision, "idempotent setup does not advance")
		check(not first.update(_listener(), cars), "single update excluded in multi mode")
		first.teardown()
		check(not first.update_multi(mix, cars), "multi update requires setup")
		check(first.setup(_listener(), cars), "single setup works after multi teardown")
		check(not first.setup_multi(mix, cars), "multi setup excluded in single mode")
		check(not first.update_multi(mix, cars), "multi update excluded after single setup")
	_measured["multi_listener_counts"] = [1, 2, 3, 4]


func _case_multi_pan_mono() -> void:
	var cars: Array = _cars()
	for car in cars:
		car.engine_requested = car.car_id == 0
		car.tire_requested = false
		car.speed_m_s = 0.0
		car.throttle = 0.0
	cars[0].position_m = Vector3(10, 0, 0)
	var single := Director.new()
	check(single.setup(_listener(Vector3.ZERO, Vector3.FORWARD), cars), "single pan reference setup")
	check(single.get_voice(0).pan == 0.0, "old VoiceTarget pan defaults zero")
	var one := Director.new()
	check(one.setup_multi(_multi([_listener(Vector3.ZERO, Vector3.FORWARD, 9)], false), cars), "one listener pan setup")
	check_close(one.get_voice(0).gain, single.get_voice(0).gain, 1.0e-7, "one listener equals old gain")
	check_close(one.get_voice(0).pan, 1.0, 1.0e-7, "right source pans right")
	var four := Director.new()
	check(four.setup_multi(_multi(_divergent_listeners(), false), cars), "four listener normalization setup")
	var unnormalized := 0.0
	var weighted_pan := 0.0
	for listener in _divergent_listeners():
		var distance: float = cars[0].position_m.distance_to(listener.position_m)
		var gain := single._distance_gain(distance) * single._orientation_for(cars[0].position_m, listener)
		var right: Vector3 = listener.forward.normalized().cross(Vector3.UP).normalized()
		weighted_pan += (cars[0].position_m - listener.position_m).normalized().dot(right) * gain
		unnormalized += gain
	var four_gain: float = four.get_voice(0).gain
	check_close(four_gain, 0.18 * unnormalized / 4.0, 1.0e-7, "four gains average equal listener weights")
	check(four_gain < 0.18 * unnormalized, "no four-times loudness from listener copies")
	check_close(four.get_voice(0).pan, weighted_pan / unnormalized, 1.0e-7, "pan uses attenuation-weighted listener-relative directions")
	var mono := Director.new()
	check(mono.setup_multi(_multi([_listener(Vector3.ZERO, Vector3.FORWARD, 9)], true), cars), "mono setup accepted")
	check_eq(mono.get_voice(0).gain, single.get_voice(0).gain, "mono preserves gain")
	check_eq(mono.get_voice(0).pan, 0.0, "mono forces voice pan zero")
	check_eq(mono.get_multi_snapshot()["ambience"]["pan"], 0.0, "mono forces ambience pan zero")
	var vertical := Director.new()
	check(vertical.setup_multi(_multi([_listener(Vector3.ZERO, Vector3.UP, 9)], false), cars), "collinear listener accepted")
	check_close(vertical.get_voice(0).pan, 1.0, 1.0e-7, "collinear right fallback is Vector3.RIGHT")
	check(mono.update_multi(_multi([_listener(Vector3.ZERO, Vector3.FORWARD, 9)], true), cars), "mono update accepted")
	check(mono.advance_multi(0.25), "mono settles")
	check_eq(mono.get_voice(0).pan, 0.0, "mono remains zero after update")


func _case_multi_smoothing() -> void:
	var cars: Array = _cars()
	for car in cars:
		car.engine_requested = car.car_id == 0
		car.tire_requested = false
		car.speed_m_s = 0.0
		car.throttle = 0.0
	var listeners := [_listener(Vector3.ZERO, Vector3.FORWARD, 7), _listener(Vector3.ZERO, Vector3.BACK, 2)]
	var director := Director.new()
	check(director.setup_multi(_multi(listeners, false), cars, 5), "smoothing setup accepted")
	var initial: float = director.get_voice(0).gain
	check_close(initial, 0.18 * (1.0 + Director.BEHIND_GAIN) / 2.0, 1.0e-7, "setup commits normalized gain immediately")
	cars[0].position_m = Vector3(0, 0, 100)
	check(director.update_multi(_multi(listeners, false), cars), "layout update accepted")
	check_eq(director.get_voice(0).gain, initial, "update does not advance clock")
	check(director.advance_multi(0.125), "half step accepted")
	var expected := 0.18 * (Director.FAR_GAIN + Director.BEHIND_GAIN * Director.FAR_GAIN) / 2.0
	check_close(director.get_voice(0).gain, (initial + expected) * 0.5, 1.0e-7, "exact half interpolation")
	check_eq(director.get_multi_snapshot()["transition_seconds"], 0.125, "explicit half progress")
	check(director.advance_multi(0.125), "second half accepted")
	check_close(director.get_voice(0).gain, expected, 1.0e-7, "exact quarter-second settling")
	check(director.advance_multi(1000.0), "oversized step settles")
	check_close(director.get_voice(0).gain, expected, 1.0e-7, "no overshoot")
	# New car 1 starts at zero while retained car 0 starts at its committed gain.
	cars[1].engine_requested = true
	check(director.update_multi(_multi(listeners, false), cars), "admission update accepted")
	check(director.get_active_voice_count() == 2, "transition admits only requested voices")
	var token := director.get_voice(0).stream_token
	var new_gain := 0.0
	for voice in director.get_multi_snapshot()["targets"]:
		if voice["active"] and voice["car_id"] == 1:
			new_gain = voice["gain"]
	check_eq(new_gain, 0.0, "newly admitted target starts silent")
	check(director.advance_multi(0.125), "admission half fade")
	for voice in director.get_multi_snapshot()["targets"]:
		if voice["active"] and voice["car_id"] == 1:
			check(voice["gain"] > 0.0, "new admission fades in")
			check(voice["stream_token"] == 2, "stream token identifies newly admitted source")
	check(director.advance_multi(0.125), "admission settles")
	# Restore all cars: budget is always respected, evictions are immediate.
	for car in cars:
		car.engine_requested = true
	check(director.update_multi(_multi(listeners, false), cars), "five-voice transition update")
	check_eq(director.get_active_voice_count(), 5, "transition voice budget holds")
	check_eq(director.get_evicted_request_count(), 3, "transition evictions counted")
	check(director.advance_multi(0.25), "budgeted transition settles")
	check_eq(director.get_active_voice_count(), 5, "settled budget holds")
	check_eq(director.get_total_voice_headroom(), 27, "global ceiling includes unused audio slots")
	director.set_paused(true)
	for voice in director.get_multi_snapshot()["targets"]:
		if voice["active"]:
			check_eq(voice["gain"], 0.0, "multi pause zeroes gain")
			check(is_finite(float(voice["pan"])), "multi pause keeps inspectable pan")
	director.set_muted(true)
	director.set_paused(false)
	for voice in director.get_multi_snapshot()["targets"]:
		if voice["active"]:
			check_eq(voice["gain"], 0.0, "multi mute zeroes gain")


func _case_multi_atomic_ties() -> void:
	var director := Director.new()
	var mix := _multi(_divergent_listeners(), false)
	var cars: Array = _cars()
	check(director.setup_multi(mix, cars), "atomic multi setup")
	check(director.update_multi(mix, cars), "pre-transition update accepted")
	check(director.advance_multi(0.125), "pre-transition half step")
	var baseline := JSON.stringify(director.get_multi_snapshot())
	var empty := _multi([], false)
	var too_many := _multi(_divergent_listeners() + [_listener()], false)
	var duplicate := _multi([_listener(Vector3.ZERO, Vector3.FORWARD, 4), _listener(Vector3.ZERO, Vector3.FORWARD, 4)], false)
	var negative := _multi([_listener(Vector3.ZERO, Vector3.FORWARD, -1)], false)
	var wrong := RefCounted.new()
	var zero := _multi([_listener(Vector3.ZERO, Vector3.ZERO, 0)], false)
	var bad_cars: Array = cars.duplicate()
	bad_cars[0] = RefCounted.new()
	for invalid in [[null, cars], [empty, cars], [too_many, cars], [duplicate, cars], [negative, cars], [wrong, cars], [zero, cars], [mix, null], [mix, bad_cars]]:
		check(not director.update_multi(invalid[0], invalid[1]), "invalid multi update refused")
		check_eq(JSON.stringify(director.get_multi_snapshot()), baseline, "invalid multi update is atomic")
	for bad_delta in [-0.1, NAN, INF]:
		check(not director.advance_multi(bad_delta), "invalid delta refused")
		check_eq(JSON.stringify(director.get_multi_snapshot()), baseline, "invalid delta preserves transition")
	var small := Director.new()
	check(not small.setup_multi(mix, cars, 17), "multi refuses oversized budget")
	check(not small.setup_multi(mix, cars, 0), "multi refuses zero budget")
	check(not small.is_setup_complete(), "failed multi setup inert")
	# Exact relevance ties use smallest listener ID, never slot.
	var tied := Director.new()
	var tie_mix := _multi([_listener(Vector3.ZERO, Vector3.FORWARD, 8), _listener(Vector3.ZERO, Vector3.FORWARD, 3)], false)
	check(tied.setup_multi(tie_mix, cars), "tie setup")
	var ambience: Dictionary = tied.get_multi_snapshot()["ambience"]
	check_eq(ambience["listener_id"], 3, "ambience tie chooses smallest ID")
	tie_mix.listeners.reverse()
	check(tied.update_multi(tie_mix, cars), "tie swap accepted")
	check(tied.advance_multi(0.25), "tie swap settles")
	check_eq(tied.get_multi_snapshot()["ambience"]["listener_id"], 3, "ambience tie ignores slots")
	# Distinct IDs permit exact-position tie coverage; smallest ID still wins.
	check_eq(tied.get_multi_snapshot()["ambience"]["position"], Vector3.ZERO, "ambience exposes position")
	check_eq(tied.get_multi_snapshot()["ambience"]["forward"], Vector3.FORWARD, "ambience exposes forward")
	# Equal multi gains admit by car ID then kind regardless of caller order.
	var ranked := Director.new()
	var equal_cars: Array = _cars()
	for car in equal_cars:
		car.priority = 0
		car.position_m = Vector3.ZERO
		car.speed_m_s = 0.0
		car.slip_deg = 0.0
		car.throttle = 0.0
		car.engine_input_gain = 0.0
	check(ranked.setup_multi(mix, equal_cars, 5), "multi admission tie setup")
	var tie_snapshot := ranked.get_multi_snapshot()
	equal_cars.reverse()
	check(ranked.update_multi(mix, equal_cars), "multi reversed cars accepted")
	check(ranked.advance_multi(0.25), "multi reversed cars settle")
	check(_targets_equal(tie_snapshot, ranked.get_multi_snapshot()), "multi admission ignores car caller order")
	check_eq(ranked.get_voice(0).car_id, 0, "multi tie admits lowest car ID")
	check_eq(ranked.get_voice(0).kind, Director.VoiceKind.ENGINE, "multi tie admits engine before tire")
	_measured["multi_atomic_refusals"] = 12


func _case_multi_steady() -> void:
	var director := Director.new()
	var mix := _multi(_divergent_listeners(), false)
	var cars: Array = _cars()
	check(director.setup_multi(mix, cars), "steady multi setup")
	for i in range(20):
		check(director.update_multi(mix, cars), "multi warmup %d" % i)
		check(director.advance_multi(0.25), "multi warmup settle %d" % i)
	var stable := director.get_multi_snapshot()
	for i in range(20):
		check(director.update_multi(mix, cars), "identical multi update %d accepted" % i)
		check(director.advance_multi(0.25), "identical multi update %d settles" % i)
		check(_targets_equal(director.get_multi_snapshot(), stable), "identical desired multi state stays stable")
	Performance.get_monitor(Performance.OBJECT_COUNT)
	Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var objects := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphans := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i in range(1000):
		cars[i % 8].speed_m_s = 5.0 + float(i % 50)
		cars[i % 8].position_m.x += 0.01
		if not director.update_multi(mix, cars) or not director.advance_multi(0.25):
			check(false, "long steady multi update accepted")
			break
	check_eq(Performance.get_monitor(Performance.OBJECT_COUNT), objects, "1000 multi updates retain no objects")
	check_eq(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT), orphans, "1000 multi updates leak no orphans")
	check_eq(director.get_active_voice_count(), 16, "long steady multi budget holds")
	check(director.get_last_error() == "", "long steady multi error clear")
	_measured["multi_steady_updates"] = 1000
	_measured["multi_steady_stable_snapshot"] = stable["ambience"]


func _case_limited_transition_capture() -> void:
	var cars: Array = _cars()
	for car in cars:
		car.engine_requested = car.car_id == 0
		car.tire_requested = false
		car.position_m = Vector3.ZERO
		car.speed_m_s = 0.0
		car.slip_deg = 0.0
		car.throttle = 0.0
		car.engine_input_gain = 20.0
	var director := Director.new()
	var mix := _multi([_listener(Vector3.ZERO, Vector3.FORWARD, 1)], false)
	check(director.setup_multi(mix, cars), "limited transition setup accepted")
	var unlimited_first: float = 0.18 * cars[0].engine_input_gain
	var first_limited: float = Director.PEAK_CEILING
	check_close(director.get_voice(0).gain, first_limited, 1.0e-12, "setup commits actual limited gain")
	check(director.get_limiter_gain() < 1.0, "high setup gain forces limiter")
	cars[0].engine_input_gain = 2.0
	check(director.update_multi(mix, cars), "different desired mix accepted")
	check_close(director.get_voice(0).gain, first_limited, 1.0e-12, "new transition starts at limited committed gain")
	check(director.advance_multi(0.125), "limited transition half step accepted")
	var unlimited_second: float = 0.18 * cars[0].engine_input_gain
	var actual_midpoint := director.get_voice(0).gain
	check_close(actual_midpoint, (first_limited + unlimited_second) * 0.5, 1.0e-12, "midpoint interpolates actual limited gain to desired gain")
	check(actual_midpoint < first_limited, "midpoint audibly falls instead of being pinned by stale start")
	# The next update must capture the audible midpoint, not 3.6 or the old 0.89.
	cars[0].engine_input_gain = 0.0
	check(director.update_multi(mix, cars), "third transition accepted from audible midpoint")
	check_close(director.get_voice(0).gain, actual_midpoint, 1.0e-12, "third transition starts at first transition actual limited midpoint")
	check(director.advance_multi(0.125), "third transition half step accepted")
	check_close(director.get_voice(0).gain, actual_midpoint * 0.5, 1.0e-12, "third transition independently fades from actual limited midpoint")
	_measured["limited_first_unlimited"] = unlimited_first
	_measured["limited_first_actual"] = first_limited
	_measured["limited_second_unlimited"] = unlimited_second
	_measured["limited_second_actual"] = actual_midpoint
	_measured["limited_third_actual"] = director.get_voice(0).gain
	# Pause/mute output zeroing must not become the next transition's start.
	cars[0].engine_input_gain = 2.0
	check(director.update_multi(mix, cars), "pre-pause desired mix accepted")
	check(director.advance_multi(0.25), "pre-pause transition settles")
	var unpaused := director.get_voice(0).gain
	director.set_paused(true)
	cars[0].engine_input_gain = 4.0
	check(director.update_multi(mix, cars), "update while paused accepted")
	check_eq(director.get_voice(0).gain, 0.0, "paused update output remains silent")
	check(director.advance_multi(0.125), "paused interpolation advances underlying state")
	check_eq(director.get_voice(0).gain, 0.0, "paused advance output remains silent")
	director.set_paused(false)
	check_close(director.get_voice(0).gain, (unpaused + 0.72) * 0.5, 1.0e-12, "unpause restores underlying interpolation gain")
	var unmuted := director.get_voice(0).gain
	director.set_muted(true)
	cars[0].engine_input_gain = 0.0
	check(director.update_multi(mix, cars), "update while muted accepted")
	check(director.advance_multi(0.125), "muted interpolation advances underlying state")
	check_eq(director.get_voice(0).gain, 0.0, "muted advance output remains silent")
	director.set_muted(false)
	check_close(director.get_voice(0).gain, unmuted * 0.5, 1.0e-12, "unmute restores underlying interpolation gain")
	_measured["limited_paused_restored"] = director.get_voice(0).gain
	# A token that became inactive must not retain a stale committed start.
	var token_director := Director.new()
	var token_cars: Array = _cars()
	for car in token_cars:
		car.engine_requested = car.car_id < 2
		car.tire_requested = false
		car.position_m = Vector3.ZERO
		car.speed_m_s = 0.0
		car.slip_deg = 0.0
		car.throttle = 0.0
		car.engine_input_gain = 1.0
	check(token_director.setup_multi(mix, token_cars, 2), "token reactivation setup accepted")
	for car in token_cars:
		car.engine_requested = car.car_id == 2
	check(token_director.update_multi(mix, token_cars), "token zero becomes inactive")
	check(token_director.advance_multi(0.25), "inactive token transition settles")
	check_eq(token_director.get_active_voice_count(), 1, "only replacement token active")
	check_eq(token_director.get_voice(0).stream_token, 4, "replacement token identifies car two")
	for car in token_cars:
		car.engine_requested = car.car_id < 2
		car.engine_input_gain = 1.0
	check(token_director.update_multi(mix, token_cars), "previously inactive tokens readmitted")
	for voice in token_director.get_multi_snapshot()["targets"]:
		if voice["active"]:
			check_eq(voice["gain"], 0.0, "readmitted token starts silent rather than from stale committed gain")
	check(token_director.advance_multi(0.125), "readmitted tokens half fade")
	for voice in token_director.get_multi_snapshot()["targets"]:
		if voice["active"]:
			check_close(voice["gain"], 0.09, 1.0e-12, "readmitted token fades from zero")


func _divergent_listeners() -> Array:
	return [
		_listener(Vector3(-20, 2, -8), Vector3(0.2, 0, 1), 30),
		_listener(Vector3(25, -1, 12), Vector3(-1, 0, -0.3), 4),
		_listener(Vector3(8, 4, 35), Vector3(0.4, 0, -1), 19),
		_listener(Vector3(-5, -3, 50), Vector3(-0.2, 0, -1), 7),
	]


func _multi(listeners: Array, mono: bool) -> Director.MultiListenerMix:
	var mix := Director.MultiListenerMix.new()
	for listener in listeners:
		mix.listeners.append(listener)
	mix.mono = mono
	return mix


func _make_director(voice_budget: int = Director.AUDIO_VOICE_BUDGET):
	var director: Director = Director.new()
	director.setup(_listener(), _cars(), voice_budget)
	return director


func _listener(position_m := Vector3.ZERO, forward := Vector3.BACK, listener_id := -1):
	var listener := Director.ListenerRecord.new()
	listener.listener_id = listener_id
	listener.position_m = position_m
	listener.forward = forward
	return listener


func _cars() -> Array:
	var cars: Array = []
	for i in range(8):
		var car := Director.CarMixRecord.new()
		car.car_id = i
		car.position_m = Vector3(float(i), 0, 5.0)
		car.speed_m_s = 10.0 + float(i)
		car.slip_deg = float(i * 4)
		car.throttle = 0.2 + float(i) * 0.1
		cars.append(car)
	return cars


func check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)


func check_eq(actual, expected, message: String) -> void:
	_checks += 1
	if actual != expected:
		_failures.append("%s (actual=%s expected=%s)" % [message, str(actual), str(expected)])


func check_close(actual: float, expected: float, tolerance: float, message: String) -> void:
	_checks += 1
	if is_nan(actual) or is_inf(actual) or absf(actual - expected) > tolerance:
		_failures.append("%s (actual=%s expected=%s tol=%s)" % [message, actual, expected, tolerance])


func _targets_equal(first: Dictionary, second: Dictionary) -> bool:
	# Accepted updates intentionally advance revision. Compare all mix state
	# except that monotonic commit counter.
	first["revision"] = -1
	second["revision"] = -1
	return first == second
