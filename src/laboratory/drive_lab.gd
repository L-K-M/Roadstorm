class_name DriveLab
extends Node3D
## One-car driving laboratory on the committed M1.2 handling lab's asphalt
## 500 m straight.
##
## The laboratory owns exactly one `CharacterBody3D` with a `BoxShape3D` hull
## that matches `MotorBodyAdapter.Config.hull_size_m`, one visible graybox
## mesh, one `CameraRig` chase instance and one `SpeedHud` instance under its
## own `CanvasLayer`. Every physics tick it samples one command (scripted
## schedule or minimal keyboard), calls `MotorBodyAdapter.step()` exactly once,
## commits the returned `CarState` and leaves the visual pose on the committed
## body transform. There is no second integration path: a refusal halts the run
## and paints the hull red.
##
## Presentation wiring (M1.5 slice): the committed components are instantiated
## into the real node tree instead of being merely preloaded. The HUD is the
## committed `scenes/ui/speed_hud.tscn` under one `CanvasLayer` owned by this
## laboratory, and it is refreshed only from a committed `CarState`. The camera
## rig is the committed `CameraRig`, whose single `Camera3D` follows the body.
## Keyboard mode adds two presentation controls: `C` cycles the camera mode and
## `Shift` is a momentary rear view. Scripted and headless mode never reads GUI
## input at all. Presentation actions never call the adapter, never write
## simulation or body state and never create a second viewport or camera.
##
## Keyboard focus-loss lifecycle: a key released while the window is unfocused
## never reaches `_unhandled_input()`, so every held keyboard level is dropped and
## rear view is released on Godot focus loss. A fresh press after refocus
## registers normally; scripted and headless command isolation is unchanged.
##
## Audio feedback (M1.5 slice): exactly one committed `VehicleFeedbackPlayer`
## child is built once, set up on entrance and started parked at idle. After a
## successful `MotorBodyAdapter.step()` commit it applies the committed
## `CarState` and the accepted normalized command only; the component never
## writes simulation state and this laboratory never calls the adapter for
## audio. An apply refusal is counted and reported, never fatal. Reconfiguring
## keeps the same single component and its two voices; teardown frees them with
## the laboratory. Headless dummy audio proves node ownership, stream stability
## and mapped values only, never audible quality.
##
## Drift-phase ownership (M1.3 DriveLab integration slice): the laboratory owns
## exactly one `DriftPhaseModel.State` and one laboratory `DriftPhaseModel.Tuning`.
## Once per committed tick, before the adapter step, it proposes the next drift
## state from the committed `CarState`, the sampled command, the prior drift
## state and the previous tick's measured contact speed loss, then forwards the
## returned `drift_blend`/`stability_factor` to `MotorBodyAdapter.step`. A refused
## proposal leaves the prior drift state and the neutral motor input unchanged.
## Phase, blend, stability factor, slip and transition event are recorded as
## per-tick telemetry. The HUD cue is deliberately still the conservative `GRIP`
## placeholder: drift cue presentation is M1.5 work, and no qualifying claim is
## made here. Audio is wired structurally and numerically only: nothing here
## claims audible sound quality, visual readability or M1.5/M1 acceptance.
##
## Surge ownership (M1.3 DriveLab wiring slice): the laboratory owns exactly
## one surge episode and one `SurgeTuning`. Once per committed tick, before the
## adapter step, it advances the episode and forwards the per-tick grant to
## `MotorBodyAdapter.step`. A clean drift exit (steering unwind or low speed)
## starts a surge when the retrigger cooldown has elapsed and the delta is
## positive. The pure `ArcadeMotor.surge_grant_m_s` curve is sampled with a
## zero start gate and differenced into the per-tick increment, because the
## design's 2 s cooldown is a post-trigger lockout, not a delay before the
## exit boost (docs/GAME_DESIGN.md:31, docs/BENCHMARKS.md:34). A refused drift
## proposal or a nonpositive delta leaves the episode unchanged. Active flag,
## per-tick and cumulative grant, time since trigger, cooldown remaining and
## trigger count are recorded in the drift log and `get_surge_telemetry()`.
## This is a bounded wiring seam, not M1.3/M1.7 acceptance: qualification,
## candidate comparison and the BENCHMARKS surge-on/off measurement are later
## slices.
##
## Scope: flat-ground one-car integration only. The drift phase is owned and
## fed to the motor, but ground adhesion, jumps, car-car contact, full input
## routing, reset placement, surface modifiers and race progress are explicitly
## out of scope. No M1 acceptance result is claimed.
##
## Spawn heading: `HandlingLabBuilder` headings grow toward local left
## (`_forward()` is `(-sin h, 0, -cos h)`), while `CarState` and
## `MotorBodyAdapter` headings grow toward local right (`nose_forward_world()`
## is `(sin h, 0, -cos h)`). The authored bay yaw is therefore converted once at
## each spawn input (marker metadata, then manifest fallback) so the committed
## state and the installed body basis both point along the authored bay forward.
## An authored zero yaw stays exactly positive zero.
##
## Course station: the straight has a fixed authored axis, established once at
## spawn from whichever input supplied the heading. `get_road_station_m()` and
## both course limits project road-plane displacement onto that axis, so a
## rotated bay measures travel along its own forward rather than along world
## road +y. A zero-yaw spawn produces the exact axis `(0, 1)`, which keeps the
## original y-difference arithmetic bit-for-bit unchanged.
##
## Automatic-gearbox integration (M1.1 bounded slice): exactly one
## `AutomaticGearbox` instance owns gear indication. Every accepted
## `MotorBodyAdapter` COMMITTED tick retains the canonical gearbox state, then
## proposes exactly once from that committed physical `CarState` at fixed `DT`,
## mirrors the canonical gear into the published `CarState`, and only then
## advances the published pair, telemetry, presentation and audio. A proposal,
## mirror, mirrored-agreement or committed-state refusal is an atomic failure
## path: the adapter commit is irreversible, so the laboratory restores the
## canonical gearbox to its retained pre-tick state, keeps the last published
## pair untouched, marks the body pose unreconciled, and halts without another
## adapter call. The physical body is never rolled back or teleported;
## `configure()` clears failure/halt flags but not the pose block, so no later
## tick can reuse the old published pair with the advanced body. That last pair
## remains internally consistent but is deliberately not reconciled with the
## irreversibly advanced body; validation proves no further adapter call
## happens.
##
## Replay/restore is explicitly state-only in this slice.
## `snapshot_drive_state()` captures the complete `CarState` + `GearboxState`
## pair. `restore_drive_snapshot()` validates the whole pair in a temporary
## gearbox, repairs the gear mirror, and publishes both together. It does not
## restore the body transform, so a restored laboratory blocks every tick
## (`is_drive_replay_blocked()`) until an explicit
## `reset_to_authored_start()` reconciles the physical body. `start()` and the automatic physics path halt with
## `get_drive_replay_block_reason()` before consuming a scripted command or
## reporting completion, so a zero-tick run can never read as complete.
## Restoring a `CarState` alone is not offered: it cannot reproduce shift
## dwell or canonical rpm. Gear selection drives no audio here; the only gear
## display is the committed `CarState.gear_index` mirror the speed HUD shows.
##
## Wall-contact policy seam (M1.8 provisional slice): after the canonical
## gearbox/CarState pair of a COMMITTED tick is published, the laboratory
## advances the pure `WallContactPolicy` exactly once for that tick, witness
## or not. The policy inputs come only from `WallImpactProducer`: severity is
## its `stable_norm(pre - post)` across the contact response, the response
## normal is its road-plane projection of the selected wall normal, and the
## region is its hull classification. Motor acceleration, sweep travel and the
## generic first-contact normal are never consulted. The pure producer keeps
## building a legal exact-zero record for any witness; the policy alone
## decides whether that witness enters the cosmetic event stream. A published
## onset or repeat carries the policy's stable `<prefix>.<scope generation>.
## <episode seq>.<event seq>` ID and an empty `contact_id`; a suppressed tick
## allocates no ID and writes no ledger entry. Neither path changes body,
## motor or gearbox state. The public `publish_wall_event()` is now a
## same-tick retry only: it coalesces an already-published event and never
## evaluates the policy, so no retry can advance policy counters or issue
## another ID. `retire_wall_event_scope()` retires the policy to the same scope
## generation as the ledger, so the two never disagree. This is a provisional
## seam with no cosmetic consumer, no calibrated contact identity and no M1.8
## acceptance claim.
##
## Headless scripted mode never reads GUI input. Keyboard mode is a separate
## convenience path for interactive use.

const HandlingLabSceneScript := preload("res://scenes/laboratory/handling_lab.tscn")
const AdapterScript := preload("res://src/simulation/motor_body_adapter.gd")
const ArcadeMotorScript := preload("res://src/simulation/arcade_motor.gd")
const CarStateScript := preload("res://src/simulation/car_state.gd")
const DriverCommandScript := preload("res://src/simulation/driver_command.gd")
const CameraRigScript := preload("res://src/presentation/camera_rig.gd")
const SpeedHudScript := preload("res://src/presentation/speed_hud.gd")
const SpeedHudScene := preload("res://scenes/ui/speed_hud.tscn")
const VehicleFeedbackScript := preload("res://src/audio/vehicle_feedback_player.gd")
const GearboxScript := preload("res://src/simulation/automatic_gearbox.gd")
const WallImpactProducerScript := preload("res://src/simulation/wall_impact_producer.gd")
const ImpactEventScript := preload("res://src/simulation/impact_event.gd")
const WallContactPolicyScript := preload("res://src/simulation/wall_contact_policy.gd")
const DriftPhaseModelScript := preload("res://src/simulation/drift_phase_model.gd")
const SurgePolicyScript := preload("res://src/simulation/surge_policy.gd")
const HandlingRecipeMapperScript := preload("res://src/data/handling_recipe_mapper.gd")
const RaceRecipeTuningScript := preload("res://src/race/race_recipe_tuning.gd")
const CarCatalogScript := preload("res://src/data/car_catalog.gd")
const FlowSceneScript := preload("res://src/presentation/flow_scene.gd")
const OneSlotControlsScript := preload("res://src/input/one_slot_controls.gd")
const ResetHoldGateScript := preload("res://src/input/reset_hold_gate.gd")
const BindingPresetScript := preload("res://src/input/binding_preset.gd")
const PracticeKeyboardPresetScript := preload("res://src/input/practice_keyboard_preset.gd")

## Hard cap on recorded gearbox shift events. Further events are counted as
## dropped instead of growing without bound.
const MAX_GEAR_SHIFT_EVENTS := 128
## Stable primary car identity for every laboratory wall impact event. One
## car, one identity; reconfiguration and new runs never change it.
const WALL_EVENT_PRIMARY_CAR_ID := "drive_lab.primary_car"
## Prefix of laboratory-owned wall event IDs. The pure `WallContactPolicy`
## completes it as `<prefix>.<scope generation>.<episode seq>.<event seq>`
## for the onset and each spaced repeat of one wall episode, so a later scope,
## episode or event can never reuse an earlier ID even after ledger pruning.
const WALL_EVENT_ID_PREFIX := "drive_lab.wall"
## Event ID used only to derive the policy inputs of one committed tick through
## `WallImpactProducer`. The producer is a pure function of the adapter result,
## so this probe record is never published; a publish decision rebuilds the
## record under the policy's stable event ID.
const WALL_POLICY_PROBE_EVENT_ID := "drive_lab.wall.probe"
## Unit placeholder handed to the pure policy on a committed tick that carries
## no publishable wall witness. The policy validates the normal's shape before
## it reads `has_wall_witness`, and it stores the value only on a wall-contact
## tick, so a fixed unit vector keeps no-witness ticks legal without inventing
## a contact direction.
const WALL_POLICY_NO_WITNESS_NORMAL := Vector3.UP
## Halt reason used after a state-only drive restore, which cannot advance the
## simulation until explicit reset reconciles the body pose.
const DRIVE_STATE_ONLY_HALT := "state-only drive restore awaits body pose reconciliation"
## Block reason used after a COMMITTED physical tick whose gearbox pair could
## not be published. The body has already advanced and is never rolled back;
## ticks stay blocked until explicit reset reconciles the body pose.
const DRIVE_BODY_POSE_STALE_HALT := "committed physical tick left the body pose unreconciled"

## Complete state-only drive replay record: one committed `CarState` and the
## canonical `GearboxState` captured as a pair. The pair carries the shift
## cooldown and normalized rpm that a `CarState` alone cannot reproduce. It is
## deliberately not a runnable replay: restoring it does not reconcile the
## physical body transform, so the destination laboratory blocks ticks.
class DriveSnapshot extends RefCounted:
	var schema := "roadstorm.drive_snapshot.v1"
	var car_state: CarState = null
	var gearbox_state: AutomaticGearbox.GearboxState = null


## Explicit laboratory surge values (docs/GAME_DESIGN.md:31). The defaults are
## the design's initial candidate: at most 1 m/s of forward speed over 0.5 s
## with a 2 s retrigger cooldown. They are authoring values, not frozen
## handling; M1.7 measures the 0.5/1/1.5 m/s candidates.
class SurgeTuning extends RefCounted:
	var delta_m_s := 0.0
	var duration_s := 0.0
	var cooldown_s := 0.0

	func is_valid() -> bool:
		if not is_finite(delta_m_s) or delta_m_s < 0.0:
			return false
		if not is_finite(duration_s) or duration_s <= 0.0:
			return false
		if not is_finite(cooldown_s) or cooldown_s < 0.0:
			return false
		return true


enum CommandMode { SCRIPTED, KEYBOARD }

const DT := 1.0 / 60.0
## Gap between the hull bottom and the road top at spawn. Small enough to read
## as resting on the road, large enough to avoid an initial penetration.
const HULL_REST_CLEARANCE_M := 0.02
## Hard cap on recorded per-tick telemetry entries.
const MAX_TICK_LOG := 1800
## Hard cap on one scripted run, 100 s at 60 Hz.
const MAX_SCRIPT_TICKS := 6000
## Stop this far before the authored end of the straight.
const COURSE_END_MARGIN_M := 40.0
## Stop this far behind the spawn before the car leaves the authored road.
const COURSE_START_MARGIN_M := 10.0
const GRAYBOX_COLOR := Color(0.55, 0.56, 0.60)
const FAILURE_COLOR := Color(0.85, 0.12, 0.10)

## Speed unit preference handed to the HUD. The laboratory reports the road-plane
## speed in km/h, matching the HUD's default unit.
const HUD_SPEED_UNIT: int = SpeedHudScript.SpeedUnit.KM_H
## Default key constants remain available to existing laboratory tools.
const KEY_CAMERA_CYCLE := Key.KEY_C
const KEY_REAR_VIEW := Key.KEY_SHIFT
const KEY_RESET := Key.KEY_R
## Scripted schedules consume one array entry per tick; keyboard mode ignores
## the array and samples live key state instead.
var command_mode: CommandMode = CommandMode.SCRIPTED
var tuning: ArcadeMotor.MotorTuning = null
## Anonymous calibration keeps its tuning. Explicit car IDs use stock recipes.
var selected_car_id := ""
## A route owner supplies the completed tick's directed travel and heading.
## Empty context is the laboratory straight and has no qualified turn.
var qualification_turn_context: Dictionary = {}
var controlled_surge_test := false
var _keyboard_controls := OneSlotControlsScript.new()
var _keyboard_input_enabled := true
var _keyboard_preset := BindingPresetScript.keyboard_default()
var _surge_policy := SurgePolicyScript.State.new()
var _selected_tuning_applied := false
var adapter_config: MotorBodyAdapter.Config = null
var scripted_commands: Array = []
## Emitted only after an explicit reset has reconciled every owned record.
signal reset_committed(reset_count: int)
## A phase transition published after a fully committed driving tick.
signal drift_phase_committed(phase: int)

var body: CharacterBody3D = null
var hull_shape: BoxShape3D = null
var graybox_mesh: MeshInstance3D = null
var camera_rig: CameraRig = null
var hud_layer: CanvasLayer = null
var speed_hud: SpeedHud = null
var lab_manifest: Dictionary = {}
## Presentation defects are recorded instead of being papered over: a HUD that
## cannot be built or refuses a committed state leaves this string nonempty and
## is reported by validation rather than presented as working evidence.
var hud_error := ""
## The one synthesized feedback component owned by this laboratory. Exactly one
## exists; its two voices are children of it. Null only when construction failed.
var feedback_player: VehicleFeedbackPlayer = null
## Last audio setup/apply refusal reason, readable through `get_audio_error()`.
## Cleared by a successful apply; a build/setup defect persists until repaired.
var audio_error := ""
## The laboratory's one canonical `AutomaticGearbox`. It owns gear indication,
## shift dwell and rpm; `state.gear_index` is only the published mirror.
var gearbox: AutomaticGearbox = null
## Physical `CarState` produced by the adapter on the most recent COMMITTED
## tick, before the gear mirror was applied. Diagnostic only; never published
## as the laboratory's committed pair.
var last_committed_physical: CarState = null
## Bounded shift-event telemetry, oldest first. Each entry is a Dictionary with
## `tick`, `from_gear`, `to_gear`, `direction`, `normalized_rpm` and
## `forward_speed_m_s`.
var gear_shift_events: Array = []
var gear_shift_events_dropped := 0
var gearbox_refusals := 0
var gearbox_failure_reason := ""
var drive_restores := 0
var drive_restore_refusals := 0
var drive_restore_refusal_reason := ""
## M1.8 wall-impact publication scope. The ledger is laboratory-owned and is
## never exposed mutably; tests read it through the surface below. A witness
## is published only after the adapter COMMITTED tick and the canonical
## gearbox/CarState pair were both accepted and published. A publication
## refusal records a diagnostic and never alters simulation or presentation.
var wall_event_ledger: ImpactEvent.Ledger = null
## Last published or coalesced retained record; read-only copies are returned.
var last_wall_event: ImpactEvent = null
var wall_events_published := 0
var wall_events_coalesced := 0
var wall_events_refused := 0
var wall_event_missed_witnesses := 0
var wall_event_diagnostic := ""
var _wall_event_scope_generation := 0
var _wall_event_ids_by_fingerprint := {}
## Full authoritative snapshot and fingerprint of the one wall witness state
## accepted with the current committed tick. The accepted Result itself stays
## caller-owned and mutable, so retries are checked against this immutable
## snapshot rather than against the live object. Empty when no tick is
## accepted; a new tick or an explicit retirement replaces or clears it.
var _wall_event_accepted_fingerprint := ""
var _wall_event_accepted_snapshot := {}
## Pure wall-contact episode policy state for the current scope generation.
## Advanced exactly once per accepted COMMITTED tick, by the committed path
## only; the public same-tick retry never calls the policy. Its generation is
## always the ledger scope generation above.
var _wall_policy_state: WallContactPolicy.PolicyState = null
## Component counters when the current scope began. The pure component's own
## counters are lifetime totals that survive `retire()`, so the per-scope
## telemetry view is reported as the difference from this snapshot.
var _wall_policy_scope_start_counters := {}
## Policy outcome of the most recent accepted committed tick. Cached so an
## exact public retry coalesces without a second policy evaluation.
var _wall_policy_tick := -1
var _wall_policy_decision: int = WallContactPolicy.Decision.NONE
var _wall_policy_publish := false
var _wall_policy_event_id := ""
var _wall_policy_episode_key := ""
var _wall_policy_severity_m_s := 0.0
var _wall_policy_region: int = WallContactPolicy.REGION_UNSET
var _wall_policy_response_normal := Vector3.ZERO
## Policy refusals recorded in the current scope. A refusal is a diagnostic
## only: the tick stays committed with no wall event and physics continues.
var wall_policy_refusals := 0
## Set only after the physical result and canonical gearbox/CarState pair are
## published. A direct caller cannot publish an adapter-only or stale result.
var _wall_event_accepted_result: MotorBodyAdapter.Result = null
var _wall_event_accepted_tick := -1
var _wall_event_accepted_record: ImpactEvent = null
## True after a state-only drive restore or a post-commit gearbox failure.
## Cleared only by the explicit `reset_to_authored_start()` reconciliation.
var _drive_body_pose_stale := false
## Explicit reason `_drive_body_pose_stale` is set, readable through
## `get_drive_replay_block_reason()`.
var _drive_body_pose_block_reason := ""
var _authored_start := {}
var _reset_gate := ResetHoldGateScript.new()
var reset_count := 0
var reset_refusals := 0
var reset_refusal_reason := ""

var state: CarState = null
var last_result: MotorBodyAdapter.Result = null
## The laboratory's one drift-phase state and tuning. `drift_state` advances
## only on a committed tick whose proposal was accepted; `drift_tuning` is the
## laboratory-authored provisional tuning from `make_laboratory_drift_tuning()`.
var drift_state: DriftPhaseModel.State = null
var drift_tuning: DriftPhaseModel.Tuning = null
## Telemetry of the most recent accepted drift proposal on a committed tick.
## A refused proposal leaves these at their prior values.
var drift_phase: int = DriftPhaseModelScript.Phase.GRIP
var drift_blend := 0.0
var drift_stability_factor := 1.0
var drift_slip_deg := 0.0
var drift_sign := 0
var drift_event: int = DriftPhaseModelScript.Event.NONE
var drift_refusals := 0
## Bounded per-tick drift telemetry, oldest first. One entry per committed tick.
var drift_log: Array = []
var drift_log_dropped := 0
## Contact-induced speed loss measured on the most recent committed tick, m/s.
## The drift proposal for a tick is made before that tick's physics, so the
## model consumes the previous tick's measured impact; a clean tick supplies
## zero. The authority is the adapter's wall-response witness, never the motor
## acceleration or sweep travel.
var _drift_impact_speed_loss_m_s := 0.0
## The laboratory's one surge tuning and episode state. `surge_tuning` is the
## authoring values; the underscore members are the single episode. The
## cooldown is a post-trigger lockout: it counts down every tick and gates a
## new trigger, while `surge_active` covers the ramp itself.
var surge_tuning: SurgeTuning = null
var _surge_active := false
var _surge_since_trigger_s := 0.0
var _surge_cooldown_remaining_s := 0.0
var _surge_triggers := 0
var _surge_grant_m_s := 0.0
var _surge_cumulative_grant_m_s := 0.0
var start_position_m := Vector2.ZERO
## Unit road-plane direction of the authored straight, fixed at spawn. At a
## zero-yaw spawn this is exactly `(0, 1)`.
var _straight_axis_m := Vector2(0.0, 1.0)

var steps_called := 0
var ticks_committed := 0
var hud_updates := 0
var hud_rejected_updates := 0
var audio_updates := 0
var audio_rejected_updates := 0
var audio_apply_attempts := 0
var camera_mode_cycles := 0
var rear_view_holds := 0
var physics_callbacks := 0
var total_accepted_motion_m := 0.0
var max_speed_m_s := 0.0
var max_substeps := 0
var contact_ticks := 0
var wall_contact_ticks := 0
var max_prediction_discrepancy_m := 0.0
var max_commit_gap_m := 0.0
var max_remainder_m := 0.0
var tick_log: Array = []
var tick_log_dropped := 0

var failed := false
var failure_reason := ""
var halted := false
var halt_reason := ""
var completed := false

var _lab: Node3D = null
var _running := false
var _auto_tick := true
var _script_index := 0
var _straight_length_m := 500.0
var _end_reported := false
var _material: StandardMaterial3D = null
var _keys := {}


func _init() -> void:
	tuning = make_laboratory_tuning()
	adapter_config = make_laboratory_config()
	state = CarStateScript.new()
	gearbox = AutomaticGearbox.create(make_laboratory_gearbox_config())
	drift_state = DriftPhaseModelScript.State.new()
	drift_tuning = make_laboratory_drift_tuning()
	surge_tuning = make_laboratory_surge_tuning()
	wall_event_ledger = ImpactEventScript.Ledger.new()
	_wall_policy_state = WallContactPolicyScript.new_state(0)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	_lab = get_node_or_null("HandlingLab") as Node3D
	if _lab == null:
		_lab = HandlingLabSceneScript.instantiate()
		_lab.name = "HandlingLab"
		add_child(_lab)
	if _lab != null and _lab.has_meta("lab_manifest"):
		lab_manifest = _lab.get_meta("lab_manifest")
	var manifest_error := _read_straight_spec()
	if not manifest_error.is_empty() and not failed:
		_fail(manifest_error)
	_build_car()
	_build_camera_rig()
	_build_presentation()
	_build_audio_feedback()
	_apply_start_pose()
	_authored_start = _make_authored_start()
	_update_presentation()
	if not failed and (tuning == null or not tuning.is_valid()):
		_fail("invalid laboratory motor tuning")
	elif not failed and (adapter_config == null or not adapter_config.is_valid()):
		_fail("invalid laboratory motor-body config")
	if not failed and gearbox == null:
		_fail("laboratory gearbox could not be built")
	if not failed and (drift_tuning == null or not drift_tuning.is_valid()):
		_fail("invalid laboratory drift tuning")
	if not failed and (surge_tuning == null or not surge_tuning.is_valid()):
		_fail("invalid laboratory surge tuning")


func _exit_tree() -> void:
	_stop_audio_playback()
	if feedback_player != null and is_instance_valid(feedback_player):
		feedback_player.teardown()
		# teardown() synchronously stops/detaches/frees both voices and drops
		# the WAV references. The owning feedback node has no deferred work.
		feedback_player.free()
		feedback_player = null
	if camera_rig != null and is_instance_valid(camera_rig):
		camera_rig.clear_target()
		camera_rig.queue_free()
		camera_rig = null
	if speed_hud != null and is_instance_valid(speed_hud):
		speed_hud.queue_free()
		speed_hud = null
	if hud_layer != null and is_instance_valid(hud_layer):
		hud_layer.queue_free()
		hud_layer = null


func _physics_process(_delta: float) -> void:
	physics_callbacks += 1
	if failed or halted:
		return
	if not _auto_tick:
		return
	if _halt_for_pose_block():
		return
	var command = null
	if command_mode == CommandMode.KEYBOARD:
		if not _selected_tuning_applied:
			if not apply_selected_car(FlowSceneScript.selected_car_id):
				_fail("selected Practice recipe could not be mapped: " + FlowSceneScript.selected_car_id)
				return
		command = _sample_keyboard_command()
	elif _running:
		if _script_index >= scripted_commands.size():
			_complete("script complete")
			return
		if _script_index >= MAX_SCRIPT_TICKS:
			_halt("script tick cap %d reached" % MAX_SCRIPT_TICKS)
			return
		command = scripted_commands[_script_index]
		_script_index += 1
	else:
		return
	step_once(command)


func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventKey:
		handle_keyboard_event(event as InputEventKey)


## Hosts may route bound driving keys before GUI focus consumes them. Standalone
## DriveLab scenes continue to use _unhandled_input through the same method.
func handle_keyboard_event(key: InputEventKey) -> void:
	if command_mode != CommandMode.KEYBOARD or not _keyboard_input_enabled or key.echo:
		return
	var code := keyboard_event_code(key)
	if code != 0:
		_keys[code] = key.pressed
	_apply_presentation_key(key, code)


## Saved presets use the same physical key positions as LocalRaceControls.
## The logical code is a fallback for synthetic or platform events with no
## physical code.
static func keyboard_event_code(key: InputEventKey) -> Key:
	return key.physical_keycode if key.physical_keycode != 0 else key.keycode


func _notification(what: int) -> void:
	if what == Node.NOTIFICATION_WM_WINDOW_FOCUS_OUT \
			or what == Node.NOTIFICATION_APPLICATION_FOCUS_OUT:
		_clear_keyboard_lifecycle_state()


# --- Public laboratory API -------------------------------------------------


## Laboratory adapter envelope. The hull size is duplicated in the car's
## `BoxShape3D`; `configure()` refuses a later mismatch.
func make_laboratory_config() -> MotorBodyAdapter.Config:
	var config := MotorBodyAdapter.Config.new()
	config.hull_size_m = Vector3(1.8, 1.0, 3.8)
	config.substep_max_length_m = 0.25
	config.max_substeps = 16
	config.sweep_margin_m = 0.0
	config.commit_safe_margin_m = 0.0
	config.envelope_epsilon_m = 1e-6
	config.contact_stop_epsilon_m = 1e-6
	config.wall_normal_max_up_alignment = 0.5
	config.wall_restitution = 0.0
	config.wall_tangential_keep = 1.0
	return config


## Explicit laboratory motor tuning. These are laboratory authoring values,
## not frozen product handling coefficients.
func make_laboratory_tuning() -> ArcadeMotor.MotorTuning:
	var curve: Array = [
		ArcadeMotorScript.SpeedAccelerationPoint.make(0.0, 8.0),
		ArcadeMotorScript.SpeedAccelerationPoint.make(10.0, 6.5),
		ArcadeMotorScript.SpeedAccelerationPoint.make(20.0, 4.0),
		ArcadeMotorScript.SpeedAccelerationPoint.make(32.0, 1.2),
		ArcadeMotorScript.SpeedAccelerationPoint.make(45.0, 0.0),
	]
	return ArcadeMotorScript.MotorTuning.make(
		curve, 12.0, 0.0, 0.05, 0.05, 1.5, 5.0, 1.0, 0.3, 4.0, 8.0
	)


## Explicit laboratory drift-phase tuning. These are provisional M1.3
## laboratory values matching the design references in
## docs/GAME_DESIGN.md:17-29 and the pure model's documented defaults. They
## are authoring values, not frozen product handling. The entry speed floor is
## design-fixed at 12 m/s and is never lowered here.
func make_laboratory_drift_tuning() -> DriftPhaseModelScript.Tuning:
	var tuning := DriftPhaseModelScript.Tuning.new()
	tuning.min_entry_forward_speed_m_s = DriftPhaseModelScript.ENTRY_SPEED_DESIGN_MIN_M_S
	tuning.entry_steer_min = 0.5
	tuning.handbrake_tap_min = 0.5
	tuning.assist_brake_tap_min = 0.5
	tuning.entry_blend_time_s = 0.2
	tuning.recovery_blend_time_s = 0.35
	tuning.unwind_steer_max = 0.2
	tuning.unwind_hold_s = 0.15
	tuning.sustain_exit_speed_m_s = 8.0
	tuning.low_speed_hold_s = 0.2
	tuning.impact_exit_speed_loss_m_s = 6.0
	tuning.target_slip_deg_min = 12.0
	tuning.target_slip_deg_max = 40.0
	tuning.stability_start_deg = 50.0
	tuning.stability_full_deg = 90.0
	tuning.stability_floor_factor = 0.2
	tuning.airborne_drain_time_s = 0.5
	tuning.assist_mode = DriftPhaseModelScript.AssistMode.STANDARD
	return tuning


## Explicit laboratory surge tuning: the design's initial 1 m/s over 0.5 s
## candidate with a 2 s retrigger cooldown (docs/GAME_DESIGN.md:31). The
## trigger policy that consumes it is `_advance_surge()`.
func make_laboratory_surge_tuning() -> SurgeTuning:
	var tuning := SurgeTuning.new()
	tuning.delta_m_s = 1.0
	tuning.duration_s = 0.5
	tuning.cooldown_s = 2.0
	return tuning


## Explicit provisional gearbox thresholds spanning the committed 0-45 m/s
## laboratory motor envelope. These are M1.1 starting values, not frozen
## handling coefficients; M1.6/M1.7 measurements own their ratification.
func make_laboratory_gearbox_config() -> AutomaticGearbox.GearboxConfig:
	var config := AutomaticGearbox.GearboxConfig.new()
	config.forward_gear_count = 6
	config.upshift_speeds_m_s = [8.0, 14.0, 21.0, 29.0, 38.0]
	config.downshift_speeds_m_s = [5.0, 10.0, 16.0, 23.0, 31.0]
	config.min_shift_dwell_s = 0.25
	config.min_hysteresis_gap_m_s = 0.5
	config.reverse_exit_forward_speed_m_s = 0.5
	config.top_reference_speed_m_s = 45.0
	return config


## Supplies the tuning, adapter config and scripted command schedule. Valid
## callers must invoke this before the node enters the tree, or before its
## first tick. An invalid config is refused atomically: the laboratory is
## marked failed and no adapter call is made.
func configure(p_tuning, p_config, p_commands: Array = []) -> bool:
	if p_tuning == null or not p_tuning.is_valid():
		return _reject_configuration("invalid motor tuning")
	if p_config == null or not p_config.is_valid():
		return _reject_configuration("invalid motor-body config")
	if not _finite_positive_vec3(p_config.hull_size_m):
		return _reject_configuration("nonfinite or nonpositive hull size")
	if body != null and hull_shape != null:
		if hull_shape.size.distance_to(p_config.hull_size_m) > 1e-9:
			return _reject_configuration("hull size cannot change after the car is built")
	_reset_run_state()
	tuning = p_tuning
	adapter_config = p_config
	scripted_commands = p_commands.duplicate()
	_script_index = 0
	return true


func set_keyboard_preset(p_preset: BindingPreset) -> bool:
	if p_preset == null or p_preset.device_kind != PlayerRoster.Device.DeviceKind.KEYBOARD:
		return false
	var checked := BindingPresetScript.from_bindings(
		PlayerRoster.Device.DeviceKind.KEYBOARD,
		p_preset.bindings, p_preset.deadzone, p_preset.sensitivity
	)
	if checked == null or not PracticeKeyboardPresetScript.has_usable_keys(checked):
		return false
	_keyboard_preset = checked
	_clear_keyboard_lifecycle_state()
	return true


func keyboard_preset() -> BindingPreset:
	return _keyboard_preset.copy()


## Query an installed binding without exposing its mutable backing arrays.
func keyboard_action_is_bound(action: String, code: Key) -> bool:
	return code != Key.KEY_NONE and _keyboard_preset.is_bound(action, code)


## Pause is handled by the host; every other bound action belongs to DriveLab.
func keyboard_code_is_driving(code: Key) -> bool:
	if code == Key.KEY_NONE:
		return false
	for action in BindingPresetScript.KEYBOARD_ACTIONS:
		if action != "pause" and _keyboard_preset.is_bound(action, code):
			return true
	return false


## Suspend or resume keyboard delivery at a host lifecycle boundary.
func set_keyboard_input_enabled(enabled: bool) -> void:
	_keyboard_input_enabled = enabled
	_clear_keyboard_lifecycle_state()


func start() -> void:
	if failed or halted:
		return
	if _halt_for_pose_block():
		return
	_running = true
	_start_audio_playback()


func _start_audio_playback() -> void:
	if feedback_player == null or not is_instance_valid(feedback_player):
		return
	var engine_player := feedback_player.get_engine_player()
	var tire_player := feedback_player.get_tire_player()
	if engine_player != null and not engine_player.playing:
		engine_player.play()
	if tire_player != null and not tire_player.playing:
		tire_player.play()


## Explicitly reconcile this same laboratory to its captured authored start.
## The caller has requested recovery, so failure/halt flags may be cleared. All
## current-attempt telemetry restarts; reset_count and wall scope generation
## are lifetime observability. No adapter, body, camera, HUD or world is built.
func reset_to_authored_start() -> bool:
	if body == null or hull_shape == null or _authored_start.is_empty():
		reset_refusals += 1
		reset_refusal_reason = "laboratory has no built car and captured authored start"
		return false
	var resume_running := _running
	_clear_keyboard_lifecycle_state()
	_reset_run_state()
	_drive_body_pose_stale = false
	_drive_body_pose_block_reason = ""
	_apply_start_pose(_authored_start)
	_script_index = 0
	reset_count += 1
	_update_presentation()
	_running = resume_running
	if _running:
		_start_audio_playback()
	reset_committed.emit(reset_count)
	return true


## Latest explicit-reset refusal, or an empty string.
func get_reset_error() -> String:
	return reset_refusal_reason


func stop() -> void:
	_running = false
	_stop_audio_playback()


## Pause, completion and teardown must not leave the laboratory voices
## running while their owning scene is being replaced.
func _stop_audio_playback() -> void:
	if feedback_player == null or not is_instance_valid(feedback_player):
		return
	var engine_player := feedback_player.get_engine_player()
	var tire_player := feedback_player.get_tire_player()
	if engine_player != null:
		engine_player.stop()
	if tire_player != null:
		tire_player.stop()


## Enables or disables the per-physics-tick automatic path. Tests use the
## disabled mode to drive `step_once()` deterministically.
func set_auto_tick(enabled: bool) -> void:
	_auto_tick = enabled


func is_auto_tick() -> bool:
	return _auto_tick


# --- Presentation API ------------------------------------------------------


## Cycles the single camera rig's mode CHASE -> NEAR_CHASE -> HOOD -> CHASE and
## returns the new mode. Presentation only: no adapter call, no state write.
## Without a usable rig there is nothing to cycle: the returned mode stays
## CHASE, exactly as `get_camera_mode()` reports it, and no cycle is counted.
func cycle_camera_mode() -> CameraRig.Mode:
	if camera_rig == null or not is_instance_valid(camera_rig):
		return CameraRig.Mode.CHASE
	var mode: CameraRig.Mode = camera_rig.cycle_mode()
	camera_mode_cycles += 1
	return mode


func get_camera_mode() -> CameraRig.Mode:
	if camera_rig == null or not is_instance_valid(camera_rig):
		return CameraRig.Mode.CHASE
	return camera_rig.get_mode()


func get_camera_mode_name() -> String:
	if camera_rig == null or not is_instance_valid(camera_rig):
		return ""
	return camera_rig.get_mode_name(camera_rig.get_mode())


## Momentary rear view on the same camera node. While held, the rig redirects
## its single `Camera3D` backwards; releasing restores the selected forward
## mode. No second camera or viewport is created.
func set_rear_view_held(active: bool) -> void:
	if camera_rig == null or not is_instance_valid(camera_rig):
		return
	if camera_rig.is_rear_held() == active:
		return
	camera_rig.hold_rear(active)
	rear_view_holds += 1


func is_rear_view_held() -> bool:
	if camera_rig == null or not is_instance_valid(camera_rig):
		return false
	return camera_rig.is_rear_held()


## The one speed HUD instance owned by this laboratory, or null when the HUD
## could not be built (see `get_hud_error()`).
func get_speed_hud() -> SpeedHud:
	return speed_hud


## The one `CanvasLayer` that carries the HUD. Owning it here keeps HUD
## teardown bound to the laboratory's own lifetime.
func get_hud_layer() -> CanvasLayer:
	return hud_layer


func get_hud_error() -> String:
	return hud_error


## True when the camera rig, its camera, the HUD layer and the HUD instance are
## all present and valid.
func is_presentation_ready() -> bool:
	return (
		camera_rig != null and is_instance_valid(camera_rig)
		and camera_rig.get_camera() != null
		and hud_layer != null and is_instance_valid(hud_layer)
		and speed_hud != null and is_instance_valid(speed_hud)
	)


## The laboratory's one `VehicleFeedbackPlayer`, or null when it could not be
## built (see `get_audio_error()`).
func get_feedback_player() -> VehicleFeedbackPlayer:
	return feedback_player


## True when the feedback component is present, set up and owns both voices.
func is_audio_ready() -> bool:
	return (
		feedback_player != null and is_instance_valid(feedback_player)
		and feedback_player.is_setup_complete()
		and feedback_player.get_engine_player() != null
		and feedback_player.get_tire_player() != null
	)


func get_audio_error() -> String:
	return audio_error


## Read-only audio diagnostics for validation. These describe presentation
## activity only; they never gate or alter the simulation run.
func get_audio_telemetry() -> Dictionary:
	var engine_stream_bytes := 0
	var tire_stream_bytes := 0
	var estimated_bytes := 0
	var last_pitch := 0.0
	var last_engine_db := 0.0
	var last_tire_db := 0.0
	var engine_playing := false
	var tire_playing := false
	var setup_complete := false
	if feedback_player != null and is_instance_valid(feedback_player):
		setup_complete = feedback_player.is_setup_complete()
		var engine_stream: AudioStreamWAV = feedback_player.get_engine_stream()
		var tire_stream: AudioStreamWAV = feedback_player.get_tire_stream()
		if engine_stream != null:
			engine_stream_bytes = int(engine_stream.data.size())
		if tire_stream != null:
			tire_stream_bytes = int(tire_stream.data.size())
		estimated_bytes = feedback_player.estimated_memory_bytes()
		last_pitch = feedback_player.get_last_engine_pitch_scale()
		last_engine_db = feedback_player.get_last_engine_volume_db()
		last_tire_db = feedback_player.get_last_tire_volume_db()
		var engine_player := feedback_player.get_engine_player()
		var tire_player := feedback_player.get_tire_player()
		engine_playing = engine_player != null and engine_player.playing
		tire_playing = tire_player != null and tire_player.playing
	return {
		"audio_ready": is_audio_ready(),
		"audio_setup_complete": setup_complete,
		"audio_updates": audio_updates,
		"audio_apply_attempts": audio_apply_attempts,
		"audio_rejected_updates": audio_rejected_updates,
		"audio_error": audio_error,
		"engine_stream_bytes": engine_stream_bytes,
		"tire_stream_bytes": tire_stream_bytes,
		"estimated_memory_bytes": estimated_bytes,
		"last_engine_pitch_scale": last_pitch,
		"last_engine_volume_db": last_engine_db,
		"last_tire_volume_db": last_tire_db,
		"engine_voice_playing": engine_playing,
		"tire_voice_playing": tire_playing,
	}


# --- Gearbox and drive-replay API ------------------------------------------


## Read-only copy of the canonical gearbox state (gear, shift cooldown,
## normalized rpm). The returned object is a copy: mutating it cannot change
## the laboratory.
func get_gearbox_state() -> AutomaticGearbox.GearboxState:
	if gearbox == null:
		return null
	return gearbox.get_state()


## Machine-readable canonical gearbox snapshot, matching
## `AutomaticGearbox.snapshot()`.
func get_gearbox_snapshot() -> Dictionary:
	if gearbox == null:
		return {}
	return gearbox.snapshot()


## Snapshot of the copied gearbox configuration actually in force.
func get_gearbox_config_snapshot() -> Dictionary:
	if gearbox == null:
		return {}
	return gearbox.config_snapshot()


## Bounded shift-event telemetry, oldest first. The array is capped at
## `MAX_GEAR_SHIFT_EVENTS`; later events are counted, not stored. Every
## returned entry is an independent copy, so mutating the result cannot alter
## the laboratory's telemetry.
func get_gear_shift_events() -> Array:
	var copy: Array = []
	for event in gear_shift_events:
		copy.append((event as Dictionary).duplicate())
	return copy


## Gearbox-facing counters for validation reporting. These describe the gear
## indication only; they never gate or alter the physical simulation run.
func get_gearbox_telemetry() -> Dictionary:
	var gear_index := 0
	var cooldown := 0.0
	var rpm := 0.0
	if gearbox != null:
		var current := gearbox.get_state()
		gear_index = current.gear_index
		cooldown = current.shift_cooldown_s
		rpm = current.normalized_rpm
	return {
		"gear_index": gear_index,
		"shift_cooldown_s": cooldown,
		"normalized_rpm": rpm,
		"shift_event_count": gear_shift_events.size(),
		"shift_events_dropped": gear_shift_events_dropped,
		"gearbox_refusals": gearbox_refusals,
		"gearbox_failure_reason": gearbox_failure_reason,
	}


## Last gearbox proposal/mirror refusal reason, empty when no gearbox refusal
## has occurred.
func get_gearbox_error() -> String:
	return gearbox_failure_reason


## Copy of the physical `CarState` produced by the most recent COMMITTED
## adapter tick, before the gear mirror was applied. Null before the first
## committed tick.
func get_last_committed_physical_state() -> CarState:
	if last_committed_physical == null:
		return null
	return last_committed_physical.copy()


## Captures the complete state-only drive pair. Both records are independent
## copies. This is not a runnable replay: restoring it does not reconcile the
## body transform.
func snapshot_drive_state() -> DriveSnapshot:
	var snapshot := DriveSnapshot.new()
	if state != null:
		snapshot.car_state = state.copy()
	if gearbox != null:
		snapshot.gearbox_state = gearbox.get_state()
	return snapshot


## Restores a complete `DriveSnapshot` pair atomically. The whole pair is
## validated against a temporary gearbox before either live record changes;
## an invalid or incomplete pair returns false and leaves both records
## untouched. A laboratory that has already failed refuses explicitly: a
## restore cannot undo the recorded failure and must not mutate the live pair.
## A valid restore repairs `CarState.gear_index` from the canonical gearbox
## gear, publishes both records together, then blocks all ticks because the
## body pose is deliberately not restored. There is intentionally no
## CarState-only restore: dwell and rpm would be lost.
func restore_drive_snapshot(snapshot) -> bool:
	if failed:
		return _reject_drive_restore(
			"cannot restore a drive snapshot into a laboratory that has already failed"
		)
	if snapshot == null or not (snapshot is DriveSnapshot):
		return _reject_drive_restore("snapshot is absent or is not a DriveSnapshot")
	if snapshot.car_state == null or snapshot.gearbox_state == null:
		return _reject_drive_restore("snapshot pair is incomplete")
	# Validate into a temporary gearbox; the live records are not touched yet.
	var candidate_box := AutomaticGearbox.create(make_laboratory_gearbox_config())
	if candidate_box == null:
		return _reject_drive_restore("laboratory gearbox configuration is invalid")
	if not candidate_box.restore_state(snapshot.gearbox_state):
		return _reject_drive_restore("gearbox record is invalid for this configuration")
	if not snapshot.car_state.is_finite():
		return _reject_drive_restore("car record is nonfinite")
	var candidate_car: CarState = snapshot.car_state.copy()
	var published := candidate_box.mirror_gear(candidate_car)
	if published == null or not published.is_finite():
		return _reject_drive_restore("complete pair cannot be mirrored")
	if int(published.gear_index) != int(candidate_box.get_state().gear_index):
		return _reject_drive_restore("repaired mirror disagrees with the canonical gear")
	# Every check passed on copies/temporary objects: publish the pair together.
	gearbox = candidate_box
	state = published
	last_committed_physical = null
	drive_restores += 1
	_mark_body_pose_stale(DRIVE_STATE_ONLY_HALT)
	_running = false
	if not failed and not halted:
		halted = true
		halt_reason = DRIVE_STATE_ONLY_HALT
	return true


## True while the body pose is unreconciled after a state-only restore or a
## post-commit gearbox failure. `step_once()` refuses every tick in this state
## until an explicit `reset_to_authored_start()` reconciles the body pose.
func is_drive_replay_blocked() -> bool:
	return _drive_body_pose_stale


## Explicit reason ticks are blocked, empty when ticks are allowed.
func get_drive_replay_block_reason() -> String:
	return _drive_body_pose_block_reason


## Last drive-restore refusal reason, empty when no restore was refused.
func get_drive_restore_error() -> String:
	return drive_restore_refusal_reason


# --- M1.8 wall-impact publication surface ----------------------------------


## Retires the laboratory wall-event scope: clears the lab-owned ledger,
## counters, diagnostics and per-tick ID maps, advances the scope generation
## so no retired ID can be regenerated, and retires the pure wall-contact
## policy to that same generation so every open episode closes, the per-tick
## retry cache and ordering watermark restart, and no episode or event key is
## ever reused. It never touches the committed CarState, the canonical gearbox
## or the physical body pose. `configure()` calls this on every new
## configuration/run.
func retire_wall_event_scope() -> void:
	_wall_event_scope_generation += 1
	if wall_event_ledger != null:
		wall_event_ledger.reset()
	last_wall_event = null
	wall_events_published = 0
	wall_events_coalesced = 0
	wall_events_refused = 0
	wall_event_missed_witnesses = 0
	wall_event_diagnostic = ""
	_wall_event_ids_by_fingerprint = {}
	_wall_event_accepted_result = null
	_wall_event_accepted_tick = -1
	_wall_event_accepted_record = null
	_wall_event_accepted_fingerprint = ""
	_wall_event_accepted_snapshot = {}
	_retire_wall_policy(_wall_event_scope_generation)


## Advances the pure policy to the new scope generation. `retire()` closes
## every open episode, clears the per-tick retry cache and the ordering
## watermark, and never reissues an identity, so the policy generation always
## equals the ledger scope generation. The component's cumulative counters are
## lifetime totals; the per-scope telemetry view restarts from zero here.
func _retire_wall_policy(generation: int) -> void:
	_wall_policy_tick = -1
	_wall_policy_decision = int(WallContactPolicy.Decision.NONE)
	_wall_policy_publish = false
	_wall_policy_event_id = ""
	_wall_policy_episode_key = ""
	_wall_policy_severity_m_s = 0.0
	_wall_policy_region = WallContactPolicy.REGION_UNSET
	_wall_policy_response_normal = Vector3.ZERO
	wall_policy_refusals = 0
	_wall_policy_scope_start_counters = {}
	if _wall_policy_state == null:
		_wall_policy_state = WallContactPolicyScript.new_state(generation)
	else:
		var retired := WallContactPolicyScript.retire(_wall_policy_state, generation)
		if bool(retired["ok"]):
			_wall_policy_state = retired["state"]
		else:
			# Unreachable while the scope generation only advances. Kept as a
			# loud diagnostic rather than a silently stale policy: the next tick
			# would then refuse with a scope generation mismatch.
			wall_event_diagnostic = "wall policy scope retirement refused: %s (%s)" % [
				str(retired["code_name"]), str(retired["error"])
			]
	_wall_policy_scope_start_counters = _wall_policy_state.counters()


## Read-only copy of the last published or coalesced retained wall event, or
## null when the current scope has none. Mutating the copy cannot change the
## laboratory.
func get_last_wall_event() -> ImpactEvent:
	if last_wall_event == null:
		return null
	return last_wall_event.copy()


## Number of events currently retained by the lab-owned ledger. This is a
## bounded retention count, not the all-time published total; the telemetry
## dictionary carries both.
func get_wall_event_count() -> int:
	if wall_event_ledger == null:
		return 0
	return wall_event_ledger.event_count()


## Last wall-event diagnostic, empty after a successful publication or an
## explicit scope retirement. A diagnostic never gates or halts the run.
func get_wall_event_diagnostic() -> String:
	return wall_event_diagnostic


## Read-only wall-event telemetry for validation and reports. The `policy_*`
## keys describe the pure policy: the decision and producer-derived inputs of
## the most recent accepted committed tick, the policy scope generation (always
## equal to `scope_generation`), per-scope counters, the component's lifetime
## counters and a serialized copy of the policy state. Every value is a copy.
func get_wall_event_telemetry() -> Dictionary:
	var last_id := ""
	if last_wall_event != null:
		last_id = last_wall_event.event_id
	var policy_generation := -1
	var policy_state := {}
	var lifetime := {}
	if _wall_policy_state != null:
		policy_generation = _wall_policy_state.scope_generation
		policy_state = _wall_policy_state.to_dictionary()
		lifetime = _wall_policy_state.counters()
	var region_name := ""
	if _wall_policy_region >= 0 and _wall_policy_region < ImpactEventScript.REGION_NAMES.size():
		region_name = ImpactEventScript.REGION_NAMES[_wall_policy_region]
	return {
		"primary_car_id": WALL_EVENT_PRIMARY_CAR_ID,
		"scope_generation": _wall_event_scope_generation,
		"published": wall_events_published,
		"coalesced": wall_events_coalesced,
		"refused": wall_events_refused,
		"missed_witnesses": wall_event_missed_witnesses,
		"retained": get_wall_event_count(),
		"identity_tick_slots": _wall_event_ids_by_fingerprint.size(),
		"last_event_id": last_id,
		"diagnostic": wall_event_diagnostic,
		"policy_scope_generation": policy_generation,
		"policy_decision": int(_wall_policy_decision),
		"policy_decision_name": WallContactPolicyScript.decision_name(
			int(_wall_policy_decision)
		),
		"policy_tick": _wall_policy_tick,
		"policy_publish": _wall_policy_publish,
		"policy_event_id": _wall_policy_event_id,
		"policy_episode_key": _wall_policy_episode_key,
		"policy_severity_m_s": _wall_policy_severity_m_s,
		"policy_region": int(_wall_policy_region),
		"policy_region_name": region_name,
		"policy_response_normal": _wall_policy_response_normal,
		"policy_refusals": wall_policy_refusals,
		"policy_counters": _wall_policy_scope_counters(),
		"policy_counters_lifetime": lifetime,
		"policy_state": policy_state,
	}


## Retained copy of one event by caller-owned ID, or null when absent/pruned.
func find_wall_event(event_id: String) -> ImpactEvent:
	if wall_event_ledger == null:
		return null
	return wall_event_ledger.find_by_id(event_id)


## Copies of the retained events for one committed tick, oldest first.
func get_wall_events_for_tick(tick_index: int) -> Array[ImpactEvent]:
	if wall_event_ledger == null:
		return []
	return wall_event_ledger.events_for_tick(tick_index)


func has_wall_event_id(event_id: String) -> bool:
	if wall_event_ledger == null:
		return false
	return wall_event_ledger.has_event_id(event_id)


## Deterministic fingerprint of the retained wall records only.
func get_wall_event_content_digest() -> String:
	if wall_event_ledger == null:
		return ""
	return wall_event_ledger.content_digest()


## Same-tick public retry of the accepted committed tick's wall event.
##
## Publication itself happens once, inside `step_once()`, after the pure
## policy decided the tick. This entry point only coalesces: it accepts exactly
## the accepted Result object, the accepted tick and the accepted witness
## fingerprint, and a foreign Result, a stale tick, a retired scope or any
## mutated witness field is refused before an ID, event, ledger entry or policy
## counter can change. A tick the policy suppressed, a tick without a publishable
## witness and a tick whose publication failed have nothing to coalesce, so an
## exact retry of them returns false and changes nothing. An exact retry of a
## published event replays a copy of the saved accepted record under the same
## policy event ID and lets the real ledger coalesce it; the policy is never
## evaluated again, no producer re-runs, no second ID is issued, no new record
## is created, and a coalesced retry increments wall_events_coalesced. Returns
## true only when the record is represented in the ledger. Every refusal is recorded as a
## diagnostic and leaves motor state, body pose, RNG, progress and presentation
## untouched.
func publish_wall_event(result: MotorBodyAdapter.Result) -> bool:
	if result == null:
		return false
	if result != _wall_event_accepted_result \
			or ticks_committed != _wall_event_accepted_tick \
			or failed or halted or _drive_body_pose_stale:
		wall_events_refused += 1
		wall_event_diagnostic = (
			"tick %d wall event refused: result is not the current accepted canonical pair"
			% ticks_committed
		)
		return false
	var snapshot := _wall_witness_snapshot(result)
	var fingerprint := _wall_witness_fingerprint(snapshot)
	if fingerprint != _wall_event_accepted_fingerprint:
		wall_events_refused += 1
		wall_event_diagnostic = (
			"tick %d wall event refused: accepted witness fingerprint mismatch (%s)"
			% [
				ticks_committed,
				_wall_witness_mismatch_field(snapshot, _wall_event_accepted_snapshot),
			]
		)
		return false
	if not result.has_wall_response_witness \
			or not result.has_wall_contact_point:
		# The committed tick already recorded any missed-witness diagnostic;
		# an exact retry of a tick without a witness is inert.
		return false
	var event_id := _wall_event_id_for_tick(ticks_committed, fingerprint)
	if event_id.is_empty():
		# The policy suppressed this tick: no ID was allocated and no event
		# was published, so there is nothing a retry may coalesce.
		return false
	if wall_event_ledger == null or not wall_event_ledger.has_event_id(event_id):
		# The committed-tick publication did not succeed. A retry never
		# publishes; the recorded failure diagnostic stands.
		return false
	var saved_record := _wall_event_accepted_record
	if saved_record == null or saved_record.event_id != event_id:
		return false
	var published := wall_event_ledger.publish(saved_record.copy())
	if published.is_coalesced():
		wall_events_coalesced += 1
		last_wall_event = published.event.copy()
		wall_event_diagnostic = ""
		return true
	wall_events_refused += 1
	wall_event_diagnostic = "tick %d ledger refused wall event %s: %s" % [
		ticks_committed,
		event_id,
		published.reason,
	]
	return false


## Advances the pure wall-contact policy exactly once for the accepted
## COMMITTED tick and publishes the cosmetic event it allows. Called only from
## the committed path of `step_once()`, after the canonical gearbox/CarState pair
## was published, so an adapter refusal, a stale-pose block and a post-commit
## gearbox failure never reach the policy. The policy inputs come only from
## `WallImpactProducer`; the producer is asked once with a probe ID to derive
## them, and only a publish decision rebuilds the record under the policy's
## stable event ID. A suppressed tick allocates no ID and writes no ledger
## entry. Every failure is a diagnostic and leaves motor state, body pose, RNG,
## progress and presentation untouched.
func _advance_wall_policy(result: MotorBodyAdapter.Result) -> void:
	var tick := ticks_committed
	_wall_policy_tick = tick
	_wall_policy_decision = int(WallContactPolicy.Decision.NONE)
	_wall_policy_publish = false
	_wall_policy_event_id = ""
	_wall_policy_episode_key = ""
	_wall_policy_severity_m_s = 0.0
	_wall_policy_region = WallContactPolicy.REGION_UNSET
	_wall_policy_response_normal = Vector3.ZERO
	var mapped := _wall_policy_witness_fields(result, tick)
	var has_witness := bool(mapped["ok"])
	if not has_witness and result.wall_contact:
		if bool(mapped["producer_refused"]):
			wall_events_refused += 1
			wall_event_diagnostic = "tick %d producer refused the wall witness: %s" % [
				tick, str(mapped["reason"])
			]
		else:
			wall_event_missed_witnesses += 1
			wall_event_diagnostic = (
				"tick %d wall contact had no publishable response/contact-point witness"
				% tick
			)
	var severity := 0.0
	var normal := WALL_POLICY_NO_WITNESS_NORMAL
	var region := WallContactPolicy.REGION_UNSET
	if has_witness:
		severity = float(mapped["severity_m_s"])
		normal = mapped["response_normal"]
		region = int(mapped["region"])
	_wall_policy_severity_m_s = severity
	_wall_policy_region = region
	_wall_policy_response_normal = normal
	var input := WallContactPolicyScript.make_input(
		WALL_EVENT_PRIMARY_CAR_ID,
		tick,
		has_witness,
		severity,
		normal,
		"",
		region,
		WALL_EVENT_ID_PREFIX,
		_wall_event_scope_generation
	)
	var outcome := WallContactPolicyScript.evaluate(_wall_policy_state, input)
	if not bool(outcome["ok"]):
		wall_policy_refusals += 1
		wall_event_diagnostic = "tick %d wall policy refused: %s (%s)" % [
			tick, str(outcome["code_name"]), str(outcome["error"])
		]
		return
	_wall_policy_state = outcome["state"]
	_wall_policy_decision = int(outcome["decision"])
	_wall_policy_publish = bool(outcome["publish"])
	_wall_policy_event_id = str(outcome["event_id"])
	_wall_policy_episode_key = str(outcome["episode_key"])
	if not _wall_policy_publish:
		return
	# Identity is pinned to this accepted witness state only when the policy
	# publishes, so a suppressed tick leaves the per-tick ID map empty.
	_wall_event_ids_by_fingerprint[tick] = {
		_wall_event_accepted_fingerprint: _wall_policy_event_id
	}
	_publish_wall_event_id(result, _wall_policy_event_id, tick)


## Policy inputs of one committed tick, derived only through
## `WallImpactProducer`. `ok` is false when the tick carries no publishable
## wall witness or the producer refuses it; `producer_refused` distinguishes
## the two so the caller records the right diagnostic.
func _wall_policy_witness_fields(
	result: MotorBodyAdapter.Result, tick_index: int
) -> Dictionary:
	if not result.has_wall_response_witness or not result.has_wall_contact_point:
		return {"ok": false, "producer_refused": false, "reason": "no wall witness"}
	var probe := WallImpactProducerScript.produce(
		result,
		adapter_config,
		WALL_EVENT_PRIMARY_CAR_ID,
		WALL_POLICY_PROBE_EVENT_ID,
		"",
		tick_index
	)
	if probe.is_refused():
		return {"ok": false, "producer_refused": true, "reason": probe.reason}
	var event: ImpactEvent = probe.event
	return {
		"ok": true,
		"producer_refused": false,
		"reason": "",
		"severity_m_s": event.severity_m_s,
		"response_normal": event.contact_normal_world_m,
		"region": int(event.region),
	}


## Builds one wall record under `event_id` through the pure producer and
## forwards it to the lab-owned ledger. Shared by the committed-tick publication
## and the same-tick retry, which the ledger coalesces. Every refusal is a
## diagnostic; nothing here touches motor, body, gearbox or policy state.
func _publish_wall_event_id(
	result: MotorBodyAdapter.Result, event_id: String, tick: int
) -> bool:
	var outcome := WallImpactProducerScript.produce(
		result, adapter_config, WALL_EVENT_PRIMARY_CAR_ID, event_id, "", tick
	)
	if outcome.is_refused():
		wall_events_refused += 1
		wall_event_diagnostic = "tick %d producer refused wall event %s: %s" % [
			tick, event_id, outcome.reason
		]
		return false
	var published := WallImpactProducerScript.publish(
		outcome.event, wall_event_ledger
	)
	if published.is_published():
		wall_events_published += 1
		last_wall_event = published.event.copy()
		_wall_event_accepted_record = published.event.copy()
		wall_event_diagnostic = ""
		return true
	if published.is_coalesced():
		wall_events_coalesced += 1
		last_wall_event = published.event.copy()
		# A coalesced onset still leaves the retained record under this event
		# ID, so a later same-tick retry must replay that record instead of
		# reporting an unrecorded refusal.
		_wall_event_accepted_record = published.event.copy()
		wall_event_diagnostic = ""
		return true
	wall_events_refused += 1
	wall_event_diagnostic = "tick %d ledger refused wall event %s: %s" % [
		tick, event_id, published.reason
	]
	return false


## The policy event ID allocated for one accepted tick and witness fingerprint,
## or empty when the policy suppressed that tick or allocated nothing.
func _wall_event_id_for_tick(tick_index: int, fingerprint: String) -> String:
	if not _wall_event_ids_by_fingerprint.has(tick_index):
		return ""
	var ids_for_tick: Dictionary = _wall_event_ids_by_fingerprint[tick_index]
	return String(ids_for_tick.get(fingerprint, ""))


## Per-scope policy counters: the component's lifetime totals minus the totals
## recorded when the current scope began.
func _wall_policy_scope_counters() -> Dictionary:
	if _wall_policy_state == null:
		return {}
	var lifetime := _wall_policy_state.counters()
	var scoped := {}
	for key in WallContactPolicyScript.COUNTER_KEYS:
		scoped[key] = (
			int(lifetime.get(key, 0))
			- int(_wall_policy_scope_start_counters.get(key, 0))
		)
	return scoped


## Full authoritative witness snapshot at acceptance time. Stored by value
## because the accepted Result remains caller-owned and mutable. Every field
## the producer rebuilds, plus the status and witness flags that gate it, is
## captured so no mutation can pass as the accepted state.
static func _wall_witness_snapshot(
	result: MotorBodyAdapter.Result
) -> Dictionary:
	var committed_velocity := Vector3.ZERO
	if result.committed_state != null:
		committed_velocity = MotorBodyAdapter.road_vector_to_world(
			result.committed_state.velocity_m_s
		)
	return {
		"status": int(result.status),
		"has_response_witness": result.has_wall_response_witness,
		"has_contact_point": result.has_wall_contact_point,
		"wall_contact": result.wall_contact,
		"point": result.wall_contact_point,
		"normal": result.wall_contact_normal,
		"pre_velocity": result.wall_pre_response_velocity_world_m_s,
		"post_velocity": result.wall_post_response_velocity_world_m_s,
		"frame_origin": result.wall_contact_transform.origin,
		"frame_basis": result.wall_contact_transform.basis,
		"committed_velocity": committed_velocity,
	}


## Deterministic fingerprint of one full witness snapshot. Equal fingerprints
## are exact retries of the same accepted state; any difference refuses the
## retry instead of issuing another per-tick ID.
static func _wall_witness_fingerprint(snapshot: Dictionary) -> String:
	var parts := [
		ImpactEventScript.encode_for_digest(int(snapshot["status"])),
		ImpactEventScript.encode_for_digest(
			bool(snapshot["has_response_witness"])
		),
		ImpactEventScript.encode_for_digest(bool(snapshot["has_contact_point"])),
		ImpactEventScript.encode_for_digest(bool(snapshot["wall_contact"])),
		ImpactEventScript.encode_for_digest(snapshot["point"]),
		ImpactEventScript.encode_for_digest(snapshot["normal"]),
		ImpactEventScript.encode_for_digest(snapshot["pre_velocity"]),
		ImpactEventScript.encode_for_digest(snapshot["post_velocity"]),
		ImpactEventScript.encode_for_digest(snapshot["frame_origin"]),
		ImpactEventScript.encode_for_digest(snapshot["frame_basis"]),
		ImpactEventScript.encode_for_digest(snapshot["committed_velocity"]),
	]
	var joined := ""
	for index in range(parts.size()):
		if index > 0:
			joined += "|"
		joined += parts[index]
	return joined


## Names the first authoritative witness field that differs from the accepted
## snapshot, for a specific refusal diagnostic.
func _wall_witness_mismatch_field(
	snapshot: Dictionary, accepted: Dictionary
) -> String:
	if int(snapshot["status"]) != int(accepted["status"]):
		return "adapter result status"
	if bool(snapshot["has_response_witness"]) != bool(accepted["has_response_witness"]):
		return "wall response witness flag"
	if bool(snapshot["has_contact_point"]) != bool(accepted["has_contact_point"]):
		return "wall contact point witness flag"
	if bool(snapshot["wall_contact"]) != bool(accepted["wall_contact"]):
		return "wall contact flag"
	if snapshot["point"] != accepted["point"]:
		return "contact point"
	if snapshot["normal"] != accepted["normal"]:
		return "contact normal"
	if snapshot["pre_velocity"] != accepted["pre_velocity"]:
		return "pre-response velocity"
	if snapshot["post_velocity"] != accepted["post_velocity"]:
		return "post-response velocity"
	if snapshot["frame_origin"] != accepted["frame_origin"] \
			or snapshot["frame_basis"] != accepted["frame_basis"]:
		return "collision frame"
	if snapshot["committed_velocity"] != accepted["committed_velocity"]:
		return "committed planar velocity"
	return "witness state"


## Presentation-side counters for validation reporting. These describe
## presentation activity only; they never gate or alter the simulation run.
func get_presentation_telemetry() -> Dictionary:
	return {
		"hud_layer_present": hud_layer != null and is_instance_valid(hud_layer),
		"hud_instance_present": speed_hud != null and is_instance_valid(speed_hud),
		"hud_updates": hud_updates,
		"hud_rejected_updates": hud_rejected_updates,
		"hud_error": hud_error,
		"camera_mode": int(get_camera_mode()),
		"camera_mode_name": get_camera_mode_name(),
		"camera_mode_cycles": camera_mode_cycles,
		"rear_view_held": is_rear_view_held(),
		"rear_view_holds": rear_view_holds,
	}


## Exactly one integration call. Shared by `_physics_process()` and by tests;
## there is no other place that calls the adapter.
func step_once(command) -> MotorBodyAdapter.Result:
	if failed or halted:
		return null
	# A state-only drive restore leaves the body transform unreconciled. No
	# tick is allowed until explicit reset reconciles the body pose.
	if _drive_body_pose_stale:
		return null
	if body == null or hull_shape == null or state == null \
			or tuning == null or adapter_config == null:
		_fail("incomplete laboratory")
		return null
	if _course_limit_reached():
		_halt("course limit reached")
		return null
	# Exactly one drift proposal per adapter step attempt, before the adapter
	# consumes it. The proposal is pure: it mutates no input, and a refusal
	# leaves `drift_state` untouched. The motor receives the neutral grip input
	# when the proposal is refused, so a refused proposal cannot change the
	# motor input. The locals are deliberately named apart from the `drift_blend`
	# member: a same-named local would shadow it, leaving the committed
	# telemetry and drift log at their neutral values while the motor still
	# received the proposal.
	var drift_proposal = null
	var motor_drift_blend := 0.0
	var motor_stability_factor := 1.0
	if drift_state != null and drift_tuning != null:
		drift_proposal = DriftPhaseModelScript.propose(
			state, command, drift_state, drift_tuning, DT,
			_drift_impact_speed_loss_m_s
		)
		if drift_proposal == null:
			drift_refusals += 1
		else:
			motor_drift_blend = drift_proposal.drift_blend
			motor_stability_factor = drift_proposal.stability_factor
	# Advance the one surge episode before the adapter consumes its grant. A
	# refused drift proposal leaves the episode unchanged and grants nothing.
	var motor_surge_grant := _advance_surge(drift_proposal)
	var result := AdapterScript.step(
		body, hull_shape, state, command, tuning, adapter_config, DT,
		motor_drift_blend, motor_stability_factor, motor_surge_grant
	)
	steps_called += 1
	last_result = result
	if result.status == MotorBodyAdapter.Status.COMMITTED:
		if result.committed_state == null or not result.committed_state.is_finite():
			# The adapter already advanced the body for this COMMITTED tick, so
			# even a missing or nonfinite record leaves the pose unreconciled. No
			# gearbox proposal happened; there is no canonical state to restore.
			_mark_body_pose_stale(DRIVE_BODY_POSE_STALE_HALT)
			_fail("nonfinite committed state")
			return result
		# The adapter commit is irreversible from here: the body transform has
		# already advanced. Remember the physical record for diagnostics and
		# retain the canonical gearbox state. If any later gearbox step cannot
		# publish a valid mirrored pair, the canonical gearbox returns to this
		# pre-tick state and `state` stays at the last successfully published
		# pair; the body pose is marked unreconciled and the run halts without
		# publishing an unmirrored or mismatched record as the committed pair.
		var committed := result.committed_state
		last_committed_physical = committed.copy()
		var pre_tick_gearbox := gearbox.get_state()
		var proposal := gearbox.propose(committed, DT)
		if proposal == null:
			_reject_gearbox_step(
				"gearbox proposal refused after the irreversible COMMITTED physical tick; "
				+ _rollback_pre_tick_gearbox(pre_tick_gearbox)
				+ " and no CarState was published"
			)
			return result
		var published := gearbox.mirror_gear(committed)
		if published == null:
			_reject_gearbox_step(
				"gearbox mirror refused after the irreversible COMMITTED physical tick; "
				+ _rollback_pre_tick_gearbox(pre_tick_gearbox)
				+ " and no CarState was published"
			)
			return result
		if int(published.gear_index) != int(proposal.gear_index) or not published.is_finite():
			_reject_gearbox_step(
				(
					"gearbox mirror disagreed with the canonical gear after the irreversible "
					+ "COMMITTED physical tick (canonical=%d mirrored=%d); "
					+ _rollback_pre_tick_gearbox(pre_tick_gearbox)
					+ " and no mismatched CarState was published"
				) % [int(proposal.gear_index), int(published.gear_index)]
			)
			return result
		state = published
		ticks_committed += 1
		_record_shift_event(proposal)
		var previous_drift_phase := drift_phase
		# Commit the drift proposal for this published tick. A refused proposal
		# leaves the prior drift state and records no transition; the neutral
		# motor input already reproduced grip on this tick.
		if drift_proposal != null:
			drift_state = drift_proposal.state
			drift_phase = drift_proposal.phase
			drift_blend = drift_proposal.drift_blend
			drift_stability_factor = drift_proposal.stability_factor
			drift_slip_deg = drift_proposal.slip_deg
			drift_sign = drift_proposal.drift_sign
			drift_event = drift_proposal.event
			_append_drift_log(drift_proposal, false)
		else:
			_append_drift_log(null, true)
		_drift_impact_speed_loss_m_s = _measured_impact_speed_loss(result)
		# Only one selected wall witness exists per committed tick. Snapshot its
		# full authoritative state now, before the policy runs; retries of this
		# exact tick must match this snapshot, and old maps are cleared so they
		# cannot grow with a long laboratory run.
		_wall_event_ids_by_fingerprint.clear()
		_wall_event_accepted_result = result
		_wall_event_accepted_tick = ticks_committed
		_wall_event_accepted_snapshot = _wall_witness_snapshot(result)
		_wall_event_accepted_fingerprint = _wall_witness_fingerprint(
			_wall_event_accepted_snapshot
		)
		_wall_event_accepted_record = null
		# The physical tick and the mirrored canonical pair are both published
		# now. Only this committed path advances the wall-contact policy and may
		# publish a wall event; every earlier refusal, stale-pose block and
		# post-commit gearbox failure returns first.
		_advance_wall_policy(result)
		_update_telemetry(result)
		_append_tick_log(result)
		_update_presentation()
		_update_audio_feedback(command)
		if drift_proposal != null and drift_phase != previous_drift_phase:
			drift_phase_committed.emit(drift_phase)
		return result
	var reason := result.rejection_reason
	if reason.is_empty():
		reason = "adapter refused the tick"
	_fail(reason)
	return result


func is_visually_failed() -> bool:
	return _material != null and _material.albedo_color.is_equal_approx(FAILURE_COLOR)


func get_road_station_m() -> float:
	if state == null:
		return 0.0
	return (state.position_m - start_position_m).dot(_straight_axis_m)


## Re-base the course-envelope straight axis and origin for a measurement
## continuation (for example a comparison runoff). The axis is normalized; a
## zero axis leaves the current axis unchanged.
func set_measurement_axis(p_axis: Vector2, p_origin: Vector2) -> void:
	if p_axis.length() > 0.0:
		_straight_axis_m = p_axis.normalized()
	start_position_m = p_origin


## Read-only course-envelope query over the projected station, mirroring the
## private limit check that gates `step_once()`. Validation uses it to pin both
## limits without driving an adapter tick from a synthetic pose.
func is_course_limit_reached() -> bool:
	return _course_limit_reached()


func get_telemetry() -> Dictionary:
	return {
		"steps_called": steps_called,
		"ticks_committed": ticks_committed,
		"physics_callbacks": physics_callbacks,
		"total_accepted_motion_m": total_accepted_motion_m,
		"max_speed_m_s": max_speed_m_s,
		"max_substeps": max_substeps,
		"contact_ticks": contact_ticks,
		"wall_contact_ticks": wall_contact_ticks,
		"max_prediction_discrepancy_m": max_prediction_discrepancy_m,
		"max_commit_gap_m": max_commit_gap_m,
		"max_remainder_m": max_remainder_m,
		"tick_log_entries": tick_log.size(),
		"tick_log_dropped": tick_log_dropped,
		"road_station_m": get_road_station_m(),
		"gear_index": 0 if state == null else int(state.gear_index),
		"gear_shift_events": gear_shift_events.size(),
		"gear_shift_events_dropped": gear_shift_events_dropped,
		"gearbox_refusals": gearbox_refusals,
		"drive_restores": drive_restores,
		"drive_restore_refusals": drive_restore_refusals,
		"drive_replay_blocked": _drive_body_pose_stale,
		"body_pose_reconciled": not _drive_body_pose_stale,
		"drift_phase": drift_phase,
		"drift_blend": drift_blend,
		"drift_stability_factor": drift_stability_factor,
		"drift_slip_deg": drift_slip_deg,
		"drift_event": drift_event,
		"drift_refusals": drift_refusals,
		"drift_log_entries": drift_log.size(),
		"drift_log_dropped": drift_log_dropped,
		"surge_active": _surge_active,
		"surge_triggers": _surge_triggers,
		"surge_grant_m_s": _surge_grant_m_s,
		"surge_cumulative_grant_m_s": _surge_cumulative_grant_m_s,
		"surge_since_trigger_s": _surge_since_trigger_s,
		"surge_cooldown_remaining_s": _surge_cooldown_remaining_s,
		"failed": failed,
		"failure_reason": failure_reason,
		"halted": halted,
		"halt_reason": halt_reason,
		"completed": completed,
	}


## Read-only drift-phase telemetry for validation. `log_entries` is bounded by
## `MAX_TICK_LOG`; `log_dropped` counts entries beyond that cap. The per-tick
## `drift_log` is the laboratory-owned record of phase, blend, stability
## factor, slip, drift sign and transition event for every committed tick.
func get_drift_telemetry() -> Dictionary:
	return {
		"phase": drift_phase,
		"phase_name": _drift_phase_name(drift_phase),
		"blend": drift_blend,
		"stability_factor": drift_stability_factor,
		"slip_deg": drift_slip_deg,
		"drift_sign": drift_sign,
		"event": drift_event,
		"event_name": _drift_event_name(drift_event),
		"refusals": drift_refusals,
		"log_entries": drift_log.size(),
		"log_dropped": drift_log_dropped,
	}


## Read-only surge telemetry for validation. `grant_m_s` is the per-tick
## increment applied to the adapter on the most recent committed tick;
## `cumulative_grant_m_s` is the pure curve's total grant at `since_trigger_s`.
## `cooldown_remaining_s` is the post-trigger lockout that gates a new trigger.
func get_surge_telemetry() -> Dictionary:
	return {
		"active": _surge_active,
		"since_trigger_s": _surge_since_trigger_s,
		"cooldown_remaining_s": _surge_cooldown_remaining_s,
		"triggers": _surge_triggers,
		"grant_m_s": _surge_grant_m_s,
		"cumulative_grant_m_s": _surge_cumulative_grant_m_s,
		"delta_m_s": 0.0 if surge_tuning == null else surge_tuning.delta_m_s,
		"duration_s": 0.0 if surge_tuning == null else surge_tuning.duration_s,
		"cooldown_s": 0.0 if surge_tuning == null else surge_tuning.cooldown_s,
	}


# --- Construction ----------------------------------------------------------


func _read_straight_spec() -> String:
	if lab_manifest.is_empty():
		return "handling lab manifest is absent"
	var bays: Array = lab_manifest.get("bays", [])
	var straight: Dictionary = {}
	for bay in bays:
		if String(bay.get("bay_id", "")) == "straight":
			straight = bay
			break
	if straight.is_empty():
		return "straight bay is absent from the handling lab manifest"
	for section in straight.get("sections", []):
		if String(section.get("section_id", "")) == "straight.main":
			var length := float(section.get("length_m", 0.0))
			if not is_finite(length) or length <= 0.0:
				return "straight.main has a nonpositive length"
			_straight_length_m = length
			return ""
	return "straight.main section is absent from the straight bay"


func _build_car() -> void:
	var size := Vector3(1.8, 1.0, 3.8)
	if adapter_config != null and _finite_positive_vec3(adapter_config.hull_size_m):
		size = adapter_config.hull_size_m
	body = CharacterBody3D.new()
	body.name = "LabCar"
	hull_shape = BoxShape3D.new()
	hull_shape.size = size
	var shape_node := CollisionShape3D.new()
	shape_node.name = "HullShape"
	shape_node.shape = hull_shape
	body.add_child(shape_node)
	var box := BoxMesh.new()
	box.size = size
	graybox_mesh = MeshInstance3D.new()
	graybox_mesh.name = "GrayboxMesh"
	graybox_mesh.mesh = box
	_material = StandardMaterial3D.new()
	_material.albedo_color = GRAYBOX_COLOR
	_material.roughness = 0.9
	graybox_mesh.material_override = _material
	body.add_child(graybox_mesh)
	add_child(body)


func _build_camera_rig() -> void:
	camera_rig = CameraRigScript.new()
	camera_rig.name = "ChaseCameraRig"
	add_child(camera_rig)
	var viewport := get_viewport()
	if viewport != null and not camera_rig.attach_to_viewport(viewport):
		camera_rig.get_camera().current = true
	if body != null:
		camera_rig.set_target(body)


## Builds the laboratory's one `VehicleFeedbackPlayer`. The component owns its
## two voices and performs its own bounded reference setup on entrance. This
## owner starts both voices parked at the idle targets `setup()` installs;
## headless dummy audio accepts the play flags but proves no audible output.
## Repeated calls are refused so `configure()` can never leave duplicate
## players or voices behind.
func _build_audio_feedback() -> void:
	if feedback_player != null and is_instance_valid(feedback_player):
		return
	var player := VehicleFeedbackScript.new()
	player.name = "VehicleFeedback"
	add_child(player)
	feedback_player = player
	if not player.is_setup_complete():
		audio_error = player.get_last_error()
		print("[drive_lab] PRESENTATION DEFECT: ", audio_error)
		return
	var engine_player := player.get_engine_player()
	var tire_player := player.get_tire_player()
	if engine_player != null and tire_player != null:
		engine_player.play()
		tire_player.play()


## Builds the laboratory's own presentation nodes: one `CanvasLayer` carrying
## exactly one `SpeedHud` instance. Both are children of the laboratory, so
## freeing the laboratory frees them. A HUD that cannot be instantiated is
## recorded as a presentation defect and reported, never faked.
func _build_presentation() -> void:
	hud_layer = CanvasLayer.new()
	hud_layer.name = "DriveLabHudLayer"
	add_child(hud_layer)
	var instance = SpeedHudScene.instantiate()
	if instance == null or not (instance is SpeedHud):
		if instance != null:
			instance.free()
		hud_error = "speed HUD scene did not instantiate a SpeedHud"
		print("[drive_lab] PRESENTATION DEFECT: ", hud_error)
		return
	instance.name = "SpeedHud"
	hud_layer.add_child(instance)
	speed_hud = instance as SpeedHud


func _make_authored_start() -> Dictionary:
	var spawn := Vector3(-360.0, 0.0, 60.0)
	var heading := 0.0
	if _lab != null:
		var marker := _lab.get_node_or_null("Spawn_straight") as Marker3D
		if marker != null:
			spawn = marker.global_position
			heading = builder_heading_to_state(
				deg_to_rad(float(marker.get_meta("heading_deg")))
			)
		elif not lab_manifest.is_empty():
			for bay in lab_manifest.get("bays", []):
				if String(bay.get("bay_id", "")) == "straight":
					spawn = bay.get("origin", spawn)
					heading = builder_heading_to_state(
						deg_to_rad(float(bay.get("yaw_deg", 0.0)))
				)
					break
	return {
		"spawn": spawn, "heading": heading,
		"position": AdapterScript.world_vector_to_road(spawn),
	}


func _apply_start_pose(captured_start: Dictionary = {}) -> void:
	var start := _make_authored_start() if captured_start.is_empty() else captured_start
	var spawn: Vector3 = start.spawn
	var heading: float = start.heading
	state = CarStateScript.new()
	# A fresh spawn starts a fresh complete pair: canonical gear 1, zero dwell,
	# zero rpm, and the published mirror agreeing with both.
	if gearbox != null:
		gearbox.reset()
	state.position_m = start.position
	state.heading_rad = heading
	start_position_m = state.position_m
	# The authored straight axis comes from the same converted heading that
	# sets the nose and the installed body basis. Deriving it from `state`
	# keeps the three consumers consistent; a zero heading gives (0, 1) exactly.
	_straight_axis_m = Vector2(sin(state.heading_rad), cos(state.heading_rad))
	if body == null or hull_shape == null:
		return
	var support_y := hull_shape.size.y * 0.5 + HULL_REST_CLEARANCE_M
	body.global_transform = Transform3D(
		AdapterScript.basis_from_heading(heading),
		Vector3(spawn.x, support_y, spawn.z)
	)


# --- Per-tick internals ----------------------------------------------------


func _sample_keyboard_command():
	# Existing headless scripts bypass this path; live Practice alone normalizes input.
	var command := _keyboard_controls.sample(
		0.0,
		1.0 if _keyboard_action_pressed("throttle") else 0.0,
		1.0 if _keyboard_action_pressed("brake") else 0.0,
		1.0 if _keyboard_action_pressed("handbrake") else 0.0,
		_keyboard_action_pressed("reset"), DT,
		_keyboard_action_pressed("steer_left"),
		_keyboard_action_pressed("steer_right")
	)
	if command == null:
		return DriverCommandScript.create()
	if _reset_gate.sample(command, DT):
		reset_to_authored_start()
		return DriverCommandScript.create()
	return command


func _keyboard_action_pressed(p_action: String) -> bool:
	for code in _keyboard_preset.bindings.get(p_action, []):
		if _keys.get(int(code), false):
			return true
	return false


## Apply the selected Practice car through the committed normal recipe mapper.
## Returns false without changing tuning when the recipe is missing or invalid.
func apply_selected_car(p_car_id: String) -> bool:
	var catalog := CarCatalogScript.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")
	if not catalog.get("ok", false):
		return false
	var entry := CarCatalogScript.entry_by_id(catalog["entries"], p_car_id)
	if entry.is_empty():
		return false
	var text := FileAccess.get_file_as_string("res://" + str(entry["source_path"]))
	var recipe: Variant = CarCatalogScript.StrictJson.new(text).parse()
	if not recipe is Dictionary or recipe.get("car_id") != p_car_id or recipe.get("revision") != entry["revision"]:
		return false
	var engine: Variant = recipe.get("engine")
	if not engine is Dictionary:
		return false
	var top_speed: Variant = engine.get("top_speed_kmh")
	if not (top_speed is float or top_speed is int) or not is_finite(float(top_speed)) or float(top_speed) <= 0.0:
		return false
	var mapped := HandlingRecipeMapperScript.map_handling(recipe)
	if not mapped.ok:
		return false
	var candidate := RaceRecipeTuningScript.from_handling(mapped.handling)
	if candidate == null or not candidate.is_valid():
		return false
	candidate.surge_speed_cap_m_s = float(top_speed) / 3.6
	tuning = candidate
	selected_car_id = p_car_id
	_selected_tuning_applied = true
	return true


func _course_limit_reached() -> bool:
	if state == null or hull_shape == null:
		return false
	var station := (state.position_m - start_position_m).dot(_straight_axis_m)
	var half_length := hull_shape.size.z * 0.5
	if station + half_length >= _straight_length_m - COURSE_END_MARGIN_M:
		return true
	if station - half_length <= -COURSE_START_MARGIN_M:
		return true
	return false


func _update_telemetry(result: MotorBodyAdapter.Result) -> void:
	total_accepted_motion_m += result.accepted_motion_m.length()
	max_speed_m_s = maxf(max_speed_m_s, state.speed_m_s())
	max_substeps = maxi(max_substeps, result.substeps)
	if result.contact:
		contact_ticks += 1
	if result.wall_contact:
		wall_contact_ticks += 1
	max_prediction_discrepancy_m = maxf(
		max_prediction_discrepancy_m, result.prediction_commit_discrepancy_m
	)
	max_commit_gap_m = maxf(
		max_commit_gap_m, result.accepted_motion_m.distance_to(result.proposed_motion_m)
	)
	max_remainder_m = maxf(max_remainder_m, result.remainder_m)


func _append_tick_log(result: MotorBodyAdapter.Result) -> void:
	if tick_log.size() >= MAX_TICK_LOG:
		tick_log_dropped += 1
		return
	tick_log.append({
		"tick": ticks_committed,
		"callback_index": physics_callbacks,
		"status": int(result.status),
		"position_m": state.position_m,
		"velocity_m_s": state.velocity_m_s,
		"heading_rad": state.heading_rad,
		"grounded": state.grounded,
		"reverse_engaged": state.reverse_engaged,
		"gear_index": int(state.gear_index),
		"normalized_rpm": float(gearbox.get_state().normalized_rpm) if gearbox != null else 0.0,
		"body_transform": body.global_transform,
		"substeps": result.substeps,
		"contact": result.contact,
		"wall_contact": result.wall_contact,
		"proposed_motion_m": result.proposed_motion_m,
		"accepted_motion_m": result.accepted_motion_m,
		"prediction_commit_discrepancy_m": result.prediction_commit_discrepancy_m,
		"remainder_m": result.remainder_m,
	})


## Contact-induced speed change of one committed adapter result, m/s. Only the
## authoritative wall-response witness carries a real pre/post pair; a clean
## tick or an unwitnessed contact reports zero. This is the drift model's
## `impact_speed_loss_m_s` input, consumed on the following tick because the
## drift proposal must be made before the current tick's physics.
func _measured_impact_speed_loss(result: MotorBodyAdapter.Result) -> float:
	if result == null or not result.has_wall_response_witness:
		return 0.0
	var pre: Vector3 = result.wall_pre_response_velocity_world_m_s
	var post: Vector3 = result.wall_post_response_velocity_world_m_s
	var loss := (pre - post).length()
	if is_nan(loss) or is_inf(loss):
		return 0.0
	return loss


## Appends one committed tick's drift telemetry. `proposal` is null when the
## pure model refused the tick; the entry then reports the prior drift state
## with `refused` true and no transition event, because the motor input was
## neutral and no phase advanced.
func _append_drift_log(proposal, refused: bool) -> void:
	if drift_log.size() >= MAX_TICK_LOG:
		drift_log_dropped += 1
		return
	var event := DriftPhaseModelScript.Event.NONE
	if proposal != null:
		event = proposal.event
	drift_log.append({
		"tick": ticks_committed,
		"phase": drift_phase,
		"phase_name": _drift_phase_name(drift_phase),
		"blend": drift_blend,
		"stability_factor": drift_stability_factor,
		"slip_deg": drift_slip_deg,
		"event": event,
		"event_name": _drift_event_name(event),
		"drift_sign": drift_sign,
		"refused": refused,
		"surge_active": _surge_active,
		"surge_grant_m_s": _surge_grant_m_s,
		"surge_cumulative_grant_m_s": _surge_cumulative_grant_m_s,
		"surge_since_trigger_s": _surge_since_trigger_s,
		"surge_cooldown_remaining_s": _surge_cooldown_remaining_s,
		"surge_triggers": _surge_triggers,
	})


var _surge_qualifying := false

## `drift_slip_deg` keeps the `CarState`/`DriftPhaseModel` convention (positive
## when the velocity is right of the nose) for telemetry and the HUD.
## `SurgePolicy` expects nose-rotation-positive slip (`slip * zone_sign`), as
## the race style sample also passes it, so the sample negates it.
func _surge_sample(drift_proposal) -> Dictionary:
	var context := qualification_turn_context
	return {
		"lap": context.get("lap", -1), "turn_key": context.get("turn_key", ""),
		"zone_sign": context.get("zone_sign", 0), "grounded": state.grounded,
		"speed": state.speed_m_s(), "slip_deg": -drift_slip_deg,
		"drift_sign": drift_sign, "contact": last_result.contact if last_result != null else false,
		"reset": context.get("reset", false), "immunity": context.get("immunity", false),
		"phase": drift_phase, "event": drift_proposal.event,
		"forward_travel": context.get("forward_travel_m", 0.0),
		"valid_travel": context.get("valid_travel", false),
		"course_heading": context.get("course_heading_deg", 0.0),
	}


## Advances the laboratory's one surge episode by one tick and returns the
## per-tick forward-speed grant for the adapter.
##
## A clean drift exit (steering unwind or low speed) starts a surge when the
## retrigger cooldown has elapsed and the tuning delta is positive. The pure
## `ArcadeMotor.surge_grant_m_s` curve is sampled with a zero start gate: the
## design's cooldown is a post-trigger lockout owned by
## `_surge_cooldown_remaining_s`, not a delay before the exit boost, so the
## ramp begins on the trigger tick (docs/GAME_DESIGN.md:31,
## docs/BENCHMARKS.md:34). The curve is cumulative, so the applied grant is its
## difference across the tick. A refused drift proposal or a nonpositive delta
## leaves the episode unchanged and grants nothing.
func _advance_surge(drift_proposal) -> float:
	if drift_proposal == null:
		return 0.0
	if surge_tuning == null or not surge_tuning.is_valid():
		return 0.0
	var delta := surge_tuning.delta_m_s
	var duration := surge_tuning.duration_s
	var cooldown := surge_tuning.cooldown_s
	if not controlled_surge_test:
		_surge_active = _surge_policy.active
		_surge_cooldown_remaining_s = _surge_policy.cooldown
	if delta <= 0.0 or duration <= 0.0:
		return 0.0
	# The lockout counts down every tick, including after the ramp completes, so
	# a later clean exit can re-arm only after the full cooldown.
	_surge_cooldown_remaining_s = maxf(0.0, _surge_cooldown_remaining_s - DT)
	var qualify := controlled_surge_test and _is_clean_recovery_event(drift_proposal.event)
	if not controlled_surge_test:
		var sample := _surge_sample(drift_proposal)
		var decision := SurgePolicyScript.evaluate(_surge_policy, sample, DT)
		_surge_policy = decision.state
		qualify = bool(decision.grant)
		_surge_qualifying = bool(decision.get("qualifying", false))
	if not _surge_active and _surge_cooldown_remaining_s <= 0.0 \
			and qualify:
		_surge_active = true
		_surge_policy.active = true
		_surge_since_trigger_s = 0.0
		_surge_cooldown_remaining_s = cooldown
		_surge_triggers += 1
		_surge_cumulative_grant_m_s = ArcadeMotorScript.surge_grant_m_s(
			delta, duration, 0.0, 0.0
		)
		_surge_grant_m_s = _surge_cumulative_grant_m_s
		return _surge_grant_m_s
	if not _surge_active:
		_surge_grant_m_s = 0.0
		return 0.0
	_surge_since_trigger_s += DT
	var cumulative := ArcadeMotorScript.surge_grant_m_s(
		delta, duration, 0.0, _surge_since_trigger_s
	)
	_surge_grant_m_s = maxf(0.0, cumulative - _surge_cumulative_grant_m_s)
	_surge_cumulative_grant_m_s = cumulative
	if _surge_since_trigger_s >= duration:
		_surge_active = false
		_surge_policy.active = false
	return _surge_grant_m_s


## True for the drift-model events that represent a clean drift exit: the
## steering-unwind and low-speed recoveries. A major impact or an airborne
## landing is not a clean exit and must not start a surge.
static func _is_clean_recovery_event(event: int) -> bool:
	return (
		event == DriftPhaseModelScript.Event.STEERING_UNWIND_RECOVERY
		or event == DriftPhaseModelScript.Event.LOW_SPEED_RECOVERY
	)


func _drift_phase_name(phase: int) -> String:
	match phase:
		DriftPhaseModelScript.Phase.GRIP:
			return "GRIP"
		DriftPhaseModelScript.Phase.ENTRY:
			return "ENTRY"
		DriftPhaseModelScript.Phase.SUSTAINED:
			return "SUSTAINED"
		DriftPhaseModelScript.Phase.RECOVERY:
			return "RECOVERY"
		DriftPhaseModelScript.Phase.AIRBORNE:
			return "AIRBORNE"
	return "UNKNOWN"


func _drift_event_name(event: int) -> String:
	match event:
		DriftPhaseModelScript.Event.NONE:
			return "NONE"
		DriftPhaseModelScript.Event.DRIFT_ENTRY_HANDBRAKE:
			return "DRIFT_ENTRY_HANDBRAKE"
		DriftPhaseModelScript.Event.DRIFT_ENTRY_ASSIST_BRAKE:
			return "DRIFT_ENTRY_ASSIST_BRAKE"
		DriftPhaseModelScript.Event.DRIFT_SUSTAINED:
			return "DRIFT_SUSTAINED"
		DriftPhaseModelScript.Event.STEERING_UNWIND_RECOVERY:
			return "STEERING_UNWIND_RECOVERY"
		DriftPhaseModelScript.Event.LOW_SPEED_RECOVERY:
			return "LOW_SPEED_RECOVERY"
		DriftPhaseModelScript.Event.MAJOR_IMPACT_RECOVERY:
			return "MAJOR_IMPACT_RECOVERY"
		DriftPhaseModelScript.Event.AIRBORNE:
			return "AIRBORNE"
		DriftPhaseModelScript.Event.LANDED_RECOVERY:
			return "LANDED_RECOVERY"
		DriftPhaseModelScript.Event.GRIP_RESTORED:
			return "GRIP_RESTORED"
	return "UNKNOWN"


func _sync_camera() -> void:
	if camera_rig != null and is_instance_valid(camera_rig):
		camera_rig.update_target_pose(0.0)


## Refreshes every presentation consumer from the committed state: the camera
## pose and the speed HUD. Called after the initial pose and after every
## committed tick, so no presentation read ever observes an uncommitted state.
func _update_presentation() -> void:
	_sync_camera()
	_update_speed_hud()


## Pushes one committed `CarState` into the HUD. The cue is the honest grip
## phase for a flat straight: no slip reading, no qualifying claim. A rejected
## update is counted and recorded, because silently presenting a stale or wrong
## readout would be worse than reporting the defect.
func _update_speed_hud() -> void:
	if speed_hud == null or not is_instance_valid(speed_hud):
		return
	if state == null or not state.is_finite():
		hud_rejected_updates += 1
		hud_error = "committed state is absent or nonfinite at a HUD refresh"
		return
	var phase := SpeedHudScript.DriftPhase.GRIP
	match drift_phase:
		DriftPhaseModelScript.Phase.ENTRY: phase = SpeedHudScript.DriftPhase.ENTRY
		DriftPhaseModelScript.Phase.SUSTAINED: phase = SpeedHudScript.DriftPhase.SUSTAINED
		DriftPhaseModelScript.Phase.RECOVERY: phase = SpeedHudScript.DriftPhase.RECOVERY
		DriftPhaseModelScript.Phase.AIRBORNE: phase = SpeedHudScript.DriftPhase.AIRBORNE
	var cue := SpeedHudScript.DriftCue.new(phase, _surge_qualifying, drift_slip_deg)
	if speed_hud.update(state, cue, HUD_SPEED_UNIT):
		hud_updates += 1
		return
	hud_rejected_updates += 1
	if hud_error.is_empty():
		hud_error = "speed HUD refused a committed-state update"


## Applies one committed state and the already-accepted command to the single
## feedback component. Called only from the `COMMITTED` branch of
## `step_once()`, so an adapter refusal never reaches audio and audio never
## triggers a second motor call. A component refusal is recorded and counted;
## it never halts the simulation.
func _update_audio_feedback(command) -> void:
	if feedback_player == null or not is_instance_valid(feedback_player):
		return
	audio_apply_attempts += 1
	if state == null or not state.is_finite():
		_reject_audio_update("committed state is absent or nonfinite at an audio refresh")
		return
	if feedback_player.apply(state, command):
		audio_updates += 1
		audio_error = ""
		return
	_reject_audio_update(feedback_player.get_last_error())


func _reject_audio_update(reason: String) -> void:
	audio_rejected_updates += 1
	if audio_error.is_empty():
		audio_error = reason


## Keyboard-mode presentation controls. The shared keyboard-event handler
## ignores scripted and headless modes, whether the host forwards an event or
## the standalone laboratory receives it as unhandled input.
func _apply_presentation_key(key: InputEventKey, code: Key) -> void:
	if _keyboard_preset.is_bound("camera", code):
		# Auto-repeat must not advance the mode more than once per press.
		if key.pressed and not key.echo:
			cycle_camera_mode()
	elif _keyboard_preset.is_bound("rear_view", code):
		set_rear_view_held(_keyboard_action_pressed("rear_view"))


## Drops every held keyboard level and releases momentary rear view. Called on
## focus loss because a release delivered while the window is unfocused never
## reaches `_unhandled_input()`, which would otherwise latch throttle, brake,
## steering or rear view. Scripted and headless mode read no GUI input, so the
## clear cannot inject a command there; a fresh press after refocus registers
## normally.
func _clear_keyboard_lifecycle_state() -> void:
	_keys.clear()
	_keyboard_controls.clear_lifecycle_state()
	_reset_gate.clear_lifecycle_state()
	set_rear_view_held(false)


func _reset_run_state() -> void:
	retire_wall_event_scope()
	failed = false
	failure_reason = ""
	halted = false
	halt_reason = ""
	completed = false
	_running = false
	_script_index = 0
	_end_reported = false
	steps_called = 0
	ticks_committed = 0
	physics_callbacks = 0
	total_accepted_motion_m = 0.0
	max_speed_m_s = 0.0
	max_substeps = 0
	contact_ticks = 0
	wall_contact_ticks = 0
	max_prediction_discrepancy_m = 0.0
	max_commit_gap_m = 0.0
	max_remainder_m = 0.0
	tick_log = []
	tick_log_dropped = 0
	# Drift phase starts fresh on every configuration: a new schedule must not
	# inherit the previous run's phase, blend or transition event.
	drift_state = DriftPhaseModelScript.State.new()
	drift_phase = DriftPhaseModelScript.Phase.GRIP
	drift_blend = 0.0
	drift_stability_factor = 1.0
	drift_slip_deg = 0.0
	drift_sign = 0
	drift_event = DriftPhaseModelScript.Event.NONE
	drift_refusals = 0
	drift_log = []
	drift_log_dropped = 0
	_drift_impact_speed_loss_m_s = 0.0
	# The surge episode starts fresh on every configuration; the tuning is
	# authoring state and deliberately survives reconfiguration.
	_surge_active = false
	_surge_since_trigger_s = 0.0
	_surge_cooldown_remaining_s = 0.0
	_surge_triggers = 0
	_surge_policy = SurgePolicyScript.State.new()
	_surge_qualifying = false
	_surge_grant_m_s = 0.0
	_surge_cumulative_grant_m_s = 0.0
	# Presentation counters describe the current configuration, not the whole
	# lifetime of a node that is reconfigured with a new schedule.
	hud_updates = 0
	hud_rejected_updates = 0
	audio_updates = 0
	audio_rejected_updates = 0
	audio_apply_attempts = 0
	audio_error = ""
	camera_mode_cycles = 0
	rear_view_holds = 0
	last_result = null
	# Explicit reset reconciles the published pair and physical body pose.
	# Reconfiguration alone does not move the body, so a prior block stays.
	gear_shift_events = []
	gear_shift_events_dropped = 0
	gearbox_refusals = 0
	gearbox_failure_reason = ""
	drive_restores = 0
	drive_restore_refusals = 0
	drive_restore_refusal_reason = ""
	last_committed_physical = null
	if gearbox != null:
		gearbox.reset()
		# The gear mirror below changes only the published gear field; wall
		# event retirement above deliberately leaves position, velocity,
		# heading and the physical body untouched.
		if state != null:
			state.gear_index = gearbox.get_state().gear_index
	if _material != null:
		_material.albedo_color = GRAYBOX_COLOR
	_update_presentation()


func _reject_configuration(reason: String) -> bool:
	failed = true
	failure_reason = reason
	halted = true
	_running = false
	print("[drive_lab] CONFIG REFUSED: ", reason)
	_show_failure_visual()
	return false


## Records one gearbox shift event in bounded telemetry. Called only after the
## proposal and mirror both succeeded, so an event always belongs to a
## published paired tick.
func _record_shift_event(proposal: AutomaticGearbox.GearboxProposal) -> void:
	if proposal == null or not proposal.has_event():
		return
	if gear_shift_events.size() >= MAX_GEAR_SHIFT_EVENTS:
		gear_shift_events_dropped += 1
		return
	var event: AutomaticGearbox.ShiftEvent = proposal.event
	gear_shift_events.append({
		"tick": ticks_committed,
		"from_gear": int(event.from_gear),
		"to_gear": int(event.to_gear),
		"direction": int(event.direction),
		"normalized_rpm": float(event.normalized_rpm),
		"forward_speed_m_s": state.forward_speed_m_s() if state != null else 0.0,
	})


## Puts the canonical gearbox back to the retained pre-tick state after a
## COMMITTED physical tick whose gearbox pair could not be published. Returns
## a clause for the bounded failure reason. The physical body is never touched.
func _rollback_pre_tick_gearbox(pre_tick) -> String:
	if gearbox == null or pre_tick == null:
		return "canonical gearbox RESTORE FAILED"
	if not gearbox.restore_state(pre_tick):
		return "canonical gearbox RESTORE FAILED"
	return "canonical gearbox was restored to its pre-tick state"


## Records an unreconcilable body pose: the physical body has advanced past the
## last published pair and the body is unreconciled. Ticks stay
## blocked even after `configure()`, which clears only failure/halt flags.
func _mark_body_pose_stale(reason: String) -> void:
	_drive_body_pose_stale = true
	_drive_body_pose_block_reason = reason


## Stops an automatic run attempt while the body pose is unreconciled. Returns
## true when the caller must not advance. `start()` and `_physics_process()`
## use this before they could consume a scripted command or report completion,
## so a stale-pose laboratory halts with its explicit replay block reason
## instead of completing a zero-tick script.
func _halt_for_pose_block() -> bool:
	if not _drive_body_pose_stale:
		return false
	_halt(_drive_body_pose_block_reason)
	return true


## Bounded explicit gearbox failure. The physical tick is already committed
## and cannot be rolled back; this records the reason, marks the body pose
## unreconciled and halts the run without publishing the unmirrored record as
## the committed pair.
func _reject_gearbox_step(reason: String) -> void:
	gearbox_refusals += 1
	gearbox_failure_reason = reason
	# A wall witness on this irreversible physical tick must not be published
	# because the canonical pair it would have accompanied was not published.
	if last_result != null and last_result.has_wall_response_witness \
			and last_result.has_wall_contact_point:
		wall_event_diagnostic = (
			"wall witness withheld: canonical gearbox pair was not published"
		)
	_mark_body_pose_stale(DRIVE_BODY_POSE_STALE_HALT)
	_fail(reason)


## Atomic drive-restore refusal: no live record was modified, so recording the
## reason and returning false is the whole operation.
func _reject_drive_restore(reason: String) -> bool:
	drive_restore_refusals += 1
	drive_restore_refusal_reason = reason
	print("[drive_lab] DRIVE RESTORE REFUSED: ", reason)
	return false


func _fail(reason: String) -> void:
	if failed:
		return
	failed = true
	failure_reason = reason
	halted = true
	_running = false
	_stop_audio_playback()
	print("[drive_lab] REFUSED after %d committed ticks: %s" % [ticks_committed, reason])
	_show_failure_visual()


func _halt(reason: String) -> void:
	if failed or halted:
		return
	halted = true
	halt_reason = reason
	_running = false
	_stop_audio_playback()
	if not _end_reported:
		print("[drive_lab] HALT: ", reason)
		_end_reported = true


func _complete(reason: String) -> void:
	completed = true
	_halt(reason)


func _show_failure_visual() -> void:
	if _material != null:
		_material.albedo_color = FAILURE_COLOR


## Converts an authored handling-lab bay heading into the road-plane
## `CarState` heading convention. The builder's heading grows toward local
## left; `CarState`/`MotorBodyAdapter` grow toward local right. Negating once
## keeps the state nose and the installed body basis on the authored bay
## forward. A zero input returns positive zero, so zero-yaw behaviour is
## bit-for-bit unchanged.
static func builder_heading_to_state(builder_heading_rad: float) -> float:
	if builder_heading_rad == 0.0:
		return 0.0
	return -builder_heading_rad


static func _finite_positive_vec3(value: Vector3) -> bool:
	return (
		is_finite(value.x) and value.x > 0.0
		and is_finite(value.y) and value.y > 0.0
		and is_finite(value.z) and value.z > 0.0
	)
