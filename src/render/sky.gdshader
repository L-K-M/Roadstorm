// Gradient sky with a sun disc, flat cloud bands and two rings of faceted
// polygon mountains on the horizon. The mountains live in the sky so they
// never pop in, cost no geometry, and always sit behind the fogged world.
shader_type sky;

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
		col = mix(col, mist * shade, storm * (0.80 + 0.15 * smoothstep(0.04, 0.21, elevation)));
	}
	COLOR = col;
}
