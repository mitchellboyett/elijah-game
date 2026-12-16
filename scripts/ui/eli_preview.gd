class_name EliPreview
extends Control
## Eli standing on the teleporter pad, dressed in the current loadout.
## Uses the same layered sprite as the battle (eli_sprite.gd), so equipping a
## piece in the loadout screen changes his look right away, accent colours
## included. Call refresh() after the loadout changes.

## How much bigger than in battle Eli is drawn (whole numbers keep pixels crisp).
var sprite_scale: int = 2
## Where his feet stand, measured up from the bottom of this control.
var feet_from_bottom: int = 22

var sprite: EliSprite


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	sprite = EliSprite.new()
	sprite.scale = Vector2(sprite_scale, sprite_scale)
	add_child(sprite)
	_place_sprite()
	resized.connect(_place_sprite)
	refresh()
	sprite.play("teleport_in")   # he beams onto the pad when the screen opens


## Dresses Eli in GameState.loadout: every gear layer gets its item's sheet
## and its run colour (tech gear = tech colour, magic gear = magic colour,
## colourless = grey). Gold turns the whole item gold. Same rules as player.gd.
func refresh() -> void:
	if sprite == null:
		return
	sprite.set_layer("body", "body")
	var gear := {
		"weapon_ranged": GameState.equipped("ranged"),
		"weapon_melee": GameState.equipped("melee"),
	}
	for slot in GameState.ARMOR_SLOTS:
		gear[slot] = GameState.equipped(slot)
	for layer_name in EliSprite.LAYERS:
		if layer_name == "body":
			continue
		var item_id: String = gear.get(layer_name, "")
		sprite.set_layer(layer_name, item_id)
		if item_id == "":
			continue
		var color_name: String = GameState.run_color_for(item_id)
		sprite.set_accent(layer_name, CardColors.shades(color_name), color_name == "gold")
	queue_redraw()


## Keeps Eli centred on the pad when the control changes size.
func _place_sprite() -> void:
	if sprite != null:
		sprite.position = Vector2(roundf(size.x / 2.0), size.y - feet_from_bottom)
	queue_redraw()


## The teleporter pad: a flat pixel "ellipse" made of stacked bars, with a
## cyan rim and a faint beam above it.
func _draw() -> void:
	var cx := roundf(size.x / 2.0)
	var feet := size.y - feet_from_bottom
	# Faint beam behind Eli.
	draw_rect(Rect2(cx - 28, feet - 150, 56, 150), Color(UiTheme.CYAN, 0.05))
	draw_rect(Rect2(cx - 18, feet - 150, 36, 150), Color(UiTheme.CYAN, 0.05))
	# The pad, widest in the middle row.
	var rows := [[30, 0], [40, 1], [44, 2], [44, 3], [40, 4], [30, 5]]
	for r in rows:
		var half: int = r[0]
		var y: int = r[1]
		draw_rect(Rect2(cx - half, feet - 2 + y, half * 2, 1), Color("1b2650"))
	# Cyan rim on the top edge.
	draw_rect(Rect2(cx - 30, feet - 3, 60, 1), UiTheme.CYAN)
	draw_rect(Rect2(cx - 40, feet - 2, 10, 1), UiTheme.CYAN)
	draw_rect(Rect2(cx + 30, feet - 2, 10, 1), UiTheme.CYAN)
	# Magenta glow underneath.
	draw_rect(Rect2(cx - 30, feet + 4, 60, 1), Color(UiTheme.MAGENTA, 0.6))
