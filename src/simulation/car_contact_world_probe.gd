class_name CarContactWorldProbe
extends RefCounted
## Backend seam for static-world queries. The default instance is an empty
## world. Implementations must be nonmutating and must exclude car hulls,
## because the resolver owns car-car response.
##
## This is a global script rather than a nested resolver class. The canonical
## resource scan reloads every script; backend subclasses of a nested class
## kept the resolver's old script and native classes alive at engine shutdown.

## Static-world sweep answer. `fraction` is the reachable part of the motion
## in [0, 1]; `normal_world` is the blocking surface normal pointing out of the
## geometry, or zero when the backend cannot supply one.
class WorldHit extends RefCounted:
	var fraction := 1.0
	var normal_world := Vector3.ZERO

	func is_hit() -> bool:
		return fraction < 1.0


func cast_hull(
	_participant_id: String,
	_hull_size_m: Vector3,
	_from: Transform3D,
	_motion_m: Vector3
) -> CarContactWorldProbe.WorldHit:
	return CarContactWorldProbe.WorldHit.new()
