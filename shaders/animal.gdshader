shader_type spatial;
render_mode unshaded, cull_disabled;   // fins and wings are single sheets
#include "res://shaders/common.gdshaderinc"

// Legs, wings, tails and bells move here, so a whole species costs one draw call and no CPU.
// INSTANCE_CUSTOM: x = phase, y = how hard it is moving (0..1), z = rate multiplier
// Per vertex: COLOR = colour (display space), UV = how it moves, UV2.x = surface
//   0 fur, 1 scales, 2 leathery skin, 3 glossy, 4 feathers
uniform float freq = 8.0;
uniform float leg_amp = 0.45;
uniform float wing_amp = 0.0;
uniform float swim_amp = 0.0;
uniform float swim_wave = 6.0;
uniform float swim_tail = 1.0;
uniform float swim_vertical = 0.0;
uniform float pulse_amp = 0.0;
uniform float grain = 8.0;     // texture repeats per metre of the model
uniform sampler2D skin : filter_linear_mipmap_anisotropic, repeat_enable;

varying vec3 base;      // linear colour
varying vec3 nrm;
varying vec3 wpos;
varying vec3 rest;      // position in the rest pose: the texture stays on the body while the legs move
varying vec3 tri;
varying float kind;
varying vec4 fog;

void vertex() {
	float t = TIME * freq * INSTANCE_CUSTOM.z + INSTANCE_CUSTOM.x * TAU;
	float gait = INSTANCE_CUSTOM.y;
	rest = VERTEX;
	if (UV.x > 0.5 && UV.x < 1.997) {
		float p = (UV.x - 1.0) * TAU;
		float lever = max(UV.y - VERTEX.y, 0.0);
		VERTEX.z += sin(t + p) * lever * leg_amp * gait;
		VERTEX.y += max(cos(t + p), 0.0) * lever * leg_amp * 0.3 * gait;
	} else if (UV.x >= 1.997 && UV.x < 2.5) {
		VERTEX.y += sin(t) * max(abs(VERTEX.x) - UV.y, 0.0) * wing_amp;
	}
	if (swim_amp > 0.0) {
		float k = clamp(VERTEX.z * swim_tail + 0.45, 0.0, 1.0);
		float s = sin(t - VERTEX.z * swim_wave) * swim_amp * k * (0.4 + 0.6 * gait);
		if (swim_vertical > 0.5) {
			VERTEX.y += s;
		} else {
			VERTEX.x += s;
		}
	}
	if (pulse_amp > 0.0) {
		float s = sin(t) * pulse_amp;
		VERTEX.xz *= 1.0 + s;
		VERTEX.y *= 1.0 - s * 0.6;
	}
	// COLOR already holds the instance tint multiplied in
	base = to_linear(COLOR.rgb);
	nrm = normalize(mat3(MODEL_MATRIX) * NORMAL);
	kind = UV2.x;
	vec3 w = NORMAL * NORMAL;
	w *= w;
	tri = w / (w.x + w.y + w.z);
	wpos = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	fog = haze(wpos, CAMERA_POSITION_WORLD);
}

void fragment() {
	vec3 n = normalize(nrm);
	if (!FRONT_FACING) {
		n = -n;
	}
	vec3 v = normalize(CAMERA_POSITION_WORLD - wpos);
	float k = floor(kind + 0.5);
	bool fur = k < 0.5;
	bool scales = k > 0.5 && k < 1.5;
	bool leather = k > 1.5 && k < 2.5;
	bool gloss = k > 2.5 && k < 3.5;
	bool feather = k > 3.5;

	// surface detail
	vec3 p = rest * grain;
	vec3 t = texture(skin, p.zy).rgb * tri.x + texture(skin, p.xz).rgb * tri.y + texture(skin, p.xy).rgb * tri.z;
	float detail = 1.0;
	if (fur) {
		detail = 0.55 + (t.r - 0.2) * 1.5;
	} else if (scales) {
		detail = 0.55 + (t.g - 0.2) * 1.6;
	} else if (leather) {
		detail = 0.8 + (t.b - 0.45) * 0.9;
	} else if (feather) {
		detail = 0.75 + (t.r - 0.25) * 0.9;
	}
	vec3 albedo = base * clamp(detail, 0.35, 1.6);

	// light: a little wrap on soft coats, a highlight on glossy skin
	float wrap = (fur || feather) ? 0.35 : (leather ? 0.2 : 0.0);
	float ndl = clamp((dot(n, sun_dir) + wrap) / (1.0 + wrap), 0.0, 1.0);
	vec3 light = ambient_light(n) + SUN_COLOR * ndl;
	vec3 col = albedo * light;
	float ndv = clamp(dot(n, v), 0.0, 1.0);
	float rim = pow(1.0 - ndv, 3.0);
	col += (fur || feather ? vec3(0.55) : vec3(0.2)) * rim * albedo * (SKY_AMBIENT + SUN_COLOR * max(dot(n, sun_dir) * 0.5 + 0.5, 0.0) * 0.45);
	if (gloss || scales || feather) {
		vec3 h = normalize(sun_dir + v);
		float power = gloss ? 90.0 : (scales ? 28.0 : 16.0);
		float strength = gloss ? 0.9 : (scales ? 0.28 : 0.16);
		col += SUN_COLOR * pow(max(dot(n, h), 0.0), power) * strength * step(0.0, dot(n, sun_dir));
		col += SKY_AMBIENT * strength * 0.35 * rim * (gloss ? 1.0 : 0.4);
	}
	ALBEDO = mix(tonemap(col), fog.rgb, fog.a);
}
