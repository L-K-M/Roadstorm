extends SceneTree

const RACE_SCENE := preload("res://scenes/race.tscn")

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var theme_paths := {
		"course.riviera_run": "res://assets/audio/race_theme_candidate.wav",
		"course.alpine_switchback": "res://assets/audio/alpine_theme_candidate.wav",
		"course.emerald_rally": "res://assets/audio/emerald_rally_candidate.wav",
		"course.canyon_voltage": "res://assets/audio/canyon_voltage_candidate.wav",
		"course.metro_sunset": "res://assets/audio/metro_sunset_candidate.wav",
		"course.stormpeak_finale": "res://assets/audio/stormpeak_finale_candidate.wav",
	}
	var seen := {}
	for course_id: String in theme_paths:
		var candidate := load(theme_paths[course_id]) as AudioStreamWAV
		_check(candidate != null, course_id + " imports its race theme")
		if candidate == null:
			continue
		_check(candidate.format == AudioStreamWAV.FORMAT_QOA, course_id + " uses the default QOA import")
		var digest := candidate.data.hex_encode().sha256_text()
		_check(not seen.has(digest), course_id + " imports distinct audio data")
		seen[digest] = true
		await _verify_race(course_id, candidate)
	print("RACE_THEME_SELECTION ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _verify_race(course_id: String, expected: AudioStreamWAV) -> void:
	var scene := RACE_SCENE.instantiate()
	var world := scene as RaceWorld
	if world == null:
		_check(false, "race scene must instantiate RaceWorld")
		scene.free()
		return
	world.event_config = EventConfig.default_config()
	world.event_config.mode = "practice"
	world.event_config.course_id = course_id
	world.event_config.participant_count = 1
	world.event_config.finish_policy = "free_run"
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	_check(world._initialized and world._music_player != null, course_id + " initializes audio in the normal scene")
	if not world._initialized or world._music_player == null:
		world.queue_free()
		await process_frame
		return
	var played := world._music_player.stream as AudioStreamWAV
	_check(played != null and played.data == expected.data, course_id + " selects the expected soundtrack")
	_check(played != null and played.loop_mode == AudioStreamWAV.LOOP_FORWARD and played.loop_begin == 0
		and played.loop_end == roundi(expected.get_length() * expected.mix_rate), course_id + " loops the full imported duration")
	for _tick in 181:
		world.advance_fixed_tick()
	_check(not world._music_player.stream_paused, course_id + " enables the theme during play")
	world.toggle_pause()
	_check(world._music_player.stream_paused, course_id + " pauses the currently selected theme")
	var closed := world.return_to_menu()
	_check(closed, course_id + " closes through the normal menu")
	if closed:
		await scene_changed
	else:
		world.queue_free()
	await create_timer(0.30).timeout


func _check(condition: bool, detail: String) -> void:
	checks += 1
	if not condition:
		failures.append(detail)
