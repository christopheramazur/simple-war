shader_type canvas_item;
#include "res://src/presentation/art/ground.gdshaderinc"
// Battle ground over the whole view: the field, and the country around it,
// dimmed so the edge of play is plain. `field` has one texel per cell (1 m);
// `origin` is its corner in the view and `scale` the pixels per metre. Cells
// are looked up through a noise-warped point, so a boundary between terrains
// wanders like a treeline instead of following the grid. `warp` (cells) is set
// from the zoom to stay a few pixels: closer in, the drawn edge closes on the
// real one. Hard terrain (walls, blocks) is never warped.

uniform sampler2D field : filter_nearest, repeat_disable;
uniform vec2 cells = vec2(100.0, 60.0);
uniform vec2 view = vec2(1280.0, 720.0);
uniform vec2 origin = vec2(0.0);
uniform float scale = 8.0;
uniform float warp = 0.45;
uniform float crown = 0.4; // crowns per cell
uniform float wander = 0.35; // how tightly an edge winds
uniform float flow = 1.0; // 0 stills the water
uniform vec3 backdrop = vec3(0.05, 0.07, 0.09);
// The country around the field (terrain_look.json "_surround").
uniform vec3 woods = vec3(0.24, 0.35, 0.21);
// What the player knows of the field (FieldFog): 0 unknown, 2/3 as last seen,
// 1 in sight; `fog_area` is where it lies, in metres. Looks: terrain_look.json "_fog".
uniform bool fog_on = false;
uniform sampler2D fog : filter_linear, repeat_disable;
uniform vec4 fog_area = vec4(0.0, 0.0, 1.0, 1.0);
uniform vec3 memory_look = vec3(0.74, 0.6, 0.0); // light, tint, haze
uniform vec3 unknown = vec3(0.0);
uniform vec4 surround = vec4(0.5, 0.55, 0.45, 60.0); // light, tint, share of woods, metres to fade out

vec4 cell(vec2 m) {
	return texelFetch(field, ivec2(clamp(floor(m), vec2(0.0), cells - 1.0)), 0);
}

// How much of what lies about `m` is not water.
float bank(vec2 m, float reach) {
	float land = 0.0;
	for (int i = 0; i < 12; i++) {
		float a = float(i) * 0.5235988;
		float r = reach * (0.45 + 0.55 * float(i % 3) * 0.5);
		land += pattern_of(cell(m + vec2(cos(a), sin(a)) * r)) == WATER ? 0.0 : 1.0;
	}
	return smoothstep(0.0, 0.45, land / 12.0);
}

void fragment() {
	vec2 m = (UV * view - origin) / scale;
	vec2 past = max(-m, m - cells);
	float beyond = max(max(past.x, past.y), 0.0);
	vec2 bend = vec2(fbm(m * wander), fbm(m * wander + 31.7)) - 0.47;
	vec2 w = m + bend * (warp * 2.4 + min(beyond * 0.7, 9.0));
	if (hard_of(cell(m)) || hard_of(cell(w))) {
		w = m;
	}
	vec4 g = cell(w);
	float soft = hard_of(g) ? 0.0 : 0.3 * max(warp, 0.6);
	vec3 col = (g.rgb * 2.0 + cell(w + vec2(soft, 0.0)).rgb + cell(w - vec2(soft, 0.0)).rgb
		+ cell(w + vec2(0.0, soft)).rgb + cell(w - vec2(0.0, soft)).rgb) / 6.0;
	float rough = rough_of(g);
	int kind = pattern_of(g);
	if (beyond > 0.0) {
		// Woods stand about the country, never at the edge, where they could
		// be taken for cover.
		float thick = fbm(m * 0.045 + 51.0) + (bend.x + bend.y) * 0.12 - 0.3 * (1.0 - smoothstep(1.5, 16.0, beyond + bend.x * 9.0));
		if (thick > 1.0 - surround.z || hard_of(g)) {
			bool trees = thick > 1.0 - surround.z;
			col = trees ? woods : cell(cells * 0.5).rgb;
			kind = trees ? WOODS : PLAIN;
			rough = 0.6;
		}
	}
	vec3 bare = col;
	col = textured(col, rough, m * 0.55);
	if (kind == WOODS) {
		col = crowns(col, m * crown);
	} else if (kind == WATER) {
		col = water(bare, m, bank(w, 0.9 + warp), TIME * flow);
	} else {
		if (kind == RUINS) {
			col = ruins(col, m);
		} else if (kind == STONES) {
			col = lumps(col * 0.94, m * 0.85, 0.55, vec3(1.2));
		} else if (kind == TUFTS) {
			col = tufts(col, m, rough);
		} else if (kind == DUNES) {
			col = dunes(col, m * 0.6);
		}
		// Standing things (woods, walls) shade the ground south-east of them.
		vec4 up = cell(w - vec2(0.8 + warp * 0.5));
		if (beyond <= 0.0 && ((pattern_of(up) == WOODS && kind != WOODS) || (hard_of(up) && !hard_of(g)))) {
			col *= 0.68;
		}
	}
	// The field ends in a fine pale line; past it the country falls away.
	float line = 1.0 - smoothstep(0.5, 1.6, abs(max(past.x, past.y)) * scale);
	if (beyond > 0.0) {
		vec3 grey = vec3(dot(col, vec3(0.3, 0.59, 0.11)));
		col = mix(grey, col, surround.y) * surround.x;
		col = mix(col, backdrop, smoothstep(0.0, surround.w, beyond) * 0.8);
	} else {
		float inside = -max(past.x, past.y) * scale;
		col *= mix(0.9, 1.0, smoothstep(0.0, 10.0, inside));
	}
	if (fog_on) {
		float clear = texture(fog, (m + bend * 3.0 - fog_area.xy) / fog_area.zw).r;
		vec3 grey = vec3(dot(col, vec3(0.3, 0.59, 0.11)));
		vec3 remembered = mix(mix(grey, col, memory_look.y) * memory_look.x, backdrop, memory_look.z);
		col = mix(remembered, col, smoothstep(0.72, 0.95, clear));
		col = mix(unknown, col, smoothstep(0.15, 0.55, clear));
	}
	col = mix(col, vec3(0.80, 0.80, 0.70), line * 0.35);
	COLOR = vec4(col, 1.0);
}
