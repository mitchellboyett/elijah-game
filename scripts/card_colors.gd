class_name CardColors
extends RefCounted
## The 10 card colours (design/collection.md) and the light/mid/dark shades the
## accent shader paints with (art/shaders/accent.gdshader).
##
## Mitch's rule: a card colour only recolours an item's ACCENT pixels; the
## item keeps its own design with a trace of the colour. Gold is the one
## exception: it turns the whole item gold (the shader's "gold mode").

## Base colour of each card colour, as hex text (easy to copy from an art app).
const BASE_HEX := {
	"red": "d33a3a",
	"orange": "f08a24",
	"gold": "d4a62a",
	"green": "3aa655",
	"teal": "179c94",
	"blue": "3370d6",
	"violet": "7a4fd1",
	"pink": "e36fa8",
	"white": "f4f4f4",
	"black": "202020",
}

## The order F1/F2 cycle through (same order as collection.md).
const ORDER := ["red", "orange", "gold", "green", "teal", "blue", "violet", "pink", "white", "black"]

## Items with no colour (human weapons, the starter Buster and Longsword) still
## have accent pixels in their art; they become this plain grey so the magenta
## key colours never show in the game.
const NEUTRAL_HEX := "8c8f96"

## How much lighter / darker the light and dark shades are than the base
## (0.35 = mixed 35% of the way toward white / black).
const SHADE_AMOUNT := 0.35


## The base colour for a colour name. "" or an unknown name = neutral grey.
static func base(color_name: String) -> Color:
	return Color.html(BASE_HEX.get(color_name, NEUTRAL_HEX))


## [light, mid, dark] shades for a colour name, in the order the accent
## shader's key colours use (#FF00FF light, #C800C8 mid, #8C008C dark).
static func shades(color_name: String) -> Array:
	var mid := base(color_name)
	return [mid.lightened(SHADE_AMOUNT), mid, mid.darkened(SHADE_AMOUNT)]


## The colour after this one in ORDER (wraps around). Used by the debug keys.
static func next(color_name: String) -> String:
	var i := ORDER.find(color_name)
	return ORDER[(i + 1) % ORDER.size()]
