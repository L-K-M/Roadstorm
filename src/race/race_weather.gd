class_name RaceWeather
extends RefCounted
## Fixed-tick weather shared by every driver. The components of both vectors
## are rain, snow and sand. During a Coast Run handoff the old layer can
## still be on the ground as the new one starts to fall.

var air := Vector3.ZERO
var cover := Vector3.ZERO


static func climate(course: String) -> Vector3:
	match course:
		"Summit Snow", "Alpine Pass", "Alpine Ring", "Frostfjord":
			return Vector3.UP
		"Red Rock", "Red Canyon", "Desert Moon", "Mesa Run", "Ares Port":
			return Vector3.BACK
		"Lantern Vale", "Solar Salt", "Cinder Gate", "Sporelight", "Apogee":
			return Vector3.BACK * 0.69
		"Moon Reef":
			return Vector3.RIGHT * 0.58
		"Sakura Pass":
			return Vector3.RIGHT * 0.46
		_:
			return Vector3.RIGHT


func advance(course: String, seconds: float, dt: float) -> void:
	# Two overlapping fronts vary the shape of successive storms without
	# consuming randomness or giving time trials different starting conditions.
	var wave := sin(seconds * 0.142 - 1.55) + 0.18 * sin(seconds * 0.39)
	var target := climate(course) * smoothstep(-0.45, 0.82, wave)
	air = air.move_toward(target, dt * 0.62)
	var accumulating := air.length_squared() > cover.length_squared()
	cover = cover.move_toward(air, dt * (0.14 if accumulating else 0.065))


static func grip(layer: Vector3, hit: RoadPath.Hit) -> float:
	if hit.flags & (RoadPath.Flag.TUNNEL | RoadPath.Flag.FORD | RoadPath.Flag.DIRT):
		return 1.0
	# Traffic keeps the middle clearer. The outer banks are deeper.
	var edge := smoothstep(0.55, 1.0, absf(hit.lat) / hit.half_width)
	return 1.0 - layer.dot(Vector3(0.055, 0.085, 0.04) + edge * Vector3(0.025, 0.07, 0.06))
