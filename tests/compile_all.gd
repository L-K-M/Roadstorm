extends Node
## Loads every script under res://src and res://tests and fails on any that
## does not compile. Catches parse errors in code paths no test exercises.


func run(_args: PackedStringArray) -> int:
	var failures := 0
	for dir in ["res://src", "res://tests"]:
		for path in _scripts(dir):
			var s: Resource = load(path)
			if s == null or (s is GDScript and not (s as GDScript).can_instantiate()):
				printerr("does not compile: %s" % path)
				failures += 1
	return failures


func _scripts(dir: String) -> PackedStringArray:
	var out := PackedStringArray()
	var d := DirAccess.open(dir)
	if d == null:
		return out
	for f in d.get_files():
		if f.ends_with(".gd"):
			out.push_back(dir.path_join(f))
	for sub in d.get_directories():
		out.append_array(_scripts(dir.path_join(sub)))
	return out
