shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/shadow.gdshaderinc"

// Trees and plants from tools/blender/make_nature.py.
// COLOR = tint and occlusion, UV2.x = how much the wind moves it, UV2.y = 0 plain, 1 bark, 2 leaf card.
uniform sampler2D atlas : filter_linear_mipmap, repeat_disable;
uniform sampler2D bark : filter_linear_mipmap, repeat_enable;
uniform float receives = 0.0;   // 1 for low plants that stand in the shade of trees

varying vec3 tint;
varying vec3 light;
varying vec4 fog;
varying flat float kind;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float sway = UV2.x;
	kind = UV2.y;
	if (sway > 0.0) {
		float gust = sin(TIME * 1.5 + wp.x * 0.45 + wp.z * 0.38) + 0.5 * sin(TIME * 2.7 + wp.y * 0.8 + wp.x * 0.9);
		VERTEX.x += gust * sway * 0.04;
		VERTEX.z += sin(TIME * 1.9 + wp.x * 0.6 + wp.y * 0.5) * sway * 0.032;
		if (kind > 1.5) {
			VERTEX.y += sin(TIME * 4.6 + dot(wp, vec3(3.1, 4.3, 2.7))) * 0.012 * min(sway, 1.0);
		}
	}
	tint = to_linear(COLOR.rgb);
	vec3 n = normalize(mat3(MODEL_MATRIX) * NORMAL);
	float lit = 1.0;
	if (receives > 0.5) {
		lit = sun_visibility(MODEL_MATRIX[3].xyz);
	}
	if (kind > 1.5) {
		// leaves are thin: light wraps around them and glows through when seen against the sun
		float wrap = clamp(dot(n, sun_dir) * 0.62 + 0.38, 0.0, 1.0);
		float back = max(dot(normalize(wp - CAMERA_POSITION_WORLD), sun_dir), 0.0);
		back *= back;
		back *= back;
		light = ambient_light(n) * 1.1 + SUN_COLOR * ((wrap * 0.85 + back * 0.75) * lit);
	} else {
		light = ambient_light(n) + sun_light(n) * lit;
	}
	light *= mix(0.72, 1.0, lit);
	fog = haze(wp, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec2 dx = dFdx(UV);
	vec2 dy = dFdy(UV);
	vec3 albedo = tint;
	if (kind > 1.5) {
		vec4 t = textureGrad(atlas, UV, dx, dy);
		// mip levels average the alpha away: give it back so distant crowns do not thin out
		float lod = max(0.0, 0.5 * log2(max(dot(dx, dx), dot(dy, dy))) + 11.0);
		if (t.a * (1.0 + lod * 0.26) < 0.48) {
			discard;
		}
		albedo *= to_linear(t.rgb) * 1.3;
	} else if (kind > 0.5) {
		albedo *= to_linear(textureGrad(bark, UV, dx, dy).rgb) * 1.6;
	}
	ALBEDO = mix(tonemap(albedo * light), fog.rgb, fog.a);
}
