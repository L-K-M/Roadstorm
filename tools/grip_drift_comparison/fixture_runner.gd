extends RefCounted
## One J39 fixture run on either motion path, with per-tick measurement.
##
## Paths:
##   * `Backend.MOTOR` is a lab-owned world-frame integration of the committed
##     pure kernels: `DriftPhaseModel.propose`, the DriveLab surge episode curve
##     and `ArcadeMotor.propose` each tick, with no physics body. It applies the
##     route curvature to the motor exactly like a body would, so it is not the
##     route-local `RaceSimulation` kinematic backend (which never rotates the
##     car by route curvature).
##   * `Backend.JOLT` drives the committed `DriveLab` scene: its own
##     `DriftPhaseModel` state, surge episode and `MotorBodyAdapter` commit into
##     a Jolt `CharacterBody3D`. The lab acts as the surface coordinator by
##     assigning `lab.tuning` per tick.
##
## Surge trigger: both paths grant on the drift model's clean steering-unwind
## exit (DriveLab `controlled_surge_test`). `SurgePolicy` qualification is
## evaluated alongside as a shadow verdict in two slip-sign conventions so the
## report can show whether the policy would grant.

const MotorScript := preload("res://src/simulation/arcade_motor.gd")
const PhaseScript := preload("res://src/simulation/drift_phase_model.gd")
const SurgePolicyScript := preload("res://src/simulation/surge_policy.gd")
const CarStateScript := preload("res://src/simulation/car_state.gd")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const DriveLabScript := preload("res://src/laboratory/drive_lab.gd")
const ControllerScript := preload("res://tools/grip_drift_comparison/style_controller.gd")

enum Backend { MOTOR, JOLT }

const DT := 1.0 / 60.0
const HULL_HALF_WIDTH_M := 0.9
const HULL_HALF_LENGTH_M := 1.9
const SPIN_SLIP_DEG := 65.0
const NEXT_DISTANCE_M := 100.0
const SURGE_SAMPLE_S: Array = [0.5, 1.0, 2.0]
const SURGE_DURATION_S := 0.5
const SURGE_COOLDOWN_S := 2.0
const ZONE_LEAD_M := 20.0
const ZONE_TRAIL_M := 30.0
const DRIVE_LAB_SCENE := "res://scenes/laboratory/drive_lab.tscn"
const HULL_REST_CLEARANCE_M := 0.02
## A run whose hull is this far past the road edge is abandoned as unclean.
const HOPELESS_MARGIN_M := -3.0
## Tick budget: the whole track (with runoff) at this average speed.
const BUDGET_MIN_SPEED_M_S := 6.0


## Inputs of one run. `perturbation` is `Vector3(lateral_m, heading_deg,
## speed_m_s)` applied identically to both styles of a pair.
class RunSpec extends RefCounted:
	var track = null
	var line = null
	var style := 0
	var a_param := 0.0
	var tuning: MotorScript.MotorTuning = null
	var drift_tuning: PhaseScript.Tuning = null
	var surge_delta_m_s := 0.0
	var surface_table: Dictionary = {}
	var perturbation := Vector3.ZERO
	var backend := 0
	## Road-plane origin of the track start (JOLT only).
	var origin_m := Vector2.ZERO
	var jolt_qualification_context := false
	var max_ticks := 9000


## Shadow surge episode mirroring DriveLab `_advance_surge()` in controlled
## (clean-exit) mode. Used by the MOTOR path; DriveLab owns its own.
class SurgeEpisode extends RefCounted:
	var delta := 0.0
	var active := false
	var since := 0.0
	var cumulative := 0.0
	var cooldown_remaining := 0.0
	var triggers := 0
	var trigger_tick := -1

	func advance(event: int, tick: int) -> float:
		if delta <= 0.0:
			return 0.0
		cooldown_remaining = maxf(0.0, cooldown_remaining - DT)
		var qualify := (
			event == PhaseScript.Event.STEERING_UNWIND_RECOVERY
			or event == PhaseScript.Event.LOW_SPEED_RECOVERY
		)
		if not active and cooldown_remaining <= 0.0 and qualify:
			active = true
			since = 0.0
			cooldown_remaining = SURGE_COOLDOWN_S
			triggers += 1
			trigger_tick = tick
			cumulative = MotorScript.surge_grant_m_s(delta, SURGE_DURATION_S, 0.0, 0.0)
			return cumulative
		if not active:
			return 0.0
		since += DT
		var total := MotorScript.surge_grant_m_s(delta, SURGE_DURATION_S, 0.0, since)
		var grant := maxf(0.0, total - cumulative)
		cumulative = total
		if since >= SURGE_DURATION_S:
			active = false
		return grant


## Per-run measurement shared by both paths.
class Recorder extends RefCounted:
	var spec: RunSpec
	var track = null
	var index := 0
	var station := 0.0
	var tick := 0
	var finished := false
	var finish_time_s := NAN
	var stop_reason := "budget_exhausted"
	var nonfinite := false
	var refused := false
	var min_margin_m := INF
	var min_margin_station_m := NAN
	## Signed lateral offset (positive right of the centerline) at the minimum margin.
	var min_margin_lateral_m := NAN
	var max_lateral_m := 0.0
	var contact_ticks := 0
	var wall_ticks := 0
	var max_abs_slip_deg := 0.0
	var spin := false
	var min_speed := INF
	var max_speed := 0.0
	var gates: Dictionary = {}
	var speeds: PackedFloat64Array = PackedFloat64Array()
	var positions: PackedVector2Array = PackedVector2Array()
	var headings: PackedFloat64Array = PackedFloat64Array()
	var stations: PackedFloat64Array = PackedFloat64Array()
	var phases: PackedInt32Array = PackedInt32Array()
	var slips: PackedFloat64Array = PackedFloat64Array()
	var events: Array = []
	var shadow_policy_corrected := SurgePolicyScript.State.new()
	var shadow_policy_drivelab := SurgePolicyScript.State.new()
	var shadow_grants_corrected: Array = []
	var shadow_grants_drivelab: Array = []
	var shadow_reasons_corrected: Array = []
	var surge_triggers := 0
	var surge_trigger_tick := -1
	var surge_cumulative := 0.0
	var next_measure_s := NAN
	var next_measure_start_time := NAN
	var next_measure_time_s := NAN
	var drift_exit_tick := -1
	var drift_exit_station := NAN
	var drift_exit_distance_mark := NAN
	var travelled := 0.0
	var drift_next_100m_time_s := NAN

	func setup(p_spec: RunSpec) -> void:
		spec = p_spec
		track = p_spec.track
		var last_corner: Dictionary = track.corners[track.corners.size() - 1]
		next_measure_s = float(last_corner["exit_s_m"])

	## Record a committed tick. `prev_station` is the station before it.
	func record(state: CarState, phase: int, event: int, slip_deg: float, drift_sign: int, contact: bool, wall: bool) -> void:
		tick += 1
		if state == null or not state.is_finite():
			nonfinite = true
			stop_reason = "nonfinite_state"
			return
		var previous_station := station
		var previous_position := positions[positions.size() - 1] if positions.size() > 0 else state.position_m
		var projected: Array = track.project(state.position_m, index)
		if not is_finite(float(projected[0])):
			nonfinite = true
			stop_reason = "nonfinite_projection"
			return
		station = float(projected[0])
		var lateral := float(projected[1])
		index = int(projected[2])
		var relative := wrapf(state.heading_rad - float(track.heading_at(station)), -PI, PI)
		var extent := HULL_HALF_WIDTH_M * absf(cos(relative)) + HULL_HALF_LENGTH_M * absf(sin(relative))
		var margin := float(track.half_width_at(station)) - absf(lateral) - extent
		if station <= float(track.finish_s_m) + 50.0:
			if margin < min_margin_m:
				min_margin_m = margin
				min_margin_station_m = station
				min_margin_lateral_m = lateral
			max_lateral_m = maxf(max_lateral_m, absf(lateral))
		var speed := state.speed_m_s()
		min_speed = minf(min_speed, speed)
		max_speed = maxf(max_speed, speed)
		if contact:
			contact_ticks += 1
		if wall:
			wall_ticks += 1
		var step := (state.position_m - previous_position).length()
		travelled += step
		speeds.append(speed)
		positions.append(state.position_m)
		headings.append(state.heading_rad)
		stations.append(station)
		phases.append(phase)
		slips.append(slip_deg)
		if phase == PhaseScript.Phase.SUSTAINED or phase == PhaseScript.Phase.ENTRY:
			max_abs_slip_deg = maxf(max_abs_slip_deg, absf(slip_deg))
			if absf(slip_deg) > SPIN_SLIP_DEG:
				spin = true
		if event != PhaseScript.Event.NONE:
			events.append({"tick": tick, "event": event, "station_m": station})
			if event == PhaseScript.Event.STEERING_UNWIND_RECOVERY:
				# The last clean exit is the measured one; each exit restarts it.
				drift_exit_tick = tick
				drift_exit_station = station
				drift_exit_distance_mark = travelled
				drift_next_100m_time_s = NAN
		if is_finite(drift_exit_distance_mark) and is_nan(drift_next_100m_time_s):
			var since := travelled - drift_exit_distance_mark
			if since >= NEXT_DISTANCE_M and step > 1e-12:
				var blend := clampf((NEXT_DISTANCE_M - (since - step)) / step, 0.0, 1.0)
				drift_next_100m_time_s = (float(tick - drift_exit_tick - 1) + blend) * DT
		# Gates: corner entry/exit and finish, sub-tick interpolated.
		for corner in track.corners:
			_gate(String(corner["id"]) + ".entry", float(corner["entry_s_m"]), previous_station, speed)
			_gate(String(corner["id"]) + ".exit", float(corner["exit_s_m"]), previous_station, speed)
		_gate("finish", float(track.finish_s_m), previous_station, speed)
		_gate("next100", next_measure_s + NEXT_DISTANCE_M, previous_station, speed)
		if not finished and gates.has("finish"):
			finished = true
			finish_time_s = float(gates["finish"]["time_s"])
		# Shadow SurgePolicy verdicts in two slip-sign conventions.
		var zone: Dictionary = track.corner_zone(station, ZONE_LEAD_M, ZONE_TRAIL_M)
		var forward := maxf(0.0, station - previous_station)
		var valid := margin >= 0.0
		var base := {
			"lap": 0, "turn_key": String(zone.get("id", "")), "zone_sign": int(zone.get("sign", 0)),
			"grounded": state.grounded, "speed": speed, "drift_sign": drift_sign,
			"contact": contact, "reset": false, "immunity": false, "phase": phase,
			"event": event, "forward_travel": forward, "valid_travel": valid,
			"course_heading": rad_to_deg(float(track.heading_at(station))),
		}
		var corrected := base.duplicate()
		corrected["slip_deg"] = -slip_deg
		var as_drivelab := base.duplicate()
		as_drivelab["slip_deg"] = slip_deg
		var c_decision: Dictionary = SurgePolicyScript.evaluate(shadow_policy_corrected, corrected, DT)
		shadow_policy_corrected = c_decision["state"]
		if bool(c_decision.get("grant", false)):
			shadow_grants_corrected.append({"tick": tick, "turn": corrected["turn_key"]})
		var reason := String(c_decision.get("reason", ""))
		if not reason.is_empty():
			shadow_reasons_corrected.append({"tick": tick, "reason": reason, "turn": corrected["turn_key"]})
		var d_decision: Dictionary = SurgePolicyScript.evaluate(shadow_policy_drivelab, as_drivelab, DT)
		shadow_policy_drivelab = d_decision["state"]
		if bool(d_decision.get("grant", false)):
			shadow_grants_drivelab.append({"tick": tick, "turn": as_drivelab["turn_key"]})

	func _gate(name: String, gate_s: float, previous_station: float, speed: float) -> void:
		if gates.has(name):
			return
		if previous_station < gate_s and station >= gate_s:
			var span := station - previous_station
			var blend := clampf((gate_s - previous_station) / span, 0.0, 1.0) if span > 0.0 else 1.0
			gates[name] = {"tick": tick, "time_s": (float(tick - 1) + blend) * DT, "speed_m_s": speed}

	func done() -> bool:
		if nonfinite or refused:
			return true
		if min_margin_m < HOPELESS_MARGIN_M:
			# Far off the road: the run is unclean whatever happens next.
			stop_reason = "off_road_abandoned"
			return true
		return gates.has("finish") and gates.has("next100") and (
			drift_exit_tick < 0 or tick >= drift_exit_tick + 125
		) and tick >= _last_needed_tick()

	func _last_needed_tick() -> int:
		if surge_trigger_tick >= 0:
			return surge_trigger_tick + 121
		return 0

	func speed_after(tick_mark: int, offset_s: float) -> float:
		var i := tick_mark - 1 + int(round(offset_s * 60.0))
		return speeds[i] if i >= 0 and i < speeds.size() else NAN


## SHA-256 over the committed per-tick trace: position, heading, speed,
## station, drift phase and slip. Equal digests mean identical runs.
static func _trace_digest(recorder: Recorder) -> String:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	for bytes in [
		recorder.positions.to_byte_array(), recorder.headings.to_byte_array(),
		recorder.speeds.to_byte_array(), recorder.stations.to_byte_array(),
		recorder.phases.to_byte_array(), recorder.slips.to_byte_array(),
	]:
		var chunk: PackedByteArray = bytes
		if not chunk.is_empty():
			ctx.update(chunk)
	return ctx.finish().hex_encode()


static func tick_budget(spec: RunSpec) -> int:
	var budget := int(ceil(float(spec.track.total_s_m) / BUDGET_MIN_SPEED_M_S * 60.0))
	return mini(spec.max_ticks, budget)


static func make_tick0_state(spec: RunSpec) -> CarState:
	var track = spec.track
	var state := CarStateScript.new()
	var lateral := spec.perturbation.x
	var start: Vector2 = track.position(0) + track.normal_right(0) * lateral
	state.position_m = start
	state.heading_rad = float(track.heading[0]) + deg_to_rad(spec.perturbation.y)
	var speed: float = float(track.entry_speed_m_s) + spec.perturbation.z
	state.velocity_m_s = state.forward_vector() * speed
	state.grounded = true
	return state


static func tuning_for_surface(spec: RunSpec, station: float) -> MotorScript.MotorTuning:
	var response: Vector2 = spec.track.surface_response(station, spec.surface_table)
	if response.x == 1.0 and response.y == 0.0:
		return spec.tuning
	return spec.tuning.for_surface(response.x, response.y)


## MOTOR path: synchronous world-frame kernel integration.
static func run_motor(spec: RunSpec) -> Dictionary:
	var controller := ControllerScript.new()
	controller.setup(spec.style, spec.track, spec.line, spec.a_param)
	var recorder := Recorder.new()
	recorder.setup(spec)
	var state := make_tick0_state(spec)
	var drift_state := PhaseScript.State.new()
	var phase: int = PhaseScript.Phase.GRIP
	var surge := SurgeEpisode.new()
	surge.delta = spec.surge_delta_m_s
	var last_event: int = PhaseScript.Event.NONE
	var surge_grant_total := 0.0
	for tick in range(tick_budget(spec)):
		var command: DriverCommand = controller.decide(state, recorder.station, phase, tick)
		if command == null:
			recorder.refused = true
			recorder.stop_reason = "controller_refused"
			break
		var proposal = PhaseScript.propose(state, command, drift_state, spec.drift_tuning, DT, 0.0)
		var blend := 0.0
		var stability := 1.0
		var event: int = PhaseScript.Event.NONE
		if proposal != null:
			blend = proposal.drift_blend
			stability = proposal.stability_factor
			event = proposal.event
		var grant := surge.advance(event, tick + 1) if proposal != null else 0.0
		surge_grant_total += grant
		var tuning := tuning_for_surface(spec, recorder.station)
		if tuning == null:
			recorder.refused = true
			recorder.stop_reason = "surface_transform_refused"
			break
		var motion = MotorScript.propose(state, command, tuning, DT, blend, stability, grant)
		if motion == null:
			recorder.refused = true
			recorder.stop_reason = "motor_refused"
			break
		state = motion.state
		var slip := state.slip_deg()
		var drift_sign := 0
		if proposal != null:
			drift_state = proposal.state
			phase = proposal.phase
			drift_sign = proposal.drift_sign
		recorder.record(state, phase, event, slip, drift_sign, false, false)
		recorder.surge_triggers = surge.triggers
		recorder.surge_trigger_tick = surge.trigger_tick
		recorder.surge_cumulative = surge.cumulative
		if recorder.done():
			if recorder.stop_reason == "budget_exhausted":
				recorder.stop_reason = "complete"
			break
	return summarize(spec, recorder, controller)


## JOLT path: committed DriveLab scene, one awaited physics frame per tick.
static func run_jolt(spec: RunSpec, holder: Node) -> Dictionary:
	var controller := ControllerScript.new()
	controller.setup(spec.style, spec.track, spec.line, spec.a_param)
	var recorder := Recorder.new()
	recorder.setup(spec)
	var packed: PackedScene = load(DRIVE_LAB_SCENE)
	var lab = packed.instantiate()
	if not lab.configure(spec.tuning, lab.make_laboratory_config(), []):
		lab.free()
		recorder.refused = true
		recorder.stop_reason = "drive_lab_configure_refused"
		return summarize(spec, recorder, controller)
	holder.add_child(lab)
	var tree := holder.get_tree()
	for _i in 6:
		await tree.physics_frame
	lab.set_auto_tick(false)
	lab.drift_tuning = spec.drift_tuning.copy()
	lab.surge_tuning.delta_m_s = spec.surge_delta_m_s
	lab.controlled_surge_test = not spec.jolt_qualification_context
	var local := make_tick0_state(spec)
	var start_road: Vector2 = spec.origin_m + local.position_m
	lab.state.position_m = start_road
	lab.state.heading_rad = local.heading_rad
	lab.state.velocity_m_s = local.velocity_m_s
	lab.state.grounded = true
	lab.state.reverse_engaged = false
	lab.state.reverse_hold_s = 0.0
	lab.start_position_m = start_road
	var support_y: float = lab.hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	var world_start: Vector3 = AdapterScript.road_vector_to_world(start_road)
	lab.body.global_transform = Transform3D(
		AdapterScript.basis_from_heading(local.heading_rad),
		Vector3(world_start.x, support_y, world_start.z)
	)
	await tree.physics_frame
	var previous_station := 0.0
	for tick in range(tick_budget(spec)):
		if lab.failed or lab.halted:
			recorder.refused = true
			recorder.stop_reason = "drive_lab_" + ("failed: " + str(lab.failure_reason) if lab.failed else "halted: " + str(lab.halt_reason))
			break
		var committed: CarState = lab.state.copy()
		committed.position_m -= spec.origin_m
		var command: DriverCommand = controller.decide(committed, recorder.station, int(lab.drift_phase), tick)
		if command == null:
			recorder.refused = true
			recorder.stop_reason = "controller_refused"
			break
		lab.tuning = tuning_for_surface(spec, recorder.station)
		lab.set_measurement_axis(lab.state.forward_vector(), lab.state.position_m)
		if spec.jolt_qualification_context:
			var zone: Dictionary = spec.track.corner_zone(recorder.station, ZONE_LEAD_M, ZONE_TRAIL_M)
			lab.qualification_turn_context = {
				"lap": 0, "turn_key": String(zone.get("id", "")), "zone_sign": int(zone.get("sign", 0)),
				"forward_travel_m": maxf(0.0, recorder.station - previous_station),
				"valid_travel": recorder.min_margin_m >= 0.0 or recorder.tick == 0,
				"course_heading_deg": rad_to_deg(float(spec.track.heading_at(recorder.station))),
			}
		previous_station = recorder.station
		var result = lab.step_once(command)
		if result == null or int(result.status) != int(AdapterScript.Status.COMMITTED):
			recorder.refused = true
			recorder.stop_reason = "adapter_refused"
			break
		var post: CarState = lab.state.copy()
		post.position_m -= spec.origin_m
		recorder.record(post, int(lab.drift_phase), int(lab.drift_event), float(lab.drift_slip_deg), int(lab.drift_sign), bool(result.contact), bool(result.wall_contact))
		var surge_telemetry: Dictionary = lab.get_surge_telemetry()
		var triggers := int(surge_telemetry.get("triggers", 0))
		if triggers > recorder.surge_triggers:
			recorder.surge_trigger_tick = recorder.tick
		recorder.surge_triggers = triggers
		recorder.surge_cumulative = float(surge_telemetry.get("cumulative_grant_m_s", 0.0))
		if recorder.done():
			if recorder.stop_reason == "budget_exhausted":
				recorder.stop_reason = "complete"
			break
		await tree.physics_frame
	lab.queue_free()
	for _i in 4:
		await tree.physics_frame
	return summarize(spec, recorder, controller)


static func summarize(spec: RunSpec, recorder: Recorder, controller) -> Dictionary:
	var track = spec.track
	var corner_reports: Array = []
	var drift_corners_ok := true
	for corner_i in track.corners.size():
		var corner: Dictionary = track.corners[corner_i]
		var entry: Dictionary = recorder.gates.get(String(corner["id"]) + ".entry", {})
		var exit: Dictionary = recorder.gates.get(String(corner["id"]) + ".exit", {})
		var sustained_abs: Array = []
		var in_band := 0
		var lo_s := float(corner["entry_s_m"]) - ZONE_LEAD_M
		var hi_s := float(corner["exit_s_m"]) + ZONE_TRAIL_M
		for i in recorder.phases.size():
			var st := float(recorder.stations[i])
			if st < lo_s or st > hi_s:
				continue
			if recorder.phases[i] == PhaseScript.Phase.SUSTAINED:
				var a := absf(float(recorder.slips[i]))
				sustained_abs.append(a)
				if a >= 12.0 and a <= 40.0:
					in_band += 1
		sustained_abs.sort()
		var log_entry: Dictionary = {}
		if spec.style == ControllerScript.Style.DRIFT:
			for item in controller.drift_log:
				if String(item.get("corner", "")) == String(corner["id"]):
					log_entry = item
		var entered: bool = not log_entry.is_empty() and not bool(log_entry.get("missed", false))
		var recovered := log_entry.has("recovery_tick")
		if spec.style == ControllerScript.Style.DRIFT and (not entered or not recovered or sustained_abs.size() < 30):
			drift_corners_ok = false
		corner_reports.append({
			"id": corner["id"], "fixture_id": corner.get("fixture_id", ""),
			"sign": corner["sign"],
			"entry_time_s": entry.get("time_s", NAN), "exit_time_s": exit.get("time_s", NAN),
			"corner_time_s": float(exit.get("time_s", NAN)) - float(entry.get("time_s", NAN)),
			"entry_speed_m_s": entry.get("speed_m_s", NAN), "exit_speed_m_s": exit.get("speed_m_s", NAN),
			"sustained_ticks": sustained_abs.size(), "band_ticks": in_band,
			"band_fraction": float(in_band) / float(sustained_abs.size()) if sustained_abs.size() > 0 else 0.0,
			"slip_min_deg": sustained_abs[0] if sustained_abs.size() > 0 else NAN,
			"slip_median_deg": _median_sorted(sustained_abs),
			"slip_max_deg": sustained_abs[sustained_abs.size() - 1] if sustained_abs.size() > 0 else NAN,
			"drift_entered": entered, "drift_recovered": recovered,
			"drift_log": log_entry,
		})
	var last_exit: Dictionary = recorder.gates.get(String(track.corners[track.corners.size() - 1]["id"]) + ".exit", {})
	var next_gate: Dictionary = recorder.gates.get("next100", {})
	var clean := (
		recorder.finished
		and not recorder.nonfinite
		and not recorder.refused
		and recorder.min_margin_m >= 0.0
		and recorder.contact_ticks == 0
		and recorder.wall_ticks == 0
		and not recorder.spin
		and (spec.style == ControllerScript.Style.GRIP or drift_corners_ok)
	)
	var failure := ""
	if not clean:
		if recorder.nonfinite:
			failure = "nonfinite"
		elif recorder.refused:
			failure = recorder.stop_reason
		elif recorder.min_margin_m < 0.0:
			failure = "off_corridor"
		elif not recorder.finished:
			failure = "not_finished"
		elif recorder.spin:
			failure = "spin"
		elif recorder.contact_ticks > 0 or recorder.wall_ticks > 0:
			failure = "contact"
		else:
			failure = "drift_incomplete"
	var surge_samples := {}
	var mark := recorder.drift_exit_tick
	for offset in SURGE_SAMPLE_S:
		surge_samples["%.1f" % offset] = recorder.speed_after(mark, offset) if mark >= 0 else NAN
	return {
		"track": track.track_id, "style": "grip" if spec.style == ControllerScript.Style.GRIP else "drift",
		"backend": "motor" if spec.backend == Backend.MOTOR else "jolt",
		"a_param": spec.a_param, "line_usage": spec.line.usage,
		"surge_delta_m_s": spec.surge_delta_m_s,
		"perturbation": [spec.perturbation.x, spec.perturbation.y, spec.perturbation.z],
		"clean": clean, "failure": failure, "stop_reason": recorder.stop_reason,
		"trace_sha256": _trace_digest(recorder),
		"min_margin_station_m": recorder.min_margin_station_m,
		"min_margin_lateral_m": recorder.min_margin_lateral_m,
		"finished": recorder.finished, "elapsed_s": recorder.finish_time_s,
		"ticks": recorder.tick, "min_margin_m": recorder.min_margin_m,
		"max_lateral_m": recorder.max_lateral_m,
		"contact_ticks": recorder.contact_ticks, "wall_ticks": recorder.wall_ticks,
		"max_abs_slip_deg": recorder.max_abs_slip_deg, "spin": recorder.spin,
		"min_speed_m_s": recorder.min_speed if recorder.min_speed != INF else NAN,
		"max_speed_m_s": recorder.max_speed,
		"exit_speed_m_s": last_exit.get("speed_m_s", NAN),
		"next_100m_s": float(next_gate.get("time_s", NAN)) - float(last_exit.get("time_s", NAN)),
		"corners": corner_reports,
		"drift_exit_tick": recorder.drift_exit_tick,
		"drift_next_100m_s": recorder.drift_next_100m_time_s,
		"surge_triggers": recorder.surge_triggers, "surge_trigger_tick": recorder.surge_trigger_tick,
		"surge_cumulative_m_s": recorder.surge_cumulative,
		"speed_after_exit_m_s": surge_samples,
		"shadow_policy_grants_corrected_sign": recorder.shadow_grants_corrected.size(),
		"shadow_policy_grants_drivelab_sign": recorder.shadow_grants_drivelab.size(),
		"shadow_policy_last_reason": recorder.shadow_reasons_corrected.back() if not recorder.shadow_reasons_corrected.is_empty() else {},
	}


static func _median_sorted(values: Array) -> float:
	if values.is_empty():
		return NAN
	var mid := values.size() / 2
	if values.size() % 2 == 1:
		return float(values[mid])
	return (float(values[mid - 1]) + float(values[mid])) * 0.5
