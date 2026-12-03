extends SceneTree

const ConfigScript := preload("res://src/presentation/local_race_config.gd")


## Intentional negative control: a guest course change must not reach config.
func new_model(courses: Array, cars: Array, profile: Dictionary = {}):
	var candidate: Dictionary = ProfileSchemaV2.seal(profile if not profile.is_empty() else ProfileSchemaV2.default_profile()).profile
	var model := LocalLobbyScreen.new()
	return model if model.initialize_model(candidate, courses, cars) else null

func _initialize() -> void:
	var courses: Array = CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]
	var cars: Array = CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]
	var lobby = new_model(courses, cars)
	var host := PlayerRoster.Device.gamepad(0, "host", "Host")
	var guest := PlayerRoster.Device.gamepad(1, "guest", "Guest")
	lobby.attach_device(host)
	lobby.attach_device(guest)
	for device in [host, guest]:
		var frame := InputRouter.neutral_frame()
		frame["buttons"] = 1 << JOY_BUTTON_A
		lobby.poll(1.0 / 60.0, {device.id(): frame})
	lobby.set_ready(0, true)
	lobby.set_ready(1, true)
	var result: Dictionary = lobby.select_course(1, "course.metro_sunset")
	lobby.free()
	if result["ok"]:
		print("INTENTIONAL FAILURE: guest course mutation was accepted")
		quit(0)
		return
	push_error("INTENTIONAL FAILURE: expected guest course acceptance, but host guard refused it")
	quit(3)
