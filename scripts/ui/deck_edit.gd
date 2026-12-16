extends UiScreen
## Deck edit: build the 20-Skill decks (design/ui-menus.md).
##
##   Header:  5 deck slots. Slot 1 = the premade Starter deck (editable),
##            slot 2 open, slots 3-5 locked until a run is cleared on
##            Easy / Normal / Hard.
##   Left:    the deck's Skills, sorted by cooldown, with - / + for copies.
##   Right:   your owned Skills, with search and filters, and "+ Add".
##   Footer:  which slot you're editing, Rename, and "Use this deck".
##
## Deck rules (GameState.add_problem checks them): 20 Skills, at most 2
## copies of one Skill, and only Skills you own in one of the run's two
## colours (the "Run colors" filter is on by default). Changes save at once.

## The filter buttons cycle through these when pressed.
const COLOR_FILTERS := ["run", "all"]
const COLOR_FILTER_NAMES := {"run": "Run colors", "all": "All colors"}
const FAMILY_FILTERS := ["all", "tech", "magic", "human", "neutral"]
const RARITY_FILTERS := ["all", "common", "uncommon", "rare", "legendary"]

var _slot: int = 0                 # the deck slot being edited
var _color_filter: String = "run"
var _family_filter: String = "all"
var _rarity_filter: String = "all"
var _refresh_pending := false

var _tabs: HBoxContainer
var _deck_title: Label
var _deck_counter: Label
var _deck_list: VBoxContainer
var _owned_list: VBoxContainer
var _search: LineEdit
var _color_button: Button
var _family_button: Button
var _rarity_button: Button
var _footer_label: Label
var _rename_button: Button
var _use_button: Button


func _ready() -> void:
	super()
	_slot = GameState.active_deck
	_build_header()
	_build_deck_panel()
	_build_owned_panel()
	_build_footer()
	_refresh()
	GameState.changed.connect(_queue_refresh)
	focus_later(find_by_key(self, "tab:%d" % _slot))


## Esc / B goes back to the loadout (the deck you were editing stays saved).
func go_back() -> void:
	go_to(LOADOUT)


# ---------------------------------------------------------------- building

func _build_header() -> void:
	var back := UiTheme.button("< Back")
	back.position = Vector2(MARGIN, 6)
	back.pressed.connect(go_back)
	add_child(back)
	var title := UiTheme.label("DECK EDIT", "HeaderLabel")
	title.position = Vector2(64, 6)
	add_child(title)
	_tabs = HBoxContainer.new()
	_tabs.position = Vector2(166, 6)
	_tabs.add_theme_constant_override("separation", 4)
	add_child(_tabs)


func _build_deck_panel() -> void:
	var panel := add_panel(Rect2(MARGIN, 30, 300, 280))
	var top := HBoxContainer.new()
	panel.add_child(top)
	_deck_title = UiTheme.label("", "HeaderLabel")
	_deck_title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_deck_title.clip_text = true
	top.add_child(_deck_title)
	_deck_counter = UiTheme.label("", "")
	top.add_child(_deck_counter)
	panel.add_child(UiTheme.label("In the deck (sorted by cooldown)", "DimLabel"))
	_deck_list = _scroll_list(panel, 230)


func _build_owned_panel() -> void:
	var panel := add_panel(Rect2(314, 30, 318, 280))
	_search = LineEdit.new()
	_search.placeholder_text = "Search Skills..."
	_search.clear_button_enabled = true
	_search.text_changed.connect(_on_search_changed)
	panel.add_child(_search)
	var filters := HBoxContainer.new()
	filters.add_theme_constant_override("separation", 3)
	panel.add_child(filters)
	_color_button = UiTheme.button("")
	_color_button.pressed.connect(_cycle_filter.bind("color"))
	filters.add_child(_color_button)
	_family_button = UiTheme.button("")
	_family_button.pressed.connect(_cycle_filter.bind("family"))
	filters.add_child(_family_button)
	_rarity_button = UiTheme.button("")
	_rarity_button.pressed.connect(_cycle_filter.bind("rarity"))
	filters.add_child(_rarity_button)
	_owned_list = _scroll_list(panel, 214)


func _build_footer() -> void:
	var row := HBoxContainer.new()
	row.position = Vector2(MARGIN, 318)
	row.custom_minimum_size = Vector2(SCREEN.x - MARGIN * 2, 30)
	row.add_theme_constant_override("separation", 6)
	add_child(row)
	_footer_label = UiTheme.label("")
	_footer_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_footer_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row.add_child(_footer_label)
	_rename_button = UiTheme.button("Rename")
	_rename_button.pressed.connect(_rename)
	row.add_child(_rename_button)
	_use_button = UiTheme.button("Use this deck", true)
	_use_button.custom_minimum_size = Vector2(130, 0)
	_use_button.pressed.connect(_use_deck)
	row.add_child(_use_button)


func _scroll_list(parent: Control, height: int) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, height)
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true
	parent.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 1)
	scroll.add_child(list)
	return list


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
	var deck: Dictionary = GameState.decks[_slot]
	var skills: Array = deck["skills"]
	var unlocked: bool = deck["unlocked"]

	# Slot tabs.
	clear_children(_tabs)
	var group := ButtonGroup.new()
	for i in GameState.DECK_SLOT_COUNT:
		var d: Dictionary = GameState.decks[i]
		var text := "%d %s" % [i + 1, d["name"]] if d["unlocked"] else "%d Locked" % (i + 1)
		if i == GameState.active_deck:
			text = "* " + text   # * = the deck the next run uses
		var tab := UiTheme.button(text)
		tab.theme_type_variation = "TabButton"
		tab.toggle_mode = true
		tab.button_group = group
		tab.button_pressed = i == _slot
		tab.custom_minimum_size = Vector2(88, 0)
		tab.clip_text = true
		tab.tooltip_text = GameState.deck_unlock_text(i) if not d["unlocked"] else String(d["name"])
		tab.set_meta("focus_key", "tab:%d" % i)
		tab.pressed.connect(_select_slot.bind(i))
		_tabs.add_child(tab)

	# Left: title, counter and the deck list.
	_deck_title.text = String(deck["name"])
	var playable: int = GameState.playable_deck_count(_slot)
	_deck_counter.text = "%d / %d" % [skills.size(), GameState.DECK_SIZE]
	if skills.size() == GameState.DECK_SIZE and playable == GameState.DECK_SIZE:
		_deck_counter.add_theme_color_override("font_color", UiTheme.GOLD)
	else:
		_deck_counter.add_theme_color_override("font_color", UiTheme.WARNING)
	clear_children(_deck_list)
	if not unlocked:
		var locked := UiTheme.label("Locked. %s to open this slot." % GameState.deck_unlock_text(_slot))
		locked.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		locked.custom_minimum_size = Vector2(280, 0)
		_deck_list.add_child(locked)
	elif skills.is_empty():
		_deck_list.add_child(UiTheme.label("Empty: add Skills from the right.", "DimLabel"))
	else:
		if playable < skills.size():
			var warn := UiTheme.label("%d Skill(s) can't be played with these run colors (marked !)." % (skills.size() - playable), "WarningLabel")
			warn.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
			warn.custom_minimum_size = Vector2(280, 0)
			_deck_list.add_child(warn)
		for id in _sorted_by_cooldown(_unique(skills)):
			_deck_list.add_child(_deck_row(id, skills.count(id)))

	# Right: filter buttons and the owned list.
	_color_button.text = "Colors: " + String(COLOR_FILTER_NAMES[_color_filter])
	_family_button.text = "Family: " + _family_filter.capitalize()
	_rarity_button.text = "Rarity: " + _rarity_filter.capitalize()
	clear_children(_owned_list)
	var shown := 0
	for id in _sorted_by_cooldown(_filtered_owned()):
		_owned_list.add_child(_owned_row(id))
		shown += 1
	if shown == 0:
		var none := UiTheme.label("No owned Skills match these filters.", "DimLabel")
		_owned_list.add_child(none)

	# Footer.
	var active_text := " (the deck your next run uses)" if _slot == GameState.active_deck else ""
	_footer_label.text = "Editing slot %d: %s%s" % [_slot + 1, deck["name"], active_text]
	_rename_button.disabled = not unlocked
	_use_button.disabled = not unlocked

	# Focus back where it was. If that row is gone (last copy removed), go to
	# the same Skill's "+ Add" button, or else this slot's tab.
	var fallbacks: Array = []
	if keep_focus.begins_with("deck-:") or keep_focus.begins_with("deck+:"):
		fallbacks.append("add:" + keep_focus.substr(6))
	fallbacks.append("tab:%d" % _slot)
	restore_focus(keep_focus, fallbacks)


## One line of the deck: name, cooldown, pips, copies, and - / + buttons.
func _deck_row(id: String, count: int) -> Control:
	var card := CardDb.get_card(id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var usable: int = GameState.usable_copies(id)
	var name_label := UiTheme.label(String(card.get("name", id)))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	if card.is_empty() or not card["supported"] or count > usable:
		name_label.text = "! " + name_label.text
		name_label.add_theme_color_override("font_color", UiTheme.WARNING)
		name_label.tooltip_text = "Not owned in the run colors (or not built yet)"
		name_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(name_label)
	row.add_child(UiTheme.label("%ss" % _cooldown_text(card), "DimLabel"))
	row.add_child(RarityPips.make(int(card.get("pips", 1))))
	var count_label := UiTheme.label("x%d" % count)
	count_label.custom_minimum_size = Vector2(18, 0)
	row.add_child(count_label)
	var minus := UiTheme.button("-")
	minus.theme_type_variation = "CompactButton"
	minus.custom_minimum_size = Vector2(18, 0)
	minus.set_meta("focus_key", "deck-:" + id)
	minus.pressed.connect(GameState.deck_remove.bind(_slot, id))
	row.add_child(minus)
	var plus := UiTheme.button("+")
	plus.theme_type_variation = "CompactButton"
	plus.custom_minimum_size = Vector2(18, 0)
	plus.set_meta("focus_key", "deck+:" + id)
	var problem: String = GameState.add_problem(_slot, id)
	plus.disabled = problem != ""
	plus.tooltip_text = problem if problem != "" else "Add a copy"
	plus.pressed.connect(_add.bind(id))
	row.add_child(plus)
	return row


## One line of the owned list: name, family, cooldown, pips, which run
## colours you own it in, and "+ Add" (or why it can't be added).
func _owned_row(id: String) -> Control:
	var card := CardDb.get_card(id)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	var name_label := UiTheme.label(String(card["name"]))
	name_label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	name_label.clip_text = true
	name_label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	name_label.tooltip_text = "%s\n%s" % [card["display_id"], card["text"]]
	name_label.mouse_filter = Control.MOUSE_FILTER_PASS
	row.add_child(name_label)
	var family := UiTheme.label(String(card["family"]), "DimLabel")
	family.custom_minimum_size = Vector2(34, 0)
	row.add_child(family)
	row.add_child(UiTheme.label("%ss" % _cooldown_text(card), "DimLabel"))
	row.add_child(RarityPips.make(int(card["pips"])))
	# The two run colours: in colour if owned in it, grey if not.
	var tech := String(GameState.loadout["tech_color"])
	var magic := String(GameState.loadout["magic_color"])
	row.add_child(ColorSymbol.make(tech, not GameState.owns(id, tech)))
	if magic != tech:
		row.add_child(ColorSymbol.make(magic, not GameState.owns(id, magic)))
	var problem: String = GameState.add_problem(_slot, id)
	var add := UiTheme.button("+ Add" if problem == "" else problem)
	add.theme_type_variation = "CompactButton"
	add.tooltip_text = problem
	add.custom_minimum_size = Vector2(70, 0)
	add.clip_text = true
	add.disabled = problem != ""
	add.set_meta("focus_key", "add:" + id)
	add.pressed.connect(_add.bind(id))
	row.add_child(add)
	return row


# ---------------------------------------------------------------- what's listed

## Owned Skills that pass the search box and the three filters.
func _filtered_owned() -> Array:
	var out: Array = []
	var search := _search.text.strip_edges().to_lower()
	var tech := String(GameState.loadout["tech_color"])
	var magic := String(GameState.loadout["magic_color"])
	for id in CardDb.ids_of_kind("skill"):
		if not GameState.owns(id):
			continue
		var card := CardDb.get_card(id)
		if _color_filter == "run" and not (GameState.owns(id, tech) or GameState.owns(id, magic)):
			continue
		if _family_filter != "all" and card["family"] != _family_filter:
			continue
		if _rarity_filter != "all" and card["rarity"] != _rarity_filter:
			continue
		if search != "":
			var haystack := (String(card["name"]) + " " + String(card["display_id"])).to_lower()
			if not haystack.contains(search):
				continue
		out.append(id)
	return out


## Each id once, keeping the first-seen order.
func _unique(ids: Array) -> Array:
	var out: Array = []
	for id in ids:
		if not out.has(id):
			out.append(id)
	return out


## Sorted by cooldown (shortest first), then by name.
func _sorted_by_cooldown(ids: Array) -> Array:
	var out := ids.duplicate()
	out.sort_custom(_cooldown_less)
	return out


func _cooldown_less(a: String, b: String) -> bool:
	var card_a := CardDb.get_card(a)
	var card_b := CardDb.get_card(b)
	var cd_a := float(card_a.get("cooldown", 0.0))
	var cd_b := float(card_b.get("cooldown", 0.0))
	if cd_a != cd_b:
		return cd_a < cd_b
	return String(card_a.get("name", a)) < String(card_b.get("name", b))


## "6" for 6.0 seconds, "7.5" for 7.5.
func _cooldown_text(card: Dictionary) -> String:
	var cd := float(card.get("cooldown", 0.0))
	if is_equal_approx(cd, roundf(cd)):
		return str(int(cd))
	return "%.1f" % cd


# ---------------------------------------------------------------- actions

func _select_slot(slot: int) -> void:
	_slot = slot
	_queue_refresh()


func _add(id: String) -> void:
	if not GameState.deck_add(_slot, id):
		toast(GameState.add_problem(_slot, id))


func _cycle_filter(which: String) -> void:
	match which:
		"color":
			_color_filter = _next_in(COLOR_FILTERS, _color_filter)
		"family":
			_family_filter = _next_in(FAMILY_FILTERS, _family_filter)
		"rarity":
			_rarity_filter = _next_in(RARITY_FILTERS, _rarity_filter)
	_queue_refresh()


func _next_in(options: Array, current: String) -> String:
	var i := options.find(current)
	return String(options[(i + 1) % options.size()])


func _on_search_changed(_new_text: String) -> void:
	_queue_refresh()


func _rename() -> void:
	var deck: Dictionary = GameState.decks[_slot]
	var slot := _slot
	var on_ok := func(new_name: String) -> void:
		GameState.rename_deck(slot, new_name)
	UiModal.ask_text(self, "Rename deck", String(deck["name"]), on_ok)


func _use_deck() -> void:
	GameState.set_active_deck(_slot)
	go_to(LOADOUT)
