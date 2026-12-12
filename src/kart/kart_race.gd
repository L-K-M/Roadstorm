class_name KartRace
extends RefCounted
## One simulation for all eight drivers. Decide every activation before
## resolving fields, so a shield works even on the tick a rival uses Warp.

const K := KartItems.Kind
const RECOVERY := 3.2
const COMMON := [K.AFTERBURNER, K.STORM_CALLER, K.GRAVITY_FLIP, K.GHOST_DRIVE,
	K.MAGNETIC_DRAFT, K.FROST_TRAIL, K.OVERDRIVE, K.SHIELD, K.TIME_WARP, K.SLIPSTREAM_EXPRESS]
const CATCH_UP := [K.AFTERBURNER, K.MAGNETIC_DRAFT, K.TIME_WARP, K.OVERDRIVE]
const FRONT := [K.FROST_TRAIL, K.SHIELD, K.SLIPSTREAM_EXPRESS, K.GRAVITY_FLIP, K.OVERDRIVE]

class Slot:
	var held := K.NONE
	var active := K.NONE
	var left := 0.0
	var age := 0.0
	var wait := 0.0
	var last_gate := -1
	var last_trail := -INF
	var hit := K.NONE
	var hit_left := 0.0
	var safe := 0.0
	var rate := 1.0
	var cue := ""
	var cue_time := 0.0
	var exit_drive := 0.0
	var phase_grace := false
	var portal_at := INF
	var collected := 0
	var used := 0

	func protected() -> bool:
		return active in [K.SHIELD, K.GHOST_DRIVE, K.MOLTEN_HEART, K.SPACE_FOLD, K.KING_TIDE]

	func notify(text: String, seconds := 1.0) -> void:
		cue = text
		cue_time = seconds


signal pickup(kind: KartItems.Kind)
signal fired(kind: KartItems.Kind)
signal affected(kind: KartItems.Kind)

var course: KartCourse
var special: KartItems.Kind
var _rng := RandomNumberGenerator.new()


func _init(world: RaceWorld) -> void:
	course = KartCourse.new(world.line)
	special = KartItems.SPECIAL[world.track_def.id]
	_rng.randomize()
	for e in world.entrants:
		e.items = Slot.new()
		e.body.modifiers = CarBody.Modifiers.new()


func _draw(place: int, total: int) -> KartItems.Kind:
	if place == 1 or total == 1:
		return FRONT[_rng.randi_range(0, FRONT.size() - 1)]
	if place > total * 0.6 and _rng.randf() < 0.46:
		return CATCH_UP[_rng.randi_range(0, CATCH_UP.size() - 1)]
	return COMMON[_rng.randi_range(0, COMMON.size() - 1)]


func _collect(e: RaceWorld.Entrant, total: int) -> void:
	var slot := e.items
	var b := e.body
	if slot.held != K.NONE or e.lap < 0 or b.vel.dot(b.hit.fwd) < 2.0 or b.pos.y - b.hit.height > 2.2:
		return
	for i in course.gates.size():
		var gate := course.gates[i]
		if absf(b.hit.s - gate.s) > 1.8:
			continue
		var index := course.row_number(i, e.progress)
		if index <= slot.last_gate:
			continue
		for lane in gate.lanes:
			if absf(lane - b.hit.lat) <= KartCourse.PICKUP_REACH + b.spec.width * 0.5:
				slot.last_gate = index
				slot.held = special if gate.gold else _draw(e.place, total)
				slot.collected += 1
				slot.wait = 0.0
				if e.is_player:
					pickup.emit(slot.held)
				return


func step(world: RaceWorld, dt: float, pressed: bool) -> void:
	course.advance(dt)
	for e in world.entrants:
		var b := e.body
		var slot := e.items
		b.modifiers.reset()
		slot.rate = 1.0
		slot.cue_time -= dt
		slot.hit_left -= dt
		slot.safe -= dt
		slot.left -= dt
		slot.age += dt
		if slot.hit_left <= 0:
			slot.hit = K.NONE
		if slot.left <= 0.0 or e.finished:
			if slot.active in [K.GHOST_DRIVE, K.SPACE_FOLD, K.REEF_BREAK]:
				slot.phase_grace = true
			slot.active = K.NONE
		if e.finished:
			slot.hit = K.NONE
			continue
		if slot.held != K.NONE and slot.active == K.NONE:
			slot.wait += dt
			var use := _ai_use(e, world) if e.ai != null else pressed and e.is_player
			if use:
				_activate(world, e)
		_collect(e, world.entrants.size())
		_power(world, e, dt)
		if slot.protected():
			slot.hit = K.NONE
			slot.hit_left = 0
	# Resolve interactions only after all new fields and defences exist.
	for e in world.entrants:
		if e.items.phase_grace:
			e.items.phase_grace = _overlapping(world, e)
			e.body.modifiers.phase = e.body.modifiers.phase or e.items.phase_grace
		if not e.finished:
			_interactions(world, e)


func _overlapping(world: RaceWorld, e: RaceWorld.Entrant) -> bool:
	for other in world.entrants:
		if other == e:
			continue
		var reach := (e.body.spec.length + other.body.spec.length) * 0.5 + 0.5
		if e.body.pos.distance_squared_to(other.body.pos) < reach * reach:
			return true
	return false


func _ai_use(e: RaceWorld.Entrant, world: RaceWorld) -> bool:
	var slot := e.items
	if slot.wait < 0.48 + (e.number % 4) * 0.13 or e.body.forward_speed < 8:
		return false
	var b := e.body
	if slot.wait > 3.0 or world.path.length * world.laps - e.progress < 160:
		return true
	match slot.held:
		K.AFTERBURNER, K.GRAVITY_FLIP, K.NEON_RELAY, K.MARS_THRUSTERS, K.CLOUD_NINE:
			return world.line.min_speed_ahead(b.hit.s, 65) > b.speed + 3.0
		K.BLOSSOM_WIND, K.SKY_LANTERNS:
			return absf(b.steer) > 0.35
		K.SHIELD, K.GHOST_DRIVE, K.KING_TIDE:
			return slot.hit != K.NONE or slot.wait > 1.6
		K.FROST_TRAIL, K.MOLTEN_HEART:
			return e.place < world.entrants.size()
		K.STORM_CALLER, K.AVALANCHE:
			return e.place > 1
	return true


func _leader(world: RaceWorld, e: RaceWorld.Entrant) -> RaceWorld.Entrant:
	var best: RaceWorld.Entrant
	var gap := 215.0
	for other in world.entrants:
		if other == e or other.finished:
			continue
		var d := world.path.delta_s(e.body.hit.s, other.body.hit.s)
		if d > 3.0 and d < gap:
			best = other
			gap = d
	return best


func _activate(world: RaceWorld, e: RaceWorld.Entrant) -> void:
	var slot := e.items
	var b := e.body
	if b.vel.dot(b.hit.fwd) < 1.0:
		slot.notify("DRIVE FORWARD")
		return
	slot.active = slot.held
	slot.held = K.NONE
	slot.used += 1
	slot.age = 0.0
	slot.left = KartItems.duration(slot.active)
	slot.last_trail = -INF
	slot.cue_time = 0.0
	course.cast(slot.active, e.number, b.hit)
	match slot.active:
		K.GRAVITY_FLIP:
			b.jump(9.2)
		K.MARS_THRUSTERS:
			b.jump(11.0)
		K.SPACE_FOLD:
			# Drive into the entry ring. Stop or reverse and the pair closes.
			var lead := clampf(b.vel.dot(b.hit.fwd) * 0.34, 0.6, 25)
			slot.portal_at = e.progress + lead
			course.portals(e.number, b.hit.s + lead, b.hit.lat, slot.left)
		K.SOLAR_FLARE:
			b.boost = 1.0
	if e.is_player:
		fired.emit(slot.active)


func _power(world: RaceWorld, e: RaceWorld.Entrant, dt: float) -> void:
	var slot := e.items
	var b := e.body
	var m := b.modifiers
	var turn := absf(b.steer)
	match slot.active:
		K.AFTERBURNER:
			m.thrust = 27
		K.GRAVITY_FLIP, K.MARS_THRUSTERS:
			m.glide = true
			m.gravity = 0.38 if slot.active == K.GRAVITY_FLIP else 0.24
			m.thrust = 7 if slot.active == K.GRAVITY_FLIP else 17
		K.GHOST_DRIVE, K.SPACE_FOLD:
			m.phase = true
			m.all_terrain = true
			if slot.active == K.SPACE_FOLD and e.progress >= slot.portal_at:
				var target := b.hit.s + KartCourse.FOLD_DISTANCE
				b.fold_to(world.path, target, world.line.offset_at(target))
				slot.portal_at = INF
				e.node.snap()
				if e.is_player:
					world.camera.reset()
		K.MAGNETIC_DRAFT:
			var lead := _leader(world, e)
			if lead != null:
				e.draft = 1.0
				m.thrust = 12
				# A light lateral pull toward the wake. Steering overrides it.
				var delta := clampf(lead.body.hit.lat - b.hit.lat, -3, 3)
				if not b.drifting and turn < 0.2:
					b.vel += b.hit.right_h * delta * dt * 2.0
			else:
				# Even a driver who has just taken the lead gets a tailwind.
				m.thrust = 6
		K.OVERDRIVE:
			m.thrust = 10
			if b.exit_drive > slot.exit_drive:
				slot.left = minf(slot.left + 2.0, 7.0)
				slot.notify("+2 SEC")
		K.DUST_RUNNER:
			m.all_terrain = true
			m.thrust = 19 if b.surface >= CarBody.Surface.SHOULDER else 4
		K.NEON_RELAY:
			if fmod(slot.age, 1.2) < 0.54:
				m.thrust = 28
		K.BLOSSOM_WIND:
			m.grip = 1.0 + turn * 0.32
			m.thrust = 3 + turn * 10
		K.KING_TIDE:
			m.all_terrain = true
			m.thrust = 9
			course.wash(b.hit.s)
		K.SKY_LANTERNS:
			b.boost = minf(b.boost + dt * turn * 0.62, 1.0)
			m.thrust = 5 + turn * 4
		K.CANOPY_RUSH:
			var edge := smoothstep(0.46, 0.9, absf(b.hit.lat) / b.hit.half_width)
			m.thrust = 3 + edge * 16
			m.grip = 1.0 + edge * 0.25
		K.SOLAR_FLARE:
			b.boost = 1.0
		K.REEF_BREAK:
			m.all_terrain = true
			m.thrust = 12
			m.grip = 1.13
			m.phase = true
		K.CLOUD_NINE:
			m.glide = true
			if b.grounded and slot.left > 0.65:
				b.jump(6.8)
				b.vel += b.forward() * 6.0
		K.MOLTEN_HEART:
			m.thrust = 11
	if slot.active in [K.FROST_TRAIL, K.MOLTEN_HEART] and b.grounded and b.vel.dot(b.hit.fwd) > 4:
		if e.progress - slot.last_trail >= 3.5:
			course.add(slot.active, e.number, b.hit.s - 2.1, b.hit.lat, 2.5, 1.75, 3.6)
			slot.last_trail = e.progress
	slot.exit_drive = b.exit_drive


func _afflict(e: RaceWorld.Entrant, kind: KartItems.Kind, seconds: float) -> void:
	var slot := e.items
	if slot.protected() or slot.safe > 0.0:
		return
	slot.hit = kind
	slot.hit_left = seconds
	slot.safe = seconds + RECOVERY
	if e.is_player:
		affected.emit(kind)


func _interactions(world: RaceWorld, e: RaceWorld.Entrant) -> void:
	var slot := e.items
	var b := e.body
	var m := b.modifiers
	for other in world.entrants:
		if other != e and other.items.active == K.TIME_WARP and other.items.age == 0.0:
			_afflict(e, K.TIME_WARP, other.items.left)
	for z in course.zones:
		if z.left <= 0 or not z.contains(world.path, b):
			continue
		match z.kind:
			K.SLIPSTREAM_EXPRESS, K.AURORA:
				m.thrust = maxf(m.thrust, 15.0 if z.kind == K.SLIPSTREAM_EXPRESS else 12.0)
				if z.kind == K.AURORA:
					m.all_terrain = true
					m.grip = maxf(m.grip, 1.18)
			K.RAINBOW_RUN, K.SPORE_BLOOM:
				var flag := 1 << e.number
				if not (z.spent & flag) and b.vel.dot(b.hit.fwd) > 0.0:
					z.spent |= flag
					b.boost = minf(1.0, b.boost + 0.17)
					if z.kind == K.RAINBOW_RUN:
						b.vel += b.forward() * 4
					else:
						slot.safe = maxf(slot.safe, 1.5)
						slot.hit = K.NONE
					slot.notify("BOOST +")
			K.STORM_CALLER:
				if e.number != z.owner and not (b.hit.flags & RoadPath.Flag.TUNNEL):
					_afflict(e, z.kind, 1.1)
			K.FROST_TRAIL, K.MOLTEN_HEART, K.AVALANCHE:
				if e.number != z.owner and b.grounded and slot.active != K.REEF_BREAK:
					_afflict(e, z.kind, 0.88)
	match slot.hit:
		K.TIME_WARP:
			slot.rate = 0.63
		K.FROST_TRAIL:
			m.grip *= 0.70
		K.STORM_CALLER, K.AVALANCHE:
			m.grip *= 0.84
			b.vel *= 0.998
		K.MOLTEN_HEART:
			b.vel *= 0.997
