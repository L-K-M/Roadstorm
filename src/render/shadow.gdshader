// Soft-edged blob shadow under cars. Vertex colour alpha carries the falloff.
shader_type spatial;
render_mode unshaded, blend_mix, depth_draw_never, cull_disabled, fog_disabled, shadows_disabled;

uniform float strength = 0.42;

void fragment() {
	ALBEDO = vec3(0.0);
	ALPHA = COLOR.a * strength;
}
