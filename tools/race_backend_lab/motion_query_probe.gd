class_name MotionQueryProbe
extends CarContactWorldProbe
## Typed Jolt resolver probe. Global rather than nested so canonical script
## reloads do not retain native classes through an old resolver script.

var session: RaceWorldPhysics.Session

func cast_hull(
	participant_id: String,
	hull_size_m: Vector3,
	from: Transform3D,
	motion_m: Vector3
) -> CarContactWorldProbe.WorldHit:
	if session == null or session.config.hull_size_m.distance_to(hull_size_m) > 1e-6:
		return null
	var planned := session.query(participant_id, from, motion_m)
	if planned.status != RaceWorldPhysics.Status.PLANNED:
		return null
	var result := CarContactWorldProbe.WorldHit.new()
	var fraction := 1.0
	if planned.proposed_motion_m.length() > MIN_SEGMENT_LENGTH_M:
		fraction = planned.accepted_motion_m.length() / planned.proposed_motion_m.length()
	result.fraction = clampf(fraction, 0.0, 1.0)
	result.normal_world = planned.wall_contact_normal
	return result

const MIN_SEGMENT_LENGTH_M := 1e-9
