shader_type canvas_item;

uniform sampler2D screen_texture : hint_screen_texture, repeat_disable, filter_linear_mipmap;
uniform float blur_amount : hint_range(0.0, 4.0) = 1.8;
uniform float darken : hint_range(0.0, 0.9) = 0.36;
uniform float left_shade : hint_range(0.0, 0.85) = 0.52;

void fragment() {
	vec3 col = textureLod(screen_texture, SCREEN_UV, blur_amount).rgb;
	float side = smoothstep(0.68, 0.05, SCREEN_UV.x);
	float shade = clamp(darken + side * left_shade, 0.0, 0.88);
	// Warm slate cartoon tint without harsh black framing
	vec3 tint = vec3(0.04, 0.055, 0.085);
	col = mix(col, tint, shade);
	COLOR = vec4(col, 1.0);
}
