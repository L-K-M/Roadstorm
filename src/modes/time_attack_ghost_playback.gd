class_name TimeAttackGhostPlayback
extends RefCounted
## Pure playback for one local Time Attack ghost in display slot 0.
##
## Slot 0 is deliberately fail-soft for stale or incompatible run identity: the
## old ghost is cleared and no ghost is shown. Corrupt bytes and unsupported
## slots remain explicit refusals. Playback never mutates simulation state.

const Ghost := preload("res://src/modes/time_attack_ghost.gd")
const GHOST_SLOT := 0

var _record: Dictionary = {}


## Select the only supported ghost slot. A valid but incompatible identity is
## ignored, including clearing any previously selected ghost. Invalid bytes are
## refused atomically and leave the previous selection unchanged.
func select_ghost(
	p_bytes: PackedByteArray,
	p_identity: Dictionary,
	p_slot: int = GHOST_SLOT
) -> Dictionary:
	if p_slot != GHOST_SLOT:
		return _refuse(Ghost.Refusal.BAD_SLOT, "Time Attack supports one ghost in slot 0 only")
	if not Ghost.valid_identity(p_identity):
		return _refuse(Ghost.Refusal.BAD_SHAPE, "current run identity is invalid")
	var decoded := Ghost.deserialize(p_bytes)
	if not bool(decoded.get("ok", false)):
		return decoded
	if decoded["record"]["identity"] != p_identity:
		_record = {}
		return {"ok": true, "loaded": false, "reason": "incompatible_identity"}
	_record = decoded["record"].duplicate(true)
	return {
		"ok": true,
		"loaded": true,
		"reason": "",
		"identity_sha256": str(_record["identity_sha256"]),
	}


## Sample the selected ghost at an absolute committed-frame coordinate. Values
## between samples interpolate position and shortest-arc orientation. Values
## outside the captured interval clamp to the nearest endpoint and never
## extrapolate. With no compatible ghost, slot 0 simply reports invisible.
func sample_at_frame(p_frame: float, p_slot: int = GHOST_SLOT) -> Dictionary:
	if p_slot != GHOST_SLOT:
		return _refuse(Ghost.Refusal.BAD_SLOT, "Time Attack supports one ghost in slot 0 only")
	if not is_finite(p_frame):
		return _refuse(Ghost.Refusal.BAD_RANGE, "ghost playback frame must be finite")
	if _record.is_empty():
		return {"ok": true, "visible": false, "clamped": false}
	var samples: Array = _record["samples"]
	var start_frame: int = _record["start_frame"]
	var relative := p_frame - float(start_frame)
	var clamped := relative <= 0.0 or relative >= float(samples.size() - 1)
	var lower := 0
	var upper := 0
	var weight := 0.0
	if relative <= 0.0:
		lower = 0
		upper = 0
	elif relative >= float(samples.size() - 1):
		lower = samples.size() - 1
		upper = lower
	else:
		lower = int(floor(relative))
		upper = lower + 1
		weight = relative - float(lower)
	var first: Dictionary = samples[lower]
	var second: Dictionary = samples[upper]
	var origin: Vector3 = first["origin"]
	var orientation: Quaternion = first["orientation"]
	if upper != lower:
		origin = origin.lerp(second["origin"], weight)
		orientation = orientation.slerp(second["orientation"], weight).normalized()
	var transform := Transform3D(Basis(_canonical_orientation(orientation)), origin)
	return {
		"ok": true,
		"visible": true,
		"clamped": clamped,
		"frame": p_frame,
		"lower_frame": int(first["frame"]),
		"upper_frame": int(second["frame"]),
		"weight": weight,
		"transform": transform,
	}


func is_visible() -> bool:
	return not _record.is_empty()


func clear() -> void:
	_record = {}


func _canonical_orientation(p_orientation: Quaternion) -> Quaternion:
	if p_orientation.w < 0.0 or (p_orientation.w == 0.0 and _orientation_is_negative(p_orientation)):
		return -p_orientation
	return p_orientation


func _orientation_is_negative(p_orientation: Quaternion) -> bool:
	if p_orientation.x != 0.0:
		return p_orientation.x < 0.0
	if p_orientation.y != 0.0:
		return p_orientation.y < 0.0
	return p_orientation.z < 0.0


func _refuse(p_code: Ghost.Refusal, p_error: String) -> Dictionary:
	return {"ok": false, "code": p_code, "error": p_error, "code_name": Ghost.REFUSAL_NAMES[p_code]}
