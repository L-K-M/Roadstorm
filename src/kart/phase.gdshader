// A second skin for phasing and molten cars. Keep the original silhouette
// and paint breaks visible through the moving bands.
shader_type spatial;
render_mode unshaded, cull_disabled, fog_disabled;
uniform bool molten;
uniform float seconds;

varying vec3 local;
void vertex() {
	local = VERTEX;
}
void fragment() {
	float rim = pow(1.0 - abs(dot(normalize(NORMAL), VIEW)), 2.0);
	float band = step(0.78, fract(local.y * 5.0 - seconds * 1.6 + local.z * 0.17));
	if (molten) {
		float seam = sin(local.z * 6.0 + seconds * 4.0 + sin(local.x * 17.0)) + sin(local.y * 12.0 + local.x * 5.0);
		ALBEDO = mix(vec3(0.48, 0.03, 0.02) + COLOR.rgb * 0.25, vec3(1.0, 0.49, 0.05), step(0.6, seam)) + rim * vec3(1.0, 0.7, 0.1);
		ALPHA = 1.0;
	} else {
		ALBEDO = vec3(0.21, 0.81, 1.0) + COLOR.rgb * 0.3 + rim + band * 0.18;
		ALPHA = 0.15 + 0.3 * band + rim * 0.53;
	}
}
