class_name RaceWorld
extends Node3D
## A circuit race: builds the track and the field, runs the fixed-tick
## simulation, tracks laps and positions, and drives the camera and HUD.

enum Phase { INTRO, COUNTDOWN, RACING, FINISHED }

const TICK := 1.0 / 60.0
const DRAFT_RANGE := 36.0
const DRAFT_WIDTH := 2.6
const INTRO_TIME := 2.6
const COUNTDOWN_TIME := 3.0
const RIVAL_NAMES := ["BLAZE", "KATO", "ROOK", "VEGA", "NITRO", "SABLE", "DASH", "JINX", "ACE", "MOJO", "ZEKE"]

class Entrant:
	extends RefCounted
	var name := ""
	var body: CarBody
	var node: CarNode
	var ai: AIDriver
	var is_player := false
	var controls := CarBody.Controls.new()
	var local_input: LocalInput
	var throttle_since := -1.0
	var bog := 0.0
	var camera: ChaseCamera
	var hud: RaceHud
	var lap := -1
	## Highest lap reached. Backing over the line and crossing it again
	## restores `lap` without completing another one.
	var lap_reached := -1
	var progress := 0.0
	var last_s := 0.0
	var lap_start := 0.0
	var best_lap := 0.0
	var last_lap := 0.0
	var finished := false
	var finish_time := 0.0
	var place := 0
	var wrong_way := 0.0
	var number := 1
	var draft := 0.0

signal phase_changed(phase: int)
signal lap_completed(entrant: Entrant, lap_time: float, best: bool)
signal player_finished(place: int)

var session: Dictionary
var track_def: Dictionary
var theme: Dictionary
var path: RoadPath
var line: RacingLine
var entrants: Array[Entrant] = []
var grid: LocalGrid
var drivers: Array[Entrant] = []
var split: SplitScreen
var _show_lap := -1
var player: Entrant
var camera: ChaseCamera
var hud: RaceHud
var effects: RaceEffects
var _show: CourseShow
var audio: RaceAudio
var phase := Phase.INTRO
var phase_time := 0.0
var race_time := 0.0
var laps := 3
var autopilot := false
## Title-screen mode: no HUD, every car on AI, television camera, no finish.
var attract := false
var finish_order: Array[Entrant] = []
## Simulation ticks since the race started (for tests).
var ticks := 0
## Car-to-car contacts harder than 2 m/s so far (for tests and tuning).
var contacts := 0

var _menu: RaceMenu
var _attract_cam: AttractCamera


func _ready() -> void:
	session = Game.session.duplicate()
	grid = session.get("grid")
	if attract:
		autopilot = true
		session.laps = 99
	laps = int(session.get("laps", 3))
	track_def = TrackLibrary.get_track(session.track)
	theme = Themes.get_theme(track_def.theme)
	path = TrackLibrary.make_path(track_def)
	WorldLook.apply(theme)
	var builder := TrackBuilder.new()
	var course := builder.build(path, theme, {"seed": hash(track_def.id) % 1000, "landmarks": track_def.get("landmarks", [])})
	add_child(course)
	_show = course.get_node("Show")
	var we := WorldEnvironment.new()
	we.environment = WorldLook.make_environment(theme)
	add_child(we)
	line = RacingLine.new()
	line.build(path, 2.4, 19.0, 12.5, 90.0)
	_spawn_field()
	if grid != null:
		split = SplitScreen.new()
		split.world = self
		add_child(split)
	else:
		player.camera = ChaseCamera.new()
		player.camera.view = int(Game.settings.get("camera", 0))
		add_child(player.camera)
		player.camera.make_current()
	camera = player.camera
	audio = RaceAudio.new()
	audio.world = self
	add_child(audio)
	if attract:
		_attract_cam = AttractCamera.new()
		_attract_cam.world = self
		_attract_cam.camera = camera
		_set_phase(Phase.RACING)
		for e in entrants:
			e.node.snap()
		return
	effects = RaceEffects.new()
	effects.world = self
	add_child(effects)
	for e in drivers:
		e.hud = RaceHud.new()
		e.hud.world = self
		e.hud.driver = e
		var host: Node = e.camera.get_viewport() if split != null else self
		host.add_child(e.hud)
	hud = player.hud
	_menu = RaceMenu.new()
	_menu.world = self
	add_child(_menu)
	if grid != null or autopilot or session.get("skip_intro", false):
		_set_phase(Phase.COUNTDOWN)
	else:
		_set_phase(Phase.INTRO)
	for e in entrants:
		e.node.snap()


func _spawn_field() -> void:
	var opponents := int(session.get("opponents", 7))
	var difficulty := int(session.get("difficulty", 1))
	var humans := grid.seats.size() if grid != null else 1
	var total := opponents + humans
	var player_slot := 0 if grid != null else clampi(total - 3, 0, total - 1)
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(track_def.id) + difficulty * 13
	var names := RIVAL_NAMES.duplicate()
	var rival_cars := CarLibrary.ids()
	for slot in total:
		var e := Entrant.new()
		var is_player := slot >= player_slot and slot < player_slot + humans
		var spec: CarSpec
		var livery: Array
		if grid != null and is_player:
			var seat := grid.seats[slot]
			spec = CarLibrary.get_spec(seat.car)
			livery = spec.liveries[seat.livery]
			e.number = slot + 1
			e.name = "P%d" % e.number
			e.local_input = LocalInput.new(seat.device)
		elif is_player:
			spec = CarLibrary.get_spec(session.car)
			livery = spec.liveries[int(session.livery) % spec.liveries.size()]
			e.name = "YOU"
			e.number = 7
		else:
			spec = CarLibrary.get_spec(rival_cars[(slot * 3 + 1) % rival_cars.size()])
			livery = spec.liveries[(slot + 1) % spec.liveries.size()]
			e.name = names[slot % names.size()]
			e.number = [3, 11, 22, 5, 9, 14, 27, 31][slot % 8]
		var row := slot / 2
		var col := slot % 2
		var s := path.length - 14.0 - float(row) * 11.0 - float(col) * 5.5
		var lat := -3.2 if col == 0 else 3.2
		var xf := path.frame_at(s, lat)
		xf.origin = path.point_at(s, lat)
		var body := CarBody.new()
		body.setup(spec, xf, path)
		if is_player:
			body.manual = grid.seats[slot].manual if grid != null else bool(session.get("manual", false))
		e.body = body
		e.is_player = is_player
		e.last_s = path.wrap_s(s)
		e.progress = e.last_s - path.length
		var node := CarNode.new()
		add_child(node)
		node.setup(body, livery, e.number)
		node.lights_on = theme.get("night", false)
		e.node = node
		if not is_player or autopilot:
			var skill := _skill_for(slot, total, difficulty, rng)
			e.ai = AIDriver.new(line, skill, rng.randf_range(-1.2, 1.2), rng.randf() * TAU)
			body.brake_drift = false
		entrants.push_back(e)
		if is_player:
			drivers.append(e)
	player = drivers[0]
	# Grid order until the first racing tick sorts the field by progress.
	_update_places()


func _skill_for(slot: int, total: int, difficulty: int, rng: RandomNumberGenerator) -> float:
	# Cars further up the grid are a little quicker.
	var base: float = [0.86, 0.93, 0.99][clampi(difficulty, 0, 2)]
	var spread := (1.0 - float(slot) / float(maxi(total - 1, 1))) * 0.06
	return base + spread + rng.randf_range(-0.015, 0.015)


func _set_phase(p: int) -> void:
	phase = p
	phase_time = 0.0
	phase_changed.emit(p)


func _unhandled_input(event: InputEvent) -> void:
	if attract:
		return
	if split != null:
		if event is InputEventJoypadButton and grid.index_of(event.device) < 0:
			return
		if event.is_action_pressed("pause"):
			if phase != Phase.FINISHED:
				_menu.open_pause()
		else:
			split.change_view(event)
		return
	if event.is_action_pressed("camera") and not get_tree().paused:
		cycle_view()
	elif event.is_action_pressed("pause") and phase != Phase.FINISHED:
		_menu.open_pause()
	elif phase == Phase.INTRO and (event.is_action_pressed("ui_accept") or event.is_action_pressed("accelerate")):
		_set_phase(Phase.COUNTDOWN)


func _physics_process(_delta: float) -> void:
	step_simulation()


## One fixed simulation tick. Public so tests can run races headless.
func step_simulation() -> void:
	var dt := TICK
	phase_time += dt
	match phase:
		Phase.INTRO:
			if phase_time >= INTRO_TIME:
				_set_phase(Phase.COUNTDOWN)
		Phase.COUNTDOWN:
			_countdown_tick()
			if phase_time >= COUNTDOWN_TIME:
				_start_race()
		Phase.RACING, Phase.FINISHED:
			race_time += dt
			ticks += 1
			_drive_tick(dt)
	for e in entrants:
		e.node.capture()


func _read_driver(e: Entrant) -> CarBody.Controls:
	if e.local_input != null:
		e.local_input.read(e.controls)
	else:
		InputSetup.read_controls(e.controls)
	return e.controls


func _countdown_tick() -> void:
	# Launch timing belongs to each driver, including on a shared keyboard.
	for e in entrants:
		var thr := 0.6 + 0.4 * sin(phase_time * 7.0 + float(e.number))
		if e.is_player:
			thr = _read_driver(e).throttle
			if autopilot:
				thr = 1.0 if phase_time > COUNTDOWN_TIME - 0.6 else 0.0
			if thr <= 0.5:
				e.throttle_since = -1.0
			elif e.throttle_since < 0.0:
				e.throttle_since = phase_time
		e.body.throttle = thr
		e.body.rpm = lerpf(e.body.rpm, lerpf(CarBody.IDLE_RPM, 6500.0, thr), 0.12)


func _start_race() -> void:
	_set_phase(Phase.RACING)
	race_time = 0.0
	for e in entrants:
		e.lap_start = 0.0
		if e.ai != null and not e.is_player:
			e.body.vel += e.body.forward() * randf_range(0.0, 4.0)
		if not e.is_player or e.throttle_since < 0.0:
			continue
		var held := COUNTDOWN_TIME - e.throttle_since
		if held <= 1.0:
			e.body.vel += e.body.forward() * 9.0
			if e.hud != null:
				e.hud.flash_message("GREAT START!", 1.4)
		elif held > 2.2:
			e.bog = 0.9
			if e.hud != null:
				e.hud.flash_message("WHEELSPIN!", 1.0)


func _drive_tick(dt: float) -> void:
	var bodies: Array = []
	for e in entrants:
		bodies.push_back(e.body)
	_update_drafts(dt)
	_update_catch_up()
	for e in entrants:
		var c: CarBody.Controls
		if e.ai != null:
			c = e.ai.think(e.body, bodies, dt)
		else:
			c = _read_driver(e)
			if e.bog > 0.0:
				e.bog -= dt
				c.throttle *= 0.45
		e.body.step(dt, c, path, e.draft)
		_break_panels(e)
		if e.is_player and e.body.impact > 4.0 and not attract:
			e.camera.add_shake(clampf(e.body.impact / 20.0, 0.1, 0.8))
	# Car-to-car contacts.
	for i in entrants.size():
		for j in range(i + 1, entrants.size()):
			var hit := entrants[i].body.collide(entrants[j].body)
			if hit > 2.0:
				contacts += 1
			if hit > 2.0 and (entrants[i].is_player or entrants[j].is_player) and not attract:
				for car: Entrant in [entrants[i], entrants[j]]:
					if car.is_player:
						car.camera.add_shake(clampf(hit / 18.0, 0.1, 0.6))
				audio.bump(hit)
	if phase == Phase.RACING:
		for e in drivers:
			if not e.finished:
				e.body.earn_boost(dt, e.draft)
	for e in entrants:
		_update_progress(e)
	_update_places()


func _break_panels(e: Entrant) -> void:
	if _show != null and _show.smash(e.body, effects) > 0 and e.is_player:
		e.body.boost = minf(1.0, e.body.boost + 0.16)
		e.camera.add_shake(0.26)
		audio.bump(8.0)


## Evaluate every wake before any car moves. Track distance rules out a
## parallel stretch of circuit and wraps continuously across the start line.
func _update_drafts(dt: float) -> void:
	for e in entrants:
		var b := e.body
		if entrants.size() < 2 or e.finished or not _can_draft(b):
			e.draft = 0.0
			continue
		var strength := 0.0
		for rival in entrants:
			if rival == e or rival.finished:
				continue
			var lead := rival.body
			var gap := fposmod(lead.hit.s - b.hit.s, path.length)
			if gap < (lead.spec.length + b.spec.length) * 0.5 or gap > DRAFT_RANGE:
				continue
			var offset := absf(lead.hit.lat - b.hit.lat)
			if offset >= DRAFT_WIDTH or not _can_draft(lead) or b.forward().dot(lead.forward()) < 0.8:
				continue
			var wake := (1.0 - offset / DRAFT_WIDTH) * (1.0 - gap / DRAFT_RANGE)
			strength = maxf(strength, wake)
		# It takes a moment to settle into the wake. Pulling out keeps
		# the speed already gained but cuts off the extra acceleration.
		e.draft = minf(e.draft + dt, strength)


static func _can_draft(b: CarBody) -> bool:
	return b.grounded and not b.drifting and absf(b.hit.lat) <= b.hit.half_width \
		and b.vel.dot(b.hit.fwd) > 20.0 and b.forward().dot(b.hit.fwd) > 0.8


func lead_driver() -> Entrant:
	var leader := player
	for e in drivers:
		if not e.finished and (leader.finished or e.progress > leader.progress):
			leader = e
	return leader


func _update_catch_up() -> void:
	if player == null:
		return
	var leader := lead_driver()
	for e in entrants:
		if e.ai == null or e.is_player:
			continue
		var gap := e.progress - leader.progress
		# Ahead: ease off a little. Behind: push a little.
		e.ai.catch_up = clampf(1.0 - gap / 2500.0, 0.96, 1.06)


func _update_progress(e: Entrant) -> void:
	var s := e.body.hit.s
	var d := s - e.last_s
	if d < -path.length * 0.5:
		e.lap += 1
		if e.lap > e.lap_reached:
			e.lap_reached = e.lap
			_on_line_crossed(e)
	elif d > path.length * 0.5:
		e.lap -= 1
	e.last_s = s
	e.progress = float(e.lap) * path.length + s
	# Wrong way: moving against the road direction for a while.
	var along := e.body.vel.dot(e.body.hit.fwd)
	if along < -4.0 and e.body.forward().dot(e.body.hit.fwd) < -0.3:
		e.wrong_way += TICK
	else:
		e.wrong_way = maxf(e.wrong_way - TICK * 2.0, 0.0)


func _on_line_crossed(e: Entrant) -> void:
	if e.finished:
		return
	# The first human across the line arms the shared show exactly once.
	if e.is_player and e.lap > _show_lap and e.lap < laps and _show != null:
		_show_lap = e.lap
		_show.start_lap(e.lap, laps)
	if e.lap >= 1:
		var t := race_time - e.lap_start
		var best := e.best_lap <= 0.0 or t < e.best_lap
		if best:
			e.best_lap = t
		e.last_lap = t
		lap_completed.emit(e, t, best)
		if e.is_player and grid == null and not autopilot:
			Game.submit_time("lap2|%s|%s" % [track_def.id, e.body.spec.id], t)
	e.lap_start = race_time
	if e.lap >= laps:
		e.finished = true
		e.finish_time = race_time
		finish_order.push_back(e)
		if e.is_player:
			if e.ai == null:
				e.ai = AIDriver.new(line, 0.7, 0.0, 0.0)
			if grid != null:
				e.body.manual = false
				for driver in drivers:
					if not driver.finished:
						return
			_set_phase(Phase.FINISHED)
			player_finished.emit(finish_order.size())


## Next camera view, remembered for the next race.
func cycle_view() -> void:
	camera.cycle_view()
	Game.settings.camera = camera.view


func _update_places() -> void:
	var order := entrants.duplicate()
	order.sort_custom(func(a: Entrant, b: Entrant) -> bool:
		if a.finished and b.finished:
			# Same-tick finishes keep their recorded crossing order.
			return finish_order.find(a) < finish_order.find(b)
		if a.finished != b.finished:
			return a.finished
		return a.progress > b.progress)
	for i in order.size():
		(order[i] as Entrant).place = i + 1


func _process(delta: float) -> void:
	if _show != null and phase == Phase.RACING:
		_show.update_race(delta, self)
	var alpha := Engine.get_physics_interpolation_fraction()
	for e in entrants:
		e.node.render(alpha)
	if attract:
		_attract_cam.update(delta)
	elif phase == Phase.INTRO:
		_intro_camera(delta)
	else:
		for e in drivers:
			e.camera.update_camera(e.node.global_transform, e.body.speed, delta, e.body.slip, e.body.boosting)


func _intro_camera(delta: float) -> void:
	# A sweeping shot along the grid toward the start line.
	var t := phase_time / INTRO_TIME
	var s0 := path.length - 120.0
	var s := s0 + t * 105.0
	var side := lerpf(-16.0, 9.0, t)
	var eye := path.point_at(s, side, lerpf(9.0, 3.0, t))
	var look := path.point_at(path.length - 20.0 + t * 30.0, 0.0, 1.0)
	camera.global_transform = Transform3D(Basis.looking_at(look - eye, Vector3.UP), eye)
	camera.reset()


func countdown_value() -> int:
	if phase != Phase.COUNTDOWN:
		return -1
	return int(ceil(COUNTDOWN_TIME - phase_time))


func restart() -> void:
	Game.goto("race")


func change_lineup() -> void:
	Game.session.return_to_grid = true
	Game.goto("menu")


func quit_to_menu() -> void:
	Game.goto("menu")
