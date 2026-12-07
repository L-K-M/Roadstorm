extends SceneTree
## ci-timeout: 120
## RaceWorld retries a refused audio apply on its next audio sync. Pause and
## mute rebuild the director targets without a new revision, so a pause whose
## apply was refused must still reach every active mix player on the next
## _sync_audio_state(), with no simulation tick in between.
##
## Only APIs that predate the retry flag are used, so the change without the
## retry fails on behaviour, not on a parse error. The test exits through
## AppQuit, which that same change added, so it does not load on older trees.

const World := preload("res://src/presentation/race_world.gd")
const Presentation := preload("res://src/presentation/flow_scene.gd")
const Director := preload("res://src/audio/audio_director.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
## An inactive director slot. A target rebuild never resets a voice's slot
## index, so a wrong index makes every apply refuse until it is repaired.
const CORRUPT_SLOT := Director.GLOBAL_VOICE_BUDGET - 1
const BACKEND_VOICES := 16
## Countdown ticks plus margin.
const MAX_START_TICKS := 600

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	Presentation.flow = null
	Presentation.profile_snapshot = {
		"profile_id": "audio.retry", "display_name": "Audio Retry",
		"settings": {"effects_volume": 0.8, "music_volume": 0.25, "units": "metric"},
	}
	var world := World.new()
	world.set_physics_process(false)
	world.set_process(false)
	root.add_child(world)
	_check(world.ownership_report()["audio"]["setup"], "audio setup complete")
	var ticks := 0
	while world.flow.snapshot()["state"] != Flow.State.RACING and ticks < MAX_START_TICKS:
		world.advance_fixed_tick()
		ticks += 1
	_check(world.flow.snapshot()["state"] == Flow.State.RACING, "race reaches RACING")
	_check(_active_voice_count(world) > 0 and _paused_voice_count(world) == 0, "active voices play before the pause")

	var corrupted := world._audio_director.get_voice(CORRUPT_SLOT)
	corrupted.slot = CORRUPT_SLOT + 1
	world.toggle_pause()
	_check(world.paused and world._audio_director.is_paused(), "pause reaches the director")
	_check(world._audio_error.contains("invalid voice slot"), "the corrupted slot refuses the pause apply")
	_check(_paused_voice_count(world) == 0, "the refused apply leaves the mix players playing")

	corrupted.slot = CORRUPT_SLOT
	world._sync_audio_state()
	_check(_paused_voice_count(world) == _active_voice_count(world), "the next sync applies the pending pause to every active voice")
	_check(world._music_player.stream_paused, "the music stays paused")

	world.toggle_pause()
	_check(not world.paused and _paused_voice_count(world) == 0, "resume plays every active voice again")

	Presentation.profile_snapshot = {}
	var passed := _failures.is_empty() and _checks > 0
	print("RACE_AUDIO_APPLY_RETRY ", JSON.stringify({"pass": passed, "checks": _checks,
		"failed": _failures.size(), "failures": _failures}))
	# AppQuit frees the world and waits for its playbacks to be released; a bare
	# quit() here would leave them to the engine's leaked-at-exit warning.
	AppQuit.request(self, 0 if passed else 1)


func _active_voice_count(world: World) -> int:
	var count := 0
	for slot in range(BACKEND_VOICES):
		if world._audio_director.get_voice(slot).active:
			count += 1
	return count


func _paused_voice_count(world: World) -> int:
	var count := 0
	for slot in range(BACKEND_VOICES):
		var voice := world._audio_director.get_voice(slot)
		if voice.active and world._audio_mix.get_player(voice.stream_token).stream_paused:
			count += 1
	return count


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
		printerr("FAIL: ", message)
