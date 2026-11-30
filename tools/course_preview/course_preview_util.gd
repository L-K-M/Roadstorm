class_name CoursePreviewUtil
extends RefCounted
## Shared deterministic helpers for the bounded course-preview slice.
##
## The preview tooling is pure data generation plus a deterministic software
## rasterizer. It never touches the road pipeline, the scene tree, physics,
## randomness, time or the engine renderer. Every helper here is a pure
## function of its arguments so the same inputs always produce the same
## bytes.

const RESULT_SCHEMA := "roadstorm.course_preview_util.v1"

const JSON_INDENT := "  "
const JSON_INDENT_SIZE := 2


# --- Structured results ------------------------------------------------------


static func refusal(
	p_code: int,
	p_code_name: String,
	p_error: String,
	p_diagnostic: Dictionary
) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": p_code_name,
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
	}


static func acceptance(p_diagnostic: Dictionary = {}) -> Dictionary:
	return {
		"ok": true,
		"code": 0,
		"code_name": "none",
		"error": "",
		"diagnostic": p_diagnostic.duplicate(true),
	}


static func refusal_name(p_codes: Dictionary, p_code: int) -> String:
	if p_codes.has(p_code):
		return str(p_codes[p_code])
	return "unknown_code_%d" % p_code


# --- Numeric validation ------------------------------------------------------


static func is_number(p_value: Variant) -> bool:
	return typeof(p_value) == TYPE_FLOAT or typeof(p_value) == TYPE_INT


static func is_finite_number(p_value: Variant) -> bool:
	if not is_number(p_value):
		return false
	return is_finite(float(p_value))


static func is_finite_vector3(p_vector: Vector3) -> bool:
	return is_finite(p_vector.x) and is_finite(p_vector.y) and is_finite(p_vector.z)


static func is_finite_basis(p_basis: Basis) -> bool:
	return (
		is_finite_vector3(p_basis.x)
		and is_finite_vector3(p_basis.y)
		and is_finite_vector3(p_basis.z)
	)


## Reads a positive finite float option. Returns {"ok":true,"value":float} or
## a structured refusal fragment under `refusal`.
static func ranged_float_option(
	p_options: Dictionary,
	p_key: String,
	p_default: float,
	p_min: float,
	p_max: float,
	p_code: int,
	p_code_name: String
) -> Dictionary:
	if not p_options.has(p_key):
		return {"ok": true, "value": p_default}
	var value: Variant = p_options[p_key]
	if not is_number(value):
		return {
			"ok": false,
			"refusal": refusal(
				p_code,
				p_code_name,
				"option %s must be a number" % p_key,
				{"key": p_key, "received": str(value)}
			),
		}
	var numeric := float(value)
	if not is_finite(numeric) or numeric < p_min or numeric > p_max:
		return {
			"ok": false,
			"refusal": refusal(
				p_code,
				p_code_name,
				"option %s is outside the supported range" % p_key,
				{"key": p_key, "value": numeric, "min": p_min, "max": p_max}
			),
		}
	return {"ok": true, "value": numeric}


## Reads a bounded integer option. Returns {"ok":true,"value":int} or a
## structured refusal fragment under `refusal`.
static func int_option(
	p_options: Dictionary,
	p_key: String,
	p_default: int,
	p_min: int,
	p_max: int,
	p_code: int,
	p_code_name: String
) -> Dictionary:
	if not p_options.has(p_key):
		return {"ok": true, "value": p_default}
	var value: Variant = p_options[p_key]
	if typeof(value) != TYPE_INT:
		return {
			"ok": false,
			"refusal": refusal(
				p_code,
				p_code_name,
				"option %s must be an integer" % p_key,
				{"key": p_key, "received_type": type_string(typeof(value))}
			),
		}
	var numeric := int(value)
	if numeric < p_min or numeric > p_max:
		return {
			"ok": false,
			"refusal": refusal(
				p_code,
				p_code_name,
				"option %s is outside the supported range" % p_key,
				{"key": p_key, "value": numeric, "min": p_min, "max": p_max}
			),
		}
	return {"ok": true, "value": numeric}


static func reject_unknown_options(
	p_options: Dictionary,
	p_known_keys: Array,
	p_code: int,
	p_code_name: String
) -> Dictionary:
	for key in p_options:
		if not p_known_keys.has(str(key)):
			return {
				"ok": false,
				"refusal": refusal(
					p_code,
					p_code_name,
					"unknown option '%s'" % str(key),
					{"key": str(key), "known_keys": p_known_keys.duplicate()}
				),
			}
	return {"ok": true}


# --- JSON and hashing --------------------------------------------------------


static func vector3_to_array(p_vector: Vector3) -> Array:
	return [p_vector.x, p_vector.y, p_vector.z]


static func basis_to_array(p_basis: Basis) -> Array:
	return [
		vector3_to_array(p_basis.x),
		vector3_to_array(p_basis.y),
		vector3_to_array(p_basis.z),
	]


static func color_to_array(p_color: Color) -> Array:
	return [int(round(p_color.r8)), int(round(p_color.g8)), int(round(p_color.b8))]


static func color_from_array(
	p_value: Variant,
	p_default: Color,
	p_label: String
) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY:
		return {
			"ok": false,
			"error": "%s must be an array of three integers" % p_label,
			"received_type": type_string(typeof(p_value)),
		}
	var values: Array = p_value
	if values.size() != 3:
		return {
			"ok": false,
			"error": "%s must have exactly three components" % p_label,
			"size": values.size(),
		}
	var components: Array[int] = []
	for component in values:
		if typeof(component) != TYPE_INT:
			return {
				"ok": false,
				"error": "%s components must be integers" % p_label,
				"received": str(component),
			}
		if int(component) < 0 or int(component) > 255:
			return {
				"ok": false,
				"error": "%s components must be in 0..255" % p_label,
				"received": int(component),
			}
		components.append(int(component))
	return {
		"ok": true,
		"color": Color8(components[0], components[1], components[2]),
	}


static func sha256_bytes(p_bytes: PackedByteArray) -> String:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(p_bytes)
	var digest := context.finish()
	var out := ""
	for byte in digest:
		out += "%02x" % byte
	return out


static func file_exists(p_path: String) -> bool:
	return FileAccess.file_exists(p_path) and not DirAccess.dir_exists_absolute(p_path)


## Resolves a manifest path for hashing. `res://`, `user://` and absolute
## paths are used as-is; a relative path resolves against the manifest's base
## directory. The fragment stores relative paths so it is byte-identical
## wherever the artifact directory is copied.
static func resolve_path(p_path: String, p_base_dir: String) -> String:
	if (
		p_base_dir.is_empty()
		or p_path.begins_with("res://")
		or p_path.begins_with("user://")
		or p_path.begins_with("/")
	):
		return p_path
	return p_base_dir.path_join(p_path)


## Recursively removes an absolute directory. Godot 4.7's `DirAccess` has no
## static recursive remove in this build, so the preview tooling owns a small
## deterministic helper rather than shelling out.
static func remove_directory_recursive(p_path: String) -> bool:
	if not DirAccess.dir_exists_absolute(p_path):
		return true
	var directory := DirAccess.open(p_path)
	if directory == null:
		return false
	directory.list_dir_begin()
	var name := directory.get_next()
	while not name.is_empty():
		var child := p_path.path_join(name)
		if directory.current_is_dir():
			if not remove_directory_recursive(child):
				directory.list_dir_end()
				return false
		else:
			if DirAccess.remove_absolute(child) != OK:
				directory.list_dir_end()
				return false
		name = directory.get_next()
	directory.list_dir_end()
	return DirAccess.remove_absolute(p_path) == OK


static func sha256_file(p_path: String) -> String:
	if not file_exists(p_path):
		return ""
	var bytes := FileAccess.get_file_as_bytes(p_path)
	if bytes.is_empty():
		return ""
	return sha256_bytes(bytes)


static func byte_count(p_path: String) -> int:
	if not file_exists(p_path):
		return -1
	var bytes := FileAccess.get_file_as_bytes(p_path)
	return bytes.size()


## Deterministic pretty JSON with sorted object keys. Arrays keep their order.
static func canonical_json(p_value: Variant) -> String:
	return JSON.stringify(p_value, JSON_INDENT, JSON_INDENT_SIZE, true)



static func write_json(p_path: String, p_value: Variant) -> Dictionary:
	var directory := p_path.get_base_dir()
	if not directory.is_empty() and not DirAccess.dir_exists_absolute(directory):
		if DirAccess.make_dir_recursive_absolute(directory) != OK:
			return {
				"ok": false,
				"error": "cannot create output directory: %s" % directory,
			}
	var file := FileAccess.open(p_path, FileAccess.WRITE)
	if file == null:
		return {"ok": false, "error": "cannot write JSON file: %s" % p_path}
	file.store_string(canonical_json(p_value))
	file.close()
	return {"ok": true, "path": p_path, "bytes": byte_count(p_path)}


static func read_json_file(p_path: String) -> Dictionary:
	if not file_exists(p_path):
		return {"ok": false, "error": "file does not exist: %s" % p_path, "value": {}}
	var text := FileAccess.get_file_as_string(p_path)
	if text.is_empty():
		return {"ok": false, "error": "file is empty: %s" % p_path, "value": {}}
	var parsed: Variant = JSON.parse_string(text)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {"ok": false, "error": "JSON file is not an object: %s" % p_path, "value": {}}
	return {"ok": true, "error": "", "value": parsed}


static func image_png_bytes(p_image: Image) -> PackedByteArray:
	return p_image.save_png_to_buffer()


static func save_image_png(p_image: Image, p_path: String) -> Dictionary:
	var directory := p_path.get_base_dir()
	if not directory.is_empty() and not DirAccess.dir_exists_absolute(directory):
		if DirAccess.make_dir_recursive_absolute(directory) != OK:
			return {
				"ok": false,
				"error": "cannot create output directory: %s" % directory,
			}
	var error := p_image.save_png(p_path)
	if error != OK:
		return {"ok": false, "error": "Image.save_png failed with error %d: %s" % [error, p_path]}
	return {"ok": true, "path": p_path, "bytes": byte_count(p_path)}


## Counts pixels that differ from `p_background`. Used only as a bounded
## non-empty render check; it makes no quality claim.
static func non_background_count(p_image: Image, p_background: Color) -> int:
	var count := 0
	for y in range(p_image.get_height()):
		for x in range(p_image.get_width()):
			if p_image.get_pixel(x, y).is_equal_approx(p_background):
				continue
			count += 1
	return count


# --- Small geometry ----------------------------------------------------------


static func orthonormalize_frame(
	p_forward: Vector3,
	p_right_guess: Vector3,
	p_label: String
) -> Dictionary:
	var forward := p_forward.normalized()
	if not is_finite_vector3(forward) or forward.length_squared() <= 1.0e-12:
		return {"ok": false, "error": "%s: forward vector is degenerate" % p_label}
	var right := p_right_guess - forward * p_right_guess.dot(forward)
	if not is_finite_vector3(right):
		return {"ok": false, "error": "%s: right vector became nonfinite" % p_label}
	if right.length_squared() <= 1.0e-12:
		return {"ok": false, "error": "%s: right vector is degenerate" % p_label}
	right = right.normalized()
	var up := right.cross(forward)
	if not is_finite_vector3(up):
		return {"ok": false, "error": "%s: up vector became nonfinite" % p_label}
	up = up.normalized()
	right = forward.cross(up)
	if not is_finite_vector3(right):
		return {"ok": false, "error": "%s: recomposed right vector became nonfinite" % p_label}
	right = right.normalized()
	return {"ok": true, "forward": forward, "right": right, "up": up}


static func camera_basis_from_forward(
	p_forward: Vector3,
	p_up_hint: Vector3
) -> Dictionary:
	var forward := p_forward.normalized()
	if not is_finite_vector3(forward) or forward.length_squared() <= 1.0e-12:
		return {"ok": false, "error": "camera forward is degenerate"}
	var right := forward.cross(p_up_hint)
	if not is_finite_vector3(right) or right.length_squared() <= 1.0e-12:
		right = forward.cross(Vector3.UP)
	if not is_finite_vector3(right) or right.length_squared() <= 1.0e-12:
		right = forward.cross(Vector3.RIGHT)
	if not is_finite_vector3(right) or right.length_squared() <= 1.0e-12:
		return {"ok": false, "error": "camera basis is degenerate"}
	right = right.normalized()
	var up := right.cross(forward).normalized()
	right = forward.cross(up).normalized()
	return {"ok": true, "forward": forward, "right": right, "up": up}
