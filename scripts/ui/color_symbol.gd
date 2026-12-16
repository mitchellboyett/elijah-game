class_name ColorSymbol
extends Control
## One card colour's tile: a small square filled with the colour, with the
## colour's symbol drawn on top (design/collection.md, "Color symbols").
## The symbols let colourblind players tell the 10 colours apart.
##
## Each symbol is a tiny 9x9 pixel picture written as text below:
##   "#" = a solid pixel, "+" = a faint pixel (used for Eclipse's hidden part),
##   "." = empty. Edit the strings to redraw a symbol; no image editor needed.
## Rule from the design: NO symbol may look like a diamond (that shape is
## reserved for rarity pips).

const SYMBOLS := {
	# Surge: two rising chevrons.
	"red": [
		"....#....",
		"...###...",
		"..##.##..",
		".##...##.",
		"....#....",
		"...###...",
		"..##.##..",
		".##...##.",
		".........",
	],
	# Unwind: an open, evenly spaced (square) spiral.
	"orange": [
		"#########",
		"#.......#",
		"#.#####.#",
		"#.#...#.#",
		"#.#.#.#.#",
		"#.#.#.#.#",
		"#.#.###.#",
		"#.#.....#",
		"#.#######",
	],
	# Crown: a simple three-point crown.
	"gold": [
		".........",
		"#...#...#",
		"#...#...#",
		"##.###.##",
		"#########",
		"#########",
		".........",
		"#########",
		".........",
	],
	# Branch: a fork that keeps branching.
	"green": [
		"#.#...#.#",
		".#.....#.",
		".#.....#.",
		"..#...#..",
		"...#.#...",
		"....#....",
		"....#....",
		"....#....",
		"....#....",
	],
	# Level: a bubble resting on a line.
	"teal": [
		".........",
		"...###...",
		"..#...#..",
		"..#...#..",
		"..#...#..",
		"...###...",
		".........",
		"#########",
		".........",
	],
	# Harbor: nested arches.
	"blue": [
		"..#####..",
		".##...##.",
		"##.....##",
		"#..###..#",
		"#.##.##.#",
		"#.#...#.#",
		"#.#...#.#",
		"#.#...#.#",
		"#.#...#.#",
	],
	# Eclipse: a disc, partly hidden (the hidden part is drawn faint).
	"violet": [
		"...#++...",
		".##+++++.",
		".##+++++.",
		"###++++++",
		"####+++++",
		"#####+++#",
		".#######.",
		".#######.",
		"...###...",
	],
	# Bond: two overlapping rings.
	"pink": [
		".####....",
		"#....#...",
		"#....#...",
		"#...####.",
		"#..#.#..#",
		".####...#",
		"...#....#",
		"...#....#",
		"....####.",
	],
	# Blank: a square frame broken at the middle of all 4 sides.
	"white": [
		"###...###",
		"#.......#",
		"#.......#",
		".........",
		".........",
		".........",
		"#.......#",
		"#.......#",
		"###...###",
	],
	# Weight: a solid downward wedge.
	"black": [
		"#########",
		".#######.",
		".#######.",
		"..#####..",
		"..#####..",
		"...###...",
		"...###...",
		"....#....",
		".........",
	],
}

## The symbol's name, for tooltips and the Collection's detail panel.
const SYMBOL_NAMES := {
	"red": "Surge", "orange": "Unwind", "gold": "Crown", "green": "Branch", "teal": "Level",
	"blue": "Harbor", "violet": "Eclipse", "pink": "Bond", "white": "Blank", "black": "Weight",
}

const SYMBOL_SIZE := 9   # every symbol picture is 9x9

## Which colour this tile shows (a name from CardColors.ORDER).
var color_name: String = "red"
## true = the player doesn't own this colour: drawn grey, symbol still faintly visible.
var greyed: bool = false
## How many screen pixels each symbol pixel takes (2 = drawn twice as big).
var pixel: int = 1


## Makes a ready-to-use tile. Example: ColorSymbol.make("teal", false)
static func make(color: String, is_greyed: bool = false, pixel_scale: int = 1) -> ColorSymbol:
	var s := ColorSymbol.new()
	s.color_name = color
	s.greyed = is_greyed
	s.pixel = pixel_scale
	# One pixel of tile around the 9x9 symbol on every side.
	var side := (SYMBOL_SIZE + 2) * pixel_scale
	s.custom_minimum_size = Vector2(side, side)
	s.mouse_filter = Control.MOUSE_FILTER_IGNORE
	s.tooltip_text = "%s (%s)" % [color.capitalize(), SYMBOL_NAMES.get(color, "")]
	return s


## Changes the colour (or greyed state) later and redraws.
func set_color(color: String, is_greyed: bool = false) -> void:
	color_name = color
	greyed = is_greyed
	tooltip_text = "%s (%s)" % [color.capitalize(), SYMBOL_NAMES.get(color, "")]
	queue_redraw()


func _draw() -> void:
	var tile_color := CardColors.base(color_name)
	var ink := _ink_for(tile_color)
	if greyed:
		tile_color = Color("1a2140")
		ink = Color("3a4570")
	draw_rect(Rect2(Vector2.ZERO, size), tile_color)
	# Black and dark tiles vanish on the navy background, so give every tile a thin edge.
	draw_rect(Rect2(Vector2.ZERO, size), UiTheme.BORDER, false, 1.0)
	if not SYMBOLS.has(color_name):
		return
	var rows: Array = SYMBOLS[color_name]
	# Centre the symbol in the tile, on whole pixels so it stays crisp.
	var symbol_px := SYMBOL_SIZE * pixel
	var origin := Vector2(floorf((size.x - symbol_px) / 2.0), floorf((size.y - symbol_px) / 2.0))
	for y in rows.size():
		var line: String = rows[y]
		for x in line.length():
			var ch := line[x]
			if ch == ".":
				continue
			var dot_color := ink if ch == "#" else Color(ink, 0.35)
			draw_rect(Rect2(origin + Vector2(x * pixel, y * pixel), Vector2(pixel, pixel)), dot_color)


## Dark symbol on light tiles, white symbol on dark tiles, so it always shows.
static func _ink_for(tile: Color) -> Color:
	if tile.get_luminance() > 0.55:
		return UiTheme.BG
	return Color.WHITE
