class_name CarLibrary
extends RefCounted
## The playable cars and the traffic. Liveries are [body, stripe, number disc, number].
## The four cars below are joined by the catalog scripts (CarModel.CATALOGS),
## each of which lists its cars in a static func specs().

const CIVILIAN := [
	[Color("d8c8a0"), Color("5a4a3a"), Color("ffffff"), Color("000000")],
	[Color("7aa0c8"), Color("e8e8e8"), Color("ffffff"), Color("000000")],
	[Color("e8e4dc"), Color("3a6aa8"), Color("ffffff"), Color("000000")],
	[Color("8a2a2a"), Color("d8d0c0"), Color("ffffff"), Color("000000")],
	[Color("6a7a6a"), Color("e8e0c8"), Color("ffffff"), Color("000000")],
	[Color("f2d04a"), Color("2a2a2a"), Color("ffffff"), Color("000000")],
]

static var _cache := {}
static var _by_id: Dictionary
static var _car_ids := PackedStringArray()


## The playable cars, in menu order.
static func ids() -> PackedStringArray:
	_load()
	return _car_ids


## The cars the AI rivals of `player` drive: the seven playable cars closest
## to it in top speed, so the field is as quick as the player's car. Ties fall
## back to the id, which makes the field the same on every start.
static func rivals_for(player: String) -> PackedStringArray:
	var base := get_spec(player).top_speed
	var others: Array = []
	for id in ids():
		if id != player:
			others.push_back(id)
	others.sort_custom(func(a: String, b: String) -> bool:
		var da := absf(get_spec(a).top_speed - base)
		var db := absf(get_spec(b).top_speed - base)
		return da < db if not is_equal_approx(da, db) else a < b)
	var out := PackedStringArray()
	for i in mini(7, others.size()):
		out.push_back(others[i])
	return out


## Civilian vehicles for Coast Run traffic.
static func traffic_ids() -> PackedStringArray:
	return PackedStringArray(["sedan", "sedan", "van", "truck"])


static func get_spec(id: String) -> CarSpec:
	if _cache.has(id):
		return _cache[id]
	var defs := _load()
	if not defs.has(id):
		push_error("CarLibrary: unknown car %s" % id)
		return get_spec("tempest")
	var d: Dictionary = defs[id]
	# Size follows the model unless the car says otherwise.
	var size := CarModel.dimensions(String(d.model))
	d["length"] = float(d.get("length", size.x))
	d["width"] = float(d.get("width", size.y))
	var spec := CarSpec.make(d)
	_cache[id] = spec
	return spec


## Every definition by id, in menu order.
static func _load() -> Dictionary:
	if _by_id.is_empty():
		for d: Dictionary in _traffic():
			_by_id[d.id] = d
		for d: Dictionary in _cars():
			_by_id[d.id] = d
			_car_ids.push_back(String(d.id))
		for script: GDScript in CarModel.CATALOGS:
			for d: Dictionary in script.call("specs"):
				_by_id[d.id] = d
				_car_ids.push_back(String(d.id))
	return _by_id


static func _traffic() -> Array:
	return [
		{"id": "sedan", "name": "Sedan", "model": "sedan", "top_speed": 42.0, "accel": 4.5,
			"grip": 16.0, "mass": 1350.0, "length": 4.6, "width": 1.84, "liveries": CIVILIAN,
			"engine_kind": "i4"},
		{"id": "van", "name": "Van", "model": "van", "top_speed": 38.0, "accel": 3.8,
			"grip": 15.0, "mass": 2100.0, "length": 4.9, "width": 2.0, "liveries": CIVILIAN,
			"engine_kind": "v6"},
		{"id": "truck", "name": "Truck", "model": "truck", "top_speed": 32.0, "accel": 2.6,
			"grip": 14.0, "mass": 7000.0, "length": 8.5, "width": 2.4, "liveries": CIVILIAN,
			"engine_kind": "v8", "wheelbase": 5.6},
	]


## The four original cars keep the collision box their handling and the AI
## were tuned with (CarSpec's default length and width).
static func _cars() -> Array:
	return [
		{
			"id": "tempest", "length": 4.4, "width": 1.9, "name": "Tempest GT", "model": "wedge",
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
		},
		{
			"id": "vortex", "length": 4.4, "width": 1.9, "name": "Vortex RS", "model": "hatch",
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
		},
		{
			"id": "bullhorn", "length": 4.4, "width": 1.9, "name": "Bullhorn V8", "model": "muscle",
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
		},
		{
			"id": "spectre", "length": 4.4, "width": 1.9, "name": "Spectre Spider", "model": "spider",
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
		},
	]
