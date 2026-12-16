// accent.gdshader: paints an item's card colour onto Eli's gear layers.
//
// Mitch's rule: a card colour only recolours an item's ACCENT pixels; the
// rest of the item keeps the colours the artist drew. Gold is the exception:
// a gold item is recoloured completely, and it shimmers.
//
// How accents work: the artist paints accent areas with three reserved
// "key" colours that are never used for anything else:
//     #FF00FF  light accent
//     #C800C8  mid accent
//     #8C008C  dark accent
// This shader finds those exact colours (with a small tolerance) and swaps in
// the light / mid / dark shade of the item's card colour. The shades are
// worked out in scripts/card_colors.gd and handed in by scripts/eli_sprite.gd.
//
// Colour values here are 0-1 instead of 0-255 (200 / 255 = 0.784).
shader_type canvas_item;

// ---- The three reserved key colours ----
const vec3 KEY_LIGHT = vec3(1.0, 0.0, 1.0);            // #FF00FF
const vec3 KEY_MID = vec3(0.784314, 0.0, 0.784314);    // #C800C8
const vec3 KEY_DARK = vec3(0.549020, 0.0, 0.549020);   // #8C008C

// ---- Set from GDScript (eli_sprite.gd) ----
// The card colour's shades. They start grey, so if nothing sets them the
// magenta keys still never show.
uniform vec4 accent_light = vec4(0.72, 0.72, 0.74, 1.0);
uniform vec4 accent_mid = vec4(0.55, 0.56, 0.59, 1.0);
uniform vec4 accent_dark = vec4(0.36, 0.37, 0.39, 1.0);
// How close (0-1, as a distance in colour space) a pixel must be to a key
// colour to count. Small, so normal purples in the art are left alone.
uniform float key_tolerance = 0.06;

// ---- Gold mode: the whole item turns gold ----
uniform bool gold_mode = false;
// The gold gradient: dark pixels -> gold_dark, bright pixels -> gold_light.
uniform vec4 gold_dark = vec4(0.353, 0.239, 0.031, 1.0);    // #5a3d08
uniform vec4 gold_mid = vec4(0.831, 0.651, 0.165, 1.0);     // #d4a62a
uniform vec4 gold_light = vec4(1.0, 0.914, 0.627, 1.0);     // #ffe9a0
// Shimmer: a bright diagonal stripe that sweeps across gold items.
// shimmer_strength 0 turns it off.
uniform float shimmer_strength = 0.35;
uniform float shimmer_speed = 0.4;     // sweeps per second
uniform float shimmer_width = 5.0;     // half-width of the stripe, in pixels

// "varying" = a value worked out per corner in vertex() and handed to
// fragment() for each pixel.
varying vec4 tint;        // the node's modulate (used for the hurt flash etc.)
varying vec2 local_pos;   // the pixel's position inside the sprite, in pixels

void vertex() {
	// Here COLOR is the vertex colour times the node's modulate. In fragment()
	// COLOR also has the texture mixed in, so we save the plain tint now.
	tint = COLOR;
	// Local position (not UV), so the shimmer sweeps the same way on every
	// animation frame of the sprite sheet.
	local_pos = VERTEX;
}

void fragment() {
	vec4 tex = texture(TEXTURE, UV);
	vec3 rgb = tex.rgb;

	bool is_light = distance(rgb, KEY_LIGHT) < key_tolerance;
	bool is_mid = distance(rgb, KEY_MID) < key_tolerance;
	bool is_dark = distance(rgb, KEY_DARK) < key_tolerance;

	if (gold_mode) {
		// Brightness of the pixel (the standard "how bright does it look" mix).
		float brightness = dot(rgb, vec3(0.299, 0.587, 0.114));
		// Accent pixels become bright gold.
		if (is_light) {
			brightness = 0.95;
		} else if (is_mid) {
			brightness = 0.85;
		} else if (is_dark) {
			brightness = 0.75;
		}
		// Walk along the gradient: 0 -> dark, 0.5 -> mid, 1 -> light.
		vec3 gold;
		if (brightness < 0.5) {
			gold = mix(gold_dark.rgb, gold_mid.rgb, brightness * 2.0);
		} else {
			gold = mix(gold_mid.rgb, gold_light.rgb, (brightness - 0.5) * 2.0);
		}
		// Shimmer: a hard-edged diagonal stripe (hard edges suit pixel art).
		// The stripe travels from far left of the sprite to far right, then
		// waits off-screen for a moment before the next sweep.
		float sweep = fract(TIME * shimmer_speed);
		float stripe_center = mix(-140.0, 160.0, sweep);
		float distance_to_stripe = abs((local_pos.x + local_pos.y) - stripe_center);
		float in_stripe = 1.0 - step(shimmer_width, distance_to_stripe);
		rgb = mix(gold, vec3(1.0), in_stripe * shimmer_strength);
	} else if (is_light) {
		rgb = accent_light.rgb;
	} else if (is_mid) {
		rgb = accent_mid.rgb;
	} else if (is_dark) {
		rgb = accent_dark.rgb;
	}

	// Keep the pixel's own transparency, then apply the node's tint.
	COLOR = vec4(rgb, tex.a) * tint;
}
