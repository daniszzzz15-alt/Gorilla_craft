shader_type sky;

global uniform vec3 sun_dir;
global uniform vec3 up_dir;
global uniform vec3 sky_x;       // a direction along the ground that travels with the player
global uniform vec3 fog_color;
global uniform vec3 fog_sun_color;
uniform float underwater = 0.0;
uniform sampler2D clouds : filter_linear_mipmap, repeat_enable;

const vec3 MIDDLE = vec3(0.45, 0.62, 0.84);
const vec3 ZENITH = vec3(0.19, 0.37, 0.67);
const vec3 ABYSS = vec3(0.012, 0.085, 0.14);

void sky() {
	float h = dot(EYEDIR, up_dir);
	vec3 col = mix(fog_color, MIDDLE, smoothstep(0.0, 0.26, h));
	col = mix(col, ZENITH, smoothstep(0.18, 0.95, h));
	col = mix(col, fog_color * 0.8, smoothstep(0.0, -0.4, h));
	float s = max(dot(EYEDIR, sun_dir), 0.0);
	float glow = pow(s, 8.0);
	col = mix(col, fog_sun_color, glow * (1.0 - 0.6 * smoothstep(0.05, 0.6, h)));
	col += vec3(1.0, 0.9, 0.7) * pow(s, 400.0) * 0.5;
	float cover = 0.0;
	if (!AT_CUBEMAP_PASS && h > -0.03) {
		vec3 north = cross(up_dir, sky_x);
		vec2 uv = vec2(dot(EYEDIR, sky_x), dot(EYEDIR, north)) / (max(h, 0.0) + 0.17);
		uv = uv * 0.12 + TIME * vec2(0.0015, 0.0006);
		float d = texture(clouds, uv).r;
		float fine = texture(clouds, uv * 2.6).b;
		cover = smoothstep(0.54, 0.82, d + (fine - 0.5) * 0.17);
		// thinner towards the sun means this side of the cloud is lit
		vec2 to_sun = vec2(dot(sun_dir, sky_x), dot(sun_dir, north));
		float d2 = texture(clouds, uv + to_sun * 0.02).r;
		float lit = clamp(0.62 + (d - d2) * 4.0 - (d - 0.62) * 0.7 + (fine - 0.5) * 0.25, 0.0, 1.0);
		vec3 body = mix(vec3(0.58, 0.64, 0.76), vec3(1.0, 0.965, 0.91), lit);
		body += vec3(0.3, 0.2, 0.08) * glow * (1.0 - cover);
		float fade = smoothstep(-0.01, 0.16, h);
		float wisp = smoothstep(0.54, 0.92, texture(clouds, uv * 0.6 + 0.37).g);
		col = mix(col, vec3(0.9, 0.92, 0.96), wisp * 0.34 * fade);
		cover *= fade;
		col = mix(col, body, cover * 0.95);
	}
	col += vec3(1.0, 0.94, 0.8) * smoothstep(0.99955, 0.99978, s) * (1.0 - cover);
	// dithering hides the bands of a smooth gradient
	col += (fract(sin(dot(EYEDIR.xy, vec2(12.9898, 78.233))) * 43758.5453) - 0.5) / 255.0;
	vec3 sea = mix(ABYSS, fog_color * 1.6, clamp(h * 0.7 + 0.35, 0.0, 1.0));
	COLOR = mix(col, sea, underwater);
}
