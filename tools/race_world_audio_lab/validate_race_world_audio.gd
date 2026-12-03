extends SceneTree
## Current-tree integration lab. Run via run_validation.sh for isolated import,
## private XDG/TMPDIR and bounded execution. Dummy audio verifies structure and
## numerics only; it cannot establish audible quality, comfort or acceptance.

const World = preload("res://src/presentation/race_world.gd")
const Presentation = preload("res://src/presentation/flow_scene.gd")
const Director = preload("res://src/audio/audio_director.gd")
const Flow = preload("res://src/presentation/game_flow.gd")
const CASE_IDS := ["integration", "intentional_failure"]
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
	check(music.loop_begin == 0 and music.loop_end == music.data.size() / 4, "theme loop spans committed stereo s16 WAV")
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

	# Results are also non-racing: music and mix must not continue there.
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
	var menu: Node = load("res://scenes/main_menu.tscn").instantiate()
	root.add_child(menu)
	check(menu.name == "MainMenu", "real main menu instantiated after teardown")
	check(_count_players(menu) == 0, "menu scene owns zero leaked audio players")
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
