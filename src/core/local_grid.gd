class_name LocalGrid
extends RefCounted
## The order here is the order on screen, from top left to bottom right.
## Keep this lineup in memory for rematches, separate from solo preferences.

const MAX_PLAYERS := 4
const COLOURS := [UiKit.SIGNAL, Color("58daff"), Color("ff90bb"), UiKit.GOOD]

class Seat:
	var device: int
	var car: String
	var livery := 0
	var manual := false

	func _init(id: int, index: int) -> void:
		device = id
		car = CarLibrary.ids()[index]

	func label() -> String:
		match device:
			LocalInput.ARROWS:
				return "ARROWS"
			LocalInput.WASD:
				return "WASD"
		return "PAD %d" % (device + 1)

var seats: Array[Seat] = []
var rivals := false


func index_of(device: int) -> int:
	for i in seats.size():
		if seats[i].device == device:
			return i
	return -1


func join(device: int) -> bool:
	if seats.size() == MAX_PLAYERS or index_of(device) >= 0:
		return false
	seats.append(Seat.new(device, seats.size()))
	return true


func leave(device: int) -> bool:
	var i := index_of(device)
	if i == -1:
		return false
	seats.remove_at(i)
	return true


## A race may be entered just as a pad disconnects, during the screen fade.
func drop_unplugged() -> void:
	var pads := Input.get_connected_joypads()
	for i in range(seats.size() - 1, -1, -1):
		var id := seats[i].device
		if id >= 0 and not pads.has(id):
			seats.remove_at(i)
