shader_type canvas_item;
#include "res://src/presentation/art/ground.gdshaderinc"
// Overworld ground over the whole view: terrain that blends across hexes, one
// clean grid over it, cloud over what is unknown, haze over what is only made
// out from afar, and one outline round the hexes in reach. `ground` and
// `state` have one texel per hex (column, row); state: r how clearly it shows
// (HexFog: 0 unknown, 1/3 made out, 2/3 remembered, 1 in sight), b in reach.
// Lengths are in hex radii.

uniform sampler2D ground : filter_nearest, repeat_disable;
uniform sampler2D state : filter_nearest, repeat_disable;
uniform vec2 dims = vec2(1.0);
uniform vec2 view = vec2(1280.0, 720.0);
uniform vec2 origin = vec2(0.0);
uniform float radius = 64.0;
uniform bool reach_on = false;
uniform vec3 reach_color = vec3(0.93, 0.72, 0.30);
uniform vec3 backdrop = vec3(0.05, 0.07, 0.09);
// Looks out of sight (terrain_look.json "_fog"): light, tint, haze.
uniform vec3 memory_look = vec3(0.74, 0.6, 0.0);
uniform vec3 survey_look = vec3(0.62, 0.3, 0.45);

const float W = 1.7320508;

vec2 centre(vec2 h) {
	return vec2(W * (h.x + 0.5 * mod(h.y, 2.0)), 1.5 * h.y);
}

vec2 hex_at(vec2 u) {
	float r0 = floor(u.y / 1.5);
	vec2 best = vec2(0.0);
	float bd = 99.0;
	for (int i = 0; i < 2; i++) {
		float r = r0 + float(i);
		vec2 h = vec2(round(u.x / W - 0.5 * mod(r, 2.0)), r);
		float d = distance(u, centre(h));
		if (d < bd) {
			bd = d;
			best = h;
		}
	}
	return best;
}

bool on_map(vec2 h) {
	return h.x >= 0.0 && h.y >= 0.0 && h.x < dims.x && h.y < dims.y;
}

vec4 ground_at(vec2 h) {
	return texelFetch(ground, ivec2(clamp(h, vec2(0.0), dims - 1.0)), 0);
}

vec4 state_at(vec2 h) {
	return on_map(h) ? texelFetch(state, ivec2(h), 0) : vec4(0.0);
}

vec3 out_of_sight(vec3 col, vec3 look, vec3 mist) {
	vec3 grey = vec3(dot(col, vec3(0.3, 0.59, 0.11)));
	return mix(mix(grey, col, look.y) * look.x, mist, look.z);
}

void fragment() {
	vec2 u = (UV * view - origin) / radius;
	vec2 h = hex_at(u);
	vec2 bend = vec2(fbm(u * 2.6), fbm(u * 2.6 + 31.7)) - 0.47;
	vec2 w = u + bend * 0.5;
	vec4 g = ground_at(hex_at(w));
	vec3 col = g.rgb * 2.0;
	vec4 seen = vec4(0.0);
	for (int i = 0; i < 6; i++) {
		float a = float(i) * 1.0471976;
		vec2 d = vec2(cos(a), sin(a));
		col += ground_at(hex_at(w + d * 0.09)).rgb;
		seen += state_at(hex_at(u + bend * 0.7 + d * 0.2));
	}
	col /= 8.0;
	seen /= 6.0;
	col = textured(col, rough_of(g), u * 5.0);
	if (canopy_of(g)) {
		col = crowns(col, u * 7.5);
	} else if (canopy_of(ground_at(hex_at(w - vec2(0.07))))) {
		col *= 0.7;
	}
	vec4 st = state_at(h);
	float clear = seen.r * 3.0;
	vec3 cloud = backdrop * (1.0 + 0.9 * fbm(u * 1.4 + 3.0)) + 0.012;
	vec3 mist = backdrop * 2.6 + 0.05 * fbm(u * 1.1 + 9.0);
	vec3 remembered = out_of_sight(col, memory_look, mist);
	// Drawn on a map, not looked at: a sketch's hatching, where there is room.
	vec3 made_out = out_of_sight(col, survey_look, mist);
	made_out *= 1.0 - 0.10 * smoothstep(18.0, 48.0, radius) * smoothstep(0.62, 0.95, sin((u.x + u.y * 0.55) * 26.0));
	col = mix(remembered, col, smoothstep(2.25, 2.75, clear));
	col = mix(made_out, col, smoothstep(1.25, 1.75, clear));

	vec2 p = u - centre(h);
	float edge = 1.0;
	float rim = 0.0;
	for (int i = 0; i < 6; i++) {
		float a = float(i) * 1.0471976;
		vec2 n = vec2(cos(a), sin(a));
		float d = W * 0.5 - dot(p, n);
		edge = min(edge, d);
		if (reach_on && st.b > 0.5 && state_at(hex_at(centre(h) + n * W)).b < 0.5) {
			rim = max(rim, 1.0 - smoothstep(1.6, 3.2, d * radius));
			rim = max(rim, 0.38 * (1.0 - smoothstep(0.0, 0.26, d)));
		}
	}
	if (reach_on && st.b < 0.5) {
		col *= 0.62;
	}
	col = mix(cloud, col, smoothstep(0.2, 0.8, clear));
	float line = 1.0 - smoothstep(0.4, 1.3, edge * radius);
	if (on_map(h)) {
		bool known = st.r > 0.17;
		col = mix(col, known ? vec3(0.03, 0.05, 0.04) : vec3(0.22, 0.27, 0.32), line * (known ? 0.42 : 0.35));
	}
	col = mix(col, reach_color, rim);
	COLOR = vec4(col, 1.0);
}
