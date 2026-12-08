class_name CourseBridgeGround
extends RefCounted

## The ground under bridge spans, shared by the terrain, cliff and tree
## generators through their `bridge_ground` option.
##
## A bridge span is a station range where the road runs on a bridge deck.
## `CourseSceneBaker` takes the spans and the ground height from the bridge
## generator (its runs and its `terrain_reference_y_m`, the plane its piers
## stand on) and hands the same value to the three generators, so they agree
## on where the ground is. A frame row strictly inside a span is lowered: its
## points come down to the ground plane, never up. The rows at a span's two
## end stations are the abutments and stay with the road, so the ground falls
## from the road to the plane over one row interval under each deck end.
## Between rows the lowering is linear in station, as the ribbon between two
## rows is.
##
## The option is a dictionary `{"ground_y_m": float, "spans": [{"from_s":
## float, "to_s": float}, ...]}` or empty (no ground plane, nothing lowered).
## The span list may be empty. Spans must be ordered and disjoint with
## 0 <= from_s < to_s. On a closed table a span may end past the table length
## to run on across the start line. Pure: no scene, file, clock or RNG.

const OPTION_KEY := "bridge_ground"
const KEY_GROUND_Y_M := "ground_y_m"
const KEY_SPANS := "spans"
const SPAN_KEYS: Array = ["from_s", "to_s"]


## Reads and validates an option value for a table of `p_total_length_m`.
## Returns {ok, error, ground: Ground}; `ground` is null on failure.
static func read(p_value: Variant, p_total_length_m: float, p_closed: bool) -> Dictionary:
	var ground := Ground.new()
	ground._total_length_m = p_total_length_m
	ground._closed = p_closed
	if typeof(p_value) != TYPE_DICTIONARY:
		return _fail("%s must be a dictionary" % OPTION_KEY)
	var value: Dictionary = p_value
	if value.is_empty():
		return {"ok": true, "error": "", "ground": ground}
	ground._defined = true
	if value.size() != 2 or not value.has(KEY_GROUND_Y_M) or not value.has(KEY_SPANS):
		return _fail("%s must hold exactly %s and %s" % [OPTION_KEY, KEY_GROUND_Y_M, KEY_SPANS])
	var level: Variant = value[KEY_GROUND_Y_M]
	if not (typeof(level) in [TYPE_INT, TYPE_FLOAT]) or not is_finite(float(level)):
		return _fail("%s.%s must be a finite number" % [OPTION_KEY, KEY_GROUND_Y_M])
	ground._ground_y_m = float(level)
	if typeof(value[KEY_SPANS]) != TYPE_ARRAY:
		return _fail("%s.%s must be an array" % [OPTION_KEY, KEY_SPANS])
	var limit := p_total_length_m * (2.0 if p_closed else 1.0)
	var previous_to := -INF
	for index in range((value[KEY_SPANS] as Array).size()):
		var entry: Variant = (value[KEY_SPANS] as Array)[index]
		var label := "%s.%s[%d]" % [OPTION_KEY, KEY_SPANS, index]
		if typeof(entry) != TYPE_DICTIONARY or (entry as Dictionary).size() != SPAN_KEYS.size() \
				or not (entry as Dictionary).has("from_s") or not (entry as Dictionary).has("to_s"):
			return _fail("%s must hold exactly %s" % [label, str(SPAN_KEYS)])
		var from_value: Variant = entry["from_s"]
		var to_value: Variant = entry["to_s"]
		if not (typeof(from_value) in [TYPE_INT, TYPE_FLOAT]) or not (typeof(to_value) in [TYPE_INT, TYPE_FLOAT]):
			return _fail("%s stations must be numbers" % label)
		var from_s := float(from_value)
		var to_s := float(to_value)
		if not is_finite(from_s) or not is_finite(to_s) or from_s < 0.0 or from_s >= to_s \
				or to_s > limit or from_s > p_total_length_m or from_s < previous_to:
			return _fail("%s needs ordered, disjoint spans with 0 <= from_s < to_s <= %.3f" % [label, limit])
		ground._from_s.append(from_s)
		ground._to_s.append(to_s)
		previous_to = to_s
	return {"ok": true, "error": "", "ground": ground}


static func _fail(p_error: String) -> Dictionary:
	return {"ok": false, "error": p_error, "ground": null}


## A validated bridge ground: the plane height and the lowered station spans.
class Ground extends RefCounted:
	var _defined := false
	var _ground_y_m := 0.0
	# Stations stay in 64-bit floats: an abutment row's station must compare
	# equal to its span end.
	var _from_s := PackedFloat64Array()
	var _to_s := PackedFloat64Array()
	var _total_length_m := 0.0
	var _closed := false

	## False for the empty option: no plane is known and nothing is lowered.
	var defined: bool: get = _get_defined
	var ground_y_m: float: get = _get_ground_y_m
	var span_count: int: get = _get_span_count


	func _get_defined() -> bool:
		return _defined


	func _get_ground_y_m() -> float:
		return _ground_y_m


	func _get_span_count() -> int:
		return _from_s.size()


	## Whether a frame row at station `p_s` lies strictly inside a span.
	func lowers(p_s: float) -> bool:
		for index in _from_s.size():
			if p_s > _from_s[index] and p_s < _to_s[index]:
				return true
			var wrapped := p_s + _total_length_m
			if _closed and wrapped > _from_s[index] and wrapped < _to_s[index]:
				return true
		return false


	## How far a point at station `p_s` between rows `p_a_s` and `p_b_s` is
	## lowered: 0 keeps it with the road, 1 puts it on the plane.
	func weight(p_a_s: float, p_b_s: float, p_s: float) -> float:
		var a := 1.0 if lowers(p_a_s) else 0.0
		var b := 1.0 if lowers(p_b_s) else 0.0
		if a == b:
			return a
		var span := p_b_s - p_a_s
		var t := 0.0 if span <= 0.0 else clampf((p_s - p_a_s) / span, 0.0, 1.0)
		return lerpf(a, b, t)


	## A height lowered by `p_weight` towards `p_below_m` under the plane. A
	## point already below that never moves up.
	func lower(p_y: float, p_weight: float, p_below_m: float) -> float:
		return lerpf(p_y, minf(p_y, _ground_y_m - p_below_m), p_weight)


	func summary() -> Dictionary:
		if not _defined:
			return {}
		var spans := []
		for index in _from_s.size():
			spans.append([_from_s[index], _to_s[index]])
		return {"ground_y_m": _ground_y_m, "spans": spans}
