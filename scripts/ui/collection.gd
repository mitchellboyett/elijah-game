extends UiScreen
## The Collection (design/collection.md, "Collection screen").
##
##   Tabs:    All / Skills / Weapons / Armor / Modules
##   Grid:    only cards you've DISCOVERED (collected at least once). Each
##            entry: name, display ID (SK-0006...), rarity pips, and all 10
##            colour symbols (grey = not owned). Owning all 10 colours turns
##            the frame gold. Colourless cards say "Colorless".
##   Detail:  the selected card: copies per colour, and "Recolor a spare
##            copy" (a 2nd+ copy of gear or a 3rd+ copy of a Skill) for credits.

const TABS := ["all", "skill", "weapon", "armor", "module"]
const TAB_NAMES := {"all": "All", "skill": "Skills", "weapon": "Weapons", "armor": "Armor", "module": "Modules"}
const ENTRY_SIZE := Vector2(190, 46)

var _tab: String = "all"
var _selected: String = ""         # card id shown in the detail panel
var _refresh_pending := false

var _tab_row: HBoxContainer
var _credits_label: Label
var _found_label: Label
var _grid: GridContainer
var _detail: VBoxContainer

## Gold frame for complete entries (built once).
var _gold_normal: StyleBoxFlat
var _gold_hover: StyleBoxFlat


func _ready() -> void:
	super()
	_gold_normal = UiTheme.box(UiTheme.PANEL, UiTheme.GOLD, 1, 3)
	_gold_hover = UiTheme.box(UiTheme.PANEL_LIGHT, UiTheme.GOLD, 2, 3)
	_build_header()

	# The grid of found cards, in a scrolling box on the left.
	var left := add_panel(Rect2(MARGIN, 30, 404, 322))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	left.add_child(scroll)
	_grid = GridContainer.new()
	_grid.columns = 2
	_grid.add_theme_constant_override("h_separation", 4)
	_grid.add_theme_constant_override("v_separation", 4)
	scroll.add_child(_grid)

	_detail = add_panel(Rect2(418, 30, 214, 322))

	_refresh()
	GameState.changed.connect(_queue_refresh)
	var first := find_by_key(self, "entry:" + _selected)
	focus_later(first if first != null else find_by_key(self, "tab:all"))


# ---------------------------------------------------------------- building

func _build_header() -> void:
	var back := UiTheme.button("< Back")
	back.position = Vector2(MARGIN, 6)
	back.pressed.connect(go_back)
	add_child(back)
	var title := UiTheme.label("COLLECTION", "HeaderLabel")
	title.position = Vector2(64, 6)
	add_child(title)
	_tab_row = HBoxContainer.new()
	_tab_row.position = Vector2(170, 6)
	_tab_row.add_theme_constant_override("separation", 3)
	add_child(_tab_row)
	var group := ButtonGroup.new()
	for tab in TABS:
		var b := UiTheme.button(TAB_NAMES[tab])
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = tab == _tab
		b.set_meta("focus_key", "tab:" + String(tab))
		b.pressed.connect(_select_tab.bind(tab))
		_tab_row.add_child(b)
	_found_label = UiTheme.label("", "DimLabel")
	_found_label.position = Vector2(470, 4)
	add_child(_found_label)
	_credits_label = UiTheme.label("", "GoldLabel")
	_credits_label.position = Vector2(470, 14)
	add_child(_credits_label)


# ---------------------------------------------------------------- refreshing

func _queue_refresh() -> void:
	if _refresh_pending:
		return
	_refresh_pending = true
	call_deferred("_refresh")


func _refresh() -> void:
	# This redraw was queued for "next frame". If the player left this screen in
	# the meantime (e.g. "Use this deck"), it's no longer in the scene: do nothing.
	if not is_inside_tree():
		return
	_refresh_pending = false
	var keep_focus := focused_key()
	var ids := _shown_ids()
	if not ids.has(_selected):
		_selected = String(ids[0]) if not ids.is_empty() else ""

	var found := 0
	var total := CardDb.all_ids().size()
	for id in CardDb.all_ids():
		if GameState.is_discovered(id):
			found += 1
	_found_label.text = "Found %d / %d cards" % [found, total]
	_credits_label.text = "Credits: %d" % GameState.credits

	clear_children(_grid)
	if ids.is_empty():
		_grid.add_child(UiTheme.label("Nothing found here yet. Win fights to collect cards!", "DimLabel"))
	for id in ids:
		_grid.add_child(_entry(id))

	_build_detail()

	restore_focus(keep_focus, ["entry:" + _selected, "tab:" + _tab])


## Discovered card ids for the current tab, in display order.
func _shown_ids() -> Array:
	var out: Array = []
	for id in CardDb.all_ids():
		if not GameState.is_discovered(id):
			continue   # undiscovered cards are hidden, not shown as silhouettes
		var card := CardDb.get_card(id)
		if _tab == "all" or card["kind"] == _tab:
			out.append(id)
	return out


## One grid entry: name + pips, display ID + kind, and the colour strip.
func _entry(id: String) -> Button:
	var card := CardDb.get_card(id)
	var b := Button.new()
	b.custom_minimum_size = ENTRY_SIZE
	b.set_meta("focus_key", "entry:" + id)
	if GameState.is_complete(id):
		b.add_theme_stylebox_override("normal", _gold_normal)
		b.add_theme_stylebox_override("hover", _gold_hover)
		b.add_theme_stylebox_override("pressed", _gold_hover)
	var margin := MarginContainer.new()
	margin.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	for side in ["left", "right", "top", "bottom"]:
		margin.add_theme_constant_override("margin_" + side, 3)
	b.add_child(margin)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 1)
	margin.add_child(vbox)
	var top := HBoxContainer.new()
	vbox.add_child(top)
	var name_label := UiTheme.label(String(card["name"]))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if GameState.is_complete(id):
		name_label.add_theme_color_override("font_color", UiTheme.GOLD)
	top.add_child(name_label)
	top.add_child(RarityPips.make(int(card["pips"])))
	vbox.add_child(UiTheme.label("%s  %s" % [card["display_id"], CardWidgets.kind_text(card)], "DimLabel"))
	vbox.add_child(CardWidgets.color_strip(id))
	UiTheme.ignore_mouse(margin)
	# Moving onto an entry (keyboard/controller or mouse click) shows it on the right.
	b.focus_entered.connect(_select_card.bind(id))
	b.pressed.connect(_open_card.bind(id))
	return b


## The detail panel for the selected card.
func _build_detail() -> void:
	clear_children(_detail)
	if _selected == "":
		_detail.add_child(UiTheme.label("Select a card", "DimLabel"))
		return
	var card := CardDb.get_card(_selected)
	var title := UiTheme.label(String(card["name"]), "HeaderLabel")
	title.clip_text = true
	title.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if GameState.is_complete(_selected):
		title.add_theme_color_override("font_color", UiTheme.GOLD)
	_detail.add_child(title)
	_detail.add_child(UiTheme.label("%s  %s" % [card["display_id"], CardWidgets.kind_text(card)], "DimLabel"))
	var rarity_row := HBoxContainer.new()
	rarity_row.add_theme_constant_override("separation", 4)
	rarity_row.add_child(RarityPips.make(int(card["pips"])))
	rarity_row.add_child(UiTheme.label(String(card["rarity"]).capitalize(), "DimLabel"))
	_detail.add_child(rarity_row)
	var text := UiTheme.label(String(card["text"]), "DimLabel")
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size = Vector2(204, 0)
	_detail.add_child(text)

	_detail.add_child(UiTheme.label("Copies per color", ""))
	if card["colorless"]:
		_detail.add_child(UiTheme.label("Colorless: x%d" % GameState.copies(_selected, GameState.NO_COLOR)))
		_detail.add_child(UiTheme.label("Colorless cards can't be recolored.", "DimLabel"))
		return
	var copies_grid := GridContainer.new()
	copies_grid.columns = 1   # one colour per line (2 columns don't fit the panel)
	copies_grid.add_theme_constant_override("h_separation", 6)
	copies_grid.add_theme_constant_override("v_separation", 1)
	_detail.add_child(copies_grid)
	var total_spare := 0
	for color in CardColors.ORDER:
		var n: int = GameState.copies(_selected, color)
		var spare: int = GameState.spare_copies(_selected, color)
		total_spare += spare
		var cell := HBoxContainer.new()
		cell.add_theme_constant_override("separation", 3)
		cell.add_child(ColorSymbol.make(color, n <= 0))
		var text_value := "%s x%d" % [String(color).capitalize(), n]
		if spare > 0:
			text_value += " (%d spare)" % spare
		cell.add_child(UiTheme.label(text_value, "" if n > 0 else "DimLabel"))
		copies_grid.add_child(cell)

	var recolor := UiTheme.button("Recolor a spare copy", true)
	recolor.disabled = total_spare <= 0
	recolor.set_meta("focus_key", "recolor")
	recolor.pressed.connect(_start_recolor)
	_detail.add_child(recolor)
	var rarity := String(card["rarity"])
	var cost: int = GameState.RECOLOR_COSTS.get(rarity, 100)
	var hint := "Costs %d credits (gold: %d)." % [cost, roundi(cost * GameState.GOLD_RECOLOR_MULT)]
	if total_spare <= 0:
		var keep: int = GameState.KEEP_COPIES_SKILL if card["kind"] == "skill" else GameState.KEEP_COPIES_GEAR
		hint = "No spare copies: you need more than %d of one color. %s" % [keep, hint]
	var hint_label := UiTheme.label(hint, "DimLabel")
	hint_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	hint_label.custom_minimum_size = Vector2(204, 0)
	_detail.add_child(hint_label)


# ---------------------------------------------------------------- actions

func _select_tab(tab: String) -> void:
	_tab = tab
	_queue_refresh()


## Shows a card in the detail panel (on focus or click).
func _select_card(id: String) -> void:
	if _selected == id:
		return
	_selected = id
	_build_detail()


## Pressing an entry jumps to its Recolor button (if it has spares).
func _open_card(id: String) -> void:
	_selected = id
	_build_detail()
	var recolor := find_by_key(_detail, "recolor")
	if recolor != null and not (recolor as Button).disabled:
		recolor.grab_focus()


## Step 1: which colour's spare copy? (Skipped when only one colour has spares.)
func _start_recolor() -> void:
	var sources: Array = []
	for color in CardColors.ORDER:
		if GameState.spare_copies(_selected, color) > 0:
			sources.append(color)
	if sources.is_empty():
		toast("No spare copies to recolor")
		return
	if sources.size() == 1:
		_pick_target(String(sources[0]))
		return
	var m := UiModal.open(self, "Recolor which copy?", 220)
	for color in sources:
		var lines := [["%s copy" % String(color).capitalize(), ""],
			["%d spare" % GameState.spare_copies(_selected, color), "DimLabel"]]
		var b := CardWidgets.card_button(lines, color, 0, Vector2(200, 26))
		m.hook_button(b, _pick_target.bind(color))
		m.content.add_child(b)
	m.add_button("Cancel", Callable())
	m.focus_first()


## Step 2: into which colour? Shows each colour's cost; unaffordable ones are greyed.
func _pick_target(from_color: String) -> void:
	var card := CardDb.get_card(_selected)
	var m := UiModal.open(self, "Recolor a %s %s into:" % [from_color.capitalize(), card["name"]], 300)
	m.add_text("You have %d credits." % GameState.credits, "GoldLabel")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	m.content.add_child(grid)
	for color in CardColors.ORDER:
		if color == from_color:
			continue
		var cost: int = GameState.recolor_cost(_selected, color)
		var lines := [[String(color).capitalize(), ""], ["%d credits" % cost, "DimLabel"]]
		var b := CardWidgets.card_button(lines, color, 0, Vector2(140, 26))
		if cost > GameState.credits:
			b.disabled = true
			b.modulate.a = 0.55
		m.hook_button(b, _confirm_recolor.bind(from_color, color))
		grid.add_child(b)
	m.add_button("Cancel", Callable())
	m.focus_first()


## Step 3: are you sure?
func _confirm_recolor(from_color: String, to_color: String) -> void:
	var card := CardDb.get_card(_selected)
	var cost: int = GameState.recolor_cost(_selected, to_color)
	var text := "Spend %d credits to turn one %s %s into %s?" % [cost, from_color.capitalize(), card["name"], to_color.capitalize()]
	UiModal.confirm(self, "Recolor", text, "Recolor", _do_recolor.bind(from_color, to_color))


func _do_recolor(from_color: String, to_color: String) -> void:
	if GameState.recolor(_selected, from_color, to_color):
		toast("Recolored to %s" % to_color.capitalize())
	else:
		toast("Couldn't recolor (not enough credits?)")
