shader_type spatial;
render_mode unshaded, cull_back;
#include "res://shaders/common.gdshaderinc"

// COLOR = occlusion in crevices, UV2 = how mossy, how snowy
uniform sampler2D stone : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D detail : filter_linear_mipmap, repeat_enable;

const float TILES = 0.42;

varying vec3 wpos;
varying vec3 nrm;
varying vec3 occlusion;
varying vec2 cover;
varying vec4 fog;

void vertex() {
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	nrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	occlusion = COLOR.rgb;
	cover = UV2;
	fog = haze(wpos, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec3 n = normalize(nrm);
	vec3 w = n * n;
	w *= w;
	w /= w.x + w.y + w.z;
	vec3 p = wpos * TILES;
	vec3 t = texture(stone, p.zy).rgb * w.x + texture(stone, p.xz).rgb * w.y + texture(stone, p.xy).rgb * w.z;
	vec2 uv = p.xy;
	vec2 sun2 = sun_dir.xy;
	if (w.y >= w.x && w.y >= w.z) {
		uv = p.xz;
		sun2 = sun_dir.xz;
	} else if (w.x >= w.z) {
		uv = p.zy;
		sun2 = sun_dir.zy;
	}
	float relief = clamp(1.0 + (t.g - texture(stone, uv + sun2 * 0.009).g) * 2.4, 0.35, 1.7);
	vec3 albedo = to_linear(t) * vec3(0.86, 0.79, 0.70) * 1.15;
	float top = dot(n, up_dir);
	float moss = smoothstep(0.55, 0.9, top + (t.g - 0.5) * 1.1) * cover.x;
	float grain = texture(detail, uv * 2.0).r;
	albedo = mix(albedo, vec3(0.072, 0.115, 0.022) * (grain * 1.9 + 0.05), moss);
	float snow = smoothstep(0.18, 0.5, top + (t.g - 0.5) * 0.8) * cover.y;
	albedo = mix(albedo, vec3(0.74, 0.78, 0.86) * (0.8 + 0.4 * grain), snow);
	vec3 light = ambient_light(n) + sun_light(n) * relief;
	ALBEDO = mix(tonemap(albedo * occlusion * light), fog.rgb, fog.a);
}
