extends SceneTree
## Current-tree integration lab. Run via run_validation.sh for isolated import,
## private XDG/TMPDIR and bounded execution. Dummy audio verifies structure and
## numerics only; it cannot establish audible quality, comfort or acceptance.

const World = preload("res://src/presentation/race_world.gd")
const Presentation = preload("res://src/presentation/flow_scene.gd")
const Director = preload("res://src/audio/audio_director.gd")
const Flow = preload("res://src/presentation/game_flow.gd")
const CASE_IDS := ["integration", "intentional_failure"]
const THEME_PATH := "res://assets/audio/race_theme_candidate.wav"
const THEME_MANIFEST_PATH := "res://assets/audio/race_theme_manifest.json"
var _requested := "integration"
var _checks := 0
var _failures: Array[String] = []
var _world: World

func _initialize() -> void:
	for argument in OS.get_cmdline_user_args():
		if argument.begins_with("--case="):
			_requested = argument.substr(7)

func _process(_delta: float) -> bool:
	if _requested == "integration" or _requested == "all":
		_run()
	elif _requested == "intentional_failure":
		_failure_proof()
	else:
		printerr("unknown case: ", _requested)
		quit(2)
	return true

func _run() -> void:
	Presentation.flow = null
	Presentation.profile_snapshot = {
		"profile_id": "audio.lab", "display_name": "Audio Lab",
		"settings": {"effects_volume": 0.8, "music_volume": 0.25, "units": "metric"},
	}
	_world = World.new()
	_world.set_physics_process(false)
	_world.set_process(false)
	root.add_child(_world)
	check(_world.ownership_report()["initialized"], "RaceWorld initializes with audio")
	check(_world.ownership_report()["audio"]["setup"], "audio setup complete")
	check(_world.ownership_report()["audio"]["stable_ids"], "stable car IDs 0..7")
	var report: Dictionary = _world.ownership_report()["audio"]
	check(report["mix_players"] == 16, "exactly 16 owned mix players")
	check(report["music_players"] == 1, "exactly one owned music player")
	check(report["voice_budget"] == 16, "director audio budget remains 16")
	check(report["total_headroom"] == 16, "global 32-voice headroom remains 16")
	check(report["active_voices"] == 16, "all eight engine/tire pairs admitted")
	var tokens: Array[int] = []
	for slot in range(16):
		var voice := _world._audio_director.get_voice(slot)
		check(voice.active, "slot %d active" % slot)
		tokens.append(voice.stream_token)
	tokens.sort()
	check(tokens == range(16), "stable tokens cover every car/kind exactly once")
	for token in range(16):
		var player := _world._audio_mix.get_player(token)
		check(player != null and player.get_parent() == _world._audio_mix, "player %d owned by mix" % token)
		check(player.stream is AudioStreamWAV and player.stream.loop_mode == AudioStreamWAV.LOOP_FORWARD, "voice %d loops" % token)
	var music: AudioStreamWAV = _world._music_player.stream
	check(music != null and music.loop_mode == AudioStreamWAV.LOOP_FORWARD, "race theme loops")
	_check_theme_loop(music)
	check(is_equal_approx(_world._music_player.volume_db, linear_to_db(0.25)), "profile music 0.25 maps to dB")
	Presentation.profile_snapshot["settings"]["music_volume"] = 0.0
	_world._sync_audio_state()
	check(is_equal_approx(_world._music_player.volume_db, Director.MIN_VOLUME_DB), "music zero maps to bounded silence")
	Presentation.profile_snapshot["settings"]["music_volume"] = 1.0
	_world._sync_audio_state()
	check(is_zero_approx(_world._music_player.volume_db), "music one maps to 0 dB")

	for _i in range(90):
		_world.advance_fixed_tick()
	check(_world.ownership_report()["ticks_advanced"] == 90, "90 accepted simulation ticks")
	var snapshot := _world._audio_director.get_snapshot()
	var revision: int = snapshot["revision"]
	# Compare committed target values/counters, not the accepted-update clock.
	snapshot["revision"] = 0
	var listener: Director.ListenerRecord = _world._committed_audio_mix(0.8).listener
	var cars: Array = _world._committed_audio_mix(0.8).cars
	check(_world.update_audio_mix(listener, cars), "complete current mix accepted")
	var repeated := _world._audio_director.get_snapshot()
	repeated["revision"] = 0
	check(repeated == snapshot, "same committed mix reproduces every target")
	cars.reverse()
	check(_world.update_audio_mix(listener, cars), "permuted complete car array accepted")
	repeated = _world._audio_director.get_snapshot()
	repeated["revision"] = 0
	check(repeated == snapshot, "car IDs and targets independent of array order")
	repeated = _world._audio_director.get_snapshot()
	repeated["revision"] = 0
	check(repeated == snapshot, "repeat remains deterministic")
	check(_world._audio_director.get_revision() == revision + 2, "only accepted updates advance revision")

	var volume_before := _world._audio_mix.get_player(0).volume_db
	var bad: Array = cars.duplicate()
	bad[1] = bad[0]
	check(not _world.update_audio_mix(listener, bad), "duplicate car IDs refused")
	check(_world._audio_director.get_revision() == revision + 2, "refusal preserves revision")
	repeated = _world._audio_director.get_snapshot()
	repeated["revision"] = 0
	check(repeated == snapshot, "refusal preserves all targets")
	check(_world._audio_mix.get_player(0).volume_db == volume_before, "refusal preserves playback")
	bad = cars.duplicate()
	bad[0].speed_m_s = NAN
	check(not _world.update_audio_mix(listener, bad), "nonfinite speed refused")
	check(not _world.update_audio_mix(null, cars), "null listener refused")

	Presentation.profile_snapshot["settings"]["effects_volume"] = 1.0
	_world._update_audio_from_simulation()
	var full_gain := _world._audio_director.get_voice(0).gain
	Presentation.profile_snapshot["settings"]["effects_volume"] = 0.25
	_world._update_audio_from_simulation()
	var quarter_gain := _world._audio_director.get_voice(0).gain
	check(quarter_gain > 0.0 and is_equal_approx(quarter_gain, full_gain * 0.25), "effects volume is input gain before limiter")
	check(_world._audio_director.get_voice_budget() == 16 and _world._audio_director.get_total_voice_headroom() == 16, "profile gain leaves budgets intact")
	check(_world._audio_director.get_peak_estimate() <= Director.PEAK_CEILING, "director headroom/limiter intact")

	_world.toggle_pause()
	check(_world._audio_director.is_paused(), "pause reaches director")
	check(_world._music_player.stream_paused, "pause pauses music")
	for token in range(16):
		check(_world._audio_mix.get_player(token).stream_paused, "paused mix player %d" % token)
	var paused_ticks: int = _world.ownership_report()["ticks_advanced"]
	_world.advance_fixed_tick()
	check(_world.ownership_report()["ticks_advanced"] == paused_ticks, "pause refuses simulation ticks")
	_world.toggle_pause()
	check(not _world._music_player.stream_paused and not _world._audio_mix.get_player(0).stream_paused, "focused racing resume restarts playback")
	_world.set_audio_focused(false)
	check(_world._audio_director.is_muted(), "focus loss mutes director")
	check(_world._music_player.stream_paused, "focus loss pauses music")
	_world.advance_fixed_tick()
	check(_world.ownership_report()["ticks_advanced"] == paused_ticks + 1, "focus loss alone does not pause simulation")
	_world.set_audio_focused(true)
	check(not _world._audio_director.is_muted() and not _world._music_player.stream_paused, "focus regain restores racing audio")
	# J03: a real window/application focus-out also pauses the race, and only an
	# explicit resume restarts simulation and playback.
	var focus_ticks: int = _world.ownership_report()["ticks_advanced"]
	_world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	_world.advance_fixed_tick()
	check(_world.paused and _world.ownership_report()["ticks_advanced"] == focus_ticks, "focus-out notification pauses the simulation")
	check(_world._audio_director.is_paused() and _world._music_player.stream_paused, "focus-out notification pauses audio")
	_world._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(_world.paused and _world._music_player.stream_paused, "focus-in alone keeps the race and music paused")
	_world.toggle_pause()
	_world.advance_fixed_tick()
	check(not _world.paused and _world.ownership_report()["ticks_advanced"] == focus_ticks + 1, "explicit resume after focus-out advances")
	check(not _world._audio_director.is_paused() and not _world._music_player.stream_paused, "explicit resume restores racing audio")

	# J03: CarState.drift_slip_deg is already degrees; 10 degrees must reach the
	# director unchanged and be accepted (rad_to_deg made it 573 > 360).
	var human_car: CarState = _world.simulation.cars[_world.HUMAN_ID].car
	human_car.drift_slip_deg = 10.0
	var slip_mix: Dictionary = _world._committed_audio_mix(0.8)
	check(is_equal_approx(slip_mix.cars[0].slip_deg, 10.0), "drift_slip_deg=10 reaches the mix as 10 degrees")
	check(_world.update_audio_mix(slip_mix.listener, slip_mix.cars), "audio mix accepts drift_slip_deg=10")
	human_car.drift_slip_deg = 0.0

	# Abandon returns to the menu and silences the old race audio immediately.
	_world.flow.apply_event(Flow.Event.ABANDON)
	_world._sync_audio_state()
	check(_world._audio_director.is_muted() and _world._music_player.stream_paused, "non-racing state mutes both")
	_world.free()
	_world = World.new()
	_world.set_physics_process(false)
	_world.set_process(false)
	root.add_child(_world)
	check(_world.ownership_report()["initialized"], "fresh racing world initializes for menu return")
	check(_world.return_to_menu(), "menu return accepted")
	check(_world.ownership_report()["audio"]["torn_down"], "menu return tears down audio immediately")
	check(_world.ownership_report()["audio"]["mix_players"] == 0, "zero mix players after menu return")
	check(_world.ownership_report()["audio"]["music_players"] == 0, "zero music players after menu return")
	check(_count_players(root) == 0, "zero leaked AudioStreamPlayer nodes after menu return")
	var menu := load("res://scenes/main_menu.tscn").instantiate() as MainMenuPlaceholder
	root.add_child(menu)
	check(menu.name == "MainMenu", "real main menu instantiated after teardown")
	check(_count_players(menu) == 1, "menu owns only its original music player")
	var menu_stream := load("res://assets/audio/menu_candidate.wav") as AudioStreamWAV
	check(menu._menu_music != null and menu._menu_music.stream.data == menu_stream.data,
		"menu selects the original menu soundtrack")
	check(menu._menu_music.stream.loop_end == roundi(menu_stream.get_length() * menu_stream.mix_rate),
		"menu soundtrack loops through the imported samples")
	var owner := menu._menu_music
	menu._garage_button.pressed.emit()
	check(menu._garage_panel.visible and menu._menu_music == owner and _count_players(menu) == 1,
		"opening Garage retains the same player")
	menu._music_slider.value = 0.0
	check(menu._menu_music.volume_db == Director.MIN_VOLUME_DB, "menu slider mutes immediately")
	menu._music_slider.value = 0.5
	check(is_equal_approx(menu._menu_music.volume_db, linear_to_db(0.5)), "menu slider updates playback gain")
	# Headless boot skips playback on Dummy. Start it here to exercise the
	# same focus callbacks on a playing stream in both audio drivers.
	if AudioServer.get_driver_name() == "Dummy":
		menu._menu_music.play()
	check(menu._menu_music.playing, "menu focus probe has an active soundtrack")
	menu._notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(menu._menu_music.stream_paused, "menu pauses on focus loss")
	menu._notification(Node.NOTIFICATION_APPLICATION_FOCUS_IN)
	check(not menu._menu_music.stream_paused, "menu resumes on focus regain")
	menu.free()
	Presentation.profile_snapshot["settings"]["effects_volume"] = "loud"
	var refused := World.new()
	refused.set_physics_process(false)
	refused.set_process(false)
	root.add_child(refused)
	check(not refused.ownership_report()["initialized"], "invalid profile volume refuses audio setup")
	check(refused.ownership_report()["audio"]["torn_down"], "failed setup releases partial audio ownership")
	check(_count_players(refused) == 0, "failed setup leaks no AudioStreamPlayer nodes")
	refused.free()
	_finish()

## J03: the loop must span the full theme under the default (QOA) import. The
## old byte-count formula assumed 16-bit stereo PCM; it is kept here only as a
## negative control that must disagree with the manifest under QOA.
func _check_theme_loop(music: AudioStreamWAV) -> void:
	var imported := load(THEME_PATH) as AudioStreamWAV
	check(imported != null and imported.format == AudioStreamWAV.FORMAT_QOA, "default WAV import is QOA (format %d)" % (imported.format if imported != null else -1))
	var manifest: Variant = JSON.parse_string(FileAccess.get_file_as_string(THEME_MANIFEST_PATH))
	var expected_s := -1.0
	if manifest is Dictionary and manifest.get("technical") is Dictionary:
		expected_s = float(manifest["technical"].get("loop_end_seconds", -1.0))
	check(is_equal_approx(expected_s, 60.0), "manifest pins a 60 s loop end")
	var one_frame_s := 1.0 / float(music.mix_rate)
	var loop_s := float(music.loop_end) / float(music.mix_rate)
	check(music.loop_begin == 0, "theme loop begins at frame 0")
	check(absf(loop_s - expected_s) <= one_frame_s, "loop_end/mix_rate equals %.3f s within one frame (got %.6f s)" % [expected_s, loop_s])
	var old_formula_s := float(music.data.size() / 4) / float(music.mix_rate)
	check(absf(old_formula_s - expected_s) > one_frame_s, "negative control: data.size()/4 misplaces the QOA loop end (%.6f s)" % old_formula_s)


func _failure_proof() -> void:
	# No players are created in this process: the negative control tests the
	# checker's nonzero-exit/report handling, not audio-server shutdown timing.
	check(16 == 16, "failure control sees expected sixteen voices")
	check(16 == 0, "deliberate failure: 16 asserted zero")
	print("INTENTIONAL_FAILURE_PROOF " + JSON.stringify({"pass": _failures.is_empty(), "checks": _checks, "failures": _failures}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	quit(3)

func _count_players(node: Node) -> int:
	var count := 1 if node is AudioStreamPlayer else 0
	for child in node.get_children():
		count += _count_players(child)
	return count

func _check(condition: bool, label: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(label)
		printerr("FAIL: ", label)

func check(condition: bool, label: String) -> void:
	_check(condition, label)

func _finish() -> void:
	print("RACEWORLD_AUDIO_RESULT " + JSON.stringify({
		"schema": "roadstorm.race_world_audio.validation.v1",
		"engine": Engine.get_version_info(), "pass": _failures.is_empty(),
		"checks": _checks, "failures": _failures,
		"limits": "Headless dummy audio verifies structure/numerics only; no audible quality, comfort, M3 or M5 acceptance.",
	}))
	print("CHECKS_TOTAL=%d CHECKS_FAILED=%d" % [_checks, _failures.size()])
	quit(0 if _failures.is_empty() else 1)
