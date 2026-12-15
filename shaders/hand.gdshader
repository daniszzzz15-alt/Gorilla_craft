shader_type spatial;
render_mode unshaded, cull_back;
#include "res://shaders/common.gdshaderinc"

// UV + UV2.x hold the rest-pose position, so the fur and creases stay on the skin when fingers bend.
uniform sampler2D skin : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 base;
varying vec3 light;
varying vec3 rest;
varying vec3 tri;
varying vec3 rim_n;
varying vec3 wpos;

void vertex() {
	base = COLOR.rgb;
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	light = sun_light(n) + ambient_light(n);
	rim_n = n;
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	rest = vec3(UV.x, UV.y, UV2.x);
	vec3 w = NORMAL * NORMAL;
	w *= w;
	tri = w / (w.x + w.y + w.z);
}

void fragment() {
	vec3 p = rest * 5.0;
	vec3 t = texture(skin, p.zy).rgb * tri.x + texture(skin, p.xz).rgb * tri.y + texture(skin, p.xy).rgb * tri.z;
	vec3 q = rest * 17.0;
	vec3 t2 = texture(skin, q.zy).rgb * tri.x + texture(skin, q.xz).rgb * tri.y + texture(skin, q.xy).rgb * tri.z;
	// pale parts of the model are bare leathery skin (fine creases), dark parts are fur
	float leather = smoothstep(0.018, 0.05, base.g);
	float fur = clamp(t.r * 2.2 - 0.1, 0.15, 2.0);
	float skin_detail = clamp(0.85 + (t2.b - 0.45) * 0.55, 0.5, 1.2);
	vec3 albedo = base * mix(fur, skin_detail, leather);
	vec3 n = normalize(rim_n);
	float rim = pow(1.0 - clamp(dot(n, normalize(CAMERA_POSITION_WORLD - wpos)), 0.0, 1.0), 3.0);
	vec3 col = albedo * light + SUN_COLOR * rim * 0.03 * (1.0 - leather) + SKY_AMBIENT * rim * 0.12 * leather;
	ALBEDO = tonemap(col);
}
