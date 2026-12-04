shader_type spatial;
render_mode blend_mix, depth_draw_opaque, diffuse_burley, specular_disabled;

uniform sampler2D ripple_tex : filter_linear_mipmap, repeat_enable;
uniform vec3 water_color : source_color = vec3(0.035, 0.085, 0.135);
uniform vec3 ripple_tint : source_color = vec3(0.11, 0.22, 0.30);
uniform float electrified : hint_range(0.0, 1.0) = 0.0;
uniform float puddle_alpha : hint_range(0.2, 1.0) = 0.88;

varying vec3 world_pos_v;

void vertex() {
	world_pos_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
}

void fragment() {
	vec2 uv1 = world_pos_v.xz * 0.36 + vec2(TIME * 0.03, TIME * 0.02);
	vec2 uv2 = world_pos_v.xz * 0.52 - vec2(TIME * 0.02, TIME * 0.035);
	float r = (texture(ripple_tex, uv1).r + texture(ripple_tex, uv2).r) * 0.5;
	float crest = smoothstep(0.58, 0.72, r);
	vec3 col = mix(water_color, ripple_tint, crest * 0.55);

	float arc = 0.0;
	if (electrified > 0.05) {
		float wave = abs(sin(world_pos_v.x * 11.0 + TIME * 16.0) * cos(world_pos_v.z * 11.0 - TIME * 13.0));
		arc = smoothstep(0.68, 0.96, wave) * electrified;
	}

	ALBEDO = col;
	ALPHA = puddle_alpha;
	ROUGHNESS = 0.14;
	METALLIC = 0.15;
	EMISSION = vec3(0.22, 0.78, 1.0) * (arc * 2.4);
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	float lit = clamp(ndotl * 0.65 + 0.35, 0.0, 1.0) * ATTENUATION;
	float band = smoothstep(0.02, 0.08, lit) * 0.45 + smoothstep(0.32, 0.48, lit) * 0.55;
	vec3 half_vec = normalize(LIGHT + VIEW);
	float spec = smoothstep(0.92, 0.96, max(dot(NORMAL, half_vec), 0.0)) * smoothstep(0.15, 0.35, ATTENUATION);
	DIFFUSE_LIGHT += (band + spec * 0.75) * (LIGHT_COLOR / PI);
}
