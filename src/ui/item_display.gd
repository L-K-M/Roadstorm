class_name ItemDisplay
extends RefCounted
## Keep the road and the existing drift prompt clear. The upper strip
## reports a stored item or a timed effect. An adverse hit can coexist.

const K := KartItems.Kind
const BOLT := [
	"     ####  ",
	"    ####   ",
	"   ####    ",
	"  ####     ",
	" ######### ",
	"#########  ",
	"    ####   ",
	"   ####    ",
	"   ###     ",
	"  ##       ",
	"  #        ",
]
const STAR := [
	"     #     ",
	"    ###    ",
	"    ###    ",
	"###########",
	" ######### ",
	"  #######  ",
	"   #####   ",
	"  #######  ",
	"  ### ###  ",
	" ##     ## ",
	"           ",
]


static func draw(c: Control, world: RaceWorld, size: Vector2, u: float) -> void:
	var e := world.player
	var slot := e.items
	var active := slot.active != K.NONE
	var kind := slot.active if active else slot.held
	var cx := size.x * 0.5
	if kind == K.NONE:
		if world.phase == RaceWorld.Phase.COUNTDOWN:
			UiKit.draw_text(c, Vector2(cx, 51 * u), "KARTING    " + KartItems.key_hint(e.body.manual) + "  USE ITEM", int(26 * u), UiKit.INK, 1)
	elif world.phase == RaceWorld.Phase.RACING:
		var gold := world.kart.special == kind
		var tint := KartItems.tint(kind) if active else (KartMesh.GOLD if gold else KartMesh.CYAN)
		var panel := Rect2(cx - 218 * u, 12 * u, 436 * u, 76 * u)
		UiKit.draw_slant(c, panel, UiKit.PANEL)
		var x := cx - 144 * u
		_icon(c, Vector2(cx - 184 * u, 48 * u), u, gold, tint)
		var title := KartItems.title(kind)
		var font_size := int(27 * u)
		while UiKit.text_width(title, font_size) > 336 * u and font_size > 16 * u:
			font_size -= 1
		UiKit.draw_text(c, Vector2(x, 44 * u), title, font_size, tint)
		if active:
			var fraction := minf(1, slot.left / KartItems.duration(kind))
			var gauge := Rect2(x, 60 * u, 239 * u, 10 * u)
			c.draw_rect(gauge, UiKit.ASPHALT)
			gauge.size.x *= fraction
			c.draw_rect(gauge, tint)
			UiKit.draw_text(c, Vector2(cx + 192 * u, 74 * u), "%.1f S" % slot.left, int(20 * u), UiKit.INK, 2)
			if slot.held != K.NONE:
				var next := "NEXT   " + KartItems.title(slot.held)
				UiKit.draw_text(c, Vector2(size.x - 32 * u, 144 * u), next, int(18 * u), UiKit.INK, 2)
		else:
			var hint := KartItems.key_hint(e.body.manual) + "   " + KartItems.hint(kind)
			UiKit.draw_text(c, Vector2(x, 73 * u), hint, int(21 * u), UiKit.INK, 0, UiKit.text_font())
	var msg := ""
	var col := UiKit.SIGNAL
	if slot.hit != K.NONE:
		msg = KartItems.title(slot.hit)
		col = Color("ff9b91")
	elif slot.cue_time > 0:
		msg = slot.cue
	elif slot.safe > 0 and not slot.protected():
		msg = "PROTECTED"
		col = UiKit.GOOD
	if msg != "":
		UiKit.draw_text(c, Vector2(32 * u, 164 * u), msg, int(22 * u), col)


static func _icon(c: Control, center: Vector2, u: float, gold: bool, col: Color) -> void:
	var rows := STAR if gold else BOLT
	var step := maxi(1, roundi(u * 4))
	var start := (center - Vector2.ONE * (step * 5.5)).round()
	for y in rows.size():
		for x in rows[y].length():
			if rows[y][x] == "#":
				c.draw_rect(Rect2(start + Vector2(x, y) * step, Vector2.ONE * step), col)
