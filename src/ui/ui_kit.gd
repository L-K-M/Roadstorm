class_name UiKit
extends RefCounted
## Shared look for menus and HUD: fonts, palette and drawing helpers.
##
## Direction: an early-90s arcade cabinet. Text is a heavy oblique face with
## a hard dark outline so it reads over any part of the 3D world. Panels are
## slanted parallelograms cut like the trackside chevron boards. Colours come
## from the track furniture: signal yellow marks focus and the player, kerb
## red marks warnings and the current position, asphalt is the panel ground.

const INK := Color("f4f1ea")
const ASPHALT := Color("16161e")
const PANEL := Color(0.07, 0.07, 0.1, 0.78)
const SIGNAL := Color("f8d020")
const KERB := Color("e5262b")
const SKY := Color("4f8ee8")
const DIM := Color("9a9aa8")
const GOOD := Color("4fd06a")
const OUTLINE := Color("0c0c12")
const SLANT := 0.22

const FONT_PATH := "res://assets/fonts/roadstorm_ui.ttf"

static var _display: FontVariation
static var _text: FontVariation


## Lays the menu controls under `root` out at the 1280x720 design size (or
## wider or taller, to fill the screen's shape) and scales `layer` to fit the
## viewport. Menus are built in design pixels; in arcade pixels mode the
## viewport is only 640x360, so without this they would draw at twice the
## size and run off the screen. Call once `layer` is in the tree.
static func fit_layer(layer: CanvasLayer, root: Control) -> void:
	var vp := layer.get_viewport()
	var refit := func() -> void:
		var size := vp.get_visible_rect().size
		var k := minf(size.x / float(Game.BASE_SIZE.x), size.y / float(Game.BASE_SIZE.y))
		layer.scale = Vector2(k, k)
		root.set_anchors_preset(Control.PRESET_TOP_LEFT)
		root.position = Vector2.ZERO
		root.size = size / k
	vp.size_changed.connect(refit)
	layer.tree_exiting.connect(func() -> void: vp.size_changed.disconnect(refit))
	refit.call()


## Scale for menu artwork drawn on a canvas of `size` design pixels: 1 at
## 1280x720 and on wider or taller screens, so it matches the controls
## laid out by fit_layer, and smaller only if the canvas is.
static func draw_scale(size: Vector2) -> float:
	return minf(size.x / float(Game.BASE_SIZE.x), size.y / float(Game.BASE_SIZE.y))


## Heavy oblique face for numbers, headings and buttons.
static func display_font() -> Font:
	if _display == null:
		_display = FontVariation.new()
		_display.base_font = load(FONT_PATH)
		_display.variation_embolden = 0.9
		_display.variation_transform = Transform2D(Vector2(1.0, 0.0), Vector2(-SLANT, 1.0), Vector2.ZERO)
		_display.spacing_glyph = 1
	return _display


## Upright face for longer text (descriptions, settings values).
static func text_font() -> Font:
	if _text == null:
		_text = FontVariation.new()
		_text.base_font = load(FONT_PATH)
		_text.variation_embolden = 0.35
	return _text


## Text with a hard outline and drop shadow. `align` 0 left, 1 centre, 2 right;
## `pos` is the baseline anchor.
static func draw_text(ci: CanvasItem, pos: Vector2, text: String, size: int, col: Color, align: int = 0, font: Font = null, outline: int = -1) -> float:
	var f := font if font != null else display_font()
	var w := f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x
	var x := pos.x
	if align == 1:
		x -= w * 0.5
	elif align == 2:
		x -= w
	var o := outline if outline >= 0 else maxi(2, size / 9)
	var p := Vector2(x, pos.y)
	ci.draw_string_outline(f, p + Vector2(o * 0.6, o * 0.8), text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o * 2, Color(0, 0, 0, col.a * 0.55))
	ci.draw_string_outline(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, o * 2, Color(OUTLINE, col.a))
	ci.draw_string(f, p, text, HORIZONTAL_ALIGNMENT_LEFT, -1, size, col)
	return w


## `text` split into lines that each fit `width` at `size`, breaking at
## spaces. A word wider than the width stays on a line of its own.
static func wrap_text(text: String, size: int, width: float, font: Font = null) -> PackedStringArray:
	var f := font if font != null else display_font()
	var lines := PackedStringArray()
	var line := ""
	for word: String in text.split(" ", false):
		var trial := word if line.is_empty() else line + " " + word
		if not line.is_empty() and f.get_string_size(trial, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
			lines.push_back(line)
			line = word
		else:
			line = trial
	if not line.is_empty():
		lines.push_back(line)
	return lines


static func text_width(text: String, size: int, font: Font = null) -> float:
	var f := font if font != null else display_font()
	return f.get_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x


## Slanted panel: a parallelogram leaning like the display type.
static func slant_rect(r: Rect2, slant: float = SLANT) -> PackedVector2Array:
	var s := r.size.y * slant
	return PackedVector2Array([
		Vector2(r.position.x + s, r.position.y),
		Vector2(r.end.x + s, r.position.y),
		Vector2(r.end.x, r.end.y),
		Vector2(r.position.x, r.end.y),
	])


static func draw_slant(ci: CanvasItem, r: Rect2, col: Color, slant: float = SLANT) -> void:
	ci.draw_colored_polygon(slant_rect(r, slant), col)


static func draw_slant_outline(ci: CanvasItem, r: Rect2, col: Color, width: float, slant: float = SLANT) -> void:
	var p := slant_rect(r, slant)
	p.push_back(p[0])
	ci.draw_polyline(p, col, width, true)


static func ordinal(n: int) -> String:
	if n % 100 >= 11 and n % 100 <= 13:
		return "TH"
	match n % 10:
		1:
			return "ST"
		2:
			return "ND"
		3:
			return "RD"
	return "TH"


static func format_time(t: float) -> String:
	if t <= 0.0:
		return "-'--\"--"
	var m := int(t / 60.0)
	var s := int(t) % 60
	var cs := int(fmod(t, 1.0) * 100.0)
	return "%d'%02d\"%02d" % [m, s, cs]


static var _theme: Theme


## Godot theme for menus: slanted buttons, signal-yellow focus.
static func theme() -> Theme:
	if _theme != null:
		return _theme
	var t := Theme.new()
	t.default_font = display_font()
	t.default_font_size = 30
	var normal := _box(Color(0.07, 0.07, 0.1, 0.82), Color(1, 1, 1, 0.12))
	var hover := _box(Color(0.14, 0.14, 0.2, 0.9), Color(1, 1, 1, 0.35))
	var focus := _box(SIGNAL, SIGNAL.lightened(0.3))
	var pressed := _box(SIGNAL.darkened(0.15), SIGNAL)
	var disabled := _box(Color(0.07, 0.07, 0.1, 0.5), Color(1, 1, 1, 0.05))
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("focus", "Button", focus)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_color("font_color", "Button", INK)
	t.set_color("font_hover_color", "Button", INK)
	t.set_color("font_focus_color", "Button", ASPHALT)
	t.set_color("font_pressed_color", "Button", ASPHALT)
	t.set_color("font_hover_pressed_color", "Button", ASPHALT)
	t.set_color("font_disabled_color", "Button", DIM)
	t.set_color("font_outline_color", "Button", OUTLINE)
	t.set_constant("outline_size", "Button", 0)
	t.set_font_size("font_size", "Button", 30)
	t.set_color("font_color", "Label", INK)
	t.set_color("font_outline_color", "Label", OUTLINE)
	t.set_constant("outline_size", "Label", 6)
	t.set_font_size("font_size", "Label", 26)
	var panel := StyleBoxFlat.new()
	panel.bg_color = PANEL
	panel.skew = Vector2(SLANT * 0.5, 0.0)
	panel.set_content_margin_all(18.0)
	t.set_stylebox("panel", "PanelContainer", panel)
	_theme = t
	return t


static func _box(bg: Color, border: Color) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = border
	b.set_border_width_all(2)
	b.skew = Vector2(SLANT, 0.0)
	b.content_margin_left = 34.0
	b.content_margin_right = 34.0
	b.content_margin_top = 8.0
	b.content_margin_bottom = 8.0
	return b


## Helmet shapes in a unit square: profile facing right. The shell is the
## whole helmet, the visor its window, and the patterns the three ways a
## driver's livery can run across the shell.
const HELMET_SHELL := [
	[0.22, 0.94], [0.10, 0.80], [0.05, 0.60], [0.08, 0.38], [0.20, 0.19], [0.38, 0.07],
	[0.58, 0.04], [0.76, 0.11], [0.89, 0.26], [0.95, 0.44], [0.97, 0.60], [0.95, 0.76],
	[0.86, 0.89], [0.66, 0.95], [0.44, 0.97],
]
const HELMET_VISOR := [[0.55, 0.40], [0.93, 0.43], [0.965, 0.60], [0.60, 0.62]]
const HELMET_GLINTS := [
	[[0.64, 0.45], [0.80, 0.465], [0.74, 0.57], [0.63, 0.575]],
	[[0.70, 0.74], [0.88, 0.73], [0.875, 0.77], [0.70, 0.78]],
	[[0.68, 0.82], [0.84, 0.81], [0.83, 0.85], [0.68, 0.86]],
]
const HELMET_TRIM := [[0.60, 0.62], [0.965, 0.60], [0.965, 0.645], [0.61, 0.665]]
const HELMET_PATTERNS := {
	"stripe": [
		[0.055, 0.52], [0.085, 0.37], [0.205, 0.185], [0.38, 0.065], [0.58, 0.035], [0.765, 0.105],
		[0.895, 0.255], [0.95, 0.43], [0.80, 0.40], [0.72, 0.27], [0.60, 0.18], [0.44, 0.17],
		[0.30, 0.26], [0.20, 0.42], [0.17, 0.56],
	],
	"split": [
		[0.52, 0.045], [0.58, 0.04], [0.76, 0.11], [0.89, 0.26], [0.95, 0.44], [0.97, 0.60],
		[0.95, 0.76], [0.86, 0.89], [0.66, 0.95], [0.52, 0.965],
	],
	"band": [
		[0.05, 0.50], [0.05, 0.66], [0.58, 0.69], [0.555, 0.40],
	],
}


static func _helmet_poly(points: Array, o: Vector2, s: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p: Array in points:
		out.push_back(o + Vector2(p[0], p[1]) * s)
	return out


## A racing helmet in profile, drawn to fill the square `r`. `helmet` holds
## base, accent, trim and style (see DriverLibrary.helmet): the helmet is
## the driver's livery in miniature, so it stands in for a colour swatch.
static func draw_helmet(ci: CanvasItem, r: Rect2, helmet: Dictionary) -> void:
	var s := minf(r.size.x, r.size.y)
	var o := r.position + (r.size - Vector2(s, s)) * 0.5
	var shell := _helmet_poly(HELMET_SHELL, o, s)
	ci.draw_colored_polygon(shell, helmet.base)
	var pattern: Array = HELMET_PATTERNS.get(String(helmet.style), HELMET_PATTERNS.stripe)
	ci.draw_colored_polygon(_helmet_poly(pattern, o, s), helmet.accent)
	ci.draw_colored_polygon(_helmet_poly(HELMET_VISOR, o, s), Color("16161e"))
	ci.draw_colored_polygon(_helmet_poly(HELMET_GLINTS[0], o, s), Color("3a4658"))
	ci.draw_colored_polygon(_helmet_poly(HELMET_TRIM, o, s), helmet.trim)
	for vent: Array in [HELMET_GLINTS[1], HELMET_GLINTS[2]]:
		ci.draw_colored_polygon(_helmet_poly(vent, o, s), Color("16161e"))
	shell.push_back(shell[0])
	ci.draw_polyline(shell, OUTLINE, maxf(1.5, s * 0.05), true)


## `text` shortened with a full stop until it fits `width` at `size`.
static func fit_text(text: String, size: int, width: float, font: Font = null) -> String:
	var f := font if font != null else display_font()
	var out := text
	while out.length() > 1 and f.get_string_size(out, HORIZONTAL_ALIGNMENT_LEFT, -1, size).x > width:
		out = out.substr(0, out.length() - 2) + "."
	return out


## A menu button sized for a gamepad-first list.
static func button(text: String, min_width: float = 360.0) -> Button:
	var b := Button.new()
	b.text = text
	b.custom_minimum_size = Vector2(min_width, 58.0)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	b.focus_mode = Control.FOCUS_ALL
	return b


## Wires up/down focus neighbours in a vertical list, wrapping around.
static func chain_focus(buttons: Array) -> void:
	var n := buttons.size()
	for i in n:
		var b: Control = buttons[i]
		b.focus_neighbor_top = b.get_path_to(buttons[(i - 1 + n) % n])
		b.focus_neighbor_bottom = b.get_path_to(buttons[(i + 1) % n])
		b.focus_previous = b.focus_neighbor_top
		b.focus_next = b.focus_neighbor_bottom
