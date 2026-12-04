extends SceneTree

var checks := 0
var failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var alpine := "res://assets/audio/alpine_theme_candidate.wav"
	var riviera := "res://assets/audio/race_theme_candidate.wav"
	var alpine_stream := load(alpine) as AudioStreamWAV
	var riviera_stream := load(riviera) as AudioStreamWAV
	_check(alpine_stream != null and riviera_stream != null, "both original themes import")
	if alpine_stream != null and riviera_stream != null:
		_check(alpine_stream.data != riviera_stream.data, "the two themes have distinct imported streams")
		await _verify_race("course.alpine_switchback", alpine_stream)
		await _verify_race("course.riviera_run", riviera_stream)
	print("RACE_THEME_SELECTION ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func _verify_race(course_id: String, expected: AudioStreamWAV) -> void:
	var world := (load("res://scenes/race.tscn") as PackedScene).instantiate() as RaceWorld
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
	_check(played.loop_mode == AudioStreamWAV.LOOP_FORWARD and played.loop_begin == 0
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
