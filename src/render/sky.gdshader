// Gradient sky with a sun disc, flat cloud bands and two rings of faceted
// polygon mountains on the horizon. The mountains live in the sky so they
// never pop in, cost no geometry, and always sit behind the fogged world.
shader_type sky;
#include "res://src/render/circuit_weather.gdshaderinc"
uniform int effect;

uniform vec3 zenith_color : source_color = vec3(0.16, 0.38, 0.80);
uniform vec3 upper_color : source_color = vec3(0.36, 0.60, 0.92);
uniform vec3 horizon_color : source_color = vec3(0.76, 0.84, 0.94);
uniform vec3 below_color : source_color = vec3(0.50, 0.55, 0.60);
uniform vec3 sun_direction = vec3(0.35, 0.82, 0.45);
uniform vec3 sun_disc_color : source_color = vec3(1.0, 0.97, 0.85);
uniform float sun_disc_size = 0.035;
uniform float sun_glow = 0.35;
// Colour bands in the gradient; 0 keeps it smooth.
uniform float bands = 10.0;

uniform vec3 far_color : source_color = vec3(0.55, 0.62, 0.78);
uniform vec3 near_color : source_color = vec3(0.36, 0.48, 0.52);
uniform float far_height = 0.10;
uniform float near_height = 0.055;
uniform float far_segments = 34.0;
uniform float near_segments = 22.0;
uniform float snow_line = 2.0;
uniform vec3 snow_color : source_color = vec3(0.95, 0.96, 1.0);
uniform float seed = 1.0;

uniform vec3 cloud_color : source_color = vec3(1.0, 1.0, 1.0);
uniform float cloud_amount = 0.5;
// Stars and an emissive skyline glow for night palettes.
uniform float star_amount = 0.0;
uniform float storm;
uniform vec3 mist;
uniform float seconds;

float hash11(float p) {
	p = fract(p * 0.1031 + seed * 0.317);
	p *= p + 33.33;
	p *= p + p;
	return fract(p);
}

float hash21(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031 + seed * 0.13);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

// Returns ridge height (in elevation sine units) and the facet slope sign.
vec2 ridge(float az01, float segments, float height, float layer) {
	float x = az01 * segments;
	float i0 = floor(x);
	float t = x - i0;
	float i1 = mod(i0 + 1.0, segments);
	float h0 = hash11(i0 * 1.37 + layer * 91.7);
	float h1 = hash11(i1 * 1.37 + layer * 91.7);
	// Every other vertex is a valley so the ridge reads as separate peaks.
	h0 = mod(i0, 2.0) < 0.5 ? 0.25 + 0.75 * h0 : 0.05 + 0.35 * h0;
	h1 = mod(i1, 2.0) < 0.5 ? 0.25 + 0.75 * h1 : 0.05 + 0.35 * h1;
	float h = mix(h0, h1, t) * height;
	return vec2(h, sign(h1 - h0));
}

vec3 gradient(float y) {
	float e = clamp(y, 0.0, 1.0);
	if (bands > 0.0) {
		e = floor(e * bands * 2.2) / (bands * 2.2);
	}
	vec3 low = mix(horizon_color, upper_color, smoothstep(0.0, 0.28, e));
	return mix(low, zenith_color, smoothstep(0.22, 0.9, e));
}

// Project each phenomenon onto world directions, so it stays on its bearing
// as the player corners and looks back across the circuit.
vec3 atmosphere(vec3 col, vec3 d, float az, float sdot) {
	float t = seconds;
	if (effect == RAINBOW) {
		float radial = length(d.xy + vec2(0.11, 0.22));
		float band = (radial - 0.66) / 0.073;
		vec3 arc = 0.5 + 0.5 * cos(vec3(0.0, 2.1, 4.2) + floor(band * 7.0) * 0.72);
		col = mix(col, arc, (0.32 + 0.16 * cos(t * 0.142)) * step(0.0, band) * step(band, 1.0) * (1.0 - storm * 0.6));
	} else if (effect == HABOOB) {
		float wave = sin(az * TAU * 9.0 + t * 0.7) + sin(az * TAU * 17.0 - t * 0.59);
		float edge = 0.03 * wave + 0.376 * storm;
		float wall = 1.0 - smoothstep(edge, edge + 0.086, d.y);
		col = mix(col, vec3(0.96, 0.49, 0.22) * (0.88 + wave * 0.056), wall * storm);
	} else if (effect == HALO || effect == SALT) {
		float ring = 1.0 - smoothstep(0.0, 0.018, abs(sdot - 0.927));
		float glint = 1.0 - smoothstep(0.0, 0.04, abs(d.y - normalize(sun_direction).y));
		col += ring * (vec3(0.14, 0.18, 0.21) + vec3(0.65, 0.55, 0.27) * glint);
		if (effect == SALT) {
			col += vec3(0.85, 0.67, 0.42) * pow(max(0.0, sdot), 20.0) * glint;
		}
	} else if (effect == LIGHTNING) {
		float strike = floor(t * 0.24);
		float flash = 1.0 - smoothstep(0.01, 0.13, fract(t * 0.24));
		float y = d.y * 30.0;
		float j = floor(y);
		float jag = mix(hash11(j + strike), hash11(j + strike + 1.0), fract(y)) - 0.5;
		float x = fract(az * 6.0 + hash11(strike) + d.y * 0.41 + jag * 0.09) - 0.5;
		float fork = abs(x + max(0.0, 0.28 - d.y) * 0.6);
		float bolt = 1.0 - smoothstep(0.002, 0.009, min(abs(x), fork));
		col += vec3(0.49, 0.53, 1.0) * flash * storm * (bolt + 0.22 * exp(-abs(x) * 12.0));
	} else if (effect == AURORA) {
		for (int i = 0; i < 2; i++) {
			float phase = az * TAU * 4.0 + float(i) * 3.2 + t * 0.17;
			float floor_y = 0.24 + 0.083 * sin(phase) + 0.045 * sin(phase * 2.5 + t * 0.25);
			float height = d.y - floor_y - float(i) * 0.12;
			float pleat = 0.82 + 0.12 * sin(phase * 20.0) + 0.06 * sin(phase * 53.0);
			float curtain = smoothstep(-0.028, 0.008, height) * (1.0 - smoothstep(0.0, 0.26, height));
			col += mix(vec3(0.08, 0.94, 0.63), vec3(0.6, 0.1, 0.8), smoothstep(0.0, 0.16, height)) * pleat * curtain * 0.74;
		}
	} else if (effect == BUBBLES) {
		float rays = sin(az * TAU * 19.0 + d.y + t * 0.49) + cos(az * TAU * 35.0 - t * 0.58);
		col += vec3(0.12, 0.45, 0.47) * smoothstep(0.0, 1.0, d.y) * (0.67 + rays * 0.22);
	} else if (effect == VORTEX) {
		col += vec3(0.1, 0.34, 0.82) * pow(max(0.0, sdot), 10.0);
	} else if (effect == METEORS) {
		vec3 axis = normalize(vec3(-0.44, 0.33, -0.86));
		vec3 rel = d - axis;
		float r = length(rel);
		float stripe = rel.y + rel.x * 0.32;
		float ring = length(vec2(rel.x, stripe * 6.5));
		if (r < 0.33) {
			float stripes = floor(5.0 * sin(stripe * 48.0 + 0.27 * sin(stripe * 146.0))) * 0.04;
			col = (vec3(0.45, 0.27, 0.66) + stripes) * (1.12 - rel.x * 1.8 - r);
		}
		if (d.z < 0.0 && ring > 0.41 && ring < 0.72 && (r >= 0.33 || stripe < 0.0)) {
			col = mix(col, vec3(1.0, 0.74, 0.48), 0.7 + sin(ring * 156.0) * 0.18);
		}
		float streak = fract(az * 14.0 - d.y * 1.7 + t * 0.24);
		float trail = fract(d.y * 1.62 + t * 0.53 + hash11(floor(az * 14.0 - d.y * 1.7 + t * 0.24)));
		col += vec3(0.71, 0.87, 1.0) * step(streak, 0.016) * (1.0 - smoothstep(0.0, 0.41, trail));
	}
	return col;
}


void sky() {
	vec3 d = EYEDIR;
	float az01 = fract(atan(d.x, d.z) / TAU + 0.5);
	vec3 col = gradient(d.y);

	// Sun.
	vec3 sd = normalize(sun_direction);
	float sdot = dot(d, sd);
	float disc = smoothstep(cos(sun_disc_size), cos(sun_disc_size * 0.85), sdot);
	col += sun_disc_color * sun_glow * pow(max(sdot, 0.0), 24.0);
	col = mix(col, sun_disc_color, disc);

	// Stars.
	if (star_amount > 0.0 && d.y > 0.05) {
		vec2 cell = floor(vec2(az01 * 900.0, d.y * 300.0));
		float s = hash21(cell);
		col += vec3(step(1.0 - 0.012 * star_amount, s)) * 0.9 * smoothstep(0.05, 0.3, d.y);
	}

	// Flat cloud strips at a few elevations.
	if (cloud_amount > 0.0 && d.y > 0.02) {
		for (int k = 0; k < 3; k++) {
			float fk = float(k);
			float band_y = 0.06 + fk * 0.07;
			float thick = 0.012 + 0.006 * fk;
			float seg = floor(az01 * (16.0 + fk * 6.0));
			float on = step(1.0 - cloud_amount * 0.6, hash11(seg * 3.1 + fk * 17.0));
			float wobble = (hash11(seg * 7.7 + fk) - 0.5) * 0.02;
			float inside = step(abs(d.y - band_y - wobble), thick);
			col = mix(col, mix(cloud_color, horizon_color, 0.25 * fk), on * inside * 0.92);
		}
	}

	if (effect != NONE) {
		col = atmosphere(col, d, az01, sdot);
	}
	// Far mountain ring.
	vec2 rf = ridge(az01, far_segments, far_height, 1.0);
	if (d.y < rf.x) {
		float shade = rf.y > 0.0 ? 1.0 : 0.82;
		vec3 c = far_color * shade;
		if (d.y > snow_line * far_height) {
			c = snow_color * shade;
		}
		col = mix(c, horizon_color, 0.25);
	}
	// Near hills.
	vec2 rn = ridge(fract(az01 + 0.37), near_segments, near_height, 2.0);
	if (d.y < rn.x) {
		float shade = rn.y > 0.0 ? 1.0 : 0.8;
		col = near_color * shade;
	}

	if (d.y < 0.0) {
		col = mix(horizon_color, below_color, smoothstep(0.0, -0.2, d.y));
	}
	if (storm > 0.0) {
		// Layered banks blow across the skyline. Keep the far ridge as
		// a faint silhouette and swallow the sun and stars in the squall.
		float elevation = max(d.y, 0.0);
		float low = sin(d.x * 6.0 + seconds * 0.33) + sin(d.z * 11.0 - seconds * 0.18);
		float high = sin(d.x * 14.0 + d.z * 7.0 + seconds * 0.39);
		float tuft = sin(d.x * 26.0 + d.z * 19.0 + seconds * 0.57 + elevation * 24.0);
		float bank = floor(9.0 * (elevation + 0.043 * low + 0.033 * high + 0.018 * tuft));
		float shade = clamp(1.0 - 0.07 * bank, 0.46, 1.0);
		float veil = (effect == AURORA || effect == LIGHTNING || effect == METEORS || effect == HABOOB) ? 0.43 : 1.0;
		col = mix(col, mist * shade, veil * storm * (0.80 + 0.15 * smoothstep(0.04, 0.21, elevation)));
	}
	COLOR = col;
}
