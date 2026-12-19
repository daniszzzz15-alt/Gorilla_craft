shader_type sky;
// Night sky of the menu: a deep gradient, a faint Milky Way band and twinkling stars.
uniform vec3 top : source_color = vec3(0.012, 0.02, 0.05);
uniform vec3 bottom : source_color = vec3(0.03, 0.05, 0.1);
uniform float stars = 1.0;

float hash(vec3 p) {
	p = 50.0 * fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float star_layer(vec3 d, float scale, float threshold, float t) {
	vec3 p = d * scale;
	vec3 id = floor(p);
	vec3 f = fract(p);
	float h = hash(id);
	if (h < threshold) {
		return 0.0;
	}
	vec3 c = vec3(hash(id + 1.7), hash(id + 3.1), hash(id + 5.3)) * 0.6 + 0.2;
	float dist = length(f - c);
	float twinkle = 0.75 + 0.25 * sin(t * (0.8 + h * 3.0) + h * 40.0);
	return smoothstep(0.085, 0.0, dist) * (h - threshold) / (1.0 - threshold) * twinkle;
}

void sky() {
	vec3 d = normalize(EYEDIR);
	vec3 col = mix(bottom, top, smoothstep(-0.5, 0.9, d.y));
	float band = dot(d, normalize(vec3(0.35, 0.8, -0.45)));
	float milky = exp(-band * band * 9.0);
	float cloud = 0.6 + 0.4 * sin(d.x * 9.0 + sin(d.z * 7.0) * 2.0) * sin(d.z * 6.0 + d.y * 5.0);
	col += vec3(0.05, 0.065, 0.12) * milky * cloud;
	float s = star_layer(d, 42.0, 0.9, TIME) * 1.1 + star_layer(d, 95.0, 0.965, TIME * 1.3) * 0.9;
	vec3 tint = mix(vec3(0.75, 0.85, 1.0), vec3(1.0, 0.9, 0.75), hash(floor(d * 42.0) + 9.0));
	col += tint * s * stars * (0.7 + milky * 0.8);
	COLOR = col;
}
