class_name CarSpec
extends RefCounted
## Handling and presentation data for one car model.

var id := ""
var name := ""
var blurb := ""
## Metres per second.
var top_speed := 75.0
## Acceleration from standstill, m/s^2. Tapers toward zero at top speed.
var accel := 9.0
## Exponent of the acceleration taper; higher keeps pulling longer.
var accel_curve := 1.7
var brake := 19.0
## Peak lateral acceleration on asphalt, m/s^2.
var grip := 22.0
## Lateral grip multiplier while drifting; sets how tightly a drift turns.
var drift_grip := 0.82
## Nose angle (degrees) the car holds in a neutral drift.
var drift_angle := 24.0
## Fraction of scrubbed lateral speed fed back into forward speed in a drift.
var drift_carry := 0.55
var steer_low := 30.0
var yaw_response := 11.0
var wheelbase := 2.65
var gears := 5
var mass := 1250.0
var length := 4.4
var width := 1.9
## Stats shown in menus, 1..5.
var stat_speed := 3
var stat_accel := 3
var stat_grip := 3
var stat_drift := 3
## Visual model key for CarModel and default livery.
var model := "wedge"
var liveries: Array = []
var engine_pitch := 1.0
var engine_kind := "v6"


static func make(d: Dictionary) -> CarSpec:
	var s := CarSpec.new()
	for k in d.keys():
		s.set(k, d[k])
	return s


func top_speed_kmh() -> int:
	return roundi(top_speed * 3.6)
