shader_type canvas_item;
render_mode unshaded;

// Pixel waterfalls over the falls backdrop (art/bg_px/falls.png). Works on
// whole texels with a four-colour ramp and a few steps per second. Open
// strands and dithered edges keep the water from reading as a solid column.
// flow_time held at zero freezes it.
uniform float flow_time = 0.0;
uniform vec4 deep : source_color = vec4(0.149, 0.247, 0.420, 1.0);
uniform vec4 body : source_color = vec4(0.235, 0.384, 0.580, 1.0);
uniform vec4 light : source_color = vec4(0.400, 0.600, 0.749, 1.0);
uniform vec4 foam : source_color = vec4(0.627, 0.808, 0.878, 1.0);

const float MARGIN = 3.0;
const float STEPS = 8.0;
const float BAYER[16] = float[](0.0, 8.0, 2.0, 10.0, 12.0, 4.0, 14.0, 6.0,
		3.0, 11.0, 1.0, 9.0, 15.0, 7.0, 13.0, 5.0);

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

float bayer(vec2 p) {
	ivec2 i = ivec2(mod(p, 4.0));
	return (BAYER[i.y * 4 + i.x] + 0.5) / 16.0;
}

// One fall: its axis column, half width, top and bottom rows. Alpha is zero
// where the backdrop shows through.
vec4 fall(vec2 p, float axis, float half_width, float top, float bottom, float tick) {
	float d = abs(p.x - axis);
	float column = floor(p.x);
	float lane = hash(column * 1.31 + axis);
	// A ragged lip and a churning pool instead of straight caps.
	if (d >= half_width || p.y < top + floor(lane * 3.0) || p.y > bottom + floor(hash(column + tick) * 2.0)) {
		return vec4(0.0);
	}
	float speed = 3.0 + floor(lane * 3.0);
	float period = 7.0 + floor(lane * 9.0);
	float v = mod(p.y - tick * speed + lane * 40.0, period);
	// Some columns carry only their streaks, so the water reads as strands
	// over the backdrop. The outer columns are dithered.
	bool gap = lane < 0.3;
	if (d >= half_width - 1.0) {
		gap = mod(floor(p.x) + floor(p.y), 2.0) < 1.0;
	}
	if (p.y > bottom - 3.0) {
		return bayer(p + vec2(tick * 3.0, 0.0)) < 0.6 ? vec4(foam.rgb, 1.0) : vec4(0.0);
	}
	if (v < 1.0) {
		return vec4((lane > 0.6 ? foam : light).rgb, 1.0);
	}
	if (v < 3.0 && lane > 0.35) {
		return vec4(light.rgb, 1.0);
	}
	if (gap) {
		return vec4(0.0);
	}
	return vec4((lane < 0.55 ? deep : body).rgb, 1.0);
}

vec4 over(vec4 base, vec4 water) {
	return water.a > 0.5 ? water : base;
}

void fragment() {
	vec2 texel = floor(UV / TEXTURE_PIXEL_SIZE);
	vec4 c = texelFetch(TEXTURE, ivec2(texel), 0);
	vec2 p = texel - MARGIN + 0.5;
	float tick = floor(flow_time * STEPS);
	// Side falls from the temple ledges, then the mouth of the totem.
	c = over(c, fall(p, 149.0, 5.0, 86.0, 238.0, tick));
	c = over(c, fall(p, 331.0, 5.0, 86.0, 238.0, tick));
	c = over(c, fall(p, 240.0, 11.0 + floor((p.y - 142.0) / 30.0), 142.0, 244.0, tick));
	// Spray where each fall lands, a little wider than the fall.
	float spray = min(min(abs(p.x - 149.0), abs(p.x - 331.0)) - 5.0, abs(p.x - 240.0) - 14.0);
	if (spray < 3.0 && abs(p.y - 238.0) < 3.0 && bayer(p + vec2(tick * 5.0, tick)) < 0.25) {
		c = foam;
	}
	COLOR = vec4(c.rgb, 1.0);
}
