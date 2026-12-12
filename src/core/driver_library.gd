class_name DriverLibrary
extends RefCounted
## The drivers. Each one brings a livery and a helmet in the same colours,
## so every car has exactly as many liveries as there are drivers.
##
## To add a driver, append an entry to DRIVERS:
##   id      file stem of the portrait, and the key saved in the settings
##   name    shown in the menus and as the rival's name on the track
##   number  race number painted on the car, 1 to 99, no two drivers alike
##   helmet  pattern of the helmet, one of HELMET_STYLES
##   livery  body, stripe, number disc, digit
## Portraits are optional. The menus use assets/drivers/<id>.png when it
## exists, or <id>_px.png in arcade pixels mode, and a plain helmet
## otherwise. See docs/drivers.md.

const PORTRAIT_DIR := "res://assets/drivers/"
const HELMET_STYLES := ["stripe", "split", "band"]

const DRIVERS: Array[Dictionary] = [
	{"id": "lukas", "name": "Lukas", "number": 1, "helmet": "stripe",
		"livery": [Color("1f7a3d"), Color("f4f1ea"), Color("f8d020"), Color("16161e")]},
	# Stand-ins until the other drivers arrive.
	{"id": "standin_1", "name": "Driver One", "number": 11, "helmet": "stripe",
		"livery": [Color("d8262c"), Color("f4f1ea"), Color("f4f1ea"), Color("16161e")]},
	{"id": "standin_2", "name": "Driver Two", "number": 12, "helmet": "split",
		"livery": [Color("2456c8"), Color("f8d020"), Color("f8d020"), Color("16161e")]},
	{"id": "standin_3", "name": "Driver Three", "number": 13, "helmet": "band",
		"livery": [Color("7a3fb0"), Color("f4f1ea"), Color("f4f1ea"), Color("16161e")]},
	{"id": "standin_4", "name": "Driver Four", "number": 14, "helmet": "stripe",
		"livery": [Color("f8d020"), Color("16161e"), Color("16161e"), Color("f4f1ea")]},
	{"id": "standin_5", "name": "Driver Five", "number": 15, "helmet": "split",
		"livery": [Color("f4f1ea"), Color("d8262c"), Color("d8262c"), Color("f4f1ea")]},
	{"id": "standin_6", "name": "Driver Six", "number": 16, "helmet": "band",
		"livery": [Color("16161e"), Color("f07a1c"), Color("f07a1c"), Color("16161e")]},
	{"id": "standin_7", "name": "Driver Seven", "number": 17, "helmet": "stripe",
		"livery": [Color("f07a1c"), Color("1c2a5c"), Color("f4f1ea"), Color("1c2a5c")]},
	{"id": "standin_8", "name": "Driver Eight", "number": 18, "helmet": "split",
		"livery": [Color("1a9aa8"), Color("f4f1ea"), Color("f8d020"), Color("16161e")]},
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


## Portrait of a driver, or null when there is none. `pixel` picks the
## arcade pixels version.
static func portrait(i: int, pixel: bool) -> Texture2D:
	var path := PORTRAIT_DIR + String(get_driver(i).id) + ("_px.png" if pixel else ".png")
	if not _portraits.has(path):
		_portraits[path] = load(path) if ResourceLoader.exists(path) else null
	return _portraits[path]
