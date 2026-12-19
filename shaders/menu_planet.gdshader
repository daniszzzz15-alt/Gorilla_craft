shader_type spatial;
render_mode unshaded, cull_back;
// The planet of the menu: ground colours come from the vertex colour (alpha = 1 on water),
// lit by a fixed sun, with a glint on the sea and a blue haze at the edge.
uniform vec3 sun = vec3(-0.55, 0.3, 0.78);
uniform vec3 haze : source_color = vec3(0.3, 0.58, 1.0);
uniform float appear = 1.0;

void fragment() {
	vec3 n = normalize((INV_VIEW_MATRIX * vec4(NORMAL, 0.0)).xyz);
	vec3 v = normalize((INV_VIEW_MATRIX * vec4(VIEW, 0.0)).xyz);
	vec3 l = normalize(sun);
	float ndl = dot(n, l);
	float day = smoothstep(-0.14, 0.5, ndl);
	vec3 albedo = pow(COLOR.rgb, vec3(2.2));
	float sea = COLOR.a;
	vec3 lit = albedo * (0.045 + 1.05 * day);
	vec3 r = reflect(-l, n);
	float glint = pow(max(dot(r, v), 0.0), 55.0) * sea * day;
	float fres = pow(1.0 - max(dot(n, v), 0.0), 3.0);
	lit += vec3(1.0, 0.92, 0.8) * glint * 0.9;
	lit += haze * fres * (0.08 + 0.95 * day) * 0.85;
	// warm light along the terminator
	float dusk = smoothstep(0.0, 0.25, ndl) * (1.0 - smoothstep(0.25, 0.55, ndl));
	lit += vec3(1.0, 0.45, 0.15) * dusk * 0.05;
	ALBEDO = lit * appear;
}
