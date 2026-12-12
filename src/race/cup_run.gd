class_name CupRun
extends RefCounted
## State at the start of a round. A restart reuses it unchanged. The next
## round gets a fresh snapshot only when the driver leaves the results board.

const POINTS := [15, 12, 10, 8, 6, 4, 2, 1]

var index: int
var stage := 0
var _scores := {}


func _init(cup_index: int) -> void:
	index = cup_index


func title() -> String:
	return String(TrackLibrary.CUPS[index].name).to_upper() + " CUP"


func track(offset := 0) -> String:
	var races: Array = TrackLibrary.CUPS[index].tracks
	return races[stage + offset] if stage + offset < races.size() else ""


## Freeze the running order on the tick the player finishes. Drivers still
## racing are classified by progress. Latest finish breaks a points tie.
func classify(field: Array) -> Array[Dictionary]:
	var rows: Array[Dictionary] = []
	for driver: RaceWorld.Entrant in field:
		var earned: int = POINTS[driver.place - 1]
		rows.append({"name": driver.name, "number": driver.number, "player": driver.is_player,
			"place": driver.place, "earned": earned, "total": int(_scores.get(driver.number, 0)) + earned})
	rows.sort_custom(func(a: Dictionary, b: Dictionary) -> bool:
		return a.total > b.total if a.total != b.total else a.place < b.place)
	return rows


func advance(rows: Array[Dictionary]) -> CupRun:
	var next := CupRun.new(index)
	if not track(1).is_empty():
		next.stage = stage + 1
		for row in rows:
			next._scores[row.number] = row.total
	return next
