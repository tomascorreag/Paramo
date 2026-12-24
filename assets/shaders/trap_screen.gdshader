shader_type canvas_item;
render_mode blend_premul_alpha, unshaded;

// The monitor of the camera-trap viewer, drawn OVER the photograph (Screen.png). The art's
// pure black is glass: it shows what is underneath, so the art itself is the mask. `tint` is
// added over the picture, strongest at the edges.
//
// Premultiplied blending does it all in one draw: alpha 1 covers, alpha 0 adds, and the
// little in between is the scanlines, which darken.

// The glass in art pixels (x, y, width, height; CameraTrapViewer.GLASS), and its corner
// radius.
uniform vec4 glass;
uniform float corner = 12.0;
// The glow of the screen (a palette colour, set by the viewer): how strong it is over the
// whole picture and at the rim, and how far in from the rim it takes to fall from one to the
// other, in art pixels.
uniform vec3 tint;
uniform float middle = 0.25;
uniform float strength = 0.5;
uniform float reach = 80.0;
// How much darker every other row of art pixels is: the scanlines of a CRT.
uniform float scanline = 0.1;
// Grain, one speck per art pixel: the most it brightens or darkens one, and how often it
// changes, per second.
uniform float grain = 0.035;
uniform float grain_rate = 12.0;
// Now and then a brighter line drifts down: how bright, in rows per second, and how many rows
// its trail takes to fade.
uniform float drift = 0.07;
uniform float drift_speed = 60.0;
uniform float drift_trail = 10.0;

float hash(vec3 p) {
	p = fract(p * 0.1031);
	p += dot(p, p.zyx + 31.32);
	return fract((p.x + p.y) * p.z);
}

// How lit `row` is by a line that sets off from the top every `period` seconds, a different
// one bright each time.
float drifting(float row, float time, float period) {
	float pass = floor(time / period);
	float behind = floor((time - pass * period) * drift_speed) - row;
	float trail = step(0.0, behind) * max(0.0, 1.0 - behind / drift_trail);
	return trail * trail * hash(vec3(pass, period, 7.0));
}

void fragment() {
	vec4 art = texture(TEXTURE, UV);
	if (art.a > 0.5 && art.r + art.g + art.b < 0.01) {
		vec2 at = UV / TEXTURE_PIXEL_SIZE;
		vec2 half_size = glass.zw * 0.5;
		// Distance in from the edge of the rounded rectangle.
		vec2 q = abs(at - glass.xy - half_size) - half_size + corner;
		float depth = corner - length(max(q, 0.0)) - min(max(q.x, q.y), 0.0);
		float light = 1.0 - clamp(depth / reach, 0.0, 1.0);
		// Whole rows of the art, so a line is as thick as a texel at every window size. It
		// dims the glow as well as the picture.
		vec2 texel = floor(at);
		// TIME, not world_time: the viewer is open while the world is paused.
		float speck = (hash(vec3(texel, floor(mod(TIME, 60.0) * grain_rate))) * 2.0 - 1.0) * grain;
		float row = texel.y - glass.y;
		float lit = max(speck, 0.0) + drift * (drifting(row, TIME, 7.0) + drifting(row, TIME, 11.0));
		float line = scanline * mod(texel.y, 2.0) + max(-speck, 0.0);
		COLOR = vec4((tint * mix(middle, strength, light * light) + lit) * (1.0 - line), line);
	} else {
		COLOR = vec4(art.rgb * art.a, art.a);
	}
}
