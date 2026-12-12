class_name RaceAudio
extends Node
## Race sound: the player's engine (idle, load and coast loops crossfaded and
## pitched by rpm), positional engines for rivals, tyres, wind, precipitation,
## impacts, countdown beeps and the course music.

const ENGINE_DIR := "res://assets/audio/engines/"
const FAMILY := {"v6": "exotic_smooth", "i4": "rally_raspy", "v8": "muscle_low", "flat6": "light_high_rev"}
const CYLINDERS := {"v6": 6.0, "i4": 4.0, "v8": 8.0, "flat6": 6.0}
const MUSIC := {
	"coast": "race_theme_candidate", "sunset": "race_theme_candidate", "canyon": "canyon_voltage_candidate",
	"alpine": "alpine_theme_candidate", "metro": "metro_sunset_candidate", "night": "metro_sunset_candidate",
	"farmland": "emerald_rally_candidate", "autumn": "stormpeak_finale_candidate",
	"sakura_pass": "alpine_theme_candidate", "tidekeep": "race_theme_candidate",
	"lantern_vale": "canyon_voltage_candidate", "redwood_rush": "emerald_rally_candidate",
	"solar_salt": "race_theme_candidate", "moon_reef": "metro_sunset_candidate",
	"frostfjord": "alpine_theme_candidate", "cinder_gate": "stormpeak_finale_candidate",
	"ares_port": "canyon_voltage_candidate", "cirrus": "alpine_theme_candidate",
	"sporelight": "metro_sunset_candidate", "apogee": "stormpeak_finale_candidate",
}

static var _shared := {}

var world: RaceWorld
var _idle := AudioStreamPlayer.new()
var _load := AudioStreamPlayer.new()
var _coast := AudioStreamPlayer.new()
var _f_idle := 1.0
var _f_load := 1.0
var _f_coast := 1.0
var _cyl := 6.0
var _tyres := AudioStreamPlayer.new()
var _wind := AudioStreamPlayer.new()
var _rumble := AudioStreamPlayer.new()
var _rain := AudioStreamPlayer.new()
var _snow := AudioStreamPlayer.new()
var _sand := AudioStreamPlayer.new()
var _hits: Array[AudioStreamPlayer] = []
var _next_hit := 0
var _beeper := AudioStreamPlayer.new()
var _music := AudioStreamPlayer.new()
var _rivals: Array = []
var _drift_cue := AudioStreamPlayer.new()
var _was_charged := false
var _last_count := -1
var _hit_cooldown := 0.0
var _scrape := AudioStreamPlayer.new()
var _last_warn := -1
var _pass_sound := AudioStreamPlayer3D.new()
var _passing: Node3D


func _ready() -> void:
	if not _shared.has("squeal"):
		_shared["squeal"] = Synth.squeal_loop()
		_shared["wind"] = Synth.noise_loop(2.0, 1800.0, 120.0, 11)
		_shared["rumble"] = Synth.noise_loop(1.5, 260.0, 30.0, 12)
		_shared["scrape"] = Synth.noise_loop(1.0, 5200.0, 900.0, 13)
		# Rain is a bright pattering hiss, snow a low muffled wash and sand a
		# gritty mid-band hiss with slow gusts.
		_shared["rain"] = Synth.noise_loop(2.0, 5600.0, 700.0, 21)
		_shared["snow"] = Synth.noise_loop(2.5, 700.0, 60.0, 22)
		_shared["sand"] = Synth.noise_loop(2.5, 2400.0, 480.0, 23, 2)
		_shared[CourseShow.Event.HELICOPTER] = Synth.noise_loop(1.0, 510.0, 43.0, 14, 19)
		_shared[CourseShow.Event.AIRLINER] = Synth.noise_loop(2.0, 1120.0, 50.0, 15)
		_shared[CourseShow.Event.TRAIN] = Synth.noise_loop(1.0, 680.0, 65.0, 16, 7)
		_shared["crash"] = Synth.crash()
		_shared["bump"] = Synth.crash(0.25)
		_shared["drift_ready"] = Synth.tone(1240.0, 1640.0, 0.14, "tri", 0.32)
		_shared["beep"] = Synth.tone(880.0, 880.0, 0.16, "square", 0.3)
		_shared["go"] = Synth.tone(1760.0, 1760.0, 0.55, "square", 0.3, 0.004, 0.2)
		_shared["lap"] = Synth.sequence([Synth.tone(988.0, 988.0, 0.08, "square", 0.25), Synth.tone(1319.0, 1319.0, 0.18, "square", 0.25)])
	# Every player joins the tree, even the ones attract mode never uses,
	# so none outlives the race.
	for p in [_music, _idle, _load, _coast, _tyres, _wind, _rumble, _scrape, _rain, _snow, _sand, _beeper, _drift_cue]:
		add_child(p)
	_pass_sound.bus = "SFX"
	_pass_sound.unit_size = 35.0
	_pass_sound.max_distance = 200.0
	_pass_sound.volume_db = -4.0
	_pass_sound.max_db = -3.0
	_pass_sound.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_IDLE_STEP
	add_child(_pass_sound)
	_music.bus = "Music"
	var music_id: String = MUSIC.get(world.track_def.theme, "race_theme_candidate")
	var ms: AudioStream = load("res://assets/audio/%s.wav" % music_id)
	if ms != null:
		_music.stream = ms
		_music.volume_db = -9.0 if world.attract else -6.0
		_music.play()
	_setup_rivals()
	if world.attract:
		return
	var player := world.player
	var kind := player.body.spec.engine_kind
	_cyl = CYLINDERS.get(kind, 6.0)
	var fam: String = FAMILY.get(kind, "exotic_smooth")
	_setup_engine(_idle, fam + "_idle")
	_setup_engine(_load, fam + "_load")
	_setup_engine(_coast, fam + "_coast")
	_f_idle = _fundamental(fam, "idle")
	_f_load = _fundamental(fam, "load")
	_f_coast = _fundamental(fam, "coast")
	for p in [_tyres, _wind, _rumble, _scrape, _rain, _snow, _sand]:
		p.bus = "SFX"
		p.volume_db = -80.0
	_tyres.stream = _shared["squeal"]
	_wind.stream = _shared["wind"]
	_rumble.stream = _shared["rumble"]
	_scrape.stream = _shared["scrape"]
	_rain.stream = _shared["rain"]
	_snow.stream = _shared["snow"]
	_sand.stream = _shared["sand"]
	for p in [_tyres, _wind, _rumble, _scrape, _rain, _snow, _sand]:
		p.play()
	for i in 3:
		var h := AudioStreamPlayer.new()
		h.bus = "SFX"
		add_child(h)
		_hits.push_back(h)
	_drift_cue.stream = _shared["drift_ready"]
	_drift_cue.bus = "SFX"
	_beeper.bus = "SFX"
	world.lap_completed.connect(_on_lap)
	if world.kart != null:
		_setup_items()


func _setup_items() -> void:
	# Distinct contours for collection, activation and a rival's effect.
	# Use separate voices so a pickup cannot cut off the drift cue.
	var gem := AudioStreamPlayer.new()
	var use := AudioStreamPlayer.new()
	var hit := AudioStreamPlayer.new()
	for voice in [gem, use, hit]:
		voice.bus = "SFX"
		voice.volume_db = -5.0
		add_child(voice)
	gem.stream = Synth.sequence([Synth.tone(659, 659, 0.07, "tri"), Synth.tone(988, 988, 0.08, "tri"),
		Synth.tone(1319, 1319, 0.18, "sine", 0.4, 0.003, 0.14)])
	hit.stream = Synth.sequence([Synth.tone(530, 230, 0.16, "saw", 0.32), Synth.tone(280, 80, 0.21, "tri")])
	var surge := Synth.sequence([Synth.tone(130, 720, 0.17, "saw", 0.28), Synth.tone(720, 1260, 0.21, "tri")])
	var warp := Synth.sequence([Synth.tone(1480, 130, 0.29, "tri"), Synth.tone(130, 82, 0.32, "sine")])
	var chime := Synth.sequence([Synth.tone(659, 659, 0.07, "sine"), Synth.tone(830, 830, 0.07, "sine"),
		Synth.tone(988, 988, 0.08, "tri"), Synth.tone(1319, 1319, 0.32, "tri", 0.38, 0.005, 0.26)])
	world.kart.pickup.connect(func(kind: KartItems.Kind) -> void:
		gem.pitch_scale = 1.33 if kind == world.kart.special else 1.0
		gem.play())
	world.kart.fired.connect(func(kind: KartItems.Kind) -> void:
		if kind in [KartItems.Kind.TIME_WARP, KartItems.Kind.SPACE_FOLD, KartItems.Kind.GHOST_DRIVE]:
			use.stream = warp
		else:
			use.stream = chime if kind == world.kart.special or kind == KartItems.Kind.SHIELD else surge
		use.play())
	world.kart.affected.connect(func(_kind: KartItems.Kind) -> void: hit.play())


func _setup_engine(p: AudioStreamPlayer, id: String) -> void:
	p.stream = load(ENGINE_DIR + "engine_%s.wav" % id)
	p.bus = "SFX"
	p.volume_db = -80.0
	p.play()


static func _fundamental(fam: String, state: String) -> float:
	var table := {
		"light_high_rev": [92.0, 402.0, 193.0], "rally_raspy": [58.0, 224.0, 108.5],
		"muscle_low": [36.0, 85.5, 52.5], "exotic_smooth": [72.0, 233.5, 138.0],
	}
	var row: Array = table.get(fam, table["exotic_smooth"])
	return float(row[["idle", "load", "coast"].find(state)])


func _setup_rivals() -> void:
	for e in world.entrants:
		if e.is_player and not world.attract:
			continue
		add_vehicle_voice(e.body, e.node)


## Positional engine sound for another vehicle (rivals, traffic).
func add_vehicle_voice(body: CarBody, node: Node3D, gain_db: float = -10.0) -> void:
	var p := AudioStreamPlayer3D.new()
	var fam: String = FAMILY.get(body.spec.engine_kind, "exotic_smooth")
	p.stream = load(ENGINE_DIR + "engine_%s_load.wav" % fam)
	p.bus = "SFX"
	p.unit_size = 9.0
	p.max_distance = 160.0
	p.volume_db = gain_db
	p.attenuation_filter_cutoff_hz = 4000.0
	p.doppler_tracking = AudioStreamPlayer3D.DOPPLER_TRACKING_PHYSICS_STEP
	node.add_child(p)
	p.play(randf() * 1.5)
	_rivals.push_back([body, p, _fundamental(fam, "load"), CYLINDERS.get(body.spec.engine_kind, 6.0)])


func follow_pass(source: Node3D, kind: CourseShow.Event) -> void:
	if world.attract:
		return
	_passing = source
	_pass_sound.stream = _shared[kind]
	_pass_sound.global_position = source.global_position
	_pass_sound.play()


func _process(delta: float) -> void:
	_update_rivals()
	if world.attract:
		return
	if _pass_sound.playing:
		if is_instance_valid(_passing) and _passing.is_visible_in_tree() and world.phase == RaceWorld.Phase.RACING:
			_pass_sound.global_position = _passing.global_position
		else:
			_pass_sound.stop()
	_hit_cooldown = maxf(_hit_cooldown - delta, 0.0)
	var b := world.player.body
	var firing := b.rpm / 60.0 * _cyl * 0.5
	if world.kart != null:
		firing *= world.player.items.rate
	var r := b.rpm_ratio()
	var thr := b.throttle
	if world.phase == RaceWorld.Phase.INTRO:
		thr = 0.0
	# Idle fades out as revs rise; load and coast share the rest by throttle.
	var idle_w := clampf(1.0 - r * 3.0, 0.0, 1.0)
	var upper := 1.0 - idle_w
	_mix(_idle, idle_w, firing / _f_idle, -4.0)
	_mix(_load, upper * clampf(thr * 1.2, 0.0, 1.0), firing / _f_load, -3.0)
	_mix(_coast, upper * (1.0 - clampf(thr * 1.2, 0.0, 1.0)), firing / _f_coast, -6.0)
	var spd := b.speed
	var charged := b.drifting and b.drift_charge >= 1.0 and world.phase == RaceWorld.Phase.RACING
	if charged and not _was_charged:
		_drift_cue.play()
	_was_charged = charged
	var slide := clampf((absf(rad_to_deg(b.slip)) - 7.0) / 18.0, 0.0, 1.0)
	if b.drifting:
		slide = maxf(slide, 0.6)
	if b.brake > 0.5 and spd > 15.0 and b.forward_speed > 0.0:
		slide = maxf(slide, 0.35)
	if not b.grounded or spd < 4.0:
		slide = 0.0
	_set_level(_tyres, slide * 0.9, -6.0)
	_tyres.pitch_scale = 0.9 + clampf(spd / 80.0, 0.0, 1.0) * 0.25
	_set_level(_wind, clampf((spd - 15.0) / 60.0, 0.0, 1.0) * 0.8, -12.0)
	_wind.pitch_scale = 0.7 + clampf(spd / 80.0, 0.0, 1.0) * 0.6
	if b.boosting:
		_wind.pitch_scale += 0.65
		_set_level(_wind, 1.0, -5.0)
	var off := b.surface >= CarBody.Surface.SHOULDER and spd > 3.0 and b.grounded
	_set_level(_rumble, (clampf(spd / 30.0, 0.0, 1.0) if off else 0.0), -2.0)
	_set_level(_scrape, b.scraping * clampf(spd / 25.0, 0.0, 1.0), -8.0)
	_update_weather(b, spd)
	if b.impact > 3.0 and _hit_cooldown <= 0.0:
		_play_hit("crash" if b.impact > 9.0 else "bump", clampf(b.impact / 20.0, 0.2, 1.0))
		_hit_cooldown = 0.18
	if b.landing > 0.3:
		_play_hit("bump", b.landing)
	_countdown_beeps()
	_time_warning()


## Tunnel roofs muffle the wind and keep the pavement dry.
func _update_weather(b: CarBody, spd: float) -> void:
	var w := world.weather
	var muffled := 0.15 if b.hit.flags & RoadPath.Flag.TUNNEL else 1.0
	var spd_w := clampf(spd / 70.0, 0.0, 1.0)
	var exposed := b.grounded and not (b.hit.flags & (RoadPath.Flag.TUNNEL | RoadPath.Flag.DIRT | RoadPath.Flag.FORD))
	var tyre_w := clampf((spd - 4.0) / 30.0, 0.0, 1.0) if exposed else 0.0
	var downpour := world.kart != null and world.player.items.hit == KartItems.Kind.STORM_CALLER
	_weather_loop(_rain, 1.0 if downpour else w.air.x, w.cover.x, muffled, spd_w, tyre_w, -19.0, 1.0)
	_weather_loop(_snow, w.air.y, w.cover.y, muffled, spd_w, tyre_w, -21.0, 0.85)
	_weather_loop(_sand, w.air.z, w.cover.z, muffled, spd_w, tyre_w, -20.0, 1.1)


func _weather_loop(p: AudioStreamPlayer, air: float, cover: float, muffled: float, spd_w: float, tyre_w: float, base_db: float, pitch0: float) -> void:
	var ambience := air * muffled * (0.45 + 0.55 * spd_w)
	var spray := cover * tyre_w * 0.8
	_set_level(p, clampf(ambience + spray, 0.0, 1.0), base_db)
	p.pitch_scale = pitch0 + spd_w * 0.3


func _update_rivals() -> void:
	for row in _rivals:
		var b: CarBody = row[0]
		var p: AudioStreamPlayer3D = row[1]
		var f := b.rpm / 60.0 * float(row[3]) * 0.5
		p.pitch_scale = clampf(f / float(row[2]), 0.35, 2.5)


func _mix(p: AudioStreamPlayer, w: float, pitch: float, base_db: float) -> void:
	p.pitch_scale = clampf(pitch, 0.25, 3.0)
	_set_level(p, w, base_db)


func _set_level(p: AudioStreamPlayer, w: float, base_db: float) -> void:
	var target := base_db + linear_to_db(maxf(w, 0.0001))
	p.volume_db = lerpf(p.volume_db, maxf(target, -80.0), 0.35)


func _play_hit(id: String, strength: float) -> void:
	var p := _hits[_next_hit]
	_next_hit = (_next_hit + 1) % _hits.size()
	p.stream = _shared[id]
	p.volume_db = linear_to_db(clampf(strength, 0.05, 1.0)) - 2.0
	p.pitch_scale = randf_range(0.85, 1.1)
	p.play()


func bump(strength: float) -> void:
	if _hit_cooldown > 0.0 or _hits.is_empty():
		return
	_play_hit("bump", clampf(strength / 12.0, 0.2, 1.0))
	_hit_cooldown = 0.15


func _countdown_beeps() -> void:
	var n := world.countdown_value()
	if n != _last_count:
		if n > 0:
			_beeper.stream = _shared["beep"]
			_beeper.play()
		elif _last_count == 1 and world.phase == RaceWorld.Phase.RACING:
			_beeper.stream = _shared["go"]
			_beeper.play()
		_last_count = n


## Coast Run: a beep each second for the last ten seconds on the clock.
func _time_warning() -> void:
	var run := world as CoastRun
	if run == null or run.phase != RaceWorld.Phase.RACING:
		return
	var n := ceili(run.time_left)
	if n <= 10 and n != _last_warn and n > 0:
		_beeper.stream = _shared["beep"]
		_beeper.play()
	_last_warn = n


func _on_lap(e: RaceWorld.Entrant, _t: float, _best: bool) -> void:
	if e.is_player:
		_beeper.stream = _shared["lap"]
		_beeper.play()
