class_name CoastRun
extends RaceWorld
## Coast Run: one long drive against the clock through traffic, across five
## levels of stages. Every stage but the last ends at a fork, and the branch
## you take decides the next stage (the map is a pyramid, see
## StageGenerator). Each checkpoint adds time for the stage ahead.
##
## Only the stage being driven, the one before it and the two branches ahead
## exist at any time. Branches are generated on worker threads as soon as a
## stage begins and uploaded to the renderer a few chunks per frame.

const START_SPOT := 40.0
## Terrain and ground reference height shared by every stage (sea level), so
## neighbouring stages meet the same horizon.
const RUN_BASE := 0.0
## Reference pace for the time each stage grants, m/s by level. The
## switchbacks and loose surfaces bring the normal autopilot down to
## about 54 m/s. Allow room for traffic and the standing start.
const PACE := [46.0, 49.0, 50.0, 51.0, 52.0]
## Pace multiplier by difficulty (easy, normal, hard).
const DIFFICULTY_PACE := [0.88, 1.0, 1.06]
## Extra seconds on the first stage for the standing start.
const LAUNCH_ALLOWANCE := 4.0
enum PassState { IDLE, APPROACH, ALONGSIDE, DONE }

const PASS_BONUS := 1.0
const TRAFFIC_COUNT := 11
const TRAFFIC_LANES := [-5.6, -1.9, 1.9, 5.6]
const TRAFFIC_BEHIND := 140.0
const TRAFFIC_CLEARANCE := 32.0
## No new traffic in the fork flare: vehicles appear in plain lanes only.
const NO_TRAFFIC_BEFORE_END := 650.0
const KEEP_PREVIOUS := 450.0
const LIGHT_BLEND_TIME := 6.0
const CHUNKS_PER_FRAME := 6
const FINISH_DECEL := 9.0
const TIME_UP_DECEL := 5.0
## A car that reaches the blunt front of a fork divider with more than this
## much of its width (metres) in line with it stops against it; less and it
## glances off to the side.
const NOSE_CLIP := 0.5

class Stage:
	extends RefCounted
	var level := 0
	var index := 0
	var side := 0
	var def: Dictionary
	var path: RoadPath
	var theme: Dictionary
	var builder: TrackBuilder
	## Racing line for the autopilot (tests and attract use).
	var line: RacingLine
	var start: Transform3D
	var root: Node3D
	var ground: Node3D
	var built := false
	## Run distance at the start of this stage.
	var offset := 0.0

	func drive_length() -> float:
		var g: float = def.goal_s
		return g if g > 0.0 else path.length

class Vehicle:
	extends RefCounted
	var body: CarBody
	var node: CarNode
	var driver: TrafficDriver
	## Stage the vehicle drives on; null while parked off-screen.
	var stage: Stage
	var pass_state := PassState.IDLE

signal checkpoint_reached(extension: float)

var stage: Stage
var previous: Stage
## The road not taken at the last fork, kept in view (with its traffic) until
## the player is KEEP_PREVIOUS metres into the chosen one.
var passed: Stage
## The two stages ahead, [left, right]; empty on the last level.
var branches: Array[Stage] = []
## [level, index] of every stage driven, in order.
var route: Array = []
## Run time at each checkpoint and at the goal.
var splits: Array[float] = []
var pass_cue_time := 0.0
var time_left := 0.0
var reached_goal := false
var time_up := false
var new_record := false
var traffic: Array[Vehicle] = []
## Autopilot only: the side to take at each fork, "L" or "R" per level.
var autopilot_route := ""

var _blend_from: Dictionary
var _blend_t := 1.0
var _rng := RandomNumberGenerator.new()
var _finish_driver: TrafficDriver
## Run distance when the player finished (see distance()).
var _finish_distance := 0.0
var _finish_decel := FINISH_DECEL
## Worker task that lays out and generates both branches.
var _branch_task := -1


func _ready() -> void:
	session = Game.session.duplicate()
	session.mode = "coast"
	laps = 1
	_rng.seed = 4242
	# The run sets off westward from the origin.
	var start := Transform3D(Basis(Vector3.UP, PI * 0.5), Vector3(0.0, 10.0, 0.0))
	stage = _make_stage(0, 0, 0, start)
	_layout(stage)
	_generate(stage, [])
	_upload_now(stage)
	if stage.ground != null:
		stage.ground.visible = true
	route.push_back([0, 0])
	path = stage.path
	_show = stage.root.get_node("Show")
	theme = stage.theme
	track_def = {"id": "coast", "name": "Coast Run", "theme": "coast"}
	WorldLook.apply(theme)
	var we := WorldEnvironment.new()
	we.environment = WorldLook.make_environment(theme)
	add_child(we)
	_sky_mat = we.environment.sky.sky_material as ShaderMaterial
	_blend_from = WorldLook.mix_themes(theme, theme, 0.0)
	_spawn_player()
	camera = ChaseCamera.new()
	camera.view = int(Game.settings.get("camera", 0))
	add_child(camera)
	camera.make_current()
	audio = RaceAudio.new()
	audio.world = self
	add_child(audio)
	effects = RaceEffects.new()
	effects.world = self
	add_child(effects)
	hud = RaceHud.new()
	hud.world = self
	add_child(hud)
	_menu = RaceMenu.new()
	_menu.world = self
	add_child(_menu)
	_spawn_traffic()
	time_left = _stage_time(stage) + LAUNCH_ALLOWANCE
	_request_branches()
	if autopilot or session.get("skip_intro", false):
		_set_phase(Phase.COUNTDOWN)
	else:
		_set_phase(Phase.INTRO)
	player.node.snap()


# --- Stages --------------------------------------------------------------------

func _make_stage(level: int, index: int, side: int, start: Transform3D) -> Stage:
	var st := Stage.new()
	st.level = level
	st.index = index
	st.side = side
	st.start = start
	st.theme = StageGenerator.stage_theme(level, index)
	return st


func _layout(st: Stage) -> void:
	st.def = StageGenerator.make(st.level, st.index, st.side, st.start)
	st.path = StageGenerator.make_path(st.def, st.start)


## Worker thread: lays out both branches, then builds each one with the
## stage before it and its sibling as obstacles for terrain and scenery.
func _build_branches(pair: Array, parent_path: RoadPath) -> void:
	for st: Stage in pair:
		_layout(st)
	for k in 2:
		_generate(pair[k], [parent_path, (pair[1 - k] as Stage).path])


## Builds a stage's geometry (and, for the autopilot, its racing line).
## Runs on a worker thread for branches: it only touches `st`.
func _generate(st: Stage, obstacles: Array) -> void:
	var b := TrackBuilder.new()
	b.generate(st.path, st.theme, {
		"seed": 7000 + st.level * 31 + st.index * 7,
		"landmarks": st.def.landmarks,
		"obstacles": obstacles,
		"start_line": false,
		"base_level": RUN_BASE,
	})
	st.builder = b
	if autopilot:
		st.line = RacingLine.new()
		st.line.build(st.path, 2.4, 19.0, 12.5, 90.0)


func _request_branches() -> void:
	branches.clear()
	if StageGenerator.is_final(stage.level):
		return
	var end := stage.path.end_transform()
	for side in [-1, 1]:
		var idx: int = stage.index + (0 if side < 0 else 1)
		branches.push_back(_make_stage(stage.level + 1, idx, side, StageGenerator.branch_start(end, side)))
	_branch_task = WorkerThreadPool.add_task(_build_branches.bind(branches.duplicate(), stage.path), false, "Coast Run branches")


func _wait_for_branches() -> void:
	if _branch_task >= 0:
		WorkerThreadPool.wait_for_task_completion(_branch_task)
		_branch_task = -1


## Finishes generation (waiting if needed) and uploads whatever is left.
func _upload_now(st: Stage) -> void:
	_wait_for_branches()
	if st.root == null:
		st.root = st.builder.begin_instantiate()
		add_child(st.root)
	while not st.built:
		_upload_some(st, 64)


func _upload_some(st: Stage, count: int) -> void:
	st.built = st.builder.instantiate_next(st.root, count)
	if st.built:
		st.ground = st.root.get_node_or_null("Ground")
		if st.ground != null:
			st.ground.visible = false
		st.builder = null


func _poll_branches() -> void:
	if _branch_task >= 0:
		if not WorkerThreadPool.is_task_completed(_branch_task):
			return
		_wait_for_branches()
	for st in branches:
		if st.built:
			continue
		if st.root == null:
			st.root = st.builder.begin_instantiate()
			add_child(st.root)
		_upload_some(st, CHUNKS_PER_FRAME)


func _drop_stage(st: Stage) -> void:
	if st == null:
		return
	if st.root != null:
		st.root.queue_free()
		st.root = null
	for v in traffic:
		if v.stage == st:
			_park(v)


func _stage_time(st: Stage) -> float:
	var dist := st.drive_length()
	if st.level == 0:
		dist -= START_SPOT
	var k: float = DIFFICULTY_PACE[clampi(int(session.get("difficulty", 1)), 0, 2)]
	return dist / (float(PACE[st.level]) * k)


func _enter_branch(side: int) -> void:
	_switch_to_branch(side)
	route.push_back([stage.level, stage.index])
	splits.push_back(race_time)
	if player.ai != null and stage.line != null:
		player.ai = AIDriver.new(stage.line, player.ai.skill, 0.0, 0.0)
	var ext := _stage_time(stage)
	time_left += ext
	checkpoint_reached.emit(ext)
	if hud != null:
		hud.flash_message("CHECKPOINT", 2.6, UiKit.SIGNAL, "TIME +%.1f" % ext)
	_request_branches()


## Moves the player (and the scene's idea of "current") onto the branch on
## `side`. The checkpoint, clock and route are the caller's business.
func _switch_to_branch(side: int) -> void:
	var next: Stage = branches[0 if side < 0 else 1]
	var other: Stage = branches[1 if side < 0 else 0]
	_upload_now(next)
	_drop_stage(previous)
	_drop_stage(passed)
	passed = other if other.built else null
	if passed == null:
		_drop_stage(other)
	branches.clear()
	_blend_from = _current_look()
	_blend_t = 0.0
	if stage.ground != null:
		stage.ground.visible = false
	next.offset = stage.offset + stage.path.length
	previous = stage
	stage = next
	path = stage.path
	_show = stage.root.get_node("Show")
	theme = stage.theme
	if stage.ground != null:
		stage.ground.visible = true
	var b := player.body
	b.road_index = path.project(b.pos, 0, b.hit)
	player.node.lights_on = theme.get("night", false)


func _current_look() -> Dictionary:
	if _blend_t >= 1.0:
		return WorldLook.mix_themes(theme, theme, 0.0)
	return WorldLook.mix_themes(_blend_from, theme, _smooth(_blend_t))


static func _smooth(t: float) -> float:
	return t * t * (3.0 - 2.0 * t)


# --- Player --------------------------------------------------------------------

func _spawn_player() -> void:
	var e := Entrant.new()
	var spec := CarLibrary.get_spec(session.car)
	e.driver = DriverLibrary.index_of(String(session.get("driver", "")))
	var driver := DriverLibrary.get_driver(e.driver)
	e.name = "YOU"
	e.number = int(driver.number)
	e.is_player = true
	var body := CarBody.new()
	body.setup(spec, path.frame_at(START_SPOT, 0.0), path)
	body.manual = bool(session.get("manual", false))
	e.body = body
	var node := CarNode.new()
	add_child(node)
	node.setup(body, driver.livery, e.number, DriverLibrary.helmet(e.driver))
	node.lights_on = theme.get("night", false)
	e.node = node
	if autopilot:
		e.ai = AIDriver.new(stage.line, 0.97, 0.0, 0.0)
		body.brake_drift = false
	entrants.push_back(e)
	player = e


func step_simulation() -> void:
	super.step_simulation()
	_traffic_tick(TICK)
	# The line comes first: reaching a fork or the goal on the tick the clock
	# runs out counts.
	if phase == Phase.RACING:
		player.body.earn_boost(TICK, 0.0)
		_check_stage_end()
	if phase == Phase.RACING:
		_clock_tick(TICK)
	elif time_up:
		_roll_on()
	if previous != null and player.body.hit.s > KEEP_PREVIOUS:
		_drop_stage(previous)
		previous = null
	if passed != null and player.body.hit.s > KEEP_PREVIOUS:
		_drop_stage(passed)
		passed = null
	for v in traffic:
		if v.stage != null:
			v.node.capture()


func _drive_tick(dt: float) -> void:
	var b := player.body
	var c: CarBody.Controls
	if phase == Phase.FINISHED:
		c = _finish_controls(dt)
	elif player.ai != null:
		_steer_autopilot_to_fork()
		c = player.ai.think(b, _bodies_on(stage), dt)
	else:
		InputSetup.read_controls(_controls)
		c = _controls
		if _bog > 0.0:
			_bog -= dt
			c.throttle *= 0.45
	b.step(dt, c, path, 0.0, weather.cover)
	_break_panels(b)
	# The road starts here: no reversing back into the previous stage.
	if b.hit.s < 1.0 and b.vel.dot(b.hit.fwd) < 0.0:
		b.vel -= b.hit.fwd * b.vel.dot(b.hit.fwd)
	_nose_contact(b, stage)
	if b.impact > 4.0:
		camera.add_shake(clampf(b.impact / 20.0, 0.1, 0.8))
	_update_progress(player)


## The divider up the middle of the fork flare (StageGenerator.NOSE_LENGTH)
## of `st`, the stage `b` is on: the car glances off its sides, or stops when
## it runs square into its blunt front.
static func _nose_contact(b: CarBody, st: Stage) -> void:
	if StageGenerator.is_final(st.level):
		return
	var into := b.hit.s - (st.path.length - StageGenerator.NOSE_LENGTH)
	if into < -b.spec.length * 0.5:
		return
	var overlap := b.spec.width * 0.5 + StageGenerator.nose_half_width(into) - absf(b.hit.lat)
	if overlap <= 0.0:
		return
	var fwd := Vector3(b.hit.fwd.x, 0.0, b.hit.fwd.z).normalized()
	if into < 0.0 and overlap > NOSE_CLIP:
		b.barrier_contact(fwd, into + b.spec.length * 0.5, Vector3.ZERO)
		return
	var side := 1.0 if b.hit.lat >= 0.0 else -1.0
	b.barrier_contact(-b.hit.right_h * side, overlap, fwd)


func _steer_autopilot_to_fork() -> void:
	if StageGenerator.is_final(stage.level) or autopilot_route.length() <= stage.level:
		return
	var want := -9.0 if autopilot_route[stage.level] == "L" else 9.0
	player.ai.lane_bias = want if to_stage_end() < 420.0 else 0.0


func _finish_controls(dt: float) -> CarBody.Controls:
	var b := player.body
	if _finish_driver == null:
		var lane := clampf(b.hit.lat, TRAFFIC_LANES[0], TRAFFIC_LANES[3])
		if not StageGenerator.is_final(stage.level):
			# Coast past the fork divider, not into its front.
			var side := 1.0 if lane >= 0.0 else -1.0
			lane = side * maxf(absf(lane), TRAFFIC_LANES[2])
		_finish_driver = TrafficDriver.new(path, lane, maxf(b.forward_speed, 0.0))
	_finish_driver.path = path
	_finish_driver.cruise = maxf(_finish_driver.cruise - _finish_decel * dt, 0.0)
	# Always stop before the road runs out. A fork is not the end of the road:
	# the car rolls on into the branch (_roll_on).
	if StageGenerator.is_final(stage.level):
		var room := maxf(path.length - b.hit.s - 8.0, 0.0)
		_finish_driver.cruise = minf(_finish_driver.cruise, sqrt(2.0 * 10.0 * room))
	var c := _finish_driver.think(b, [])
	c.hold_stop = _finish_driver.cruise == 0.0
	c.throttle = minf(c.throttle, 0.4)
	return c


func _update_progress(e: Entrant) -> void:
	e.progress = stage.offset + e.body.hit.s
	var along := e.body.vel.dot(e.body.hit.fwd)
	if along < -4.0 and e.body.forward().dot(e.body.hit.fwd) < -0.3:
		e.wrong_way += TICK
	else:
		e.wrong_way = maxf(e.wrong_way - TICK * 2.0, 0.0)


func _check_stage_end() -> void:
	var b := player.body
	if StageGenerator.is_final(stage.level):
		if b.hit.s >= float(stage.def.goal_s):
			_reach_goal()
		return
	if b.hit.s >= stage.path.length - 0.6:
		_enter_branch(-1 if b.hit.lat < 0.0 else 1)


## After TIME UP the car coasts to a stop; if it reaches a fork first it
## rolls on into the branch on its side instead of sliding off the end of
## the road. No checkpoint, time or route entry.
func _roll_on() -> void:
	var b := player.body
	if StageGenerator.is_final(stage.level) or branches.size() != 2:
		return
	if b.hit.s < stage.path.length - 0.6:
		return
	_switch_to_branch(-1 if b.hit.lat < 0.0 else 1)
	_finish_driver = null


func _clock_tick(dt: float) -> void:
	time_left -= dt
	if time_left > 0.0:
		return
	time_left = 0.0
	time_up = true
	_finish_distance = distance()
	_finish_decel = TIME_UP_DECEL
	player.finished = true
	player.finish_time = race_time
	_set_phase(Phase.FINISHED)
	if hud != null:
		hud.flash_message("TIME UP", 3.0, UiKit.KERB)
	player_finished.emit(0)


func _reach_goal() -> void:
	reached_goal = true
	_finish_distance = distance()
	splits.push_back(race_time)
	player.finished = true
	player.finish_time = race_time
	if not autopilot:
		new_record = Game.submit_time("coast2|%d|%s" % [stage.index, player.body.spec.id], race_time)
	_set_phase(Phase.FINISHED)
	if hud != null:
		hud.flash_message("GOAL!", 3.0, UiKit.SIGNAL, UiKit.format_time(race_time))
	player_finished.emit(1)


## Run distance covered so far, metres.
## Frozen at the finish: the roll-on after TIME UP or the goal is not
## distance driven.
func distance() -> float:
	if player.finished:
		return _finish_distance
	return player.progress - START_SPOT


## Metres to the end of the current stage (the fork or the goal).
func to_stage_end() -> float:
	return stage.drive_length() - player.body.hit.s


# --- Traffic -------------------------------------------------------------------

func _spawn_traffic() -> void:
	var kinds := CarLibrary.traffic_ids()
	for i in TRAFFIC_COUNT:
		var spec := CarLibrary.get_spec(kinds[i % kinds.size()])
		var v := Vehicle.new()
		v.body = CarBody.new()
		v.body.setup(spec, path.frame_at(0.0, 0.0), path)
		v.body.brake_drift = false
		v.node = CarNode.new()
		add_child(v.node)
		v.node.setup(v.body, spec.liveries[(i * 5 + 1) % spec.liveries.size()], 0)
		v.driver = TrafficDriver.new(path, 0.0, 20.0)
		traffic.push_back(v)
		audio.add_vehicle_voice(v.body, v.node, -13.0)
		_park(v)
	# Opening traffic, spread out along the first stretch of road.
	var s := START_SPOT + 150.0
	for v in traffic:
		if s > stage.path.length - NO_TRAFFIC_BEFORE_END:
			break
		_place(v, stage, s)
		s += _rng.randf_range(70.0, 150.0)


func _park(v: Vehicle) -> void:
	v.stage = null
	v.node.visible = false
	v.body.vel = Vector3.ZERO


func _place(v: Vehicle, st: Stage, s: float) -> void:
	v.pass_state = PassState.IDLE
	var lane: float = TRAFFIC_LANES[_rng.randi() % TRAFFIC_LANES.size()]
	var spec := v.body.spec
	var cruise := spec.top_speed * _rng.randf_range(0.52, 0.7)
	v.body.setup(spec, st.path.frame_at(s, lane), st.path)
	v.body.vel = v.body.forward() * cruise
	v.driver.path = st.path
	v.driver.lane = lane
	v.driver.cruise = cruise
	v.stage = st
	v.node.lights_on = st.theme.get("night", false)
	v.node.visible = true
	v.node.snap()


func _traffic_tick(dt: float) -> void:
	var bodies: Array = [player.body]
	for v in traffic:
		if v.stage != null:
			bodies.push_back(v.body)
	for v in traffic:
		if v.stage == null:
			continue
		v.body.step(dt, v.driver.think(v.body, bodies), v.stage.path, 0.0, weather.cover)
		_nose_contact(v.body, v.stage)
		if v.body.hit.s >= v.stage.path.length - 1.0:
			_carry_on(v)
	for i in traffic.size():
		var a := traffic[i]
		if a.stage == null:
			continue
		var hit := player.body.collide(a.body)
		if hit > 2.0 and phase != Phase.INTRO:
			camera.add_shake(clampf(hit / 18.0, 0.1, 0.6))
			audio.bump(hit)
		for j in range(i + 1, traffic.size()):
			if traffic[j].stage != null:
				a.body.collide(traffic[j].body)
	if phase == Phase.RACING:
		pass_cue_time = maxf(pass_cue_time - dt, 0.0)
		for v in traffic:
			_check_close_pass(v)
	_recycle_traffic()


func _check_close_pass(v: Vehicle) -> void:
	if v.pass_state == PassState.DONE:
		return
	var b := player.body
	var other := v.body
	if v.stage != stage or b.vehicle_contact or b.scraping > 0.0 or not b.grounded \
			or absf(b.hit.lat) > b.hit.half_width or b.vel.dot(b.hit.fwd) < 25.0 \
			or other.vel.dot(other.hit.fwd) < 5.0:
		v.pass_state = PassState.IDLE
		return
	var gap := other.hit.s - b.hit.s
	var length := (b.spec.length + other.spec.length) * 0.5
	if gap > length:
		v.pass_state = PassState.APPROACH
	elif absf(gap) < length and v.pass_state == PassState.APPROACH:
		var clearance := absf(b.hit.lat - other.hit.lat) - (b.spec.width + other.spec.width) * 0.5
		if clearance >= 0.0 and clearance <= 1.4:
			v.pass_state = PassState.ALONGSIDE
	elif gap < -length:
		if v.pass_state == PassState.ALONGSIDE:
			time_left += PASS_BONUS
			b.boost = minf(b.boost + 0.28, 1.0)
			pass_cue_time = 1.2
		v.pass_state = PassState.DONE


## A vehicle reached the end of its stage: it continues onto the branch on
## its side if that branch is ready, otherwise it leaves the road.
func _carry_on(v: Vehicle) -> void:
	var next: Stage = null
	var b := v.body
	if v.stage == previous:
		next = stage
	elif v.stage == stage and branches.size() == 2:
		next = branches[0 if b.hit.lat < 0.0 else 1]
	if next == null or not next.built:
		_park(v)
		return
	var hint := next.path.project(b.pos, 0, b.hit)
	if absf(b.hit.lat) > b.hit.half_width:
		_park(v)
		return
	b.road_index = hint
	v.stage = next
	v.pass_state = PassState.IDLE
	v.driver.path = next.path
	v.driver.lane = _nearest_lane(b.hit.lat)


static func _nearest_lane(lat: float) -> float:
	var best: float = TRAFFIC_LANES[0]
	for l: float in TRAFFIC_LANES:
		if absf(l - lat) < absf(best - lat):
			best = l
	return best


func _recycle_traffic() -> void:
	var ps := player.body.hit.s
	var fog_far: float = theme.light.fog_far
	var spawned := false
	for v in traffic:
		if v.stage == stage and v.body.hit.s < ps - TRAFFIC_BEHIND:
			_park(v)
		elif v.stage == previous and v.stage != null and player.body.hit.s > 200.0:
			_park(v)
		if v.stage != null or spawned or phase == Phase.FINISHED:
			continue
		# Bring a parked vehicle back far ahead, hidden by the haze.
		var s := ps + _rng.randf_range(fog_far * 0.7, fog_far * 0.9)
		if s > stage.path.length - NO_TRAFFIC_BEFORE_END:
			continue
		if _clear_at(stage.path.point_at(s, 0.0)):
			_place(v, stage, s)
		spawned = true


func _clear_at(p: Vector3) -> bool:
	for v in traffic:
		if v.stage != null and v.body.pos.distance_squared_to(p) < TRAFFIC_CLEARANCE * TRAFFIC_CLEARANCE:
			return false
	return true


func _bodies_on(st: Stage) -> Array:
	var out: Array = [player.body]
	for v in traffic:
		if v.stage == st:
			out.push_back(v.body)
	return out


# --- Frame ---------------------------------------------------------------------

func _process(delta: float) -> void:
	super._process(delta)
	var alpha := Engine.get_physics_interpolation_fraction()
	for v in traffic:
		if v.stage != null:
			v.node.render(alpha)
	_poll_branches()
	if _blend_t < 1.0:
		_blend_t = minf(_blend_t + delta / LIGHT_BLEND_TIME, 1.0)
		var look := WorldLook.mix_themes(_blend_from, theme, _smooth(_blend_t))
		WorldLook.apply(look)
		WorldLook.apply_sky(_sky_mat, look)


func _intro_camera(_delta: float) -> void:
	# Swing in from ahead of the car and settle behind it.
	var t := _smooth(clampf(phase_time / INTRO_TIME, 0.0, 1.0))
	var s := lerpf(START_SPOT + 60.0, START_SPOT - 9.0, t)
	var eye := path.point_at(s, lerpf(-10.0, 0.0, t), lerpf(6.0, 3.0, t))
	var look := player.body.pos + Vector3(0.0, 1.0, 0.0)
	camera.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
	camera.reset()


func restart() -> void:
	Game.goto("coast")


func _exit_tree() -> void:
	_wait_for_branches()
