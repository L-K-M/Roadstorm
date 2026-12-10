extends Node
## Prints frame rate, frame times and draw calls once a second, with vsync
## off so the numbers show headroom. Started with --perf-log.

var _t := 0.0
var _worst := 0.0
var _frames := 0


func _ready() -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)


func _process(delta: float) -> void:
	_t += delta
	_frames += 1
	_worst = maxf(_worst, delta)
	if _t < 1.0:
		return
	print("perf fps=%d worst_frame=%.1fms process=%.2fms physics=%.2fms draws=%d prims=%dk objects=%d" % [
		_frames, _worst * 1000.0,
		Performance.get_monitor(Performance.TIME_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS) * 1000.0,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1000,
		Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)])
	_t = 0.0
	_frames = 0
	_worst = 0.0
