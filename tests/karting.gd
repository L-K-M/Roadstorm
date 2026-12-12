extends Node
## Fixed-tick item and pickup rules, including seams, adverse effects,
## shared speed lanes and the item-free modes. Never submit test times.

const K := KartItems.Kind
const DT := RaceWorld.TICK

var _failures := 0


func run(_args: PackedStringArray) -> int:
	_check(InputMap.has_action("use_item"), "item action registered")
	_check(Game.record_key("palm_bay", "tempest", false) == "lap2|palm_bay|tempest", "pure lap key unchanged")
	_check(Game.record_key("palm_bay", "tempest", false, 3) == "race|palm_bay|tempest|3", "pure race key unchanged")
	for laps: int in [0, 1, 3, 5]:
		_check(Game.record_key("a", "b", true, laps) != Game.record_key("a", "b", false, laps), "records separate")
	for mode: String in ["circuit", "time_trial"]:
		var pure := _race(mode, mode == "time_trial")
		_check(pure.kart == null and pure.player.body.modifiers == null and pure.player.items == null, "no items in " + mode)
		pure.free()
	var seen := {}
	for id in TrackLibrary.ids():
		var path := TrackLibrary.make_path(TrackLibrary.get_track(id))
		var line := RacingLine.new()
		line.build(path)
		var course := KartCourse.new(line)
		for i in course.gates.size():
			var gap := path.delta_s(course.gates[i-1].s, course.gates[i].s)
			_check(gap > 139, id + " has clear pickup approaches")
		var kind: KartItems.Kind = KartItems.SPECIAL[id]
		_check(not seen.has(kind) and kind not in KartRace.COMMON, "exclusive to " + id)
		seen[kind] = true
	var world := _race("cup", true)
	_check(world.kart != null and world.kart.special == K.SPACE_FOLD, "cup race uses local item")
	_pickups(world)
	_powers(world)
	_hazards(world)
	_portal(world)
	world.free()
	return _failures


func _race(mode: String, karting: bool) -> RaceWorld:
	Game.session = {"mode": mode, "track": "apogee", "car": "tempest", "livery": 0, "karting": karting,
		"manual": false, "laps": 3, "difficulty": 1, "opponents": 2}
	var world := RaceWorld.new()
	world.set_physics_process(false)
	world.set_process(false)
	world.autopilot = true
	add_child(world)
	world.phase = RaceWorld.Phase.RACING
	for e in world.entrants:
		e.ai = null
	return world


func _place(w: RaceWorld, e: RaceWorld.Entrant, s: float, lat := 0.0) -> void:
	e.body.setup(e.body.spec, w.path.frame_at(s, lat), w.path)
	e.body.speed = 40
	e.body.forward_speed = 40
	e.body.vel = e.body.forward() * 40
	e.last_s = e.body.hit.s
	e.lap = 0
	e.lap_reached = 0
	e.progress = e.last_s
	e.node.snap()


func _reset(w: RaceWorld) -> void:
	for zone in w.kart.course.zones:
		zone.left = 0
	for i in w.entrants.size():
		var e := w.entrants[i]
		e.items = KartRace.Slot.new()
		e.body.modifiers.reset()
		_place(w, e, 60.0 + i * 12.0)


func _pickups(w: RaceWorld) -> void:
	_reset(w)
	var p := w.player
	var slot := p.items
	var blue := w.kart.course.gates[0]
	var fx: KartEffects
	for node in w.get_children():
		if node is KartEffects:
			fx = node
			break
	_place(w, p, w.path.length - 12)
	p.progress -= w.path.length
	p.lap = -1
	fx._process(0)
	_check(fx._crystals[0][0].get_parent().visible, "first row visible on grid")
	_place(w, p, blue.s)
	p.body.vel *= -1
	w.kart.step(w, DT, false)
	_check(slot.held == K.NONE, "cannot farm in reverse")
	p.body.vel *= -1
	w.kart.step(w, DT, false)
	var first := slot.held
	_check(first in KartRace.COMMON, "blue pickup")
	var gold := w.kart.course.gates[2]
	_place(w, p, gold.s)
	w.kart.step(w, DT, false)
	_check(slot.held == first, "a full slot cannot be overwritten")
	slot.held = K.NONE
	w.kart.step(w, DT, false)
	_check(slot.held == K.SPACE_FOLD, "gold is always the track special")
	slot.held = K.NONE
	w.kart.step(w, DT, false)
	_check(slot.held == K.NONE, "one pickup per row per lap")
	_place(w, p, blue.s)
	fx._process(0)
	_check(not fx._crystals[0][0].get_parent().visible, "an earlier row cannot reappear after reversing")
	_place(w, p, gold.s)
	p.lap = 1
	p.progress += w.path.length
	w.kart.step(w, DT, false)
	_check(slot.held == K.SPACE_FOLD, "row returns next lap")
	_reset(w)
	p.items.held = K.SHIELD
	p.body.manual = true
	Input.action_press("item_auto")
	w.step_simulation()
	Input.action_release("item_auto")
	_check(p.items.held == K.SHIELD, "manual shift cannot spend an item")
	Input.action_press("use_item")
	w.step_simulation()
	Input.action_release("use_item")
	_check(p.items.active == K.SHIELD and p.items.held == K.NONE, "driving action spends one item")


func _powers(w: RaceWorld) -> void:
	var p := w.player
	var b := p.body
	for kind: KartItems.Kind in KartItems.INFO:
		_reset(w)
		var slot := p.items
		slot.held = kind
		b.steer = 0.8
		if kind == K.CANOPY_RUSH:
			_place(w, p, 60, b.hit.half_width * 0.9)
		if kind == K.DUST_RUNNER:
			b.surface = CarBody.Surface.OFFROAD
		w.kart.step(w, DT, true)
		var m := b.modifiers
		var name := KartItems.title(kind)
		_check(slot.active == kind and slot.used == 1 and slot.held == K.NONE, name + " activates")
		match kind:
			K.AFTERBURNER, K.NEON_RELAY, K.CANOPY_RUSH, K.DUST_RUNNER:
				_check(m.thrust > 15, name + " provides thrust")
			K.GRAVITY_FLIP, K.MARS_THRUSTERS, K.CLOUD_NINE:
				_check(b.jumping and m.glide and not b.grounded, name + " takes off")
			K.GHOST_DRIVE, K.REEF_BREAK:
				_check(m.phase and m.all_terrain, name + " passes through cars")
				var other := w.entrants[1]
				_place(w, other, b.hit.s)
				b.collide(other.body)
				_check(not b.vehicle_contact, name + " skips real contacts")
			K.OVERDRIVE:
				b.exit_drive = 0.7
				w.kart.step(w, DT, false)
				_check(slot.left > 6.9, "successful unwind adds two seconds")
				w.kart.step(w, DT, false)
				_check(slot.left < 7, "same exit only rewarded once")
				b.exit_drive = 0
			K.BLOSSOM_WIND:
				_check(m.thrust > 10 and m.grip > 1.2, "blossoms aid bends")
			K.SKY_LANTERNS, K.SOLAR_FLARE:
				_check(b.boost > 0, name + " adds charge")
			K.SHIELD, K.KING_TIDE:
				_check(slot.protected(), name + " protects")
			K.TIME_WARP:
				_check(slot.rate == 1 and w.entrants[1].items.rate < 0.8, "warp slows only rivals")
			K.MAGNETIC_DRAFT:
				_check(p.draft == 1 and m.thrust > 0, "magnet finds a wake")
			K.AURORA, K.SLIPSTREAM_EXPRESS:
				_check(m.thrust > 0 and w.entrants[1].body.modifiers.thrust > 0, name + " shared lane")
			_:
				_check(not w.kart.course.zones.is_empty(), name + " changes the course")
		slot.left = DT * 0.5
		w.kart.step(w, DT, false)
		_check(slot.active == K.NONE, name + " expires")
	print("exercised %d item types" % KartItems.INFO.size())


func _hazards(w: RaceWorld) -> void:
	_reset(w)
	var p := w.player
	var rival := w.entrants[1]
	var other := w.entrants[2]
	_place(w, rival, w.path.length - 1)
	_place(w, p, 1)
	var road := w.kart.course
	road.add(K.FROST_TRAIL, rival.number, w.path.length - 1, 0, 3, 2, 0.1)
	w.kart.step(w, DT, false)
	_check(p.body.modifiers.grip < 0.8 and rival.items.hit == K.NONE, "ice wraps and spares the owner")
	for i in 60:
		w.kart.step(w, DT, false)
	_check(road.zones.is_empty() and p.body.modifiers.grip == 1, "ice melts and control recovers")
	road.add(K.MOLTEN_HEART, other.number, 1, 0, 3, 2, 5)
	w.kart.step(w, DT, false)
	_check(p.items.hit == K.NONE, "cannot chain hits")
	p.items.safe = 0
	p.items.held = K.SHIELD
	rival.items.held = K.TIME_WARP
	rival.ai = AIDriver.new(w.line, 1, 0, 0)
	rival.items.wait = 4
	w.kart.step(w, DT, true)
	_check(p.items.hit == K.NONE and p.items.rate == 1 and other.items.rate < 1, "same-tick shield blocks warp and embers")
	rival.ai = null
	_reset(w)
	for kind: KartItems.Kind in [K.RAINBOW_RUN, K.SPORE_BLOOM]:
		road.add(kind, rival.number, p.body.hit.s, 0, 2, 2, 2)
		var before := p.body.boost
		w.kart.step(w, DT, false)
		w.kart.step(w, DT, false)
		_check(is_equal_approx(p.body.boost - before, 0.17), "one charge per driver")


func _portal(w: RaceWorld) -> void:
	_reset(w)
	var p := w.player
	var len := w.path.length
	_place(w, p, len - 40)
	p.items.held = K.SPACE_FOLD
	var start := p.progress
	Input.action_press("use_item")
	w.step_simulation()
	Input.action_release("use_item")
	_check(p.progress - start < 2 and w.kart.course.zones.size() == 2, "both rings appear before the crossing")
	for i in 36:
		w.step_simulation()
	_check(p.lap == 1 and p.lap_reached == 1 and not p.finished, "portal crossing counts exactly once")
	_check(absf(p.progress - start - 99) < 3, "one 75 m fold plus normal travel")
	_check(p.body.pos.distance_to(w.path.point_at(p.body.hit.s, p.body.hit.lat)) < 0.15, "land on road")
	_check(p.body.grounded and p.body.vel.dot(p.body.hit.fwd) > 36, "forward motion survives fold")


func _check(ok: bool, label: String) -> void:
	if not ok:
		printerr("FAIL ", label)
		_failures += 1
