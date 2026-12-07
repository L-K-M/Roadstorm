extends SceneTree
## ci-timeout: 120
## The local lobby ticks its router once per poll, and the router keeps no
## refused join request. A poll adopts the supplied frames and ticks the
## router exactly once with its dt. A second, zero-dt tick used to follow a
## full-dt tick of the previous frames, which doubled the router's tick count
## and discarded the events the first tick had drained (such as "joined").
## Join requests are per-press notifications: a refused request (roster full)
## is not kept after its decision or past the next tick.
## Run with: godot --headless --path <checkout> --script tests/input/test_lobby_single_tick.gd
##
## Only APIs that exist on a47e0ed are used, so the unmodified tree fails on
## behaviour rather than on a parse error.

const DT := 1.0 / 60.0
const REFUSED_PRESSES := 6

var checks := 0
var failures: Array[String] = []
var courses: Array = []
var cars: Array = []


func _initialize() -> void:
	courses = CourseCatalog.load_catalog(FileAccess.get_file_as_string("res://content/courses/catalog.json"), "res://")["entries"]
	cars = CarCatalog.load_catalog(FileAccess.get_file_as_string("res://content/cars/catalog.json"), "res://")["entries"]
	_single_tick_per_poll()
	_refused_join_requests_are_not_kept()
	print("LOBBY_SINGLE_TICK_TEST ", JSON.stringify({"checks": checks, "failures": failures}))
	quit(0 if failures.is_empty() else 1)


func check(condition: bool, label: String) -> void:
	checks += 1
	if not condition:
		failures.append(label)
		printerr("FAIL: ", label)


func frame(buttons := 0, keys: Array = []) -> Dictionary:
	var value := InputRouter.neutral_frame()
	value["buttons"] = buttons
	value["keys"] = keys
	return value


func lobby() -> LocalLobbyScreen:
	var model := LocalLobbyScreen.new()
	check(model.initialize_model({}, courses, cars), "lobby model initializes")
	return model


func join(model: LocalLobbyScreen, device: PlayerRoster.Device) -> void:
	var press := frame(1 << JOY_BUTTON_A) if device.kind == PlayerRoster.Device.DeviceKind.GAMEPAD else frame(0, [KEY_ENTER])
	model.poll(DT, {device.id(): press})
	model.poll(DT, {device.id(): frame()})


func kinds(events: Array) -> Array[String]:
	var names: Array[String] = []
	for event: Dictionary in events:
		names.append(String(event["kind"]))
	return names


func _single_tick_per_poll() -> void:
	var model := lobby()
	var keyboard := PlayerRoster.Device.keyboard()
	check(model.attach_device(keyboard)["ok"], "keyboard attaches")
	var tick_before := int(model.router.telemetry()["tick"])
	var pressed := model.poll(DT, {keyboard.id(): frame(0, [KEY_ENTER])})
	check(int(model.router.telemetry()["tick"]) == tick_before + 1, "one poll with frames is one router tick")
	check(int(pressed["tick"]) == tick_before + 1, "the poll reports that single tick")
	check(kinds(pressed["events"]).has("join_request"), "the poll that presses Enter sees the press")
	check(model.router.roster().slot_index_for_device(keyboard) == 0, "keyboard joins slot 0")

	# The router's "joined" notification is queued after that poll's tick, so
	# the next poll's only tick must deliver it. A second, zero-dt tick used
	# to drain it first and then discard it.
	tick_before = int(model.router.telemetry()["tick"])
	var released := model.poll(DT, {keyboard.id(): frame()})
	check(int(model.router.telemetry()["tick"]) == tick_before + 1, "the next poll is again one router tick")
	check(kinds(released["events"]).has("joined"), "the joined notification reaches the lobby: %s" % [kinds(released["events"])])

	# Seat actions are edges of the adopted frame, seen once in the poll that
	# presses them, and polls without frames tick once too.
	var camera := model.poll(DT, {keyboard.id(): frame(0, [KEY_C])})
	check(kinds(camera["events"]).count("camera") == 1, "a camera press is one edge in its own poll")
	var held := model.poll(DT, {keyboard.id(): frame(0, [KEY_C])})
	check(not kinds(held["events"]).has("camera"), "a held camera key is not a second edge")
	tick_before = int(model.router.telemetry()["tick"])
	model.poll(DT)
	check(int(model.router.telemetry()["tick"]) == tick_before + 1, "one poll without frames is one router tick")
	# The lobby lifecycle has no roster, so no seat is sampled for driving and
	# no input decision is recorded while players choose cars.
	check(model.router.pending_commands().is_empty(), "the lobby produces no driving commands")
	model.free()


func _refused_join_requests_are_not_kept() -> void:
	var model := lobby()
	var devices: Array[PlayerRoster.Device] = [PlayerRoster.Device.keyboard()]
	for index in 4:
		devices.append(PlayerRoster.Device.gamepad(index, "single-tick-guid-%d" % index, "Pad %d" % index))
	for device in devices:
		check(model.attach_device(device)["ok"], "%s attaches" % device.name)
	for index in 4:
		join(model, devices[index])
	check(model.router.roster().player_count() == 4, "four seats fill the roster")

	# A fifth device keeps asking. Every request is refused (roster full).
	var extra := devices[4]
	var refusals := 0
	for _press in REFUSED_PRESSES:
		var pressed := model.poll(DT, {extra.id(): frame(1 << JOY_BUTTON_A)})
		for result: Dictionary in pressed["results"]:
			if not bool(result.get("ok", true)):
				refusals += 1
		check(int(model.router.telemetry()["join_requests"]) == 0, "a refused request is not kept after its decision")
		model.poll(DT, {extra.id(): frame()})
	check(refusals == REFUSED_PRESSES, "each press is refused once: %d" % refusals)
	check(int(model.router.telemetry()["join_requests"]) == 0, "no refused request remains")

	# A request the lobby never decides lasts until the next tick only.
	var router := model.router
	router.set_raw(extra, frame(1 << JOY_BUTTON_A))
	router.tick(DT)
	check(int(router.telemetry()["join_requests"]) <= 1, "one undecided press is one request")
	router.set_raw(extra, frame())
	router.tick(DT)
	check(int(router.telemetry()["join_requests"]) == 0, "an undecided request expires on the next tick")
	model.free()
