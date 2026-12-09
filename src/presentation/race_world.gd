class_name RaceWorld
extends Node3D
## Catalog-selected race with one authoritative RaceSimulation. This node owns
## presentation, keyboard/controller commands and lifecycle. The default
## kinematic mode does not install the optional Jolt course collision bodies.

const RoadSource := preload("res://src/course/road_source.gd")
const RoadSampler := preload("res://src/course/road_arc_sampler.gd")
const RoadFrames := preload("res://src/course/road_transport_frame.gd")
const CourseProgress := preload("res://src/course/course_progress.gd")
const CourseBaker := preload("res://src/course/course_scene_baker.gd")
const CourseInstance := preload("res://src/course/course_scene_instance.gd")
const CourseLook := preload("res://src/course/course_look.gd")
const CourseLandmarks := preload("res://src/course/course_landmark_builder.gd")
const CourseHorizon := preload("res://src/course/course_horizon.gd")
const EventConfig := preload("res://src/modes/event_config.gd")
const Simulation := preload("res://src/race/race_simulation.gd")
const Motor := preload("res://src/simulation/arcade_motor.gd")
const DriverCommand := preload("res://src/simulation/driver_command.gd")
const ControllerMap := preload("res://src/input/controller_map.gd")
const SlotControls := preload("res://src/input/one_slot_controls.gd")
const SoloBindings := preload("res://src/input/solo_race_bindings.gd")
const Labels := preload("res://src/input/binding_labels.gd")
const CourseTutorialScript := preload("res://src/presentation/course_tutorial.gd")
## Bounded local slot: device 0 only, standard-layout buttons.
const CONTROLLER_DEVICE := 0
const Planner := preload("res://src/race/classic_planner.gd")
const DriftZones := preload("res://src/course/course_drift_zones.gd")
const Flow := preload("res://src/presentation/game_flow.gd")
const Rig := preload("res://src/presentation/camera_rig.gd")
const CarCatalog := preload("res://src/data/car_catalog.gd")
const HandlingMapper := preload("res://src/data/handling_recipe_mapper.gd")
const RecipeTuning := preload("res://src/race/race_recipe_tuning.gd")
const Loadout := preload("res://src/progression/loadout.gd")
const CarMapper := preload("res://src/data/car_recipe_mapper.gd")
const Presentation := preload("res://src/presentation/flow_scene.gd")
const CosmeticController := preload("res://src/presentation/cosmetic_damage_controller.gd")
const CosmeticSampler := preload("res://src/presentation/jolt_cosmetic_surface_sampler.gd")
const Livery := preload("res://src/presentation/car_livery.gd")
const LocalControls := preload("res://src/input/local_race_controls.gd")
const LocalCupCore := preload("res://src/progression/local_cup.gd")
const LOCAL_LOBBY_PATH := "res://scenes/lobby.tscn"
const RACE_SCENE_PATH := "res://scenes/race.tscn"
const Minimap := preload("res://src/presentation/race_minimap.gd")
const HudScene := preload("res://scenes/ui/speed_hud.tscn")

## Solo HUD neighbours (RaceStatus, Results, AbandonConfirm, FlowButtons) sit
## this far from the SpeedHud content rect edges. 44/32 px reproduce the base
## layout's gaps at scale 1.0 (status x 420 over content edge 376, buttons
## y 220 over content bottom 188), so the unscaled and split-screen layouts
## are pixel-identical while the 1.5 widget clears them.
const OVERLAY_GAP_X := 44.0
const OVERLAY_GAP_Y := 32.0
## Shared backdrop for the free-floating HUD text overlays (race status, results,
## per-seat status): the same dark translucent panel the speed widget and minimap
## use, so text stays readable over bright scenery. Slightly more opaque than the
## speed panel because these labels carry the essential race state.
const OVERLAY_BG_COLOR := Color(0.035, 0.05, 0.075, 0.8)
const OVERLAY_CORNER_RADIUS := 8
const OVERLAY_MARGIN_X := 12.0
const OVERLAY_MARGIN_Y := 8.0
const MAIN_MENU_SCENE := "res://scenes/main_menu.tscn"
const Director := preload("res://src/audio/audio_director.gd")
const MixPlayer := preload("res://src/audio/audio_mix_player.gd")
const EngineFamilies := preload("res://src/audio/engine_family_bank.gd")
const MusicLoop := preload("res://src/audio/music_loop.gd")
const RESULTS_THEME_PATH := "res://assets/audio/results_candidate.wav"
const COURSE_THEME_PATHS := {
	"course.riviera_run": "res://assets/audio/race_theme_candidate.wav",
	"course.alpine_switchback": "res://assets/audio/alpine_theme_candidate.wav",
	"course.emerald_rally": "res://assets/audio/emerald_rally_candidate.wav",
	"course.canyon_voltage": "res://assets/audio/canyon_voltage_candidate.wav",
	"course.metro_sunset": "res://assets/audio/metro_sunset_candidate.wav",
	"course.stormpeak_finale": "res://assets/audio/stormpeak_finale_candidate.wav",
}
const DEFAULT_EFFECTS_VOLUME := 0.5
const DEFAULT_MUSIC_VOLUME := 0.75
## Solo Career wiring: the menu binds one immutable cup context before the
## node enters the tree; results go through the real CareerCup service.
const CareerLaunch := preload("res://src/progression/career_launch.gd")
const CareerCup := preload("res://src/progression/career_cup.gd")
const CupCatalog := preload("res://src/progression/cup_catalog.gd")
const PERSONALITY_BY_NAME := {"cautious": Planner.Personality.CAUTIOUS, "balanced": Planner.Personality.BALANCED, "assertive": Planner.Personality.ASSERTIVE}
## ProfileStore validates `settings.units` as "metric" or "imperial"; an absent
## preference (no loaded profile) keeps the metric default.
const UNITS_IMPERIAL := "imperial"
## Look partway toward the slide so the chase camera still frames the car.
const DRIFT_LOOK_FRACTION := 0.28
const START_SIGNAL_TICKS := 36
const START_SIGNAL_SIZE := Vector2(128.0, 68.0)
const START_WAIT_COLOR := Color("#ffce69")
const START_GO_COLOR := Color("#8bf6ac")
const STATUS_FINISHED := "finished"
const STATUS_DNF := "dnf"
const STATUS_WITHDRAWN := "withdrawn"
const GUEST_RESULT_MESSAGE := "Guest result: no credits, records or ghosts saved."
## A failed profile publication is retained application-wide until it is saved
## or explicitly discarded in the menu; these modes write the bound profile.
const PendingResults := preload("res://src/save/pending_result_store.gd")
const PROFILE_WRITING_MODES := ["quick_race", "career", "time_attack", "arcade_rush"]
const RESULT_NOT_SAVED := "RESULT NOT SAVED"
const PENDING_ACTIONS_TEXT := "Retry Save, or Export Result for a copy. Return to Menu keeps it pending; profile events stay blocked until it is saved or discarded."
const PENDING_EVENT_REFUSAL := "An unsaved result is pending. Retry Save or Export Result; no profile event can start until it is saved or discarded in the menu."

const COURSE_INSTANCE_META := &"race_world_course_instance"
const COURSE_DESCRIPTION_META := &"course_description_name"
const CATALOG_PATH := "res://content/courses/catalog.json"
const CAR_CATALOG_PATH := "res://content/cars/catalog.json"
const STARTER_MANIFEST_PATH := "res://assets/cars/starter/manifest.json"
## Catalog car each AI starter recipe drives, for its visual and engine voice.
const STARTER_CATALOG_IDS := {"sparrow": "car.sparrow", "comet": "car.balanced_starter", "slidewinder": "car.slidewinder"}

const HUMAN_ID := "sparrow.human"
const RECIPES := ["sparrow", "comet", "slidewinder"]
const FIXED_DT := 1.0 / 60.0
const MINIMAP_TICK_INTERVAL := 4
const VISUAL_NAMES := ["Sparrow", "Comet", "Slidewinder"]

## Flow button sets. Every new attempt (first start or rematch) shows RACING.
enum ButtonSet { RACING, RESULTS, MENU_ONLY }

## Race controls (docs/GAME_DESIGN.md:9) are one set for solo and local races.
## Keyboard: Escape pause, C camera, hold Shift rear view, hold R one second to
## reset. Pad: Start (Menu) pause, X camera, hold RB rear view, hold Y one
## second to reset; Back asks to leave. Leaving and restarting are in the pause
## menu (the flow buttons; arrows or D-pad and Enter or A). On the results
## screen a fresh R / Y press races again and Escape / Back returns to the
## menu, so a reset hold carried over from the race never races again. A
## local race reads each seat's own device preset; only the host's device
## resumes and drives the menus. Solo keys and pad buttons follow the
## profile's control presets (SoloRaceBindings), these defaults without one.
## Prompts name the remapped binding of the active device: the local host's
## device, or the solo device used last (BindingLabels).


## One shared backdrop style for HUD text overlays. Each overlay gets its own
## instance so a later tweak cannot leak into another label.
static func _overlay_backdrop() -> StyleBoxFlat:
	var box := StyleBoxFlat.new()
	box.bg_color = OVERLAY_BG_COLOR
	box.set_corner_radius_all(OVERLAY_CORNER_RADIUS)
	box.content_margin_left = OVERLAY_MARGIN_X
	box.content_margin_right = OVERLAY_MARGIN_X
	box.content_margin_top = OVERLAY_MARGIN_Y
	box.content_margin_bottom = OVERLAY_MARGIN_Y
	return box


var simulation: Simulation = null
var progress: CourseProgress.Progress = null
var course_root: Node3D = null
var camera_rig: Rig = null
var speed_hud: SpeedHud = null
var _minimap: Minimap = null
var _race_ui_theme: Theme = null
var flow: Flow = null
var attempt_id := 0
var paused := false
## Shared spectacle state, advanced only by committed simulation ticks, and the
## course's one per-world view that renders it for every camera. Scenic
## animation (cable cars, turbines, water) follows this clock, so it stops
## while the race is paused. Nothing flows back into the simulation.
var _spectacle_state: CourseSpectacleState = null
var _spectacle_view: CourseSpectacleView = null
var _spectacle_samples: Array[CourseSpectacleState.CarSample] = []
var lab_driver_enabled := false
var setup_error := ""
var last_step_error := ""
## Legitimate pre-tree entry point for a validated event. Null keeps the
## menu's course/car selection and historical one-lap defaults.
var event_config: EventConfig.Config = null
var local_config: LocalRaceConfig = null
var local_cup_context: Dictionary = {}
var _cup_session: LocalCup
var _cup_event: Dictionary = {}
## Solo Career: immutable CareerLaunch.bind() context (cup, pending token,
## round, fixed roster, grid, saved generation). Required for mode "career".
var career_context: Dictionary = {}
## Solo Practice only: the opening tutorial (CourseTutorial) runs over this
## session. Set before the world enters the tree.
var tutorial_enabled := false
var _tutorial: CourseTutorial = null
## Explicit opt-in for the real Jolt race backend. Existing scene and seeded
## callers retain the historical kinematic backend.
enum BackendMode { KINEMATIC, JOLT }
var backend_mode := BackendMode.KINEMATIC
var cosmetic_damage_development_enabled := false
## Additional explicit opt-in. Cosmetic damage alone retains flat approximation.
var cosmetic_terrain_aware_enabled := false
var _active_event: EventConfig.Config = null
var _local_controls: LocalControls = null
var _local_view: LocalRacePresentation = null
var _participant_for_slot: Dictionary = {}
var _slot_for_participant: Dictionary = {}
var _local_notice := ""
var _time_attack: TimeAttackRace = null
var _arcade_rush: ArcadeRushRace
var _rush_reference: Dictionary = {}
var _ghost_node: MeshInstance3D = null
var _ghost_playback: TimeAttackGhostPlayback = null
var _ghost_samples: Array[Transform3D] = []
var _ghost_enabled := true
## The solo human's slot settings: the host settings saved in the bound
## profile, defaults for Guest or a scene without a profile. Local races read
## each seat's settings from `local_config` instead.
var _solo_settings := PlayerRoster.SlotSettings.new()
var _solo_profile_session: ProfileSession = null
var _solo_profile: Dictionary = {}
var _solo_profile_persistence := Flow.ProfilePersistence.SAVED
var _solo_loadout: Loadout.Result = null
var _solo_event_id := ""
var _career_catalog: Dictionary = {}
## Set once the pending Career round has been committed to the saved profile,
## or left pending after a DNF/refusal; both are reported for the results view.
var _career_last := {}
## Candidate digest of the unsaved result this scene registered. Until it is
## acknowledged, _pending_block stands in the results text where the saved
## outcome (_pending_saved_block) appears after a successful retry.
var _pending_digest := ""
var _pending_block := ""
var _pending_saved_block := ""
var _pending_waiting := ""

var _car_nodes: Dictionary = {}
var _previous_poses: Dictionary = {}
var _current_poses: Dictionary = {}
## Per-car recovery counts at the last committed pose (`_snap_recovered_poses`).
var _pose_recovery_counts: Dictionary = {}
var _recipe_for_id: Dictionary = {}
var _course: Node3D = null
var _environment: WorldEnvironment = null
var _hud_layer: CanvasLayer = null
var _status: Label = null
var _start_signal: Label = null
var _buttons: VBoxContainer = null
var _results: Label = null
var _held := DriverCommand.create()
## Keyboard steering is digital; OneSlotControls rate-limits it toward full lock.
var _keyboard_slot: OneSlotControls = SlotControls.new()
## Solo manual reset: the keyboard slot's latest sample carries the reset level
## of R or the pad's Y, and this gate times the one-second hold.
var _solo_reset_gate := ResetHoldGate.new()
var _solo_reset_sample := DriverCommand.create()
var _controller_buttons: Dictionary = {}
## The solo race's keys and pad buttons, from the profile's control presets.
var _solo_bindings: SoloBindings = null
## Solo prompts follow the device used last: the keyboard until the pad is.
var _solo_prompt_gamepad := false
var _controller_last_error := ""
## Set by a device-0 disconnect until it reconnects: stale axis values are
## never sampled from a pad that is gone.
var _controller_disconnected := false
var _confirm: PanelContainer = null
var _confirm_keep: Button = null
var _confirm_abandon_button: Button = null
var _confirm_open := false
## Whether cancelling the abandon confirm resumes the race. False when the race
## was already paused, or when focus loss/disconnect paused it meanwhile.
var _resume_on_confirm_cancel := false
var _initialized := false
var _ticks_advanced := 0
var _frame_updates := 0
var _scenario_initial: Dictionary = {}
var _menu_transition_pending := false
## True from a next-course launch until its scene change resolves, so a queued
## second activation cannot start two races.
var _next_race_pending := false
var _course_scene_digest := ""
var _course_entries: Array = []
var _course_entry: Dictionary = {}
var _course_display_name := ""
var _course_source_sha256 := ""
## Overridden only before setup by the focused negative-control lab.
var car_catalog_path := CAR_CATALOG_PATH
var car_source_root := "res://"
var _human_car: Dictionary = {}
## Engine-family map for per-car engine voices. Overridden only before setup
## by labs and tests; a missing or broken map leaves procedural engines.
var engine_family_map_path := EngineFamilies.MAP_PATH
var _audio_ids: Array[String] = []
## Catalog car behind each audio ID, in the same order, for engine families.
var _audio_car_ids: Array[String] = []
## Director stream request of each audio ID's engine, in the same order.
var _audio_engine_streams: Array[int] = []
var _audio_director: Director = null
var _audio_mix: MixPlayer = null
var _music_player: AudioStreamPlayer = null
## Music volume last written to _music_player, NAN before the first write.
var _music_volume_db := NAN
var _course_music: AudioStreamWAV
var _results_music: AudioStreamWAV
var _audio_focused := true
var _audio_revisions := 0
var _audio_error := ""
## True while the last apply in _sync_audio_state() was refused. Pause and
## mute rebuild the director targets without a new revision, so the revision
## check alone would never retry the refused change.
var _audio_apply_failed := false
var _drift_style_zones: DriftZones
var _withdraw_confirm_slot := -1
var _withdraw_confirm_actor := -1
var _replace_confirm_slot := -1
var _replace_confirm_actor := -1
var _cup_ended_without_scoring := false
var _cosmetic_damage_controller: CosmeticController = null
var _cosmetic_damage_error := ""
var _cosmetic_recovery_counts: Dictionary = {}
var _cosmetic_impact_tick := -1
var _cosmetic_impact_ids_in_tick: Dictionary = {}
var _cosmetic_impact_events_consumed := 0
var _cosmetic_impact_events_rejected := 0
var _cosmetic_recovery_resets := 0
var _cosmetic_visibility_updates := 0
var _cosmetic_visibility_failures := 0
var _cosmetic_visibility_camera_count := 0
var _cosmetic_visibility_record_count := 0


func _ready() -> void:
	_ensure_input_actions()
	if not setup_error.is_empty() or not _initialize():
		_teardown_audio()
		push_error("RaceWorld setup failed: " + setup_error)
		return
	_initialize_flow()
	_begin_attempt()
	if not last_step_error.is_empty():
		setup_error = last_step_error
		_initialized = false
		_teardown_audio()
		push_error("RaceWorld setup failed: " + setup_error)
		return
	Input.joy_connection_changed.connect(_on_joy_connection_changed)
	_update_presentation(0.0)


func _ensure_input_actions() -> void:
	# The reset keys are both the in-race reset hold and the results screen's
	# race again; the two never apply at the same time (see the control set
	# above). A stored preset that does not validate refuses the race.
	_solo_bindings = SoloBindings.for_race(_solo_profile if not _solo_profile.is_empty() else Presentation.profile_snapshot, CONTROLLER_DEVICE)
	_solo_bindings.apply_to_input_map()
	if not _solo_bindings.error.is_empty():
		setup_error = "Controls refused: " + _solo_bindings.error


func _initialize() -> bool:
	_active_event = event_config if event_config != null else EventConfig.default_config()
	_solo_settings = ProfileSchemaV2.host_slot_settings(_solo_profile if not _solo_profile.is_empty() else Presentation.profile_snapshot)
	if not local_cup_context.is_empty():
		if local_config == null:
			setup_error = "Local Cup requires its lobby handoff"
			return false
		_cup_session = local_cup_context.get("session")
		_cup_event = local_cup_context.get("event", {})
		if _cup_session == null:
			setup_error = "Local Cup session missing"
			return false
		var pending := _cup_session.event()
		if not pending["ok"] or _cup_event != pending["event"]:
			setup_error = "Local Cup requires the current scheduled round"
			return false
		_active_event.mode = "local_exhibition"
		_active_event.course_id = _cup_event["course_id"]
		_active_event.laps = int(_cup_event["laps"])
		_active_event.difficulty = _cup_event["difficulty"]
		_active_event.seed = int(_cup_event["seed"])
		_active_event.car_id = local_config.car_id_for_slot(local_config.host_slot)
		_active_event.finish_policy = "wait_for_humans"
		_local_controls = local_cup_context.get("controls")
		if _local_controls == null:
			setup_error = "Local Cup controls missing"
			return false
		var cup_config_checked := LocalRaceConfig.validate(local_config.to_dictionary())
		if not cup_config_checked.ok:
			setup_error = cup_config_checked.message
			return false
		local_config = cup_config_checked.config
	if local_config != null:
		if event_config != null or not _initialize_local_config():
			if setup_error.is_empty():
				setup_error = "Local and solo event settings cannot be combined"
			return false
	elif event_config == null:
		_active_event.course_id = Presentation.selected_course_id
		_active_event.car_id = Presentation.selected_car_id
	if local_config == null and _active_event.mode == "local_exhibition":
		setup_error = "Local exhibition requires a lobby lineup"
		return false
	if local_config != null:
		_apply_local_reference_duration()
	if _active_event.mode == "time_attack" and backend_mode != BackendMode.KINEMATIC:
		if not (backend_mode == BackendMode.JOLT and _active_event.participant_count == 1 \
			and not _active_event.seeded_grid and _active_event.laps == 1):
			setup_error = "Jolt Time Attack requires one solo lap with a fixed starting slot"
			return false
	if _active_event.mode == "career":
		var bound := _bind_career_context()
		if not bound:
			return false
	var checked := EventConfig.validate(_active_event)
	if not bool(checked.get("ok", false)):
		setup_error = "EventConfig: " + str(checked.get("error", "invalid"))
		return false
	var human_car := _load_selected_car(_active_event.car_id)
	if not bool(human_car.get("ok", false)):
		setup_error = str(human_car.get("error", "human car setup failed"))
		return false
	_human_car = human_car
	var solo_garage := _active_event.configuration == "garage" and _active_event.mode in ["quick_race", "time_attack"]
	if local_config == null and (_active_event.mode == "career" or solo_garage):
		var context := Loadout.Context.CAREER if _active_event.mode == "career" else Loadout.Context.QUICK_RACE_GARAGE
		var stock_top_speed := float(human_car["source"].get("engine", {}).get("top_speed_kmh", 0.0)) / 3.6
		var garage := Loadout.resolve_motor(_solo_profile, _active_event.car_id, context, human_car["tuning"], -1, stock_top_speed)
		if not garage.ok:
			setup_error = "Solo Garage: " + garage.message
			return false
		human_car["tuning"] = garage.motor
		human_car["garage_effects"] = garage.effects
		human_car["garage_configuration_hash"] = garage.configuration_hash
		_solo_loadout = garage
	var course_id := _active_event.course_id
	var catalog := CourseCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	if not bool(catalog.get("ok", false)):
		setup_error = "CourseCatalog %s: %s" % [str(catalog.get("code", "failed")), str(catalog.get("error", ""))]
		return false
	_course_entries = catalog["entries"]
	var entry := CourseCatalog.entry_by_id(_course_entries, course_id)
	if entry.is_empty():
		setup_error = "CourseCatalog unknown-id: " + course_id
		return false
	if local_config != null and _cup_session == null and str(entry["revision"]) != local_config.course_revision:
		setup_error = "Local exhibition course revision changed after the lobby selection"
		return false
	_course_entry = entry
	if _active_event.mode == "arcade_rush":
		if backend_mode != BackendMode.KINEMATIC:
			setup_error = "Arcade Rush requires the kinematic timing path"
			return false
		var measured := ArcadeRushReferences.for_event(entry, human_car, _active_event.difficulty, _solo_settings.assists_identity())
		if not measured["ok"]:
			setup_error = measured["error"]
			return false
		_rush_reference = measured["reference"]
	_course_display_name = str(entry["display_name"])
	_course_source_sha256 = str(entry["file_sha256"])
	var source_path := "res://" + str(entry["source_path"])
	var parsed: Dictionary = RoadSource.parse_json(FileAccess.get_file_as_string(source_path))
	if not bool(parsed.get("ok", false)):
		setup_error = "%s source parse failed" % _course_display_name
		return false
	var document: RoadSourceDocument = parsed["document"]
	if document.course_id != course_id or document.revision != str(entry["revision"]):
		setup_error = "CourseCatalog source-identity: parsed document mismatch"
		return false
	_drift_style_zones = null
	var sampled := RoadSampler.build_uniform_table(document, 8.0)
	if not bool(sampled.get("ok", false)):
		setup_error = "%s sampling failed" % _course_display_name
		return false
	if local_config == null and _active_event.mode in ["quick_race", "career"] \
			and CourseCatalog.CURRENT_IDS.has(course_id):
		var drift_path := "res://content/courses/drift_zones/%s.json" % course_id.trim_prefix("course.")
		var style_config: Variant = JSON.parse_string(FileAccess.get_file_as_string(drift_path))
		var zones := DriftZones.resolve(document, sampled["table"], style_config)
		if not bool(zones.get("ok", false)):
			setup_error = "%s drift zones: %s" % [_course_display_name, str(zones.get("error", "resolve failed"))]
			return false
		_drift_style_zones = zones["policy"]
	var frames := RoadFrames.build_closed_frame_table(sampled["table"])
	if not bool(frames.get("ok", false)):
		setup_error = "%s transport failed" % _course_display_name
		return false
	var progress_options := _progress_options(frames["frame_table"])
	var built_progress := CourseProgress.build_progress(frames["frame_table"], progress_options)
	if not bool(built_progress.get("ok", false)):
		setup_error = "%s progress failed: %s" % [_course_display_name, str(built_progress.get("error", ""))]
		return false
	progress = built_progress["progress"]
	var landmark_paths := {
		CourseLandmarks.COURSE_ID: "res://content/courses/scenery/riviera_run.json",
		"course.alpine_switchback": "res://content/courses/scenery/alpine_switchback.json",
		"course.emerald_rally": "res://content/courses/scenery/emerald_rally.json",
		"course.canyon_voltage": "res://content/courses/scenery/canyon_voltage.json",
		"course.metro_sunset": "res://content/courses/scenery/metro_sunset.json",
		"course.stormpeak_finale": "res://content/courses/scenery/stormpeak_finale.json",
	}
	# Landmarks resolve before the bake: their scenery resolution decides where
	# a spectacle view needs the roadside trees cleared.
	var landmarks := {}
	var bake_options := {"progress": progress_options}
	if landmark_paths.has(course_id):
		landmarks = CourseLandmarks.build_for_course(FileAccess.get_file_as_string(landmark_paths[course_id]), document)
		var early_error: String = "" if landmarks["ok"] else "Course landmarks: " + str(landmarks["error"])
		if early_error.is_empty():
			var clearings := CourseSpectacleViews.tree_clearings(course_id, landmarks["resolution"])
			early_error = "" if clearings["ok"] else "Course spectacles: " + str(clearings["error"])
			if not (clearings["clearings"] as Array).is_empty():
				bake_options[CourseBaker.OPTION_TREE] = {CourseTreeGenerator.OPTION_TREE_CLEARINGS: clearings["clearings"]}
		if not early_error.is_empty():
			_free_landmarks(landmarks)
			setup_error = early_error
			return false
	var baked := CourseBaker.bake(frames["frame_table"], bake_options)
	if not bool(baked.get("ok", false)):
		_free_landmarks(landmarks)
		setup_error = "%s scene bake failed: %s" % [_course_display_name, str(baked.get("error", ""))]
		return false
	if str(baked["scene"].course_id) != course_id or str(baked["scene"].revision) != str(entry["revision"]):
		_free_landmarks(landmarks)
		setup_error = "CourseCatalog scene-identity: baked scene mismatch"
		return false
	var instantiated := CourseInstance.instantiate_with_look(
		baked["scene"], course_id, CourseInstance.SceneryMode.MULTIMESH)
	if not bool(instantiated.get("ok", false)):
		_free_landmarks(landmarks)
		setup_error = "CourseSceneInstance failed: " + str(instantiated.get("error", ""))
		return false
	var landmark_root: Node3D = null
	if not landmarks.is_empty():
		var landmark_error := _build_spectacles(course_id, landmarks, CourseSpectacleView.tree_obstacles(baked["scene"]))
		if not landmark_error.is_empty():
			_free_landmarks(landmarks)
			instantiated["root"].free()
			if instantiated["environment"] != null:
				instantiated["environment"].free()
			if instantiated["sun"] != null:
				instantiated["sun"].free()
			setup_error = landmark_error
			return false
		if landmarks["root"] != null:
			instantiated["root"].add_child(landmarks["root"])
			landmark_root = landmarks["root"]
		if _spectacle_view != null:
			instantiated["root"].add_child(_spectacle_view)
	# Presentation-only ground and sea beyond the terrain ribbon, attached
	# after the scene digest like the landmarks.
	var look := CourseLook.load_look(course_id)
	var horizon := CourseHorizon.build(frames["frame_table"], baked["scene"], look.get("look"), landmark_root) \
		if bool(look.get("ok", false)) else {"ok": false, "error": "course look: " + str(look.get("error", ""))}
	if not bool(horizon["ok"]):
		# The spectacle view is inside the course root freed here.
		_spectacle_view = null
		_spectacle_state = null
		instantiated["root"].free()
		if instantiated["environment"] != null:
			instantiated["environment"].free()
		if instantiated["sun"] != null:
			instantiated["sun"].free()
		setup_error = "Course horizon: " + str(horizon["error"])
		return false
	instantiated["root"].add_child(horizon["root"])
	_course = instantiated["root"]
	_course.name = _course_display_name
	_course_scene_digest = str(instantiated["summary"]["digest"])
	_course.set_meta(COURSE_INSTANCE_META, true)
	_course.set_meta(&"race_world_course_id", course_id)
	_course.set_meta(&"race_world_course_revision", str(entry["revision"]))
	_course.set_meta(&"race_world_course_display_name", _course_display_name)
	_course.set_meta(&"race_world_course_source_sha256", _course_source_sha256)
	_course.set_meta(&"race_world_course_scene_digest", _course_scene_digest)
	if backend_mode == BackendMode.JOLT:
		# The explicit backend owns racer masks. Every baked course collider is
		# static road/barrier geometry on the shared static layer.
		for node in _course.find_children("*", "StaticBody3D", true, false):
			node.collision_layer = 1
			node.collision_mask = 1
	else:
		# Historical kinematic graybox: collision proxies remain inert.
		for node in _course.find_children("*", "StaticBody3D", true, false):
			node.get_parent().remove_child(node)
			node.free()
	add_child(_course)
	course_root = _course

	_environment = instantiated["environment"]
	_environment.name = "CourseEnvironment"
	add_child(_environment)
	add_child(instantiated["sun"])

	var manifest: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(STARTER_MANIFEST_PATH))
	if typeof(manifest) != TYPE_DICTIONARY or not manifest.get("cars") is Array:
		setup_error = "starter mesh manifest parse failed"
		return false
	var manifest_by_id := {}
	for record in manifest["cars"]:
		manifest_by_id[String(record.get("asset_id", ""))] = record
	var participants: Array = []
	var tuning_by_id: Dictionary = {}
	var used_paints: Dictionary = {}
	var recipes := _load_tuning()
	if not bool(recipes.get("ok", false)):
		setup_error = str(recipes.get("error", "recipe load failed"))
		return false
	var entrants := _human_entrants(human_car)
	if entrants.is_empty() and _cup_session == null:
		return false
	var starter_keys := {"car.sparrow": "sparrow", "car.balanced_starter": "comet", "car.slidewinder": "slidewinder"}
	var field: Array = []
	if _cup_session != null:
		field = _local_cup_field()
		if field.is_empty():
			return false
	elif _active_event.mode == "career":
		field = _career_field(human_car, starter_keys)
		if field.is_empty():
			return false
	else:
		for grid_slot in range(_active_event.participant_count):
			var is_human := grid_slot < entrants.size()
			var selected_car: Dictionary = entrants[grid_slot]["car"] if is_human else {}
			var recipe_name := str(starter_keys.get(selected_car["car_id"], selected_car["car_id"])) if is_human else str(RECIPES[grid_slot % RECIPES.size()])
			var id := str(entrants[grid_slot]["id"]) if is_human else "%s.ai%d" % [recipe_name, (grid_slot - 1) / RECIPES.size() + 1]
			var label := str(entrants[grid_slot]["name"]) if is_human else "%s %d" % [recipe_name.capitalize(), grid_slot]
			var personality: int = Planner.Personality.BALANCED if is_human else [Planner.Personality.CAUTIOUS, Planner.Personality.BALANCED, Planner.Personality.ASSERTIVE][(grid_slot - 1) % 3]
			field.append({"id": id, "label": label, "is_human": is_human, "slot": grid_slot, "personality": personality, "recipe": recipe_name, "car": selected_car})
	for row: Dictionary in field:
		var id := str(row["id"])
		var recipe_name := str(row["recipe"])
		var is_human := bool(row["is_human"])
		var selected_car: Dictionary = row["car"]
		participants.append({"participant_id": id, "display_name": str(row["label"]), "is_human": is_human, "grid_slot": int(row["slot"]), "personality": int(row["personality"])})
		var stability := _seat_settings(id).stability_assist if is_human else PlayerRoster.STABILITY_STANDARD
		if stability != PlayerRoster.STABILITY_STANDARD:
			participants[-1]["stability_assist"] = stability
		if is_human or _cup_session != null:
			tuning_by_id[id] = selected_car["tuning"]
		elif _active_event.mode == "career":
			# Career uses the actual saved Engine preset, not a secret catch-up
			# multiplier. The human remains on their represented equipped car.
			var levels: Dictionary = row["ai_upgrades"]
			var upgraded := Loadout.apply_to_motor(recipes["tuning"][recipe_name], levels, float(recipes["top_speed_m_s"][recipe_name]))
			if not upgraded.ok:
				setup_error = "Career AI motor: " + upgraded.message
				return false
			tuning_by_id[id] = upgraded.motor
		else:
			if _active_event.mode == "quick_race" and _active_event.configuration == "garage":
				# Solo garage racing gives every assigned AI the human's saved
				# Engine/Tires levels; Career and Local keep their existing rules.
				var upgraded := Loadout.apply_to_motor(recipes["tuning"][recipe_name], _solo_loadout.loadout["levels"], float(recipes["top_speed_m_s"][recipe_name]))
				if not upgraded.ok:
					setup_error = "Quick Race Garage AI motor: " + upgraded.message
					return false
				tuning_by_id[id] = upgraded.motor
			else:
				tuning_by_id[id] = recipes["tuning"][recipe_name]
		_recipe_for_id[id] = recipe_name
		_audio_ids.append(id)
		_audio_car_ids.append(_audio_catalog_car(recipe_name, selected_car))
		var visual := _make_visual(id, is_human, selected_car, manifest_by_id, used_paints)
		if visual == null:
			return false
		add_child(visual)
		_car_nodes[id] = visual
	var free_run := _active_event.mode == "practice"
	# Null is RaceState's explicit no-cap value. Never cast it to float or
	# manufacture a very large deadline: Practice is an indefinite live session.
	var safety_seconds: Variant = null if free_run else _active_event.safety_cap_seconds()
	var built_sim := Simulation.build(progress, participants, tuning_by_id, {
		"seed": _active_event.seed, "laps": _active_event.laps, "tick_rate_hz": 60.0, "countdown_seconds": 3.0,
		"drift_phase_revision": RaceDriftPhase.RULE_REVISION,
		"difficulty": _active_event.difficulty, "finish_policy": _active_event.finish_policy,
		"standard_finish_deadline_seconds": 45.0, "wait_for_humans_deadline_seconds": 300.0,
		"reference_event_seconds": _active_event.reference_event_seconds,
		"safety_cap_seconds": safety_seconds, "seeded_grid": _active_event.seeded_grid and _active_event.mode != "career",
		"max_ticks": 1 if free_run else int(ceil((float(safety_seconds) + 45.0) * 60.0)),
	})
	if not bool(built_sim.get("ok", false)):
		setup_error = "RaceSimulation build failed: " + str(built_sim.get("error", ""))
		return false
	simulation = built_sim["simulation"]
	_scenario_initial = simulation.initial_state()
	_spectacle_samples.clear()
	var spectacle_ids: Array = simulation.cars.keys()
	spectacle_ids.sort()
	for id: String in spectacle_ids:
		_spectacle_samples.append(CourseSpectacleState.CarSample.make(id, simulation.state.participant(id).is_human, false, 0, 0.0))
	if not _initialize_hud():
		return false
	if tutorial_enabled and not _initialize_tutorial(sampled["table"]):
		return false
	if local_config == null:
		camera_rig = Rig.new()
		camera_rig.name = "HumanChaseRig"
		add_child(camera_rig)
		camera_rig.attach_to_viewport(get_viewport())
		_apply_solo_settings()
		camera_rig.set_target(_car_nodes[HUMAN_ID])
	elif not _initialize_local_view():
		return false
	_previous_poses = _snapshot_poses()
	_current_poses = _snapshot_poses()
	_pose_recovery_counts.clear()
	if not _initialize_audio():
		setup_error = "audio setup failed: " + _audio_error
		return false
	_initialized = true
	return true


## Lobby exhibitions and Local Cup rounds are built here, not in the menu, so
## this is where they get the GAME_DESIGN safety cap max(600 s, 3 x reference)
## that main_menu.gd gives Quick Race and Career. Call it once the local course
## and lap count are final. Without a current measurement the race keeps the
## 600 s floor, and the warning says why.
func _apply_local_reference_duration() -> void:
	var reference := EventConfig.apply_reference_duration(_active_event)
	if not bool(reference["ok"]):
		push_warning("%s on %s keeps the 600 s safety cap floor: %s (%s)" % [
			_active_event.mode, _active_event.course_id, reference["message"], reference["code"]])


func _initialize_local_config() -> bool:
	if _cup_session != null:
		return true
	var checked := LocalRaceConfig.validate(local_config.to_dictionary())
	var made := LocalControls.from_config(checked.config) if checked.ok else null
	if made == null or not made.ok:
		setup_error = checked.message if made == null else made.message
		return false
	local_config = checked.config
	_local_controls = made.controls
	_active_event.mode = "local_exhibition"
	_active_event.course_id = local_config.course_id
	_active_event.car_id = local_config.car_id_for_slot(local_config.host_slot)
	_active_event.finish_policy = "wait_for_humans"
	return true


func _human_entrants(host_car: Dictionary) -> Array[Dictionary]:
	if _cup_session != null:
		return []
	if local_config == null:
		_slot_for_participant[HUMAN_ID] = 0
		return [{"id": HUMAN_ID, "name": "You", "car": host_car}]
	var entrants: Array[Dictionary] = []
	var slots := _local_controls.configured_slots()
	slots.erase(local_config.host_slot)
	slots.push_front(local_config.host_slot)
	var players: Dictionary = {}
	for entry: Dictionary in local_config.players:
		players[entry["slot"]] = entry
	for slot in slots:
		var player: Dictionary = players[slot]
		var is_host := slot == local_config.host_slot
		var car := host_car if is_host else _load_selected_car(player["car_id"])
		if not bool(car.get("ok", false)) or str(car.get("revision", "")) != player["car_revision"]:
			setup_error = str(car.get("error", "Local exhibition car revision changed for P%d" % (slot + 1)))
			return []
		var id := HUMAN_ID if is_host else "local.p%d" % (slot + 1)
		_participant_for_slot[slot] = id
		_slot_for_participant[id] = slot
		entrants.append({"id": id, "name": "P%d" % (slot + 1), "car": car})
	return entrants


func _local_cup_field() -> Array:
	var rows: Array = []
	var car_cache := {}
	for entry: Dictionary in _cup_event["grid"]:
		var id := str(entry["participant_id"])
		var car_id := str(entry["car_id"])
		if not car_cache.has(car_id):
			var loaded := _load_selected_car(car_id)
			if not loaded.get("ok", false):
				setup_error = "Local Cup car %s: %s" % [car_id, loaded.get("error", "unavailable")]
				return []
			if _cup_session.is_garage():
				var receipt: Dictionary = entry["loadout"]
				var stock_top_speed := float(loaded.source.get("engine", {}).get("top_speed_kmh", 0.0)) / 3.6
				var upgraded := Loadout.apply_to_motor(loaded.tuning, receipt["levels"], stock_top_speed)
				if not upgraded.ok:
					setup_error = "Local Cup Garage motor: " + upgraded.message
					return []
				loaded.tuning = upgraded.motor
				loaded["local_cup_paint_index"] = int(receipt["paint_index"])
			car_cache[car_id] = loaded
		var human := str(entry["controller"]) == "human"
		var slot := int(entry["slot"])
		if human:
			var selected_id := local_config.car_id_for_slot(slot)
			if selected_id != car_id:
				setup_error = "Local Cup handoff car differs from the frozen grid"
				return []
			_participant_for_slot[slot] = id
			_slot_for_participant[id] = slot
		var personality := int(PERSONALITY_BY_NAME.get(str(entry["personality"]), Planner.Personality.BALANCED))
		rows.append({"id": id, "label": str(entry["name"]), "is_human": human,
			"slot": rows.size(), "personality": personality,
			"recipe": car_id, "car": car_cache[car_id]})
	return rows


## Validates the menu-bound cup context and loads the cup catalog used at
## result time. Career also requires the saved profile the menu bound.
func _bind_career_context() -> bool:
	if career_context.is_empty():
		setup_error = "Career requires a bound cup context from the menu"
		return false
	if _solo_profile_session == null:
		setup_error = "Career requires a saved profile session"
		return false
	var checked := CareerLaunch.validate_context(career_context)
	if not bool(checked["ok"]):
		setup_error = "Career context: " + str(checked["error"])
		return false
	if str(career_context["profile_id"]) != str(_solo_profile.get("profile_id", "")) or int(career_context["profile_generation"]) != int(_solo_profile.get("generation", -1)):
		setup_error = "Career context was bound to another saved profile generation; reload the cup from the menu"
		return false
	if str(career_context["course_id"]) != _active_event.course_id or int(career_context["laps"]) != _active_event.laps:
		setup_error = "Career context does not match the scheduled course and laps"
		return false
	if str(career_context["difficulty"]) != _active_event.difficulty or int(career_context["seed"]) != _active_event.seed:
		setup_error = "Career context does not match the cup difficulty and seed"
		return false
	if _active_event.car_id != str(career_context["human_car_id"]):
		setup_error = "Career context does not match the chosen unlocked car"
		return false
	if event_config != null and event_config.seeded_grid:
		setup_error = "Career uses the saved cup grid, not a seeded permutation"
		return false
	var loaded := CupCatalog.load_default()
	if not bool(loaded["ok"]):
		setup_error = "CupCatalog %s: %s" % [str(loaded.get("code", "failed")), str(loaded.get("error", ""))]
		return false
	_career_catalog = loaded["catalog"]
	return true

## Race field for a Career round: the profile human on the rotating grid slot
## under the simulation's HUMAN_ID, and the seven saved Classic Racers on
## their seeded slots with their assigned recipe and personality.
func _career_field(human_car: Dictionary, starter_keys: Dictionary) -> Array:
	var slots: Dictionary = career_context["grid"]["slots"]
	var human_id := str(career_context["human_id"])
	if not slots.has(human_id):
		setup_error = "Career grid lacks the human slot"
		return []
	var plan: Array = [{"id": HUMAN_ID, "label": "You", "is_human": true, "slot": int(slots[human_id]),
		"personality": Planner.Personality.BALANCED, "recipe": str(starter_keys.get(human_car["car_id"], "")), "car": human_car}]
	var index := 0
	for participant: Dictionary in career_context["roster"]:
		var id := str(participant["participant_id"])
		if id == human_id:
			continue
		var recipe := str(participant["ai_recipe"])
		if not slots.has(id) or not PERSONALITY_BY_NAME.has(participant["personality"]) or not recipe in RECIPES:
			setup_error = "Career roster entry %s lacks a grid slot, Classic personality or known recipe" % id
			return []
		index += 1
		plan.append({"id": id, "label": "%s %d" % [recipe.capitalize(), index], "is_human": false, "slot": int(slots[id]),
			"personality": int(PERSONALITY_BY_NAME[participant["personality"]]), "recipe": recipe, "car": {},
			"ai_upgrades": (participant["ai_upgrades"] as Dictionary).duplicate(true)})
	if plan.size() != EventConfig.FIELD_SIZE:
		setup_error = "Career field must hold exactly eight participants"
		return []
	return plan

func _initialize_local_view() -> bool:
	_local_view = LocalRacePresentation.new()
	_local_view.name = "LocalRacePresentation"
	add_child(_local_view)
	if not _local_view.configure(local_config, get_viewport().get_visible_rect().size) \
			or not _local_view.bind_world(get_world_3d()) or not _local_view.set_course(progress.progress_samples):
		setup_error = "Local race presentation: " + _local_view.get_last_error()
		return false
	for slot: int in _participant_for_slot:
		if not _local_view.set_seat_target(slot, _car_nodes[_participant_for_slot[slot]]):
			setup_error = "Local camera target: " + _local_view.get_last_error()
			return false
	var host_panel := _local_view.get_panel_index_for_slot(local_config.host_slot)
	camera_rig = _local_view.rig.camera_rigs[host_panel]
	speed_hud.hide()
	# Keep the shared cue just above the split so it stays clear of seat HUDs.
	_start_signal.anchor_top = 0.5
	_start_signal.anchor_bottom = 0.5
	_start_signal.offset_bottom = -16.0
	_start_signal.offset_top = _start_signal.offset_bottom - START_SIGNAL_SIZE.y
	_hud_layer.layer = 20
	get_viewport().size_changed.connect(_resize_local_view)
	return true


## A human participant's slot settings: its lobby seat's settings in a local
## race, otherwise the solo settings. AI never reach this.
func _seat_settings(p_participant_id: String) -> PlayerRoster.SlotSettings:
	if local_config == null:
		return _solo_settings
	var slot := int(_slot_for_participant.get(p_participant_id, PlayerRoster.NO_HOST))
	for player: Dictionary in local_config.players:
		if int(player["slot"]) == slot:
			return PlayerRoster.SlotSettings.from_dictionary(player["settings"])
	return PlayerRoster.SlotSettings.new()


## Solo camera, HUD scale and digital steering smoothing from the solo slot
## settings, as LocalRacePresentation and InputRouter do for each local seat.
## The slot FOV applies to every camera mode.
func _apply_solo_settings() -> void:
	for mode in range(Rig.MODE_COUNT):
		camera_rig.set_fov_preference(mode, _solo_settings.fov_deg)
	camera_rig.select_mode(maxi(0, Rig.MODE_NAMES.find(_solo_settings.camera_mode)) as Rig.Mode)
	speed_hud.set_hud_scale(_solo_settings.hud_scale)
	_layout_solo_overlays()
	if _tutorial != null:
		_tutorial.set_hud_scale(_solo_settings.hud_scale)
	_keyboard_slot.configure(SlotControls.DEFAULT_STEER_DEADZONE, SlotControls.DEFAULT_STEER_SENSITIVITY,
		SlotControls.digital_ramp_for_smoothing(_solo_settings.steering_smoothing))


func _resize_local_view() -> void:
	if not _local_view.resize(get_viewport().get_visible_rect().size):
		_update_status()


func _profile_volume(key: String, fallback: float) -> float:
	var settings: Variant = Presentation.profile_snapshot.get("settings", {})
	if settings == null or not settings is Dictionary:
		return fallback
	if not settings.has(key):
		return fallback
	var value: Variant = settings[key]
	if not value is float and not value is int:
		return NAN
	var volume := float(value)
	return volume if is_finite(volume) and volume >= 0.0 and volume <= 1.0 else NAN


## Audio is presentation-only. IDs follow the fixed participant construction
## order, never ranking; the complete mix is copied before director validation.
func _initialize_audio() -> bool:
	var effects := _profile_volume("effects_volume", DEFAULT_EFFECTS_VOLUME)
	var music := _profile_volume("music_volume", DEFAULT_MUSIC_VOLUME)
	if is_nan(effects) or is_nan(music):
		return _audio_reject("profile volumes must be finite numbers in [0, 1]")
	var engine_voices := _engine_family_voices()
	_audio_director = Director.new()
	var initial := _committed_audio_mix(effects)
	var audio_ready := _audio_director.setup(initial.listener, initial.cars) if _local_view == null \
		else _audio_director.setup_multi(_local_listeners(), initial.cars)
	if not audio_ready:
		return _audio_reject(_audio_director.get_last_error())
	_audio_mix = MixPlayer.new()
	_audio_mix.name = "RaceAudioMix"
	add_child(_audio_mix)
	var assignments := MixPlayer.create_reference_streams()
	if assignments.size() != MixPlayer.VOICE_COUNT or not _audio_mix.setup(_audio_director, assignments, engine_voices):
		return _audio_reject(_audio_mix.get_last_error())
	var theme_path: String = COURSE_THEME_PATHS.get(_active_event.course_id, "")
	if theme_path.is_empty():
		return _audio_reject("no race theme assigned to " + _active_event.course_id)
	_course_music = MusicLoop.from_wav(theme_path)
	_results_music = MusicLoop.from_wav(RESULTS_THEME_PATH)
	if _course_music == null or _results_music == null:
		return _audio_reject("race or results theme has no decodable audio")
	_music_player = AudioStreamPlayer.new()
	_music_player.name = "RaceTheme"
	_music_player.stream = _course_music
	_music_volume_db = MusicLoop.volume_db(music)
	_music_player.volume_db = _music_volume_db
	add_child(_music_player)
	_music_player.play()
	if flow != null:
		_sync_audio_state()
	return true


## One engine voice per audio ID from its catalog car. A car whose family is
## unavailable gets a voice without one and keeps the procedural engine; the
## mix player's voice report carries the reason. Unused slots stay null.
## Also records each engine's stream request: a local player's family engine
## may crossfade two layers, every other engine plays one stream, matching the
## vehicle allocation in docs/TECHNICAL_DESIGN.md (two per human, one per rival).
func _engine_family_voices() -> Array:
	var bank := EngineFamilies.load_from(engine_family_map_path)
	var voices: Array = []
	voices.resize(Director.MAX_CARS)
	_audio_engine_streams.clear()
	for car_id in range(_audio_car_ids.size()):
		var voice := bank.resolve(_audio_car_ids[car_id])
		voices[car_id] = voice
		var local_family := voice.uses_family() and _slot_for_participant.has(_audio_ids[car_id])
		_audio_engine_streams.append(Director.MAX_ENGINE_STREAMS if local_family else 1)
	return voices


## Catalog car behind a participant, mirroring _make_visual: humans and Local
## Cup rows carry their loaded car, other AI rows name a starter recipe.
static func _audio_catalog_car(recipe_name: String, selected_car: Dictionary) -> String:
	if not selected_car.is_empty():
		return str(selected_car.get("car_id", ""))
	return str(STARTER_CATALOG_IDS.get(recipe_name, recipe_name))


func _committed_audio_mix(effects_volume: float) -> Dictionary:
	var listener := Director.ListenerRecord.new()
	var camera := camera_rig.get_camera() if camera_rig != null else null
	if camera != null:
		listener.position_m = camera.global_position
		listener.forward = -camera.global_basis.z
	var cars: Array[Director.CarMixRecord] = []
	for car_id in range(_audio_ids.size()):
		var id := _audio_ids[car_id]
		var runtime: Simulation.CarRuntime = simulation.cars[id]
		var record := Director.CarMixRecord.new()
		record.car_id = car_id
		record.position_m = visual_pose_for(id).origin
		record.speed_m_s = runtime.car.speed_m_s()
		# CarState.drift_slip_deg is already in degrees.
		record.slip_deg = runtime.car.drift_slip_deg
		record.throttle = runtime.executed_command.throttle
		record.grounded = runtime.car.grounded
		record.engine_input_gain = effects_volume
		record.tire_input_gain = effects_volume
		record.engine_streams = _audio_engine_streams[car_id] if car_id < _audio_engine_streams.size() else 1
		# Local players' cars get the design's engine and tire reservations.
		record.audio_role = Director.AudioRole.LOCAL if _slot_for_participant.has(id) else Director.AudioRole.RIVAL
		cars.append(record)
	# The playback pool has fixed slots. A solo trial leaves the rest silent.
	for car_id in range(cars.size(), Director.MAX_CARS):
		var unused := Director.CarMixRecord.new()
		unused.car_id = car_id
		unused.engine_requested = false
		unused.tire_requested = false
		unused.audio_role = Director.AudioRole.RIVAL
		cars.append(unused)
	return {"listener": listener, "cars": cars}


func _local_listeners() -> Director.MultiListenerMix:
	var mix := Director.MultiListenerMix.new()
	for slot: int in _participant_for_slot:
		var camera := _local_camera(slot).get_camera()
		var listener := Director.ListenerRecord.new()
		listener.listener_id = slot
		listener.position_m = camera.global_position
		listener.forward = -camera.global_basis.z
		mix.listeners.append(listener)
	return mix


## Public adapter boundary for deterministic labs. Refusal leaves the committed
## director targets and playback untouched. This method never edits simulation.
func update_audio_mix(listener: Director.ListenerRecord, cars: Array) -> bool:
	if _audio_director == null or _audio_mix == null:
		return _audio_reject("audio is not set up")
	if not _audio_director.update(listener, cars) or not _audio_mix.apply():
		return _audio_reject(_audio_director.get_last_error() if _audio_director.get_last_error() != "" else _audio_mix.get_last_error())
	_audio_revisions += 1
	return true


func set_audio_focused(focused: bool) -> void:
	_audio_focused = focused
	if not focused:
		_clear_held_input()
	_sync_audio_state()


func _sync_audio_state() -> void:
	if _audio_director == null or _audio_mix == null or _music_player == null:
		return
	var state: int = Flow.State.MENU if flow == null else flow.snapshot()["state"]
	var racing := state == Flow.State.RACING
	var results := state == Flow.State.RESULTS
	var muted := not _audio_focused or not racing
	# Apply the mix only when pause or mute changes the targets, when the
	# director holds a revision the mix has not applied (the multi-view tick
	# updates the director without applying), or when the last apply here was
	# refused: the retry repeats on every sync until an apply here succeeds.
	# The single-view tick has applied its own update already.
	var stale := _audio_apply_failed or _audio_director.is_paused() != paused \
		or _audio_director.is_muted() != muted \
		or _audio_mix.get_last_revision() != _audio_director.get_revision()
	_audio_director.set_paused(paused)
	_audio_director.set_muted(muted)
	if stale:
		_audio_apply_failed = not _audio_mix.apply()
		if _audio_apply_failed:
			_audio_error = _audio_mix.get_last_error()
	var theme := _results_music if results else _course_music
	if _music_player.stream != theme:
		_music_player.stop()
		_music_player.stream = theme
		_music_player.play()
	_music_player.stream_paused = paused or not _audio_focused or not (racing or results)
	var music_db := MusicLoop.volume_db(_profile_volume("music_volume", DEFAULT_MUSIC_VOLUME))
	if music_db != _music_volume_db:
		_music_player.volume_db = music_db
		_music_volume_db = music_db


func _audio_reject(reason: String) -> bool:
	_audio_error = reason
	return false


func _teardown_audio() -> void:
	if _audio_mix != null:
		_audio_mix.teardown()
		_audio_mix.queue_free()
		_audio_mix = null
	if _music_player != null:
		_music_player.stop()
		remove_child(_music_player)
		_music_player.free()
		_music_player = null
	_music_volume_db = NAN
	_audio_apply_failed = false
	_course_music = null
	_results_music = null
	if _audio_director != null:
		_audio_director.teardown()
		_audio_director = null


func _load_selected_car(selected: String) -> Dictionary:
	if selected.strip_edges().is_empty():
		return _car_failure("missing-selection", "no human car selected")
	var catalog := CarCatalog.load_catalog(FileAccess.get_file_as_string(car_catalog_path), car_source_root)
	if not bool(catalog.get("ok", false)):
		return _car_failure("CarCatalog " + str(catalog.get("code", "failed")), str(catalog.get("error", "")))
	var entry := CarCatalog.entry_by_id(catalog["entries"], selected)
	if entry.is_empty():
		return _car_failure("unknown-id", selected)
	var text := FileAccess.get_file_as_string(car_source_root.path_join(str(entry["source_path"])))
	var parsed: Variant = CarCatalog.StrictJson.new(text).parse()
	if not parsed is Dictionary:
		return _car_failure("source-invalid", str(entry["source_path"]))
	var source: Dictionary = parsed
	if source.get("schema_version") != "1.1.0" or source.get("car_id") != entry["car_id"] or source.get("display_name") != entry["display_name"] or source.get("revision") != entry["revision"] or source.get("status") != entry["status"]:
		return _car_failure("source-identity", str(entry["source_path"]))
	var mapped := HandlingMapper.map_handling(source)
	if not mapped.is_ok():
		return _car_failure("handling-mapper", str(mapped.diagnostics))
	var draft := CarMapper.map_draft(source, mapped.handling)
	if not draft.is_ok():
		return _car_failure("recipe-mapper", str(draft.diagnostics))
	var tuning := RecipeTuning.from_handling(mapped.handling)
	if tuning == null:
		return _car_failure("motor-tuning", "mapped recipe produced invalid motor tuning")
	var result := entry.duplicate(true)
	result["source"] = source
	result["draft"] = draft.car
	result["tuning"] = tuning
	result["ok"] = true
	return result


func _car_failure(code: String, error: String) -> Dictionary:
	return {"ok": false, "error": "Car selection %s: %s" % [code, error]}


func _make_visual(id: String, is_human: bool, human_car: Dictionary, manifest_by_id: Dictionary, used_paints: Dictionary) -> MeshInstance3D:
	var visual := MeshInstance3D.new()
	visual.name = "Car_" + id
	visual.set_meta("participant_id", id)
	var recipe_name: String = _recipe_for_id[id]
	var car_id: String = str(human_car["car_id"]) if is_human else str(STARTER_CATALOG_IDS.get(recipe_name, recipe_name))
	var dimensions: Dictionary = human_car["source"]["dimensions"] if not human_car.is_empty() else {}
	var record: Dictionary = manifest_by_id.get(car_id, {})
	if not record.is_empty():
		var declared: Dictionary = record.get("declared_dimensions", {})
		if is_human:
			for key in ["width_m", "height_m", "length_m"]:
				if not declared.has(key) or not is_equal_approx(float(declared[key]), float(dimensions[key])):
					setup_error = "starter manifest dimensions disagree with selected recipe"
					visual.free()
					return null
		var lod: Variant = record.get("lods", [])
		if not lod is Array or lod.is_empty():
			setup_error = "starter mesh manifest has no LOD0 for " + car_id
			visual.free()
			return null
		var mesh: Variant = load("res://" + String(lod[0]["path"]))
		if not mesh is ArrayMesh:
			setup_error = "starter LOD0 is not imported: " + str(lod[0]["path"])
			visual.free()
			return null
		visual.mesh = mesh
		var chosen: Array = used_paints.get(car_id, [])
		var use_profile_paint := is_human and local_config == null
		var paint_index := _profile_paint(car_id) if use_profile_paint else 0
		var use_cup_paint := human_car.has("local_cup_paint_index")
		if use_cup_paint:
			paint_index = int(human_car.local_cup_paint_index)
		if not use_profile_paint and not use_cup_paint and chosen.size() < Livery.PAINTS[car_id].size():
			while chosen.has(paint_index):
				paint_index += 1
		var paint := Livery.apply_body_paint(visual, car_id, paint_index)
		if not bool(paint["ok"]):
			setup_error = "Car paint for %s: %s" % [car_id, paint["error"]]
			visual.free()
			return null
		chosen.append(paint_index)
		used_paints[car_id] = chosen
		visual.set_meta(&"paint_index", paint_index)
		visual.set_meta(&"visual_kind", "starter_lod")
		visual.set_meta(&"mesh_path", str(lod[0]["path"]))
		visual.set_meta(&"visual_dimensions", declared.duplicate())
		# One shadow draw per car per shadow split instead of one per surface.
		# Development cosmetic damage edits the car meshes, so it keeps them.
		if not cosmetic_damage_development_enabled:
			CarShadowProxy.attach(visual, str(lod[0]["path"]))
	else:
		if dimensions.is_empty():
			setup_error = "starter mesh manifest has no entry for " + car_id
			visual.free()
			return null
		# Cars without final meshes use the existing dimension graybox.
		# Car local axes are +X right, +Y up and -Z forward (TECHNICAL_DESIGN), so
		# the length runs along Z and the width along X.
		var size := Vector3(float(dimensions["width_m"]), float(dimensions["height_m"]), float(dimensions["length_m"]))
		var box := BoxMesh.new()
		box.size = size
		visual.mesh = box
		var graybox_paint := StandardMaterial3D.new()
		graybox_paint.albedo_color = Minimap.slot_color(int(_slot_for_participant.get(id, 0)))
		graybox_paint.roughness = 0.55
		visual.material_override = graybox_paint
		visual.name = "DimensionGraybox_" + id + "_NOT_FINAL_ART"
		visual.set_meta(&"visual_kind", "dimension_graybox")
		visual.set_meta(&"visual_dimensions", dimensions.duplicate())
		visual.set_meta(&"graybox_label", "DIMENSION GRAYBOX - NOT FINAL ART")
		visual.set_meta(&"car_id", car_id)
		visual.set_meta(&"display_name", str(human_car["display_name"]))
		visual.set_meta(&"source_sha256", str(human_car["file_sha256"]))
	return visual


func _profile_paint(car_id: String) -> int:
	var upgrades: Dictionary = Presentation.profile_snapshot.get("upgrades", {})
	var entry: Dictionary = upgrades.get(car_id, {})
	return int(entry.get("paint_index", 0))


func _progress_options(frame_table: RoadFrames.FrameTable) -> Dictionary:
	# Keep generated gates out of the 31 m eight-car grid approach. This is
	# the same deterministic authored-station policy used by the content lab.
	var stations: Array[float] = [0.0]
	var station := 80.0
	var total := float(frame_table.total_length_m)
	while station < total - 80.0:
		stations.append(station)
		station += 80.0
	if total - stations[-1] > 100.0:
		stations.append((stations[-1] + total) * 0.5)
	stations.append(total)
	return {CourseProgress.OPTION_GATE_STATIONS_M: stations}


func _load_tuning() -> Dictionary:
	var tuning := {}
	var top_speed_m_s := {}
	for recipe_name in RECIPES:
		var recipe: Variant = JSON.parse_string(FileAccess.get_file_as_string("res://content/cars/starter/%s.json" % recipe_name))
		if not recipe is Dictionary:
			return {"ok": false, "error": "invalid recipe " + recipe_name}
		var mapped := HandlingMapper.map_handling(recipe)
		if not mapped.is_ok():
			return {"ok": false, "error": "%s: %s" % [recipe_name, str(mapped.diagnostics)]}
		var motor_tuning := RecipeTuning.from_handling(mapped.handling)
		if motor_tuning == null:
			return {"ok": false, "error": "invalid motor tuning for " + recipe_name}
		tuning[recipe_name] = motor_tuning
		var engine: Dictionary = recipe.get("engine", {})
		top_speed_m_s[recipe_name] = float(engine.get("top_speed_kmh", 0.0)) / 3.6
	return {"ok": true, "tuning": tuning, "top_speed_m_s": top_speed_m_s}


func _initialize_hud() -> bool:
	_hud_layer = CanvasLayer.new()
	_hud_layer.name = "RaceHud"
	add_child(_hud_layer)
	_race_ui_theme = Theme.new()
	_race_ui_theme.default_font = Presentation.font()
	_race_ui_theme.default_font_size = 18
	speed_hud = HudScene.instantiate() as SpeedHud
	_hud_layer.add_child(speed_hud)
	_minimap = Minimap.new()
	_minimap.name = "RaceMinimap"
	_minimap.theme = _race_ui_theme
	if not _minimap.set_course(progress.progress_samples):
		setup_error = "Minimap: " + _minimap.get_last_error()
		_minimap.free()
		_minimap = null
		return false
	_hud_layer.add_child(_minimap)
	_minimap.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
	_minimap.offset_left = -256.0
	_minimap.offset_right = -16.0
	_minimap.offset_top = 16.0
	_minimap.offset_bottom = 176.0
	_status = Label.new()
	_status.name = "RaceStatus"
	_status.theme = _race_ui_theme
	_status.add_theme_font_size_override("font_size", 28)
	_status.add_theme_color_override("font_outline_color", Color.BLACK)
	_status.add_theme_constant_override("outline_size", 5)
	_status.add_theme_stylebox_override("normal", _overlay_backdrop())
	_hud_layer.add_child(_status)
	_initialize_start_signal()
	_buttons = VBoxContainer.new()
	_buttons.name = "FlowButtons"
	_buttons.theme = _race_ui_theme
	_buttons.add_theme_constant_override("separation", 6)
	_hud_layer.add_child(_buttons)
	_rebuild_buttons(ButtonSet.RACING)
	_initialize_abandon_confirm()
	_results = Label.new()
	_results.name = "Results"
	_results.theme = _race_ui_theme
	_results.add_theme_font_size_override("font_size", 22)
	_results.add_theme_color_override("font_outline_color", Color.BLACK)
	_results.add_theme_constant_override("outline_size", 4)
	_results.add_theme_stylebox_override("normal", _overlay_backdrop())
	_results.visible = false
	_hud_layer.add_child(_results)
	_layout_solo_overlays()
	return true


func _initialize_start_signal() -> void:
	_start_signal = Label.new()
	_start_signal.name = "StartSignal"
	_start_signal.theme = _race_ui_theme
	_start_signal.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_start_signal.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_start_signal.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_start_signal.add_theme_font_size_override("font_size", 52)
	var backing := StyleBoxFlat.new()
	backing.bg_color = Color("#101a29")
	backing.border_color = Color("#536077")
	backing.set_border_width_all(2)
	_start_signal.add_theme_stylebox_override("normal", backing)
	_start_signal.hide()
	_hud_layer.add_child(_start_signal)
	_start_signal.set_anchors_preset(Control.PRESET_CENTER_TOP)
	_start_signal.offset_left = -START_SIGNAL_SIZE.x * 0.5
	_start_signal.offset_right = START_SIGNAL_SIZE.x * 0.5


func _update_start_signal() -> void:
	var signal_text := ""
	if not paused and not _results.visible:
		var state := simulation.state
		if state.phase == Simulation.RaceState.Phase.COUNTDOWN:
			signal_text = str(ceili(float(state.countdown_ticks_remaining) / state.tick_rate_hz))
		elif state.phase == Simulation.RaceState.Phase.RUNNING and state.race_ticks < START_SIGNAL_TICKS:
			signal_text = "GO"
	if signal_text != _start_signal.text:
		_start_signal.text = signal_text
		_start_signal.add_theme_color_override("font_color", START_GO_COLOR if signal_text == "GO" else START_WAIT_COLOR)
	_start_signal.visible = not signal_text.is_empty()


## Places the solo HUD neighbours against the live SpeedHud content rect so
## the status line, results, abandon confirm and pause controls stay clear of
## the speed widget at every supported HUD scale. Runs once in
## `_initialize_hud` at the base scale and again from `_apply_solo_settings`
## after setting the solo HUD scale. LocalRacePresentation lays out the
## individual split-screen HUDs.
func _layout_solo_overlays() -> void:
	var hud_edge := speed_hud.get_contents_rect().end
	_status.position = Vector2(hud_edge.x + OVERLAY_GAP_X, 18.0)
	_results.position = Vector2(hud_edge.x + OVERLAY_GAP_X, 90.0)
	_confirm.position = Vector2(hud_edge.x + OVERLAY_GAP_X, 200.0)
	_buttons.position = Vector2(20.0, hud_edge.y + OVERLAY_GAP_Y)
	_start_signal.offset_top = hud_edge.y + 8.0
	_start_signal.offset_bottom = _start_signal.offset_top + START_SIGNAL_SIZE.y


## The opening tutorial's panel over a solo Practice session. It reads the
## committed simulation after each tick and never changes it.
func _initialize_tutorial(p_table: RoadArcSampler.Table) -> bool:
	if local_config != null or _active_event.mode != "practice":
		setup_error = "The tutorial runs only in solo Practice"
		return false
	_tutorial = CourseTutorialScript.new()
	if not _tutorial.set_course(p_table):
		setup_error = "Tutorial: " + _tutorial.error
		_tutorial.free()
		_tutorial = null
		return false
	_tutorial.theme = _race_ui_theme
	_hud_layer.add_child(_tutorial)
	return true


## Observe the tick just committed; a finished tutorial pauses on Replay
## Tutorial, so replay is one press away (docs/GAME_DESIGN.md:238).
func _observe_tutorial() -> void:
	if not _tutorial.observe(simulation, HUMAN_ID):
		return
	_refresh_tutorial()
	if _tutorial.is_complete() and not paused:
		toggle_pause()


func _refresh_tutorial() -> void:
	if _tutorial != null:
		_tutorial.show_prompts(_solo_bindings.preset_for(_solo_prompt_gamepad), _speed_unit() == SpeedHud.SpeedUnit.MPH)


## Skip Tutorial: the steps stop and driving resumes; Replay brings them back.
func _skip_tutorial() -> void:
	if _tutorial == null or _confirm_open or not _tutorial.is_active():
		return
	_tutorial.skip()
	_refresh_tutorial()
	if paused:
		toggle_pause()
	else:
		_rebuild_buttons(ButtonSet.RACING)


func _add_button(text: String, action: String, parent: Container = null) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(230, 34)
	button.pressed.connect(_on_button.bind(action))
	(parent if parent != null else _buttons).add_child(button)
	return button


## Modal abandon confirmation for a live race. Back toggles it, Escape closes
## it and the menu button opens it; the safe choice (Keep Racing, or Back to
## Pause Menu when opened from the pause menu) holds focus so Enter/Space/A
## cannot abandon by accident. `_open_abandon_confirm()` sets its label.
func _initialize_abandon_confirm() -> void:
	_confirm = PanelContainer.new()
	_confirm.name = "AbandonConfirm"
	_confirm.theme = _race_ui_theme
	_confirm.visible = false
	_hud_layer.add_child(_confirm)
	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 8)
	_confirm.add_child(box)
	var prompt := Label.new()
	prompt.name = "Prompt"
	prompt.text = "Abandon this race?\nNo result is recorded."
	box.add_child(prompt)
	_confirm_keep = _add_button("Keep Racing (Esc)", "confirm_keep", box)
	_confirm_abandon_button = _add_button("Abandon Race", "confirm_abandon", box)
	# Keep keyboard/D-pad focus inside the modal: up/down toggles the choices.
	for pair in [[_confirm_keep, _confirm_abandon_button], [_confirm_abandon_button, _confirm_keep]]:
		var from: Button = pair[0]
		var other := from.get_path_to(pair[1])
		from.focus_neighbor_top = other
		from.focus_neighbor_bottom = other
		from.focus_next = other
		from.focus_previous = other
		from.focus_neighbor_left = NodePath(".")
		from.focus_neighbor_right = NodePath(".")


func _profile_id() -> String:
	var value: Variant = Presentation.profile_snapshot.get("profile_id", "")
	return str(value) if value is String and not str(value).strip_edges().is_empty() else "player_one"


func _initialize_flow() -> void:
	var mode := Flow.Mode.QUICK_RACE
	match _active_event.mode:
		"practice": mode = Flow.Mode.PRACTICE
		"time_attack": mode = Flow.Mode.TIME_ATTACK
		"career": mode = Flow.Mode.CAREER
		"local_exhibition": mode = Flow.Mode.LOCAL_EXHIBITION
	flow = Flow.new(mode, _solo_profile_persistence)
	flow.apply_event(Flow.Event.JOIN)
	flow.apply_event(Flow.Event.SELECT_PROFILE, {"profile_id": _profile_id(), "car_id": str(_human_car.get("car_id", ""))})
	flow.apply_event(Flow.Event.SET_READY, {"ready_state": Flow.ReadyState.READY})


func _begin_attempt() -> void:
	if _local_controls != null and not _local_controls.lifecycle().unresolved_disconnect_slots().is_empty():
		last_step_error = "Reconnect each joined controller before starting the attempt"
		_local_notice = last_step_error
		_update_status()
		return
	# No profile event may start, by any path, while a result awaits saving.
	if _blocks_profile_events():
		last_step_error = PENDING_EVENT_REFUSAL
		_local_notice = last_step_error
		return
	var next_event_id := _solo_event_id
	if _solo_profile_session != null:
		next_event_id = "event-%012d" % int(_solo_profile["next_event_sequence"])
	if _active_event.mode == "career":
		# A result is accepted only for the saved cup, event and pending round.
		# Validate all three before changing the flow or replacing simulation.
		var cup_id := str(career_context["cup_id"])
		var round_index := int(career_context["round_index"])
		var track: Dictionary = _solo_profile.get("cups", {}).get(cup_id, {})
		var completed: Variant = track.get("event_results")
		var expected_token := "%s:%s:%d" % [cup_id, next_event_id, round_index]
		if _solo_profile_session == null or not completed is Array or completed.size() != round_index \
				or str(track.get("pending_token", "")) != expected_token \
				or str(career_context["pending_token"]) != expected_token:
			last_step_error = "career pending token is stale; reload the cup from the menu"
			return
	var start_event := Flow.Event.START_RACE
	if attempt_id > 0:
		start_event = Flow.Event.RESTART_PRACTICE if _active_event.mode == "practice" else Flow.Event.REMATCH
	var result := flow.apply_event(start_event)
	if not bool(result.get("ok", false)):
		last_step_error = "flow start refused: " + str(result.get("error", ""))
		return
	attempt_id = int(flow.snapshot()["attempt_id"])
	var restored := Simulation.restore_initial(_scenario_initial, progress, simulation.tuning_by_id)
	if not bool(restored.get("ok", false)):
		last_step_error = "simulation restore refused"
		return
	var next_simulation: Simulation = restored["simulation"]
	next_simulation.set_live_telemetry_limit(Simulation.PRACTICE_TELEMETRY_LIMIT)
	if _drift_style_zones != null and not next_simulation.enable_style_scoring(HUMAN_ID, _drift_style_zones):
		last_step_error = "Style setup refused"
		return
	if backend_mode == BackendMode.JOLT:
		var attached := next_simulation.attach_jolt_backend(get_world_3d())
		if not bool(attached.get("ok", false)):
			last_step_error = str(attached.get("error", "Jolt attach failed"))
			return
		if simulation.jolt_backend != null:
			var old_backend := simulation.jolt_backend
			for item in old_backend.bodies.values():
				item.body.free()
			old_backend.shutdown()
		next_simulation.jolt_backend.install_bodies(_course)
	simulation = next_simulation
	if cosmetic_damage_development_enabled:
		_reset_cosmetic_attempt_state()
	if _solo_profile_session != null:
		_solo_event_id = next_event_id
	_career_last = {}
	if _active_event.mode == "time_attack":
		var identity := _time_attack_identity()
		var reference := TimeAttackMedalCatalog.for_identity(identity, _course_source_sha256, str(_human_car["file_sha256"]))
		var timed := TimeAttackRace.start(simulation, HUMAN_ID, identity, null if reference.is_empty() else reference)
		if not bool(timed.get("ok", false)):
			last_step_error = str(timed.get("error", "Time Attack start refused"))
			return
		_time_attack = timed["drive"]
		_prepare_trial_ghost()
	elif _active_event.mode == "arcade_rush":
		var timed := ArcadeRushRace.start(simulation, HUMAN_ID, _rush_reference["binding"], _rush_reference)
		if not timed["ok"]:
			last_step_error = timed["error"]
			return
		_arcade_rush = timed["drive"]
		if _course.get_node_or_null("RushTimingGates") == null:
			_add_rush_timing_gates()
	if _local_controls != null:
		var lifecycle := _local_controls.lifecycle()
		lifecycle.bind_race_state(simulation.state)
		for slot: int in _participant_for_slot:
			var bound := lifecycle.bind_participant(slot, _participant_for_slot[slot])
			if not bool(bound.get("ok", false)):
				last_step_error = str(bound.get("error", "local participant binding refused"))
				return
		var started := _local_controls.start_attempt()
		if not bool(started.get("ok", false)):
			last_step_error = str(started.get("error", "local attempt refused"))
			return
	last_step_error = ""
	_local_notice = ""
	paused = false
	lab_driver_enabled = false
	_hide_abandon_confirm()
	_clear_held_input()
	_previous_poses = _snapshot_poses()
	_current_poses = _snapshot_poses()
	_pose_recovery_counts.clear()
	_ticks_advanced = 0
	if _spectacle_state != null:
		_spectacle_state.reset()
		if _spectacle_view != null:
			_spectacle_view.present(0.0)
	_results.visible = false
	if _tutorial != null:
		# Every attempt (first start, Replay Tutorial) starts at step 1.
		_tutorial.restart(simulation, HUMAN_ID)
		_refresh_tutorial()
	_rebuild_buttons(ButtonSet.RACING)
	_update_minimap()
	_sync_audio_state()
	_update_presentation(0.0)


func _physics_process(_delta: float) -> void:
	advance_fixed_tick()


## One fixed simulation step. The interactive path uses the same private step
## routine as RaceSimulation.run(); the committed class has no public streaming
## API. Other participants keep their existing ClassicPlanner path untouched.
func advance_fixed_tick(p_command_override: DriverCommand = null, p_local_samples: Variant = null) -> void:
	if _initialized and _local_view == null:
		_hold_solo_rear_view()
	if not _initialized or paused or flow.snapshot()["state"] != Flow.State.RACING:
		return
	if simulation.state.is_finished:
		return
	var phase_before: int = simulation.state.phase
	if phase_before == Simulation.RaceState.Phase.GRID:
		var started := simulation.state.begin_countdown()
		if not bool(started.get("ok", false)):
			last_step_error = "countdown refused"
			return
	var inputs: Dictionary = {}
	if _local_controls != null:
		var sampled := _local_controls.sample_os_tick(FIXED_DT) if p_local_samples == null \
			else _local_controls.sample_tick(FIXED_DT, p_local_samples)
		if not bool(sampled.get("ok", false)):
			_pause_for_local_input_error(sampled)
			return
		if _local_controls.lifecycle().is_paused():
			_apply_local_pause()
			return
		if phase_before != Simulation.RaceState.Phase.RUNNING:
			# A reset applies only while racing, so as in a solo race a hold
			# carried through GO starts timing at GO.
			_local_controls.cancel_reset_holds()
		for local_event: Dictionary in sampled["events"]:
			if local_event["kind"] == "camera" and _participant_for_slot.has(local_event["slot"]):
				_local_camera(int(local_event["slot"])).cycle_mode()
		for record: Dictionary in sampled["commands"]:
			var slot: int = record["slot"]
			if not _participant_for_slot.has(slot):
				continue
			_local_camera(slot).hold_rear(bool(record["rear_view"]))
			if phase_before == Simulation.RaceState.Phase.RUNNING:
				# Each seat's own hold gate resets only that seat's car.
				if bool(record.get("reset", false)):
					_request_manual_reset(str(_participant_for_slot[slot]))
				inputs[_participant_for_slot[slot]] = _command_record(record["command"])
	elif phase_before == Simulation.RaceState.Phase.RUNNING:
		if p_command_override != null:
			_held = p_command_override
		elif lab_driver_enabled:
			_held = _lab_command()
		else:
			# Sample both adapters exactly once. Controller mapping is pure;
			# the resulting command is read-only input to the simulation.
			_held = _keyboard_command()
			if _solo_settings.auto_accelerate:
				_held = SlotControls.with_auto_accelerate(_held)
			if _solo_reset_gate.sample(_solo_reset_sample, FIXED_DT):
				_request_manual_reset(HUMAN_ID)
		inputs[HUMAN_ID] = _command_record(_held)
	var step := simulation._step_tick(inputs)
	if not bool(step.get("ok", false)):
		last_step_error = str(step.get("error", "step refused"))
		return
	if _active_event.mode == "practice" and phase_before != Simulation.RaceState.Phase.RUNNING \
			and simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
		# GO: the pause menu's Reset Car is offered only while racing.
		_rebuild_buttons(ButtonSet.RACING)
	_ticks_advanced += 1
	_previous_poses = _current_poses.duplicate(true)
	_current_poses = _snapshot_poses()
	_snap_recovered_poses()
	_advance_spectacles()
	_refresh_cosmetic_event_view()
	_sync_cosmetic_event_poses()
	_consume_committed_cosmetic_impacts()
	_sync_cosmetic_recovery_state()
	if _cosmetic_damage_controller != null and _cosmetic_damage_controller.terrain_aware_enabled():
		_cosmetic_damage_controller.advance_physics_visuals(FIXED_DT)
	if _time_attack != null:
		var timed := _time_attack.consume_committed_tick()
		if timed.get("ok", true) == false:
			last_step_error = str(timed.get("error", "Time Attack tick refused"))
			return
		_capture_ghost_tick(timed)
		if timed["state"] == "invalid" and str(timed.get("last_invalidation", "")) == "reset":
			# A reset, manual or automatic (the same recovery,
			# docs/GAME_DESIGN.md:125), invalidates the lap and begins a fresh
			# run-up (:107): the attempt ends as a "reset" DNF and a new attempt
			# starts from the run-up, as Restart Run does.
			_restart_time_attack()
			return
		if timed["state"] in ["completed", "invalid"] or simulation.state.is_finished:
			_submit_time_attack_result(timed)
	elif _arcade_rush != null:
		var timed := _arcade_rush.consume_committed_tick()
		if timed.get("ok", true) == false:
			last_step_error = str(timed.get("error", "Arcade Rush tick refused"))
			return
		if timed["state"] != "running" or simulation.state.is_finished:
			_submit_arcade_rush_result("missed_gate" if timed["state"] == "running" else "time_limit")
	elif simulation.state.is_finished and _active_event.mode != "practice":
		_submit_results()
	if _ticks_advanced % MINIMAP_TICK_INTERVAL == 0 or simulation.state.is_finished:
		_update_minimap()
	_update_audio_from_simulation()
	_update_presentation(0.0)
	if _tutorial != null and phase_before == Simulation.RaceState.Phase.RUNNING:
		_observe_tutorial()


func _keyboard_command() -> DriverCommand:
	# Digital steering ramps through the shared per-slot normalizer; there is no
	# keyboard analog axis, so the analog input is neutral.
	var keyboard := _keyboard_slot.sample(0.0,
		float(Input.is_action_pressed("race_throttle")),
		float(Input.is_action_pressed("race_brake")),
		float(Input.is_action_pressed("race_handbrake")),
		_solo_reset_pressed(), FIXED_DT,
		Input.is_action_pressed("race_left"), Input.is_action_pressed("race_right"))
	if keyboard == null:
		# Unreachable with finite constant inputs; never feed a null command.
		keyboard = DriverCommand.create()
	# The solo seat's reset level, from either device, for the hold gate.
	_solo_reset_sample = keyboard
	if _controller_disconnected:
		return keyboard
	var controller := _controller_command()
	if controller == null:
		return keyboard
	# An active controller sample wins; all-neutral controller input preserves
	# the existing keyboard path without feeding both devices into the motor.
	if is_zero_approx(controller.steer) and is_zero_approx(controller.throttle) \
			and is_zero_approx(controller.brake) and is_zero_approx(controller.handbrake):
		return keyboard
	return controller


## The solo seat's reset level: R or, from a connected pad, a held Y.
func _solo_reset_pressed() -> bool:
	if Input.is_action_pressed("race_reset"):
		return true
	return not _controller_disconnected and bool(_controller_buttons.get(ControllerMap.ACTION_RESET, false))


## Solo rear view follows Shift or a held RB while the race is live and
## unpaused, like a local seat's.
func _hold_solo_rear_view() -> void:
	var live: bool = not paused and flow.snapshot()["state"] == Flow.State.RACING
	var held: bool = Input.is_action_pressed("race_rear_view") \
		or (not _controller_disconnected and bool(_controller_buttons.get(ControllerMap.ACTION_REAR_VIEW, false)))
	camera_rig.hold_rear(live and held)


## Every manual reset, held or from the Practice pause menu, asks the
## simulation for the same rule recovery that automatic recovery uses. Only
## the named human car is affected; AI and other seats are refused there.
func _request_manual_reset(p_participant_id: String) -> bool:
	var requested := simulation.request_manual_reset(p_participant_id)
	if bool(requested.get("ok", false)):
		return true
	_local_notice = "Reset refused: " + str(requested.get("error", ""))
	return false


func _controller_command() -> DriverCommand:
	var command := ControllerMap.command_for_raw(CONTROLLER_DEVICE,
		Input.get_joy_axis(CONTROLLER_DEVICE, JOY_AXIS_LEFT_X),
		Input.get_joy_axis(CONTROLLER_DEVICE, JOY_AXIS_LEFT_Y),
		Input.get_joy_axis(CONTROLLER_DEVICE, JOY_AXIS_TRIGGER_RIGHT),
		Input.get_joy_axis(CONTROLLER_DEVICE, JOY_AXIS_TRIGGER_LEFT),
		bool(_controller_buttons.get(ControllerMap.ACTION_HANDBRAKE, false)))
	_controller_last_error = "" if command != null else "invalid_controller_sample"
	return command


## Lab-only automated human: still a DriverCommand override through the same
## motor/tick path. It never replaces the simulation or participant roster.
func _lab_command() -> DriverCommand:
	var id := _host_participant()
	var runtime: Simulation.CarRuntime = simulation.cars[id]
	var observation := simulation._observation(simulation.state.participant(id), runtime)
	var plan := runtime.planner.plan(observation, runtime.personality)
	if plan.command == null:
		return DriverCommand.create()
	# The bounded lab driver must complete the long Riviera route inside the
	# fixed safety cap. Keep Classic's steering/handbrake decisions but do not
	# let its conservative pace schedule turn the fixture into a timeout test.
	return DriverCommand.create(plan.command.steer, 1.0, 0.0, plan.command.handbrake)


func _command_record(command: DriverCommand) -> Dictionary:
	return {"steer": command.steer, "throttle": command.throttle, "brake": command.brake, "handbrake": command.handbrake}


func _process(delta: float) -> void:
	_update_presentation(delta)
	if _spectacle_view != null and _initialized:
		_spectacle_view.present(_spectacle_render_offset())


func _host_participant() -> String:
	if _local_controls == null:
		return HUMAN_ID
	return str(_participant_for_slot.get(_local_controls.roster().host_slot(), HUMAN_ID))


func _local_camera(slot: int) -> CameraRig:
	return _local_view.rig.camera_rigs[_local_view.get_panel_index_for_slot(slot)]


func _update_presentation(delta: float) -> void:
	if not _initialized or not is_inside_tree():
		return
	var alpha := Engine.get_physics_interpolation_fraction()
	for id in _car_nodes:
		var node := _car_nodes[id] as Node3D
		var pose: Transform3D = _previous_poses[id].interpolate_with(_current_poses[id], alpha)
		node.global_transform = pose
	_sync_cosmetic_damage_transforms()
	_frame_updates += 1
	var camera_delta := 0.0 if paused else delta
	if _local_view == null:
		var runtime: Simulation.CarRuntime = simulation.cars[HUMAN_ID]
		var cue := _drift_cue(runtime, HUMAN_ID)
		_update_drift_look(camera_rig, runtime, cue)
		camera_rig.update_target_pose(camera_delta)
		speed_hud.update(runtime.car, cue, _speed_unit())
	else:
		for slot: int in _participant_for_slot:
			var id: String = _participant_for_slot[slot]
			var runtime: Simulation.CarRuntime = simulation.cars[id]
			var cue := _drift_cue(runtime, id)
			_update_drift_look(_local_camera(slot), runtime, cue)
			_local_view.update_seat(slot, runtime.car, cue, _speed_unit())
		_local_view.update(camera_delta)
	_update_status()
	_update_local_status()
	_update_ghost()
	_advance_cosmetic_damage(delta)


func _cosmetic_asset_id_for(car_id: String) -> String:
	var recipe := str(_recipe_for_id.get(car_id, ""))
	if recipe in ["car.sparrow", "car.balanced_starter", "car.slidewinder"]:
		return recipe
	var asset_by_recipe := {
		"sparrow": "car.sparrow",
		"comet": "car.balanced_starter",
		"slidewinder": "car.slidewinder",
	}
	return str(asset_by_recipe.get(recipe, ""))


func _ensure_cosmetic_damage_controller() -> bool:
	if _cosmetic_damage_controller != null and is_instance_valid(_cosmetic_damage_controller):
		return true
	if backend_mode != BackendMode.JOLT or simulation == null or simulation.jolt_backend == null:
		_cosmetic_damage_error = "development cosmetic integration requires the Jolt impact feed"
		return false
	var controller := CosmeticController.new()
	controller.name = "RaceCosmeticDamageController"
	add_child(controller)
	controller.set_process(false)
	if cosmetic_terrain_aware_enabled:
		var sampler := CosmeticSampler.new()
		var sampler_config := sampler.configure({
			"world": get_world_3d(),
			"collision_mask": CosmeticSampler.STATIC_WORLD_MASK,
			"max_segment_length_m": CosmeticSampler.DEFAULT_MAX_SEGMENT_LENGTH_M,
			"min_support_normal_y": CosmeticSampler.DEFAULT_MIN_SUPPORT_NORMAL_Y,
			"max_queries_per_physics_frame": CosmeticSampler.DEFAULT_MAX_QUERIES_PER_PHYSICS_FRAME,
			"require_physics_frame": true,
		})
		if sampler_config.refused or not controller.set_terrain_aware_sampler(sampler):
			_cosmetic_damage_error = "cosmetic terrain sampler configuration failed: " + sampler_config.reason
			remove_child(controller)
			controller.queue_free()
			return false
	var configured := 0
	for car_id in _car_nodes:
		var asset_id := _cosmetic_asset_id_for(str(car_id))
		if asset_id.is_empty():
			continue
		var visual := _car_nodes[car_id] as MeshInstance3D
		var result := controller.configure_car(str(car_id), visual, asset_id)
		if not bool(result.get("ok", false)):
			_cosmetic_damage_error = "cosmetic car %s: %s" % [str(car_id), str(result.get("error", "configuration failed"))]
			controller.teardown()
			remove_child(controller)
			controller.queue_free()
			return false
		configured += 1
	if configured == 0:
		_cosmetic_damage_error = "development cosmetic integration found no starter car assets"
		controller.teardown()
		remove_child(controller)
		controller.queue_free()
		return false
	_cosmetic_damage_controller = controller
	_cosmetic_damage_error = ""
	_cosmetic_recovery_counts = _snapshot_cosmetic_recovery_counts()
	return true


func _reset_cosmetic_attempt_state() -> void:
	if not _ensure_cosmetic_damage_controller():
		return
	_cosmetic_damage_controller.reset_all()
	_cosmetic_recovery_counts = _snapshot_cosmetic_recovery_counts()
	_cosmetic_impact_tick = -1
	_cosmetic_impact_ids_in_tick.clear()
	_cosmetic_visibility_camera_count = 0
	_cosmetic_visibility_record_count = 0


func _teardown_cosmetic_damage() -> void:
	if _cosmetic_damage_controller != null and is_instance_valid(_cosmetic_damage_controller):
		_cosmetic_damage_controller.teardown()
		var parent := _cosmetic_damage_controller.get_parent()
		if parent != null:
			parent.remove_child(_cosmetic_damage_controller)
		_cosmetic_damage_controller.queue_free()
	_cosmetic_damage_controller = null
	_cosmetic_recovery_counts.clear()
	_cosmetic_impact_ids_in_tick.clear()
	_cosmetic_visibility_camera_count = 0
	_cosmetic_visibility_record_count = 0


func _sync_cosmetic_damage_transforms() -> void:
	if _cosmetic_damage_controller != null and is_instance_valid(_cosmetic_damage_controller):
		_cosmetic_damage_controller.sync_to_car_transforms()


func _refresh_cosmetic_event_view() -> void:
	if _cosmetic_damage_controller == null:
		return
	var alpha := Engine.get_physics_interpolation_fraction()
	for car_id in _car_nodes:
		var node := _car_nodes[car_id] as Node3D
		var pose: Transform3D = _previous_poses[car_id].interpolate_with(_current_poses[car_id], alpha)
		node.global_transform = pose
	_sync_cosmetic_damage_transforms()
	if _local_view == null:
		camera_rig.update_target_pose(0.0)
	else:
		_local_view.update(0.0)
	_update_cosmetic_visibility(_active_cosmetic_cameras())


func _sync_cosmetic_event_poses() -> void:
	if _cosmetic_damage_controller == null:
		return
	for car_id in _car_nodes:
		(_car_nodes[car_id] as Node3D).global_transform = _current_poses[car_id]
	_sync_cosmetic_damage_transforms()


func _consume_committed_cosmetic_impacts() -> void:
	if _cosmetic_damage_controller == null or simulation == null or simulation.jolt_backend == null:
		return
	var backend := simulation.jolt_backend
	var report := backend.last_impact_report
	if report == null:
		return
	if backend.last_result == null or not backend.last_result.ok or backend.last_result.rolled_back \
			or backend.last_result.status != RaceMotionTick.Status.COMMITTED:
		_cosmetic_impact_events_rejected += report.published.size()
		return
	if backend.impact_feed == null:
		_cosmetic_impact_events_rejected += report.published.size()
		return
	var tick := backend.last_result.tick_index
	if _cosmetic_impact_tick != tick:
		_cosmetic_impact_tick = tick
		_cosmetic_impact_ids_in_tick.clear()
	for event in report.published:
		if event == null or not event.is_committed() or event.tick_index != tick:
			_cosmetic_impact_events_rejected += 1
			continue
		if _cosmetic_impact_ids_in_tick.has(event.event_id):
			continue
		var retained := backend.impact_feed.ledger.find_by_id(event.event_id)
		if retained == null or not retained.same_payload(event):
			_cosmetic_impact_events_rejected += 1
			continue
		_cosmetic_impact_ids_in_tick[event.event_id] = true
		_cosmetic_impact_events_consumed += 1
		_cosmetic_damage_controller.consume_committed_event(event)


func _snapshot_cosmetic_recovery_counts() -> Dictionary:
	var counts := {}
	if simulation != null:
		for car_id in simulation.cars:
			counts[car_id] = simulation.cars[car_id].recovery_count
	return counts


func _sync_cosmetic_recovery_state() -> void:
	if _cosmetic_damage_controller == null or simulation == null:
		return
	for car_id in simulation.cars:
		var current: int = simulation.cars[car_id].recovery_count
		var previous := int(_cosmetic_recovery_counts.get(car_id, current))
		_cosmetic_recovery_counts[car_id] = current
		if current > previous and _cosmetic_damage_controller.reset_car(str(car_id)):
			_cosmetic_recovery_resets += 1


func _active_cosmetic_cameras() -> Array[Camera3D]:
	var cameras: Array[Camera3D] = []
	if _local_view == null:
		var camera := camera_rig.get_camera() if camera_rig != null else null
		if camera != null and camera.is_inside_tree() and camera.current:
			cameras.append(camera)
		return cameras
	if _local_view.rig == null:
		return cameras
	for rig in _local_view.rig.camera_rigs:
		var camera := rig.get_camera()
		if camera != null and camera.is_inside_tree() and camera.current:
			cameras.append(camera)
	return cameras


func _update_cosmetic_visibility(cameras: Array[Camera3D]) -> bool:
	if _cosmetic_damage_controller == null:
		return false
	_cosmetic_visibility_camera_count = cameras.size()
	_cosmetic_visibility_record_count = 0
	if cameras.is_empty() or cameras.size() > CosmeticController.MAX_CAMERA_VIEWS:
		_cosmetic_visibility_failures += 1
		_cosmetic_damage_controller.update_debris_visibility(0, {})
		return false
	var batch := {}
	for record in _cosmetic_damage_controller.debris_global_bounds():
		var serial := int(record["serial"])
		var camera_visibility: Array[bool] = []
		for camera in cameras:
			camera_visibility.append(_cosmetic_bounds_visible(camera, record["global_aabb"] as AABB))
		batch[serial] = camera_visibility
	_cosmetic_visibility_record_count = batch.size()
	var accepted := _cosmetic_damage_controller.update_debris_visibility(cameras.size(), batch)
	if accepted:
		_cosmetic_visibility_updates += 1
	else:
		_cosmetic_visibility_failures += 1
	return accepted


func _cosmetic_bounds_visible(camera: Camera3D, bounds: AABB) -> bool:
	if not is_instance_valid(camera) or not camera.is_inside_tree():
		return true
	if not bounds.position.is_finite() or not bounds.size.is_finite():
		return true
	var planes := camera.get_frustum()
	if planes.is_empty():
		return true
	for plane in planes:
		var negative := bounds.position
		if plane.normal.x < 0.0:
			negative.x = bounds.end.x
		if plane.normal.y < 0.0:
			negative.y = bounds.end.y
		if plane.normal.z < 0.0:
			negative.z = bounds.end.z
		if plane.distance_to(negative) > 0.0:
			return false
	return true


func _advance_cosmetic_damage(delta: float) -> void:
	if _cosmetic_damage_controller == null or paused:
		return
	var cameras := _active_cosmetic_cameras()
	_update_cosmetic_visibility(cameras)
	if is_finite(delta) and delta > 0.0:
		_cosmetic_damage_controller.advance_visuals(delta)


func cosmetic_development_report() -> Dictionary:
	var controller_report := _cosmetic_damage_controller.snapshot() if _cosmetic_damage_controller != null else {}
	return {
		"enabled": cosmetic_damage_development_enabled,
		"terrain_aware_enabled": cosmetic_terrain_aware_enabled,
		"active": _cosmetic_damage_controller != null,
		"error": _cosmetic_damage_error,
		"configured_cars": controller_report.get("cars", {}).size() if not controller_report.is_empty() else 0,
		"events_consumed": _cosmetic_impact_events_consumed,
		"events_rejected": _cosmetic_impact_events_rejected,
		"recovery_resets": _cosmetic_recovery_resets,
		"visibility_updates": _cosmetic_visibility_updates,
		"visibility_failures": _cosmetic_visibility_failures,
		"visibility_camera_count": _cosmetic_visibility_camera_count,
		"visibility_record_count": _cosmetic_visibility_record_count,
		"controller": controller_report,
	}


func _update_local_status() -> void:
	if _local_view == null:
		return
	_status.visible = paused or _results.visible
	var ranks := simulation.state.ranking()
	var time := _format_race_time(float(simulation.state.race_ticks) / simulation.state.tick_rate_hz)
	for slot: int in _participant_for_slot:
		var id: String = _participant_for_slot[slot]
		var player := "P%d" % (slot + 1)
		var label := player
		if simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
			var lap := mini(simulation.state.participant(id).lap_index + 1, simulation.state.laps)
			label += "   POS %d/%d\nLAP %d/%d   %s" % [ranks.find(id) + 1, ranks.size(), lap, simulation.state.laps, time]
		_local_view.set_seat_status(slot, label)


func _drift_cue(runtime: Simulation.CarRuntime, id: String) -> SpeedHud.DriftCue:
	var phase := SpeedHud.DriftPhase.GRIP
	match runtime.drift_phase:
		RaceDriftPhase.DriftPhaseModel.Phase.ENTRY: phase = SpeedHud.DriftPhase.ENTRY
		RaceDriftPhase.DriftPhaseModel.Phase.SUSTAINED: phase = SpeedHud.DriftPhase.SUSTAINED
		RaceDriftPhase.DriftPhaseModel.Phase.RECOVERY: phase = SpeedHud.DriftPhase.RECOVERY
		RaceDriftPhase.DriftPhaseModel.Phase.AIRBORNE: phase = SpeedHud.DriftPhase.AIRBORNE
	var qualified := runtime.style_state != null and runtime.style_state.qualified
	return SpeedHud.DriftCue.new(phase, qualified, runtime.car.slip_deg(), simulation.style_points(id))


func _update_drift_look(rig: CameraRig, runtime: Simulation.CarRuntime, cue: SpeedHud.DriftCue) -> void:
	# Positive road-plane slip points right. Godot's positive yaw turns left.
	var yaw := 0.0
	if runtime.car.grounded and runtime.car.forward_speed_m_s() > 0.0:
		yaw = -cue.slip_deg * runtime.drift_blend * DRIFT_LOOK_FRACTION
	rig.set_drift_look_yaw_degrees(yaw)


func _update_minimap() -> void:
	var map := _minimap
	if _local_view != null:
		_minimap.hide()
		map = _local_view.get_spare_minimap()
	if map == null:
		return
	map.visible = not _results.visible
	if not map.visible:
		return
	var ordered := simulation.state.ranking()
	var markers: Array = []
	for index in ordered.size():
		var id: String = ordered[index]
		var human := _slot_for_participant.has(id)
		var runtime: Simulation.CarRuntime = simulation.cars[id]
		markers.append({"participant_id": id, "station_m": runtime.station_m,
			"is_human": human, "slot": _slot_for_participant.get(id, Minimap.NO_SLOT), "position_rank": index + 1})
	if not map.update(markers):
		push_error("RaceWorld minimap: " + map.get_last_error())


func _speed_unit() -> int:
	var settings: Variant = Presentation.profile_snapshot.get("settings", {})
	if settings is Dictionary and str(settings.get("units", "")) == UNITS_IMPERIAL:
		return SpeedHud.SpeedUnit.MPH
	return SpeedHud.SpeedUnit.KM_H


func _update_audio_from_simulation() -> void:
	if _audio_director == null or _audio_mix == null:
		return
	var mix := _committed_audio_mix(_profile_volume("effects_volume", DEFAULT_EFFECTS_VOLUME))
	if _local_view == null:
		update_audio_mix(mix.listener, mix.cars)
	elif _audio_director.update_multi(_local_listeners(), mix.cars) and _audio_director.advance_multi(FIXED_DT):
		_audio_revisions += 1
	else:
		_audio_reject(_audio_director.get_last_error())
	_sync_audio_state()


## Frees a landmark build that setup refused before attaching it.
func _free_landmarks(p_landmarks: Dictionary) -> void:
	if p_landmarks.get("root") != null:
		(p_landmarks["root"] as Node).free()


## Builds the shared spectacle state from the course's resolved scenery and
## the course's one per-world view that renders it. Returns an error or "".
func _build_spectacles(p_course_id: String, p_landmarks: Dictionary, p_trees: Array[Vector4]) -> String:
	var resolution: Variant = p_landmarks.get("resolution")
	if not resolution is CourseScenerySource.Resolution:
		return "Course spectacles: missing scenery resolution"
	var built := CourseSpectacleState.build(
		(resolution as CourseScenerySource.Resolution).to_dictionary()["spectacles"], roundf(1.0 / FIXED_DT))
	if not bool(built["ok"]):
		return "Course spectacles: " + str(built["error"])
	_spectacle_state = built["state"]
	var view := CourseSpectacleViews.build(p_course_id, p_landmarks, p_trees)
	if not bool(view["ok"]):
		return "Course spectacles: " + str(view["error"])
	var bound := (view["root"] as CourseSpectacleView).bind(_spectacle_state)
	if not bool(bound["ok"]):
		(view["root"] as CourseSpectacleView).free()
		return "Course spectacles: " + str(bound["error"])
	_spectacle_view = view["root"]
	return ""


## Feeds one committed tick to the shared spectacle state: for every car,
## human or AI, racing, lap, valid in-lap progress and the recovery counter
## that marks a reset. Called once per committed tick, never per camera.
func _advance_spectacles() -> void:
	if _spectacle_state == null:
		return
	var running := simulation.state.phase == Simulation.RaceState.Phase.RUNNING
	for sample in _spectacle_samples:
		var participant: Simulation.RaceState.RaceParticipant = simulation.state.participant(sample.participant_id)
		var runtime: Simulation.CarRuntime = simulation.cars[sample.participant_id]
		sample.racing = running and participant.status == Simulation.RaceState.ParticipantStatus.ACTIVE
		sample.lap = participant.lap_index
		sample.progress_m = participant.progress_m
		sample.recovery_generation = runtime.recovery_count
	var advanced := _spectacle_state.advance_tick(_spectacle_samples)
	if not bool(advanced["ok"]):
		# Samples come from committed race state, so this is a programming
		# error. Report it once and stop the spectacles; the race continues.
		push_error("Course spectacles stopped: " + str(advanced["error"]))
		_spectacle_state = null
		if _spectacle_view != null:
			_spectacle_view.visible = false
		return
	if _spectacle_view != null:
		_spectacle_view.present(0.0)


## Like the car poses, the spectacle view lags the committed tick by the
## physics interpolation fraction while the race runs; a frozen race presents
## the committed tick so nothing jitters in place.
func _spectacle_render_offset() -> float:
	if paused or flow == null or flow.snapshot()["state"] != Flow.State.RACING or simulation.state.is_finished:
		return 0.0
	return (clampf(Engine.get_physics_interpolation_fraction(), 0.0, 1.0) - 1.0) * FIXED_DT


## A recovery moves a car within one tick. Interpolating across that move
## would draw the car, and the chase camera that follows it exactly, part-way
## along the jump until the next tick, so a recovered car starts its
## interpolation at its new pose.
func _snap_recovered_poses() -> void:
	for id in simulation.cars:
		var count: int = simulation.cars[id].recovery_count
		if count != int(_pose_recovery_counts.get(id, count)):
			_previous_poses[id] = _current_poses[id]
		_pose_recovery_counts[id] = count


func _snapshot_poses() -> Dictionary:
	var out := {}
	for id in simulation.cars:
		out[id] = visual_pose_for(id)
	return out


## Snap interpolated visuals to the latest committed poses for reset/rematch
## and deterministic headless checks. Rendering still uses normal interpolation.
func snap_presentation() -> void:
	if not _initialized:
		return
	for id in _car_nodes:
		(_car_nodes[id] as Node3D).global_transform = _current_poses[id]
	_sync_cosmetic_damage_transforms()
	if _spectacle_view != null:
		_spectacle_view.present(0.0)
	if _local_view == null:
		camera_rig.snap_to_target()
	else:
		_local_view.snap()
	_update_status()


## Projection boundary used by tests as well as rendering: interpolate the
## committed transported frame, apply committed lateral station and heading.
func visual_pose_for(id: String) -> Transform3D:
	if backend_mode == BackendMode.JOLT and simulation.jolt_backend != null:
		return simulation.jolt_backend.visual_transform(id)
	var runtime: Simulation.CarRuntime = simulation.cars[id]
	return _course_pose_at(runtime.station_m, runtime.lateral_m, runtime.car.heading_rad)


func _course_pose_at(station: float, lateral: float = 0.0, heading: float = 0.0) -> Transform3D:
	var count := progress.progress_sample_count
	var lo := 0
	var hi := count - 1
	while lo < hi:
		var mid: int = (lo + hi + 1) / 2
		if progress.progress_sample(mid).station_s <= station:
			lo = mid
		else:
			hi = mid - 1
	var a := progress.progress_sample(lo)
	var b := progress.progress_sample(mini(lo + 1, count - 1))
	var span := b.station_s - a.station_s
	var weight := clampf((station - a.station_s) / span, 0.0, 1.0) if span > 0.0 else 0.0
	var right := a.right.lerp(b.right, weight).normalized()
	var up := a.up.lerp(b.up, weight).normalized()
	var forward := a.forward.lerp(b.forward, weight).normalized()
	var basis := Basis(right, up, -forward) * Basis(Vector3.UP, -heading)
	return Transform3D(basis, a.position.lerp(b.position, weight) + right * lateral)


func _add_rush_timing_gates() -> void:
	const CLEARANCE_M := 0.55
	const BEAM_HEIGHT_M := 3.5
	var markers := Node3D.new()
	markers.name = "RushTimingGates"
	_course.add_child(markers)
	var paint := StandardMaterial3D.new()
	paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	paint.albedo_color = Color("#FFDA52")
	var stations := _arcade_rush.timing_stations()
	for index in range(stations.size() - 1):
		var station := stations[index]
		var half_span := float(simulation._frame_at(station)["width_m"]) * 0.5 + CLEARANCE_M
		var gate := Node3D.new()
		gate.name = "TimingGate%d" % (index + 1)
		gate.set_meta(&"station_m", station)
		markers.add_child(gate)
		gate.global_transform = _course_pose_at(station)
		_add_rush_beam(gate, Vector3(-half_span, BEAM_HEIGHT_M * 0.5, 0.0), Vector3(0.28, BEAM_HEIGHT_M, 0.28), paint)
		_add_rush_beam(gate, Vector3(half_span, BEAM_HEIGHT_M * 0.5, 0.0), Vector3(0.28, BEAM_HEIGHT_M, 0.28), paint)
		_add_rush_beam(gate, Vector3(0.0, BEAM_HEIGHT_M, 0.0), Vector3(half_span * 2.0 + 0.28, 0.24, 0.35), paint)
		var label := Label3D.new()
		label.text = "CHECKPOINT %d" % (index + 1)
		label.position.y = BEAM_HEIGHT_M + 0.35
		label.pixel_size = 0.014
		label.font_size = 38
		label.font = _race_ui_theme.default_font
		label.billboard = BaseMaterial3D.BILLBOARD_ENABLED
		gate.add_child(label)


func _add_rush_beam(gate: Node3D, position: Vector3, size: Vector3, paint: Material) -> void:
	var mesh := BoxMesh.new()
	mesh.size = size
	mesh.material = paint
	var beam := MeshInstance3D.new()
	beam.mesh = mesh
	beam.position = position
	gate.add_child(beam)


func _submit_results() -> void:
	if _local_controls != null:
		_local_controls.lifecycle().complete_attempt()
	var results := simulation.state.results()
	var entries: Array = results["entries"]
	var human: Dictionary = {}
	var host_id := _host_participant()
	for entry in entries:
		if entry["participant_id"] == host_id:
			human = entry
			break
	var status := str(human.get("status", ""))
	var payload := {"attempt_id": attempt_id, "finish_position": int(human.get("place", 0)),
		"mode": Flow.MODE_NAMES.find_key(_active_event.mode), "course_id": _active_event.course_id,
		"laps": _active_event.laps, "seed": _active_event.seed,
		"finish_policy": _active_event.finish_policy, "event_config": _active_event.to_dictionary()}
	if status == STATUS_FINISHED:
		payload["outcome"] = Flow.Outcome.COMPLETED
		payload["elapsed_ms"] = int(round(float(human["finish_time_s"]) * 1000.0))
	elif status == STATUS_DNF or (_cup_session != null and status == STATUS_WITHDRAWN):
		# A DNF or an explicit Local Cup withdrawal is a classified result, never
		# a completion. Its clock is the race time at classification.
		payload["outcome"] = Flow.Outcome.DNF
		payload["elapsed_ms"] = int(round(float(results["race_ticks"]) / simulation.state.tick_rate_hz * 1000.0))
		payload["dnf_reason"] = str(human.get("dnf_reason", ""))
	else:
		# Withdrawn/unclassified humans have no result contract; keep an
		# explicit terminal view instead of fabricating one.
		_show_unfinished_results(human)
		return
	var submitted := flow.apply_event(Flow.Event.SUBMIT_RESULT, payload)
	if not bool(submitted.get("ok", false)):
		last_step_error = "result submission refused: " + str(submitted.get("error", ""))
		return
	_sync_audio_state()
	if _cup_session != null:
		_show_local_cup_results(entries)
		return
	if _active_event.mode == "career":
		_show_career_results(entries, human)
		return
	var accepted := flow.accepted_result()
	var payout := ""
	if int(accepted.get("profile_persistence", Flow.ProfilePersistence.SAVED)) == Flow.ProfilePersistence.MEMORY_ONLY:
		payout = GUEST_RESULT_MESSAGE
	elif bool(accepted.get("reward_eligible", false)):
		payout = _award_solo_finish(accepted)
	_show_finish_results(entries, human, payout)


func _show_local_cup_results(entries: Array) -> void:
	var classification := {"finish_order": [], "dnf": []}
	for entry: Dictionary in entries:
		if str(entry["status"]) == STATUS_FINISHED:
			classification["finish_order"].append(str(entry["participant_id"]))
		elif str(entry["status"]) == STATUS_DNF or str(entry["status"]) == STATUS_WITHDRAWN:
			classification["dnf"].append(str(entry["participant_id"]))
	if classification["finish_order"].size() + classification["dnf"].size() != entries.size():
		_results.text = "LOCAL CUP RESULT REFUSED\nThe race did not classify all eight participants. No round progress changed."
		_results.visible = true
		_rebuild_buttons(ButtonSet.RESULTS)
		return
	var committed := _cup_session.complete(str(_cup_event["event_id"]), _active_event.course_id, classification)
	if not committed["ok"]:
		_results.text = "LOCAL CUP RESULT REFUSED: %s" % committed.get("error", committed.get("code"))
		_results.visible = true
		_rebuild_buttons(ButtonSet.RESULTS)
		return
	local_cup_context["result"] = committed
	var lines: Array[String] = ["%s - ROUND %d/%d RESULTS" % [_course_display_name.to_upper(), int(_cup_event["round"]) + 1, committed["schedule"].size()]]
	for entry in entries:
		lines.append("%d  %s  %s" % [int(entry["place"]), String(entry["display_name"]), _result_time_text(entry)])
	lines.append("Cup standings (Classic Only, no rewards):")
	for row: Dictionary in committed["standings"]:
		lines.append("  %d. %s  %d pts" % [int(row["cup_place"]), str(row["participant_id"]), int(row["points"])])
	if committed["complete"]:
		lines.append("Cup complete. No profile reward or save.")
	else:
		var next: Dictionary = _cup_session.event()["event"]
		lines.append("Next scheduled track: %s. Return to lobby to continue the fixed grid." % next["course_id"])
	_results.text = "\n".join(lines)
	_results.visible = true
	_rebuild_buttons(ButtonSet.RESULTS)


func _time_attack_identity() -> Dictionary:
	var configuration := "stock"
	var configuration_hash := JSON.stringify({"engine": 0, "tires": 0, "chassis": 0}).sha256_text()
	if _active_event.configuration == "garage":
		configuration = "garage"
		configuration_hash = JSON.stringify({
			"levels": _solo_loadout.loadout["levels"],
			"loadout_rules": Loadout.RULES_REVISION,
		}, "", true, true).sha256_text()
	var handling_revision := "%s-drift.%d" % [_human_car["revision"], RaceDriftPhase.RULE_REVISION]
	if backend_mode == BackendMode.JOLT:
		handling_revision += ".jolt-v1"
	return {
		"mode": "time_attack", "car_id": _active_event.car_id, "configuration": configuration,
		"configuration_hash": configuration_hash,
		"assists": _solo_settings.assists_identity(), "course_id": _active_event.course_id, "course_revision": _course_entry["revision"],
		"handling_revision": handling_revision,
		"engine_revision": str(Engine.get_version_info()["string"]),
	}


func _prepare_trial_ghost() -> void:
	_ghost_samples.clear()
	if _ghost_node == null:
		_ghost_node = MeshInstance3D.new()
		_ghost_node.name = "TimeAttackGhost"
		_ghost_node.mesh = (_car_nodes[HUMAN_ID] as MeshInstance3D).mesh
		_ghost_node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		var tint := StandardMaterial3D.new()
		tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		tint.albedo_color = Color(0.47, 0.87, 1.0, 0.35)
		_ghost_node.material_override = tint
		add_child(_ghost_node)
	_ghost_node.hide()
	_ghost_playback = TimeAttackGhostPlayback.new()
	var identity := _time_attack_identity()
	var key := TimeAttackRecords.key_for_validated_identity(identity)
	var entries: Dictionary = _solo_profile.get("ghost_index", {})
	var records: Dictionary = _solo_profile.get("records", {})
	if not entries.has(key) or not records.has(key):
		return
	var loaded := TimeAttackGhostStore.new().load(entries[key], identity)
	if loaded.ok and loaded.record["start_frame"] == 0:
		# The last whole sample precedes the finish by at most one interval.
		var gap_ms := int(records[key]["time_ms"]) - loaded.duration_ms
		if gap_ms >= 0 and gap_ms <= TimeAttackGhost.frame_time_us(1) * 0.001:
			_ghost_playback.select_ghost(loaded.bytes, identity)


func _capture_ghost_tick(timed: Dictionary) -> void:
	if timed["state"] not in ["running", "completed"] or _ghost_samples.size() >= TimeAttackGhost.MAX_FRAMES:
		return
	var tick := simulation.state.race_ticks
	var tick_rate := float(simulation.state.tick_rate_hz)
	var tick_us := roundi(float(tick) * 1000000.0 / tick_rate)
	var prior_us := roundi(float(tick - 1) * 1000000.0 / tick_rate)
	# The 20 Hz grid starts at the sub-tick seam crossing. Interpolate
	# between committed poses when a sample falls within this 60 Hz tick.
	var sample_us := int(timed["lap_start_us"]) + TimeAttackGhost.frame_time_us(_ghost_samples.size())
	if sample_us > int(timed["clock_us"]):
		return
	var previous: Transform3D = _previous_poses[HUMAN_ID]
	var current: Transform3D = _current_poses[HUMAN_ID]
	var fraction := clampf(float(sample_us - prior_us) / float(tick_us - prior_us), 0.0, 1.0)
	_ghost_samples.append(previous.orthonormalized().interpolate_with(current.orthonormalized(), fraction))


func _update_ghost() -> void:
	if _ghost_node == null:
		return
	if not _ghost_enabled or _time_attack.session.state != TimeAttackSession.State.RUNNING:
		_ghost_node.hide()
		return
	var elapsed_us := _time_attack.session.flying_elapsed_us()
	var sampled := _ghost_playback.sample_at_frame(float(elapsed_us) * float(TimeAttackGhost.TICK_RATE_HZ) / 1000000.0)
	_ghost_node.visible = bool(sampled.get("visible", false))
	if _ghost_node.visible:
		_ghost_node.global_transform = sampled["transform"]


func _toggle_ghost() -> void:
	if _ghost_playback != null and _ghost_playback.is_visible():
		_ghost_enabled = not _ghost_enabled
		_rebuild_buttons(ButtonSet.RACING)
		_update_ghost()


func bind_solo_profile(session: ProfileSession, profile: Dictionary) -> void:
	var sealed := ProfileStore.serialize_profile(profile)
	if sealed.ok:
		_solo_profile_session = session
		_solo_profile = sealed.profile
		_solo_profile_persistence = Flow.ProfilePersistence.SAVED


## The menu declares Guest before adding the scene to the tree. Never replace
## an explicitly bound saved profile based on a later global slot selection.
func bind_guest_profile() -> bool:
	if _initialized or _solo_profile_session != null:
		return false
	_solo_profile_persistence = Flow.ProfilePersistence.MEMORY_ONLY
	return true


## Publishes one sealed candidate. Only an ok and writable save acknowledges
## it. The exact publication is frozen first, so a failed save retains that
## record (never a later re-derivation) application-wide for retry or export.
func _publish_solo_profile(candidate: Dictionary, detail := "") -> ProfileSession.Result:
	var next := candidate.duplicate(true)
	next["generation"] = maxi(int(next["generation"]), _solo_profile_session.baseline_generation + 1)
	var frozen := PendingResults.freeze(_active_event.mode, _solo_profile_session, next, _pending_event_identity(), _pending_summary(detail))
	var saved := _solo_profile_session.save(next)
	if saved.ok and saved.writable:
		_solo_profile = saved.profile
		Presentation.profile_snapshot = saved.profile.duplicate(true)
		return saved
	if saved.ok:
		saved.ok = false
		saved.code = ProfileSession.READ_ONLY
		saved.message = "the profile write was not acknowledged as writable"
	var retained := PendingResults.register(frozen.record, saved.code, saved.message) if frozen.ok else frozen
	if retained.ok:
		_pending_digest = str(retained.record["candidate_digest"])
	else:
		saved.message += " The result could not be kept for retry (%s): %s" % [retained.code, retained.message]
	return saved


func _pending_event_identity() -> Dictionary:
	var identity := {"event_id": _solo_event_id, "course_id": _active_event.course_id, "car_id": _active_event.car_id}
	if _active_event.mode == "career":
		identity["cup_id"] = str(career_context.get("cup_id", ""))
		identity["round_index"] = int(career_context.get("round_index", -1))
		identity["pending_token"] = str(career_context.get("pending_token", ""))
	return identity


## Plain display and export data; the frozen candidate stays authoritative.
func _pending_summary(detail: String) -> Dictionary:
	return {"mode": _active_event.mode, "course_name": _course_display_name,
		"car_name": str(_human_car.get("display_name", "")), "detail": detail, "result": flow.accepted_result()}


func _writes_profile() -> bool:
	return _solo_profile_session != null and _active_event != null and _active_event.mode in PROFILE_WRITING_MODES


func _blocks_profile_events() -> bool:
	return _writes_profile() and PendingResults.has_pending()


func _owns_pending_result() -> bool:
	return not _pending_digest.is_empty() and PendingResults.pending_digest() == _pending_digest


## The results line for a failed publication. A retained result names the
## error and its actions; saved_block replaces it once a retry succeeds.
func _unsaved_result_text(saved: ProfileSession.Result, saved_block: String, waiting: String, unretained_prefix: String) -> String:
	if not _owns_pending_result():
		return unretained_prefix + saved.message
	_pending_saved_block = saved_block
	_pending_waiting = waiting
	_pending_block = _pending_block_text(saved.code, saved.message)
	return _pending_block


func _pending_block_text(code: String, message: String) -> String:
	return "%s (%s): %s\n%s\n%s" % [RESULT_NOT_SAVED, code, message, _pending_waiting, PENDING_ACTIONS_TEXT]


## Retry the result this scene retained. Success adopts the fresh session that
## proved publication, so any later event starts from the acknowledged profile.
func _retry_pending_save() -> bool:
	if not _owns_pending_result():
		return false
	var retried := PendingResults.retry(_solo_profile_session.filesystem)
	if retried.ok:
		_pending_digest = ""
		_solo_profile_session = retried.session
		_solo_profile = retried.profile
		Presentation.profile_snapshot = retried.profile.duplicate(true)
		if not _pending_block.is_empty():
			_results.text = _results.text.replace(_pending_block, _pending_saved_block)
		_pending_block = ""
		_local_notice = retried.message
	else:
		var block := _pending_block_text(retried.code, retried.message)
		if not _pending_block.is_empty():
			_results.text = _results.text.replace(_pending_block, block)
			_pending_block = block
		_local_notice = "Retry did not save the result (attempt %d)." % int(retried.record.get("attempts", 0))
	_rebuild_buttons(ButtonSet.RESULTS)
	_update_status()
	return retried.ok


## Export never acknowledges or clears the retained result.
func _export_pending_result() -> bool:
	if not _owns_pending_result():
		return false
	var exported := PendingResults.export_pending()
	_local_notice = exported.message if exported.ok else "Export failed: " + exported.message
	_update_status()
	return exported.ok


func _award_solo_finish(result: Dictionary) -> String:
	if int(result.get("profile_persistence", Flow.ProfilePersistence.SAVED)) == Flow.ProfilePersistence.MEMORY_ONLY:
		return GUEST_RESULT_MESSAGE
	if _solo_profile_session == null:
		return "Credits could not be saved for this profile."
	var lap_times := simulation.state.participant(HUMAN_ID).lap_times_us
	var best_lap_us := int(lap_times.min()) if not lap_times.is_empty() else 0
	var payout := RaceProgress.complete(_solo_profile, result, _solo_event_id, _active_event.laps, best_lap_us,
		float(simulation.style_points(HUMAN_ID)))
	if not bool(payout["ok"]):
		return str(payout["message"])
	if not payout.has("profile"):
		return "Race credits already saved."
	var credits := int(payout["credits"])
	var saved := _publish_solo_profile(payout["profile"], "%d credits" % credits)
	if not saved.ok:
		return _unsaved_result_text(saved, "%d credits earned" % credits,
			"%d credits are waiting to be saved; the wallet is unchanged." % credits, "Credit save refused. ")
	return "%d credits earned" % credits


func _save_time_attack_record(timed: Dictionary) -> String:
	if _solo_profile_session == null:
		return "Profile unavailable. Personal best not saved."
	var candidate := TimeAttackRecords.record_attempt(_solo_profile, timed, _solo_event_id)
	if not bool(candidate["ok"]) or not candidate.has("profile"):
		return str(candidate["message"])
	var ghost_saved := false
	# Only publish complete captures. A target landing exactly on the next
	# sample is outside the capture if its bounded storage was exhausted.
	var next_sample_us := TimeAttackGhost.frame_time_us(_ghost_samples.size())
	if _ghost_samples.size() >= TimeAttackGhost.MIN_FRAMES and int(timed["lap_time_us"]) < next_sample_us:
		var identity: Dictionary = timed["identity"]
		var capture := TimeAttackGhost.capture(identity, 0, _ghost_samples)
		if bool(capture.get("ok", false)):
			var stored := TimeAttackGhostStore.new().save(capture["bytes"], identity)
			if stored.ok:
				var with_ghost: Dictionary = candidate["profile"].duplicate(true)
				with_ghost["ghost_index"][candidate["record_key"]] = stored.ghost_index
				var sealed := ProfileStore.serialize_profile(with_ghost)
				if sealed.ok:
					candidate["profile"] = sealed.profile
					ghost_saved = true
	var saved_line := "Personal best and ghost saved." if ghost_saved else str(candidate["message"])
	var saved := _publish_solo_profile(candidate["profile"], "Flying lap " + _format_race_time(float(timed["lap_time_us"]) / 1000000.0))
	if not saved.ok:
		return _unsaved_result_text(saved, saved_line, "This lap record is waiting to be saved.", "Record save refused. ")
	return saved_line


func _submit_time_attack_result(timed: Dictionary, reason: String = "") -> bool:
	var finished: bool = timed["state"] == "completed"
	var elapsed_us: int = timed["lap_time_us"] if finished else timed["clock_us"]
	var payload := {"attempt_id": attempt_id, "mode": Flow.Mode.TIME_ATTACK, "finish_position": 1,
		"elapsed_ms": TimeAttackRecords.milliseconds_for(elapsed_us), "reward_eligible": false,
		"outcome": Flow.Outcome.COMPLETED if finished else Flow.Outcome.DNF}
	if not finished:
		payload["dnf_reason"] = reason if not reason.is_empty() else str(timed["last_invalidation"])
		if payload["dnf_reason"].is_empty():
			payload["dnf_reason"] = "time_limit"
	var submitted := flow.apply_event(Flow.Event.SUBMIT_RESULT, payload)
	if not bool(submitted.get("ok", false)):
		last_step_error = "Time Attack result refused: " + str(submitted.get("error", ""))
		return false
	_sync_audio_state()
	var lines: Array[String] = [_course_display_name.to_upper(), "TIME ATTACK"]
	if finished:
		lines.append("Flying lap  " + _format_race_time(float(elapsed_us) / 1000000.0))
		lines.append(_save_time_attack_record(timed))
		match timed["medal_status"]:
			"ready":
				var medal := str(timed["medal"])
				lines.append("No medal earned" if medal == "none" else "Medal  " + medal.to_upper())
			"ineligible":
				lines.append("Standard medals use stock Comet with Standard assists.")
			_:
				lines.append("Medal times pending calibration")
	else:
		lines.append("Lap invalid  " + str(payload["dnf_reason"]).replace("_", " "))
	_results.text = "\n".join(lines)
	_results.visible = true
	_update_minimap()
	_rebuild_buttons(ButtonSet.RESULTS)
	return true


func _submit_arcade_rush_result(reason := "time_limit") -> bool:
	var timer := _arcade_rush.timer
	var won := timer.state == ArcadeRushTimer.State.SUCCEEDED
	var payload := {
		"attempt_id": attempt_id, "mode": Flow.Mode.ARCADE_RUSH, "finish_position": 1,
		"elapsed_ms": TimeAttackRecords.milliseconds_for(timer.clock_us), "reward_eligible": false,
		"outcome": Flow.Outcome.COMPLETED if won else Flow.Outcome.DNF,
	}
	if not won:
		payload["dnf_reason"] = reason
	var accepted := flow.apply_event(Flow.Event.SUBMIT_RESULT, payload)
	if not accepted["ok"]:
		last_step_error = str(accepted["error"])
		return false
	_sync_audio_state()
	var lines: Array[String] = [_course_display_name.to_upper(), "ARCADE RUSH"]
	if won:
		lines.append("Finish  " + _format_race_time(float(timer.clock_us) * 0.000001))
		if _solo_profile_session != null:
			var attempt := ArcadeRushRecords.record(_solo_profile, timer, _solo_event_id)
			if attempt.get("ok", false) and attempt.has("profile"):
				var saved := _publish_solo_profile(attempt["profile"], "Finish " + _format_race_time(float(timer.clock_us) * 0.000001))
				lines.append(attempt["message"] if saved.ok else _unsaved_result_text(saved, str(attempt["message"]),
					"This run record is waiting to be saved.", "Record save refused. "))
			else:
				lines.append(attempt["message"])
	else:
		match reason:
			"reset": lines.append("Run restarted")
			"missed_gate": lines.append("A timing gate was missed.")
			_: lines.append("Time expired")
	_results.text = "\n".join(lines)
	_results.visible = true
	_rebuild_buttons(ButtonSet.RESULTS)
	return true


func _restart_arcade_rush() -> void:
	if _arcade_rush != null and not _confirm_open and flow.snapshot()["state"] == Flow.State.RACING:
		if _submit_arcade_rush_result("reset"):
			rematch()


func _restart_time_attack() -> void:
	if _time_attack != null and not _confirm_open and flow.snapshot()["state"] == Flow.State.RACING:
		if _submit_time_attack_result(_time_attack.session.snapshot(), "reset"):
			rematch()


func _restart_practice() -> void:
	if _active_event.mode == "practice" and not _confirm_open and flow.snapshot()["state"] == Flow.State.RACING:
		_begin_attempt()


## Practice pause menu: an immediate reset (no hold) through the same rule
## recovery, applied on the next tick once racing resumes.
func _reset_car_from_menu() -> void:
	if _active_event.mode != "practice" or _confirm_open or flow.snapshot()["state"] != Flow.State.RACING \
			or not _is_running():
		return
	if not _request_manual_reset(HUMAN_ID):
		_update_status()
		return
	if paused:
		toggle_pause()


## The race is past GO, the only phase in which a reset can apply.
func _is_running() -> bool:
	return simulation != null and simulation.state != null \
		and simulation.state.phase == Simulation.RaceState.Phase.RUNNING


func _show_finish_results(entries: Array, human: Dictionary = {}, payout: String = "") -> void:
	var lines: Array[String] = ["%s - RESULTS" % _course_display_name.to_upper()]
	if local_config == null and not human.is_empty() and str(human.get("status", "")) != STATUS_FINISHED:
		lines.append("You: %s - no completion awarded" % _result_time_text(human))
	for entry in entries:
		lines.append("%d  %s  %s" % [int(entry["place"]), String(entry["display_name"]), _result_time_text(entry)])
	if not payout.is_empty():
		lines.append(payout)
	if str(human.get("status", "")) == STATUS_FINISHED and simulation.style_points(HUMAN_ID) > 0:
		lines.append("Style points %d" % simulation.style_points(HUMAN_ID))
	_results.text = "\n".join(lines)
	_results.visible = true
	_rebuild_buttons(ButtonSet.RESULTS)


## Authoritative Career outcome. The classification comes from RaceState's
## ordered results (AI DNFs included); the real CareerCup service validates the
## bound token, course, laps and human place, then returns one sealed profile
## candidate that is published through the bound ProfileSession exactly once.
func _show_career_results(entries: Array, human: Dictionary) -> void:
	var classification := {"finish_order": [], "dnf": []}
	for entry in entries:
		match str(entry["status"]):
			STATUS_FINISHED:
				classification["finish_order"].append(str(entry["participant_id"]))
			STATUS_DNF:
				classification["dnf"].append(str(entry["participant_id"]))
	var classified: int = classification["finish_order"].size() + classification["dnf"].size()
	if classified != entries.size() or classified != EventConfig.FIELD_SIZE:
			# Withdrawn or unclassified rows have no cup result contract.
			_show_career_pending("The race ended without a full classification. The round stays pending.")
			return
	for group: String in ["finish_order", "dnf"]:
		for index in classification[group].size():
			if str(classification[group][index]) == HUMAN_ID:
				classification[group][index] = str(career_context["human_id"])
	var lap_times: Array = simulation.state.participant(HUMAN_ID).lap_times_us
	var best_lap_us := int(lap_times.min()) if not lap_times.is_empty() else 0
	var attempt = CareerCup.complete(_solo_profile, _career_catalog, str(career_context["cup_id"]), str(career_context["pending_token"]),
		_active_event.course_id, classification, flow.accepted_result(), _active_event.laps, best_lap_us,
		float(simulation.style_points(HUMAN_ID)) if str(human.get("status", "")) == STATUS_FINISHED else 0.0)
	_career_last = {"code": attempt.code, "message": attempt.message, "changed": attempt.changed if attempt.ok else false,
		"already_applied": bool(attempt.already_applied), "credits": int(attempt.credits) if attempt.ok else 0,
		"awarded_cars": (attempt.awarded_cars as Array).duplicate() if attempt.ok else [],
		"cup_place": int(attempt.cup_place) if attempt.ok else 0, "human_status": str(human.get("status", ""))}
	if attempt.code == "human-dnf-event-pending":
		_show_career_pending("You did not finish (%s). No cup points, credits or awards changed; the round stays pending." % str(human.get("dnf_reason", "DNF")))
		return
	if not attempt.ok:
		_show_career_pending("Career result refused (%s): %s. The round stays pending." % [attempt.code, attempt.message])
		return
	var cup := CupCatalog.cup_by_id(_career_catalog, str(career_context["cup_id"]))
	var round_number := int(career_context["round_index"]) + 1
	var rows: Array[String] = ["%s - ROUND %d/%d - RESULTS" % [str(career_context["cup_display_name"]).to_upper(), round_number, int(career_context["rounds_total"])]]
	for entry in entries:
		rows.append("%d  %s  %s" % [int(entry["place"]), String(entry["display_name"]), _result_time_text(entry)])
	# The outcome below describes the published candidate. It is built before
	# publication and shown only once that publication is acknowledged.
	var lines: Array[String] = []
	if attempt.changed:
		lines.append("Round complete: %d credits earned%s" % [int(attempt.credits), "" if lap_times.is_empty() else "; best lap %s" % _format_race_time(float(best_lap_us) / 1000000.0)])
	else:
		lines.append("This finish was already saved; nothing was awarded again.")
	var standings: Array = attempt.standings
	if standings.is_empty():
		# An already-applied event carries no fresh rows; derive them from the saved track.
		var source: Dictionary = attempt.profile if attempt.changed else _solo_profile
		var track: Dictionary = source["cups"][str(career_context["cup_id"])]
		var ids: Array = []
		for participant: Dictionary in track["roster"]:
			ids.append(str(participant["participant_id"]))
		var results: Array = []
		for entry: Dictionary in track["event_results"]:
			results.append(entry["classification"])
		standings = CareerCup.Standings.compute(ids, results)["rows"]
	lines.append("Cup standings:")
	for row in standings:
		lines.append("  %d. %s  %d pts" % [int(row["cup_place"]), "You" if row["participant_id"] == career_context["human_id"] else _career_display_name(str(row["participant_id"])), int(row["points"])])
	if attempt.cup_place > 0:
		var tiers := "victory" if attempt.cup_place == CupCatalog.VICTORY_PLACE else ("podium" if attempt.cup_place <= CupCatalog.PODIUM_MAX_PLACE else "completion")
		var award_names := PackedStringArray()
		for car_id: String in attempt.awarded_cars:
			award_names.append(_car_display_name(car_id))
		lines.append("Cup complete: place %d (%s).%s" % [int(attempt.cup_place), tiers,
			" Awarded: %s." % ", ".join(award_names) if not award_names.is_empty() else " No new cars awarded."])
	else:
		lines.append("Next: round %d/%d on %s. Return to the cup menu to choose your unlocked car." % [round_number + 1, int(career_context["rounds_total"]), _course_display_name_for(str(cup["course_ids"][round_number]))])
	var outcome := "\n".join(lines)
	if attempt.changed:
		var credits := int(attempt.credits)
		var saved := _publish_solo_profile(attempt.profile, "Round %d/%d: %d credits" % [round_number, int(career_context["rounds_total"]), credits])
		if not saved.ok:
			if not _owns_pending_result():
				_show_career_pending("Credit save refused. %s The round stays pending; reload the profile." % saved.message)
				return
			outcome = _unsaved_result_text(saved, outcome, "Round %d/%d with %d credits and its cup points is waiting to be saved." % [round_number, int(career_context["rounds_total"]), credits], "")
	_results.text = "\n".join(rows) + "\n" + outcome
	_results.visible = true
	_rebuild_buttons(ButtonSet.RESULTS)

## A pending round keeps every earlier result and offers an explicit retry or
## return; nothing here touches the profile.
func _show_career_pending(message: String) -> void:
	_results.text = "%s - ROUND %d/%d\n%s" % [str(career_context["cup_display_name"]).to_upper(), int(career_context["round_index"]) + 1, int(career_context["rounds_total"]), message]
	_results.visible = true
	_rebuild_buttons(ButtonSet.RESULTS)

func _career_round_done() -> bool:
	return _active_event != null and _active_event.mode == "career" and not _career_last.is_empty() \
		and bool(_career_last.get("changed", false))

func _career_display_name(participant_id: String) -> String:
	for row: Dictionary in career_context.get("roster", []):
		if str(row["participant_id"]) == participant_id:
			return "%s (%s)" % [str(row["ai_recipe"]).capitalize(), str(row["personality"])]
	return participant_id

func _course_display_name_for(course_id: String) -> String:
	var catalog := CourseCatalog.load_catalog(FileAccess.get_file_as_string(CATALOG_PATH), "res://")
	if not bool(catalog.get("ok", false)):
		return course_id
	var entry := CourseCatalog.entry_by_id(catalog["entries"], course_id)
	return str(entry.get("display_name", course_id))

func _car_display_name(car_id: String) -> String:
	var catalog := CarCatalog.load_catalog(FileAccess.get_file_as_string(car_catalog_path), car_source_root)
	if not bool(catalog.get("ok", false)):
		return car_id
	return str(CarCatalog.entry_by_id(catalog["entries"], car_id).get("display_name", car_id))

## Finished rows show the official display time as mm:ss.mmm; every other row
## shows its status and reason, e.g. "DNF (deadline)". Never prints <null>.
func _result_time_text(entry: Dictionary) -> String:
	var display_time: Variant = entry.get("display_time_s")
	if str(entry.get("status", "")) == STATUS_FINISHED and (display_time is float or display_time is int):
		return _format_race_time(float(display_time))
	var text := str(entry.get("status", "missing")).to_upper()
	var reason := str(entry.get("dnf_reason", ""))
	return text if reason.is_empty() else "%s (%s)" % [text, reason]


@warning_ignore("integer_division")
static func _format_race_time(seconds: float) -> String:
	var total_ms := maxi(0, int(round(seconds * 1000.0)))
	return "%02d:%02d.%03d" % [total_ms / 60000, (total_ms / 1000) % 60, total_ms % 1000]


func _show_unfinished_results(human: Dictionary) -> void:
	_results.text = "%s - RACE OVER - HUMAN %s\nNo completion result submitted." % [_course_display_name.to_upper(), str(human.get("status", "missing"))]
	_results.visible = true
	_rebuild_buttons(ButtonSet.MENU_ONLY)


func _rebuild_buttons(button_set: ButtonSet) -> void:
	for child in _buttons.get_children():
		_buttons.remove_child(child)
		child.queue_free()
	if button_set == ButtonSet.RACING:
		var pause_button := _add_hint_button("Pause / Resume", "pause", "pause")
		# The open leave confirm keeps its own focus.
		if paused and not _confirm_open:
			pause_button.grab_focus()
		if paused and _cup_session != null and simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
			for slot: int in _participant_for_slot:
				if not _can_present_cup_withdrawal(slot):
					continue
				var label := "Withdraw P%d (DNF)" % (slot + 1)
				if _withdraw_confirm_slot == slot:
					label = "CONFIRM P%d DNF withdrawal" % (slot + 1)
				elif _local_controls.lifecycle().is_slot_unavailable(slot):
					label = "Host: Withdraw P%d (DNF)" % (slot + 1)
				var button := _add_button(label, "withdraw_cup_%d" % slot)
				button.set_meta(&"cup_withdrawal_slot", slot)
				if _withdraw_confirm_slot == slot:
					button.grab_focus()
		if _local_controls != null and paused:
			if _local_controls.pending_replacement_slot() != -1:
				_add_button("Cancel controller replacement (B)", "cancel_device_replacement")
			else:
				for slot: int in _participant_for_slot:
					if _can_present_device_replacement(slot):
						var label := "Replace P%d controller" % (slot + 1)
						if _replace_confirm_slot == slot:
							label = "CONFIRM replacement for disconnected P%d" % (slot + 1)
						var button := _add_button(label, "replace_device_%d" % slot)
						button.set_meta(&"replacement_slot", slot)
						if _replace_confirm_slot == slot:
							button.grab_focus()
		# R / Y now hold to reset in every race, so restarts are menu actions.
		if _time_attack != null:
			_add_button("Restart Run", "restart_time_attack")
			if _ghost_playback.is_visible():
				_add_button("Hide Ghost (G)" if _ghost_enabled else "Show Ghost (G)", "toggle_ghost")
		elif _arcade_rush != null:
			_add_button("Restart Run", "restart_arcade_rush")
		elif _active_event.mode == "practice":
			# Practice's immediate reset (docs/GAME_DESIGN.md:49), offered from
			# GO on: before then the simulation refuses a reset.
			if _is_running():
				_add_button("Reset Car", "reset_car")
			if _tutorial == null:
				_add_button("Restart Practice", "restart_practice")
			else:
				# Replay is a fresh attempt from the grid at step 1.
				var replay := _add_button("Replay Tutorial", "restart_practice")
				if _tutorial.is_active():
					_add_button("Skip Tutorial", "skip_tutorial")
				elif paused and _tutorial.is_complete() and not _confirm_open:
					replay.grab_focus()
	elif button_set == ButtonSet.RESULTS:
		if _owns_pending_result():
			# An unsaved result offers no replay of any kind until it is resolved.
			_add_button("Retry Save", "retry_save")
			_add_button("Export Result", "export_result")
		elif _cup_session == null and not _career_round_done() and not _blocks_profile_events():
			var retry_label := "Rematch"
			if _active_event.mode == "career":
				retry_label = "Retry Round"
			elif _time_attack != null or _arcade_rush != null:
				retry_label = "Retry"
			_add_hint_button(retry_label, "rematch", "reset")
			# Solo Quick Race results also launch the next catalog course in one
			# confirm. No shortcut is bound, so it takes focus where the results
			# screen had none and Enter, Space or A accepts it.
			var next_entry := _next_course_entry()
			if not next_entry.is_empty():
				_add_button("Race %s" % str(next_entry["display_name"]), "next_race").grab_focus()
	var destination := "Return to Menu"
	if button_set == ButtonSet.RESULTS and _cup_session != null and not _cup_ended_without_scoring \
			and not local_cup_context.get("result", {}).is_empty():
		destination = "Return to Lobby"
	# In a live race the pause key pauses; the keyboard leaves through this button.
	_add_hint_button(destination, "menu", "leave_racing" if button_set == ButtonSet.RACING else "leave")


## A flow button whose prompt names the active device's binding; the base
## text and hint kind stay on the button so `_refresh_prompts()` can rename it.
func _add_hint_button(p_text: String, p_action: String, p_hint: String) -> Button:
	var button := _add_button(p_text + _hint(p_hint), p_action)
	button.set_meta(&"hint", [p_text, p_hint])
	return button


## The prompt for a flow control on the active device's preset: the local
## host's seat preset, or the solo preset of the device used last.
func _hint(p_kind: String) -> String:
	var preset: BindingPreset = _solo_bindings.preset_for(_solo_prompt_gamepad) if _solo_bindings != null else null
	if _local_controls != null:
		var host := _local_controls.device_for_slot(_local_controls.roster().host_slot())
		preset = _local_controls.router().preset_for(host) if host != null else null
	return Labels.flow_hint(p_kind, preset)


## Solo prompts follow the device used last: a key press, or a button or a
## deliberate stick or trigger movement of the solo pad.
func _note_solo_prompt_device(event: InputEvent) -> void:
	var gamepad := _solo_prompt_gamepad
	if event is InputEventKey and event.pressed:
		gamepad = false
	elif event is InputEventJoypadButton and event.pressed and event.device == CONTROLLER_DEVICE:
		gamepad = true
	elif event is InputEventJoypadMotion and event.device == CONTROLLER_DEVICE and absf(event.axis_value) >= 0.5:
		gamepad = true
	if gamepad == _solo_prompt_gamepad:
		return
	_solo_prompt_gamepad = gamepad
	_refresh_prompts()


## Rename the visible prompts in place, so focus stays where it is.
func _refresh_prompts() -> void:
	var hinted: Array[Node] = []
	if _confirm_keep != null:
		hinted.append(_confirm_keep)
	if _buttons != null:
		hinted.append_array(_buttons.get_children())
	for node in hinted:
		if node is Button and node.has_meta(&"hint"):
			var hint: Array = node.get_meta(&"hint")
			(node as Button).text = String(hint[0]) + _hint(String(hint[1]))
	_refresh_tutorial()


## Builds the current status line into `text`, then commits it only when it
## changed: this runs every rendered frame, and re-assigning an unchanged
## Label text re-shapes it for nothing.
func _update_status() -> void:
	_update_start_signal()
	var text := ""
	if flow.snapshot()["state"] == Flow.State.RESULTS:
		text = "RESULTS  |  Attempt %d" % attempt_id
		if not _local_notice.is_empty():
			text += "\n" + _local_notice
	elif paused:
		text = "PAUSED"
		if not _local_notice.is_empty():
			text += "\n" + _local_notice
	elif _arcade_rush != null and simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
		var timer := _arcade_rush.timer
		var remaining := float(timer.deadline_us - timer.clock_us) * 0.000001
		text = "ARCADE RUSH  %s    GATE %d / 4" % [_format_race_time(remaining), timer.next_gate_index + 1]
	elif _time_attack != null and simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
		var timed := _time_attack.session.snapshot()
		if timed["state"] == "running":
			var flying_us := int(timed["clock_us"]) - int(timed["lap_start_us"])
			text = "FLYING LAP   " + _format_race_time(float(flying_us) / 1000000.0)
			if timed["medal_status"] == "ready":
				text += "   GOLD " + _format_race_time(float(timed["thresholds_us"]["gold"]) / 1000000.0) \
					+ "  SILVER " + _format_race_time(float(timed["thresholds_us"]["silver"]) / 1000000.0) \
					+ "  BRONZE " + _format_race_time(float(timed["thresholds_us"]["bronze"]) / 1000000.0)
			elif timed["medal_status"] == "ineligible":
				text += "   Medals: stock Comet only"
		else:
			text = "RUN-UP   Cross the start line"
	elif simulation.state.phase == Simulation.RaceState.Phase.COUNTDOWN:
		text = _career_prefix() + "GET READY"
	elif simulation.state.phase == Simulation.RaceState.Phase.RUNNING:
		var host_id := _host_participant()
		var participant := simulation.state.participant(host_id)
		if _active_event.mode == "practice":
			text = "PRACTICE    FREE LAP %d    ATTEMPT %d" % [int(participant.lap_index) + 1, attempt_id]
		else:
			var rank := simulation.state.ranking().find(host_id) + 1
			# lap_index counts completed laps, so a finished car would read N+1.
			var laps := maxi(1, int(simulation.state.laps))
			var lap := clampi(int(participant.lap_index) + 1, 1, laps)
			text = _career_prefix() + "POS %d / %d    LAP %d / %d    ATTEMPT %d" % [rank, _active_event.participant_count, lap, laps, attempt_id]
			var deadline := simulation.deadline_status()
			if float(deadline["seconds_remaining"]) >= 0.0:
				text += "    DEADLINE %s" % _format_race_time(float(deadline["seconds_remaining"]))
			elif bool(deadline["safety_warning"]):
				text += "    SAFETY CAP %s" % _format_race_time(float(deadline["safety_cap_seconds_remaining"]))
	else:
		text = _career_prefix() + "GRID"
	if text != _status.text:
		_status.text = text


func _career_prefix() -> String:
	if _active_event == null or _active_event.mode != "career":
		return ""
	return "CAREER R%d/%d    " % [int(career_context["round_index"]) + 1, int(career_context["rounds_total"])]


func _input(event: InputEvent) -> void:
	if _local_controls == null:
		_note_solo_prompt_device(event)
	# Pairing needs A releases and must see A before a focused button consumes it.
	if _initialized and _local_controls != null and event is InputEventJoypadButton \
			and _handle_device_replacement_input(event):
		get_viewport().set_input_as_handled()


func _unhandled_input(event: InputEvent) -> void:
	if _local_controls != null:
		_handle_local_menu_input(event)
		return
	if event is InputEventJoypadMotion:
		# Motion is sampled once by _controller_command(), never applied here.
		if event.device == CONTROLLER_DEVICE:
			get_viewport().set_input_as_handled()
		return
	if event is InputEventJoypadButton and event.device == CONTROLLER_DEVICE and _confirm_open:
		_confirm_pad_input(event)
		return
	if event is InputEventJoypadButton and event.device == CONTROLLER_DEVICE \
			and event.button_index == ControllerMap.JOY_BUTTON_A \
			and (paused or _results_pad_accept_open()) and _pause_menu_pad_accept(event):
		return
	if event is InputEventJoypadButton and event.device == CONTROLLER_DEVICE:
		var action := _solo_bindings.action_for_button(event.button_index)
		if action.is_empty():
			return
		_controller_buttons[action] = _solo_bindings.button_level(action, event.button_index, event.pressed, CONTROLLER_DEVICE)
		if not _controller_buttons[action]:
			_controller_buttons.erase(action)
		# Y and RB are levels sampled by the fixed tick; only their presses
		# that mean something else on this screen are handled here.
		if event.pressed and action == ControllerMap.ACTION_PAUSE:
			toggle_pause()
		elif event.pressed and action == ControllerMap.ACTION_MENU:
			request_menu()
		elif event.pressed and action == ControllerMap.ACTION_RESET:
			if flow.snapshot()["state"] == Flow.State.RESULTS:
				rematch()
		elif event.pressed and action == ControllerMap.ACTION_CAMERA:
			_cycle_solo_camera()
		get_viewport().set_input_as_handled()
		return
	if event.is_action_pressed("race_pause"):
		_on_pause_key()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("race_rematch") and flow.snapshot()["state"] == Flow.State.RESULTS:
		# A fresh press only: a reset hold that began in the race has no new
		# press event here, so it never races again.
		rematch()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("race_camera"):
		_cycle_solo_camera()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("race_toggle_ghost") and flow.snapshot()["state"] == Flow.State.RACING:
		_toggle_ghost()


## Keyboard Escape: closes an open leave confirm, toggles the pause menu in a
## live race and returns to the menu from the results screen.
func _on_pause_key() -> void:
	if _confirm_open:
		_cancel_abandon_confirm()
	elif flow.snapshot()["state"] == Flow.State.RACING:
		toggle_pause()
	else:
		request_menu()


func _cycle_solo_camera() -> void:
	if not paused and flow.snapshot()["state"] == Flow.State.RACING:
		camera_rig.cycle_mode()


## The project's ui_accept has no joypad binding, so on the pause menu the
## pad's A (the solo pad, or a local race's host pad) presses the focused flow
## button; the D-pad moves focus through ui_up/ui_down. Neither its press nor
## its release is a held handbrake.
func _pause_menu_pad_accept(event: InputEventJoypadButton) -> bool:
	var focused := get_viewport().gui_get_focus_owner()
	if not focused is Button or focused.get_parent() != _buttons:
		return false
	get_viewport().set_input_as_handled()
	if event.pressed:
		(focused as Button).pressed.emit()
	return true


## A solo Quick Race's results screen keeps the pause menu's pad contract: A
## accepts the focused flow button and the D-pad moves focus, so the next
## course launch works in one confirm. Other modes' results input is unchanged
## (career, Time Attack, Arcade Rush and local races keep their own contracts).
func _results_pad_accept_open() -> bool:
	return not paused and _active_event != null and _active_event.mode == "quick_race" \
		and flow.snapshot()["state"] == Flow.State.RESULTS


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT or what == NOTIFICATION_WM_WINDOW_FOCUS_OUT:
		if _local_controls != null and _initialized and flow.snapshot()["state"] == Flow.State.RACING:
			_local_controls.focus_lost()
			_apply_local_pause()
		else:
			_pause_for_interruption()
		set_audio_focused(false)
	elif what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_WM_WINDOW_FOCUS_IN:
		if _local_controls != null:
			_local_controls.focus_gained()
		set_audio_focused(true)


func _exit_tree() -> void:
	_teardown_cosmetic_damage()
	if simulation != null and simulation.jolt_backend != null:
		simulation.jolt_backend.shutdown()
		simulation.jolt_backend = null
	if Input.joy_connection_changed.is_connected(_on_joy_connection_changed):
		Input.joy_connection_changed.disconnect(_on_joy_connection_changed)
	_teardown_audio()
	if _local_view == null and is_instance_valid(camera_rig):
		camera_rig.clear_target()
		# The rig is parented to the viewport, so scene teardown cannot
		# synchronously remove it while the tree is changing. Queue its own
		# free and let Godot detach it safely at the end of the frame.
		camera_rig.queue_free()
		camera_rig = null


func _clear_held_input() -> void:
	_held = DriverCommand.create()
	_keyboard_slot.clear_lifecycle_state()
	_solo_reset_gate.clear_lifecycle_state()
	_solo_reset_sample = DriverCommand.create()
	_controller_buttons.clear()
	_controller_last_error = ""
	for action in ["race_left", "race_right", "race_throttle", "race_brake", "race_handbrake", "race_reset", "race_rear_view"]:
		Input.action_release(action)
	if _local_view == null and is_instance_valid(camera_rig):
		camera_rig.hold_rear(false)


func toggle_pause() -> void:
	# The abandon confirm owns the pause while it is open.
	if flow.snapshot()["state"] != Flow.State.RACING or _confirm_open:
		return
	if _local_controls != null:
		if _local_controls.pending_replacement_slot() != -1:
			_local_notice = "Finish or cancel controller replacement before resuming."
			_update_status()
			return
		if _cup_ended_without_scoring:
			return
		var decision := _local_controls.request_resume() if paused else _local_controls.request_pause()
		_local_notice = "" if bool(decision.get("ok", false)) else str(decision.get("error", "Cannot resume"))
		_apply_local_pause()
		return
	paused = not paused
	_clear_held_input()
	_sync_audio_state()
	_update_status()
	# The pause menu takes focus; resuming drops it so Space stays a handbrake.
	_rebuild_buttons(ButtonSet.RACING)


## Focus loss and a controller disconnect pause a live race. Resuming is always
## an explicit player action (Escape/Start or the Pause button), never automatic.
func _pause_for_interruption() -> void:
	if not _initialized or flow == null:
		return
	_clear_held_input()
	_resume_on_confirm_cancel = false
	if paused or flow.snapshot()["state"] != Flow.State.RACING:
		return
	paused = true
	_sync_audio_state()
	_update_status()
	if not _confirm_open:
		_rebuild_buttons(ButtonSet.RACING)


func _apply_local_pause() -> void:
	paused = _local_controls.lifecycle().is_paused()
	if not paused:
		_clear_cup_withdrawal_confirmation()
		_clear_device_replacement_confirmation()
	if paused:
		for slot: int in _participant_for_slot:
			_local_camera(slot).hold_rear(false)
	_sync_audio_state()
	_update_status()
	if flow != null and flow.snapshot()["state"] == Flow.State.RACING:
		_rebuild_buttons(ButtonSet.RACING)


func _pause_for_local_input_error(sampled: Dictionary) -> void:
	_local_notice = str(sampled.get("message", "Local input unavailable"))
	if not _local_controls.lifecycle().is_paused():
		_local_controls.request_pause()
	_apply_local_pause()


func _handle_local_joy_connection(device: int, connected: bool) -> void:
	for slot in _local_controls.configured_slots():
		var owner := _local_controls.device_for_slot(slot)
		if owner == null or owner.kind != PlayerRoster.Device.DeviceKind.GAMEPAD or owner.index != device:
			continue
		if connected:
			if Input.get_joy_guid(device) != owner.guid:
				return
			var reconnected := _local_controls.device_reconnected(slot)
			if bool(reconnected["ok"]):
				if _replace_confirm_slot == slot:
					_clear_device_replacement_confirmation()
				_local_notice = "P%d reconnected. Resume to continue." % (slot + 1)
		else:
			var disconnected := _local_controls.device_disconnected(slot)
			if bool(disconnected["ok"]):
				_resume_on_confirm_cancel = false
				_local_notice = "P%d disconnected. Reconnect the controller to resume." % (slot + 1)
		_apply_local_pause()
		return


func _handle_local_menu_input(event: InputEvent) -> void:
	if not _initialized:
		return
	if _cup_session != null and paused and event is InputEventJoypadButton \
			and event.pressed and event.button_index == JOY_BUTTON_A and not _confirm_open:
		var focused := get_viewport().gui_get_focus_owner()
		if focused != null and focused.has_meta(&"cup_withdrawal_slot"):
			for slot: int in _local_controls.lifecycle().active_human_slots():
				var device := _local_controls.device_for_slot(slot)
				if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD and event.device == device.index \
						and Input.get_joy_guid(event.device) == device.guid:
					_request_cup_withdrawal(int(focused.get_meta(&"cup_withdrawal_slot")), slot)
					break
			get_viewport().set_input_as_handled()
			return
	var host := _local_controls.roster().host_slot()
	var owner := _local_controls.device_for_slot(host)
	if owner == null:
		return
	# The host's menu keys are its own seat's pause and reset bindings
	# (defaults Escape / Start and R / Y). Any seat pauses through the router;
	# only the host resumes, races again or leaves.
	var preset := _local_controls.router().preset_for(owner)
	if preset == null:
		return
	var results: bool = flow.snapshot()["state"] == Flow.State.RESULTS
	if event is InputEventKey and owner.kind == PlayerRoster.Device.DeviceKind.KEYBOARD:
		if not event.pressed or event.echo:
			return
		var code: int = event.physical_keycode if event.physical_keycode != KEY_NONE else event.keycode
		if preset.is_bound("pause", code):
			if _confirm_open:
				_cancel_abandon_confirm()
			elif results or _cup_ended_without_scoring:
				request_menu()
			else:
				toggle_pause()
		elif preset.is_bound("reset", code) and results:
			# A fresh press only, as for a solo race.
			rematch()
		else:
			return
	elif event is InputEventJoypadButton and owner.kind == PlayerRoster.Device.DeviceKind.GAMEPAD \
			and event.device == owner.index and Input.get_joy_guid(event.device) == owner.guid:
		if _confirm_open:
			_confirm_pad_input(event)
			return
		if paused and event.button_index == JOY_BUTTON_A and _pause_menu_pad_accept(event):
			return
		if not event.pressed:
			return
		if event.button_index == JOY_BUTTON_BACK:
			request_menu()
		elif preset.is_bound("pause", event.button_index) and paused:
			toggle_pause()
		elif preset.is_bound("reset", event.button_index) and results:
			rematch()
		else:
			return
	else:
		return
	get_viewport().set_input_as_handled()


func _handle_device_replacement_input(event: InputEventJoypadButton) -> bool:
	if not paused or _confirm_open or not Input.get_connected_joypads().has(event.device):
		return false
	if event.pressed and event.button_index == JOY_BUTTON_B and _local_controls.pending_replacement_slot() != -1:
		_on_button("cancel_device_replacement")
		return true
	if event.button_index != JOY_BUTTON_A:
		return false
	var candidate := PlayerRoster.Device.gamepad(event.device, Input.get_joy_guid(event.device), Input.get_joy_name(event.device))
	if _local_controls.can_offer_replacement(candidate):
		var paired := _local_controls.offer_replacement_button(candidate, event.button_index, event.pressed)
		if bool(paired.get("ok", false)) and paired.get("decision") == "replace_device":
			_clear_held_input()
			_clear_device_replacement_confirmation()
			_local_notice = "P%d controller replaced. Choose Resume to continue." % (int(paired["slot"]) + 1)
			_apply_local_pause()
		elif not bool(paired.get("ok", false)):
			_local_notice = str(paired.get("message", "Replacement refused"))
			_update_status()
		return true
	var focused := get_viewport().gui_get_focus_owner()
	if not event.pressed or focused == null or not focused.has_meta(&"replacement_slot"):
		return false
	var actor := _local_controls.roster().slot_index_for_device(candidate)
	if actor >= 0 and _local_controls.device_for_slot(actor).matches(candidate):
		_request_device_replacement(int(focused.get_meta(&"replacement_slot")), actor)
	return true


func _on_joy_connection_changed(device: int, connected: bool) -> void:
	if _local_controls != null:
		_handle_local_joy_connection(device, connected)
		return
	if device != CONTROLLER_DEVICE:
		return
	_controller_disconnected = not connected
	if connected:
		# A reconnect never resumes; it only drops anything held before it.
		_clear_held_input()
		return
	_pause_for_interruption()


func set_lab_driver(enabled: bool) -> void:
	lab_driver_enabled = enabled
	_clear_held_input()


func rematch() -> bool:
	if flow.snapshot()["state"] != Flow.State.RESULTS:
		return false
	if _cup_session != null:
		return false
	if _career_round_done():
		# A committed round is never re-driven; the next round is chosen in the cup menu.
		return false
	# Keyboard, gamepad and button replays all arrive here.
	if _blocks_profile_events():
		_local_notice = PENDING_EVENT_REFUSAL
		_update_status()
		return false
	_begin_attempt()
	return last_step_error.is_empty()


## Only resolved solo Quick Races can continue through the course catalog.
func _next_course_entry() -> Dictionary:
	if local_config != null or _cup_session != null or _active_event == null \
			or _active_event.mode != "quick_race" or _next_race_pending \
			or _menu_transition_pending or _blocks_profile_events():
		return {}
	for index in _course_entries.size():
		if _course_entries[index]["course_id"] == _active_event.course_id:
			return _course_entries[(index + 1) % _course_entries.size()]
	return {}


## A fresh scene uses the current profile session and event options. The
## previous scene remains responsible for publishing its own result.
func _start_next_course_race() -> void:
	if not is_inside_tree() or flow.snapshot()["state"] != Flow.State.RESULTS:
		return
	var entry := _next_course_entry()
	if entry.is_empty():
		return
	_next_race_pending = true
	var options := _active_event.to_dictionary()
	options.erase("schema")
	options["course_id"] = entry["course_id"]
	options["reference_event_seconds"] = 0.0
	var checked := EventConfig.from_dictionary(options)
	if not checked["ok"]:
		_refuse_next_course(str(checked["error"]))
		return
	var configuration: EventConfig.Config = checked["config"]
	var reference := EventConfig.apply_reference_duration(configuration)
	if not bool(reference["ok"]):
		push_warning("%s on %s keeps the 600 s safety cap floor: %s (%s)" % [
			configuration.mode, configuration.course_id, reference["message"], reference["code"]])
	var packed := load(RACE_SCENE_PATH) as PackedScene
	if packed == null:
		_refuse_next_course("next race scene missing: " + RACE_SCENE_PATH)
		return
	var world := packed.instantiate() as RaceWorld
	if world == null:
		_refuse_next_course("next race scene is not a RaceWorld: " + RACE_SCENE_PATH)
		return
	world.event_config = configuration
	world.backend_mode = backend_mode
	world.cosmetic_damage_development_enabled = cosmetic_damage_development_enabled
	world.cosmetic_terrain_aware_enabled = cosmetic_terrain_aware_enabled
	if _solo_profile_persistence == Flow.ProfilePersistence.MEMORY_ONLY:
		if not world.bind_guest_profile():
			world.free()
			_refuse_next_course("could not start a Guest race")
			return
	elif _solo_profile_session != null:
		world.bind_solo_profile(_solo_profile_session, _solo_profile)
	var changed := get_tree().change_scene_to_node(world)
	if changed != OK:
		world.free()
		_refuse_next_course("next race scene change failed: " + error_string(changed))
		return
	Presentation.selected_course_id = configuration.course_id


func _refuse_next_course(reason: String) -> void:
	_next_race_pending = false
	last_step_error = reason
	_local_notice = "Could not start the next race. Try again or return to the menu."
	_update_status()
	push_error(last_step_error)


## Player-facing menu request (Back, the menu button, or Escape on the results
## screen). A live race asks for confirmation first and a repeated request
## keeps racing; results return immediately. return_to_menu() stays the
## confirmed, programmatic transition.
func request_menu() -> void:
	if _cup_ended_without_scoring:
		return_to_menu()
		return
	var state: int = flow.snapshot()["state"]
	if state == Flow.State.RESULTS:
		return_to_menu()
	elif state == Flow.State.RACING and not _menu_transition_pending:
		if _confirm_open:
			_cancel_abandon_confirm()
		else:
			_open_abandon_confirm()


func _open_abandon_confirm() -> void:
	_resume_on_confirm_cancel = not paused
	if _local_controls != null and not paused:
		_local_controls.request_pause()
	paused = true
	_confirm_open = true
	_clear_held_input()
	# The safe choice names where it goes: racing, when Back opened the confirm
	# over a live race, or the pause menu it was opened from.
	var keep := "Keep Racing" if _resume_on_confirm_cancel else "Back to Pause Menu"
	_confirm_keep.set_meta(&"hint", [keep, "leave"])
	_confirm_keep.text = keep + _hint("leave")
	_confirm.visible = true
	_confirm_keep.grab_focus()
	_sync_audio_state()
	_update_status()


func _cancel_abandon_confirm() -> void:
	if not _confirm_open:
		return
	var resume := _resume_on_confirm_cancel
	_hide_abandon_confirm()
	if _local_controls != null:
		if resume:
			_local_controls.request_resume()
		_apply_local_pause()
		return
	paused = not resume
	_clear_held_input()
	_sync_audio_state()
	_update_status()
	# Back to the pause menu's focus, or none when racing resumes.
	_rebuild_buttons(ButtonSet.RACING)


## The project's ui_accept has no joypad binding, so the pad's A accepts the
## focused confirm choice here (D-pad focus moves through ui_up/ui_down). Back
## keeps racing. No pad button is recorded as held while the modal is open.
func _confirm_pad_input(event: InputEventJoypadButton) -> void:
	get_viewport().set_input_as_handled()
	if not event.pressed:
		return
	if event.button_index == ControllerMap.JOY_BUTTON_A:
		if get_viewport().gui_get_focus_owner() == _confirm_abandon_button:
			_confirm_abandon()
		else:
			_cancel_abandon_confirm()
	elif ControllerMap.action_for_button(event.button_index) == ControllerMap.ACTION_MENU:
		request_menu()


func _confirm_abandon() -> void:
	if not _confirm_open:
		return
	_hide_abandon_confirm()
	return_to_menu()


func _hide_abandon_confirm() -> void:
	_confirm_open = false
	_resume_on_confirm_cancel = false
	if _confirm == null:
		return
	if _confirm_keep.has_focus():
		_confirm_keep.release_focus()
	_confirm.visible = false


func return_to_menu() -> bool:
	var decision: Dictionary = {}
	if flow.snapshot()["state"] == Flow.State.RACING:
		decision = flow.apply_event(Flow.Event.ABANDON)
	elif flow.snapshot()["state"] == Flow.State.RESULTS:
		decision = flow.apply_event(Flow.Event.RETURN_TO_MENU)
	else:
		return false
	if not bool(decision.get("ok", false)):
		last_step_error = "menu transition refused: " + str(decision.get("error", ""))
		return false
	paused = true
	if _local_controls != null and _local_controls.lifecycle().is_attempt_live():
		_local_controls.cancel_device_replacement()
		_clear_device_replacement_confirmation()
		_local_controls.lifecycle().retire_attempt("abandoned")
	_hide_abandon_confirm()
	_clear_held_input()
	_sync_audio_state()
	_teardown_audio()
	if _cup_ended_without_scoring:
		LocalLobbyScreen.reset_cup()
		_transition_local_cup(MAIN_MENU_SCENE)
		return true
	if _cup_session != null:
		LocalLobbyScreen.active_cup = _cup_session
		LocalLobbyScreen.cup_controls = _local_controls
		LocalLobbyScreen.cup_config = local_config
		var pending_round := _cup_session.event()
		if pending_round["ok"]:
			LocalLobbyScreen.cup_event = pending_round["event"]
		var target := MAIN_MENU_SCENE if local_cup_context.get("result", {}).is_empty() else LOCAL_LOBBY_PATH
		_transition_local_cup(target)
		return true
	_status.text = "MAIN MENU\nRace closed"
	# Keep the terminal GameFlow state observable for this call and for labs,
	# then perform the real scene change on the next deferred idle.
	if not _menu_transition_pending:
		_menu_transition_pending = true
		call_deferred("_transition_to_menu")
	return flow.snapshot()["state"] == Flow.State.MENU


func _transition_local_cup(path: String) -> void:
	var error := get_tree().change_scene_to_file(path)
	if error != OK:
		last_step_error = "local cup scene change failed: " + error_string(error)
		push_error(last_step_error)


func _transition_to_menu() -> void:
	var error := get_tree().change_scene_to_file(MAIN_MENU_SCENE)
	if error != OK:
		last_step_error = "menu scene change failed: " + error_string(error)
		push_error(last_step_error)


func _clear_cup_withdrawal_confirmation() -> void:
	_withdraw_confirm_slot = -1
	_withdraw_confirm_actor = -1


func _can_present_cup_withdrawal(slot: int) -> bool:
	var lifecycle := _local_controls.lifecycle()
	return _participant_for_slot.has(slot) and not lifecycle.is_slot_retired(slot) \
		and not lifecycle.is_slot_ai(slot) and simulation.state.participant(_participant_for_slot[slot]).status \
		== Simulation.RaceState.ParticipantStatus.ACTIVE


func _can_present_device_replacement(slot: int) -> bool:
	var lifecycle := _local_controls.lifecycle()
	return _participant_for_slot.has(slot) and lifecycle.is_slot_unavailable(slot) \
		and not lifecycle.is_slot_retired(slot) and not lifecycle.is_slot_ai(slot)


func _request_device_replacement(slot: int, actor_slot: int) -> void:
	if _local_controls == null or not paused or _local_controls.pending_replacement_slot() != -1 \
			or not _can_present_device_replacement(slot):
		return
	var lifecycle := _local_controls.lifecycle()
	var active := lifecycle.active_human_slots()
	if active.is_empty():
		# The pause menu can recover an all-pad race with no connected driver.
		if actor_slot != -1:
			return
	else:
		var authorizer: int = lifecycle.host_slot() if active.has(lifecycle.host_slot()) else active[0]
		if actor_slot != authorizer:
			_local_notice = "P%d can authorize a replacement." % (authorizer + 1)
			_update_status()
			return
	if _replace_confirm_slot != slot or _replace_confirm_actor != actor_slot:
		_replace_confirm_slot = slot
		_replace_confirm_actor = actor_slot
		_local_notice = "Confirm controller replacement for disconnected P%d." % (slot + 1)
		_rebuild_buttons(ButtonSet.RACING)
		_update_status()
		return
	var selected := _local_controls.begin_device_replacement(slot)
	_local_notice = str(selected.get("message", "Replacement refused"))
	_clear_device_replacement_confirmation()
	_apply_local_pause()


func _clear_device_replacement_confirmation() -> void:
	_replace_confirm_slot = -1
	_replace_confirm_actor = -1


func _request_cup_withdrawal(slot: int, actor_slot: int) -> void:
	if _cup_session == null or not paused or flow.snapshot()["state"] != Flow.State.RACING \
			or simulation.state.phase != Simulation.RaceState.Phase.RUNNING or not _can_present_cup_withdrawal(slot):
		return
	var lifecycle := _local_controls.lifecycle()
	if not lifecycle.is_attempt_live() or not lifecycle.active_human_slots().has(actor_slot):
		return
	var allowed_slot := lifecycle.host_slot() if lifecycle.is_slot_unavailable(slot) else slot
	if actor_slot != allowed_slot:
		_local_notice = "P%d owns this withdrawal choice." % (allowed_slot + 1)
		_update_status()
		return
	if _withdraw_confirm_slot != slot or _withdraw_confirm_actor != actor_slot:
		_withdraw_confirm_slot = slot
		_withdraw_confirm_actor = actor_slot
		_local_notice = "Confirm P%d withdrawal. This round scores DNF. The slot becomes AI next round." % (slot + 1)
		_rebuild_buttons(ButtonSet.RACING)
		_update_status()
		return
	_clear_cup_withdrawal_confirmation()
	var queued := _cup_session.withdraw(slot)
	if not queued["ok"]:
		_pause_for_local_input_error({"message": queued["error"]})
		return
	var retired := lifecycle.retire_slot(slot, "local_cup_withdrawal")
	if not retired["ok"]:
		last_step_error = "Local Cup could not retire the confirmed slot: " + str(retired["error"])
		_pause_for_local_input_error({"message": last_step_error})
		return
	var withdrawn := simulation.state.withdraw(str(retired["participant_id"]))
	if not withdrawn["ok"]:
		last_step_error = "Local Cup could not classify the withdrawal: " + str(withdrawn["error"])
		_pause_for_local_input_error({"message": last_step_error})
		return
	if not _cup_session.has_non_withdrawn_human():
		var ended := _cup_session.end_without_scoring()
		if ended["ok"]:
			_cup_ended_without_scoring = true
			lifecycle.retire_attempt("last_human_withdrew")
			local_cup_context["result"] = ended
			_results.text = "LOCAL CUP ENDED\nNo points this round. Previous rounds are preserved."
			_results.visible = true
			_rebuild_buttons(ButtonSet.RESULTS)
			_sync_audio_state()
			_update_status()
			return
	_local_notice = "P%d withdrew. DNF this round and AI next round." % (slot + 1)
	_apply_local_pause()


func _on_button(action: String) -> void:
	if _local_controls != null and action.begins_with("replace_device_"):
		var slot := action.trim_prefix("replace_device_").to_int()
		var active := _local_controls.lifecycle().active_human_slots()
		var actor := -1 if active.is_empty() else _local_controls.roster().slot_index_for_device(PlayerRoster.Device.keyboard())
		_request_device_replacement(slot, actor)
		return
	if _local_controls != null and paused and action == "cancel_device_replacement" \
			and _local_controls.pending_replacement_slot() != -1:
		_local_controls.cancel_device_replacement()
		_clear_device_replacement_confirmation()
		_local_notice = "Controller replacement cancelled. The seat remains disconnected."
		_apply_local_pause()
		return
	if action.begins_with("withdraw_cup_"):
		var keyboard_slot := _local_controls.roster().slot_index_for_device(PlayerRoster.Device.keyboard())
		_request_cup_withdrawal(action.get_slice("_", 3).to_int(), keyboard_slot)
		return
	match action:
		"pause": toggle_pause()
		"menu": request_menu()
		"rematch": rematch()
		"next_race": _start_next_course_race()
		"retry_save": _retry_pending_save()
		"export_result": _export_pending_result()
		"restart_time_attack": _restart_time_attack()
		"restart_arcade_rush": _restart_arcade_rush()
		"restart_practice": _restart_practice()
		"reset_car": _reset_car_from_menu()
		"skip_tutorial": _skip_tutorial()
		"toggle_ghost": _toggle_ghost()
		"confirm_keep": _cancel_abandon_confirm()
		"confirm_abandon": _confirm_abandon()


func _flow_button_texts() -> Array[String]:
	var texts: Array[String] = []
	if _buttons == null:
		return texts
	for child in _buttons.get_children():
		if child is Button and not child.is_queued_for_deletion():
			texts.append((child as Button).text)
	return texts


## Machine-checkable ownership and boundary report for the focused lab.
func ownership_report() -> Dictionary:
	var course_instances := 0
	for node in [self] + find_children("*", "Node3D", true, false):
		if bool(node.get_meta(COURSE_INSTANCE_META, false)):
			course_instances += 1
	var camera_nodes: Array[Node] = []
	for node in find_children("*", "Camera3D", true, false):
		camera_nodes.append(node)
	if get_viewport() != null:
		for node in get_viewport().find_children("*", "Camera3D", true, false):
			if not camera_nodes.has(node):
				camera_nodes.append(node)
	var cameras := camera_nodes.size()
	var current := 0
	for node in camera_nodes:
		if (node as Camera3D).current:
			current += 1
	var bodies := find_children("*", "CollisionObject3D", true, false).size()
	var human := _car_nodes.get(HUMAN_ID) as MeshInstance3D
	var human_dimensions: Dictionary = human.get_meta(&"visual_dimensions", {}) if human != null else {}
	var participants: Array = []
	if simulation != null:
		for id in simulation.cars:
			participants.append({"participant_id": id, "car_id": _recipe_for_id.get(id, ""), "is_human": _slot_for_participant.has(id), "personality": simulation.cars[id].personality_name, "grid_slot": simulation.state.participant(id).grid_slot})
	var mix_players := find_children("Voice*", "AudioStreamPlayer", true, false).size()
	return {
		"initialized": _initialized, "course_instances": course_instances,
		"course_description_name": str(course_root.get_meta(COURSE_DESCRIPTION_META, "")) if course_root != null else "",
		"course_display_name": _course_display_name,
		"course_source_sha256": _course_source_sha256,
		"course_id": str(course_root.get_meta(&"race_world_course_id", "")) if course_root != null else "",
		"course_revision": str(course_root.get_meta(&"race_world_course_revision", "")) if course_root != null else "",
		"course_scene_digest": _course_scene_digest,
		"simulations": 1 if is_instance_valid(simulation) else 0,
		"cars": _car_nodes.size(), "unique_ids": _car_nodes.keys().size(),
		"cameras": cameras, "current_cameras": current, "physics_objects": bodies,
		"attempt_id": attempt_id, "flow_state": flow.snapshot()["state_name"] if flow != null else "missing",
		"paused": paused, "ticks_advanced": _ticks_advanced, "frame_updates": _frame_updates,
		"menu_transition_pending": _menu_transition_pending, "last_step_error": last_step_error,
		"abandon_confirm_open": _confirm_open, "flow_buttons": _flow_button_texts(),
		"human_car_id": str(_human_car.get("car_id", "")),
		"human_display_name": str(_human_car.get("display_name", "")),
		"human_source_sha256": str(_human_car.get("file_sha256", "")),
		"human_visual_kind": str(human.get_meta(&"visual_kind", "")) if human != null else "",
		"human_visual_dimensions": human_dimensions,
		"human_graybox_label": str(human.get_meta(&"graybox_label", "")) if human != null else "",
		"human_tuning_source": str(_human_car.get("source_path", "")),
		"participants": participants, "hud_present": speed_hud != null,
		"event_config": _active_event.to_dictionary() if _active_event != null else {},
		"career_context": career_context.duplicate(true), "career_result": _career_last.duplicate(true),
		"result_save_pending": _owns_pending_result(),
		"results_text": _results.text if _results != null else "",
		"course_look_palette_id": str(course_root.get_meta(&"course_look_palette_id", "")) if course_root != null else "",
		"deadline": simulation.deadline_status() if simulation != null else {},
		"setup_error": setup_error,
		"audio": {
			"setup": _audio_director != null and _audio_director.is_setup_complete() and _audio_mix != null and _audio_mix.is_setup_complete(),
			"torn_down": _audio_director == null and _audio_mix == null and _music_player == null,
			"mix_players": mix_players, "music_players": 1 if _music_player != null else 0,
			"car_ids": _audio_ids.duplicate(), "stable_ids": _audio_ids.size() == Director.MAX_CARS,
			"voice_budget": _audio_director.get_voice_budget() if _audio_director != null else 0,
			"active_voices": _audio_director.get_active_voice_count() if _audio_director != null else 0,
			"total_headroom": _audio_director.get_total_voice_headroom() if _audio_director != null else 0,
			"reserved_streams": _audio_director.get_reserved_stream_count() if _audio_director != null else 0,
			"live_streams": _audio_director.get_live_stream_count() if _audio_director != null else 0,
			"revision": _audio_director.get_revision() if _audio_director != null else 0,
			"accepted_updates": _audio_revisions,
			"focused": _audio_focused, "mix_paused": _audio_mix != null and _audio_mix.get_director().is_paused(),
			"mix_muted": _audio_mix != null and _audio_mix.get_director().is_muted(),
			"music_paused": _music_player != null and _music_player.stream_paused,
			"music_loop_mode": _music_player.stream.loop_mode if _music_player != null and _music_player.stream is AudioStreamWAV else -1,
			"engine_voices": _audio_mix.get_engine_voice_report() if _audio_mix != null else [],
			"error": _audio_error,
		},
	}
