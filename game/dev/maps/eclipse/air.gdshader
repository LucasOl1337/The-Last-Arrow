shader_type canvas_item;
render_mode unshaded;
uniform int stage = 1;
uniform float clock = 0.0;

void fragment() {
	vec2 uv = UV;
	vec3 light = vec3(0.0);
	// Art-directed planes: masks follow the paintings, not the viewport size.
	if (stage == 1) {
		float clouds = smoothstep(0.42, 0.94, uv.y);
		uv.x += clouds * 0.007 * sin(clock * 0.37 + uv.y * 7.0);
		light = vec3(0.06, 0.05, 0.04) * clouds * (0.5 + 0.5 * sin(30.0 * uv.y + 7.0 * uv.x - clock * 0.4));
	} else if (stage == 2) {
		float fire = smoothstep(0.15, 0.45, uv.y) * (1.0 - smoothstep(0.57, 0.89, uv.y));
		uv.x += 0.0015 * fire * sin(124.0 * uv.y + 10.0 * clock + sin(91.0 * uv.x - clock * 2.0));
		light = vec3(0.11, 0.044, 0.006) * fire * (0.5 + 0.25 * sin(clock * 4.3 + uv.x * 27.0) + 0.25 * sin(clock * 7.3));
	} else if (stage == 3) {
		float lake = smoothstep(0.78, 0.92, uv.y);
		uv.x += lake * 0.004 * sin(uv.y * 278.0 + 2.0 * clock + sin(uv.x * 19.0));
		float beam = uv.x + uv.y * 0.32 + sin(clock * 0.37) * 0.018;
		float rays = max(0.0, cos(beam * 41.0) * sin(beam * 11.0));
		light = vec3(.09, .093, .068) * rays * (1.0 - lake);
	} else if (stage == 4) {
		float distance_x = abs(uv.x - (0.215 + 0.066 * (uv.y - 0.38)));
		float fall = (1.0 - smoothstep(0.008, 0.036, distance_x)) * smoothstep(0.365, 0.42, uv.y);
		float stream = sin(uv.y * 47.0 - 11.0 * clock + 5.0 * sin(690.0 * uv.x));
		uv.y += fall * 0.009 * stream;
		light = vec3(.10, .16, .125) * fall * (0.5 + 0.5 * stream);
	} else {
		vec2 p = (uv - vec2(.498,.326)) * vec2(1.78,1.0);
		float r = length(p);
		float plasma = max(0.0, 1.0 - abs(r - .257) * 14.0);
		float pulse = sin(61.0 * r + clock * 1.6 + 12.0 * atan(p.y, p.x + 0.0001));
		uv += plasma * 0.008 * p * pulse;
		light = plasma * vec3(.17,.096,.035) * (0.6 + 0.4 * pulse);
	}
	COLOR = vec4(texture(TEXTURE, clamp(uv, vec2(.001), vec2(.999))).rgb + light, 1.0);
}
