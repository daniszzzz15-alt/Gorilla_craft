shader_type spatial;
render_mode unshaded, cull_back, depth_draw_never, blend_mix;
// A thin shell of clouds, made from 3D noise so that it has no seams on the sphere.
uniform vec3 sun = vec3(-0.55, 0.3, 0.78);
uniform float cover = 0.56;
varying vec3 lp;

float hash(vec3 p) {
	p = 50.0 * fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float vnoise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
			mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

float fbm(vec3 p) {
	float a = 0.5;
	float s = 0.0;
	for (int i = 0; i < 5; i++) {
		s += a * vnoise(p);
		p = p * 2.07 + vec3(11.3, 7.1, 3.7);
		a *= 0.5;
	}
	return s;
}

void vertex() {
	lp = normalize(VERTEX);
}

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	float d = fbm(lp * 3.2 + vec3(0.0, TIME * 0.004, 0.0));
	float shape = smoothstep(cover, cover + 0.2, d);
	float day = smoothstep(-0.12, 0.45, dot(n, normalize(sun)));
	ALBEDO = mix(vec3(0.015, 0.02, 0.035), vec3(1.0, 0.99, 0.97), day);
	ALPHA = shape * 0.82;
}
