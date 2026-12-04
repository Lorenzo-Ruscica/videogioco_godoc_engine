shader_type spatial;
render_mode diffuse_burley, specular_disabled;

uniform vec4 albedo_color : source_color = vec4(1.0);
uniform sampler2D albedo_tex : source_color, filter_linear_mipmap, repeat_enable;
uniform bool use_albedo_tex = false;
uniform bool use_vertex_color = false;
uniform sampler2D detail_tex : filter_linear_mipmap, repeat_enable;
uniform bool use_detail_tex = false;
uniform float detail_strength : hint_range(0.0, 0.25) = 0.08;
uniform float detail_scale : hint_range(0.1, 2.0) = 0.38;
uniform float saturation_boost : hint_range(0.8, 1.6) = 1.18;
uniform vec3 shadow_tint : source_color = vec3(0.76, 0.83, 0.98);
uniform float rim_strength : hint_range(0.0, 0.5) = 0.14;

varying vec3 world_pos_v;
varying vec3 world_norm_v;

void vertex() {
	world_pos_v = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	world_norm_v = normalize((MODEL_MATRIX * vec4(NORMAL, 0.0)).xyz);
}

void fragment() {
	vec3 base = albedo_color.rgb;
	if (use_albedo_tex) {
		base *= texture(albedo_tex, UV).rgb;
	}
	if (use_vertex_color) {
		base *= COLOR.rgb;
	}
	if (use_detail_tex) {
		vec3 w = abs(world_norm_v);
		w = pow(w, vec3(4.0));
		w /= max(w.x + w.y + w.z, 0.001);
		float gx = texture(detail_tex, world_pos_v.zy * detail_scale).r;
		float gy = texture(detail_tex, world_pos_v.xz * detail_scale).r;
		float gz = texture(detail_tex, world_pos_v.xy * detail_scale).r;
		float grain = gx * w.x + gy * w.y + gz * w.z;
		base *= clamp(1.0 + (grain - 0.5) * 2.0 * detail_strength, 0.82, 1.14);
	}
	float l = dot(base, vec3(0.2126, 0.7152, 0.0722));
	base = clamp(mix(vec3(l), base, saturation_boost), vec3(0.0), vec3(1.0));
	ALBEDO = base;
	ROUGHNESS = 0.88;
	METALLIC = 0.0;
}

void light() {
	float ndotl = dot(NORMAL, LIGHT);
	// Wrapped factor strictly multiplied by ATTENUATION so unlit zones (ATTENUATION == 0) stay 100% pitch black
	float wrapped = clamp(ndotl * 0.68 + 0.32, 0.0, 1.0);
	float lit = wrapped * ATTENUATION;

	// 3-step soft cel bands (PEAK / Content Warning flat-shaded graphic look without harsh jagged aliasing)
	float band_dark_gate = smoothstep(0.008, 0.038, lit);
	float band_mid = smoothstep(0.14, 0.22, lit);
	float band_high = smoothstep(0.42, 0.52, lit);
	float band_peak = smoothstep(0.85, 1.15, lit);

	float toon_level = band_dark_gate * 0.25
		+ band_mid * 0.37
		+ band_high * 0.38
		+ band_peak * 0.18;

	vec3 band_tint = mix(shadow_tint, vec3(1.0), clamp(band_mid * 0.75 + band_high * 0.25, 0.0, 1.0));

	// Subtle stylized cartoon rim only on lit surfaces
	float fresnel = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float rim_raw = pow(fresnel, 3.2) * smoothstep(-0.05, 0.35, ndotl) * smoothstep(0.06, 0.25, ATTENUATION);
	float rim = smoothstep(0.36, 0.54, rim_raw) * rim_strength;

	vec3 light_rgb = LIGHT_COLOR / PI;
	DIFFUSE_LIGHT += (toon_level * band_tint + vec3(rim)) * light_rgb;
}
