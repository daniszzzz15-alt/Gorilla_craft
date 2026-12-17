shader_type spatial;
render_mode unshaded, cull_back;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/shadow.gdshaderinc"

// COLOR = ground colour (display space) + leaf litter weight; UV = grass, sand; UV2 = rock, snow
uniform sampler2D detail : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D litter : filter_linear_mipmap_anisotropic, repeat_enable;
uniform sampler2D caustics : filter_linear_mipmap, repeat_enable;

const float TILES = 0.34;   // texture repeats per metre
uniform float sea = 3200.0;   // the planet's radius, set from WorldGen.R

varying vec3 wpos;
varying vec3 base;
varying vec4 kinds;
varying float litter_w;
varying vec3 sun_l;
varying vec3 amb_l;
varying vec3 tri;
varying vec4 fog;
varying float depth;

void vertex() {
	wpos = VERTEX;   // chunks sit at the origin
	base = to_linear(COLOR.rgb);
	litter_w = COLOR.a;
	kinds = vec4(UV, UV2);
	sun_l = sun_light(NORMAL);
	amb_l = ambient_light(NORMAL);
	vec3 w = NORMAL * NORMAL;
	w *= w;
	w *= w;
	tri = w / (w.x + w.y + w.z);
	fog = haze(wpos, CAMERA_POSITION_WORLD);
	depth = sea - length(wpos);
}

void fragment() {
	vec3 p = wpos * TILES;
	vec4 d = vec4(0.0);
	float total = 0.0;
	if (tri.x > 0.03) {
		d += texture(detail, p.zy) * tri.x;
		total += tri.x;
	}
	if (tri.y > 0.03) {
		d += texture(detail, p.xz) * tri.y;
		total += tri.y;
	}
	if (tri.z > 0.03) {
		d += texture(detail, p.xy) * tri.z;
		total += tri.z;
	}
	d /= total;
	// the strongest projection also gives relief: compare with a sample nudged towards the sun
	vec2 uv = p.xy;
	vec2 sun2 = sun_dir.xy;
	if (tri.y >= tri.x && tri.y >= tri.z) {
		uv = p.xz;
		sun2 = sun_dir.xz;
	} else if (tri.x >= tri.z) {
		uv = p.zy;
		sun2 = sun_dir.zy;
	}
	float h = dot(d, kinds);
	float h2 = dot(texture(detail, uv + sun2 * 0.007), kinds);
	float relief = clamp(1.0 + (h - h2) * 2.0, 0.35, 1.7);
	vec3 albedo = base * clamp(h * 1.9 + 0.06, 0.2, 1.9);
	albedo *= mix(vec3(1.0), vec3(1.22, 1.08, 0.66), clamp((h - 0.55) * 2.2, 0.0, 1.0) * kinds.x);
	if (litter_w > 0.02) {
		vec3 leaves = to_linear(texture(litter, uv * 0.85).rgb);
		albedo = mix(albedo, leaves * 1.15, litter_w * smoothstep(0.62, 0.38, d.r));
	}
	float wet = smoothstep(-0.45, -0.05, depth);
	albedo *= mix(1.0, 0.58, wet);

	float lit = sun_visibility(wpos);
	vec3 light = amb_l * mix(0.68, 1.0, lit) + sun_l * (lit * relief);
	if (depth > 0.05) {
		float a = texture(caustics, uv * 0.62 + TIME * vec2(0.021, 0.013)).r;
		float b = texture(caustics, uv * 0.47 - TIME * vec2(0.016, 0.022)).r;
		light += sun_l * (a * b * 3.0 * exp(-depth * 0.22));
		albedo *= mix(vec3(1.0), vec3(0.42, 0.82, 0.95), clamp(depth * 0.2, 0.0, 1.0));
	}
	ALBEDO = mix(tonemap(albedo * light), fog.rgb, fog.a);
}
