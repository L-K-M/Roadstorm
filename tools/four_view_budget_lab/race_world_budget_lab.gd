class_name RaceWorldBudgetLab
extends RefCounted
## Real-renderer budget capture of the split-screen RaceWorld (PLAN M3.5).
##
## One run builds `scenes/race.tscn` as a local exhibition with one or four
## gamepad seats (four humans and four AI fill the eight-car grid), drives the
## seats with `RaceWorldBudgetAutopilot` through the real local input path and
## reads every panel SubViewport's render statistics once per rendered frame.
## Everything RaceWorld builds is present: course scenery, landmarks, horizon,
## Riviera's spectacles, per-seat HUDs, the shared audio mix and music.
##
## Layouts (`LAYOUTS`) name the seat count, per-seat camera modes and the
## seats that periodically hold the rear view; the frozen ceilings are kept
## per layout, and `run_settings()` records everything that decides what a
## run measures so a ceiling check can refuse a run that differs.
##
## Modes:
## - LAP: the race runs from the grid until every seat has driven its lap
##   (or `max_ticks`). The run passes only when the race's seat map holds
##   exactly the layout's seats, every one of them completed its lap and at
##   most `MAX_UNPAIRED_SAMPLES` samples lack a shadowless partner; a
##   truncated, DNF or short-seated lap is reported, never passed. With `ticks_per_frame` > 0 each step advances that many
##   committed ticks and pins the drawn pose to the last tick, so a frame is
##   reproducible from its tick, then draws that state twice: once with the
##   course sun's shadows and once without (paired frames, see below).
##   `ticks_per_frame` 0 advances one tick per engine physics step with
##   RaceWorld's own interpolation and shadows on (real pace, unpaired).
## - SCENE: replays the same deterministic race to `scene_tick`, freezes the
##   simulation there and renders `scene_frames` timed frames with shadows on,
##   then the same number with shadows off. Captures and the overdraw probe
##   are taken there.
##
## Paired frames: Godot 4.7.2's Compatibility renderer counts the directional
## shadow passes' draw calls and objects under RENDER_INFO_TYPE_VISIBLE and
## reports only their primitives under RENDER_INFO_TYPE_SHADOW (measured: with
## the sun's shadows off, visible triangles are unchanged and visible draws
## fall). The main-pass draw and triangle counts are therefore read from the
## shadowless frame of a pair, and the shadow draws are the difference. The
## visible triangles of the shadow frame are kept as `triangles_with_shadows`:
## they mostly equal the shadowless count but can differ by a few thousand
## (for example on the hood and near-chase panels with the car shadow proxy).
##
## Statistics read in a `process_frame` describe the previous rendered frame.
## The tick, camera poses and shadow state of each frame are snapshotted in
## `RenderingServer.frame_pre_draw`, just before that frame is drawn, and paired
## with the statistics on the next `process_frame`.
##
## The lab only reads RaceWorld state, feeds input through
## `advance_fixed_tick(null, frames)`, toggles the sun's `shadow_enabled` and,
## in pinned modes, copies the current pose buffer over the previous one. It
## never edits simulation state.

enum Mode { LAP, SCENE }

const RaceScene := preload("res://scenes/race.tscn")
const SCHEMA := "roadstorm.race_world_budget.result.v1"
const CAR_ID := "car.sparrow"
const WARMUP_FRAMES := 60
const SHADOW_OFF_WARMUP_FRAMES := 20
const DEFAULT_SCENE_FRAMES := 600
const DEFAULT_MAX_TICKS := 15000
const REPLAY_TICKS_PER_FRAME := 20
const OVERDRAW_FRAMES := 3
const RSS_SAMPLE_EVERY_FRAMES := 900
const STALL_LIMIT_STEPS := 120
const UNDRAWN_LIMIT_MS := 120000
const RECLAIM_WINDOW_MS := 20000
## The first lap frame (tick 0, drawn before the first step) has no
## shadowless partner; more than this many unpaired samples means frames
## were lost and the main-pass maxima would silently skip them.
const MAX_UNPAIRED_SAMPLES := 2
## Measured layouts. `camera_modes` are per seat (empty: roster default);
## `rear_seats` are panel indices that periodically hold the rear view.
const LAYOUTS := {
	"four_view": {"players": 4, "camera_modes": [], "rear_seats": [2]},
	"four_view_alt": {"players": 4, "camera_modes": ["near_chase", "hood", "chase", "chase"], "rear_seats": [0, 3]},
	"one_view": {"players": 1, "camera_modes": [], "rear_seats": []},
}
const COURSE_IDS: Array[String] = [
	"course.riviera_run", "course.alpine_switchback", "course.emerald_rally",
	"course.canyon_voltage", "course.metro_sunset", "course.stormpeak_finale",
]
## Sample metrics whose maxima are reported and checked. "draws", "objects"
## and "triangles" are main-pass figures; -1 marks a figure the sample cannot
## separate (an unpaired frame drawn with shadows).
const METRICS: Array[String] = [
	"sum_draws", "sum_triangles", "sum_objects", "max_view_draws", "max_view_triangles",
	"sum_draws_with_shadows", "max_view_draws_with_shadows",
	"sum_shadow_draws", "sum_shadow_triangles", "max_view_shadow_triangles",
	"sum_canvas_draws", "root_draws", "sum_triangles_with_shadows",
]

var tree: SceneTree
var race: RaceWorld
var autopilot := RaceWorldBudgetAutopilot.new()
var course_id := ""
## A key of LAYOUTS; `apply_layout()` sets players, cameras and rear seats.
var layout := "four_view"
var players := 4
var mode := Mode.LAP
var ticks_per_frame := 3
var max_ticks := DEFAULT_MAX_TICKS
var scene_tick := -1
var scene_frames := DEFAULT_SCENE_FRAMES
## LAP and SCENE: draw shadowless frames as well (pairs, or a second block).
var shadow_pairs := true
## When false the sun's shadows stay off for the whole run (control).
var shadows_enabled := true
## Experiment only: 1, 2 or 4 directional shadow splits instead of the
## course sun's own mode (0 keeps it), to price a shadow trade-off.
var shadow_splits := 0
var capture_dir := ""
var frames_path := ""
var overdraw_probe := true
var camera_modes: Array = []
var error := ""

## Per-block running statistics. Drawn frames go to the frames file and are
## folded in here as they arrive instead of being kept: retaining every frame
## record grew Godot's static memory by about 17 KB per frame, some 75 MB per
## measured lap, which polluted the memory figures this lab reports.
var _stats: Dictionary = {}
## A paired lap frame drawn with shadows, waiting for its shadowless partner.
var _unpaired: Dictionary = {}
var _pending_snapshot: Dictionary = {}
var _frame_index := 0
var _last_frame_us := 0
var _load := {}
var _rss: Array[Dictionary] = []
var _peaks := {"static_memory": 0, "video_memory": 0, "texture_memory": 0, "buffer_memory": 0, "node_count": 0,
	"audio_active_voices": 0, "audio_live_streams": 0, "audio_players_playing": 0}
var _gpu_time_available := false
var _scene_state := {}
var _captures: Array[String] = []
var _overdraw: Dictionary = {}
var _finished_reason := ""
var _physics_connected := false
var _frames_file: FileAccess = null
var _sun: DirectionalLight3D = null
var _block := ""
var _focus_resume_ticks: Array[int] = []
var _undrawn_since_ms := -1
var _next_reclaim_ms := 0
var _window_reclaims := 0
## Camera mode of each panel as the rigs reported it after setup.
var _effective_camera_modes: Array[String] = []


## Sets players, camera modes and rear seats from LAYOUTS. Returns false for
## an unknown layout.
func apply_layout(p_layout: String) -> bool:
	if not LAYOUTS.has(p_layout):
		return false
	var spec: Dictionary = LAYOUTS[p_layout]
	layout = p_layout
	players = int(spec["players"])
	camera_modes = (spec["camera_modes"] as Array).duplicate()
	autopilot.rear_seats.assign(spec["rear_seats"])
	return true


## Everything that decides what a lap run measures. A ceiling file freezes
## this per layout; a run whose settings differ is not comparable. Before
## `setup()` the backend and debris entries are unknown and left out.
func run_settings() -> Dictionary:
	var settings := {
		"layout": layout, "mode": "scene" if mode == Mode.SCENE else "lap", "players": players, "car_id": CAR_ID,
		"ticks_per_frame": ticks_per_frame, "max_ticks": max_ticks, "warmup_frames": WARMUP_FRAMES,
		"shadows_enabled": shadows_enabled, "shadow_pairs": shadow_pairs and shadows_enabled and (mode == Mode.SCENE or ticks_per_frame > 0),
		"shadow_splits_override": shadow_splits,
		"camera_modes": camera_modes.duplicate(), "rear_seats": autopilot.rear_seats.duplicate(),
		"stagger_ticks": autopilot.stagger_ticks, "rear_period_ticks": RaceWorldBudgetAutopilot.REAR_PERIOD_TICKS,
		"rear_hold_ticks": RaceWorldBudgetAutopilot.REAR_HOLD_TICKS, "deadzone": RaceWorldBudgetAutopilot.AUTOPILOT_DEADZONE,
	}
	if race != null and is_instance_valid(race) and race._initialized:
		settings["effective_camera_modes"] = _effective_camera_modes.duplicate()
		settings["backend"] = "kinematic" if race.backend_mode == RaceWorld.BackendMode.KINEMATIC else "jolt"
		settings["cosmetic_debris_enabled"] = race.cosmetic_damage_development_enabled
	return settings


func setup(p_tree: SceneTree) -> bool:
	tree = p_tree
	if DisplayServer.get_name() == "headless":
		error = "no_real_renderer: headless uses the dummy renderer; rendering was not measured"
		return false
	if not COURSE_IDS.has(course_id):
		error = "unknown course " + course_id
		return false
	var made := {}
	var config := RaceWorldBudgetAutopilot.make_config(course_id, players, CAR_ID, camera_modes, made)
	if config == null:
		error = str(made.get("error", "local config refused"))
		return false
	_sample_rss("before_load")
	var started := Time.get_ticks_usec()
	race = RaceScene.instantiate() as RaceWorld
	race.local_config = config
	tree.root.add_child(race)
	# The lab feeds every committed tick itself through the local input path.
	race.set_physics_process(false)
	tree.current_scene = race
	_load["ready_ms"] = float(Time.get_ticks_usec() - started) / 1000.0
	_load["start_usec"] = started
	if not race._initialized or not race.setup_error.is_empty():
		error = "RaceWorld setup failed: " + race.setup_error
		return false
	if race._local_view == null or race._local_view.rig.viewports.size() != players:
		error = "expected %d panel viewports" % players
		return false
	var seat_error := _seat_set_error()
	if not seat_error.is_empty():
		error = seat_error
		return false
	for node in race.find_children("*", "DirectionalLight3D", true, false):
		_sun = node as DirectionalLight3D
		break
	if _sun == null:
		error = "course sun not found"
		return false
	for rig in race._local_view.rig.camera_rigs:
		_effective_camera_modes.append(rig.get_mode_name(rig.get_mode()))
	if not shadows_enabled:
		_sun.shadow_enabled = false
		shadow_pairs = false
	if shadow_splits > 0:
		var modes := {1: DirectionalLight3D.SHADOW_ORTHOGONAL, 2: DirectionalLight3D.SHADOW_PARALLEL_2_SPLITS,
			4: DirectionalLight3D.SHADOW_PARALLEL_4_SPLITS}
		if not modes.has(shadow_splits):
			error = "shadow splits must be 1, 2 or 4"
			return false
		_sun.directional_shadow_mode = modes[shadow_splits]
	if mode == Mode.LAP and ticks_per_frame <= 0:
		shadow_pairs = false
	autopilot.bind(race)
	for viewport in _viewports():
		RenderingServer.viewport_set_measure_render_time(viewport.get_viewport_rid(), true)
	RenderingServer.frame_pre_draw.connect(_on_frame_pre_draw)
	if not frames_path.is_empty():
		_frames_file = FileAccess.open(frames_path, FileAccess.WRITE)
	_sample_rss("after_ready")
	return true


func teardown() -> void:
	if RenderingServer.frame_pre_draw.is_connected(_on_frame_pre_draw):
		RenderingServer.frame_pre_draw.disconnect(_on_frame_pre_draw)
	if _physics_connected and tree.physics_frame.is_connected(_on_physics_frame):
		tree.physics_frame.disconnect(_on_physics_frame)
	if _frames_file != null:
		_frames_file.close()
		_frames_file = null
	if race != null and is_instance_valid(race):
		race.queue_free()
	race = null


## Runs the selected mode to completion. Await this from a SceneTree script.
func run() -> void:
	if not await _await_drawn_frame():
		error = "the window never drew a frame"
		return
	_load["first_frame_ms"] = float(Time.get_ticks_usec() - int(_load["start_usec"])) / 1000.0
	if mode == Mode.SCENE:
		await _run_scene()
	else:
		await _run_lap()


func _run_lap() -> void:
	_block = "lap"
	if ticks_per_frame <= 0:
		tree.physics_frame.connect(_on_physics_frame)
		_physics_connected = true
	var shadowless_next := false
	var stalled_steps := 0
	while true:
		await tree.process_frame
		var drawn := _collect_frame()
		if not race.last_step_error.is_empty():
			error = "race step refused: " + race.last_step_error
			break
		if not drawn:
			# Wait for the pending state to be drawn instead of stepping past
			# it. At real pace the race keeps running; the window is still
			# asked back so the lap is not measured from a hidden window.
			var waiting := _wait_while_undrawn()
			if ticks_per_frame > 0:
				if not waiting:
					error = "the window stopped drawing at tick %d" % race._ticks_advanced
					break
				continue
		else:
			_undrawn_since_ms = -1
		if shadowless_next:
			# Draw the same pinned state again without shadows.
			_sun.shadow_enabled = false
			shadowless_next = false
			continue
		if shadow_pairs:
			_sun.shadow_enabled = true
		if _lap_done():
			break
		if ticks_per_frame > 0:
			var before := race._ticks_advanced
			for _tick in range(ticks_per_frame):
				_advance_one_tick()
			_pin_poses()
			shadowless_next = shadow_pairs
			stalled_steps = stalled_steps + 1 if race._ticks_advanced == before else 0
			if stalled_steps > STALL_LIMIT_STEPS:
				error = "race stalled at tick %d (paused: %s)" % [race._ticks_advanced, str(race.paused)]
				break
	# Read the statistics of the last frame drawn before the stop.
	await tree.process_frame
	_collect_frame()
	_sample_rss("end")


func _run_scene() -> void:
	if scene_tick < 0:
		error = "scene mode needs --scene-tick"
		return
	_block = "replay"
	var stalled_steps := 0
	while race._ticks_advanced < scene_tick:
		await tree.process_frame
		_frame_index += 1
		var before := race._ticks_advanced
		for _tick in range(mini(REPLAY_TICKS_PER_FRAME, scene_tick - race._ticks_advanced)):
			_advance_one_tick()
			if not race.last_step_error.is_empty():
				error = "race step refused during replay: " + race.last_step_error
				return
			if race.simulation.state.is_finished:
				error = "race finished before scene tick %d" % scene_tick
				return
		stalled_steps = stalled_steps + 1 if race._ticks_advanced == before else 0
		if stalled_steps > STALL_LIMIT_STEPS:
			error = "race stalled during scene replay at tick %d (paused: %s)" % [race._ticks_advanced, str(race.paused)]
			return
		_pin_poses()
	_scene_state = _state_snapshot()
	_sample_rss("scene_reached")
	_stats = {}
	_unpaired = {}
	_frame_index = 0
	_last_frame_us = 0
	_block = "shadows_on" if shadows_enabled else "shadows_off"
	await _timed_block(WARMUP_FRAMES)
	if not error.is_empty():
		return
	if not capture_dir.is_empty():
		await _capture_images("scene" if shadows_enabled else "scene_noshadow")
		if not error.is_empty():
			return
	if shadow_pairs:
		_sun.shadow_enabled = false
		_block = "shadows_off"
		await _timed_block(SHADOW_OFF_WARMUP_FRAMES)
		if not error.is_empty():
			return
		if not capture_dir.is_empty():
			await _capture_images("scene_noshadow")
			if not error.is_empty():
				return
		_sun.shadow_enabled = true
	_sample_rss("end")
	if overdraw_probe:
		await _probe_overdraw()


func _timed_block(p_warmup: int) -> void:
	var counted := 0
	var target := p_warmup + scene_frames
	# The first collected frame of a block still shows the previous state.
	await tree.process_frame
	_collect_frame(true)
	while counted < target:
		await tree.process_frame
		if _collect_frame(false, counted < p_warmup):
			counted += 1
			_undrawn_since_ms = -1
		elif not _wait_while_undrawn():
			error = "the window stopped drawing during the timed block"
			return


## Waits for the next drawn frame. Awaiting `frame_post_draw` alone would
## hang for good while macOS is not drawing the window.
func _await_drawn_frame() -> bool:
	var drawn := [false]
	var mark := func() -> void: drawn[0] = true
	RenderingServer.frame_post_draw.connect(mark, CONNECT_ONE_SHOT)
	_undrawn_since_ms = -1
	while not drawn[0]:
		await tree.process_frame
		if not drawn[0] and not _wait_while_undrawn():
			if RenderingServer.frame_post_draw.is_connected(mark):
				RenderingServer.frame_post_draw.disconnect(mark)
			return false
	_undrawn_since_ms = -1
	return true


## macOS stops drawing a hidden or occluded window. A fullscreen window has
## its own Space, and when another application's window takes the screen and
## closes, that Space can stay hidden. After RECLAIM_WINDOW_MS without a
## drawn frame, and again at that interval, the lab asks for its window back;
## the result counts these requests. The first interval after a gap is not
## timed. Returns false after UNDRAWN_LIMIT_MS without a drawn frame.
func _wait_while_undrawn() -> bool:
	var now := Time.get_ticks_msec()
	_last_frame_us = 0
	if _undrawn_since_ms < 0:
		_undrawn_since_ms = now
		_next_reclaim_ms = now + RECLAIM_WINDOW_MS
		return true
	if now - _undrawn_since_ms > UNDRAWN_LIMIT_MS:
		return false
	if now >= _next_reclaim_ms:
		DisplayServer.window_move_to_foreground()
		_window_reclaims += 1
		_next_reclaim_ms = now + RECLAIM_WINDOW_MS
	return true


func _advance_one_tick() -> void:
	if race.simulation.state.is_finished:
		return
	_resume_after_focus_loss()
	race.advance_fixed_tick(null, autopilot.frames_for_next_tick(race))


## RaceWorld pauses a local race when the window loses focus and resumes only
## on a player's request after focus returns. A measurement must not stall on
## the desktop's focus, so the lab hands focus back to the session, resumes
## as a player would and feeds the controls one neutral sample, the release
## the session requires after a pause, without stepping the simulation. The
## committed input sequence is then the same as in an undisturbed run. Each
## case is listed in the result with its tick.
func _resume_after_focus_loss() -> void:
	if not race.paused:
		return
	_focus_resume_ticks.append(race._ticks_advanced)
	race._local_controls.focus_gained()
	race.set_audio_focused(true)
	if race._local_controls.lifecycle().is_paused():
		race._local_controls.request_resume()
	race._apply_local_pause()
	race._local_controls.sample_tick(RaceWorld.FIXED_DT, autopilot.neutral_frames())


func _on_physics_frame() -> void:
	if race == null or _lap_done():
		return
	_advance_one_tick()


## Draws the last committed tick exactly, whatever the engine's physics
## interpolation fraction is at draw time.
func _pin_poses() -> void:
	race._previous_poses = race._current_poses.duplicate(true)


func _lap_done() -> bool:
	# A lost or short seat map would otherwise make "every seat lapped" true
	# for the seats that remain, or vacuously for none.
	if not _seat_set_error().is_empty():
		_finished_reason = "seat_set_mismatch"
		return true
	if race.simulation.state.is_finished:
		_finished_reason = "race_finished"
		return true
	if race._ticks_advanced >= max_ticks:
		_finished_reason = "max_ticks"
		return true
	for slot: int in race._participant_for_slot:
		var participant: RaceSimulation.RaceState.RaceParticipant = race.simulation.state.participant(str(race._participant_for_slot[slot]))
		if participant.lap_index < 1 and participant.status == RaceSimulation.RaceState.ParticipantStatus.ACTIVE:
			return false
	_finished_reason = "every_seat_lapped"
	return true


## "" when the race's seat map holds exactly the layout's seats (slots 0 to
## players - 1, each naming a participant of the race), else why not.
func _seat_set_error() -> String:
	var slots: Array = race._participant_for_slot.keys()
	slots.sort()
	var expected: Array = range(players)
	if slots != expected:
		return "the race has seat slots %s, the %s layout needs %s" % [str(slots), layout, str(expected)]
	for slot: int in slots:
		var id := str(race._participant_for_slot[slot])
		if race.simulation.state.participant(id) == null:
			return "seat %d names %s, which is not in the race" % [slot, id]
	return ""


func _on_frame_pre_draw() -> void:
	if race == null or not is_instance_valid(race):
		return
	_pending_snapshot = _state_snapshot()


func _state_snapshot() -> Dictionary:
	var cameras: Array = []
	for rig in race._local_view.rig.camera_rigs:
		var camera := rig.get_camera()
		var forward := -camera.global_basis.z
		cameras.append([
			snappedf(camera.global_position.x, 0.01), snappedf(camera.global_position.y, 0.01),
			snappedf(camera.global_position.z, 0.01), snappedf(rad_to_deg(atan2(forward.x, -forward.z)), 0.1),
		])
	var seats: Array = []
	for slot: int in race._participant_for_slot:
		var id := str(race._participant_for_slot[slot])
		var participant: RaceSimulation.RaceState.RaceParticipant = race.simulation.state.participant(id)
		if participant == null:
			seats.append({"slot": slot, "missing": id})
			continue
		seats.append({"slot": slot, "lap": participant.lap_index, "progress_m": snappedf(participant.progress_m, 0.1),
			"rear": race._local_view.rig.camera_rigs[race._local_view.get_panel_index_for_slot(slot)].is_rear_held()})
	return {"tick": race._ticks_advanced, "phase": int(race.simulation.state.phase), "shadows": _sun.shadow_enabled,
		"block": _block, "cameras": cameras, "seats": seats}


## Returns true when a drawn frame was recorded.
func _collect_frame(p_discard: bool = false, p_warmup: bool = false) -> bool:
	var now := Time.get_ticks_usec()
	var interval := float(now - _last_frame_us) / 1000.0 if _last_frame_us != 0 else -1.0
	_last_frame_us = now
	_frame_index += 1
	if _pending_snapshot.is_empty() or p_discard:
		var drawn := not _pending_snapshot.is_empty()
		_pending_snapshot = {}
		return drawn
	var views: Array = []
	for viewport in _viewports():
		views.append(_viewport_stats(viewport, true))
	var record := {
		"frame": _frame_index, "interval_ms": interval, "warmup": p_warmup or (mode == Mode.LAP and _frame_index <= WARMUP_FRAMES),
		"state": _pending_snapshot, "views": views, "root": _viewport_stats(tree.root, false),
		"frame_setup_cpu_ms": snappedf(RenderingServer.get_frame_setup_time_cpu(), 0.001),
	}
	if _frames_file != null:
		_frames_file.store_line(JSON.stringify(record))
	_fold(record)
	_update_peaks()
	if _frame_index % RSS_SAMPLE_EVERY_FRAMES == 0:
		_sample_rss("frame_%d" % _frame_index)
		# The next interval includes the memory query; leave it untimed.
		_last_frame_us = 0
	_pending_snapshot = {}
	return true


func _viewport_stats(viewport: Viewport, with_times: bool) -> Dictionary:
	var stats := {}
	var types := {"visible": Viewport.RENDER_INFO_TYPE_VISIBLE, "shadow": Viewport.RENDER_INFO_TYPE_SHADOW, "canvas": Viewport.RENDER_INFO_TYPE_CANVAS}
	for key: String in types:
		var type: int = types[key]
		stats[key] = [
			viewport.get_render_info(type, Viewport.RENDER_INFO_DRAW_CALLS_IN_FRAME),
			viewport.get_render_info(type, Viewport.RENDER_INFO_PRIMITIVES_IN_FRAME),
			viewport.get_render_info(type, Viewport.RENDER_INFO_OBJECTS_IN_FRAME),
		]
	if with_times:
		var rid := viewport.get_viewport_rid()
		var gpu := RenderingServer.viewport_get_measured_render_time_gpu(rid)
		stats["cpu_ms"] = snappedf(RenderingServer.viewport_get_measured_render_time_cpu(rid), 0.001)
		stats["gpu_ms"] = snappedf(gpu, 0.001)
		_gpu_time_available = _gpu_time_available or gpu > 0.0
	return stats


func _block_stats(p_block: String) -> Dictionary:
	if not _stats.has(p_block):
		_stats[p_block] = {"samples": 0, "paired": 0, "worst": {}, "timed": [], "view_cpu": []}
	return _stats[p_block]


## Folds one drawn frame into its block: timing (outside warm-up) and the
## metric samples. A sample is a shadow/shadowless pair of one tick where
## paired lap frames exist, otherwise a single frame.
func _fold(p_record: Dictionary) -> void:
	var state: Dictionary = p_record["state"]
	var block := str(state["block"])
	var stats := _block_stats(block)
	if not bool(p_record["warmup"]):
		if float(p_record["interval_ms"]) > 0.0:
			(stats["timed"] as Array).append(float(p_record["interval_ms"]))
		var view_cpu: Array = stats["view_cpu"]
		for index in (p_record["views"] as Array).size():
			if view_cpu.size() <= index:
				view_cpu.append([])
			(view_cpu[index] as Array).append(float(p_record["views"][index]["cpu_ms"]))
	if not (shadow_pairs and mode == Mode.LAP):
		_add_sample(stats, _sample(p_record, {}))
		return
	var waiting := _unpaired
	_unpaired = {}
	if not waiting.is_empty():
		if not bool(state["shadows"]) and int(state["tick"]) == int(waiting["state"]["tick"]) \
				and str(waiting["state"]["block"]) == block:
			_add_sample(stats, _sample(waiting, p_record))
			return
		_add_sample(_block_stats(str(waiting["state"]["block"])), _sample(waiting, {}))
	if bool(state["shadows"]):
		_unpaired = p_record
	else:
		_add_sample(stats, _sample(p_record, {}))


## Keeps the first sample that reaches each metric's maximum.
func _add_sample(p_stats: Dictionary, p_sample: Dictionary) -> void:
	p_stats["samples"] = int(p_stats["samples"]) + 1
	if bool(p_sample["paired"]):
		p_stats["paired"] = int(p_stats["paired"]) + 1
	var worst: Dictionary = p_stats["worst"]
	for metric in METRICS:
		if not worst.has(metric) or int(p_sample[metric]) > int(worst[metric][metric]):
			worst[metric] = p_sample


static func _sample(p_on: Dictionary, p_off: Dictionary) -> Dictionary:
	var shadows := bool(p_on["state"]["shadows"])
	var views: Array = []
	for view_index in (p_on["views"] as Array).size():
		var on: Dictionary = p_on["views"][view_index]
		var view := {"draws_total": int(on["visible"][0]), "triangles_with_shadows": int(on["visible"][1]),
			"shadow_triangles": int(on["shadow"][1]), "canvas_draws": int(on["canvas"][0])}
		if not p_off.is_empty():
			var off: Dictionary = p_off["views"][view_index]
			view["draws"] = int(off["visible"][0])
			view["objects"] = int(off["visible"][2])
			view["triangles"] = int(off["visible"][1])
			view["shadow_draws"] = int(on["visible"][0]) - int(off["visible"][0])
		elif not shadows:
			view["draws"] = int(on["visible"][0])
			view["objects"] = int(on["visible"][2])
			view["triangles"] = int(on["visible"][1])
			view["shadow_draws"] = 0
		else:
			view["draws"] = -1
			view["objects"] = -1
			view["triangles"] = -1
			view["shadow_draws"] = -1
		views.append(view)
	var root: Dictionary = p_on["root"]
	var sample := {"tick": p_on["state"]["tick"], "frame": p_on["frame"], "phase": p_on["state"]["phase"],
		"shadows": shadows, "paired": not p_off.is_empty(), "cameras": p_on["state"]["cameras"],
		"seats": p_on["state"]["seats"], "views": views,
		"root_draws": int(root["visible"][0]) + int(root["canvas"][0])}
	for metric in METRICS:
		if metric != "root_draws":
			sample[metric] = _metric(views, metric)
	return sample


static func _metric(views: Array, metric: String) -> int:
	var field: String = {
		"sum_draws": "draws", "max_view_draws": "draws", "sum_objects": "objects",
		"sum_triangles": "triangles", "max_view_triangles": "triangles",
		"sum_draws_with_shadows": "draws_total", "max_view_draws_with_shadows": "draws_total",
		"sum_shadow_draws": "shadow_draws", "sum_shadow_triangles": "shadow_triangles",
		"max_view_shadow_triangles": "shadow_triangles", "sum_canvas_draws": "canvas_draws",
		"sum_triangles_with_shadows": "triangles_with_shadows",
	}[metric]
	var value := 0
	for view: Dictionary in views:
		var item := int(view[field])
		if item < 0:
			return -1
		value = maxi(value, item) if metric.begins_with("max_") else value + item
	return value


func _update_peaks() -> void:
	_peaks["static_memory"] = maxi(int(_peaks["static_memory"]), int(Performance.get_monitor(Performance.MEMORY_STATIC)))
	_peaks["video_memory"] = maxi(int(_peaks["video_memory"]), int(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)))
	_peaks["texture_memory"] = maxi(int(_peaks["texture_memory"]), int(Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED)))
	_peaks["buffer_memory"] = maxi(int(_peaks["buffer_memory"]), int(Performance.get_monitor(Performance.RENDER_BUFFER_MEM_USED)))
	_peaks["node_count"] = maxi(int(_peaks["node_count"]), int(Performance.get_monitor(Performance.OBJECT_NODE_COUNT)))
	if race._audio_director != null:
		_peaks["audio_active_voices"] = maxi(int(_peaks["audio_active_voices"]), race._audio_director.get_active_voice_count())
	if race._audio_mix != null:
		_peaks["audio_live_streams"] = maxi(int(_peaks["audio_live_streams"]), race._audio_mix.get_live_stream_count())
	var playing := 0
	for node in race.find_children("*", "AudioStreamPlayer", true, false):
		if (node as AudioStreamPlayer).playing:
			playing += 1
	_peaks["audio_players_playing"] = maxi(int(_peaks["audio_players_playing"]), playing)


func _sample_rss(label: String) -> void:
	var output: Array = []
	var pid := OS.get_process_id()
	var code: int
	if OS.get_name() == "Windows":
		# Windows reports the resident working set in bytes.
		var query := "[int64]((Get-Process -Id %d -ErrorAction Stop).WorkingSet64 / 1024)" % pid
		code = OS.execute("powershell.exe", ["-NoLogo", "-NoProfile", "-NonInteractive", "-Command", query], output)
	else:
		code = OS.execute("ps", ["-o", "rss=", "-p", str(pid)], output)
	var reading := str(output[0]).strip_edges() if code == 0 and not output.is_empty() else ""
	var kb := int(reading) if reading.is_valid_int() else -1
	_rss.append({"label": label, "rss_kb": kb, "static_bytes": int(Performance.get_monitor(Performance.MEMORY_STATIC))})


func _viewports() -> Array[SubViewport]:
	if race == null or race._local_view == null:
		return []
	return race._local_view.rig.viewports


func _capture_images(label: String) -> void:
	DirAccess.make_dir_recursive_absolute(capture_dir)
	if not await _await_drawn_frame():
		error = "the window stopped drawing before the %s capture" % label
		return
	var prefix := "%s/%s_%s_%dv_t%d" % [capture_dir, course_id.trim_prefix("course."), label, players, race._ticks_advanced]
	var viewports := _viewports()
	for index in viewports.size():
		var image := viewports[index].get_texture().get_image()
		var path := "%s_panel%d.png" % [prefix, index]
		if image != null and image.save_png(path) == OK:
			_captures.append(path)
	var window := tree.root.get_texture().get_image()
	if window != null and window.save_png(prefix + "_window.png") == OK:
		_captures.append(prefix + "_window.png")


## Godot's overdraw debug view, where the renderer supports it, drawn for a few
## frames on every panel. The red channel statistics are an uncalibrated
## indicator: higher means more layered fragments, not a fragment count.
func _probe_overdraw() -> void:
	var viewports := _viewports()
	for viewport in viewports:
		viewport.debug_draw = Viewport.DEBUG_DRAW_OVERDRAW
	for _frame in range(OVERDRAW_FRAMES):
		await tree.process_frame
	if not await _await_drawn_frame():
		for viewport in viewports:
			viewport.debug_draw = Viewport.DEBUG_DRAW_DISABLED
		error = "the window stopped drawing during the overdraw probe"
		return
	var per_view: Array = []
	for index in viewports.size():
		var image := viewports[index].get_texture().get_image()
		if image == null:
			per_view.append({})
			continue
		if not capture_dir.is_empty():
			var path := "%s/%s_overdraw_%dv_t%d_panel%d.png" % [capture_dir, course_id.trim_prefix("course."), players, race._ticks_advanced, index]
			if image.save_png(path) == OK:
				_captures.append(path)
		per_view.append(_image_channel_stats(image))
	for viewport in viewports:
		viewport.debug_draw = Viewport.DEBUG_DRAW_DISABLED
	_overdraw = {"mode": "DEBUG_DRAW_OVERDRAW", "per_view": per_view,
		"note": "red channel (0-255) of the overdraw debug view, sampled every 4th pixel; uncalibrated indicator"}


static func _image_channel_stats(image: Image) -> Dictionary:
	var histogram: Array[int] = []
	histogram.resize(256)
	histogram.fill(0)
	var total := 0
	var count := 0
	for y in range(0, image.get_height(), 4):
		for x in range(0, image.get_width(), 4):
			var value := clampi(int(round(image.get_pixel(x, y).r * 255.0)), 0, 255)
			histogram[value] += 1
			total += value
			count += 1
	var p95 := 0
	var seen := 0
	for value in range(256):
		seen += histogram[value]
		if seen >= int(ceil(0.95 * count)):
			p95 = value
			break
	var distinct := 0
	var levels: Array = []
	for value in range(256):
		if histogram[value] > 0:
			distinct += 1
			levels.append([histogram[value], value])
	# The most frequent levels show the step one more layer adds. Edge
	# pixels and the output transform blur it, so no layer count is derived.
	levels.sort_custom(func(a: Array, b: Array) -> bool: return a[0] > b[0])
	var common: Array = []
	for entry: Array in levels.slice(0, 6):
		common.append(entry[1])
	common.sort()
	var mean := float(total) / maxf(1.0, count)
	return {"mean_red": snappedf(mean, 0.01), "p95_red": p95, "distinct_levels": distinct, "samples": count,
		"most_common_red_levels": common}


## Scene-wide counts independent of the view, plus the course sun's shadow
## configuration as RaceWorld built it.
func scene_inventory() -> Dictionary:
	var inventory := RaceWorldBudgetInventory.measure(race)
	inventory["sun_shadow_enabled"] = shadows_enabled
	inventory["sun_shadow_mode"] = _sun.directional_shadow_mode
	inventory["directional_shadow_atlas_size"] = int(ProjectSettings.get_setting("rendering/lights_and_shadows/directional_shadow/size"))
	return inventory


func result() -> Dictionary:
	var base := {
		"schema": SCHEMA, "course_id": course_id, "players": players, "case": layout,
		"mode": "scene" if mode == Mode.SCENE else "lap",
		"real_renderer": DisplayServer.get_name() != "headless",
		"m3_5_acceptance": false, "reference_hardware": false,
	}
	if not error.is_empty() or race == null:
		base["pass"] = false
		base["diagnostic"] = error
		return base
	var blocks := {}
	var block_names: Array[String] = []
	block_names.assign(["lap"] if mode == Mode.LAP else ["shadows_on", "shadows_off"])
	if not _unpaired.is_empty():
		_add_sample(_block_stats(str(_unpaired["state"]["block"])), _sample(_unpaired, {}))
		_unpaired = {}
	for block in block_names:
		var summary := _summarize(block)
		if not summary.is_empty():
			blocks[block] = summary
	var primary: Dictionary = blocks.get("lap", blocks.get("shadows_on", blocks.get("shadows_off", {})))
	var seats := _seat_completion()
	var diagnostic := _incomplete_reason(primary, seats)
	base.merge({
		"pass": diagnostic.is_empty(),
		"diagnostic": diagnostic,
		"renderer": {
			"method": RenderingServer.get_current_rendering_method(),
			"driver": RenderingServer.get_current_rendering_driver_name(),
			"adapter": RenderingServer.get_video_adapter_name(),
			"vendor": RenderingServer.get_video_adapter_vendor(),
			"api": RenderingServer.get_video_adapter_api_version(),
			"vsync_mode": DisplayServer.window_get_vsync_mode(),
			"max_fps": Engine.max_fps,
			"window_size": [DisplayServer.window_get_size().x, DisplayServer.window_get_size().y],
			"panel_sizes": _panel_sizes(),
			"msaa_3d": int(_viewports()[0].msaa_3d),
			"scale_3d": _viewports()[0].scaling_3d_scale,
		},
		"host": {
			"os": OS.get_name(), "os_version": OS.get_version(), "processor": OS.get_processor_name(),
			"processor_count": OS.get_processor_count(), "engine": Engine.get_version_info()["string"],
			"hardware": OS.get_environment("ROADSTORM_HARDWARE"),
		},
		"settings": {
			"run": run_settings(),
			"ticks_per_frame": ticks_per_frame, "max_ticks": max_ticks, "scene_tick": scene_tick,
			"scene_frames": scene_frames, "shadows_enabled": shadows_enabled, "shadow_pairs": shadow_pairs,
			"shadow_splits_override": shadow_splits,
			"warmup_frames": WARMUP_FRAMES, "camera_modes": camera_modes, "autopilot": autopilot.snapshot(),
			"backend": "kinematic" if race.backend_mode == RaceWorld.BackendMode.KINEMATIC else "jolt",
			"cosmetic_debris_enabled": race.cosmetic_damage_development_enabled,
			"audio_driver": _command_line_value("--audio-driver"),
		},
		"load": {"ready_ms": _load.get("ready_ms", -1.0), "first_frame_ms": _load.get("first_frame_ms", -1.0)},
		"memory": {"rss_samples": _rss, "peaks": {
			"static_memory_bytes": _peaks["static_memory"], "video_memory_bytes": _peaks["video_memory"],
			"texture_memory_bytes": _peaks["texture_memory"], "buffer_memory_bytes": _peaks["buffer_memory"],
			"node_count": _peaks["node_count"]}},
		"audio": {"max_active_voices": _peaks["audio_active_voices"], "max_live_streams": _peaks["audio_live_streams"],
			"max_players_playing": _peaks["audio_players_playing"], "voice_budget": AudioDirector.GLOBAL_VOICE_BUDGET,
			"vehicle_budget": AudioDirector.AUDIO_VOICE_BUDGET},
		"race": {"ticks": race._ticks_advanced, "finished_reason": _finished_reason, "seats": seats,
			"focus_resume_ticks": _focus_resume_ticks, "window_reclaims": _window_reclaims, "spectacle_events": _spectacle_events(),
			"course_scene_digest": race._course_scene_digest, "course_source_sha256": race._course_source_sha256},
		"gpu_time_available": _gpu_time_available,
		"maxima": primary.get("maxima", {}), "worst": primary.get("worst", {}),
		"frame_time_ms": primary.get("frame_time_ms", {}),
		"blocks": blocks, "scene_state": _scene_state, "overdraw": _overdraw,
		"captures": _captures, "inventory": scene_inventory(),
	})
	return base


## Each seat's lap and status at the end of the run, in slot order.
func _seat_completion() -> Array:
	var seats: Array = []
	for slot: int in race._participant_for_slot:
		var id := str(race._participant_for_slot[slot])
		var participant: RaceSimulation.RaceState.RaceParticipant = race.simulation.state.participant(id)
		if participant == null:
			seats.append({"slot": slot, "participant_id": id, "lap": -1, "status": "NOT_IN_RACE", "progress_m": 0.0,
				"completed_lap": false})
			continue
		seats.append({"slot": slot, "participant_id": id, "lap": participant.lap_index,
			"status": RaceSimulation.RaceState.ParticipantStatus.keys()[participant.status],
			"progress_m": snappedf(participant.progress_m, 0.1), "completed_lap": participant.lap_index >= 1})
	return seats


## Why the run cannot stand as a measurement, or "" when it can. A lap run
## needs exactly the layout's seats, must end because every one of them drove
## its lap (not at max_ticks, at the race's end or with a seat out of the
## race) and keep every sample but the first and last paired; a scene run
## needs samples and, like a lap run, exactly the layout's seats.
func _incomplete_reason(p_primary: Dictionary, p_seats: Array) -> String:
	if p_primary.is_empty() or int(p_primary["samples"]) == 0:
		return "no samples were recorded"
	var seat_error := _seat_set_error()
	if mode == Mode.SCENE:
		return seat_error
	var reasons: Array[String] = []
	if not seat_error.is_empty():
		reasons.append(seat_error)
	if p_seats.size() != players:
		reasons.append("%d seats reported, the %s layout has %d" % [p_seats.size(), layout, players])
	if _finished_reason != "every_seat_lapped":
		reasons.append("the lap ended by %s at tick %d" % [_finished_reason if not _finished_reason.is_empty() else "an interruption", race._ticks_advanced])
	for seat: Dictionary in p_seats:
		if not bool(seat["completed_lap"]):
			reasons.append("seat %d did not complete its lap (lap %d, %s, %.1f m)" % [int(seat["slot"]), int(seat["lap"]), str(seat["status"]), float(seat["progress_m"])])
	var unpaired := int(p_primary["samples"]) - int(p_primary["paired_samples"])
	if shadow_pairs and unpaired > MAX_UNPAIRED_SAMPLES:
		reasons.append("%d samples have no shadowless partner (at most %d allowed)" % [unpaired, MAX_UNPAIRED_SAMPLES])
	return "; ".join(reasons)


func _summarize(p_block: String) -> Dictionary:
	if not _stats.has(p_block) or int(_stats[p_block]["samples"]) == 0:
		return {}
	var stats: Dictionary = _stats[p_block]
	var maxima := {}
	for metric in METRICS:
		maxima[metric] = int(stats["worst"][metric][metric])
	var timed: Array[float] = []
	timed.assign(stats["timed"])
	var cpu_summary: Array = []
	for raw: Array in stats["view_cpu"]:
		var values: Array[float] = []
		values.assign(raw)
		cpu_summary.append({"p50": _percentile(values, 0.5), "p95": _percentile(values, 0.95)})
	return {
		"samples": stats["samples"], "paired_samples": stats["paired"],
		"maxima": maxima, "worst": stats["worst"],
		"frame_time_ms": {"frames": timed.size(), "p50": _percentile(timed, 0.5), "p95": _percentile(timed, 0.95),
			"p99": _percentile(timed, 0.99), "max": timed.max() if not timed.is_empty() else 0.0, "mean": _mean(timed)},
		"per_view_render_cpu_ms": cpu_summary,
	}


## Spectacle timeline events by spectacle and kind, so a lap shows which set
## pieces actually ran while it was measured.
func _spectacle_events() -> Dictionary:
	var counts := {}
	if race._spectacle_state == null:
		return counts
	for event: Dictionary in race._spectacle_state.timeline():
		var key := "%s:%s" % [str(event.get("spectacle_id", "")), str(event.get("event", ""))]
		counts[key] = int(counts.get(key, 0)) + 1
	return counts


static func _command_line_value(p_flag: String) -> String:
	var arguments := OS.get_cmdline_args()
	var index := arguments.find(p_flag)
	return arguments[index + 1] if index >= 0 and index + 1 < arguments.size() else ""


func _panel_sizes() -> Array:
	var sizes: Array = []
	for viewport in _viewports():
		sizes.append([viewport.size.x, viewport.size.y])
	return sizes


static func _percentile(values: Array[float], fraction: float) -> float:
	if values.is_empty():
		return 0.0
	var sorted := values.duplicate()
	sorted.sort()
	return float(sorted[maxi(0, ceili(float(sorted.size()) * fraction) - 1)])


static func _mean(values: Array[float]) -> float:
	if values.is_empty():
		return 0.0
	var total := 0.0
	for value in values:
		total += value
	return total / float(values.size())
