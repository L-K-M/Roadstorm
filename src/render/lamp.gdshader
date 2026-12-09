// Unlit colour for lamps that change at runtime (brake lights, start lights).
// Colours are written straight to the screen, like the world shader.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;

uniform vec3 color = vec3(1.0, 0.2, 0.2);

void fragment() {
	ALBEDO = color;
}
