shader_type spatial;
render_mode unshaded, cull_front, depth_draw_never, blend_add;
// Glow around the planet: the inside of a slightly larger sphere, brightest next to the planet's edge.
uniform vec3 sun = vec3(-0.55, 0.3, 0.78);
uniform vec3 glow : source_color = vec3(0.25, 0.55, 1.0);
uniform float strength = 1.0;
uniform float reach = 0.3;

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	float c = abs(dot(n, v));
	float t = clamp(c / reach, 0.0, 1.0);
	float a = pow(t, 1.4) * (1.0 - t * 0.35);
	float lit = 0.25 + 0.9 * smoothstep(-0.4, 0.6, dot(-n, normalize(sun)) * -1.0 + 0.0);
	ALBEDO = glow * a * lit * strength;
}
