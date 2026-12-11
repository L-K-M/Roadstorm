class_name RaceHud
extends CanvasLayer
## In-race display: position, lap and times, speed with a segmented rev
## counter, a course map, the start countdown and short race messages.

var world: RaceWorld
var driver: RaceWorld.Entrant
var _draw: Control
var _map: Control
var _message := ""
var _message_time := 0.0
var _message_life := 0.0
var _message_col := UiKit.SIGNAL
var _message_sub := ""
var _last_count := -1
var _lap_flash := 0.0
var _lap_flash_text := ""
var _lap_flash_best := false


func _ready() -> void:
	layer = 10
	_draw = Control.new()
	_draw.set_anchors_preset(Control.PRESET_FULL_RECT)
	_draw.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_draw.draw.connect(_on_draw)
	add_child(_draw)
	if world is CoastRun:
		var rm := RouteMap.new()
		rm.run = world as CoastRun
		_map = rm
	else:
		var mm := MiniMap.new()
		mm.world = world
		mm.driver = driver
		_map = mm
	_map.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_map)
	world.lap_completed.connect(_on_lap)
	world.phase_changed.connect(_on_phase)


func flash_message(text: String, life: float, col: Color = UiKit.SIGNAL, sub: String = "") -> void:
	_message = text
	_message_sub = sub
	_message_time = 0.0
	_message_life = life
	_message_col = col


func _on_lap(e: RaceWorld.Entrant, t: float, best: bool) -> void:
	if e != driver:
		return
	_lap_flash = 3.0
	_lap_flash_text = UiKit.format_time(t)
	_lap_flash_best = best and e.lap > 1
	if e.lap == world.laps - 1:
		flash_message("FINAL LAP", 2.2, UiKit.INK)


func _on_phase(p: int) -> void:
	if p == RaceWorld.Phase.FINISHED and not world is CoastRun:
		flash_message("FINISH", 3.0, UiKit.SIGNAL)


func _process(delta: float) -> void:
	_message_time += delta
	_lap_flash = maxf(_lap_flash - delta, 0.0)
	var size := _draw.get_viewport_rect().size
	var map_size := size.y * 0.3
	var map_w := map_size * (1.25 if world is CoastRun else 1.0)
	_map.position = Vector2(24.0, size.y - map_size - 24.0)
	_map.size = Vector2(map_w, map_size)
	_map.visible = world.phase != RaceWorld.Phase.INTRO
	if world.grid != null:
		var side := minf(size.x * 0.21, size.y * 0.34)
		_map.visible = world.drivers.size() != 3
		_map.position = Vector2(0, size.y - side)
		_map.size = Vector2.ONE * side
	_draw.queue_redraw()
	_map.queue_redraw()


func _on_draw() -> void:
	var c := _draw
	var size := c.get_viewport_rect().size
	var u := size.y / 720.0
	if world.phase == RaceWorld.Phase.INTRO:
		_draw_intro(c, size, u)
		return
	if world.grid != null:
		_draw_split(c, size)
		return
	var p := driver
	if world is CoastRun:
		_draw_coast(c, size, u, world as CoastRun)
	else:
		if world.entrants.size() > 1:
			_draw_position(c, size, u, p)
		_draw_laps(c, size, u, p)
	_draw_speed(c, size, u, p)
	_draw_countdown(c, size, u)
	_draw_messages(c, size, u, p)


## The smallest arcade pane is 320 by 180. Keep the centre clear, give
## speed and position priority and use the player's own boost binding.
func _draw_split(c: Control, size: Vector2) -> void:
	var u := minf(size.x / 640.0, size.y / 360.0)
	var col: Color = LocalGrid.COLOURS[driver.number - 1]
	var b := driver.body
	var right := size.x - 18 * u
	var base := size.y - 20 * u
	var lap := clampi(driver.lap + 1, 1, world.laps)
	UiKit.draw_slant(c, Rect2(-16, 8 * u, 85 * u + 16, 42 * u), col)
	UiKit.draw_text(c, Vector2(16, 40)*u, driver.name, roundi(30 * u), UiKit.ASPHALT, 0, null, 0)
	UiKit.draw_text(c, Vector2(104, 40)*u, "LAP %d/%d" % [lap, world.laps], roundi(26 * u), UiKit.INK)
	var place := "%d%s" % [driver.place, UiKit.ordinal(driver.place)]
	UiKit.draw_text(c, Vector2(right, 46 * u), place, roundi(42 * u), col, 2)
	if driver.finished:
		UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.33), "FINISH  " + place, roundi(44 * u), col, 1)
		UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.45), UiKit.format_time(driver.finish_time), roundi(30 * u), UiKit.INK, 1)
		return
	var mph: bool = Game.settings.units == "mph"
	var speed := roundi(b.speed * (2.237 if mph else 3.6))
	UiKit.draw_text(c, Vector2(right, base - 24 * u), "MPH" if mph else "KM/H", roundi(20 * u), UiKit.INK, 2)
	UiKit.draw_text(c, Vector2(right - 66 * u, base - 24 * u), str(speed), roundi(48 * u), UiKit.INK, 2)
	var key := "A"
	match driver.local_input.device:
		LocalInput.ARROWS:
			key = "L"
		LocalInput.WASD:
			key = "F"
	var cue := "BOOST " + key
	if b.boosting:
		cue = "BURN!"
	elif b.drifting:
		cue = "UNWIND" if b.drift_charge >= 1.0 else "DRIFT"
	elif b.jumping:
		cue = "AIR TIME"
	elif driver.draft > 0.12:
		cue = "DRAFT"
	UiKit.draw_text(c, Vector2(right - 124 * u, base + 6 * u), cue, roundi(20 * u), UiKit.SIGNAL, 2)
	for i in 10:
		var r := Rect2(right - (120 - i * 12)*u, base - 8 * u, 10 * u, 14 * u)
		UiKit.draw_slant(c, r, UiKit.ASPHALT)
		r.size.x *= clampf(b.boost * 10.0 - i, 0, 1)
		if r.size.x > 0:
			UiKit.draw_slant(c, r, UiKit.SIGNAL)
	if b.manual or b.gear < 0:
		var gear := "R" if b.gear < 0 else str(b.gear)
		UiKit.draw_text(c, Vector2(right, base - 52 * u), gear, roundi(26 * u), UiKit.KERB if b.rpm_ratio() > 0.9 else col, 2)
	_draw_countdown(c, size, u * 0.54)
	_draw_messages(c, size, u * 0.44, driver)
	if _lap_flash > 0 and _message_time >= _message_life:
		UiKit.draw_text(c, Vector2(16, 80)*u, _lap_flash_text, roundi(26 * u), col)


func _draw_intro(c: Control, size: Vector2, u: float) -> void:
	var def := world.track_def
	var y := size.y * 0.74
	UiKit.draw_slant(c, Rect2(Vector2(-20.0, y - 64.0 * u), Vector2(size.x * 0.55, 92.0 * u)), UiKit.PANEL)
	UiKit.draw_text(c, Vector2(40.0 * u, y - 10.0 * u), String(def.name).to_upper(), int(52 * u), UiKit.INK)
	var sub := "%d LAPS   %s" % [world.laps, String(world.theme.name).to_upper()]
	if world is CoastRun:
		sub = "%d STAGES   %s" % [StageGenerator.LEVELS, String(world.theme.name).to_upper()]
	UiKit.draw_text(c, Vector2(44.0 * u, y + 20.0 * u), sub, int(20 * u), UiKit.SIGNAL)


func _draw_position(c: Control, size: Vector2, u: float, p: RaceWorld.Entrant) -> void:
	var x := size.x - 36.0 * u
	var y := 92.0 * u
	var total := world.entrants.size()
	var suffix := UiKit.ordinal(p.place)
	var big := int(96 * u)
	var sw := UiKit.text_width(suffix, int(34 * u))
	var tw := UiKit.text_width("/%d" % total, int(26 * u))
	var numw := UiKit.text_width(str(p.place), big)
	var col := UiKit.SIGNAL if p.place == 1 else UiKit.INK
	UiKit.draw_text(c, Vector2(x - sw - numw - 4.0 * u, y), str(p.place), big, col)
	UiKit.draw_text(c, Vector2(x - sw, y - 40.0 * u), suffix, int(34 * u), col)
	UiKit.draw_text(c, Vector2(x - tw, y + 2.0 * u), "/%d" % total, int(26 * u), UiKit.DIM)


func _draw_laps(c: Control, size: Vector2, u: float, p: RaceWorld.Entrant) -> void:
	var x := 32.0 * u
	var y := 54.0 * u
	var lap := clampi(p.lap + 1, 1, world.laps)
	UiKit.draw_text(c, Vector2(x, y), "LAP", int(22 * u), UiKit.DIM)
	UiKit.draw_text(c, Vector2(x + 52.0 * u, y + 4.0 * u), "%d/%d" % [lap, world.laps], int(40 * u), UiKit.INK)
	var t := world.race_time - p.lap_start if world.phase == RaceWorld.Phase.RACING else 0.0
	if p.finished:
		t = p.finish_time
	UiKit.draw_text(c, Vector2(x, y + 40.0 * u), UiKit.format_time(maxf(t, 0.0)), int(30 * u), UiKit.INK)
	var best := p.best_lap
	UiKit.draw_text(c, Vector2(x, y + 70.0 * u), "BEST " + UiKit.format_time(best), int(20 * u), UiKit.DIM)
	if _lap_flash > 0.0:
		var a := clampf(_lap_flash, 0.0, 1.0)
		var col := UiKit.SIGNAL if _lap_flash_best else UiKit.INK
		col.a = a
		var label := "BEST LAP " if _lap_flash_best else "LAP "
		UiKit.draw_text(c, Vector2(size.x * 0.5, 120.0 * u), label + _lap_flash_text, int(34 * u), col, 1)


func _draw_speed(c: Control, size: Vector2, u: float, p: RaceWorld.Entrant) -> void:
	var body := p.body
	var mph: bool = Game.settings.get("units", "kmh") == "mph"
	var spd := body.speed * (2.237 if mph else 3.6)
	var right := size.x - 40.0 * u
	var base := size.y - 40.0 * u
	# Segmented rev counter: slanted blocks, red near the limiter.
	var segs := 20
	var seg_w := 14.0 * u
	var gap := 4.0 * u
	var bar_x := right - float(segs) * (seg_w + gap) - 30.0 * u
	var bar_y := base - 112.0 * u
	var lit := roundi(body.rpm_ratio() * float(segs))
	for i in segs:
		var h := (10.0 + float(i) * 1.6) * u
		var r := Rect2(Vector2(bar_x + float(i) * (seg_w + gap), bar_y - h), Vector2(seg_w, h))
		var col := Color(1, 1, 1, 0.16)
		if i < lit:
			col = UiKit.INK if i < segs - 5 else (UiKit.SIGNAL if i < segs - 2 else UiKit.KERB)
		UiKit.draw_slant(c, r, col, 0.3)
	# Keep the exit cue by the rev counter so the road stays visible.
	var cue := ""
	var fraction := 0.0
	if world.phase == RaceWorld.Phase.RACING:
		if body.jumping:
			cue = "AIR TIME"
			fraction = minf(body.air_time, 1.0)
		elif body.drifting:
			cue = "UNWIND" if body.drift_charge >= 1.0 else "DRIFT"
			fraction = body.drift_charge
		elif body.exit_drive > 0.0:
			cue = "EXIT BOOST"
			fraction = body.exit_drive / CarBody.EXIT_DRIVE_TIME
		elif p.draft > 0.12:
			cue = "SLIPSTREAM"
			fraction = p.draft
	if cue != "":
		var cue_y := bar_y - 54.0 * u
		UiKit.draw_text(c, Vector2(bar_x, cue_y), cue, int(22 * u), UiKit.INK)
		var strip := Rect2(bar_x, cue_y + 5.0 * u, 132.0 * u, 5.0 * u)
		c.draw_rect(strip, UiKit.PANEL)
		strip.size.x *= fraction
		c.draw_rect(strip, UiKit.SIGNAL)
	# The smaller, level row below the tach is stored boost. Keep the
	# control hint beside it until the driver actually fires it.
	var pad := not Input.get_connected_joypads().is_empty()
	var label := "BOOST  A" if pad else "BOOST  F"
	if body.boosting:
		label = "BURN!"
	elif body.boost >= 1.0:
		label = "FULL  A" if pad else "FULL  F"
	var color := UiKit.INK if body.boosting else UiKit.SIGNAL
	UiKit.draw_text(c, Vector2(bar_x, bar_y + 28.0 * u), label, int(20 * u), color)
	for i in 12:
		var cell := Rect2(bar_x + (158.0 + i * 19.0) * u, bar_y + 12.0 * u, 16.0 * u, 16.0 * u)
		UiKit.draw_slant(c, cell, UiKit.ASPHALT)
		var charge := clampf(body.boost * 12.0 - i, 0.0, 1.0)
		if charge > 0.0:
			cell.size.x *= charge
			UiKit.draw_slant(c, cell, color)
	# Speed digits.
	var num := "%d" % roundi(spd)
	var unit := "MPH" if mph else "KM/H"
	var uw := UiKit.text_width(unit, int(22 * u))
	UiKit.draw_text(c, Vector2(right - uw, base), unit, int(22 * u), UiKit.DIM)
	UiKit.draw_text(c, Vector2(right - uw - 10.0 * u, base), num, int(78 * u), UiKit.INK, 2)
	# Gear box.
	var g := "R" if body.gear < 0 else str(body.gear)
	var box := Rect2(Vector2(right - 52.0 * u, bar_y - 76.0 * u), Vector2(56.0 * u, 62.0 * u))
	UiKit.draw_slant(c, box, UiKit.PANEL)
	UiKit.draw_slant_outline(c, box, UiKit.SIGNAL if body.manual else Color(1, 1, 1, 0.3), 2.0 * u)
	UiKit.draw_text(c, Vector2(box.get_center().x + 6.0 * u, box.end.y - 12.0 * u), g, int(48 * u), UiKit.SIGNAL if body.gear < 0 else UiKit.INK, 1)
	UiKit.draw_text(c, Vector2(box.position.x - 8.0 * u, box.end.y - 6.0 * u), "MT" if body.manual else "AT", int(16 * u), UiKit.DIM, 2)


func _draw_countdown(c: Control, size: Vector2, u: float) -> void:
	var n := world.countdown_value()
	var center := Vector2(size.x * 0.5, size.y * 0.42)
	if n > 0:
		var frac := fmod(world.phase_time, 1.0)
		var s := int((150.0 - frac * 40.0) * u)
		var col := UiKit.KERB if n > 1 else UiKit.SIGNAL
		UiKit.draw_text(c, center + Vector2(0.0, s * 0.35), str(n), s, col, 1)
	elif world.phase == RaceWorld.Phase.RACING and world.race_time < 1.0:
		var a := 1.0 - world.race_time
		UiKit.draw_text(c, center + Vector2(0.0, 40.0 * u), "GO!", int(130 * u), Color(UiKit.GOOD, a), 1)


func _draw_messages(c: Control, size: Vector2, u: float, p: RaceWorld.Entrant) -> void:
	if p.wrong_way > 1.0 and world.phase == RaceWorld.Phase.RACING:
		var blink := fmod(p.wrong_way, 0.6) < 0.4
		if blink:
			UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.3), "WRONG WAY", int(64 * u), UiKit.KERB, 1)
	if _message != "" and _message_time < _message_life:
		var t := _message_time
		var pop := 1.0 + maxf(0.0, 0.25 - t) * 1.6
		var a := clampf((_message_life - t) / 0.4, 0.0, 1.0)
		var col := _message_col
		col.a = a
		UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.33), _message, int(68 * u * pop), col, 1)
		if _message_sub != "":
			UiKit.draw_text(c, Vector2(size.x * 0.5, size.y * 0.33 + 46.0 * u), _message_sub, int(34 * u), Color(UiKit.INK, a), 1)


## Coast Run: the clock, the stage counter, distance to the next checkpoint
## and, approaching a fork, where each branch leads.
func _draw_coast(c: Control, size: Vector2, u: float, run: CoastRun) -> void:
	var cx := size.x * 0.5
	var racing := run.phase == RaceWorld.Phase.RACING
	var low := racing and run.time_left < 10.0
	var secs := ceili(run.time_left)
	if racing and run.pass_cue_time > 0.0:
		UiKit.draw_text(c, Vector2(cx, 135.0 * u), "CLOSE PASS  +1 S", int(22 * u), UiKit.GOOD, 1)
	UiKit.draw_text(c, Vector2(cx, 34.0 * u), "TIME", int(20 * u), UiKit.DIM, 1)
	UiKit.draw_text(c, Vector2(cx, 108.0 * u), str(secs), int(84 * u), UiKit.KERB if low else UiKit.SIGNAL, 1)

	var x := 32.0 * u
	var y := 54.0 * u
	UiKit.draw_text(c, Vector2(x, y), "STAGE", int(22 * u), UiKit.DIM)
	var lw := UiKit.text_width("STAGE", int(22 * u))
	UiKit.draw_text(c, Vector2(x + lw + 12.0 * u, y + 4.0 * u), "%d/%d" % [run.stage.level + 1, StageGenerator.LEVELS], int(40 * u), UiKit.INK)
	UiKit.draw_text(c, Vector2(x, y + 36.0 * u), String(run.stage.def.name).to_upper(), int(24 * u), UiKit.INK)
	UiKit.draw_text(c, Vector2(x, y + 64.0 * u), "TOTAL " + UiKit.format_time(maxf(run.race_time, 0.0)), int(20 * u), UiKit.DIM)

	var final := StageGenerator.is_final(run.stage.level)
	var right := size.x - 36.0 * u
	if not run.reached_goal:
		var label := "GOAL" if final else "CHECKPOINT"
		UiKit.draw_text(c, Vector2(right, y), label, int(22 * u), UiKit.DIM, 2)
		UiKit.draw_text(c, Vector2(right, y + 38.0 * u), _distance_text(maxf(run.to_stage_end(), 0.0)), int(36 * u), UiKit.INK, 2)

	if racing and not final and run.to_stage_end() < 750.0:
		var lv := run.stage.level + 1
		var left_name := StageGenerator.stage_name(lv, run.stage.index)
		var right_name := StageGenerator.stage_name(lv, run.stage.index + 1)
		var fy := size.y * 0.24
		var fs := int(30 * u)
		UiKit.draw_text(c, Vector2(cx - 40.0 * u, fy), "< " + left_name.to_upper(), fs, UiKit.INK, 2)
		UiKit.draw_text(c, Vector2(cx + 40.0 * u, fy), right_name.to_upper() + " >", fs, UiKit.INK, 0)

		for branch in run.branches:
			# Only read worker-generated layout after the main thread has
			# received and uploaded it. Names are available immediately.
			if branch.built:
				var detail := "%s   %d BENDS" % [_distance_text(branch.drive_length()), branch.def.bends]
				var side := branch.side
				UiKit.draw_text(c, Vector2(cx + side * 40.0 * u, fy + 27.0 * u),
					detail, int(20 * u), UiKit.SIGNAL, 2 if side < 0 else 0)


static func _distance_text(m: float) -> String:
	if Game.settings.get("units", "kmh") == "mph":
		return "%.1f MI" % (m / 1609.34)
	return "%.1f KM" % (m / 1000.0)
