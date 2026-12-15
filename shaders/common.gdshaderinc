// Shared lighting of Gorilla Planet. No real-time lights: one sun, sky and ground ambient,
// a filmic curve and haze, all computed by hand. The Compatibility renderer puts ALBEDO on the
// screen untouched, so every colour here ends up in display space (tonemap() includes gamma).
global uniform vec3 sun_dir;
global uniform vec3 up_dir;
global uniform vec3 fog_color;
global uniform vec3 fog_sun_color;
global uniform vec2 fog_range;   // x = distance where haze starts, y = how fast it thickens

const vec3 SUN_COLOR = vec3(1.55, 1.30, 0.96);
const vec3 SKY_AMBIENT = vec3(0.34, 0.46, 0.70);
const vec3 GROUND_BOUNCE = vec3(0.24, 0.19, 0.12);

vec3 to_linear(vec3 c) {
	return c * (c * (c * 0.305306011 + 0.682171111) + 0.012522878);
}

vec3 ambient_light(vec3 n) {
	return mix(GROUND_BOUNCE, SKY_AMBIENT, dot(n, up_dir) * 0.5 + 0.5);
}

vec3 sun_light(vec3 n) {
	return SUN_COLOR * max(dot(n, sun_dir), 0.0);
}

// Filmic curve with the display gamma built in (Hejl / Burgess-Dawson).
vec3 tonemap(vec3 c) {
	vec3 x = max(c * 1.12 - 0.004, vec3(0.0));
	return (x * (6.2 * x + 0.5)) / (x * (6.2 * x + 1.7) + 0.06);
}

// rgb = haze colour in this direction, a = how much of it covers the point.
vec4 haze(vec3 wpos, vec3 eye) {
	vec3 v = wpos - eye;
	float d = length(v);
	float a = 1.0 - exp(-max(d - fog_range.x, 0.0) * fog_range.y);
	float s = max(dot(v / max(d, 0.001), sun_dir), 0.0);
	s *= s;
	s *= s;
	s *= s;
	return vec4(mix(fog_color, fog_sun_color, s), a);
}

// Vertex-lit surfaces with a linear vertex colour.
vec3 paint(vec3 linear_color, vec3 n) {
	return tonemap(linear_color * (ambient_light(n) + sun_light(n)));
}
