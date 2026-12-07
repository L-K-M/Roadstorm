extends SceneTree
## Bounded teardown check. The three retention flags are negative controls
## and must fail.
const FeedbackScript = preload("res://src/audio/vehicle_feedback_player.gd")
const CYCLES := 50
var stream_refs: Array[WeakRef] = []
var playback_refs: Array[WeakRef] = []
var retained_streams: Array[AudioStreamWAV] = []
var retained_playbacks: Array[AudioStreamPlayback] = []

func _initialize() -> void:
	_run.call_deferred()

## Waits at least `seconds` of wall-clock time while the scene tree advances.
## Godot 4.7.2 stops a playback on the main thread but releases it (and its
## stream) only after the audio driver thread has mixed again, in real time.
## `ci.sh labs` runs every lab with --fixed-fps 60, which turns off real-time
## synchronization, so scene timers of the same lengths let the whole probe
## finish in under 100 ms, before that mix, and every object looked retained.
func _wait_wall(seconds: float) -> void:
	var deadline := Time.get_ticks_usec() + int(seconds * 1000000.0)
	while Time.get_ticks_usec() < deadline:
		await process_frame
		# Unsynchronized frames would otherwise spin the CPU.
		OS.delay_usec(1000)

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var retain_first := "--retain-first" in args
	var retain_stream := "--retain-stream" in args
	var retain_playback := "--retain-playback" in args
	if int(retain_first) + int(retain_stream) + int(retain_playback) > 1:
		printerr("AUDIO_STRESS_FAIL incompatible negative controls")
		quit(2)
		return
	AudioServer.set_bus_mute(0, true)
	print("AUDIO_STRESS_DRIVER ", AudioServer.get_driver_name())
	await process_frame
	var baseline_nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var baseline_orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	for index in range(CYCLES):
		var feedback := FeedbackScript.new()
		feedback.sample_rate_hz = 8000
		feedback.segment_duration_s = 0.1
		root.add_child(feedback)
		if not feedback.is_setup_complete():
			printerr("AUDIO_STRESS_FAIL setup at ", index)
			quit(1)
			return
		var engine_ref: WeakRef = weakref(feedback.get_engine_stream())
		var tire_ref: WeakRef = weakref(feedback.get_tire_stream())
		if engine_ref.get_ref() == null or tire_ref.get_ref() == null:
			printerr("AUDIO_STRESS_FAIL missing initial streams")
			quit(1)
			return
		stream_refs.append(engine_ref)
		stream_refs.append(tire_ref)
		if retain_stream and index == 0:
			retained_streams.append(feedback.get_engine_stream())
		feedback.get_engine_player().play()
		feedback.get_tire_player().play()
		await _wait_wall(0.12)
		if not feedback.get_engine_player().has_stream_playback() or not feedback.get_tire_player().has_stream_playback():
			printerr("AUDIO_STRESS_FAIL missing active playback at ", index)
			quit(1)
			return
		playback_refs.append(weakref(feedback.get_engine_player().get_stream_playback()))
		playback_refs.append(weakref(feedback.get_tire_player().get_stream_playback()))
		if retain_playback and index == 0:
			retained_playbacks.append(feedback.get_engine_player().get_stream_playback())
		if not retain_first or index != 0:
			feedback.teardown()
			feedback.free()
		await process_frame
		await _wait_wall(0.05)
	await _wait_wall(0.5)
	var live_streams := 0
	for stream_ref in stream_refs:
		if stream_ref.get_ref() != null:
			live_streams += 1
	var live_playbacks := 0
	for playback_ref in playback_refs:
		if playback_ref.get_ref() != null:
			live_playbacks += 1
	var nodes := int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT))
	var orphans := int(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT))
	var passed := stream_refs.size() == CYCLES * 2 and playback_refs.size() == CYCLES * 2 and live_streams == 0 and live_playbacks == 0 and nodes == baseline_nodes and orphans == baseline_orphans
	print("AUDIO_STRESS_RESULT ", JSON.stringify({"cycles": CYCLES, "tracked_streams": stream_refs.size(), "live_streams": live_streams, "tracked_playbacks": playback_refs.size(), "live_playbacks": live_playbacks, "baseline_nodes": baseline_nodes, "nodes": nodes, "baseline_orphans": baseline_orphans, "orphans": orphans, "pass": passed}))
	quit(0 if passed else 1)
