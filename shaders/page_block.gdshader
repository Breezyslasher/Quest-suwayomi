shader_type spatial;
// A stack of pages: cream with fine lines, one per few sheets, along the
// stack's depth (the block's z). The lines fade out when too fine to see.

uniform vec3 paper : source_color = vec3(0.93, 0.91, 0.86);
varying vec3 lp;

void vertex() {
	lp = VERTEX;
}

void fragment() {
	float x = lp.z * 1600.0 + sin(lp.x * 70.0 + lp.y * 40.0) * 0.35;
	float w = fwidth(x);
	float s = fract(x);
	float line = smoothstep(0.0, 0.3, s) * smoothstep(1.0, 0.7, s);
	float shade = mix(0.84 + 0.16 * line, 0.94, clamp(w * 1.5 - 0.3, 0.0, 1.0));
	ALBEDO = paper * shade;
	ROUGHNESS = 0.92;
}
