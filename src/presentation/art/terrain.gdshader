shader_type canvas_item;
#include "res://src/presentation/art/ground.gdshaderinc"
// Battle ground: `field` has one texel per cell (1 m). Cells are looked up
// through a noise-warped point, so a boundary between terrains wanders like a
// treeline instead of following the grid. `warp` (cells) is set from the zoom
// to stay a few pixels: closer in, the drawn edge closes on the real one. Hard
// terrain (walls, blocks) is never warped.

uniform sampler2D field : filter_nearest, repeat_disable;
uniform vec2 cells = vec2(100.0, 60.0);
uniform float warp = 0.45;
uniform float crown = 0.4; // crowns per cell
uniform float wander = 0.35; // how tightly an edge winds

vec4 cell(vec2 m) {
	return texelFetch(field, ivec2(clamp(floor(m), vec2(0.0), cells - 1.0)), 0);
}

void fragment() {
	vec2 m = UV * cells;
	vec2 bend = vec2(fbm(m * wander), fbm(m * wander + 31.7)) - 0.47;
	vec2 w = m + bend * warp * 2.4;
	if (hard_of(cell(m)) || hard_of(cell(w))) {
		w = m;
	}
	vec4 g = cell(w);
	float soft = hard_of(g) ? 0.0 : 0.3 * max(warp, 0.6);
	vec3 col = (g.rgb * 2.0 + cell(w + vec2(soft, 0.0)).rgb + cell(w - vec2(soft, 0.0)).rgb
		+ cell(w + vec2(0.0, soft)).rgb + cell(w - vec2(0.0, soft)).rgb) / 6.0;
	float rough = rough_of(g);
	col = textured(col, rough, m * 0.55);
	if (canopy_of(g)) {
		col = crowns(col, m * crown);
	} else {
		// Standing things (woods, walls) shade the ground south-east of them.
		vec4 up = cell(w - vec2(0.8 + warp * 0.5));
		if (canopy_of(up) || (hard_of(up) && !hard_of(g))) {
			col *= 0.68;
		}
		if (rough > 0.6) {
			col *= 0.86 + 0.28 * hash(floor(m));
		}
	}
	vec2 e = min(UV, 1.0 - UV) * cells / min(cells.x, cells.y);
	col *= mix(0.74, 1.0, smoothstep(0.0, 0.14, min(e.x, e.y)));
	COLOR = vec4(col, 1.0);
}
