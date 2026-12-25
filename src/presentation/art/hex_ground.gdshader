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
uniform float flow = 1.0; // 0 stills the water
uniform vec4 ink = vec4(0.03, 0.05, 0.04, 0.34); // the grid on known ground: colour, strength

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

// How far `p`, from its hex's centre, is from that hex's nearest side.
float inside(vec2 p) {
	vec2 a = abs(p);
	return W * 0.5 - max(a.x, dot(a, vec2(0.5, 0.8660254)));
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

// High ground at `w`, in hex `h` of look `g`: broken slopes lit from the
// north-west, falling away where the next hex is not high; mountains (rough
// ground) rise higher and keep snow.
vec3 high_ground(vec3 col, vec2 w, vec2 h, vec4 g) {
	vec2 p = w - centre(h);
	bool peak = rough_of(g) > 0.95;
	vec2 slope = vec2(0.0);
	float rise = 1.0;
	for (int i = 0; i < 6; i++) {
		float a = float(i) * 1.0471976;
		vec2 n = vec2(cos(a), sin(a));
		vec4 next = ground_at(hex_at(centre(h) + n * W));
		if (pattern_of(next) != HILLS || (peak && rough_of(next) <= 0.95)) {
			float d = W * 0.5 - dot(p, n);
			slope -= n * (1.0 - smoothstep(0.05, 0.62, d)) * 0.9;
			rise = min(rise, smoothstep(0.0, 0.5, d));
		}
	}
	float s = peak ? 2.6 : 1.9;
	vec2 q = w * s + 13.0;
	float here = crag(q);
	vec2 up = vec2(crag(q + vec2(0.06, 0.0)) - here, crag(q + vec2(0.0, 0.06)) - here) / 0.06;
	slope += up * mix(0.35, 1.0, rise) * (peak ? 0.62 : 0.26);
	float light = clamp(1.0 + dot(slope, vec2(0.7071)) * (peak ? 0.55 : 0.4), 0.45, peak ? 1.6 : 1.4);
	col = mix(col, col * vec3(1.05, 1.02, 0.96), here);
	if (peak) {
		col = mix(col, vec3(0.80, 0.83, 0.86), smoothstep(0.50, 0.66, here * rise));
	}
	return col * light;
}

vec3 out_of_sight(vec3 col, vec3 look, vec3 mist) {
	vec3 grey = vec3(dot(col, vec3(0.3, 0.59, 0.11)));
	return mix(mix(grey, col, look.y) * look.x, mist, look.z);
}

void fragment() {
	vec2 u = (UV * view - origin) / radius;
	vec2 h = hex_at(u);
	vec2 bend = vec2(fbm(u * 2.6), fbm(u * 2.6 + 31.7)) - 0.47;
	vec2 w = u + bend * 0.65;
	vec2 hw = hex_at(w);
	vec4 g = ground_at(hw);
	int kind = pattern_of(g);
	// Only a hex's rim blends with its neighbours.
	vec3 col = g.rgb;
	float land = 0.0;
	if (inside(w - centre(hw)) < 0.14) {
		col *= 2.0;
		for (int i = 0; i < 6; i++) {
			float a = float(i) * 1.0471976;
			vec2 d = vec2(cos(a), sin(a));
			col += ground_at(hex_at(w + d * 0.09)).rgb;
			if (kind == WATER) {
				land += pattern_of(ground_at(hex_at(w + d * 0.13))) == WATER ? 0.0 : 1.0;
			}
		}
		col /= 8.0;
	}
	vec2 us = u + bend * 0.7;
	vec2 hs = hex_at(us);
	vec4 seen = state_at(hs);
	if (inside(us - centre(hs)) < 0.21) {
		seen = vec4(0.0);
		for (int i = 0; i < 6; i++) {
			float a = float(i) * 1.0471976;
			seen += state_at(hex_at(us + vec2(cos(a), sin(a)) * 0.2));
		}
		seen /= 6.0;
	}
	vec3 bare = col;
	col = textured(col, rough_of(g), u * 5.0);
	if (kind == WOODS) {
		col = crowns(col, u * 7.5);
	} else if (kind == WATER) {
		col = water(bare, u * 9.0, smoothstep(0.0, 0.5, land / 6.0), TIME * flow);
	} else {
		if (kind == HILLS) {
			col = high_ground(col, w, hw, g);
		} else if (kind == DUNES) {
			col = dunes(col, u * 6.0);
		} else if (kind == TUFTS) {
			col = tufts(col, u * 9.0, rough_of(g));
		} else if (kind == STONES) {
			col = lumps(col, u * 7.0, 0.5, vec3(1.2));
		} else if (kind == PLAIN) {
			// Meadows: drier and greener patches, and trees in small copses.
			float dry = smoothstep(0.42, 0.62, fbm(u * 0.9 + 21.0));
			col *= mix(vec3(0.92, 0.95, 0.90), vec3(1.05, 0.98, 0.87), dry);
			float copse = 0.02 + 0.5 * smoothstep(0.62, 0.86, noise(u * 1.15 + 5.0));
			vec3 wooded = lumps(col, u * 6.5, copse, vec3(0.62, 0.80, 0.56));
			col = mix(col, wooded, smoothstep(24.0, 42.0, radius));
		}
		if (pattern_of(ground_at(hex_at(w - vec2(0.07)))) == WOODS) {
			col *= 0.7;
		}
	}
	vec4 st = state_at(h);
	float clear = seen.r * 3.0;
	if (clear < 2.75) {
		vec3 mist = backdrop * 2.6 + 0.05 * fbm(u * 1.1 + 9.0);
		vec3 remembered = out_of_sight(col, memory_look, mist);
		// Drawn on a map, not looked at: a sketch's hatching, where there is room.
		vec3 made_out = out_of_sight(col, survey_look, mist);
		made_out *= 1.0 - 0.10 * smoothstep(18.0, 48.0, radius) * smoothstep(0.62, 0.95, sin((u.x + u.y * 0.55) * 26.0));
		col = mix(remembered, col, smoothstep(2.25, 2.75, clear));
		col = mix(made_out, col, smoothstep(1.25, 1.75, clear));
	}

	vec2 p = u - centre(h);
	float edge = inside(p);
	float rim = 0.0;
	if (reach_on && st.b > 0.5 && edge < 0.27) {
		for (int i = 0; i < 6; i++) {
			float a = float(i) * 1.0471976;
			vec2 n = vec2(cos(a), sin(a));
			if (state_at(hex_at(centre(h) + n * W)).b < 0.5) {
				float d = W * 0.5 - dot(p, n);
				rim = max(rim, 1.0 - smoothstep(1.6, 3.2, d * radius));
				rim = max(rim, 0.38 * (1.0 - smoothstep(0.0, 0.26, d)));
			}
		}
	}
	if (reach_on && st.b < 0.5) {
		col *= 0.62;
	}
	if (clear < 0.8) {
		vec3 cloud = backdrop * (1.0 + 0.9 * fbm(u * 1.4 + 3.0)) + 0.012;
		col = mix(cloud, col, smoothstep(0.2, 0.8, clear));
	}
	float line = 1.0 - smoothstep(0.4, 1.3, edge * radius);
	if (on_map(h)) {
		bool known = st.r > 0.17;
		col = mix(col, known ? ink.rgb : vec3(0.22, 0.27, 0.32), line * (known ? ink.a : 0.35));
	}
	col = mix(col, reach_color, rim);
	COLOR = vec4(col, 1.0);
}
