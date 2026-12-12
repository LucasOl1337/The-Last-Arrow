shader_type canvas_item;
render_mode unshaded;

uniform vec4 tint : source_color = vec4(1.0);

// Separate the painted ruins from the hard edges of playable platforms.
void fragment() {
	vec2 offset = 1.9 * TEXTURE_PIXEL_SIZE;
	vec3 c = texture(TEXTURE, UV).rgb * 0.20;
	c += texture(TEXTURE, UV + offset * vec2(1.0, 1.0)).rgb * 0.13;
	c += texture(TEXTURE, UV + offset * vec2(-1.0, 1.0)).rgb * 0.13;
	c += texture(TEXTURE, UV + offset * vec2(1.0, -1.0)).rgb * 0.13;
	c += texture(TEXTURE, UV - offset).rgb * 0.13;
	c += texture(TEXTURE, UV + offset * vec2(1.8, 0.0)).rgb * 0.07;
	c += texture(TEXTURE, UV - offset * vec2(1.8, 0.0)).rgb * 0.07;
	c += texture(TEXTURE, UV + offset * vec2(0.0, 1.8)).rgb * 0.07;
	c += texture(TEXTURE, UV - offset * vec2(0.0, 1.8)).rgb * 0.07;
	COLOR = vec4(c * tint.rgb, 1.0);
}
