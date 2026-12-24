shader_type canvas_item;
// The main menu's picture: ridge lines at dusk, haze between them, embers
// rising and a dark side on the left for the entries to sit on.

uniform vec2 px = vec2(1280.0, 720.0);
uniform vec3 sky_top : source_color = vec3(0.035, 0.055, 0.078);
uniform vec3 sky_low : source_color = vec3(0.60, 0.29, 0.13);
uniform vec3 ridge_near : source_color = vec3(0.022, 0.032, 0.042);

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
	for (int i = 0; i < 5; i++) {
		v += a * noise(p);
		p = p * 2.02 + 13.7;
		a *= 0.5;
	}
	return v;
}

void fragment() {
	float t = TIME;
	float aspect = px.x / max(px.y, 1.0);
	vec2 q = vec2(UV.x * aspect, UV.y);
	float glow = exp(-pow((UV.y - 0.62) * 3.2, 2.0));
	vec2 sun = vec2(aspect * 0.70, 0.58);
	vec3 col = mix(sky_top, sky_low * 0.75, glow * 0.85);
	col += sky_low * 0.9 * exp(-distance(q, sun) * 3.6);
	float cloud = fbm(vec2(q.x * 1.5 + t * 0.006, q.y * 5.0));
	col *= 0.78 + 0.5 * cloud;

	for (int i = 0; i < 5; i++) {
		float f = float(i) / 4.0;
		float base = mix(0.60, 0.94, f);
		float h = base - (fbm(vec2(q.x * mix(1.4, 2.6, f) + float(i) * 7.3, float(i) * 3.1)) - 0.35) * mix(0.30, 0.20, f);
		vec3 ridge = mix(mix(sky_low * 0.42, sky_top, 0.35), ridge_near, pow(f, 0.6));
		// Haze gathers at the foot of each ridge.
		ridge += sky_low * 0.10 * (1.0 - f) * smoothstep(h, h + 0.16, UV.y);
		col = mix(col, ridge, smoothstep(h - 1.5 / px.y, h + 1.5 / px.y, UV.y));
	}

	// Embers.
	for (int i = 0; i < 3; i++) {
		float sc = 9.0 + float(i) * 5.0;
		vec2 g = q * sc + vec2(sin(t * 0.3 + float(i)) * 0.3, t * (0.25 + 0.1 * float(i)));
		vec2 id = floor(g);
		float r = hash(id + float(i) * 19.0);
		vec2 at = vec2(hash(id + 3.1), hash(id + 8.4)) * 0.7 + 0.15;
		float d = distance(fract(g), at) / sc;
		float on = step(0.86, r) * (0.5 + 0.5 * sin(t * 1.7 + r * 40.0));
		col += vec3(1.0, 0.55, 0.2) * on * exp(-d * 900.0) * 0.9 * smoothstep(0.25, 0.8, UV.y);
	}

	col *= mix(0.32, 1.0, smoothstep(0.05, 0.62, UV.x));
	col *= 1.0 - 0.35 * pow(distance(UV, vec2(0.5)) * 1.2, 2.0);
	col += (hash(UV * px) - 0.5) * 0.012; // breaks up banding
	COLOR = vec4(col, 1.0);
}
