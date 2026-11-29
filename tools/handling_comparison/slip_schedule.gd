class_name HandlingSlipSchedule
extends RefCounted
## Deterministic slip-holding drift schedule for the M1.3 handling comparison.
##
## The schedule reuses the committed `HandlingDriftSchedule` sliding-mode
## steering law (a bounded bang-bang bearing pursuit that tracks the authored
## corner) and adds a closed-loop slip overlay: a proportional countersteer
## term that drives the committed `CarState.slip_deg()` toward a target inside
## the authored 12-40 degree useful band. The overlay is bounded so the path
## law keeps authority and the car stays on the authored road.
##
## The schedule carries no car coefficient. All three starters receive the
## same window, target and gains; only their committed state, and therefore
## their own tuning, makes the resulting command traces differ. Repeated runs
## with the same state produce the same command.
##
## The window plan is the drift schedule's plan plus the signed target slip.
## The sign follows the authored turn: `slip_deg()` is positive when the
## velocity points right of the nose, so a left-hand corner (turn sign -1)
## targets positive slip and a right-hand corner targets negative slip.

const SCHEDULE_ID := &"handling_comparison.slip_hold"
const SCHEDULE_VERSION := "1.0.0"

## Target absolute slip angle inside the authored 12-40 degree useful band
## (docs/GAME_DESIGN.md:24, docs/BENCHMARKS.md drifting).
const TARGET_SLIP_DEG := 20.0
## Proportional countersteer gain, normalized steer per degree of signed slip
## error. Chosen so the overlay stays well below the sliding-mode magnitude
## and the car remains on the authored road.
const SLIP_STEER_GAIN_PER_DEG := 0.01
## Bound on the slip overlay. The sliding-mode base steers at
## `HandlingDriftSchedule.STEER_LEVEL` (0.6), so a 0.2 overlay keeps |steer|
## above the drift model's 0.2 unwind threshold in both directions.
const SLIP_STEER_MAX := 0.2

const DriftScheduleScript := preload(
	"res://tools/handling_comparison/drift_schedule.gd"
)
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")

var _entry_station_m := 0.0
var _exit_station_m := 0.0
var _target_slip_deg := 0.0
var _drift_schedule = null


## Build the immutable window plan for one fixture path. The plan is the
## committed drift plan plus the signed target slip; it is derived from
## authored stations and the path tangent, never from a car's state or tuning.
static func make_plan(
	path,
	corner_entry_station_m: float,
	corner_exit_station_m: float
) -> Dictionary:
	var drift_plan: Dictionary = DriftScheduleScript.make_plan(
		path, corner_entry_station_m, corner_exit_station_m
	)
	var turn_sign := int(drift_plan.get("initial_steer_sign", -1))
	var plan := drift_plan.duplicate(true)
	plan["schedule_id"] = SCHEDULE_ID
	plan["schedule_version"] = SCHEDULE_VERSION
	plan["target_slip_deg"] = -float(turn_sign) * TARGET_SLIP_DEG
	return plan


func _init(plan: Dictionary) -> void:
	_entry_station_m = float(plan.get("entry_station_m", 0.0))
	_exit_station_m = float(plan.get("exit_station_m", 0.0))
	_target_slip_deg = float(plan.get("target_slip_deg", -TARGET_SLIP_DEG))
	_drift_schedule = DriftScheduleScript.new(plan)


## One schedule decision for a committed follower decision at `station_m`.
## Returns the drift schedule's command with the bounded slip overlay added
## while the drift window is active. The overlay is a proportional
## countersteer term on the signed slip error; it is zero at the target and
## saturates at `SLIP_STEER_MAX`.
func command_from_state(state, decision, station_m: float):
	if decision == null or not decision.accepted or decision.command == null:
		return null
	var base = _drift_schedule.command_from_decision(decision, station_m)
	if base == null:
		return null
	if station_m < _entry_station_m or station_m >= _exit_station_m:
		return base
	var slip := 0.0
	if state != null and state is CarState:
		slip = float(state.slip_deg())
	var error := slip - _target_slip_deg
	var overlay := clampf(
		SLIP_STEER_GAIN_PER_DEG * error, -SLIP_STEER_MAX, SLIP_STEER_MAX
	)
	var steer := clampf(float(base.steer) + overlay, -1.0, 1.0)
	return DriverCommandScript.create(
		steer, base.throttle, base.brake, base.handbrake, false, false
	)
