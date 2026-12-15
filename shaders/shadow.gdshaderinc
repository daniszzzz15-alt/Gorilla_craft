// Sun shadows of trees, rocks and animals: soft shapes drawn by shadows.gd into a small map
// that covers the ground around the player, looked up along the sun direction.
global uniform vec3 shadow_center;
global uniform vec3 shadow_x;    // map axes, already divided by the width the map covers
global uniform vec3 shadow_y;
global uniform vec3 shadow_n;
uniform sampler2D shadow_map : hint_default_black, filter_linear, repeat_disable;

// 1 = full sun, 0 = fully shaded.
float sun_visibility(vec3 wpos) {
	vec3 rel = wpos - shadow_center;
	vec3 q = rel - sun_dir * (dot(rel, shadow_n) / max(dot(sun_dir, shadow_n), 0.2));
	vec2 uv = vec2(dot(q, shadow_x), dot(q, shadow_y));
	float edge = 1.0 - smoothstep(0.4, 0.5, max(abs(uv.x), abs(uv.y)));
	return 1.0 - texture(shadow_map, uv + 0.5).r * edge;
}
