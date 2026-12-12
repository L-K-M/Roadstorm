class_name MeshBuilder
extends RefCounted
## Accumulates flat-shaded, vertex-coloured triangles and turns them into an
## ArrayMesh.
##
## Every triangle gets its own three vertices and a face normal, which is what
## gives the faceted early-90s look: the shared world shader lights each face
## uniformly. Vertex colour alpha is a material flag, not transparency:
## 1.0 is lit, 0.0 is emissive (unlit and only lightly fogged), used for lamps,
## windows at night and neon.
##
## Winding: Godot treats clockwise triangles (as seen by the camera) as front
## faces, and the face normal points to that side. The world shader draws both
## sides and lights each from its visible side, so winding only decides which
## way the stored normal points. Avoid coplanar back-to-back faces: with
## two-sided drawing they z-fight.

const EMISSIVE_ALPHA := 0.0

var verts := PackedVector3Array()
var normals := PackedVector3Array()
var colors := PackedColorArray()
var _surface_uv := PackedVector2Array()
## Transform applied to every point passed to the helpers.
var xform := Transform3D.IDENTITY


func is_empty() -> bool:
	return verts.is_empty()


func triangle_count() -> int:
	return verts.size() / 3


func clear() -> void:
	verts.clear()
	normals.clear()
	colors.clear()
	_surface_uv.clear()
	xform = Transform3D.IDENTITY


static func emissive(c: Color) -> Color:
	return Color(c.r, c.g, c.b, EMISSIVE_ALPHA)


## Adds a triangle whose points are already in world (mesh) space.
func tri_raw(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	var n := (c - a).cross(b - a)
	var len_sq := n.length_squared()
	if len_sq < 1e-12:
		return
	n /= sqrt(len_sq)
	verts.push_back(a)
	verts.push_back(b)
	verts.push_back(c)
	normals.push_back(n)
	normals.push_back(n)
	normals.push_back(n)
	colors.push_back(col)
	colors.push_back(col)
	colors.push_back(col)


func tri(a: Vector3, b: Vector3, c: Vector3, col: Color) -> void:
	tri_raw(xform * a, xform * b, xform * c, col)


## Quad a-b-c-d, clockwise from the visible side. Non-planar quads are split
## along a-c, which keeps both halves flat-shaded.
func quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	var ta := xform * a
	var tc := xform * c
	tri_raw(ta, xform * b, tc, col)
	tri_raw(ta, tc, xform * d, col)


func quad_raw(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color) -> void:
	tri_raw(a, b, c, col)
	tri_raw(a, c, d, col)


## Optional weather coordinates. Positive y is road distance plus one,
## negative y is terrain. Leave other geometry at zero, including tunnels.
func surface_quad(a: Vector3, b: Vector3, c: Vector3, d: Vector3, col: Color,
		near_left: Vector2, far_left: Vector2, far_right: Vector2, near_right: Vector2) -> void:
	_surface_uv.resize(verts.size())
	tri_raw(a, b, c, col)
	if verts.size() > _surface_uv.size():
		_surface_uv.append_array(PackedVector2Array([near_left, far_left, far_right]))
	tri_raw(a, c, d, col)
	if verts.size() > _surface_uv.size():
		_surface_uv.append_array(PackedVector2Array([near_left, far_right, near_right]))


## Axis-aligned box in local space (after xform). `top` and `bottom` colours
## default to the side colour.
func box(center: Vector3, size: Vector3, col: Color, top: Color = Color(-1, 0, 0), skip_bottom: bool = true) -> void:
	var h := size * 0.5
	var p := [
		center + Vector3(-h.x, -h.y, -h.z), center + Vector3(h.x, -h.y, -h.z),
		center + Vector3(h.x, -h.y, h.z), center + Vector3(-h.x, -h.y, h.z),
		center + Vector3(-h.x, h.y, -h.z), center + Vector3(h.x, h.y, -h.z),
		center + Vector3(h.x, h.y, h.z), center + Vector3(-h.x, h.y, h.z),
	]
	hexahedron(p, col, top, skip_bottom)


## Eight-corner solid. Corners 0-3 are the bottom ring and 4-7 the top ring,
## both ordered (-x,-z), (+x,-z), (+x,+z), (-x,+z) in the solid's own frame.
func hexahedron(p: Array, col: Color, top: Color = Color(-1, 0, 0), skip_bottom: bool = true) -> void:
	var tc := col if top.r < 0.0 else top
	# The rings run clockwise when seen from above, so each side face is
	# bottom_i, bottom_next, top_next, top_i.
	quad(p[4], p[5], p[6], p[7], tc)
	quad(p[0], p[1], p[5], p[4], col)
	quad(p[1], p[2], p[6], p[5], col)
	quad(p[2], p[3], p[7], p[6], col)
	quad(p[3], p[0], p[4], p[7], col)
	if not skip_bottom:
		quad(p[0], p[3], p[2], p[1], col)


## Vertical prism over a convex or star-shaped polygon given as (x, z) points
## with positive signed area in (x, z) maths coordinates. Seen from above (+y)
## that order is clockwise on screen.
func prism(poly: PackedVector2Array, y0: float, y1: float, side: Color, top: Color, cap_bottom: bool = false) -> void:
	var n := poly.size()
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		quad(Vector3(a.x, y0, a.y), Vector3(b.x, y0, b.y), Vector3(b.x, y1, b.y), Vector3(a.x, y1, a.y), side)
	var c := Vector2.ZERO
	for v in poly:
		c += v
	c /= float(n)
	var cc := Vector3(c.x, y1, c.y)
	for i in n:
		var a := poly[i]
		var b := poly[(i + 1) % n]
		tri(cc, Vector3(a.x, y1, a.y), Vector3(b.x, y1, b.y), top)
	if cap_bottom:
		var cb := Vector3(c.x, y0, c.y)
		for i in n:
			var a := poly[i]
			var b := poly[(i + 1) % n]
			tri(cb, Vector3(b.x, y0, b.y), Vector3(a.x, y0, a.y), side)


## Regular n-gon prism (cylinder) standing on the y axis.
func cylinder(center: Vector3, radius: float, height: float, sides: int, side: Color, top: Color, radius_top: float = -1.0) -> void:
	var rt := radius if radius_top < 0.0 else radius_top
	var y0 := center.y
	var y1 := center.y + height
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		var pa := Vector3(cos(a0), 0.0, sin(a0))
		var pb := Vector3(cos(a1), 0.0, sin(a1))
		var b0 := center + pa * radius
		var b1 := center + pb * radius
		var t0 := Vector3(center.x, y1, center.z) + pa * rt
		var t1 := Vector3(center.x, y1, center.z) + pb * rt
		b0.y = y0
		b1.y = y0
		quad(b0, b1, t1, t0, side)
		if rt > 0.001:
			tri(Vector3(center.x, y1, center.z), t0, t1, top)


## Cone / pyramid with `sides` faces.
func cone(base_center: Vector3, radius: float, height: float, sides: int, col: Color, rot: float = 0.0, shade_alt: float = 0.0) -> void:
	var apex := base_center + Vector3(0.0, height, 0.0)
	for i in sides:
		var a0 := rot + TAU * float(i) / float(sides)
		var a1 := rot + TAU * float(i + 1) / float(sides)
		var b0 := base_center + Vector3(cos(a0), 0.0, sin(a0)) * radius
		var b1 := base_center + Vector3(cos(a1), 0.0, sin(a1)) * radius
		var c := col
		if shade_alt != 0.0 and i % 2 == 1:
			c = col.darkened(shade_alt)
		tri(b0, b1, apex, c)


## Horizontal disc (n-gon) facing up.
func disc(center: Vector3, radius: float, sides: int, col: Color) -> void:
	for i in sides:
		var a0 := TAU * float(i) / float(sides)
		var a1 := TAU * float(i + 1) / float(sides)
		tri(center, center + Vector3(cos(a0), 0.0, sin(a0)) * radius, center + Vector3(cos(a1), 0.0, sin(a1)) * radius, col)


## Generic loft: rings are arrays of points with equal counts; consecutive
## rings are connected with quads. Ring points must run clockwise when viewed
## from the end the loft starts at (looking along the loft direction), which
## makes the outside visible. `cols[i]` colours the band between point i and
## i+1 of every ring section; `section_cols` optionally overrides per section.
func loft(rings: Array, cols: Array, closed_ring: bool = true) -> void:
	for r in range(rings.size() - 1):
		var a: Array = rings[r]
		var b: Array = rings[r + 1]
		var n := a.size()
		var limit := n if closed_ring else n - 1
		for i in limit:
			var j := (i + 1) % n
			quad(a[i], b[i], b[j], a[j], cols[i % cols.size()])


## Appends another builder's geometry, transformed by this builder's xform.
func append(other: MeshBuilder) -> void:
	if not other._surface_uv.is_empty():
		_surface_uv.resize(verts.size())
		_surface_uv.append_array(other._surface_uv)
	if xform == Transform3D.IDENTITY:
		verts.append_array(other.verts)
		normals.append_array(other.normals)
		colors.append_array(other.colors)
		return
	var basis := xform.basis.inverse().transposed()
	for i in other.verts.size():
		verts.push_back(xform * other.verts[i])
		normals.push_back((basis * other.normals[i]).normalized())
	colors.append_array(other.colors)


func commit(mesh: ArrayMesh = null) -> ArrayMesh:
	var m := mesh if mesh != null else ArrayMesh.new()
	if verts.is_empty():
		return m
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	if not _surface_uv.is_empty():
		_surface_uv.resize(verts.size())
		arrays[Mesh.ARRAY_TEX_UV] = _surface_uv
	m.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return m
