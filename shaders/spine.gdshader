shader_type spatial;
// Book spines built from the cover texture (see Spine_Styles_A_and_D).
//   style 0 "Edge Wrap":   the cover's edge strip, slightly darkened, with a
//                          soft dark band behind the title.
//   style 1 "Blurred Art": a blurred, darkened slice from the middle of the
//                          cover, with two thin white lines.
// The cover texture is the one already loaded for the front: no new textures.
// Two-sided: from the gap above or below the pages its back must not vanish.
render_mode cull_disabled;

uniform sampler2D cover_tex : source_color, filter_linear_mipmap_anisotropic, repeat_disable;
uniform bool has_cover = false;
uniform vec4 base_color : source_color = vec4(0.18, 0.2, 0.28, 1.0);
uniform int style = 0;
// Spine width / cover width.
uniform float spine_ratio = 0.14;

// Edge Wrap
uniform float a_brightness = 0.85;
uniform vec4 a_band = vec4(0.15, 0.07, 0.85, 0.79); // x0, y0, x1, y1 in spine UV
uniform float a_band_opacity = 0.59;
uniform float a_band_soft = 0.02;

// Blurred Art
uniform float d_brightness = 0.55;
uniform float d_lod = 4.5;
uniform float d_line_top = 0.06;
uniform float d_line_bottom = 0.84;
uniform float d_line_half = 0.0022; // half thickness, in spine height
uniform float d_line_inset = 0.12;
uniform float d_line_opacity = 0.8;

float box(vec2 uv, vec4 r, float soft) {
	vec2 lo = smoothstep(r.xy - soft, r.xy + soft, uv);
	vec2 hi = 1.0 - smoothstep(r.zw - soft, r.zw + soft, uv);
	return lo.x * lo.y * hi.x * hi.y;
}

void fragment() {
	vec3 col;
	if (style == 0) {
		vec3 src = has_cover ? texture(cover_tex, vec2(UV.x * spine_ratio, UV.y)).rgb : base_color.rgb;
		col = src * a_brightness;
		col *= 1.0 - a_band_opacity * box(UV, a_band, a_band_soft);
	} else {
		vec3 src = has_cover
			? textureLod(cover_tex, vec2(0.5 - spine_ratio + UV.x * spine_ratio * 2.0, UV.y), d_lod).rgb
			: base_color.rgb;
		col = src * d_brightness;
		float in_x = step(d_line_inset, UV.x) * step(UV.x, 1.0 - d_line_inset);
		float aa = fwidth(UV.y);
		float l1 = 1.0 - smoothstep(d_line_half, d_line_half + aa, abs(UV.y - d_line_top));
		float l2 = 1.0 - smoothstep(d_line_half, d_line_half + aa, abs(UV.y - d_line_bottom));
		col = mix(col, vec3(1.0), d_line_opacity * in_x * max(l1, l2));
	}
	ALBEDO = col;
	ROUGHNESS = 0.55;
}
