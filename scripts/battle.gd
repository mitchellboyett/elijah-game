extends Node2D
## battle.gd: runs one fight on the 8x4 board.
## It owns the board, the fighters, the card hand, hit effects and the HUD.
## Everything is drawn with simple shapes for now; art comes later.

const PlayerScript := preload("res://scripts/player.gd")
const EnemyScript := preload("res://scripts/enemy.gd")
const ShotScript := preload("res://scripts/shot.gd")

const HAND_SIZE := 3

## Keyboard and controller bindings, created when the game starts.
const KEY_BINDINGS := {
	"move_left": [KEY_LEFT, KEY_A],
	"move_right": [KEY_RIGHT, KEY_D],
	"move_up": [KEY_UP, KEY_W],
	"move_down": [KEY_DOWN, KEY_S],
	"buster": [KEY_Z, KEY_J],
	"weapon": [KEY_X, KEY_K],
	"card_1": [KEY_1, KEY_U],
	"card_2": [KEY_2, KEY_I],
	"card_3": [KEY_3, KEY_O],
	"restart": [KEY_R],
}
const PAD_BINDINGS := {
	"move_left": JOY_BUTTON_DPAD_LEFT,
	"move_right": JOY_BUTTON_DPAD_RIGHT,
	"move_up": JOY_BUTTON_DPAD_UP,
	"move_down": JOY_BUTTON_DPAD_DOWN,
	"buster": JOY_BUTTON_A,
	"weapon": JOY_BUTTON_B,
	"card_1": JOY_BUTTON_X,
	"card_2": JOY_BUTTON_Y,
	"card_3": JOY_BUTTON_RIGHT_SHOULDER,
	"restart": JOY_BUTTON_START,
}

## Panel colours for each zone.
const ZONE_COLORS := {
	Grid.Zone.PLAYER: Color(0.22, 0.42, 0.85),
	Grid.Zone.NEUTRAL: Color(0.72, 0.62, 0.25),
	Grid.Zone.ENEMY: Color(0.78, 0.28, 0.33),
}

enum Result { RUNNING, WON, LOST }

var result := Result.RUNNING
var player: PlayerScript
var enemies: Array[Fighter] = []

var deck: Array = []
var hand: Array = ["", "", ""]
var slot_cooldown: Array = [0.0, 0.0, 0.0]      # seconds until each empty slot refills
var slot_cooldown_max: Array = [1.0, 1.0, 1.0]  # that card's full cooldown, for the bar

# Short-lived visual effects. Each entry is a small Dictionary.
var warnings: Array = []        # panels about to be hit
var flashes: Array = []         # panels just hit
var beams: Array = []           # buster lines
var floating_texts: Array = []  # damage numbers etc.

var overlay: Node2D             # draws on top of the fighters


func _ready() -> void:
	_setup_input()

	overlay = Node2D.new()
	overlay.z_index = 100
	add_child(overlay)
	overlay.draw.connect(_draw_overlay)

	player = PlayerScript.new()
	add_child(player)
	player.setup(self, Vector2i(1, 1))
	player.died.connect(_on_player_died)

	var clunk: Fighter = EnemyScript.new()
	add_child(clunk)
	clunk.setup(self, Vector2i(6, 2))
	clunk.died.connect(_on_enemy_died)
	enemies.append(clunk)

	deck = Cards.STARTER_DECK.duplicate()
	deck.shuffle()
	_refill_hand()


func _process(delta: float) -> void:
	if result == Result.RUNNING:
		# Each empty slot counts down the cooldown of the card played from it.
		for i in HAND_SIZE:
			if hand[i] == "":
				slot_cooldown[i] -= delta
				if slot_cooldown[i] <= 0.0:
					_draw_card(i)
	_tick_effects(delta)
	if Input.is_action_just_pressed("restart"):
		get_tree().reload_current_scene()
	queue_redraw()
	overlay.queue_redraw()


# ---------------------------------------------------------------- queries

func is_running() -> bool:
	return result == Result.RUNNING


func get_fighters() -> Array:
	var all: Array = []
	if player != null:
		all.append(player)
	all.append_array(enemies)
	return all


## The living fighter standing on a panel, or null.
func fighter_at(cell: Vector2i) -> Fighter:
	for f in get_fighters():
		if f.hp > 0 and f.cell == cell:
			return f
	return null


# ---------------------------------------------------------------- attacks

## Instant shot down the shooter's row; hits the first opponent in the way.
func fire_hitscan(shooter: Fighter, damage: int, color: Color) -> void:
	var dir := 1 if shooter.team == Fighter.Team.PLAYER else -1
	var c := shooter.cell + Vector2i(dir, 0)
	var end_pos := Grid.cell_center(Vector2i(Grid.COLS if dir > 0 else -1, shooter.cell.y))
	while Grid.in_bounds(c):
		var f := fighter_at(c)
		if f != null and f.team != shooter.team:
			f.take_damage(damage)
			end_pos = f.position
			break
		c.x += dir
	beams.append({
		"from": shooter.position + Vector2(10 * dir, -14),
		"to": end_pos + Vector2(0, -14),
		"time": 0.08,
		"color": color,
	})


## Hits one panel right now.
func strike_tile(cell: Vector2i, damage: int, team: int, color: Color) -> void:
	if not Grid.in_bounds(cell):
		return
	flashes.append({"cell": cell, "time": 0.2, "color": color})
	var f := fighter_at(cell)
	if f != null and f.team != team:
		f.take_damage(damage)


## Marks a panel, then hits it after a delay (a telegraphed attack).
func telegraph_tile(cell: Vector2i, damage: int, team: int, delay: float, color: Color) -> void:
	if not Grid.in_bounds(cell):
		return
	warnings.append({"cell": cell, "time": delay, "damage": damage, "team": team, "color": color})


## Launches a projectile from the shooter toward the other side.
## rows: which rows it covers (empty = the shooter's row). pierce: keeps going after a hit.
func spawn_shot(shooter: Fighter, damage: int, rows: Array = [], speed: float = 140.0,
		pierce: bool = false, color: Color = Color(1, 0.5, 0.3)) -> void:
	var s = ShotScript.new()
	s.battle = self
	s.team = shooter.team
	s.damage = damage
	s.direction = -1 if shooter.team == Fighter.Team.ENEMY else 1
	s.speed = speed
	s.pierce = pierce
	s.color = color
	s.rows = rows.duplicate()
	var start_row: int = rows[0] if not rows.is_empty() else shooter.cell.y
	s.position = Grid.cell_center(Vector2i(shooter.cell.x, start_row))
	add_child(s)


func spawn_text(pos: Vector2, text: String, color: Color) -> void:
	floating_texts.append({"pos": pos, "text": text, "color": color, "time": 0.7})


# ---------------------------------------------------------------- cards

## Removes and returns the card in a slot ("" if the slot is empty).
func take_card(slot: int) -> String:
	if not is_running() or hand[slot] == "":
		return ""
	var id: String = hand[slot]
	hand[slot] = ""
	slot_cooldown[slot] = Cards.DATA[id]["cooldown"]
	slot_cooldown_max[slot] = Cards.DATA[id]["cooldown"]
	return id


func _refill_hand() -> void:
	for i in HAND_SIZE:
		if hand[i] == "":
			_draw_card(i)


## Puts the next card from the deck into a slot (reshuffles when the deck runs out).
func _draw_card(slot: int) -> void:
	if deck.is_empty():
		deck = Cards.STARTER_DECK.duplicate()
		deck.shuffle()
	hand[slot] = deck.pop_back()
	slot_cooldown[slot] = 0.0


# ---------------------------------------------------------------- win / lose

func _on_enemy_died(f: Fighter) -> void:
	enemies.erase(f)
	f.queue_free()
	if enemies.is_empty():
		result = Result.WON


func _on_player_died(_f: Fighter) -> void:
	result = Result.LOST


# ---------------------------------------------------------------- effects

func _tick_effects(delta: float) -> void:
	var due: Array = []
	for w in warnings:
		w["time"] -= delta
		if w["time"] <= 0.0:
			due.append(w)
	warnings = warnings.filter(func(w): return w["time"] > 0.0)
	for w in due:
		strike_tile(w["cell"], w["damage"], w["team"], w["color"])

	for list in [flashes, beams, floating_texts]:
		for e in list:
			e["time"] -= delta
	flashes = flashes.filter(func(e): return e["time"] > 0.0)
	beams = beams.filter(func(e): return e["time"] > 0.0)
	floating_texts = floating_texts.filter(func(e): return e["time"] > 0.0)
	for t in floating_texts:
		t["pos"] += Vector2(0, -30 * delta)


# ---------------------------------------------------------------- drawing

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var screen := get_viewport_rect().size
	draw_rect(Rect2(Vector2.ZERO, screen), Color(0.06, 0.07, 0.12))

	# Board panels.
	for x in Grid.COLS:
		for y in Grid.ROWS:
			var cell := Vector2i(x, y)
			var base: Color = ZONE_COLORS[Grid.zone_of(x)]
			var r := Grid.cell_rect(cell).grow(-2)
			draw_rect(r, base.darkened(0.45))
			draw_rect(r.grow(-3), base.darkened(0.15))
			draw_rect(r, base.lightened(0.25), false, 1.0)

	# Telegraphed panels blink before they're hit.
	for w in warnings:
		if int(w["time"] * 20.0) % 2 == 0:
			draw_rect(Grid.cell_rect(w["cell"]).grow(-2), Color(1, 0.9, 0.3, 0.6))
	for fl in flashes:
		var c: Color = fl["color"]
		c.a = fl["time"] / 0.2
		draw_rect(Grid.cell_rect(fl["cell"]).grow(-2), c)
	for b in beams:
		draw_line(b["from"], b["to"], b["color"], 2.0)

	_draw_hud(font, screen)


func _draw_hud(font: Font, screen: Vector2) -> void:
	# Eli's HP.
	draw_string(font, Vector2(12, 19), "ELI", HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color.WHITE)
	var ratio := float(player.hp) / player.max_hp
	draw_rect(Rect2(42, 10, 120, 9), Color(0.2, 0.2, 0.25))
	draw_rect(Rect2(42, 10, 120 * ratio, 9), Color(0.4, 1.0, 0.55) if ratio > 0.3 else Color(1, 0.4, 0.35))
	draw_string(font, Vector2(168, 19), "%d / %d" % [player.hp, player.max_hp], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)

	# Installed weapon, and whether Eli can attack right now.
	var weapon: Dictionary = Weapons.DATA[player.installed_weapon]
	var ready_col := Color(0.6, 1.0, 0.7) if player.attack_cooldown <= 0.0 else Color(0.55, 0.55, 0.6)
	draw_string(font, Vector2(0, 19), "Weapon: %s" % weapon["name"], HORIZONTAL_ALIGNMENT_RIGHT, 468, 10, ready_col)

	# Card hand.
	for i in HAND_SIZE:
		var box := Rect2(12 + i * 154, 28, 148, 40)
		draw_rect(box, Color(0.12, 0.13, 0.2))
		var id: String = hand[i]
		if id == "":
			# Recharging: show time left and a bar that fills up.
			draw_rect(box, Color(0.35, 0.35, 0.4), false, 1.0)
			draw_string(font, box.position + Vector2(6, 16), "[%d]  recharging  %.1fs" % [i + 1, maxf(slot_cooldown[i], 0.0)], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color(0.55, 0.55, 0.6))
			var fill: float = 1.0 - slot_cooldown[i] / slot_cooldown_max[i]
			draw_rect(Rect2(box.position + Vector2(6, 26), Vector2(136, 5)), Color(0.2, 0.2, 0.25))
			draw_rect(Rect2(box.position + Vector2(6, 26), Vector2(136 * clampf(fill, 0.0, 1.0), 5)), Color(0.5, 0.8, 1.0))
		else:
			var card: Dictionary = Cards.DATA[id]
			draw_rect(box, card["color"], false, 1.5)
			draw_string(font, box.position + Vector2(6, 16), "[%d]  %s" % [i + 1, card["name"]], HORIZONTAL_ALIGNMENT_LEFT, -1, 10, Color.WHITE)
			draw_string(font, box.position + Vector2(0, 16), "CD %ds" % int(card["cooldown"]), HORIZONTAL_ALIGNMENT_RIGHT, 142, 8, Color(0.6, 0.65, 0.75))
			draw_string(font, box.position + Vector2(6, 31), card["short"], HORIZONTAL_ALIGNMENT_LEFT, 136, 8, card["color"])

	draw_string(font, Vector2(12, 86), "After you play a card, its slot recharges for that card's cooldown (CD).", HORIZONTAL_ALIGNMENT_LEFT, -1, 8, Color(0.6, 0.65, 0.75))

	# Controls.
	draw_string(font, Vector2(0, screen.y - 10), "Arrows/WASD move   Z buster (hold to charge)   X longsword   1 2 3 cards   R restart", HORIZONTAL_ALIGNMENT_CENTER, screen.x, 8, Color(0.6, 0.65, 0.75))


## Drawn above the fighters: damage numbers and the result banner.
func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var screen := get_viewport_rect().size
	for t in floating_texts:
		var c: Color = t["color"]
		c.a = clampf(t["time"] / 0.3, 0.0, 1.0)
		overlay.draw_string(font, t["pos"] - Vector2(20, 0), t["text"], HORIZONTAL_ALIGNMENT_CENTER, 40, 11, c)
	if result != Result.RUNNING:
		overlay.draw_rect(Rect2(0, 150, screen.x, 52), Color(0, 0, 0, 0.7))
		var title := "VICTORY" if result == Result.WON else "ELI WAS DOWNED"
		overlay.draw_string(font, Vector2(0, 178), title, HORIZONTAL_ALIGNMENT_CENTER, screen.x, 18, Color.WHITE)
		overlay.draw_string(font, Vector2(0, 195), "Press R to restart", HORIZONTAL_ALIGNMENT_CENTER, screen.x, 9, Color(0.7, 0.75, 0.85))


# ---------------------------------------------------------------- input

func _setup_input() -> void:
	for action in KEY_BINDINGS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key in KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
		var pad := InputEventJoypadButton.new()
		pad.button_index = PAD_BINDINGS[action]
		InputMap.action_add_event(action, pad)
