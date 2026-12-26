shader_type canvas_item;

// Water surface shader for isometric tiles.
// Partially transparent with flow-direction-aware animation.
//
// Two noise fields:
//  - Color noise scrolls with per-material `scroll_velocity` → tiles read as flowing
//    in their own direction.
//  - Displacement noise uses project-level globals `water_disp_scroll` /
//    `water_disp_scale` (identical for every water material), so two tiles with
//    different flow directions compute the same pixel displacement at shared world
//    positions — seams line up.
//
// Low-end-GPU notes:
//  - `scroll_velocity` is precomputed on the CPU (= normalize(flow_direction) * flow_speed
//    for flowing water, or a small drift for still water).
//  - Debug branch keyed by the project-level `shader_debug` int:
//      0 = off (default), 1 = disp viz. Declared in project.godot
//      [shader_globals] — shared with wind.gdshader so diagnostics toggle in
//      lockstep.

#include "res://assets/shaders/noise_common.gdshaderinc"

// Per-material color-noise scroll (noise-space per second).
uniform vec2 scroll_velocity = vec2(0.05, 0.04);

// Global displacement-noise params — single source of truth for every water material,
// so adjacent tiles with different `scroll_velocity` still compute the same displacement
// at shared world positions. Edit in Project Settings → Shader Globals.
global uniform vec2 water_disp_scroll;
global uniform vec2 water_disp_scale;

// The world clock, in seconds — a drop-in replacement for the TIME built-in,
// written by the WorldClock autoload (scripts/systems/run/world_clock.gd). It stops
// advancing while the SceneTree is paused, so the water freezes with the rest of
// the world behind the pause menu / journal; TIME would not. Never use TIME in a
// world shader.
global uniform float world_time;

uniform float base_alpha : hint_range(0.0, 1.0) = 0.55;
uniform vec2 wave_scale = vec2(0.04, 0.04);
uniform vec2 wave_scale_2 = vec2(0.1, 0.1);
uniform float ripple_strength : hint_range(0.0, 0.5) = 0.12;
uniform float vertical_strength : hint_range(0.0, 8.0) = 2.0;
uniform float highlight_strength : hint_range(0.0, 1.0) = 0.25;
uniform float water_intensity : hint_range(0.0, 2.0) = 1.0;

// Quantization thresholds on `wave` (= combined * highlight_strength * water_intensity).
uniform float lo_threshold : hint_range(-1.0, 1.0) = -0.15;
uniform float hi_threshold : hint_range(-1.0, 1.0) = 0.15;
uniform vec3 wave_mid : source_color = vec3(0.588, 0.663, 0.757); // #96a9c1
uniform vec3 wave_hi : source_color = vec3(0.733, 0.765, 0.816);  // #bbc3d0

// 0 = off, 1 = disp viz. See project.godot [shader_globals] — same uniform
// is read by wind.gdshader (mode 2 is wind-only; water treats 2 as off).
global uniform int shader_debug;

varying vec2 world_pos;

void vertex() {
	world_pos = (MODEL_MATRIX * vec4(VERTEX, 0.0, 1.0)).xy;
}

void fragment() {
	// Per-pixel world position, offset to align with tile texture grid.
	// Must happen in fragment: rounding in vertex would linearly-interpolate
	// rounded corners and break per-pixel discretization.
	vec2 sampled = round(world_pos + vec2(0.5, 0.5));

	// Direction-invariant displacement: two opposing global scrolls, summed.
	// Identical at any shared world_pos for every water material → seams line up.
	vec2 ds = water_disp_scroll * world_time;
	vec2 dp = sampled * water_disp_scale;
	float dx = _noise(dp + ds) + _noise(dp - ds);
	float dy = _noise(dp + ds + vec2(31.0, 19.0)) + _noise(dp - ds + vec2(31.0, 19.0));
	vec2 disp = vec2(dx, dy) * 0.5;

	float v_offset = round(disp.y * vertical_strength) * TEXTURE_PIXEL_SIZE.y;
	vec2 flow_off = round(disp * ripple_strength / TEXTURE_PIXEL_SIZE) * TEXTURE_PIXEL_SIZE;
	vec4 tex = texture(TEXTURE, UV + flow_off + vec2(0.0, v_offset));

	// Directional color noise — drives the quantized highlight bands that visually
	// communicate flow direction per-material.
	vec2 scroll = scroll_velocity * world_time;
	float n1 = _noise(sampled * wave_scale + scroll);
	float n2 = _noise(sampled * wave_scale_2 + scroll * 0.7 + vec2(43.0, 17.0));
	float combined = n1 * 0.6 + n2 * 0.4;
	float wave = combined * water_intensity * highlight_strength;

	vec3 col;
	if (wave < lo_threshold) {
		col = tex.rgb;
	} else if (wave < hi_threshold) {
		col = wave_mid;
	} else {
		col = wave_hi;
	}

	float alpha = tex.a * base_alpha;

	if (shader_debug == 1) {
		COLOR = vec4(disp * 0.5 + 0.5, 0.0, tex.a);
	} else {
		COLOR = vec4(col, alpha);
	}
}
