extends SceneTree
## The scene replay exits with a diagnostic when the race makes no progress.

class StalledLab extends RaceWorldBudgetLab:
	func _advance_one_tick() -> void:
		pass


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var lab := StalledLab.new()
	lab.tree = self
	lab.race = RaceWorld.new()
	lab.race.simulation = RaceSimulation.new()
	lab.race.simulation.state = RaceState.new()
	lab.scene_tick = 1
	await lab._run_scene()
	var passed := lab.error.begins_with("race stalled during scene replay at tick 0")
	lab.race.free()
	print("FOUR_VIEW_SCENE_STALL_TEST ", JSON.stringify({"pass": passed, "diagnostic": lab.error}))
	quit(0 if passed else 1)
