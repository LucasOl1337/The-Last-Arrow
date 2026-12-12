shader_type canvas_item;
render_mode unshaded;

uniform vec4 tint : source_color = vec4(1.0);
uniform bool waterfalls = false;
uniform float flow_time = 0.0;

// A soft curtain of water underneath the solid, high-contrast playfield.
float ribbon(float x, float width) {
	return 1.0 - smoothstep(width * 0.6, width, abs(x));
}

vec3 falls(vec3 stone, vec2 uv) {
	float t = flow_time;
	float x = uv.x + 0.002 * sin(17.0 * uv.y + 1.3 * t);
	float from_center = abs(x - 0.5);
	float side = ribbon(from_center - 0.19, 0.047) * smoothstep(0.26, 0.31, uv.y);
	float front = ribbon(from_center, 0.065 + 0.024 * uv.y) * smoothstep(0.49, 0.55, uv.y);
	float veil = 0.36 * ribbon(from_center - 0.32, 0.029) * smoothstep(0.0, 0.08, uv.y);
	float streams = (front + side + veil) * (1.0 - smoothstep(0.83, 0.97, uv.y));
	float cell = floor(x * 480.0);
	float lane = fract(sin(cell * 7.219) * 3521.62);
	float streak = sin(uv.y * (17.0 + lane * 24.0) - t * (8.0 + lane * 17.0) + cell);
	float light = 0.45 + 0.25 * lane + 0.11 * streak + 0.19 * cos(x * 620.0);
	vec3 water = mix(vec3(0.11, 0.29, 0.44), vec3(0.44, 0.85, 0.96), light);
	vec3 result = mix(stone * vec3(0.82, 0.94, 1.12), water, streams * 0.65);
	float mist = ribbon(uv.y - 0.80 - 0.018 * sin(12.0 * uv.x + 0.66 * t), 0.19);
	return mix(result, vec3(0.37, 0.57, 0.73), 0.31 * mist);
}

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
	vec3 painted = c * tint.rgb;
	if (waterfalls) {
		painted = falls(painted, UV);
	}
	COLOR = vec4(painted, 1.0);
}
