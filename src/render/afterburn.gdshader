// The back buffer here contains the road and the cars, before the HUD.
// Keep the racing line sharp. Only the edges separate and smear under boost.
shader_type canvas_item;
render_mode unshaded;

uniform sampler2D road : hint_screen_texture, repeat_disable, filter_linear;
uniform float burn;
uniform float storm;
uniform vec3 haze;

void fragment() {
	vec2 ray = SCREEN_UV - vec2(0.5, 0.46);
	float edge = smoothstep(0.23, 0.69, length(ray));
	vec2 travel = ray * burn * edge * 0.026;
	vec3 scene = texture(road, SCREEN_UV).rgb;
	if (burn > 0.001) {
		vec3 front = texture(road, SCREEN_UV - travel).rgb;
		vec3 back = texture(road, SCREEN_UV + travel).rgb;
		scene = scene * 0.5 + vec3(back.r, (back.g + front.g) * 0.5, front.b) * 0.5;
	}
	float sky = 1.0 - smoothstep(0.18, 0.64, SCREEN_UV.y);
	scene = mix(scene, scene * 0.71 + haze * (0.07 + 0.21 * sky), storm);
	COLOR = vec4(scene, 1.0);
}
