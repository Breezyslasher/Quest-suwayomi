shader_type spatial;
// A closed book's body: cover boards on the two big sides (each book's own
// colour, per instance) and, on the top, bottom and fore-edge, the pages (top, bottom and fore-edge): fine lines for the
// separate leaves, every page a slightly different shade, a firmer line
// between each 16-page signature, and a little shade where the block meets
// the spine. Lines are a fixed distance apart, so a thick book (many
// chapters) shows many more pages than a thin one. Drawn in the block's own
// coordinates (+Z through the pages), so one material serves every book.
render_mode cull_back;

uniform vec4 paper : source_color = vec4(0.93, 0.9, 0.83, 1.0);
// Lines about 1 mm apart: real leaves are finer than a headset pixel, so
// this is how pages read at arm's length.
uniform float leaf = 0.001;
uniform float spine_x = 0.064;
// Board thickness.
uniform float board = 0.0015;
instance uniform vec4 cover_color : source_color = vec4(0.18, 0.2, 0.28, 1.0);
// Half the book's thickness (the mesh is shared between books of one size,
// but the boards must sit at this book's faces).
instance uniform float half_t = 0.02;

varying vec3 p;
varying vec3 n;

void vertex() {
	p = VERTEX;
	n = NORMAL;
}

float hash(float x) {
	return fract(sin(x * 127.1 + 3.7) * 43758.5453);
}

void fragment() {
	// Leaves wander slightly along their length, like real pages.
	float along = p.x + p.y;
	float u = p.z / leaf + 0.12 * sin(along * 260.0 + floor(p.z / leaf) * 1.7);
	float id = floor(u);
	float f = fract(u);
	float w = fwidth(u);
	// Thin dark gap between leaves; fades out once leaves are finer than pixels.
	float d = min(f, 1.0 - f);
	float gap = 1.0 - smoothstep(0.0, 0.16 + w, d);
	float detail = 1.0 - smoothstep(0.35, 0.9, w);
	float shade = 0.95 + 0.07 * hash(id);
	// Broader bands of slightly different paper, still visible from afar.
	float band = 0.96 + 0.05 * hash(floor(p.z / (leaf * 5.0)) + 11.0);
	float signature = step(15.0, mod(id, 16.0));
	vec3 col = paper.rgb * band * mix(1.0, shade, detail);
	col *= 1.0 - detail * gap * (0.16 + 0.14 * signature);
	// Slight shade in towards the spine on the top and bottom.
	col *= 1.0 - 0.12 * smoothstep(spine_x - 0.012, spine_x, p.x);
	// The boards overhang the pages a little: a soft shadow next to them.
	col *= 0.78 + 0.22 * smoothstep(0.0, 0.0025, half_t - board - abs(p.z));
	// The covers, and the boards' thin edges round the pages.
	bool is_board = abs(n.z) > 0.5 || n.x > 0.5 || abs(p.z) > half_t - board;
	ALBEDO = is_board ? cover_color.rgb : col;
	ROUGHNESS = is_board ? 0.5 : 0.92;
}
