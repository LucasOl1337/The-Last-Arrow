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

const float MARGIN = 6.0;
const float STEPS = 10.0;

float hash(float n) {
	return fract(sin(n * 12.9898) * 43758.5453);
}

// Per-pixel noise that changes every step, for foam and spray.
float churn(vec2 p, float tick) {
	return hash(floor(p.x) * 7.31 + floor(p.y) * 3.17 + mod(tick, 64.0) * 1.73);
}

// One fall: its axis column, half width, top and bottom rows. Alpha is zero
// where the backdrop shows through. Every fall stays clear of the blocks in
// sim/maps.gd: they land on painted ledges, never on a platform.
vec4 fall(vec2 p, float axis, float half_width, float top, float bottom, float tick) {
	float d = abs(p.x - axis);
	float column = floor(p.x);
	float lane = hash(column * 1.31 + axis);
	// A ragged lip, and foam whose depth changes per column and step.
	float foam_top = bottom - 2.0 - floor(hash(column * 0.7 + tick) * 5.0);
	if (d >= half_width || p.y < top + floor(lane * 5.0) || p.y > bottom) {
		return vec4(0.0);
	}
	if (p.y >= foam_top) {
		return churn(p, tick) < 0.62 ? vec4(foam.rgb, 1.0) : vec4(light.rgb, 1.0);
	}
	float speed = 5.0 + floor(lane * 5.0);
	float period = 13.0 + floor(lane * 17.0);
	float v = mod(p.y - tick * speed + lane * 80.0, period);
	// Some columns carry only their streaks, so the water reads as strands
	// over the backdrop. The outer columns are dithered.
	bool gap = lane < 0.28;
	if (d >= half_width - 2.0) {
		gap = mod(floor(p.x) + floor(p.y), 2.0) < 1.0;
	}
	if (v < 2.0) {
		return vec4((lane > 0.58 ? foam : light).rgb, 1.0);
	}
	if (v < 5.0 && lane > 0.32) {
		return vec4(light.rgb, 1.0);
	}
	if (gap) {
		return vec4(0.0);
	}
	return vec4((lane < 0.55 ? deep : body).rgb, 1.0);
}

// Loose droplets around a landing, thinning out with distance.
vec4 spray(vec2 p, float axis, float half_width, float bottom, float tick) {
	float out_x = abs(p.x - axis) - half_width;
	float rise = bottom - p.y;
	if (out_x > 8.0 || rise > 8.0 || rise < -2.0) {
		return vec4(0.0);
	}
	float density = 0.34 * (1.0 - max(out_x, 0.0) / 9.0) * (1.0 - max(rise, 0.0) / 9.0);
	return churn(p + vec2(0.0, 11.0), tick) < density ? vec4(foam.rgb, 1.0) : vec4(0.0);
}

vec4 over(vec4 base, vec4 water) {
	return water.a > 0.5 ? water : base;
}

void fragment() {
	vec2 texel = floor(UV / TEXTURE_PIXEL_SIZE);
	vec4 c = texelFetch(TEXTURE, ivec2(texel), 0);
	vec2 p = floor(UV * vec2(972.0, 552.0)) - MARGIN + 0.5;
	float tick = floor(flow_time * STEPS);
	// Two tiers off the outer temple terraces on each side, then the mouth
	// of the totem pouring onto the altar, above the middle platform.
	c = over(c, fall(p, 142.0, 10.0, 220.0, 300.0, tick));
	c = over(c, fall(p, 142.0, 8.0, 312.0, 400.0, tick));
	c = over(c, fall(p, 818.0, 10.0, 220.0, 300.0, tick));
	c = over(c, fall(p, 818.0, 8.0, 312.0, 400.0, tick));
	c = over(c, fall(p, 480.0, 28.0 + floor((p.y - 284.0) / 24.0) * 2.0, 284.0, 358.0, tick));
	c = over(c, spray(p, 142.0, 10.0, 300.0, tick));
	c = over(c, spray(p, 142.0, 8.0, 400.0, tick));
	c = over(c, spray(p, 818.0, 10.0, 300.0, tick));
	c = over(c, spray(p, 818.0, 8.0, 400.0, tick));
	c = over(c, spray(p, 480.0, 34.0, 358.0, tick));
	COLOR = vec4(c.rgb, 1.0);
}
