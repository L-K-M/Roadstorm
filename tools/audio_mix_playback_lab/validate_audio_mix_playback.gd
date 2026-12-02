extends SceneTree
## Pinned-Godot headless backend validator. Run by audio_mix_playback_lab's
## isolated runner with the Dummy audio driver. No audible output is claimed.

const Director = preload("res://src/audio/audio_director.gd")
const MixPlayer = preload("res://src/audio/audio_mix_player.gd")
const CASE_IDS := [
	"setup_and_streams", "token_mapping", "admission_changes", "pause_mute",
	"atomic_refusals", "steady_state", "teardown_reset",
]
var _requested_case := "all"
var _checks := 0
var _failures: Array[String] = []
var _measured := {}


func _initialize() -> void:
	for argument in OS.get_cmdline_args():
		if argument.begins_with("--case="):
			_requested_case = argument.substr(7)
	_run.call_deferred()


func _process(_delta: float) -> bool:
	return false


func _run() -> void:
	if AudioServer.get_driver_name() != "Dummy":
		printerr("expected Dummy audio driver, got ", AudioServer.get_driver_name())
		quit(2)
		return
	if _requested_case == "intentional_failure":
		var fixture := await _fixture()
		check_eq(fixture["player"].get_child_count(), 16, "failure control sees sixteen real voice nodes")
		check_eq(fixture["player"].get_child_count(), 0, "deliberate failure: sixteen voices asserted zero")
		print("AUDIO_MIX_PLAYBACK_FAILURE_PROOF " + JSON.stringify({
			"schema": "roadstorm.audio_mix_playback.failure_proof.v1",
			"pass": _failures.is_empty(), "checks": _checks, "failures": _failures.duplicate(),
		}))
		print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
		await _fixture_free(fixture)
		quit(3)
		return
	if not CASE_IDS.has(_requested_case) and _requested_case != "all":
		printerr("unknown case: ", _requested_case)
		quit(2)
		return
	var case_ids: Array = CASE_IDS.duplicate() if _requested_case == "all" else [_requested_case]
	var results := []
	for case_id in case_ids:
		var before := _failures.size()
		var before_checks := _checks
		var fixture := {}
		match String(case_id):
			"setup_and_streams": fixture = await _case_setup_and_streams()
			"token_mapping": fixture = await _case_token_mapping()
			"admission_changes": fixture = await _case_admission_changes()
			"pause_mute": fixture = await _case_pause_mute()
			"atomic_refusals": fixture = await _case_atomic_refusals()
			"steady_state": fixture = await _case_steady_state()
			"teardown_reset": fixture = await _case_teardown_reset()
		await _fixture_free(fixture)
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
	print("AUDIO_MIX_PLAYBACK_RESULT " + JSON.stringify({
		"schema": "roadstorm.audio_mix_playback.validation.v1",
		"engine": Engine.get_version_info(), "audio_driver": AudioServer.get_driver_name(),
		"cases": results.size(), "failed_cases": failed_cases,
		"checks_total": _checks, "checks_failed": _failures.size(),
		"case_results": results, "measured": _measured,
		"limits": {
			"global_voices": Director.GLOBAL_VOICE_BUDGET,
			"backend_voices": MixPlayer.VOICE_COUNT,
			"other_reserved_voices": Director.RESERVED_OTHER_VOICES,
			"audible_output": false, "mix_quality": false, "hardware_playback": false,
			"m3_acceptance": false,
		},
	}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() and failed_cases == 0 else 1)


func _case_setup_and_streams() -> Dictionary:
	var director := _make_director()
	var player := MixPlayer.new()
	root.add_child(player)
	check(not player.setup(director, []), "setup refuses a short assignment array")
	check_eq(player.get_child_count(), 0, "short setup creates no players")
	var streams := MixPlayer.create_reference_streams(8000, 0.05)
	check_eq(streams.size(), 16, "reference factory returns sixteen streams")
	var short: Array = streams.duplicate()
	short.remove_at(15)
	check(not player.setup(director, short), "setup refuses fifteen streams")
	var bad: Array = streams.duplicate()
	bad[7] = AudioStreamWAV.new()
	check(not player.setup(director, bad), "setup refuses a zero-length stream")
	check_eq(player.get_child_count(), 0, "all rejected setups leave zero children")
	check(player.get_last_error() != "", "rejected setup records a reason")
	check(player.setup(director, streams), "valid setup succeeds: " + player.get_last_error())
	await _settle()
	check(player.is_setup_complete(), "setup reports complete")
	check_eq(player.get_child_count(), 16, "setup creates exactly sixteen children")
	var actual_players := 0
	for child in player.get_children():
		if child is AudioStreamPlayer:
			actual_players += 1
	check_eq(actual_players, 16, "all sixteen children are real AudioStreamPlayer nodes")
	var playing := 0
	for token in range(16):
		var voice: AudioStreamPlayer = player.get_player(token)
		check(voice != null, "token %d resolves a player" % token)
		check(voice.stream == streams[token], "token %d has its assigned stream" % token)
		check(player.get_stream(token) == streams[token], "token %d exposes the same stream" % token)
		check(voice.stream is AudioStreamWAV, "reference stream token %d is WAV" % token)
		var wav: AudioStreamWAV = voice.stream
		check_eq(wav.format, AudioStreamWAV.FORMAT_16_BITS, "token %d is 16-bit PCM" % token)
		check_eq(wav.mix_rate, 8000, "token %d uses requested sample rate" % token)
		check_eq(wav.loop_mode, AudioStreamWAV.LOOP_FORWARD, "token %d loops forward" % token)
		check(voice.playing, "token %d reports playing on dummy driver" % token)
		if voice.playing:
			playing += 1
	check_eq(playing, 16, "all sixteen voices report playing")
	check(player.setup(director, []), "completed setup is idempotent")
	check_eq(player.get_child_count(), 16, "idempotent setup creates no replacements")
	_measured["setup_players"] = actual_players
	_measured["setup_playing"] = playing
	return {"director": director, "player": player}


func _case_token_mapping() -> Dictionary:
	var fixture := await _fixture()
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	var engine_count := 0
	var tire_count := 0
	for token in range(16):
		var target := _target_for_token(director, token)
		check(target != null, "director admits token %d" % token)
		if target == null:
			continue
		var voice: AudioStreamPlayer = player.get_player(token)
		check_eq(target.car_id, token / 2, "token %d maps to car ID" % token)
		check_eq(target.kind, token % 2, "token %d maps to voice kind" % token)
		check_close(voice.volume_db, target.volume_db, 1.0e-5, "token %d applies director dB" % token)
		check_close(voice.pitch_scale, target.pitch, 1.0e-6, "token %d applies director pitch" % token)
		check(voice.stream_paused == (director.is_paused() or director.is_muted()), "token %d pause state matches director" % token)
		if target.kind == Director.VoiceKind.ENGINE:
			engine_count += 1
		else:
			tire_count += 1
	check_eq(engine_count, 8, "eight engine streams mapped")
	check_eq(tire_count, 8, "eight tire streams mapped")
	check_eq(director.get_total_voice_headroom(), 16, "sixteen global voices remain reserved")
	check_eq(director.get_reserved_other_headroom(), 16, "other-audio headroom remains sixteen")
	return fixture


func _case_admission_changes() -> Dictionary:
	var fixture := await _fixture(5)
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	check_eq(_playing_count(player), 5, "five-voice director starts exactly five players")
	var initial_tokens: Array = []
	for token in range(16):
		if _target_for_token(director, token) != null:
			initial_tokens.append(token)
	for token in range(16):
		check_eq(player.get_player(token).playing, initial_tokens.has(token), "initial token %d follows director admission" % token)
	var first_ids: Array = []
	for token in range(16):
		first_ids.append(player.get_player(token).get_instance_id())
	var cars: Array = fixture["cars"]
	for car in cars:
		car.priority = car.car_id
	check(director.update(fixture["listener"], cars), "reversed priority update accepted")
	check(player.apply(), "reversed priorities applied")
	await _settle()
	check_eq(_playing_count(player), 5, "priority reversal retains five voices")
	var expected_tokens := [14, 15, 12, 13, 10]
	for token in range(16):
		check_eq(player.get_player(token).playing, expected_tokens.has(token), "token %d admission follows new rank order" % token)
	for token in expected_tokens:
		var target := _target_for_token(director, token)
		check_close(player.get_player(token).volume_db, target.volume_db, 1.0e-5, "remapped token %d gets new gain" % token)
	for token in range(16):
		check_eq(player.get_player(token).get_instance_id(), first_ids[token], "rank reversal reuses fixed player %d" % token)
	# Remove every request, then restore full participation.
	for car in cars:
		car.engine_requested = false
		car.tire_requested = false
	check(director.update(fixture["listener"], cars), "empty participation accepted")
	check(player.apply(), "empty participation applied")
	await _settle()
	check_eq(_playing_count(player), 0, "empty admission stops every voice")
	for car in cars:
		car.engine_requested = true
		car.tire_requested = true
	check(director.update(fixture["listener"], cars), "restored participation accepted")
	check(player.apply(), "restored participation applied")
	await _settle()
	check_eq(_playing_count(player), 5, "restored admission starts only five voices")
	return fixture


func _case_pause_mute() -> Dictionary:
	var fixture := await _fixture()
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	var ids: Array = []
	var pitches: Array[float] = []
	var volumes: Array[float] = []
	for token in range(16):
		var voice := player.get_player(token)
		ids.append(voice.get_instance_id())
		pitches.append(voice.pitch_scale)
		volumes.append(voice.volume_db)
	director.set_paused(true)
	check(player.apply(), "pause applied")
	await _settle()
	check_eq(_playing_count(player), 0, "dummy pause suspends reported playback")
	for token in range(16):
		var voice := player.get_player(token)
		check(voice.stream_paused, "paused token %d is stream-paused" % token)
		check_eq(voice.volume_db, Director.MIN_VOLUME_DB, "paused token %d is silent" % token)
		check_eq(voice.get_instance_id(), ids[token], "pause keeps token %d instance" % token)
	check(player.apply(), "repeated pause apply succeeds")
	director.set_paused(false)
	check(player.apply(), "unpause applied")
	await _settle()
	for token in range(16):
		check(not player.get_player(token).stream_paused, "unpaused token %d resumes" % token)
		check_close(player.get_player(token).pitch_scale, pitches[token], 1.0e-6, "unpause restores pitch %d" % token)
		check_close(player.get_player(token).volume_db, volumes[token], 1.0e-6, "unpause restores gain %d" % token)
	director.set_muted(true)
	check(player.apply(), "mute applied")
	await _settle()
	check_eq(_playing_count(player), 0, "dummy mute suspends reported playback")
	for token in range(16):
		check(player.get_player(token).stream_paused, "muted token %d is stream-paused" % token)
		check_eq(player.get_player(token).volume_db, Director.MIN_VOLUME_DB, "muted token %d is silent" % token)
	# A paused initial setup must create no playback at all.
	var paused_director := _make_director()
	paused_director.set_paused(true)
	var paused_player := MixPlayer.new()
	root.add_child(paused_player)
	var streams := MixPlayer.create_reference_streams(8000, 0.05)
	check(paused_player.setup(paused_director, streams), "paused setup succeeds")
	await _settle()
	check_eq(_playing_count(paused_player), 0, "paused setup starts no voices")
	for token in range(16):
		check_eq(paused_player.get_player(token).volume_db, Director.MIN_VOLUME_DB, "paused setup silences token %d" % token)
	paused_director.set_paused(false)
	check(paused_player.apply(), "paused setup can resume")
	await _settle()
	check_eq(_playing_count(paused_player), 16, "resume starts all sixteen admitted voices")
	paused_player.teardown()
	await _settle()
	paused_player.free()
	return fixture


func _case_atomic_refusals() -> Dictionary:
	var fixture := await _fixture()
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	var cars: Array = fixture["cars"]
	var baseline := _fingerprint(player)
	var accepted := director.get_snapshot()
	cars[7].speed_m_s = NAN
	check(not director.update(fixture["listener"], cars), "director refuses invalid final car")
	check_eq(JSON.stringify(director.get_snapshot()), JSON.stringify(accepted), "director refusal preserves accepted mix")
	check(player.apply(), "apply of unchanged committed targets succeeds")
	check_eq(_fingerprint(player), baseline, "director refusal leaves backend state unchanged")
	cars[7].speed_m_s = 10.0
	check(director.update(fixture["listener"], cars), "valid update after refusal succeeds")
	check(player.apply(), "valid update applied")
	await _settle()
	baseline = _fingerprint(player)
	var target := director.get_voice(15)
	var original_token := target.stream_token
	target.stream_token = 99
	check(not player.apply(), "apply refuses invalid committed token")
	check_eq(_fingerprint(player), baseline, "invalid token preserves every player")
	target.stream_token = original_token
	target.pitch = NAN
	check(not player.apply(), "apply refuses nonfinite committed pitch")
	check_eq(_fingerprint(player), baseline, "invalid pitch preserves every player")
	target.pitch = 1.0
	target.volume_db = 2.0
	check(not player.apply(), "apply refuses out-of-range committed dB")
	check_eq(_fingerprint(player), baseline, "invalid dB preserves every player")
	target.volume_db = Director.MIN_VOLUME_DB
	target.stream_token = director.get_voice(14).stream_token
	check(not player.apply(), "apply refuses duplicate token")
	check_eq(_fingerprint(player), baseline, "duplicate token preserves every player")
	target.stream_token = original_token
	check(player.apply(), "repaired targets apply successfully")
	check(player.get_last_error() == "", "successful apply clears refusal reason")
	_measured["atomic_backend_fingerprint"] = baseline
	return fixture


func _case_steady_state() -> Dictionary:
	var fixture := await _fixture()
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	var listener: Director.ListenerRecord = fixture["listener"]
	var cars: Array = fixture["cars"]
	var player_ids: Array = []
	var stream_ids: Array = []
	for token in range(16):
		player_ids.append(player.get_player(token).get_instance_id())
		stream_ids.append(player.get_stream(token).get_instance_id())
	for i in range(20):
		check(director.update(listener, cars), "steady warmup %d accepted" % i)
		check(player.apply(), "steady warmup %d applied" % i)
	Performance.get_monitor(Performance.OBJECT_COUNT)
	Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	var object_before := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphan_before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	for i in range(1000):
		cars[i % 8].speed_m_s = 5.0 + float(i % 50)
		cars[i % 8].slip_deg = float(i % 40)
		cars[i % 8].throttle = float(i % 11) / 10.0
		if not director.update(listener, cars) or not player.apply():
			check(false, "steady tick %d accepted and applied" % i)
			break
	var object_after := Performance.get_monitor(Performance.OBJECT_COUNT)
	var orphan_after := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	check_eq(object_after, object_before, "1000 ticks allocate no retained engine objects")
	check_eq(orphan_after, orphan_before, "1000 ticks leak no orphan nodes")
	check_eq(player.get_child_count(), 16, "steady state retains sixteen players")
	for token in range(16):
		check_eq(player.get_player(token).get_instance_id(), player_ids[token], "steady token %d player identity stable" % token)
		check_eq(player.get_stream(token).get_instance_id(), stream_ids[token], "steady token %d stream identity stable" % token)
		check(player.get_player(token).playing, "steady token %d remains playing" % token)
	_measured["steady_ticks"] = 1000
	_measured["object_count_before"] = object_before
	_measured["object_count_after"] = object_after
	_measured["orphan_count_before"] = orphan_before
	_measured["orphan_count_after"] = orphan_after
	return fixture


func _case_teardown_reset() -> Dictionary:
	var fixture := await _fixture()
	var director: Director = fixture["director"]
	var player: MixPlayer = fixture["player"]
	director.set_paused(true)
	director.set_muted(true)
	check(player.apply(), "paused and muted mix applied")
	var ids: Array = []
	for token in range(16):
		ids.append(player.get_player(token).get_instance_id())
	player.teardown()
	check(not player.is_setup_complete(), "teardown clears backend setup")
	check_eq(player.get_child_count(), 0, "teardown removes every voice node")
	check_eq(_playing_count(player), 0, "teardown leaves no playable players")
	for token in range(16):
		check(player.get_player(token) == null, "teardown clears token %d player" % token)
		check(player.get_stream(token) == null, "teardown clears token %d stream" % token)
		check(not is_instance_id_valid(ids[token]), "teardown frees token %d node" % token)
	check(director.is_setup_complete(), "backend teardown does not tear down caller's director")
	check(not player.apply(), "apply after teardown is refused")
	player.teardown()
	check_eq(player.get_child_count(), 0, "repeated teardown is safe")
	var streams := MixPlayer.create_reference_streams(8000, 0.05)
	check(player.setup(director, streams), "re-setup succeeds")
	check_eq(player.get_child_count(), 16, "re-setup restores sixteen players")
	check_eq(_playing_count(player), 0, "caller pause/mute still prevents playback")
	for token in range(16):
		check(player.get_player(token).get_instance_id() != ids[token], "re-setup token %d has a fresh node" % token)
	return fixture


func _fixture(voice_budget := 16) -> Dictionary:
	var director := _make_director(voice_budget)
	var player := MixPlayer.new()
	root.add_child(player)
	var streams := MixPlayer.create_reference_streams(8000, 0.05)
	check(player.setup(director, streams), "fixture backend setup succeeds")
	await _settle()
	return {
		"director": director, "player": player,
		"listener": _listener(), "cars": _cars(),
	}


func _settle() -> void:
	# Dummy-server commands need both a scene frame and a short wall-clock
	# interval; --fixed-fps otherwise drains frames faster than audio cleanup.
	await process_frame
	await create_timer(0.05).timeout


func _fixture_free(fixture: Dictionary) -> void:
	if fixture.is_empty():
		return
	var player: MixPlayer = fixture["player"]
	if is_instance_valid(player):
		player.teardown()
		await _settle()
		player.free()


func _make_director(voice_budget := 16) -> Director:
	var director := Director.new()
	check(director.setup(_listener(), _cars(), voice_budget), "fixture director setup succeeds")
	return director


func _listener() -> Director.ListenerRecord:
	var listener := Director.ListenerRecord.new()
	listener.forward = Vector3.BACK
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


func _target_for_token(director: Director, token: int) -> Director.VoiceTarget:
	for slot in range(16):
		var target := director.get_voice(slot)
		if target.active and target.stream_token == token:
			return target
	return null


func _playing_count(player: MixPlayer) -> int:
	var count := 0
	for token in range(16):
		var voice := player.get_player(token)
		if voice != null and voice.playing:
			count += 1
	return count


func _fingerprint(player: MixPlayer) -> String:
	var rows: Array = []
	rows.append([player.get_child_count(), player.is_setup_complete()])
	for token in range(16):
		var voice := player.get_player(token)
		rows.append([
			voice.get_instance_id(), voice.stream.get_instance_id(), voice.playing,
			voice.stream_paused, voice.pitch_scale, voice.volume_db,
		])
	return JSON.stringify(rows)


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
