class_name UiModal
extends Control
## A pop-up box drawn over a screen: pickers ("choose a helmet"), yes/no
## questions and rename boxes all use it.
##
## While it's open:
##   - the screen behind is darkened and can't be clicked,
##   - keyboard/controller focus can't wander onto the screen behind (every
##     control behind it is made unfocusable until it closes),
##   - Esc / B closes it.
##
## Use it like this:
##     var m := UiModal.open(self, "Pick a helmet")
##     m.add_button("Visor Helmet", func(): equip("visor_helmet"))
##     m.add_button("Cancel", func(): pass)
##     m.focus_first()

signal closed

## Put the pop-up's contents in here (a vertical list).
var content: VBoxContainer
var _panel: PanelContainer
## [control, its old focus mode] for every control behind the pop-up.
var _locked: Array = []
## The control that had focus before (untyped on purpose: it may have been
## freed by the time the pop-up closes, and is_instance_valid() checks that).
var _return_focus = null


## Opens an empty pop-up on `screen`. width = the box's minimum width in pixels.
static func open(screen: Control, title: String, width: int = 240) -> UiModal:
	var m := UiModal.new()
	m._build(screen, title, width)
	return m


## A yes/no question. on_yes runs only if the player picks yes.
static func confirm(screen: Control, title: String, message: String, yes_text: String, on_yes: Callable) -> UiModal:
	var m := open(screen, title, 280)
	m.add_text(message)
	var row := m.add_row()
	var no := m.make_button("Cancel", Callable(), false)
	var yes := m.make_button(yes_text, on_yes, true)
	row.add_child(no)
	row.add_child(yes)
	m.focus_later(no)   # Cancel first, so a double press can't confirm by accident
	return m


## Just a message and an OK button.
static func message(screen: Control, title: String, text: String) -> UiModal:
	var m := open(screen, title, 260)
	m.add_text(text)
	var ok := m.add_button("OK", Callable())
	m.focus_later(ok)
	return m


## Asks for a name. on_ok gets the typed text (a String).
static func ask_text(screen: Control, title: String, current: String, on_ok: Callable) -> UiModal:
	var m := open(screen, title, 240)
	var edit := LineEdit.new()
	edit.text = current
	edit.max_length = 16
	edit.select_all_on_focus = true
	m.content.add_child(edit)
	var row := m.add_row()
	var cancel := m.make_button("Cancel", Callable(), false)
	var send_text := func() -> void:
		on_ok.call(edit.text)
	var ok := m.make_button("OK", send_text, true)
	row.add_child(cancel)
	row.add_child(ok)
	# Pressing Enter in the text box = OK.
	var on_enter := func(_typed: String) -> void:
		m.close()
		on_ok.call(edit.text)
	edit.text_submitted.connect(on_enter)
	m.focus_later(edit)
	# Since Godot 4.4 a LineEdit focused from code may wait for Enter before
	# it takes typing. edit() starts typing mode straight away. (has_method
	# check = harmless on versions without it.)
	if edit.has_method("edit"):
		edit.call_deferred("edit")
	return m


# ---------------------------------------------------------------- adding contents

## A wrapped line of text.
func add_text(text: String, variation: String = "") -> Label:
	var l := UiTheme.label(text, variation)
	l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	# The panel has 6 pixels of padding on each side.
	l.custom_minimum_size.x = _panel.custom_minimum_size.x - 12
	content.add_child(l)
	return l


## A full-width button. Pressing it closes the pop-up, then runs on_press
## (an empty Callable() just closes).
func add_button(text: String, on_press: Callable, primary: bool = false) -> Button:
	var b := make_button(text, on_press, primary)
	content.add_child(b)
	return b


## A button that closes the pop-up and then runs on_press (not added anywhere yet).
func make_button(text: String, on_press: Callable, primary: bool = false) -> Button:
	var b := UiTheme.button(text, primary)
	b.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	hook_button(b, on_press)
	return b


## Makes any button (e.g. a card button) close the pop-up and run on_press.
func hook_button(b: BaseButton, on_press: Callable) -> void:
	var on_click := func() -> void:
		close()
		if on_press.is_valid():
			on_press.call()
	b.pressed.connect(on_click)


## A row for buttons side by side.
func add_row() -> HBoxContainer:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	content.add_child(row)
	return row


## A scrolling list (for long pickers). Add buttons to the returned VBox.
func add_scroll_list(height: int) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(0, height)
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.follow_focus = true   # scrolls to whatever the controller selects
	content.add_child(scroll)
	var list := VBoxContainer.new()
	list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	list.add_theme_constant_override("separation", 2)
	scroll.add_child(list)
	return list


## Focus the first button in the pop-up (call after adding the contents).
func focus_first() -> void:
	var first := _first_focusable(content)
	if first != null:
		focus_later(first)


func focus_later(control: Control) -> void:
	control.call_deferred("grab_focus")


## Closes the pop-up and gives the screen behind its controls back.
func close() -> void:
	if is_queued_for_deletion():
		return
	for pair in _locked:
		var node: Variant = pair[0]
		if is_instance_valid(node):
			(node as Control).focus_mode = pair[1]
	_locked.clear()
	queue_free()
	if is_instance_valid(_return_focus) and (_return_focus as Control).is_visible_in_tree():
		(_return_focus as Control).grab_focus()
	closed.emit()


func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel"):
		get_viewport().set_input_as_handled()
		close()


# ---------------------------------------------------------------- building

func _build(screen: Control, title: String, width: int) -> void:
	_return_focus = screen.get_viewport().gui_get_focus_owner()
	_lock_focus(screen)
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_STOP   # nothing behind can be clicked

	var dim := ColorRect.new()
	dim.color = Color(0, 0, 0, 0.6)
	dim.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	dim.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(dim)

	var center := CenterContainer.new()
	center.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)

	_panel = PanelContainer.new()
	_panel.custom_minimum_size = Vector2(width, 0)
	_panel.add_theme_stylebox_override("panel", UiTheme.box(UiTheme.PANEL, UiTheme.CYAN, 1, 6))
	center.add_child(_panel)

	content = VBoxContainer.new()
	content.add_theme_constant_override("separation", 4)
	_panel.add_child(content)
	if title != "":
		content.add_child(UiTheme.label(title, "HeaderLabel"))

	screen.add_child(self)


## Makes every focusable control already on the screen unfocusable, and
## remembers how it was, so close() can put it back.
func _lock_focus(node: Node) -> void:
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			if c.focus_mode != Control.FOCUS_NONE:
				_locked.append([c, c.focus_mode])
				c.focus_mode = Control.FOCUS_NONE
		_lock_focus(child)


static func _first_focusable(node: Node) -> Control:
	for child in node.get_children():
		if child is Control:
			var c := child as Control
			if c.focus_mode != Control.FOCUS_NONE and c.visible:
				return c
		var found := _first_focusable(child)
		if found != null:
			return found
	return null
