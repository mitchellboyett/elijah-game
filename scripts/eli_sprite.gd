class_name EliSprite
extends Node2D
## Eli drawn as a "paper doll": a stack of sprite-sheet layers (his body, then
## each piece of gear on top) that all show the same animation frame at the
## same time. Changing his gear just swaps one layer's picture.
##
## A sprite SHEET is one PNG holding every frame of every animation in a grid:
## one row per animation, frames left to right. Every layer's sheet uses the
## same grid, so frame 2 of "shoot" is in the same spot in every file.
## The full art spec is in design/art-pipeline.md.
##
## Files:   res://art/eli/body/body.png
##          res://art/eli/<layer>/<item id>.png   (e.g. art/eli/helmet/visor_helmet.png)
## A missing sheet just hides that layer (with one warning in the Output panel).
##
## This node sits at Eli's feet: (0, 0) here is the feet line.
## player.gd creates it, tells it what Eli wears, and calls play().

## Size of one animation frame, in pixels.
const FRAME_SIZE := Vector2i(64, 80)
## The feet line, in pixels from the top of a frame (8 px above the bottom).
const FEET_FROM_TOP := 72
## Frames per row in every sheet (the longest animation has 6).
const SHEET_COLUMNS := 6

## Layers from BACK to FRONT. Reorder this list to change what's drawn on top.
## The layer name is also the folder its sheets live in.
const LAYERS := ["body", "boots", "greaves", "breastplate", "amulet", "helmet", "weapon_melee", "weapon_ranged"]

## Every animation, in sheet-row order (row 0 = idle, row 1 = step...).
##   frames: how many frames the row has (the rest of the row stays empty)
##   fps:    frames per second
##   loop:   true = keeps repeating; false = plays once, then goes back to
##           idle (or to charge, while the buster is charging)
##   hold:   true = plays once and then stays on its last frame
## tools/make_placeholder_sheets.py has a copy of this table: keep them in sync.
const ANIMATIONS := [
	{"name": "idle", "frames": 4, "fps": 6.0, "loop": true, "hold": false},
	{"name": "step", "frames": 4, "fps": 20.0, "loop": false, "hold": false},
	{"name": "shoot", "frames": 3, "fps": 15.0, "loop": false, "hold": false},
	{"name": "charge", "frames": 4, "fps": 12.0, "loop": true, "hold": false},
	{"name": "swing", "frames": 6, "fps": 30.0, "loop": false, "hold": false},
	{"name": "cast", "frames": 4, "fps": 16.0, "loop": false, "hold": false},
	{"name": "hurt", "frames": 2, "fps": 8.0, "loop": false, "hold": false},
	{"name": "defeat", "frames": 5, "fps": 8.0, "loop": false, "hold": true},
	{"name": "teleport_in", "frames": 6, "fps": 15.0, "loop": false, "hold": false},
	{"name": "teleport_out", "frames": 6, "fps": 15.0, "loop": false, "hold": true},
]

const ART_DIR := "res://art/eli/"
const ACCENT_SHADER := preload("res://art/shaders/accent.gdshader")
const SHADOW_COLOR := Color(0, 0, 0, 0.35)

## Which animation is showing, which of its frames, and for how long.
var current := "idle"
var frame_index := 0
var frame_time := 0.0
## What to go back to after a one-shot animation ends ("idle" or "charge").
## player.gd sets this every frame.
var base_anim := "idle"

var _layers: Dictionary = {}   # layer name -> its Sprite2D
var _has_body := false         # false = no body sheet: player.gd draws the old shapes
var _locked := false           # true after defeat / teleport_out: nothing else plays
var _forced := false           # true while a forced (debug preview) animation shows

## Warnings already shown, so a missing file is only reported once per session
## ("static" = shared by every EliSprite, and it survives a restart).
static var _warned: Dictionary = {}


func _init() -> void:
	# One Sprite2D per layer, added back to front (later children draw on top).
	for layer_name in LAYERS:
		var sprite := Sprite2D.new()
		sprite.name = layer_name
		# Line the frame up so its feet line sits on this node's (0, 0).
		sprite.centered = false
		sprite.offset = Vector2(-FRAME_SIZE.x / 2.0, -FEET_FROM_TOP)
		# Cut the sheet into frames: SHEET_COLUMNS across, one row per animation.
		sprite.hframes = SHEET_COLUMNS
		sprite.vframes = ANIMATIONS.size()
		sprite.visible = false   # hidden until it gets a sheet
		add_child(sprite)
		_layers[layer_name] = sprite


func _draw() -> void:
	# A soft shadow on the panel. A node draws itself before its children,
	# so this ends up under the sprite layers.
	draw_rect(Rect2(-12, -2, 24, 4), SHADOW_COLOR)


# ---------------------------------------------------------------- dressing

## True if the body sheet loaded. Without it, player.gd draws the old shapes.
func has_body() -> bool:
	return _has_body


## Shows an item's sheet on a layer. item_id "" = nothing worn there (hide it).
## The body layer's "item" is just "body" (res://art/eli/body/body.png).
func set_layer(layer_name: String, item_id: String) -> void:
	var sprite: Sprite2D = _layers.get(layer_name)
	if sprite == null:
		_warn_once("layer:" + layer_name, "EliSprite: there's no layer called '%s' (see LAYERS)" % layer_name)
		return
	var texture: Texture2D = null
	if item_id != "":
		texture = _load_sheet(ART_DIR + layer_name + "/" + item_id + ".png")
	sprite.texture = texture
	sprite.visible = texture != null
	if layer_name == "body":
		_has_body = texture != null


## Gives a gear layer its card colour. shades = [light, mid, dark] from
## CardColors.shades(); gold = true turns the whole item gold.
## Every gear layer gets the accent shader (even colourless items, which get
## grey shades) so the magenta key colours never show in the game.
func set_accent(layer_name: String, shades: Array, gold: bool) -> void:
	var sprite: Sprite2D = _layers.get(layer_name)
	if sprite == null or shades.size() < 3:
		return
	var mat := sprite.material as ShaderMaterial
	if mat == null:
		# Each layer gets its own material, so each item can have its own colour.
		mat = ShaderMaterial.new()
		mat.shader = ACCENT_SHADER
		sprite.material = mat
	mat.set_shader_parameter("accent_light", shades[0])
	mat.set_shader_parameter("accent_mid", shades[1])
	mat.set_shader_parameter("accent_dark", shades[2])
	mat.set_shader_parameter("gold_mode", gold)


# ---------------------------------------------------------------- animation

## Starts an animation by name (see ANIMATIONS).
## Asking for the looping animation that's already playing does nothing, so
## it doesn't restart every frame. force = true plays it even after defeat
## (used by the debug preview key).
func play(anim_name: String, force: bool = false) -> void:
	if _locked and not force:
		return   # defeated or teleported away: stay on that last frame
	var anim := _anim(anim_name)
	if anim.is_empty():
		_warn_once("anim:" + anim_name, "EliSprite: no animation called '%s'" % anim_name)
		return
	if anim["loop"] and anim_name == current:
		return
	current = anim_name
	frame_index = 0
	frame_time = 0.0
	# Defeat and teleport_out end the fight for Eli: lock so nothing replaces them.
	# (A forced preview doesn't lock, so you can keep testing.)
	_locked = anim["hold"] and not force
	_forced = force
	_show_frame()


func _process(delta: float) -> void:
	var anim := _anim(current)
	if anim.is_empty():
		return
	# A looping animation (idle, charge) gives way as soon as Eli's state changes.
	# (Not a forced preview: that keeps looping until something else plays.)
	if anim["loop"] and current != base_anim and not _forced:
		play(base_anim)
		return
	frame_time += delta
	var seconds_per_frame: float = 1.0 / float(anim["fps"])
	var frame_count: int = anim["frames"]
	while frame_time >= seconds_per_frame:
		frame_time -= seconds_per_frame
		frame_index += 1
		if frame_index < frame_count:
			continue
		# Reached the end of the animation.
		if anim["loop"]:
			frame_index = 0
		elif anim["hold"]:
			frame_index = frame_count - 1   # stay on the last frame
			frame_time = 0.0
			break
		else:
			play(base_anim)   # a one-shot (step, shoot...) ended: back to idle/charge
			return
	_show_frame()


## Points every layer at the current frame. Sprite2D numbers frames left to
## right, top to bottom, so frame = row * columns + column.
func _show_frame() -> void:
	var row := _anim_row(current)
	if row < 0:
		return
	for layer_name in _layers:
		var sprite: Sprite2D = _layers[layer_name]
		sprite.frame = row * SHEET_COLUMNS + frame_index


## The animation's entry in ANIMATIONS (empty if there's no such animation).
func _anim(anim_name: String) -> Dictionary:
	var row := _anim_row(anim_name)
	if row < 0:
		return {}
	return ANIMATIONS[row]


## Which sheet row an animation is on (-1 if there's no such animation).
func _anim_row(anim_name: String) -> int:
	for i in ANIMATIONS.size():
		if ANIMATIONS[i]["name"] == anim_name:
			return i
	return -1


# ---------------------------------------------------------------- loading

## Loads a sheet, or returns null (with one warning) if it's missing.
## ResourceLoader.exists() works in exported games too, where the PNGs are
## stored in Godot's imported form rather than as plain files.
static func _load_sheet(path: String) -> Texture2D:
	if not ResourceLoader.exists(path):
		_warn_once(path, "EliSprite: no sprite sheet at %s, so that layer is hidden" % path)
		return null
	var texture := load(path) as Texture2D
	if texture == null:
		_warn_once(path, "EliSprite: %s isn't an image Godot can use, so that layer is hidden" % path)
		return null
	var expected := Vector2(SHEET_COLUMNS * FRAME_SIZE.x, ANIMATIONS.size() * FRAME_SIZE.y)
	if texture.get_size() != expected:
		_warn_once(path + ":size", "EliSprite: %s is %dx%d but sheets should be %dx%d; frames will be cut in the wrong places"
			% [path, texture.get_width(), texture.get_height(), int(expected.x), int(expected.y)])
	return texture


static func _warn_once(key: String, message: String) -> void:
	if _warned.has(key):
		return
	_warned[key] = true
	push_warning(message)
