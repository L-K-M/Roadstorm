extends SceneTree
## ci-timeout: 60
## AudioDirector rebuilds its targets for pause and mute only when the flag
## changes. RaceWorld sets both on every tick, so an unchanged flag must leave
## the committed targets and the backend's live stream report exactly as they
## were, and a changed flag must still silence and then restore them.

const Director := preload("res://src/audio/audio_director.gd")
const LIVE_REPORT := 12

var _checks := 0
var _failures: Array[String] = []


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var director := Director.new()
	_check(director.setup(Director.ListenerRecord.new(), _cars()), "director setup")
	_check(director.set_live_stream_count(LIVE_REPORT), "backend live stream report accepted")
	var accepted := director.get_snapshot()

	director.set_paused(false)
	director.set_muted(false)
	_check(_same(director.get_snapshot(), accepted), "unchanged pause and mute keep the targets and the live stream report")

	director.set_paused(true)
	var paused := director.get_snapshot()
	_check(_all_silent(paused), "pause silences every admitted voice")
	director.set_paused(true)
	_check(_same(director.get_snapshot(), paused), "a repeated pause changes nothing")
	director.set_paused(false)
	_check(_same_targets(director.get_snapshot(), accepted), "unpause restores the accepted targets")

	director.set_muted(true)
	var muted := director.get_snapshot()
	_check(_all_silent(muted), "mute silences every admitted voice")
	director.set_muted(true)
	_check(_same(director.get_snapshot(), muted), "a repeated mute changes nothing")
	director.set_muted(false)
	_check(_same_targets(director.get_snapshot(), accepted), "unmute restores the accepted targets")

	var passed := _failures.is_empty() and _checks > 0
	print("DIRECTOR_PAUSE_MUTE_CHANGE ", JSON.stringify({"pass": passed, "checks": _checks,
		"failed": _failures.size(), "failures": _failures}))
	quit(0 if passed else 1)


func _cars() -> Array:
	var cars: Array = []
	for id in range(Director.MAX_CARS):
		var car := Director.CarMixRecord.new()
		car.car_id = id
		car.position_m = Vector3(float(id) * 4.0, 0.0, -12.0 - float(id))
		car.speed_m_s = 15.0 + float(id)
		car.slip_deg = 6.0
		car.throttle = 0.6
		cars.append(car)
	return cars


func _same(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(a) == JSON.stringify(b)


func _same_targets(a: Dictionary, b: Dictionary) -> bool:
	return JSON.stringify(a["targets"]) == JSON.stringify(b["targets"]) and a["limiter_gain"] == b["limiter_gain"]


func _all_silent(snapshot: Dictionary) -> bool:
	var active := 0
	for target: Dictionary in snapshot["targets"]:
		if not target["active"]:
			continue
		active += 1
		if target["gain"] != 0.0 or target["volume_db"] != Director.MIN_VOLUME_DB:
			return false
	return active > 0


func _check(condition: bool, message: String) -> void:
	_checks += 1
	if not condition:
		_failures.append(message)
