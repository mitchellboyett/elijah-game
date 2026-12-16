extends UiScreen
## The main menu: the first screen the game opens (project.godot's main scene).
## Start run -> Loadout. Collection, Settings, Quit. Records is "coming soon".
## Footer: credits, decks open, runs cleared.

var _quit_button: Button


func _ready() -> void:
	super()
	add_child(Skyline.new())

	# Title.
	var title := UiTheme.label("ELI:", "TitleLabel")
	title.position = Vector2(32, 30)
	add_child(title)
	var subtitle := UiTheme.label("Cybernetic Sorcerer", "HeaderLabel")
	subtitle.add_theme_color_override("font_color", UiTheme.MAGENTA)
	subtitle.position = Vector2(34, 62)
	add_child(subtitle)

	# Buttons, top to bottom.
	var menu := VBoxContainer.new()
	menu.position = Vector2(32, 104)
	menu.custom_minimum_size = Vector2(150, 0)
	menu.add_theme_constant_override("separation", 5)
	add_child(menu)
	var start := _menu_button(menu, "Start run", true)
	start.pressed.connect(go_to.bind(LOADOUT))
	_menu_button(menu, "Collection").pressed.connect(go_to.bind(COLLECTION))
	_menu_button(menu, "Records (soon)").pressed.connect(toast.bind("Records are coming soon"))
	_menu_button(menu, "Settings").pressed.connect(go_to.bind(SETTINGS))
	_quit_button = _menu_button(menu, "Quit")
	_quit_button.pressed.connect(get_tree().quit)

	# Eli on his teleporter pad.
	var eli := EliPreview.new()
	eli.position = Vector2(380, 70)
	eli.size = Vector2(220, 230)
	add_child(eli)

	_build_footer()
	focus_later(start)


func _menu_button(menu: VBoxContainer, text: String, primary: bool = false) -> Button:
	var b := UiTheme.button(text, primary)
	b.custom_minimum_size = Vector2(150, 20)
	b.alignment = HORIZONTAL_ALIGNMENT_LEFT
	menu.add_child(b)
	return b


func _build_footer() -> void:
	var bar := PanelContainer.new()
	bar.position = Vector2(0, SCREEN.y - 20)
	bar.size = Vector2(SCREEN.x, 20)
	bar.custom_minimum_size = bar.size
	add_child(bar)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 16)
	bar.add_child(row)

	var credits := UiTheme.label("Credits: %d" % GameState.credits, "GoldLabel")
	row.add_child(credits)
	row.add_child(UiTheme.label("Decks open: %d / %d" % [GameState.open_deck_count(), GameState.DECK_SLOT_COUNT]))
	var cleared_names: Array = []
	for difficulty in GameState.DIFFICULTIES:
		if bool(GameState.cleared.get(difficulty, false)):
			cleared_names.append(String(difficulty).capitalize())
	var cleared_text := "none yet" if cleared_names.is_empty() else ", ".join(PackedStringArray(cleared_names))
	row.add_child(UiTheme.label("Cleared: " + cleared_text))
	var spacer := Control.new()
	spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	row.add_child(spacer)
	var debug_text := "DEBUG: all cards unlocked   " if GameState.DEBUG_UNLOCK_ALL else ""
	row.add_child(UiTheme.label(debug_text + "Prototype build", "DimLabel"))


## Esc / B on the main menu doesn't quit by surprise: it jumps to Quit.
func go_back() -> void:
	if _quit_button != null:
		_quit_button.grab_focus()


## The city skyline behind the menu, drawn with plain rectangles: dark towers
## with a few lit cyan and magenta windows. (Placeholder until there's art.)
class Skyline extends Control:
	func _ready() -> void:
		set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		mouse_filter = Control.MOUSE_FILTER_IGNORE

	func _draw() -> void:
		var ground := size.y - 20
		# A fixed random number generator, so the skyline looks the same every time.
		var rng := RandomNumberGenerator.new()
		rng.seed = 2100
		var x := 0
		while x < int(size.x):
			var w := rng.randi_range(18, 44)
			var h := rng.randi_range(40, 150)
			var tower := Rect2(x, ground - h, w - 2, h)
			draw_rect(tower, Color("0f1530"))
			draw_rect(Rect2(tower.position, Vector2(tower.size.x, 1)), Color("1c2750"))
			# Windows: every 4 pixels, a few of them lit.
			var wy := int(tower.position.y) + 4
			while wy < int(ground) - 4:
				var wx := int(tower.position.x) + 3
				while wx < int(tower.end.x) - 3:
					var roll := rng.randf()
					if roll < 0.06:
						draw_rect(Rect2(wx, wy, 2, 2), Color(UiTheme.CYAN, 0.5))
					elif roll < 0.09:
						draw_rect(Rect2(wx, wy, 2, 2), Color(UiTheme.MAGENTA, 0.45))
					wx += 5
				wy += 6
			x += w
		# Horizon glow line.
		draw_rect(Rect2(0, ground, size.x, 1), Color(UiTheme.CYAN, 0.25))
