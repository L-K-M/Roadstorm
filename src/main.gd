extends Node
## Entry point. Without arguments it opens the title screen. Developer
## modes are selected with user arguments after `--`:
##   --preview=<track_id> [--debug-view=s,size]   fly-through stills (use with --write-movie)
##   --test=<name> [args...]                        run res://tests/<name>.gd and exit with its result
##   --race=<track>[,<car>] [--autopilot] [--karting]  start a race directly (screenshots, playtests)
##   --coast[=<car>] [--autopilot] [--route=LRLR]   start a Coast Run directly
##   --gallery                                      every scenery prop on a grid
##   --cars[=id,id] [--livery=N] [--out=DIR]        contact sheets of the cars, one PNG each
##   --pixels                                       turn on arcade pixels for this run
##   --menu=<main|car|course|coast|options>         open the menus on that page
##   --perf-log                                     print frame rate and draw calls each second, vsync off


func _ready() -> void:
	var args := OS.get_cmdline_user_args()
	if args.has("--perf-log"):
		add_child(load("res://src/dev/perf_log.gd").new())
	if args.has("--pixels"):
		Game.preview_pixels()
	for a in args:
		if a.begins_with("--preview="):
			var p := preload("res://src/dev/track_preview.gd").new()
			p.track_id = a.get_slice("=", 1)
			for b in args:
				if b.begins_with("--debug-view="):
					var v := b.get_slice("=", 1).split(",")
					p.debug_view = Vector3(float(v[0]), float(v[1]), 0.0)
			add_child(p)
			return
		if a == "--gallery":
			add_child(load("res://src/dev/prop_gallery.gd").new())
			return
		if a == "--cars" or a.begins_with("--cars="):
			add_child(load("res://src/dev/car_gallery.gd").new())
			return
		if a.begins_with("--test="):
			_run_test(a.get_slice("=", 1), args)
			return
		if a.begins_with("--race="):
			var parts := a.get_slice("=", 1).split(",")
			Game.session.track = parts[0]
			Game.session.karting = args.has("--karting")
			if parts.size() > 1:
				Game.session.car = parts[1]
			var w := RaceWorld.new()
			w.autopilot = args.has("--autopilot")
			Game.show_node(w)
			return
		if a.begins_with("--menu="):
			preload("res://src/ui/main_menu.gd").start_page = a.get_slice("=", 1)
			Game.show_first("menu")
			return
		if a == "--coast" or a.begins_with("--coast="):
			if a.contains("="):
				Game.session.car = a.get_slice("=", 1)
			Game.session.mode = "coast"
			var cw := CoastRun.new()
			cw.autopilot = args.has("--autopilot")
			for b in args:
				if b.begins_with("--route="):
					cw.autopilot_route = b.get_slice("=", 1)
			Game.show_node(cw)
			return
	Game.show_first("title")


func _run_test(test_name: String, args: PackedStringArray) -> void:
	var path := "res://tests/%s.gd" % test_name
	if not ResourceLoader.exists(path):
		printerr("No such test: %s" % path)
		get_tree().quit(2)
		return
	var script: GDScript = load(path)
	if script == null or not script.can_instantiate():
		printerr("Test %s failed to compile" % test_name)
		get_tree().quit(1)
		return
	var t: Node = script.new()
	add_child(t)
	var result: Variant = await t.run(args)
	var failures := int(result) if typeof(result) == TYPE_INT else 1
	print("%s: %s" % [test_name, "PASS" if failures == 0 else "FAIL (%d)" % failures])
	get_tree().quit(0 if failures == 0 else 1)
