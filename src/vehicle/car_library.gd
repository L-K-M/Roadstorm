class_name CarLibrary
extends RefCounted
## The playable cars. Liveries are [body, stripe, number disc, number].

static var _cache := {}


static func ids() -> PackedStringArray:
	return PackedStringArray(["tempest", "vortex", "bullhorn", "spectre"])


## Civilian vehicles for Coast Run traffic.
static func traffic_ids() -> PackedStringArray:
	return PackedStringArray(["sedan", "sedan", "van", "truck"])


static func get_spec(id: String) -> CarSpec:
	if _cache.has(id):
		return _cache[id]
	var d: Dictionary
	var civilian := [
		[Color("d8c8a0"), Color("5a4a3a"), Color("ffffff"), Color("000000")],
		[Color("7aa0c8"), Color("e8e8e8"), Color("ffffff"), Color("000000")],
		[Color("e8e4dc"), Color("3a6aa8"), Color("ffffff"), Color("000000")],
		[Color("8a2a2a"), Color("d8d0c0"), Color("ffffff"), Color("000000")],
		[Color("6a7a6a"), Color("e8e0c8"), Color("ffffff"), Color("000000")],
		[Color("f2d04a"), Color("2a2a2a"), Color("ffffff"), Color("000000")],
	]
	match id:
		"sedan":
			d = {"id": "sedan", "name": "Sedan", "model": "sedan", "top_speed": 42.0, "accel": 4.5,
				"grip": 16.0, "mass": 1350.0, "length": 4.6, "width": 1.84, "liveries": civilian,
				"engine_kind": "i4"}
		"van":
			d = {"id": "van", "name": "Van", "model": "van", "top_speed": 38.0, "accel": 3.8,
				"grip": 15.0, "mass": 2100.0, "length": 4.9, "width": 2.0, "liveries": civilian,
				"engine_kind": "v6"}
		"truck":
			d = {"id": "truck", "name": "Truck", "model": "truck", "top_speed": 32.0, "accel": 2.6,
				"grip": 14.0, "mass": 7000.0, "length": 8.5, "width": 2.4, "liveries": civilian,
				"engine_kind": "v8", "wheelbase": 5.6}
		"tempest":
			d = {
				"id": "tempest", "name": "Tempest GT", "model": "wedge",
				"blurb": "Balanced mid-engine wedge. Quick, stable, easy to slide.",
				"top_speed": 79.0, "accel": 9.2, "grip": 22.5, "drift_grip": 0.82, "drift_angle": 24.0,
				"stat_speed": 4, "stat_accel": 3, "stat_grip": 4, "stat_drift": 3,
				"engine_kind": "v6", "engine_pitch": 1.0, "gears": 5,
				"liveries": [
					[Color("e5262b"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
					[Color("f4f1ea"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
					[Color("1a1a24"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
					[Color("2fa84f"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
				],
			}
		"vortex":
			d = {
				"id": "vortex", "name": "Vortex RS", "model": "hatch",
				"blurb": "Turbo rally hatch. Explodes off the line and loves tight bends.",
				"top_speed": 72.0, "accel": 11.0, "accel_curve": 1.4, "grip": 24.5,
				"drift_grip": 0.86, "drift_angle": 26.0, "yaw_response": 13.0, "wheelbase": 2.45,
				"stat_speed": 2, "stat_accel": 5, "stat_grip": 5, "stat_drift": 4,
				"engine_kind": "i4", "engine_pitch": 1.25, "gears": 5,
				"liveries": [
					[Color("f2c230"), Color("1f4fd8"), Color("1f4fd8"), Color("f4f1ea")],
					[Color("1f4fd8"), Color("f2c230"), Color("f4f1ea"), Color("1a1a1a")],
					[Color("f4f1ea"), Color("e5262b"), Color("e5262b"), Color("f4f1ea")],
					[Color("ff7a1a"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
				],
			}
		"bullhorn":
			d = {
				"id": "bullhorn", "name": "Bullhorn V8", "model": "muscle",
				"blurb": "Big-block coupe. Fastest down the straights, wide in the bends.",
				"top_speed": 84.0, "accel": 8.6, "accel_curve": 2.0, "grip": 20.5, "brake": 17.5,
				"drift_grip": 0.78, "drift_angle": 22.0, "yaw_response": 9.0, "wheelbase": 2.85,
				"stat_speed": 5, "stat_accel": 3, "stat_grip": 2, "stat_drift": 3,
				"engine_kind": "v8", "engine_pitch": 0.8, "gears": 4, "mass": 1500.0,
				"liveries": [
					[Color("1f4fd8"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
					[Color("1a1a24"), Color("e5262b"), Color("e5262b"), Color("f4f1ea")],
					[Color("f28a1a"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
					[Color("8a2fd0"), Color("f2c230"), Color("f2c230"), Color("1a1a1a")],
				],
			}
		"spectre":
			d = {
				"id": "spectre", "name": "Spectre Spider", "model": "spider",
				"blurb": "Light open roadster. Twitchy and playful, drifts all day.",
				"top_speed": 76.0, "accel": 9.8, "grip": 21.5, "drift_grip": 0.85, "drift_angle": 30.0,
				"drift_carry": 0.7, "yaw_response": 12.5, "wheelbase": 2.4, "mass": 1050.0,
				"stat_speed": 3, "stat_accel": 4, "stat_grip": 3, "stat_drift": 5,
				"engine_kind": "flat6", "engine_pitch": 1.12, "gears": 5,
				"liveries": [
					[Color("f4f1ea"), Color("ff3fa8"), Color("ff3fa8"), Color("f4f1ea")],
					[Color("ff3fa8"), Color("1a1a24"), Color("f4f1ea"), Color("1a1a1a")],
					[Color("3fd0e0"), Color("f4f1ea"), Color("f4f1ea"), Color("1a1a1a")],
					[Color("e5262b"), Color("1a1a24"), Color("1a1a24"), Color("f4f1ea")],
				],
			}
		_:
			push_error("CarLibrary: unknown car %s" % id)
			return get_spec("tempest")
	var spec := CarSpec.make(d)
	_cache[id] = spec
	return spec
