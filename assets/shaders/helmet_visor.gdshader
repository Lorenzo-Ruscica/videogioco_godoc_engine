shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_nearest;
uniform float shock_glitch : hint_range(0.0, 1.0) = 0.0;
uniform float downed_pulse : hint_range(0.0, 1.0) = 0.0;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	if (shock_glitch <= 0.001 && downed_pulse <= 0.001) {
		discard;
	}

	vec2 uv = SCREEN_UV;
	if (shock_glitch > 0.001) {
		float line_band = floor(uv.y * 42.0);
		float tear = (hash12(vec2(line_band, floor(TIME * 24.0))) - 0.5) * 0.05 * shock_glitch;
		uv.x = clamp(uv.x + tear, 0.001, 0.999);
	}

	vec3 rgb = textureLod(screen_texture, uv, 0.0).rgb;

	if (shock_glitch > 0.001) {
		float spark_noise = hash12(vec2(floor(FRAGCOORD.y * 0.25), floor(TIME * 35.0)));
		rgb = mix(rgb, vec3(0.25, 0.77, 1.0), shock_glitch * 0.30 * spark_noise);
	}

	if (downed_pulse > 0.001) {
		vec2 centered = SCREEN_UV * 2.0 - 1.0;
		float r2 = dot(centered, centered);
		float edge_glow = smoothstep(0.45, 1.25, r2);
		rgb = mix(rgb, vec3(0.85, 0.1, 0.1), edge_glow * downed_pulse * 0.5);
	}

	COLOR = vec4(clamp(rgb, 0.0, 1.0), 1.0);
}
