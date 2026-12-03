class_name CourseLook
extends RefCounted

## Course surface materials, markings and per-course environment.
##
## A look is resolved from two plain documents under
## `res://content/courses/palettes/`: the shared base palette
## (`roadstorm.course_base_palette.v1`, at most MAX_BASE_COLORS named sRGB
## colours) and one look document per course (`roadstorm.course_look.v1`).
## A look document maps every surface and element key in SURFACE_KEYS to a
## base colour *name*, so every material colour in every course is drawn from
## the same limited base set. Environment colours (sky, fog, sun, ambient)
## are lighting, not materials, and are authored as hex values per course.
##
## Purity and ownership. `build()` is pure: parsed dictionaries in, an
## immutable `Look` out, with no file, scene tree, clock or RNG. `load_look()`
## is the only file reader. `bind()` turns a look plus a
## `CourseSceneBaker.SceneDescription` into a `Binding` of shared material
## resources and per-vertex colour arrays; it reads geometry but never mutates
## the description, its meshes or its shapes. The environment helpers return
## detached nodes that the caller owns and must free.
##
## Materials. The road strip uses one shader material per course, with a
## second instance for the closed-course closure chunk. The strip's UVs are
## `(lateral 0..1, station s metres)`, so the shader draws inset edge lines, a
## dashed centre line and a checkered start/finish band at station 0 without
## any extra geometry. Road surface ids (`asphalt`, `concrete`, `gravel`) are
## resolved per fragment from the strip's own segment table; unpaved spans
## carry no markings. The closed strip's closure row reuses row 0 and so has
## `uv.y == 0`; on the closure chunk only, the vertex stage maps that row to
## the course length so the final segment keeps a monotonic station. The
## shoulder ribbon gets kerb stripes on its road-side edge. Every generator
## element (terrain, tunnel, barriers, bridge, trees, cliffs, signs) uses one
## vertex-colour material per element key; the colour of each vertex is the
## look colour of that vertex's generator surface name (`tree_trunk`,
## `tree_canopy`, ...), so no mesh is split or re-triangulated.
##
## Refusals. Every failure returns `{ok:false, code, code_name, error,
## diagnostic}` with no partial look or binding. Unknown, missing or
## malformed keys are refused rather than defaulted. The only fallback is the
## documented one: an empty course id resolves to the `default` look.

const CourseSceneBaker := preload("res://src/course/course_scene_baker.gd")

const LOOK_SCHEMA := "roadstorm.course_look.v1"
const BASE_PALETTE_SCHEMA := "roadstorm.course_base_palette.v1"
const BINDING_SCHEMA := "roadstorm.course_look.binding.v1"
const PALETTE_DIR := "res://content/courses/palettes"
const BASE_PALETTE_FILE := "base_palette.json"
const DEFAULT_PALETTE_ID := "default"
const COURSE_ID_PREFIX := "course."

## Hard budget for the shared material base palette.
const MAX_BASE_COLORS := 32
## Upper bound of the per-fragment road surface span table.
const MAX_ROAD_SPANS := 32
## Every authored road luminance band must stay below this luma ceiling.
const ROAD_LUMINANCE_CEILING := 0.6

const GROUP_ROAD := "road"
const GROUP_MARKING := "marking"
const GROUP_SHOULDER := "shoulder"

## Group key -> exact set of surface keys a look document must map. Generator
## groups are the CourseSceneBaker element keys and their surface names.
const SURFACE_KEYS := {
	"road": ["asphalt", "concrete", "gravel"],
	"marking": ["edge", "centre", "band_light", "band_dark"],
	"shoulder": ["verge", "kerb_a", "kerb_b"],
	"terrain": ["terrain"],
	"tunnel": [
		"tunnel_interior", "tunnel_exterior", "tunnel_springline",
		"tunnel_entrance_cap", "tunnel_exit_cap",
	],
	"barrier_wall": ["barrier_top", "barrier_inner", "barrier_outer"],
	"barrier_posts": ["barrier_post"],
	"bridge_deck": [
		"bridge_deck_top", "bridge_deck_soffit", "bridge_deck_side", "bridge_deck_end",
	],
	"bridge_piers": ["bridge_pier"],
	"tree": ["tree_trunk", "tree_canopy"],
	"cliff": ["cliff_face", "cliff_crest"],
	"sign": ["sign_post", "sign_panel_text", "sign_panel_blank", "sign_panel_edge"],
}

## Road surface id -> shader slot. Slot order is part of the road shader:
## 0 asphalt, 1 concrete, 2 gravel (unpaved, drawn without markings).
const ROAD_SURFACE_SLOTS := {"asphalt": 0, "concrete": 1, "gravel": 2}

## Roughness per vertex-coloured element material.
const ELEMENT_ROUGHNESS := {
	"terrain": 0.95,
	"tunnel": 0.85,
	"barrier_wall": 0.6,
	"barrier_posts": 0.55,
	"bridge_deck": 0.8,
	"bridge_piers": 0.8,
	"tree": 0.9,
	"cliff": 0.95,
	"sign": 0.5,
}
const ROAD_ROUGHNESS := 0.9
## Low road specular keeps a low sun from washing the asphalt out against
## the shoulder (measured on the Metro Sunset captures).
const ROAD_SPECULAR := 0.12
const SHOULDER_ROUGHNESS := 0.9
## Shoulder self-illumination as a fraction of its albedo. Kerbs and verge
## stay readable against the road in barrier/tree shadow and in tunnels,
## where only ambient light reaches them.
const SHOULDER_SELF_ILLUMINATION := 0.5

## Marking geometry shared by every look, in metres unless noted. Road line
## widths are converted to strip UV fractions with the course's median road
## width; kerbs use a fraction of the shoulder ribbon (default width 2 m).
const EDGE_LINE_WIDTH_M := 0.25
const EDGE_LINE_INSET_M := 0.35
const CENTRE_LINE_WIDTH_M := 0.18
const CENTRE_DASH_LENGTH_M := 4.0
const CENTRE_DASH_GAP_M := 6.0
const START_BAND_LENGTH_M := 2.4
const START_BAND_CELL_M := 1.2
const KERB_WIDTH_FRACTION := 0.4
const KERB_STRIPE_LENGTH_M := 2.0

const ENVIRONMENT_COLOR_KEYS: Array[String] = [
	"sky_top", "sky_horizon", "ground_horizon", "ground_bottom",
	"ambient_color", "fog_color", "sun_color",
]
## Numeric environment keys and their inclusive ranges.
const ENVIRONMENT_NUMBER_RANGES := {
	"ambient_energy": [0.0, 4.0],
	"fog_density": [0.0, 0.05],
	"fog_sky_affect": [0.0, 1.0],
	"sun_energy": [0.0, 8.0],
	"sun_elevation_deg": [-90.0, 90.0],
	"sun_azimuth_deg": [-360.0, 360.0],
	"exposure": [0.05, 4.0],
}
const ENVIRONMENT_BOOL_KEYS: Array[String] = ["sun_shadows"]
const TONEMAP_KEY := "tonemap"
const TONEMAP_MODES := {
	"linear": Environment.TONE_MAPPER_LINEAR,
	"reinhard": Environment.TONE_MAPPER_REINHARDT,
	"filmic": Environment.TONE_MAPPER_FILMIC,
	"aces": Environment.TONE_MAPPER_ACES,
	"agx": Environment.TONE_MAPPER_AGX,
}
const LOOK_TOP_KEYS: Array[String] = [
	"schema", "palette_id", "course_id", "theme", "road_luminance_band",
	"surfaces", "environment",
]
const BASE_PALETTE_TOP_KEYS: Array[String] = ["schema", "max_colors", "colors"]

const SUN_SHADOW_MAX_DISTANCE_M := 250.0

enum Refusal {
	NONE = 0,
	BAD_COURSE_ID,
	UNKNOWN_COURSE,
	BAD_BASE_PALETTE,
	BAD_LOOK_DOCUMENT,
	UNKNOWN_KEY,
	MISSING_KEY,
	UNKNOWN_COLOR,
	BAD_VALUE,
	COURSE_MISMATCH,
	BAD_LOOK,
	BAD_DESCRIPTION,
	UNMAPPED_SURFACE,
	TOO_MANY_ROAD_SPANS,
}

const REFUSAL_NAMES := {
	Refusal.NONE: "none",
	Refusal.BAD_COURSE_ID: "bad_course_id",
	Refusal.UNKNOWN_COURSE: "unknown_course",
	Refusal.BAD_BASE_PALETTE: "bad_base_palette",
	Refusal.BAD_LOOK_DOCUMENT: "bad_look_document",
	Refusal.UNKNOWN_KEY: "unknown_key",
	Refusal.MISSING_KEY: "missing_key",
	Refusal.UNKNOWN_COLOR: "unknown_color",
	Refusal.BAD_VALUE: "bad_value",
	Refusal.COURSE_MISMATCH: "course_mismatch",
	Refusal.BAD_LOOK: "bad_look",
	Refusal.BAD_DESCRIPTION: "bad_description",
	Refusal.UNMAPPED_SURFACE: "unmapped_surface",
	Refusal.TOO_MANY_ROAD_SPANS: "too_many_road_spans",
}

const ROAD_SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 asphalt_color : source_color;
uniform vec3 concrete_color : source_color;
uniform vec3 gravel_color : source_color;
uniform vec3 edge_color : source_color;
uniform vec3 centre_color : source_color;
uniform vec3 band_light_color : source_color;
uniform vec3 band_dark_color : source_color;
uniform vec4 surface_spans[32];
uniform int span_count = 0;
uniform float course_length = 0.0;
uniform bool closure_chunk = false;
uniform float edge_inset = 0.02;
uniform float edge_width = 0.016;
uniform float centre_width = 0.012;
uniform float dash_period = 10.0;
uniform float dash_fraction = 0.4;
uniform float band_length = 2.4;
uniform float band_cells_across = 12.0;
uniform float surface_roughness = 0.9;
uniform float surface_specular = 0.12;

varying float v_station;

void vertex() {
	v_station = UV.y;
	// The closure row of a closed strip reuses row 0 (station 0).
	if (closure_chunk && UV.y <= 0.0) {
		v_station = course_length;
	}
}

float stripe(float coord, float lo, float hi, float aa) {
	return clamp(smoothstep(lo - aa, lo + aa, coord) - smoothstep(hi - aa, hi + aa, coord), 0.0, 1.0);
}

void fragment() {
	float s = v_station;
	float u = UV.x;
	float slot = 0.0;
	for (int i = 0; i < 32; i++) {
		if (i >= span_count) {
			break;
		}
		vec4 span = surface_spans[i];
		if (s >= span.x && s < span.y) {
			slot = span.z;
		}
	}
	vec3 color = asphalt_color;
	float paved = 1.0;
	if (slot > 1.5) {
		color = gravel_color;
		paved = 0.0;
	} else if (slot > 0.5) {
		color = concrete_color;
	}
	float aa_u = max(fwidth(u), 1.0e-5);
	float aa_s = max(fwidth(s), 1.0e-5);
	float edge = stripe(u, edge_inset, edge_inset + edge_width, aa_u)
		+ stripe(u, 1.0 - edge_inset - edge_width, 1.0 - edge_inset, aa_u);
	float dash = step(fract(s / dash_period), dash_fraction);
	if (aa_s > dash_period * 0.25) {
		dash = dash_fraction;
	}
	float centre = stripe(u, 0.5 - centre_width * 0.5, 0.5 + centre_width * 0.5, aa_u) * dash;
	color = mix(color, edge_color, clamp(edge, 0.0, 1.0) * paved);
	color = mix(color, centre_color, clamp(centre, 0.0, 1.0) * paved);
	if (s >= 0.0 && s < band_length && aa_s < band_length) {
		float cell = floor(u * band_cells_across) + floor(s / (band_length * 0.5));
		color = mod(cell, 2.0) < 0.5 ? band_light_color : band_dark_color;
	}
	ALBEDO = color;
	ROUGHNESS = surface_roughness;
	SPECULAR = surface_specular;
}
"""

const SHOULDER_SHADER_CODE := """
shader_type spatial;
render_mode blend_mix, depth_draw_opaque, cull_back, diffuse_lambert, specular_schlick_ggx;

uniform vec3 verge_color : source_color;
uniform vec3 kerb_a_color : source_color;
uniform vec3 kerb_b_color : source_color;
uniform float kerb_fraction = 0.4;
uniform float kerb_period = 4.0;
uniform float surface_roughness = 0.9;
uniform float self_illumination = 0.3;

// COLOR.r is 1 on the left ribbon and 0 on the right ribbon. The left
// ribbon's UV runs outer 0 -> inner 1; the right ribbon's inner 0 -> outer 1.
varying float v_left;

void vertex() {
	v_left = COLOR.r;
}

void fragment() {
	float u = UV.x;
	float s = UV.y;
	float from_road = v_left > 0.5 ? 1.0 - u : u;
	vec3 color = verge_color;
	if (from_road < kerb_fraction) {
		float aa_s = fwidth(s);
		vec3 kerb = step(fract(s / kerb_period), 0.5) > 0.5 ? kerb_a_color : kerb_b_color;
		// Far away, or across the closed ribbon's wrapped closure segment,
		// stripes alias: use their average instead.
		if (aa_s > kerb_period * 0.25) {
			kerb = mix(kerb_a_color, kerb_b_color, 0.5);
		}
		color = kerb;
	}
	ALBEDO = color;
	EMISSION = color * self_illumination;
	ROUGHNESS = surface_roughness;
	SPECULAR = 0.25;
}
"""

static var _road_shader: Shader = null
static var _shoulder_shader: Shader = null


# --- Result containers -------------------------------------------------------


## Immutable resolved look. Colours are sRGB `Color` values; containers handed
## out are copies.
class Look extends RefCounted:
	var _palette_id := ""
	var _course_id := ""
	var _theme := ""
	var _road_luminance_band := Vector2.ZERO
	var _surface_names: Dictionary = {}
	var _base_colors: Dictionary = {}
	var _environment: Dictionary = {}
	var _digest := ""

	var palette_id: String: get = _get_palette_id
	var course_id: String: get = _get_course_id
	var theme: String: get = _get_theme
	var road_luminance_band: Vector2: get = _get_road_luminance_band
	var digest: String: get = _get_digest

	func _get_palette_id() -> String:
		return _palette_id

	func _get_course_id() -> String:
		return _course_id

	func _get_theme() -> String:
		return _theme

	func _get_road_luminance_band() -> Vector2:
		return _road_luminance_band

	func _get_digest() -> String:
		return _digest

	func has_surface(p_group: String, p_surface: String) -> bool:
		return _surface_names.has(p_group) and (_surface_names[p_group] as Dictionary).has(p_surface)

	## Base colour name of one surface, or "" when the key is not mapped.
	func base_color_name(p_group: String, p_surface: String) -> String:
		if not has_surface(p_group, p_surface):
			return ""
		return str(_surface_names[p_group][p_surface])

	## sRGB colour of one surface. Callers check `has_surface()` first; an
	## unmapped key returns transparent black.
	func color(p_group: String, p_surface: String) -> Color:
		var name := base_color_name(p_group, p_surface)
		if name.is_empty():
			return Color(0.0, 0.0, 0.0, 0.0)
		return _base_colors[name]

	## Sorted names of the base colours this look's surfaces use.
	func used_base_colors() -> Array[String]:
		var names: Array[String] = []
		for name in _base_colors.keys():
			names.append(str(name))
		names.sort()
		return names

	func environment_value(p_key: String) -> Variant:
		return _environment.get(p_key)

	func to_dictionary() -> Dictionary:
		var colors := {}
		for name in _base_colors:
			colors[name] = "#" + (_base_colors[name] as Color).to_html(false)
		var environment := {}
		for key in _environment:
			var value: Variant = _environment[key]
			environment[key] = "#" + (value as Color).to_html(false) if value is Color else value
		return {
			"schema": CourseLook.LOOK_SCHEMA,
			"palette_id": _palette_id,
			"course_id": _course_id,
			"theme": _theme,
			"road_luminance_band": [_road_luminance_band.x, _road_luminance_band.y],
			"surfaces": _surface_names.duplicate(true),
			"base_colors": colors,
			"environment": environment,
		}


## Shared material resources and vertex colours for one look bound to one
## scene description. Materials are shared by every node of the same role.
class Binding extends RefCounted:
	var _road_material: ShaderMaterial = null
	var _road_closure_material: ShaderMaterial = null
	var _closure_chunks: Dictionary = {}
	var _element_materials: Dictionary = {}
	var _vertex_colors: Dictionary = {}
	var _report: Dictionary = {}

	## Road material for one strip chunk, or null without a strip.
	func road_material(p_chunk_index: int) -> Material:
		if _closure_chunks.has(p_chunk_index) and _road_closure_material != null:
			return _road_closure_material
		return _road_material

	## Material shared by every instance of one element key, or null.
	func element_material(p_element_key: String) -> Material:
		return _element_materials.get(p_element_key) as Material

	## Per-vertex colours for one element LOD; empty when not bound.
	func vertex_colors(p_element_key: String, p_lod_level: int) -> PackedColorArray:
		var key := "%s/%d" % [p_element_key, p_lod_level]
		if not _vertex_colors.has(key):
			return PackedColorArray()
		return (_vertex_colors[key] as PackedColorArray).duplicate()

	func materials() -> Array[Material]:
		var out: Array[Material] = []
		if _road_material != null:
			out.append(_road_material)
		if _road_closure_material != null:
			out.append(_road_closure_material)
		var keys := _element_materials.keys()
		keys.sort()
		for key in keys:
			out.append(_element_materials[key])
		return out

	func report() -> Dictionary:
		return _report.duplicate(true)


# --- Loading -----------------------------------------------------------------


## Reads the base palette and the look for `p_course_id` from PALETTE_DIR and
## builds it. An empty id resolves to the `default` look; any other id must
## be `course.<slug>` with a matching `<slug>.json` document.
static func load_look(p_course_id: String = "") -> Dictionary:
	var palette_id := DEFAULT_PALETTE_ID
	if not p_course_id.is_empty():
		var slug := _course_slug(p_course_id)
		if slug.is_empty():
			return _refuse(
				Refusal.BAD_COURSE_ID,
				"course id must be '%s<slug>' with a lowercase slug" % COURSE_ID_PREFIX,
				{"course_id": p_course_id}
			)
		palette_id = slug
	var base_path := PALETTE_DIR.path_join(BASE_PALETTE_FILE)
	var look_path := PALETTE_DIR.path_join(palette_id + ".json")
	if not FileAccess.file_exists(base_path):
		return _refuse(Refusal.BAD_BASE_PALETTE, "base palette file is missing", {"path": base_path})
	if not FileAccess.file_exists(look_path):
		return _refuse(
			Refusal.UNKNOWN_COURSE,
			"no course look document for '%s'" % p_course_id,
			{"course_id": p_course_id, "path": look_path}
		)
	var base: Variant = JSON.parse_string(FileAccess.get_file_as_string(base_path))
	var document: Variant = JSON.parse_string(FileAccess.get_file_as_string(look_path))
	return build(base, document, p_course_id)


## Pure builder. `p_expected_course_id` must equal the document's
## `course_id` ("" for the default look).
static func build(
	p_base_palette: Variant, p_look_document: Variant, p_expected_course_id: String = ""
) -> Dictionary:
	var base := _parse_base_palette(p_base_palette)
	if not bool(base["ok"]):
		return base
	var palette: Dictionary = base["colors"]
	if typeof(p_look_document) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_LOOK_DOCUMENT, "look document must be a JSON object", {})
	var document: Dictionary = p_look_document
	var keys_error := _exact_keys(document, LOOK_TOP_KEYS, "look")
	if not keys_error.is_empty():
		return keys_error
	if str(document["schema"]) != LOOK_SCHEMA:
		return _refuse(
			Refusal.BAD_LOOK_DOCUMENT, "look schema must be %s" % LOOK_SCHEMA,
			{"schema": document["schema"]}
		)
	for key in ["palette_id", "course_id", "theme"]:
		if typeof(document[key]) != TYPE_STRING:
			return _refuse(Refusal.BAD_VALUE, "look %s must be a string" % key, {"key": key})
	var palette_id := str(document["palette_id"])
	var course_id := str(document["course_id"])
	if palette_id.is_empty() or not _is_snake_name(palette_id):
		return _refuse(Refusal.BAD_VALUE, "palette_id must be a lowercase name", {"palette_id": palette_id})
	if course_id != p_expected_course_id:
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"look document course_id does not match the requested course",
			{"expected": p_expected_course_id, "document": course_id}
		)
	if course_id.is_empty() != (palette_id == DEFAULT_PALETTE_ID):
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"only the default look may omit course_id, and it must",
			{"palette_id": palette_id, "course_id": course_id}
		)
	if not course_id.is_empty() and _course_slug(course_id) != palette_id:
		return _refuse(
			Refusal.COURSE_MISMATCH,
			"palette_id must equal the course id slug",
			{"palette_id": palette_id, "course_id": course_id}
		)

	var band_result := _parse_band(document["road_luminance_band"])
	if not bool(band_result["ok"]):
		return band_result

	var surfaces_result := _parse_surfaces(document["surfaces"], palette)
	if not bool(surfaces_result["ok"]):
		return surfaces_result

	var environment_result := _parse_environment(document["environment"])
	if not bool(environment_result["ok"]):
		return environment_result

	var look := Look.new()
	look._palette_id = palette_id
	look._course_id = course_id
	look._theme = str(document["theme"])
	look._road_luminance_band = band_result["band"]
	look._surface_names = surfaces_result["names"]
	look._base_colors = surfaces_result["used_colors"]
	look._environment = environment_result["environment"]
	look._digest = CourseSceneBaker.sha256_hex(JSON.stringify(look.to_dictionary(), "", true))
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": REFUSAL_NAMES[Refusal.NONE],
		"error": "",
		"diagnostic": {},
		"look": look,
	}


static func _parse_base_palette(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_BASE_PALETTE, "base palette must be a JSON object", {})
	var document: Dictionary = p_value
	for key in document.keys():
		if not BASE_PALETTE_TOP_KEYS.has(str(key)):
			return _refuse(Refusal.BAD_BASE_PALETTE, "unknown base palette key '%s'" % str(key), {"key": str(key)})
	for key in BASE_PALETTE_TOP_KEYS:
		if not document.has(key):
			return _refuse(Refusal.BAD_BASE_PALETTE, "missing base palette key '%s'" % key, {"key": key})
	if str(document["schema"]) != BASE_PALETTE_SCHEMA:
		return _refuse(Refusal.BAD_BASE_PALETTE, "base palette schema must be %s" % BASE_PALETTE_SCHEMA, {})
	if typeof(document["max_colors"]) != TYPE_FLOAT and typeof(document["max_colors"]) != TYPE_INT \
			or int(document["max_colors"]) != MAX_BASE_COLORS:
		return _refuse(
			Refusal.BAD_BASE_PALETTE, "base palette max_colors must be %d" % MAX_BASE_COLORS,
			{"max_colors": document["max_colors"]}
		)
	if typeof(document["colors"]) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_BASE_PALETTE, "base palette colors must be an object", {})
	var raw: Dictionary = document["colors"]
	if raw.is_empty() or raw.size() > MAX_BASE_COLORS:
		return _refuse(
			Refusal.BAD_BASE_PALETTE,
			"base palette must hold 1..%d colours" % MAX_BASE_COLORS,
			{"count": raw.size()}
		)
	var colors := {}
	var seen_hex := {}
	for name in raw.keys():
		if typeof(name) != TYPE_STRING or not _is_snake_name(str(name)):
			return _refuse(Refusal.BAD_BASE_PALETTE, "base colour names must be lowercase", {"name": str(name)})
		var parsed := _parse_hex(raw[name])
		if not bool(parsed["ok"]):
			return _refuse(Refusal.BAD_BASE_PALETTE, "base colour '%s' is not #rrggbb" % name, {"name": name})
		var hex := str(raw[name]).to_lower()
		if seen_hex.has(hex):
			return _refuse(
				Refusal.BAD_BASE_PALETTE, "base colours '%s' and '%s' are identical" % [seen_hex[hex], name],
				{"hex": hex}
			)
		seen_hex[hex] = name
		colors[str(name)] = parsed["color"]
	return {"ok": true, "colors": colors}


static func _parse_band(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_ARRAY or (p_value as Array).size() != 2:
		return _refuse(Refusal.BAD_VALUE, "road_luminance_band must be [low, high]", {})
	var values: Array = p_value
	for value in values:
		if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
			return _refuse(Refusal.BAD_VALUE, "road_luminance_band values must be numbers", {})
	var low := float(values[0])
	var high := float(values[1])
	if not (low >= 0.0 and low < high and high < ROAD_LUMINANCE_CEILING):
		return _refuse(
			Refusal.BAD_VALUE,
			"road_luminance_band must satisfy 0 <= low < high < %.2f" % ROAD_LUMINANCE_CEILING,
			{"low": low, "high": high}
		)
	return {"ok": true, "band": Vector2(low, high)}


static func _parse_surfaces(p_value: Variant, p_palette: Dictionary) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_LOOK_DOCUMENT, "surfaces must be an object", {})
	var surfaces: Dictionary = p_value
	var group_keys: Array[String] = []
	for group in SURFACE_KEYS:
		group_keys.append(str(group))
	var keys_error := _exact_keys(surfaces, group_keys, "surfaces")
	if not keys_error.is_empty():
		return keys_error
	var names := {}
	var used := {}
	for group in group_keys:
		if typeof(surfaces[group]) != TYPE_DICTIONARY:
			return _refuse(Refusal.BAD_LOOK_DOCUMENT, "surfaces.%s must be an object" % group, {"group": group})
		var entries: Dictionary = surfaces[group]
		var expected: Array[String] = []
		for surface in SURFACE_KEYS[group]:
			expected.append(str(surface))
		var entry_error := _exact_keys(entries, expected, "surfaces.%s" % group)
		if not entry_error.is_empty():
			return entry_error
		var resolved := {}
		for surface in expected:
			var name: Variant = entries[surface]
			if typeof(name) != TYPE_STRING or not p_palette.has(str(name)):
				return _refuse(
					Refusal.UNKNOWN_COLOR,
					"surfaces.%s.%s names no base palette colour" % [group, surface],
					{"group": group, "surface": surface, "value": str(name)}
				)
			resolved[surface] = str(name)
			used[str(name)] = p_palette[str(name)]
		names[group] = resolved
	return {"ok": true, "names": names, "used_colors": used}


static func _parse_environment(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_DICTIONARY:
		return _refuse(Refusal.BAD_LOOK_DOCUMENT, "environment must be an object", {})
	var raw: Dictionary = p_value
	var expected: Array[String] = []
	expected.append_array(ENVIRONMENT_COLOR_KEYS)
	for key in ENVIRONMENT_NUMBER_RANGES:
		expected.append(str(key))
	expected.append_array(ENVIRONMENT_BOOL_KEYS)
	expected.append(TONEMAP_KEY)
	var keys_error := _exact_keys(raw, expected, "environment")
	if not keys_error.is_empty():
		return keys_error
	var environment := {}
	for key in ENVIRONMENT_COLOR_KEYS:
		var parsed := _parse_hex(raw[key])
		if not bool(parsed["ok"]):
			return _refuse(Refusal.BAD_VALUE, "environment.%s must be #rrggbb" % key, {"key": key})
		environment[key] = parsed["color"]
	for key in ENVIRONMENT_NUMBER_RANGES:
		var value: Variant = raw[key]
		var limits: Array = ENVIRONMENT_NUMBER_RANGES[key]
		if typeof(value) != TYPE_FLOAT and typeof(value) != TYPE_INT:
			return _refuse(Refusal.BAD_VALUE, "environment.%s must be a number" % key, {"key": key})
		var number := float(value)
		if not is_finite(number) or number < float(limits[0]) or number > float(limits[1]):
			return _refuse(
				Refusal.BAD_VALUE, "environment.%s is out of range" % key,
				{"key": key, "value": number, "range": limits}
			)
		environment[key] = number
	for key in ENVIRONMENT_BOOL_KEYS:
		if typeof(raw[key]) != TYPE_BOOL:
			return _refuse(Refusal.BAD_VALUE, "environment.%s must be a boolean" % key, {"key": key})
		environment[key] = bool(raw[key])
	if typeof(raw[TONEMAP_KEY]) != TYPE_STRING or not TONEMAP_MODES.has(str(raw[TONEMAP_KEY])):
		return _refuse(
			Refusal.BAD_VALUE, "environment.tonemap must be one of %s" % str(TONEMAP_MODES.keys()),
			{"value": str(raw[TONEMAP_KEY])}
		)
	environment[TONEMAP_KEY] = str(raw[TONEMAP_KEY])
	return {"ok": true, "environment": environment}


# --- Binding -----------------------------------------------------------------


## Builds the shared materials and per-vertex colours for one description.
## Returns `{ok, code, code_name, error, diagnostic, binding}`.
static func bind(p_look: Variant, p_description: Variant) -> Dictionary:
	if typeof(p_look) != TYPE_OBJECT or not (p_look is Look):
		return _refuse(Refusal.BAD_LOOK, "look must be a CourseLook.Look", {})
	if typeof(p_description) != TYPE_OBJECT or not (p_description is CourseSceneBaker.SceneDescription):
		return _refuse(Refusal.BAD_DESCRIPTION, "description must be a CourseSceneBaker.SceneDescription", {})
	var look: Look = p_look
	var description: CourseSceneBaker.SceneDescription = p_description
	var binding := Binding.new()
	var report := {
		"schema": BINDING_SCHEMA,
		"palette_id": look.palette_id,
		"course_id": look.course_id,
		"look_digest": look.digest,
		"base_colors": look.used_base_colors(),
		"base_color_count": look.used_base_colors().size(),
		"road": {},
		"elements": {},
	}

	if description.strip_bake != null:
		var road := _bind_road(look, description.strip_bake)
		if not bool(road["ok"]):
			return road
		binding._road_material = road["material"]
		binding._road_closure_material = road["closure_material"]
		binding._closure_chunks = road["closure_chunks"]
		report["road"] = road["report"]

	var element_keys: Array = description.elements.keys()
	element_keys.sort()
	var element_reports := {}
	for key in element_keys:
		var element: CourseSceneBaker.CourseGeneratorElement = description.elements[key]
		if element == null:
			continue
		var element_key := str(key)
		var colors_result := _bind_element_colors(look, element_key, element)
		if not bool(colors_result["ok"]):
			return colors_result
		var colors: Dictionary = colors_result["colors"]
		for level in colors:
			binding._vertex_colors["%s/%d" % [element_key, int(level)]] = colors[level]
		if element_key == CourseSceneBaker.ELEMENT_KEY_SHOULDER:
			binding._element_materials[element_key] = _shoulder_material(look)
		else:
			binding._element_materials[element_key] = _element_material(element_key)
		element_reports[element_key] = {
			"lod_count": element.lod_count,
			"surfaces": colors_result["surfaces"],
		}
	report["elements"] = element_reports
	report["material_count"] = binding.materials().size()
	binding._report = report
	return {
		"ok": true,
		"code": Refusal.NONE,
		"code_name": REFUSAL_NAMES[Refusal.NONE],
		"error": "",
		"diagnostic": {},
		"binding": binding,
	}


static func _bind_road(p_look: Look, p_bake: CourseSceneBaker.RoadStripBaker.Bake) -> Dictionary:
	var spans: Array = []
	var course_length := 0.0
	var closure_chunks := {}
	var widths: Array[float] = []
	for chunk_value in p_bake.chunks:
		var chunk: CourseSceneBaker.RoadStripBaker.Chunk = chunk_value
		if p_bake.closed and chunk.last_frame_index < chunk.first_frame_index:
			closure_chunks[chunk.chunk_index] = true
		for segment in chunk.segments():
			var surface := str(segment["surface_id"])
			if not ROAD_SURFACE_SLOTS.has(surface):
				return _refuse(
					Refusal.UNMAPPED_SURFACE, "road surface '%s' has no road material slot" % surface,
					{"surface_id": surface, "known": ROAD_SURFACE_SLOTS.keys()}
				)
			var slot := int(ROAD_SURFACE_SLOTS[surface])
			var s_start := float(segment["s_start"])
			var s_end := float(segment["s_end"])
			course_length = maxf(course_length, s_end)
			if not spans.is_empty() and int(spans[-1][2]) == slot and is_equal_approx(float(spans[-1][1]), s_start):
				spans[-1][1] = s_end
			else:
				spans.append([s_start, s_end, slot])
		var arrays: Array = chunk.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for row in range(floori(vertices.size() / 2.0)):
			widths.append(vertices[row * 2].distance_to(vertices[row * 2 + 1]))
	if spans.size() > MAX_ROAD_SPANS:
		return _refuse(
			Refusal.TOO_MANY_ROAD_SPANS,
			"road has %d surface spans; the road shader holds %d" % [spans.size(), MAX_ROAD_SPANS],
			{"span_count": spans.size()}
		)
	widths.sort()
	var road_width := widths[floori(widths.size() / 2.0)] if not widths.is_empty() else 0.0
	if not is_finite(road_width) or road_width <= EDGE_LINE_INSET_M * 2.0 + EDGE_LINE_WIDTH_M * 2.0:
		return _refuse(Refusal.BAD_DESCRIPTION, "road strip median width is unusable", {"width_m": road_width})

	var packed := PackedVector4Array()
	for span in spans:
		packed.append(Vector4(float(span[0]), float(span[1]), float(span[2]), 0.0))
	while packed.size() < MAX_ROAD_SPANS:
		packed.append(Vector4.ZERO)

	var material := ShaderMaterial.new()
	material.resource_name = "CourseLookRoad"
	material.shader = _road_shader_resource()
	material.set_shader_parameter("asphalt_color", p_look.color(GROUP_ROAD, "asphalt"))
	material.set_shader_parameter("concrete_color", p_look.color(GROUP_ROAD, "concrete"))
	material.set_shader_parameter("gravel_color", p_look.color(GROUP_ROAD, "gravel"))
	material.set_shader_parameter("edge_color", p_look.color(GROUP_MARKING, "edge"))
	material.set_shader_parameter("centre_color", p_look.color(GROUP_MARKING, "centre"))
	material.set_shader_parameter("band_light_color", p_look.color(GROUP_MARKING, "band_light"))
	material.set_shader_parameter("band_dark_color", p_look.color(GROUP_MARKING, "band_dark"))
	material.set_shader_parameter("surface_spans", packed)
	material.set_shader_parameter("span_count", spans.size())
	material.set_shader_parameter("course_length", course_length)
	material.set_shader_parameter("closure_chunk", false)
	material.set_shader_parameter("edge_inset", EDGE_LINE_INSET_M / road_width)
	material.set_shader_parameter("edge_width", EDGE_LINE_WIDTH_M / road_width)
	material.set_shader_parameter("centre_width", CENTRE_LINE_WIDTH_M / road_width)
	material.set_shader_parameter("dash_period", CENTRE_DASH_LENGTH_M + CENTRE_DASH_GAP_M)
	material.set_shader_parameter(
		"dash_fraction", CENTRE_DASH_LENGTH_M / (CENTRE_DASH_LENGTH_M + CENTRE_DASH_GAP_M)
	)
	material.set_shader_parameter("band_length", START_BAND_LENGTH_M)
	material.set_shader_parameter("band_cells_across", maxf(2.0, roundf(road_width / START_BAND_CELL_M)))
	material.set_shader_parameter("surface_roughness", ROAD_ROUGHNESS)
	material.set_shader_parameter("surface_specular", ROAD_SPECULAR)
	var closure_material: ShaderMaterial = null
	if not closure_chunks.is_empty():
		closure_material = material.duplicate() as ShaderMaterial
		closure_material.resource_name = "CourseLookRoadClosure"
		closure_material.set_shader_parameter("closure_chunk", true)

	var span_report: Array = []
	for span in spans:
		span_report.append({"s_start": span[0], "s_end": span[1], "slot": span[2]})
	var closure_list: Array = closure_chunks.keys()
	closure_list.sort()
	return {
		"ok": true,
		"material": material,
		"closure_material": closure_material,
		"closure_chunks": closure_chunks,
		"report": {
			"course_length_m": course_length,
			"median_width_m": road_width,
			"spans": span_report,
			"closure_chunks": closure_list,
			"slots": ROAD_SURFACE_SLOTS.duplicate(),
		},
	}


static func _bind_element_colors(
	p_look: Look, p_element_key: String, p_element: CourseSceneBaker.CourseGeneratorElement
) -> Dictionary:
	if not SURFACE_KEYS.has(p_element_key):
		return _refuse(
			Refusal.UNMAPPED_SURFACE, "element '%s' has no look group" % p_element_key,
			{"element_key": p_element_key}
		)
	var colors := {}
	var surfaces := {}
	for level in range(p_element.lod_count):
		var mesh: CourseSceneBaker.CourseGeneratorMesh = p_element.lod(level)
		if mesh == null:
			return _refuse(
				Refusal.BAD_DESCRIPTION, "element '%s' LOD %d is missing" % [p_element_key, level],
				{"element_key": p_element_key, "lod": level}
			)
		var names: Array[String] = mesh.surface_names
		var palette: Array[Color] = []
		for name in names:
			if p_element_key == CourseSceneBaker.ELEMENT_KEY_SHOULDER:
				# The shoulder shader reads the side flag, not an albedo.
				if name != "shoulder_left" and name != "shoulder_right":
					return _refuse(
						Refusal.UNMAPPED_SURFACE, "unknown shoulder surface '%s'" % name,
						{"element_key": p_element_key, "surface": name}
					)
				palette.append(Color(1.0, 0.0, 0.0) if name == "shoulder_left" else Color(0.0, 0.0, 0.0))
				surfaces[name] = "side_flag"
				continue
			if not p_look.has_surface(p_element_key, name):
				return _refuse(
					Refusal.UNMAPPED_SURFACE,
					"element '%s' surface '%s' has no look colour" % [p_element_key, name],
					{"element_key": p_element_key, "surface": name}
				)
			palette.append(p_look.color(p_element_key, name))
			surfaces[name] = p_look.base_color_name(p_element_key, name)
		var ids := mesh.surface_ids()
		var out := PackedColorArray()
		out.resize(ids.size())
		for index in range(ids.size()):
			out[index] = palette[ids[index]]
		colors[level] = out
	return {"ok": true, "colors": colors, "surfaces": surfaces}


static func _element_material(p_element_key: String) -> StandardMaterial3D:
	var material := StandardMaterial3D.new()
	material.resource_name = "CourseLook_%s" % p_element_key
	material.albedo_color = Color.WHITE
	material.vertex_color_use_as_albedo = true
	material.vertex_color_is_srgb = true
	material.roughness = float(ELEMENT_ROUGHNESS.get(p_element_key, 0.9))
	material.metallic = 0.0
	material.metallic_specular = 0.3
	return material


static func _shoulder_material(p_look: Look) -> ShaderMaterial:
	var material := ShaderMaterial.new()
	material.resource_name = "CourseLookShoulder"
	material.shader = _shoulder_shader_resource()
	material.set_shader_parameter("verge_color", p_look.color(GROUP_SHOULDER, "verge"))
	material.set_shader_parameter("kerb_a_color", p_look.color(GROUP_SHOULDER, "kerb_a"))
	material.set_shader_parameter("kerb_b_color", p_look.color(GROUP_SHOULDER, "kerb_b"))
	material.set_shader_parameter("kerb_fraction", KERB_WIDTH_FRACTION)
	material.set_shader_parameter("kerb_period", KERB_STRIPE_LENGTH_M * 2.0)
	material.set_shader_parameter("surface_roughness", SHOULDER_ROUGHNESS)
	material.set_shader_parameter("self_illumination", SHOULDER_SELF_ILLUMINATION)
	return material


static func _road_shader_resource() -> Shader:
	if _road_shader == null:
		_road_shader = Shader.new()
		_road_shader.code = ROAD_SHADER_CODE
	return _road_shader


static func _shoulder_shader_resource() -> Shader:
	if _shoulder_shader == null:
		_shoulder_shader = Shader.new()
		_shoulder_shader.code = SHOULDER_SHADER_CODE
	return _shoulder_shader


# --- Environment -------------------------------------------------------------


## Builds the course Environment resource: procedural sky, colour ambient,
## exponential fog, tonemapper and exposure.
static func make_environment(p_look: Look) -> Environment:
	var environment := Environment.new()
	environment.background_mode = Environment.BG_SKY
	var sky_material := ProceduralSkyMaterial.new()
	sky_material.sky_top_color = p_look.environment_value("sky_top")
	sky_material.sky_horizon_color = p_look.environment_value("sky_horizon")
	sky_material.ground_horizon_color = p_look.environment_value("ground_horizon")
	sky_material.ground_bottom_color = p_look.environment_value("ground_bottom")
	var sky := Sky.new()
	sky.sky_material = sky_material
	environment.sky = sky
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.ambient_light_color = p_look.environment_value("ambient_color")
	environment.ambient_light_energy = float(p_look.environment_value("ambient_energy"))
	environment.tonemap_mode = TONEMAP_MODES[str(p_look.environment_value(TONEMAP_KEY))]
	environment.tonemap_exposure = float(p_look.environment_value("exposure"))
	var density := float(p_look.environment_value("fog_density"))
	environment.fog_enabled = density > 0.0
	environment.fog_mode = Environment.FOG_MODE_EXPONENTIAL
	environment.fog_light_color = p_look.environment_value("fog_color")
	environment.fog_density = density
	environment.fog_sky_affect = float(p_look.environment_value("fog_sky_affect"))
	return environment


## Builds the course sun. Elevation pitches the light down from the horizon;
## azimuth rotates it about the world up axis.
static func make_sun(p_look: Look) -> DirectionalLight3D:
	var sun := DirectionalLight3D.new()
	sun.name = "CourseSun"
	sun.light_color = p_look.environment_value("sun_color")
	sun.light_energy = float(p_look.environment_value("sun_energy"))
	sun.rotation_degrees = Vector3(
		-float(p_look.environment_value("sun_elevation_deg")),
		float(p_look.environment_value("sun_azimuth_deg")),
		0.0
	)
	sun.shadow_enabled = bool(p_look.environment_value("sun_shadows"))
	sun.directional_shadow_max_distance = SUN_SHADOW_MAX_DISTANCE_M
	return sun


## Detached `{world_environment, sun}` nodes for one look. The caller owns
## and must free both.
static func make_environment_nodes(p_look: Look) -> Dictionary:
	var world_environment := WorldEnvironment.new()
	world_environment.name = "CourseEnvironment"
	world_environment.environment = make_environment(p_look)
	world_environment.set_meta(&"course_look_palette_id", p_look.palette_id)
	world_environment.set_meta(&"course_look_digest", p_look.digest)
	var sun := make_sun(p_look)
	sun.set_meta(&"course_look_palette_id", p_look.palette_id)
	return {"world_environment": world_environment, "sun": sun}


# --- Helpers -----------------------------------------------------------------


static func _course_slug(p_course_id: String) -> String:
	if not p_course_id.begins_with(COURSE_ID_PREFIX):
		return ""
	var slug := p_course_id.substr(COURSE_ID_PREFIX.length())
	if slug == DEFAULT_PALETTE_ID or not _is_snake_name(slug):
		return ""
	return slug


static func _is_snake_name(p_value: String) -> bool:
	if p_value.is_empty() or p_value.length() > 64:
		return false
	for index in range(p_value.length()):
		var code := p_value.unicode_at(index)
		var lower := code >= 97 and code <= 122
		var digit := code >= 48 and code <= 57
		if not (lower or digit or code == 95):
			return false
	return true


static func _parse_hex(p_value: Variant) -> Dictionary:
	if typeof(p_value) != TYPE_STRING:
		return {"ok": false}
	var text := str(p_value)
	if text.length() != 7 or not text.begins_with("#"):
		return {"ok": false}
	for index in range(1, 7):
		var code := text.to_lower().unicode_at(index)
		if not ((code >= 48 and code <= 57) or (code >= 97 and code <= 102)):
			return {"ok": false}
	return {"ok": true, "color": Color.html(text)}


static func _exact_keys(p_value: Dictionary, p_expected: Array[String], p_where: String) -> Dictionary:
	for key in p_value.keys():
		if typeof(key) != TYPE_STRING or not p_expected.has(str(key)):
			return _refuse(
				Refusal.UNKNOWN_KEY, "unknown key '%s' in %s" % [str(key), p_where],
				{"where": p_where, "key": str(key)}
			)
	for key in p_expected:
		if not p_value.has(key):
			return _refuse(
				Refusal.MISSING_KEY, "missing key '%s' in %s" % [key, p_where],
				{"where": p_where, "key": key}
			)
	return {}


static func _refuse(p_code: Refusal, p_error: String, p_diagnostic: Dictionary) -> Dictionary:
	return {
		"ok": false,
		"code": p_code,
		"code_name": REFUSAL_NAMES[p_code],
		"error": p_error,
		"diagnostic": p_diagnostic.duplicate(true),
	}
