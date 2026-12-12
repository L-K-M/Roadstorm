class_name DriverLibrary
extends RefCounted
## The drivers. Each one brings a livery and a helmet in the same colours,
## so every car has exactly as many liveries as there are drivers.
##
## To add a driver, append an entry to DRIVERS:
##   id      file stem of the portrait, and the key saved in the settings
##   name    shown in the menus and as the rival's name on the track
##   short   optional shorter name for the tiles and the race results, where
##           a long name does not fit
##   number  race number painted on the car, 1 to 99, no two drivers alike
##   helmet  pattern of the helmet, one of HELMET_STYLES
##   livery  body, stripe, number disc, digit
## Portraits are optional. The menus use assets/drivers/<id>.png when it
## exists, and a plain helmet otherwise. See docs/drivers.md.

const PORTRAIT_DIR := "res://assets/drivers/"
const HELMET_STYLES := ["stripe", "split", "band"]

const DRIVERS: Array[Dictionary] = [
	{"id": "lukas", "name": "Lucky", "number": 1, "helmet": "stripe",
		"livery": [Color("1f7a3d"), Color("f4f1ea"), Color("f8d020"), Color("16161e")]},
	{"id": "xiaomin", "name": "Little Min", "number": 2, "helmet": "stripe",
		"livery": [Color("d6336c"), Color("f4f1ea"), Color("f4f1ea"), Color("16161e")]},
	{"id": "tom", "name": "Turbo Tom", "number": 3, "helmet": "stripe",
		"livery": [Color("1f3f9a"), Color("d5d9e0"), Color("f4f1ea"), Color("1f3f9a")]},
	{"id": "bonny", "name": "Bonny", "number": 4, "helmet": "stripe",
		"livery": [Color("ff7eb8"), Color("f4f1ea"), Color("f4f1ea"), Color("16161e")]},
	{"id": "happy", "name": "Happy", "number": 5, "helmet": "stripe",
		"livery": [Color("f8d020"), Color("16161e"), Color("16161e"), Color("f4f1ea")]},
	{"id": "money", "name": "Miss Money", "short": "Money", "number": 6, "helmet": "stripe",
		"livery": [Color("6a35c9"), Color("f8d020"), Color("f8d020"), Color("16161e")]},
	{"id": "danger_dave", "name": "Danger Dave", "number": 7, "helmet": "stripe",
		"livery": [Color("20222b"), Color("e0262c"), Color("e0262c"), Color("f4f1ea")]},
	{"id": "burner", "name": "Burner", "number": 8, "helmet": "stripe",
		"livery": [Color("f07a1c"), Color("16161e"), Color("16161e"), Color("f4f1ea")]},
	{"id": "e_leni", "name": "e-Leni", "number": 9, "helmet": "stripe",
		"livery": [Color("1a9aa8"), Color("f4f1ea"), Color("f8d020"), Color("16161e")]},
	{"id": "spinout", "name": "Spinout", "number": 10, "helmet": "stripe",
		"livery": [Color("f4f1ea"), Color("d8262c"), Color("d8262c"), Color("f4f1ea")]},
]

static var _portraits := {}


static func count() -> int:
	return DRIVERS.size()


static func ids() -> PackedStringArray:
	var out := PackedStringArray()
	for d in DRIVERS:
		out.push_back(String(d.id))
	return out


## Index of the driver with this id, or the first driver for an unknown id.
static func index_of(id: String) -> int:
	for i in DRIVERS.size():
		if DRIVERS[i].id == id:
			return i
	return 0


static func get_driver(i: int) -> Dictionary:
	return DRIVERS[clampi(i, 0, DRIVERS.size() - 1)]


## The driver's name for narrow places: the `short` field when the entry
## has one, the full name otherwise.
static func short_name(i: int) -> String:
	var d := get_driver(i)
	return String(d.get("short", d.name))


## The four livery colours of a driver: body, stripe, number disc, digit.
static func livery(i: int) -> Array:
	return get_driver(i).livery


static func liveries() -> Array:
	var out := []
	for d in DRIVERS:
		out.push_back(d.livery)
	return out


## The helmet of a driver: the livery in miniature, in the driver's pattern.
static func helmet(i: int) -> Dictionary:
	var d := get_driver(i)
	var liv: Array = d.livery
	return {"base": liv[0], "accent": liv[1], "trim": liv[2], "style": String(d.get("helmet", "stripe"))}


## Driver of the k-th rival: the other drivers in order. With fewer drivers
## than the field needs, the rivals past them keep the factory colours of
## their cars, and this returns -1.
static func rival_for(player: int, k: int) -> int:
	var n := DRIVERS.size()
	if k >= n - 1:
		return -1
	return (player + 1 + k) % n


## Portrait of a driver, or null when there is none.
static func portrait(i: int) -> Texture2D:
	var path := PORTRAIT_DIR + String(get_driver(i).id) + ".png"
	if not _portraits.has(path):
		_portraits[path] = load(path) if ResourceLoader.exists(path) else null
	return _portraits[path]
