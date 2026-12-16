extends UiScreen
## Settings. Only the Controls tab works for now; the others say "coming soon".
##
## Controls: every game action with 2 keyboard keys and 1 controller button.
## Press a binding, then press the new key (or controller button):
##   Esc = cancel, Delete / Backspace = clear that key, a mouse click or
##   waiting LISTEN_SECONDS also cancels.
## Bindings are saved in user://settings.cfg (GameState.save_settings) and
## used by the battle straight away. Two actions on the same key/button get
## a "!" and a warning (allowed, just flagged).

const TABS := ["controls", "audio", "video", "gameplay"]
const TAB_NAMES := {"controls": "Controls", "audio": "Audio", "video": "Video", "gameplay": "Gameplay"}
## How long to wait for a key before giving up.
const LISTEN_SECONDS := 5.0
## Ignore input for this long after starting to listen, so the key that
## pressed the button (Enter, Space, A) isn't taken as the new binding.
const LISTEN_GRACE_MSEC := 150
const ACTION_W := 210
const BIND_W := 126

var _tab: String = "controls"
var _content: VBoxContainer
var _message: Label
var _refresh_pending := false

## While waiting for a key: {"action", "device" ("key"/"pad"), "slot"}. Empty = not waiting.
var _listening: Dictionary = {}
var _listen_started_msec: int = 0


func _ready() -> void:
	super()
	var back := UiTheme.button("< Back")
	back.position = Vector2(MARGIN, 6)
	back.pressed.connect(go_back)
	add_child(back)
	var title := UiTheme.label("SETTINGS", "HeaderLabel")
	title.position = Vector2(64, 6)
	add_child(title)

	var tab_row := HBoxContainer.new()
	tab_row.position = Vector2(160, 6)
	tab_row.add_theme_constant_override("separation", 3)
	add_child(tab_row)
	var group := ButtonGroup.new()
	for tab in TABS:
		var text: String = TAB_NAMES[tab]
		if tab != "controls":
			text += " (soon)"
		var b := UiTheme.button(text)
		b.theme_type_variation = "TabButton"
		b.toggle_mode = true
		b.button_group = group
		b.button_pressed = tab == _tab
		b.set_meta("focus_key", "tab:" + String(tab))
		b.pressed.connect(_select_tab.bind(tab))
		tab_row.add_child(b)

	_content = add_panel(Rect2(MARGIN, 30, SCREEN.x - MARGIN * 2, 294))
	_message = UiTheme.label("", "WarningLabel")
	_message.position = Vector2(MARGIN, 330)
	_message.size = Vector2(SCREEN.x - MARGIN * 2, 12)
	add_child(_message)
	_refresh()
	focus_later(find_by_key(self, "bind:move_up:key:0"))


# ---------------------------------------------------------------- building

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
	clear_children(_content)
	if _tab != "controls":
		_content.add_child(UiTheme.label("%s settings are coming soon." % TAB_NAMES[_tab], "HeaderLabel"))
		_content.add_child(UiTheme.label("Only Controls works for now.", "DimLabel"))
		_restore_focus(keep_focus)
		return

	_content.add_child(UiTheme.label("Press a binding, then the new key or button.  Esc = cancel,  Delete = clear.", "DimLabel"))
	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 4)
	_content.add_child(header)
	for column in [["Action", ACTION_W], ["Key 1", BIND_W], ["Key 2", BIND_W], ["Controller", BIND_W]]:
		var l := UiTheme.label(String(column[0]), "DimLabel")
		l.custom_minimum_size = Vector2(int(column[1]), 0)
		header.add_child(l)

	var any_conflict := false
	for action in GameState.ACTIONS:
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", 4)
		_content.add_child(row)
		var name_label := UiTheme.label(String(GameState.ACTION_NAMES[action]))
		name_label.custom_minimum_size = Vector2(ACTION_W, 0)
		row.add_child(name_label)
		for slot in GameState.KEY_SLOTS:
			var b := _binding_button(action, "key", slot)
			if b.has_meta("conflict"):
				any_conflict = true
			row.add_child(b)
		for slot in GameState.PAD_SLOTS:
			var b := _binding_button(action, "pad", slot)
			if b.has_meta("conflict"):
				any_conflict = true
			row.add_child(b)

	var bottom := HBoxContainer.new()
	bottom.add_theme_constant_override("separation", 8)
	_content.add_child(bottom)
	var reset := UiTheme.button("Reset to defaults")
	reset.set_meta("focus_key", "reset")
	reset.pressed.connect(_confirm_reset)
	bottom.add_child(reset)
	if any_conflict:
		var warn := UiTheme.label("! = that key or button is used by more than one action.", "WarningLabel")
		warn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		bottom.add_child(warn)
	_restore_focus(keep_focus)


## One binding button: shows the key/button, or "-" when empty, or the
## "press a key..." prompt while listening.
func _binding_button(action: String, device: String, slot: int) -> Button:
	var list: Array = GameState.key_binds[action] if device == "key" else GameState.pad_binds[action]
	var text := "-"
	var conflicts: Array = []
	if slot < list.size():
		var code: int = list[slot]
		text = GameState.binding_text(device, code)
		conflicts = GameState.binding_conflicts(action, device, code)
	var b := UiTheme.button(text)
	b.theme_type_variation = "CompactButton"
	b.custom_minimum_size = Vector2(BIND_W, 0)
	b.clip_text = true
	b.set_meta("focus_key", "bind:%s:%s:%d" % [action, device, slot])
	if not conflicts.is_empty():
		b.text = "! " + text
		b.add_theme_color_override("font_color", UiTheme.WARNING)
		b.tooltip_text = "Also used by: " + _action_names(conflicts)
		b.set_meta("conflict", true)
	if _is_listening_to(action, device, slot):
		b.text = "press a key..." if device == "key" else "press a button..."
		b.add_theme_color_override("font_color", UiTheme.CYAN)
	b.pressed.connect(_start_listening.bind(action, device, slot))
	return b


func _restore_focus(key: String) -> void:
	if key == "":
		return
	var again := find_by_key(self, key)
	if again != null:
		again.grab_focus()


# ---------------------------------------------------------------- listening for a new key

func _start_listening(action: String, device: String, slot: int) -> void:
	_listening = {"action": action, "device": device, "slot": slot}
	_listen_started_msec = Time.get_ticks_msec()
	_message.text = ""
	_queue_refresh()


func _stop_listening(note: String = "") -> void:
	_listening = {}
	_message.text = note
	_queue_refresh()


func _is_listening_to(action: String, device: String, slot: int) -> bool:
	return not _listening.is_empty() and _listening["action"] == action \
		and _listening["device"] == device and _listening["slot"] == slot


## _input runs BEFORE buttons and menus see a key, so while listening we can
## catch the key first and stop it from also moving focus or going back.
func _input(event: InputEvent) -> void:
	if _listening.is_empty():
		return
	# Swallow everything while listening (no menu moves, no "back").
	get_viewport().set_input_as_handled()
	if Time.get_ticks_msec() - _listen_started_msec < LISTEN_GRACE_MSEC:
		return
	var action: String = _listening["action"]
	var device: String = _listening["device"]
	var slot: int = _listening["slot"]

	if event is InputEventMouseButton and event.is_pressed():
		_stop_listening("Cancelled.")
		return

	if event is InputEventKey and event.is_pressed() and not event.is_echo():
		var key_event := event as InputEventKey
		var code: int = key_event.physical_keycode
		if code == KEY_NONE:
			code = key_event.keycode   # some keys only report a "logical" code
		if code == KEY_ESCAPE:
			_stop_listening("Cancelled.")
		elif code == KEY_DELETE or code == KEY_BACKSPACE:
			if device == "key":
				GameState.clear_binding(action, device, slot)
				_stop_listening("Cleared.")
			else:
				GameState.clear_binding(action, device, slot)
				_stop_listening("Controller button cleared.")
		elif device == "key":
			_bind(action, device, slot, code)
		return

	if event is InputEventJoypadButton and event.is_pressed():
		var pad_event := event as InputEventJoypadButton
		if device == "pad":
			_bind(action, device, slot, pad_event.button_index)
		else:
			_stop_listening("Cancelled (waiting for a keyboard key).")


func _process(_delta: float) -> void:
	if not _listening.is_empty() and Time.get_ticks_msec() - _listen_started_msec > int(LISTEN_SECONDS * 1000.0):
		_stop_listening("Timed out: nothing changed.")


func _bind(action: String, device: String, slot: int, code: int) -> void:
	var conflicts: Array = GameState.binding_conflicts(action, device, code)
	GameState.set_binding(action, device, slot, code)
	var key_name: String = GameState.binding_text(device, code)
	if conflicts.is_empty():
		_stop_listening("%s set to %s." % [GameState.ACTION_NAMES[action], key_name])
	else:
		_stop_listening("Warning: %s is also used by %s." % [key_name, _action_names(conflicts)])


func _action_names(actions: Array) -> String:
	var names: Array = []
	for a in actions:
		names.append(String(GameState.ACTION_NAMES.get(a, a)))
	return ", ".join(PackedStringArray(names))


# ---------------------------------------------------------------- other buttons

func _select_tab(tab: String) -> void:
	_tab = tab
	_stop_listening()


func _confirm_reset() -> void:
	UiModal.confirm(self, "Reset controls?", "Every action goes back to its default keys and buttons.", "Reset", _reset)


func _reset() -> void:
	GameState.reset_bindings()
	_stop_listening("Controls reset to defaults.")
