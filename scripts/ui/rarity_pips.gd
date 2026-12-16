class_name RarityPips
extends Control
## Rarity pips: 1 to 4 small diamonds on a card's name plate
## (common 1, uncommon 2, rare 3, legendary 4; design/collection.md).
## Diamonds are ONLY used for rarity, never for colour symbols.

## A 5x5 diamond, drawn pixel by pixel ("#" = pixel).
const PIP := [
	"..#..",
	".###.",
	"#####",
	".###.",
	"..#..",
]
const PIP_SIZE := 5
const GAP := 1

var count: int = 1
var pip_color: Color = UiTheme.TEXT


static func make(rarity_count: int) -> RarityPips:
	var p := RarityPips.new()
	p.count = clampi(rarity_count, 1, 4)
	p.custom_minimum_size = Vector2(p.count * (PIP_SIZE + GAP) - GAP, PIP_SIZE)
	p.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	p.mouse_filter = Control.MOUSE_FILTER_IGNORE
	p.tooltip_text = CardDb.RARITIES[p.count - 1].capitalize()
	return p


func _draw() -> void:
	for i in count:
		var left: int = i * (PIP_SIZE + GAP)
		for y in PIP.size():
			var line: String = PIP[y]
			for x in line.length():
				if line[x] == "#":
					draw_rect(Rect2(left + x, y, 1, 1), pip_color)
