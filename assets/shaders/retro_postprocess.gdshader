shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float grain_intensity : hint_range(0.0, 0.15) = 0.025;
uniform float color_levels : hint_range(16.0, 256.0) = 56.0;
uniform float vignette_strength : hint_range(0.0, 1.0) = 0.28;

float hash12(vec2 p) {
	vec3 p3 = fract(vec3(p.xyx) * 0.1031);
	p3 += dot(p3, p3.yzx + 33.33);
	return fract((p3.x + p3.y) * p3.z);
}

void fragment() {
	vec4 col = textureLod(screen_texture, SCREEN_UV, 0.0);
	vec3 rgb = floor(col.rgb * color_levels + 0.5) / color_levels;
	float noise = (hash12(FRAGCOORD.xy + fract(TIME) * 1000.0) - 0.5) * grain_intensity;
	rgb += vec3(noise);
	vec2 centered = SCREEN_UV * 2.0 - 1.0;
	float vig = 1.0 - dot(centered, centered) * vignette_strength * 0.5;
	rgb *= clamp(vig, 0.0, 1.0);
	COLOR = vec4(clamp(rgb, 0.0, 1.0), 1.0);
}
