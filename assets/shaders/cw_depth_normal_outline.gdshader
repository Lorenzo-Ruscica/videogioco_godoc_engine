shader_type spatial;
render_mode unshaded, depth_draw_never, depth_test_disabled, cull_disabled, fog_disabled, shadows_disabled, ambient_light_disabled;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform sampler2D depth_texture : hint_depth_texture, repeat_disable, filter_nearest;
uniform sampler2D normal_roughness_texture : hint_normal_roughness_texture, repeat_disable, filter_nearest;

uniform float outline_thickness : hint_range(0.5, 3.0) = 1.25;
uniform float depth_threshold : hint_range(0.01, 0.25) = 0.048;
uniform float normal_threshold : hint_range(0.05, 0.8) = 0.25;
uniform float outline_opacity : hint_range(0.0, 1.0) = 0.88;
uniform float ink_brightness : hint_range(0.0, 0.25) = 0.07;

void vertex() {
	POSITION = vec4(VERTEX.xy, 1.0, 1.0);
}

vec3 get_view_pos(vec2 uv, mat4 inv_proj) {
	float raw_d = textureLod(depth_texture, uv, 0.0).r;
	vec3 ndc = vec3(uv * 2.0 - 1.0, raw_d);
	vec4 view = inv_proj * vec4(ndc, 1.0);
	return view.xyz / max(view.w, 0.00001);
}

vec3 get_view_normal(vec2 uv) {
	vec3 n = textureLod(normal_roughness_texture, uv, 0.0).xyz * 2.0 - 1.0;
	float len = length(n);
	return len > 0.001 ? (n / len) : vec3(0.0, 0.0, 1.0);
}

float get_luma(vec3 c) {
	return dot(c, vec3(0.2126, 0.7152, 0.0722));
}

void fragment() {
	vec2 uv = SCREEN_UV;
	vec2 texel = (1.0 / VIEWPORT_SIZE) * outline_thickness;

	vec2 uv_u = clamp(uv + vec2(0.0, texel.y), vec2(0.001), vec2(0.999));
	vec2 uv_d = clamp(uv - vec2(0.0, texel.y), vec2(0.001), vec2(0.999));
	vec2 uv_l = clamp(uv - vec2(texel.x, 0.0), vec2(0.001), vec2(0.999));
	vec2 uv_r = clamp(uv + vec2(texel.x, 0.0), vec2(0.001), vec2(0.999));

	vec3 vp_c = get_view_pos(uv, INV_PROJECTION_MATRIX);
	float dc = clamp(-vp_c.z, 0.05, 80.0);
	float dist_thickness_scale = mix(1.0, 0.65, smoothstep(8.0, 26.0, dc));
	vec2 scaled_texel = texel * dist_thickness_scale;
	uv_u = clamp(uv + vec2(0.0, scaled_texel.y), vec2(0.001), vec2(0.999));
	uv_d = clamp(uv - vec2(0.0, scaled_texel.y), vec2(0.001), vec2(0.999));
	uv_l = clamp(uv - vec2(scaled_texel.x, 0.0), vec2(0.001), vec2(0.999));
	uv_r = clamp(uv + vec2(scaled_texel.x, 0.0), vec2(0.001), vec2(0.999));
	float du = clamp(-get_view_pos(uv_u, INV_PROJECTION_MATRIX).z, 0.05, 80.0);
	float dd = clamp(-get_view_pos(uv_d, INV_PROJECTION_MATRIX).z, 0.05, 80.0);
	float dl = clamp(-get_view_pos(uv_l, INV_PROJECTION_MATRIX).z, 0.05, 80.0);
	float dr = clamp(-get_view_pos(uv_r, INV_PROJECTION_MATRIX).z, 0.05, 80.0);

	vec3 nc = get_view_normal(uv);
	vec3 nu = get_view_normal(uv_u);
	vec3 nd = get_view_normal(uv_d);
	vec3 nl = get_view_normal(uv_l);
	vec3 nr = get_view_normal(uv_r);

	vec3 view_dir = normalize(-vp_c);
	float ndotv = clamp(dot(nc, view_dir), 0.08, 1.0);

	float depth_diff = max(max(abs(du - dc), abs(dd - dc)), max(abs(dl - dc), abs(dr - dc)));
	float rel_depth = (depth_diff * ndotv) / dc;
	float depth_edge = smoothstep(depth_threshold, depth_threshold * 1.65, rel_depth);

	float norm_diff = max(max(1.0 - dot(nc, nu), 1.0 - dot(nc, nd)), max(1.0 - dot(nc, nl), 1.0 - dot(nc, nr)));
	float dist_fade = 1.0 - smoothstep(11.0, 26.0, dc) * 0.65;
	float normal_edge = smoothstep(normal_threshold, normal_threshold + 0.18, norm_diff) * dist_fade;

	float edge = max(depth_edge, normal_edge * 0.88);

	vec3 scene_hdr = textureLod(screen_texture, uv, 0.0).rgb;
	float luma_c = get_luma(scene_hdr);
	float luma_max = max(
		luma_c,
		max(
			max(get_luma(textureLod(screen_texture, uv_u, 0.0).rgb), get_luma(textureLod(screen_texture, uv_d, 0.0).rgb)),
			max(get_luma(textureLod(screen_texture, uv_l, 0.0).rgb), get_luma(textureLod(screen_texture, uv_r, 0.0).rgb))
		)
	);

	// Zero outlines in pitch-black darkness; slight softening inside intense flashlight glare
	float dark_gate = smoothstep(0.001, 0.010, luma_max);
	float glare_soften = 1.0 - smoothstep(1.15, 2.8, luma_c) * 0.38;

	ALBEDO = scene_hdr * ink_brightness;
	ALPHA = clamp(edge * outline_opacity * dark_gate * glare_soften, 0.0, 1.0);
}
