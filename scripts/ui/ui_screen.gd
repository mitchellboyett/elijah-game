class_name UiScreen
extends Control
## Shared code for every menu screen (main menu, loadout, deck edit,
## collection, settings). Each screen's script starts with
##     extends UiScreen
## and calls super() at the top of its own _ready().
##
## What this gives every screen:
##   - the shared look (UiTheme) and the navy background
##   - Esc / controller B = back (each screen says where "back" goes in go_back())
##   - toast(): a short message at the bottom of the screen
##   - go_to(): switch to another screen
##
## The screens build their buttons and panels in code, so each .tscn file in
## scenes/ui/ is just one Control node with the screen's script on it.

const MAIN_MENU := "res://scenes/ui/main_menu.tscn"
const LOADOUT := "res://scenes/ui/loadout.tscn"
const DECK_EDIT := "res://scenes/ui/deck_edit.tscn"
const COLLECTION := "res://scenes/ui/collection.tscn"
const SETTINGS := "res://scenes/ui/settings.tscn"

## The game's size (project.godot). Layout numbers in the screens are in these pixels.
const SCREEN := Vector2(640, 360)
## Space between the screen edge and the panels.
const MARGIN := 8

var _toast_label: Label = null
var _toast_tween: Tween = null


func _ready() -> void:
	theme = UiTheme.get_theme()
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var bg := ColorRect.new()
	bg.color = UiTheme.BG
	bg.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)
	move_child(bg, 0)   # first child = drawn behind everything else


## Esc on a keyboard and B on a controller are both "ui_cancel" in Godot.
func _unhandled_input(event: InputEvent) -> void:
	if event.is_action_pressed("ui_cancel") and not has_modal():
		get_viewport().set_input_as_handled()
		go_back()


## Where Esc / B goes. Screens replace this.
func go_back() -> void:
	go_to(MAIN_MENU)


func go_to(scene_path: String) -> void:
	var err := get_tree().change_scene_to_file(scene_path)
	if err != OK:
		push_error("UiScreen: can't open %s (error %d)" % [scene_path, err])


## True while a pop-up (UiModal) is open on this screen.
func has_modal() -> bool:
	for child in get_children():
		if child is UiModal:
			return true
	return false


## Puts keyboard/controller focus on a control once this frame's layout is done.
func focus_later(control: Control) -> void:
	if control != null:
		control.call_deferred("grab_focus")


## A short message near the bottom of the screen that fades out by itself.
func toast(text: String) -> void:
	if _toast_label == null:
		_toast_label = UiTheme.label("", "")
		_toast_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		_toast_label.add_theme_color_override("font_color", UiTheme.GOLD)
		_toast_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
		_toast_label.position = Vector2(0, SCREEN.y - 64)
		_toast_label.size = Vector2(SCREEN.x, 14)
		add_child(_toast_label)
	# Keep the toast on top of anything added since.
	move_child(_toast_label, get_child_count() - 1)
	_toast_label.text = text
	_toast_label.modulate.a = 1.0
	if _toast_tween != null:
		_toast_tween.kill()
	_toast_tween = create_tween()
	_toast_tween.tween_interval(1.6)
	_toast_tween.tween_property(_toast_label, "modulate:a", 0.0, 0.5)


## A panel placed at an exact spot (x, y, width, height in 640x360 pixels),
## with a VBox inside for its contents. Returns the VBox.
func add_panel(rect: Rect2) -> VBoxContainer:
	var panel := PanelContainer.new()
	panel.position = rect.position
	panel.size = rect.size
	panel.custom_minimum_size = rect.size
	add_child(panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 3)
	panel.add_child(vbox)
	return vbox


## Frees every child of a container right away (used before rebuilding a list).
## remove_child first so the container's layout updates this frame.
static func clear_children(node: Node) -> void:
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()


## Finds the Button (or other control) inside `root` whose "focus_key" meta
## matches, so focus can be put back after a list is rebuilt.
static func find_by_key(root: Node, key: String) -> Control:
	for child in root.get_children():
		if child is Control and child.has_meta("focus_key") and String(child.get_meta("focus_key")) == key:
			return child as Control
		var found := find_by_key(child, key)
		if found != null:
			return found
	return null


## After a rebuild: puts focus back on the control with this key, or, if it
## was removed, on the first key in `fallbacks` that exists. Without this a
## controller player could be left with nothing selected.
func restore_focus(key: String, fallbacks: Array = []) -> void:
	if key == "" or not is_inside_tree():
		return
	for k in [key] + fallbacks:
		var c := find_by_key(self, String(k))
		if c != null:
			c.grab_focus()
			return


## The focused control's "focus_key" meta ("" if none).
func focused_key() -> String:
	# Not in the scene (e.g. the player just left this screen): nothing has focus.
	if not is_inside_tree():
		return ""
	var focused := get_viewport().gui_get_focus_owner()
	if focused != null and focused.has_meta("focus_key"):
		return String(focused.get_meta("focus_key"))
	return ""
