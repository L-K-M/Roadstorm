class_name RaceMotionProbe
extends CarContactWorldProbe
## Static-only Jolt probe used by RaceMotionTick's single pair-solver call.
##
## Each active car owns an idle RaceWorldPhysics.Session, created at its first
## query. `query()` supplies explicit simulated transforms, consumes its
## one-shot plan and leaves the session reusable. Real bodies never move and
## their engine masks remain zero.
## A missing car, invalid input or failed bounded query returns null and records
## a fault; CarCarResolver treats that answer as fully blocked. The tick then
## refuses the whole transaction before any body commit.

var _sessions := {}
var _hulls := {}
# Active inputs whose session has not been needed yet. Most ticks have no
# car contact and therefore no probe query, so sessions are created on first
# use. Bodies do not move between configure() and the resolver's queries.
var _pending := {}
var _config: RaceWorldPhysics.Config
var query_count := 0
var fault_count := 0

func configure(cars: Array[RaceMotionTick.CarInput], config: RaceWorldPhysics.Config) -> void:
	_sessions.clear()
	_hulls.clear()
	_pending.clear()
	_config = config
	query_count = 0
	fault_count = 0
	for car in cars:
		if not car.active:
			continue
		_pending[car.id] = car
		_hulls[car.id] = car.hull_shape.size

func cast_hull(
	participant_id: String,
	hull_size_m: Vector3,
	from: Transform3D,
	motion_m: Vector3
) -> CarContactWorldProbe.WorldHit:
	query_count += 1
	if _pending.has(participant_id):
		var car: RaceMotionTick.CarInput = _pending[participant_id]
		_sessions[participant_id] = RaceWorldPhysics.Session.new(car.body, car.hull_shape, _config)
		_pending.erase(participant_id)
	if not _sessions.has(participant_id) or not _hulls.has(participant_id):
		fault_count += 1
		return null
	if (_hulls[participant_id] as Vector3).distance_to(hull_size_m) > 1e-6:
		fault_count += 1
		return null
	var session := _sessions[participant_id] as RaceWorldPhysics.Session
	var plan := session.query(participant_id, from, motion_m)
	if plan.status != RaceWorldPhysics.Status.PLANNED:
		fault_count += 1
		return null
	var hit := CarContactWorldProbe.WorldHit.new()
	var proposed_length := plan.proposed_motion_m.length()
	if proposed_length > RaceWorldPhysics.MIN_SEGMENT_LENGTH_M:
		hit.fraction = clampf(plan.accepted_motion_m.length() / proposed_length, 0.0, 1.0)
	else:
		hit.fraction = 1.0
	hit.normal_world = plan.wall_contact_normal
	return hit
