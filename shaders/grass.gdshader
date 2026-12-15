shader_type spatial;
render_mode unshaded, cull_disabled;
#include "res://shaders/common.gdshaderinc"
#include "res://shaders/shadow.gdshaderinc"

// Blades around the player (grass.gd). COLOR = blade shading x the colour of the ground under
// the clump, UV2.x = height along the blade.
global uniform vec3 hand_l;
global uniform vec3 hand_r;
uniform float reach = 16.0;

varying vec3 lit;
varying vec4 fog;

void vertex() {
	vec3 root = MODEL_MATRIX[3].xyz;
	float dist = distance(root, CAMERA_POSITION_WORLD);
	VERTEX *= 1.0 - smoothstep(reach * 0.65, reach, dist);
	float tip = UV2.x;
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	float phase = root.x * 0.8 + root.z * 0.6 + root.y * 0.3;
	vec3 push = vec3(sin(TIME * 1.7 + phase), 0.0, cos(TIME * 1.25 + phase * 1.3))
			* (0.022 + 0.018 * sin(TIME * 0.6 + phase * 0.17));
	// blades make way for the hands
	vec3 away = wp - hand_l;
	float len = length(away);
	push += away / max(len, 0.01) * (1.0 - smoothstep(0.06, 0.3, len)) * 0.2;
	away = wp - hand_r;
	len = length(away);
	push += away / max(len, 0.01) * (1.0 - smoothstep(0.06, 0.3, len)) * 0.2;
	mat3 m = mat3(MODEL_MATRIX);
	vec3 local = vec3(dot(push, m[0]), dot(push, m[1]), dot(push, m[2])) / dot(m[0], m[0]);
	VERTEX += local * tip * tip;
	float sun = sun_visibility(root);
	vec3 light = ambient_light(up_dir) * mix(0.72, 1.0, sun) + sun_light(up_dir) * (sun * (0.8 + 0.75 * tip));
	lit = tonemap(to_linear(COLOR.rgb) * (0.62 + 0.75 * tip) * light);
	fog = haze(wp, CAMERA_POSITION_WORLD);
}

void fragment() {
	ALBEDO = mix(lit, fog.rgb, fog.a);
}
