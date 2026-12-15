shader_type spatial;
render_mode unshaded, cull_disabled, blend_mix;
#include "res://shaders/common.gdshaderinc"

uniform sampler2D normals : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 wpos;
varying float depth;
varying vec4 fog;

void vertex() {
	float w = sin(TIME * 1.3 + VERTEX.x * 0.9 + VERTEX.z * 0.6) * sin(TIME * 1.0 + VERTEX.y * 0.8 - VERTEX.z * 0.4);
	VERTEX += normalize(VERTEX) * w * 0.07;
	wpos = VERTEX;
	depth = COLOR.r;
	fog = haze(wpos, CAMERA_POSITION_WORLD);
}

// two layers of small waves sliding across each other
vec2 ripple(vec2 p, float t) {
	return texture(normals, p * 0.12 + t * vec2(0.013, 0.008)).xy
			+ texture(normals, p * 0.34 - t * vec2(0.017, 0.021)).xy - 1.0;
}

void fragment() {
	vec3 up = normalize(wpos);
	vec3 w = up * up;
	w *= w;
	w /= w.x + w.y + w.z;
	vec3 bump = vec3(0.0);
	if (w.x > 0.03) {
		vec2 r = ripple(wpos.zy, TIME);
		bump += vec3(0.0, r.y, r.x) * w.x;
	}
	if (w.y > 0.03) {
		vec2 r = ripple(wpos.xz, TIME);
		bump += vec3(r.x, 0.0, r.y) * w.y;
	}
	if (w.z > 0.03) {
		vec2 r = ripple(wpos.xy, TIME);
		bump += vec3(r.x, r.y, 0.0) * w.z;
	}
	vec3 to_eye = CAMERA_POSITION_WORLD - wpos;
	float dist = length(to_eye);
	vec3 view = to_eye / dist;
	vec3 n = normalize(up + bump * (0.08 + 0.32 / (1.0 + dist * 0.03)));
	float high = max(dot(up, sun_dir), 0.0);
	vec3 col;
	float alpha;
	if (dot(view, up) > 0.0) {
		vec3 body = mix(vec3(0.19, 0.39, 0.37), vec3(0.025, 0.12, 0.19), smoothstep(0.02, 0.7, depth));
		body *= 0.5 + 0.8 * high;
		float f = 0.025 + 0.975 * pow(1.0 - clamp(dot(n, view), 0.0, 1.0), 5.0);
		vec3 r = reflect(-view, n);
		vec3 mirrored = mix(vec3(0.72, 0.79, 0.86), vec3(0.26, 0.44, 0.73), smoothstep(0.0, 0.6, dot(r, up)));
		col = mix(body, mirrored, min(f, 0.88));
		float glint = pow(max(dot(r, sun_dir), 0.0), 420.0);
		col += vec3(1.0, 0.86, 0.58) * glint * 1.05;
		alpha = clamp(mix(0.36, 0.94, smoothstep(0.0, 0.45, depth)) + f * 0.6 + glint, 0.0, 0.98);
		float ragged = depth + (bump.x + bump.y + bump.z) * 0.07;
		float foam = smoothstep(0.075, 0.015, ragged) * (0.55 + 0.45 * sin(TIME * 1.7 - depth * 90.0));
		col = mix(col, vec3(0.80, 0.83, 0.82) * (0.55 + 0.55 * high), foam);
		alpha = max(alpha, foam * 0.85);
	} else {
		// from below: a bright window straight up, the dark sea mirrored further out
		float window = smoothstep(0.55, 0.8, abs(dot(view, n)));
		col = mix(vec3(0.02, 0.15, 0.22), vec3(0.46, 0.71, 0.75), window);
		alpha = mix(0.92, 0.45, window);
	}
	ALBEDO = mix(col, fog.rgb, fog.a);
	ALPHA = alpha;
}
