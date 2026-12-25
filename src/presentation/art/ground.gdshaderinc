// Shared by the battle and the overworld ground. A look is packed in a field
// texel: rgb the base colour; alpha 128 + hard * 64 + pattern * 8 + rough
// (0..7), see GroundLook.pack. Patterns are GroundLook.PATTERNS, in order.
// Light comes from the north-west everywhere.

// Random values, one per lattice corner (GroundLayer.grain): one lookup in
// place of four hashes, several dozen times a pixel.
uniform sampler2D grain : filter_linear, repeat_enable;
const float GRAIN = 256.0;

const int PLAIN = 0;
const int WOODS = 1;
const int RUINS = 2;
const int WATER = 3;
const int STONES = 4;
const int TUFTS = 5;
const int HILLS = 6;
const int DUNES = 7;

// Integer hash: a lattice corner gets one value whichever cell asks for it (a
// fract() hash turns rounding differences into visible seams).
float hash(vec2 p) {
	uvec2 q = uvec2(ivec2(round(p * 8.0)));
	uint n = q.x * 1597334673u ^ q.y * 3812015801u;
	n = (n ^ (n >> 15u)) * 2654435769u;
	n = (n ^ (n >> 13u)) * 1597334677u;
	n ^= n >> 16u;
	return float(n & 0xffffffu) / 16777215.0;
}

float noise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = p - i;
	f = f * f * (3.0 - 2.0 * f);
	return textureLod(grain, (i + f + 0.5) / GRAIN, 0.0).r;
}

float fbm(vec2 p) {
	float v = 0.0;
	float a = 0.5;
	for (int i = 0; i < 4; i++) {
		v += a * noise(p);
		p = p * 2.03 + 17.1;
		a *= 0.5;
	}
	return v;
}

int bits(vec4 t) {
	return int(t.a * 255.0 + 0.5);
}

float rough_of(vec4 t) {
	return float(bits(t) & 7) / 7.0;
}

int pattern_of(vec4 t) {
	return (bits(t) >> 3) & 7;
}

bool hard_of(vec4 t) {
	return (bits(t) & 64) != 0;
}

// Light and dark patches, grain and relief for ground of roughness `rough`;
// `p` in the ground's own units, so the pattern moves with the map.
vec3 textured(vec3 col, float rough, vec2 p) {
	col *= 1.0 + (fbm(p * 0.13) - 0.47) * 0.5;
	col *= 1.0 + (fbm(p * 1.3 + 5.0) - 0.47) * mix(0.14, 0.38, rough);
	float lit = noise(p * 0.8 + 40.0 + vec2(0.3)) - noise(p * 0.8 + 40.0);
	return col * (1.0 + lit * rough * 0.75);
}

// Tree crowns over `col`: round, lit, with dark gaps.
vec3 crowns(vec3 col, vec2 p) {
	vec2 i = floor(p);
	float best = 9.0;
	vec2 off = vec2(0.0);
	float id = 0.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = i + vec2(float(x), float(y));
			vec2 at = c + 0.5 + (vec2(hash(c), hash(c + 7.7)) - 0.5) * 0.75;
			float d = distance(p, at);
			if (d < best) {
				best = d;
				off = p - at;
				id = hash(c + 3.3);
			}
		}
	}
	float light = 0.98 - dot(off, vec2(0.55, 0.65)) * 0.7 + (id - 0.5) * 0.3;
	return col * mix(light, 0.55, smoothstep(0.42, 0.72, best));
}

// Round things standing apart on `col` (boulders, single trees): a `share` of
// the lattice has one, `tint` times the ground's colour, each with its shadow.
vec3 lumps(vec3 col, vec2 p, float share, vec3 tint) {
	vec2 i = floor(p);
	float body = 0.0;
	float shadow = 0.0;
	float light = 1.0;
	for (int y = -1; y <= 1; y++) {
		for (int x = -1; x <= 1; x++) {
			vec2 c = i + vec2(float(x), float(y));
			if (hash(c + 9.1) >= share) {
				continue;
			}
			vec2 off = p - c - 0.5 - (vec2(hash(c + 1.3), hash(c + 5.9)) - 0.5) * 0.7;
			float r = 0.22 + 0.26 * hash(c + 2.7);
			float wob = 0.88 + 0.24 * noise(p * 4.0 + c);
			float here = 1.0 - smoothstep(0.82, 1.06, length(off) / (r * wob));
			shadow = max(shadow, 1.0 - smoothstep(0.7, 1.15, length(off - vec2(0.13, 0.16)) / r));
			if (here > body) {
				body = here;
				light = 1.02 - dot(off / r, vec2(0.55, 0.65)) * 0.34 + (hash(c + 3.9) - 0.5) * 0.3;
			}
		}
	}
	return mix(col * (1.0 - 0.42 * shadow), col * tint * light, body);
}

// Broken walls round what were buildings, over rubble; `p` in metres.
float wall_at(vec2 p) {
	vec2 lot = vec2(8.0, 6.5);
	vec2 i = floor(p / lot);
	vec2 f = p - i * lot;
	vec2 a = vec2(0.8) + 1.1 * vec2(hash(i), hash(i + 5.1));
	vec2 b = lot - vec2(0.8) - 1.1 * vec2(hash(i + 8.3), hash(i + 2.9));
	vec2 out_by = max(a - f, f - b);
	float d = abs(max(out_by.x, out_by.y));
	// One wall across most buildings.
	if (hash(i + 4.4) > 0.35 && max(out_by.x, out_by.y) < 0.0) {
		d = min(d, abs(f.x - mix(a.x, b.x, 0.3 + 0.4 * hash(i + 6.6))));
	}
	float standing = smoothstep(0.36, 0.48, noise(p * 0.55 + i * 3.7));
	return (1.0 - smoothstep(0.26, 0.44, d)) * standing;
}

vec3 ruins(vec3 col, vec2 p) {
	col = lumps(col * 0.92, p * 1.15, 0.4, vec3(1.22));
	float shade = wall_at(p - vec2(0.42, 0.5));
	float wall = wall_at(p);
	col *= 1.0 - 0.5 * shade * (1.0 - wall);
	float lit = 0.12 * (wall - wall_at(p - vec2(0.16)));
	return mix(col, vec3(0.60, 0.57, 0.52) * (0.86 + 0.28 * noise(p * 2.1) + lit), wall);
}

// Water: long swells, glints that drift with `time`, and a pale edge where
// `shore` (0 open water .. 1 at the bank).
vec3 water(vec3 col, vec2 p, float shore, float time) {
	float swell = fbm(p * 0.21 + vec2(time * 0.02, 0.0));
	col *= 0.72 + 0.6 * swell;
	float ripple = sin(p.y * 1.9 + fbm(p * 0.45 + vec2(time * 0.05, 0.0)) * 7.0);
	col += vec3(0.05, 0.075, 0.085) * smoothstep(0.72, 1.0, ripple) * smoothstep(0.35, 0.75, noise(p * 0.5 + 7.0));
	return mix(col, col * 1.35 + vec3(0.05, 0.06, 0.05), shore * 0.75);
}

// Standing growth: blades leaning with the wind, in clumps.
vec3 tufts(vec3 col, vec2 p, float rough) {
	float blades = noise(vec2((p.x + p.y * 0.3) * 4.2, p.y * 1.1));
	float clumps = fbm(p * 0.45 + 11.0);
	return col * (0.62 + mix(0.3, 0.55, rough) * blades + 0.5 * (clumps - 0.47));
}

// Long low ridges the wind made.
vec3 dunes(vec3 col, vec2 p) {
	float crest = p.x * 0.55 + p.y * 0.95 + fbm(p * 0.22) * 6.0;
	float f = fract(crest * 0.35);
	return col * (0.9 + 0.2 * smoothstep(0.0, 0.7, f) - 0.24 * smoothstep(0.7, 0.86, f) + 0.14 * smoothstep(0.86, 1.0, f));
}

// Height of broken high ground at `p`, 0..1, for shading by its slope.
float crag(vec2 p) {
	float r = 1.0 - abs(2.0 * noise(p) - 1.0);
	float f = 1.0 - abs(2.0 * noise(p * 2.1 + 9.3) - 1.0);
	return r * 0.62 + r * f * 0.28 + noise(p * 5.0) * 0.1;
}
