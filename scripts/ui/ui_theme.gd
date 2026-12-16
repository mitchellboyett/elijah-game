class_name UiTheme
extends RefCounted
## The look shared by every menu screen: colours, font sizes and one Theme
## resource (button boxes, panels, labels...). Every screen calls
## UiTheme.get_theme() once, so changing a colour here changes every menu.
##
## Colours come from the "ELI menus" mockups (drawn at 1920x1080 = our
## 640x360 x3, so every size in the mockups is divided by 3 here).
## The Theme is built in code (not a .tres file) so each line can explain itself.

# ---------------------------------------------------------------- colours
const BG := Color("0a0d1a")          # screen background (dark navy)
const PANEL := Color("111830")       # panels and buttons
const PANEL_LIGHT := Color("18224a") # hovered buttons, selected rows
const BORDER := Color("2a3766")      # panel and button borders
const CYAN := Color("3cf0ff")        # focus, highlights, headers
const MAGENTA := Color("ff4fd0")     # magic accents, secondary highlights
const RED := Color("ff3d55")         # primary buttons (Start run, Teleport)
const GOLD := Color("ffc45c")        # credits, complete collection entries
const TEXT := Color("e6ecff")        # normal text
const TEXT_DIM := Color("8a94b8")    # hints and secondary text
const WARNING := Color("ffb347")     # conflict / problem messages

# ---------------------------------------------------------------- font sizes (pixels at 640x360)
const FONT_SMALL := 8
const FONT_NORMAL := 10
const FONT_HEADER := 14
const FONT_TITLE := 24

## Drop a pixel font here (a .ttf or .otf) and every menu uses it.
## Until then the menus use Godot's built-in font with smoothing turned off.
const PIXEL_FONT_PATHS := ["res://art/ui/fonts/pixel_font.ttf", "res://art/ui/fonts/pixel_font.otf"]

## Built once, then shared ("static var" = one copy for the whole game).
static var _theme: Theme = null


## The shared menu Theme. Screens set `theme = UiTheme.get_theme()` on their
## root Control and every child inherits it.
static func get_theme() -> Theme:
	if _theme == null:
		_theme = _build_theme()
	return _theme


# ---------------------------------------------------------------- small helpers screens use

## A Label with one of the theme's label styles:
## "" = normal, "HeaderLabel", "TitleLabel", "DimLabel", "GoldLabel".
static func label(text: String, variation: String = "") -> Label:
	var l := Label.new()
	l.text = text
	if variation != "":
		l.theme_type_variation = variation
	return l


## A Button. primary = true makes it the red "do the main thing" button.
static func button(text: String, primary: bool = false) -> Button:
	var b := Button.new()
	b.text = text
	if primary:
		b.theme_type_variation = "PrimaryButton"
	return b


## Makes a node and everything inside it let mouse clicks through, so a Button
## with labels inside still gets clicked (labels inside would otherwise "eat" it).
static func ignore_mouse(node: Node) -> void:
	if node is Control:
		(node as Control).mouse_filter = Control.MOUSE_FILTER_IGNORE
	for child in node.get_children():
		ignore_mouse(child)


## A filled box with a 1-pixel border: the building block of every panel and button.
static func box(fill: Color, border: Color, border_width: int = 1, padding: int = 4) -> StyleBoxFlat:
	var s := StyleBoxFlat.new()
	s.bg_color = fill
	s.border_color = border
	s.set_border_width_all(border_width)
	s.set_content_margin_all(padding)
	# No rounded corners and no anti-aliasing: crisp pixel edges.
	s.anti_aliasing = false
	return s


# ---------------------------------------------------------------- building the Theme

static func _build_theme() -> Theme:
	var t := Theme.new()
	t.default_font = _make_font()
	t.default_font_size = FONT_NORMAL

	# Panels (PanelContainer is what screens use for their boxes).
	t.set_stylebox("panel", "PanelContainer", box(PANEL, BORDER, 1, 4))
	t.set_stylebox("panel", "Panel", box(PANEL, BORDER, 1, 0))

	# Buttons: dark box, cyan border when hovered or focused.
	var normal := box(PANEL, BORDER, 1, 3)
	normal.content_margin_left = 6
	normal.content_margin_right = 6
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = PANEL_LIGHT
	hover.border_color = CYAN
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color("0d1226")
	pressed.border_color = CYAN
	var disabled := normal.duplicate() as StyleBoxFlat
	disabled.bg_color = Color("0d1224")
	disabled.border_color = Color("1c2547")
	# The focus box is drawn ON TOP of the button, so it's just a border.
	# It sticks out 1 pixel so it's easy to see which button the keyboard/controller is on.
	var focus := box(Color(0, 0, 0, 0), CYAN, 1, 0)
	focus.draw_center = false
	focus.set_expand_margin_all(1)
	t.set_stylebox("normal", "Button", normal)
	t.set_stylebox("hover", "Button", hover)
	t.set_stylebox("pressed", "Button", pressed)
	t.set_stylebox("hover_pressed", "Button", pressed)
	t.set_stylebox("disabled", "Button", disabled)
	t.set_stylebox("focus", "Button", focus)
	t.set_color("font_color", "Button", TEXT)
	t.set_color("font_hover_color", "Button", CYAN)
	t.set_color("font_focus_color", "Button", TEXT)
	t.set_color("font_pressed_color", "Button", CYAN)       # also "toggled on" (tabs)
	t.set_color("font_hover_pressed_color", "Button", CYAN)
	t.set_color("font_disabled_color", "Button", Color(TEXT_DIM, 0.5))

	# "PrimaryButton": the red main-action button (Start run, Teleport, Use this deck).
	t.set_type_variation("PrimaryButton", "Button")
	var p_normal := normal.duplicate() as StyleBoxFlat
	p_normal.bg_color = RED
	p_normal.border_color = Color("ff8a99")
	var p_hover := p_normal.duplicate() as StyleBoxFlat
	p_hover.bg_color = Color("ff5c70")
	p_hover.border_color = Color.WHITE
	var p_disabled := disabled.duplicate() as StyleBoxFlat
	p_disabled.bg_color = Color("3a1a26")
	p_disabled.border_color = Color("5a2a38")
	var p_focus := focus.duplicate() as StyleBoxFlat
	p_focus.border_color = GOLD
	t.set_stylebox("normal", "PrimaryButton", p_normal)
	t.set_stylebox("hover", "PrimaryButton", p_hover)
	t.set_stylebox("pressed", "PrimaryButton", p_hover)
	t.set_stylebox("hover_pressed", "PrimaryButton", p_hover)
	t.set_stylebox("disabled", "PrimaryButton", p_disabled)
	t.set_stylebox("focus", "PrimaryButton", p_focus)
	t.set_color("font_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_hover_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_focus_color", "PrimaryButton", Color.WHITE)
	t.set_color("font_pressed_color", "PrimaryButton", Color.WHITE)

	# "TabButton": toggle buttons used as tabs and option pickers. When toggled
	# on they get a cyan border and a lighter fill so the choice is obvious.
	t.set_type_variation("TabButton", "Button")
	var tab_on := normal.duplicate() as StyleBoxFlat
	tab_on.bg_color = PANEL_LIGHT
	tab_on.border_color = CYAN
	t.set_stylebox("pressed", "TabButton", tab_on)
	t.set_stylebox("hover_pressed", "TabButton", tab_on)

	# "CompactButton": a shorter button (1 pixel of padding above and below)
	# for long lists, like the control bindings and the deck's - / + buttons.
	t.set_type_variation("CompactButton", "Button")
	for state in ["normal", "hover", "pressed", "hover_pressed", "disabled"]:
		var compact := t.get_stylebox(state, "Button").duplicate() as StyleBoxFlat
		compact.content_margin_top = 1
		compact.content_margin_bottom = 1
		compact.content_margin_left = 4
		compact.content_margin_right = 4
		t.set_stylebox(state, "CompactButton", compact)

	# Labels.
	t.set_color("font_color", "Label", TEXT)
	t.set_type_variation("HeaderLabel", "Label")
	t.set_color("font_color", "HeaderLabel", CYAN)
	t.set_font_size("font_size", "HeaderLabel", FONT_HEADER)
	t.set_type_variation("TitleLabel", "Label")
	t.set_color("font_color", "TitleLabel", CYAN)
	t.set_font_size("font_size", "TitleLabel", FONT_TITLE)
	t.set_type_variation("DimLabel", "Label")
	t.set_color("font_color", "DimLabel", TEXT_DIM)
	t.set_font_size("font_size", "DimLabel", FONT_SMALL)
	t.set_type_variation("GoldLabel", "Label")
	t.set_color("font_color", "GoldLabel", GOLD)
	t.set_type_variation("WarningLabel", "Label")
	t.set_color("font_color", "WarningLabel", WARNING)
	t.set_font_size("font_size", "WarningLabel", FONT_SMALL)

	# Text boxes (search, rename).
	var edit := box(Color("0d1226"), BORDER, 1, 3)
	var edit_focus := box(Color("0d1226"), CYAN, 1, 3)
	t.set_stylebox("normal", "LineEdit", edit)
	t.set_stylebox("focus", "LineEdit", edit_focus)
	t.set_color("font_color", "LineEdit", TEXT)
	t.set_color("font_placeholder_color", "LineEdit", TEXT_DIM)
	t.set_color("caret_color", "LineEdit", CYAN)
	t.set_color("selection_color", "LineEdit", Color(CYAN, 0.35))

	# Thin pixel scroll bars.
	var bar := box(Color("0d1226"), Color("0d1226"), 0, 0)
	var grabber := box(BORDER, BORDER, 0, 0)
	var grabber_hot := box(CYAN, CYAN, 0, 0)
	for bar_type in ["VScrollBar", "HScrollBar"]:
		t.set_stylebox("scroll", bar_type, bar)
		t.set_stylebox("scroll_focus", bar_type, bar)
		t.set_stylebox("grabber", bar_type, grabber)
		t.set_stylebox("grabber_highlight", bar_type, grabber_hot)
		t.set_stylebox("grabber_pressed", bar_type, grabber_hot)

	# Tooltips.
	t.set_stylebox("panel", "TooltipPanel", box(PANEL, CYAN, 1, 3))
	t.set_color("font_color", "TooltipLabel", TEXT)
	t.set_font_size("font_size", "TooltipLabel", FONT_SMALL)
	return t


## The menu font. A pixel font in art/ui/fonts/ wins; otherwise Godot's
## built-in font with smoothing (anti-aliasing) off, so letters are made of
## whole pixels and stay crisp when the game is scaled up 3x.
static func _make_font() -> Font:
	for path in PIXEL_FONT_PATHS:
		if ResourceLoader.exists(path):
			var custom := load(path) as FontFile
			if custom != null:
				custom.antialiasing = TextServer.FONT_ANTIALIASING_NONE
				custom.hinting = TextServer.HINTING_NONE
				custom.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
				return custom
	var built_in: Font = ThemeDB.fallback_font
	if built_in is FontFile:
		# duplicate() so the battle's font (the same built-in one) isn't changed.
		var crisp := built_in.duplicate() as FontFile
		# Safety check: if the copy came out without the font's data, use the
		# original (smooth) font rather than showing no letters at all.
		if crisp != null and crisp.data.size() > 0:
			crisp.antialiasing = TextServer.FONT_ANTIALIASING_NONE
			crisp.subpixel_positioning = TextServer.SUBPIXEL_POSITIONING_DISABLED
			return crisp
	return built_in
