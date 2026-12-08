extends RefCounted
## Paces a lab that advances RaceWorld ticks in a loop: once MAX_TICKS_PER_FRAME
## ticks have advanced since the last engine frame, after_tick() waits for the
## next one. It also records the most ticks that advanced between two frames,
## so the lab can check that its loops stayed paced.
##
## Ticks are read from the watched RaceWorld, not from after_tick() calls, so a
## loop that skips the pacer still shows up. The count is the world's
## presentation updates (one per committed tick, plus one per frame and any the
## lab requests), which never resets on a rematch; a world leaving the tree is
## sampled first, so a race followed by a scene change is still counted.
##
## Why: every volume_db write on a playing AudioStreamPlayer leaves one record
## in the AudioServer's bus-details graveyard, and the engine empties that
## graveyard once per frame with a linear search for each record
## (AudioServer::_cleanup_lists() and SafeList::find() in Godot 4.7.2). The two
## frames after a burst of n writes therefore cost time quadratic in n.
## RaceWorld writes up to 17 player volumes per tick, so a whole race advanced
## inside one frame left about 50,000 records and two frames of 4 s each on
## macOS and up to a minute in a Linux container. Before fe74ced limited the
## writes to changed values, about 200,000 records outlasted the hosted lab
## timeouts (docs/evidence/hosted-hang-20261207.md). The game advances one tick
## per physics step, a few per frame at most, so it never builds that backlog;
## only labs that run a race inside one frame do.

## Thirty ticks (half a second of race time) leave at most about 510 records per
## frame; in the evidence's engine probe no frame at that rate took 10 ms.
const MAX_TICKS_PER_FRAME := 30
## Bound for a lab's own check of max_ticks_between_frames(). A lab may advance a
## few single ticks outside its paced loops before the next frame; an unpaced
## race loop advances thousands.
const CHECK_LIMIT := 2 * MAX_TICKS_PER_FRAME

var _tree: SceneTree
var _world: RaceWorld
var _frame_start := 0
var _max_between_frames := 0


func _init(p_tree: SceneTree) -> void:
	_tree = p_tree
	p_tree.process_frame.connect(_on_process_frame)


## Counts the ticks of p_world from now on, replacing any earlier world.
func watch(p_world: RaceWorld) -> void:
	_sample()
	_world = p_world
	_frame_start = _count()
	if not p_world.tree_exiting.is_connected(_sample):
		p_world.tree_exiting.connect(_sample)


## Call after every tick the lab advances. The frame it waits for must not
## advance the race by itself, so the watched world's _physics_process is held
## off for that frame and restored afterwards: the lab advances exactly the
## ticks it would without pacing.
func after_tick() -> void:
	if _count() - _frame_start < MAX_TICKS_PER_FRAME:
		return
	var world := _world
	var physics := world.is_physics_processing()
	world.set_physics_process(false)
	await _tree.process_frame
	if is_instance_valid(world):
		world.set_physics_process(physics)


## The most ticks that advanced between two engine frames so far, including
## the current frame.
func max_ticks_between_frames() -> int:
	_sample()
	return _max_between_frames


func _count() -> int:
	return _world._frame_updates if is_instance_valid(_world) else _frame_start


func _sample() -> void:
	_max_between_frames = maxi(_max_between_frames, _count() - _frame_start)


func _on_process_frame() -> void:
	_sample()
	_frame_start = _count()
