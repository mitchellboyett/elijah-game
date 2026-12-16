class_name CardWidgets
extends RefCounted
## Builders for the "card" buttons the menus use: a Button with a colour tile
## on the left, one to three lines of text, and rarity pips on the right.
## (Godot Buttons hold one line of text, so these put Labels inside a Button.)


## A button showing a card.
##   lines:      Array of [text, label style] pairs, top to bottom, e.g.
##               [["HELMET", "DimLabel"], ["Visor Helmet", ""], ["+10 HP", "DimLabel"]]
##   color_name: the colour tile on the left ("" = no tile; "none" = a grey
##               "colorless" tile)
##   pips:       rarity pips on the right (0 = none)
##   min_size:   the button's size in pixels
static func card_button(lines: Array, color_name: String, pips: int, min_size: Vector2) -> Button:
	var b := Button.new()
	b.custom_minimum_size = min_size
	b.clip_contents = true

	# The labels sit in a margin box that fills the whole button.
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right"]:
		margin.add_theme_constant_override("margin_" + side, 4)
	for side in ["top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 2)
	b.add_child(margin)

	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	margin.add_child(row)

	if color_name == "none":
		row.add_child(_colorless_tile())
	elif color_name != "":
		var tile := ColorSymbol.make(color_name, false)
		tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(tile)

	var text_box := VBoxContainer.new()
	text_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	text_box.alignment = BoxContainer.ALIGNMENT_CENTER
	text_box.add_theme_constant_override("separation", 0)
	row.add_child(text_box)
	for line in lines:
		var l := UiTheme.label(String(line[0]), String(line[1]))
		l.clip_text = true
		l.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
		text_box.add_child(l)

	if pips > 0:
		row.add_child(RarityPips.make(pips))

	# Let clicks reach the Button through all the labels.
	UiTheme.ignore_mouse(margin)
	return b


## A grey tile with a dash: "this card has no colour".
static func _colorless_tile() -> Control:
	var tile := ColorRect.new()
	tile.color = Color("3a3f4a")
	tile.custom_minimum_size = Vector2(11, 11)
	tile.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	tile.tooltip_text = "Colorless"
	var dash := ColorRect.new()
	dash.color = Color("8c8f96")
	dash.position = Vector2(3, 5)
	dash.size = Vector2(5, 1)
	tile.add_child(dash)
	return tile


## A row of all 10 colour tiles, owned ones in colour and missing ones grey.
## Colourless cards show the word "Colorless" instead.
static func color_strip(card_id: String) -> Control:
	var card := CardDb.get_card(card_id)
	if bool(card.get("colorless", false)):
		return UiTheme.label("Colorless", "DimLabel")
	var strip := HBoxContainer.new()
	strip.add_theme_constant_override("separation", 1)
	for color in CardColors.ORDER:
		strip.add_child(ColorSymbol.make(color, not GameState.owns(card_id, color)))
	return strip


## Short "kind" text for a card: "Helmet (tech)", "Ranged weapon (magic)",
## "Skill (human)", "Module (magic)".
static func kind_text(card: Dictionary) -> String:
	match String(card.get("kind", "")):
		"skill":
			return "Skill (%s)" % card["family"]
		"weapon":
			var side: String = card["affinity"] if card["affinity"] != "" else "human"
			if card["family"] == "default":
				side = "starter"
			return "%s weapon (%s)" % [String(card["slot"]).capitalize(), side]
		"armor":
			return "%s (%s)" % [String(card["slot"]).capitalize(), card["affinity"]]
		"module":
			return "Module (%s)" % card["affinity"]
	return ""
