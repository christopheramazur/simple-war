// Shared by the battle and the overworld ground. A look is packed in a field
// texel: rgb the base colour; alpha 128 + hard * 64 + canopy * 32 + rough
// (0..31), see GroundLook.pack.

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
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x),
		mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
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
	return float(bits(t) & 31) / 31.0;
}

bool canopy_of(vec4 t) {
	return (bits(t) & 32) != 0;
}

bool hard_of(vec4 t) {
	return (bits(t) & 64) != 0;
}

// Tree crowns over `col`: round, lit from the north-west, with dark gaps.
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

// Light and dark patches, grain and relief for ground of roughness `rough`;
// `p` in the ground's own units, so the pattern moves with the map.
vec3 textured(vec3 col, float rough, vec2 p) {
	col *= 1.0 + (fbm(p * 0.13) - 0.47) * 0.5;
	col *= 1.0 + (fbm(p * 1.3 + 5.0) - 0.47) * mix(0.14, 0.38, rough);
	float lit = fbm(p * 0.55 + 40.0 + vec2(0.28)) - fbm(p * 0.55 + 40.0);
	return col * (1.0 + lit * rough * 2.0);
}
