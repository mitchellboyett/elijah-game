extends UiScreen
## The loadout screen (Eli on the teleporter). Runs start here.
##
##   Header:  Back, saved loadouts (presets: load / save / rename)
##   Left:    the 5 armor slots + the module slot. Each opens a picker of the
##            cards you OWN for that slot.
##   Centre:  HP and tech/magic item counts, Eli on the pad (changes live).
##   Right:   ranged + melee weapon, tech + magic colour, the active deck + Edit deck.
##   Bottom:  difficulty (Easy / Normal / Hard) and Teleport.
##
## Rules it enforces (design/ui-menus.md, collection.md):
##   - tech gear must be owned in the tech colour, magic gear in the magic
##     colour; colourless gear (human weapons, starters) always fits;
##   - changing a run colour takes off every card of the old colour (gear
##     AND deck Skills), after a "are you sure?" box;
##   - Teleport only works when the active deck has 20 playable Skills.
## Every change is saved straight away (GameState.save_game()).

## Rounds and healing per difficulty (from CLAUDE.md's run table).
const DIFFICULTY_INFO := {
	"easy": {"name": "Easy", "text": "10 rounds, heal 10%"},
	"normal": {"name": "Normal", "text": "15 rounds, heal 10%"},
	"hard": {"name": "Hard", "text": "20 rounds, no healing"},
}
## Left column slots, top to bottom, and what each is called on screen.
const LEFT_SLOTS := ["helmet", "breastplate", "greaves", "boots", "amulet", "module"]
const SLOT_TITLES := {
	"helmet": "Helmet", "breastplate": "Breastplate", "greaves": "Greaves",
	"boots": "Boots", "amulet": "Amulet", "module": "Module",
	"ranged": "Ranged weapon", "melee": "Melee weapon",
}
## Width of the slot buttons in the side columns.
const SIDE_BUTTON_W := 162

var _difficulty: String = "easy"
var _teleporting := false
var _refresh_pending := false

# Parts of the screen that get rebuilt or updated by _refresh().
var _preset_row: HBoxContainer
var _left: VBoxContainer
var _right: VBoxContainer
var _stats: HBoxContainer
var _eli: EliPreview
var _hint: Label
var _teleport_button: Button


func _ready() -> void:
	super()
	_difficulty = GameState.last_difficulty
	_build_header()

	_left = add_panel(Rect2(MARGIN, 30, 176, 280))
	var centre := add_panel(Rect2(190, 30, 260, 280))
	_right = add_panel(Rect2(456, 30, 176, 280))

	# Centre: stats on top, Eli below, a hint line at the bottom.
	_stats = HBoxContainer.new()
	_stats.alignment = BoxContainer.ALIGNMENT_CENTER
	_stats.add_theme_constant_override("separation", 14)
	centre.add_child(_stats)
	_eli = EliPreview.new()
	_eli.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_eli.custom_minimum_size = Vector2(250, 220)
	centre.add_child(_eli)
	_hint = UiTheme.label("", "WarningLabel")
	_hint.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	centre.add_child(_hint)

	_build_bottom_bar()
	_refresh()
	GameState.changed.connect(_queue_refresh)
	focus_later(find_by_key(self, "slot:helmet"))


func go_back() -> void:
	# Mid-teleport (the 0.45 s beam-out), leaving would race the run starting.
	if _teleporting:
		return
	go_to(MAIN_MENU)


# ---------------------------------------------------------------- building

func _build_header() -> void:
	var back := UiTheme.button("< Back")
	back.position = Vector2(MARGIN, 6)
	back.pressed.connect(go_back)
	add_child(back)
	var title := UiTheme.label("LOADOUT", "HeaderLabel")
	title.position = Vector2(64, 6)
	add_child(title)
	_preset_row = HBoxContainer.new()
	_preset_row.position = Vector2(288, 6)
	_preset_row.add_theme_constant_override("separation", 4)
	add_child(_preset_row)


func _build_bottom_bar() -> void:
	var row := HBoxContainer.new()
	row.position = Vector2(MARGIN, 316)
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	var group := ButtonGroup.new()
	for difficulty in GameState.DIFFICULTIES:
		var info: Dictionary = DIFFICULTY_INFO[difficulty]
		var b := CardWidgets.card_button([[info["name"], ""], [info["text"], "DimLabel"]], "", 0, Vector2(128, 36))
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = difficulty == _difficulty
		b.set_meta("focus_key", "difficulty:" + String(difficulty))
		b.pressed.connect(_pick_difficulty.bind(difficulty))
		row.add_child(b)
	var spacer := Control.new()
	spacer.custom_minimum_size = Vector2(16, 0)
	row.add_child(spacer)
	_teleport_button = UiTheme.button("TELEPORT", true)
	_teleport_button.custom_minimum_size = Vector2(190, 36)
	_teleport_button.pressed.connect(_teleport)
	row.add_child(_teleport_button)


## Asks for a rebuild at the end of this frame (many changes in one frame =
## one rebuild, and never while a button that's about to be removed is
## still sending its "pressed" signal).
func _queue_refresh() -> void:
	if _refresh_pending:
		return
	_refresh_pending = true
	call_deferred("_refresh")


## Rebuilds everything that shows the loadout.
func _refresh() -> void:
	# This redraw was queued for "next frame". If the player left this screen in
	# the meantime (e.g. "Use this deck"), it's no longer in the scene: do nothing.
	if not is_inside_tree():
		return
	_refresh_pending = false
	var keep_focus := focused_key()

	# Header: the saved loadout presets.
	clear_children(_preset_row)
	_preset_row.add_child(UiTheme.label("Saved:", "DimLabel"))
	for i in GameState.LOADOUT_PRESET_COUNT:
		var preset: Dictionary = GameState.saved_loadouts[i]
		var label := "%d %s" % [i + 1, preset["name"]]
		if GameState.preset_is_empty(i):
			label += " (empty)"
		var b := UiTheme.button(label)
		b.custom_minimum_size = Vector2(100, 0)
		b.clip_text = true
		b.set_meta("focus_key", "preset:%d" % i)
		b.pressed.connect(_open_preset_menu.bind(i))
		_preset_row.add_child(b)

	# Left: armor + module.
	clear_children(_left)
	_left.add_child(UiTheme.label("GEAR", "DimLabel"))
	for slot in LEFT_SLOTS:
		_left.add_child(_slot_button(slot))

	# Right: weapons, colours, deck.
	clear_children(_right)
	_right.add_child(UiTheme.label("WEAPONS", "DimLabel"))
	_right.add_child(_slot_button("ranged"))
	_right.add_child(_slot_button("melee"))
	_right.add_child(UiTheme.label("RUN COLORS", "DimLabel"))
	_right.add_child(_color_button("tech"))
	_right.add_child(_color_button("magic"))
	_right.add_child(UiTheme.label("DECK", "DimLabel"))
	var deck: Dictionary = GameState.decks[GameState.active_deck]
	var deck_skills: Array = deck["skills"]
	var playable: int = GameState.playable_deck_count(GameState.active_deck)
	_right.add_child(UiTheme.label(String(deck["name"])))
	var count_text := "%d / %d Skills ready" % [playable, GameState.DECK_SIZE]
	if playable < deck_skills.size():
		count_text = "%d / %d ready (%d not usable)" % [playable, GameState.DECK_SIZE, deck_skills.size() - playable]
	var count_label := UiTheme.label(count_text, "DimLabel")
	if playable < GameState.DECK_SIZE:
		count_label.theme_type_variation = "WarningLabel"
	_right.add_child(count_label)
	var edit := UiTheme.button("Edit deck")
	edit.set_meta("focus_key", "deck:edit")
	edit.pressed.connect(go_to.bind(DECK_EDIT))
	_right.add_child(edit)

	# Centre: stats and Eli.
	clear_children(_stats)
	var hp := UiTheme.label("HP %d" % GameState.max_hp())
	_stats.add_child(hp)
	var tech := UiTheme.label("Tech items %d" % GameState.count_affinity("tech"))
	tech.add_theme_color_override("font_color", UiTheme.CYAN)
	_stats.add_child(tech)
	var magic := UiTheme.label("Magic items %d" % GameState.count_affinity("magic"))
	magic.add_theme_color_override("font_color", UiTheme.MAGENTA)
	_stats.add_child(magic)
	_eli.refresh()

	# Teleport only with a full, playable deck.
	var deck_ready: bool = GameState.is_active_deck_ready()
	_teleport_button.disabled = not deck_ready or _teleporting
	if deck_ready:
		_hint.text = ""
	else:
		_hint.text = "Deck needs %d playable Skills: Edit deck" % GameState.DECK_SIZE

	# Put focus back where it was (the old buttons were just replaced).
	restore_focus(keep_focus, ["slot:helmet"])


## The button for one gear slot: item name, its perk, rarity pips and the
## colour it shows in.
func _slot_button(slot: String) -> Button:
	var id: String = GameState.equipped(slot)
	var title: String = SLOT_TITLES[slot]
	var lines: Array = [["- empty -", "DimLabel"], [title, "DimLabel"]]
	var color_name := ""
	var pips := 0
	if id != "":
		var card := CardDb.get_card(id)
		lines = [[String(card.get("name", id)), ""], ["%s: %s" % [title, card.get("text", "")], "DimLabel"]]
		color_name = _tile_color(id)
		pips = int(card.get("pips", 0))
	var b := CardWidgets.card_button(lines, color_name, pips, Vector2(SIDE_BUTTON_W, 34))
	b.set_meta("focus_key", "slot:" + slot)
	b.tooltip_text = "Change %s" % title.to_lower()
	b.pressed.connect(_open_slot_picker.bind(slot))
	return b


## The tile colour shown next to an item: its run colour, or grey for colourless.
func _tile_color(id: String) -> String:
	var card := CardDb.get_card(id)
	if bool(card.get("colorless", true)):
		return "none"
	return GameState.run_color_for(id)


func _color_button(side: String) -> Button:
	var color_name := String(GameState.loadout[side + "_color"])
	var lines := [["%s: %s" % [side.capitalize(), color_name.capitalize()], ""],
		["%s gear shows this color" % side.capitalize(), "DimLabel"]]
	var b := CardWidgets.card_button(lines, color_name, 0, Vector2(SIDE_BUTTON_W, 30))
	b.set_meta("focus_key", "color:" + side)
	b.pressed.connect(_open_color_picker.bind(side))
	return b


# ---------------------------------------------------------------- gear pickers

## Opens the list of owned cards for a slot. Cards that don't fit the run
## colours are shown greyed out with the reason.
func _open_slot_picker(slot: String) -> void:
	var title: String = SLOT_TITLES[slot]
	var m := UiModal.open(self, "Choose: " + title, 320)
	var list := m.add_scroll_list(196)
	var current: String = GameState.equipped(slot)
	var focus_me: Control = null

	# Armor and the module can be left empty; weapons fall back to the starter.
	if slot != "ranged" and slot != "melee":
		var none := CardWidgets.card_button([["- empty -", ""], ["Wear nothing here", "DimLabel"]], "", 0, Vector2(300, 28))
		m.hook_button(none, _equip.bind(slot, ""))
		list.add_child(none)
		focus_me = none

	var ids := _owned_for_slot(slot)
	for id in ids:
		var card := CardDb.get_card(id)
		var problem := _equip_problem(id)
		var name_text := String(card["name"])
		if id == current:
			name_text += "  (equipped)"
		var sub: String = card["text"] if problem == "" else problem
		var b := CardWidgets.card_button([[name_text, ""], [sub, "DimLabel"]], _tile_color(id), int(card["pips"]), Vector2(300, 28))
		if problem != "":
			b.disabled = true
			b.modulate.a = 0.55
		m.hook_button(b, _equip.bind(slot, id))
		list.add_child(b)
		if id == current or focus_me == null:
			focus_me = b
	if ids.is_empty():
		m.add_text("You don't own any %s cards yet." % title.to_lower(), "DimLabel")
	m.add_button("Cancel", Callable())
	if focus_me != null:
		m.focus_later(focus_me)
	else:
		m.focus_first()


## Owned card ids that go in a slot, in sheet order.
func _owned_for_slot(slot: String) -> Array:
	var kind := "armor"
	if slot == "module":
		kind = "module"
	elif slot == "ranged" or slot == "melee":
		kind = "weapon"
	var out: Array = []
	for id in CardDb.ids_of_kind(kind):
		var card := CardDb.get_card(id)
		if kind != "module" and card["slot"] != slot:
			continue
		if GameState.owns(id):
			out.append(id)
	return out


## Why a card can't be equipped right now ("" = it can).
func _equip_problem(id: String) -> String:
	var card := CardDb.get_card(id)
	if not card["supported"]:
		return "Not built yet (uses an effect block in progress)"
	if GameState.can_equip(id):
		return ""
	var owned: Array = []
	for color in GameState.owned_colors(id):
		owned.append(String(color).capitalize())
	var needed: String = GameState.run_color_for(id)
	return "Needs %s (you own: %s)" % [needed.capitalize(), ", ".join(PackedStringArray(owned))]


func _equip(slot: String, id: String) -> void:
	GameState.equip(slot, id)
	_eli.sprite.play("cast")   # a little "suit up" flourish


# ---------------------------------------------------------------- run colours

func _open_color_picker(side: String) -> void:
	var m := UiModal.open(self, "%s color" % side.capitalize(), 300)
	m.add_text("%s gear must be owned in this color. Changing it takes off every card of the old color." % side.capitalize(), "DimLabel")
	var grid := GridContainer.new()
	grid.columns = 2
	grid.add_theme_constant_override("h_separation", 3)
	grid.add_theme_constant_override("v_separation", 3)
	m.content.add_child(grid)
	var current := String(GameState.loadout[side + "_color"])
	var focus_me: Control = null
	for color in CardColors.ORDER:
		var label := String(color).capitalize()
		if color == current:
			label += " (now)"
		var b := CardWidgets.card_button([[label, ""], [ColorSymbol.SYMBOL_NAMES[color], "DimLabel"]], color, 0, Vector2(140, 26))
		m.hook_button(b, _pick_color.bind(side, color))
		grid.add_child(b)
		if color == current:
			focus_me = b
	m.add_button("Cancel", Callable())
	if focus_me != null:
		m.focus_later(focus_me)


## Asks first if the change would take anything off (decided rule).
func _pick_color(side: String, color: String) -> void:
	var losses: Dictionary = GameState.color_change_losses(side, color)
	var gear: Array = losses["gear"]
	var skills: Array = losses["skills"]
	if gear.is_empty() and skills.is_empty():
		GameState.set_run_color(side, color)
		return
	var lines: Array = []
	if not gear.is_empty():
		var names: Array = []
		for slot in gear:
			names.append(String(CardDb.get_card(GameState.equipped(slot)).get("name", slot)))
		lines.append("Gear: " + ", ".join(PackedStringArray(names)))
	if not skills.is_empty():
		lines.append("%d deck Skill(s): %s" % [skills.size(), _skill_summary(skills)])
	var old_color := String(GameState.loadout[side + "_color"]).capitalize()
	var text := "Changing the %s color from %s to %s takes off every %s card:\n%s" % [
		side, old_color, color.capitalize(), old_color, "\n".join(PackedStringArray(lines))]
	UiModal.confirm(self, "Change %s color?" % side, text, "Change it", GameState.set_run_color.bind(side, color))


## "Flask Toss x2, Rail Spike" from a list of Skill ids.
func _skill_summary(ids: Array) -> String:
	var counts: Dictionary = {}
	for id in ids:
		counts[id] = int(counts.get(id, 0)) + 1
	var parts: Array = []
	for id in counts:
		var skill_name := String(CardDb.get_card(id).get("name", id))
		parts.append(skill_name if counts[id] == 1 else "%s x%d" % [skill_name, counts[id]])
	return ", ".join(PackedStringArray(parts))


# ---------------------------------------------------------------- saved loadouts

func _open_preset_menu(index: int) -> void:
	var preset: Dictionary = GameState.saved_loadouts[index]
	var m := UiModal.open(self, "Saved loadout %d: %s" % [index + 1, preset["name"]], 220)
	var load_button := m.add_button("Load it", _load_preset.bind(index))
	load_button.disabled = GameState.preset_is_empty(index)
	m.add_button("Save current loadout here", _save_preset.bind(index))
	m.add_button("Rename", _rename_preset.bind(index))
	m.add_button("Cancel", Callable())
	m.focus_first()


func _load_preset(index: int) -> void:
	var removed: Array = GameState.load_preset(index)
	if removed.is_empty():
		toast("Loadout loaded")
	else:
		UiModal.message(self, "Loaded, with changes", "These aren't owned in the saved colors any more, so they were left off: " + ", ".join(PackedStringArray(removed)))


func _save_preset(index: int) -> void:
	GameState.save_preset(index)
	toast("Loadout saved")


func _rename_preset(index: int) -> void:
	var preset: Dictionary = GameState.saved_loadouts[index]
	# (Not .bind(index): bound values go AFTER the typed name, the wrong order.)
	var on_ok := func(new_name: String) -> void:
		GameState.rename_preset(index, new_name)
	UiModal.ask_text(self, "Rename loadout", String(preset["name"]), on_ok)


# ---------------------------------------------------------------- difficulty and teleport

func _pick_difficulty(difficulty: String) -> void:
	_difficulty = difficulty
	GameState.last_difficulty = difficulty
	GameState.save_game()


## Starts the run: RunManager (the Run stream's autoload) takes it from here.
func _teleport() -> void:
	if _teleporting:
		return
	if not GameState.is_active_deck_ready():
		toast("The deck needs %d playable Skills first" % GameState.DECK_SIZE)
		return
	# Looked up by path instead of writing RunManager.start_run(), so this
	# script still works before the RunManager autoload exists.
	var run_manager := get_node_or_null("/root/RunManager")
	if run_manager == null or not run_manager.has_method("start_run"):
		push_warning("Loadout: there's no RunManager autoload yet, so Teleport can't start a run")
		toast("Runs aren't hooked up yet (no RunManager)")
		return
	_teleporting = true
	_teleport_button.disabled = true
	_eli.sprite.play("teleport_out")   # Eli beams away...
	await get_tree().create_timer(0.45).timeout
	# The run starts here, so the next screen is the battle.
	run_manager.call("start_run", _difficulty)
