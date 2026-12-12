class_name KartCourse
extends RefCounted
## Pickups and temporary changes to the road live in track coordinates.
## The renderer reads the same footprints the tyres test, even over the seam.

const K := KartItems.Kind
const ROW_COUNT := 8
const FOLD_DISTANCE := 75.0
const PICKUP_REACH := 1.25

class Gate:
	var s: float
	var lanes: PackedFloat32Array
	var gold: bool


class Zone:
	var kind: KartItems.Kind
	var owner: int
	var s: float
	var lat: float
	var reach: float
	var width: float
	var left: float
	var spent := 0

	func contains(path: RoadPath, b: CarBody) -> bool:
		return absf(path.delta_s(s, b.hit.s)) <= reach and absf(b.hit.lat - lat) <= width


var gates: Array[Gate] = []
var zones: Array[Zone] = []
var _path: RoadPath
var _line: RacingLine


func _init(line: RacingLine) -> void:
	_line = line
	_path = line.path
	for i in ROW_COUNT:
		var gate := Gate.new()
		# Leave the launch pad and landing clear. Two staggered pairs
		# invite a detour. Wide rows give the whole pack a shot at gold.
		gate.s = 155.0 + i * (_path.length - 240.0) / ROW_COUNT
		if gate.s > _path.jump_s - 24 and gate.s < _path.jump_s + 115:
			gate.s = _path.jump_s + 115
		var edge := _path.half_width[_path.sample_index_at(gate.s)] - 1.65
		gate.gold = i == 2 or i == 6
		if i == 1 or i == 5:
			var side := -1 if line.offset_at(gate.s) > 0.0 else 1
			gate.lanes = PackedFloat32Array([side * 1.0, side * edge])
		else:
			gate.lanes = PackedFloat32Array([-edge, 0.0, edge])
		gates.append(gate)


## Number the nearest occurrence of this row. From the grid the first
## crystals belong to lap zero, even though the cars are still on lap -1.
func row_number(i: int, progress: float) -> int:
	var lap := roundi((progress - gates[i].s) / _path.length)
	return lap * ROW_COUNT + i


func add(kind: KartItems.Kind, owner: int, s: float, lat: float, reach: float, width: float, life: float) -> void:
	var z := Zone.new()
	z.kind = kind
	z.owner = owner
	z.s = _path.wrap_s(s)
	z.lat = lat
	z.reach = reach
	z.width = width
	z.left = life
	zones.append(z)


func advance(dt: float) -> void:
	for i in range(zones.size() - 1, -1, -1):
		var z := zones[i]
		z.left -= dt
		if z.left <= 0.0:
			zones.remove_at(i)
		elif z.kind == K.AVALANCHE:
			z.s = _path.wrap_s(z.s + dt * 92.0)


func cast(kind: KartItems.Kind, number: int, hit: RoadPath.Hit) -> void:
	var s := hit.s
	var life := KartItems.duration(kind)
	match kind:
		K.STORM_CALLER:
			# Rain cannot get through a roof. Aim for the first open
			# section beyond the tunnel if the driver fires inside.
			var target := s + 86
			while target < s + _path.length and _path.flags[_path.sample_index_at(target)] & RoadPath.Flag.TUNNEL:
				target += 8
			add(kind, number, target, 0, 38, 8, life)
		K.AVALANCHE:
			add(kind, number, s + 8, 0, 5, 7, life)
		K.SLIPSTREAM_EXPRESS, K.AURORA:
			for i in 35:
				var at := s + i * 8.0
				var lane := lerpf(hit.lat, _line.offset_at(at), minf(i / 7.0, 1.0))
				add(kind, number, at, lane, 4.1, 2.3 if kind == K.SLIPSTREAM_EXPRESS else 5.5, life)
		K.RAINBOW_RUN, K.SPORE_BLOOM:
			for i in 5:
				var at := s + 30 + i * 49
				add(kind, number, at, _line.offset_at(at), 2.0, 3.3 if kind == K.RAINBOW_RUN else 2.0, life)


func portals(number: int, s: float, lat: float, life: float) -> void:
	add(K.SPACE_FOLD, number, s, lat, 0, 0, life)
	add(K.SPACE_FOLD, number, s + FOLD_DISTANCE, _line.offset_at(s + FOLD_DISTANCE), 0, 0, life)


func wash(s: float) -> void:
	for zone in zones:
		if zone.kind in [K.STORM_CALLER, K.FROST_TRAIL, K.AVALANCHE, K.MOLTEN_HEART] \
				and absf(_path.delta_s(s, zone.s)) < 55:
			zone.left = 0
