extends Node2D
## battle.gd: runs one fight on the 8x4 board.
## It owns the board (who owns each panel, cracked/broken panels, terrain),
## the fighters, the Skill hand, hit effects and the HUD.
## What Skills and weapons DO is decided by effect_runner.gd, using data loaded
## from design/content/*.csv (see content.gd). This file only provides the
## board-level tools the runner calls (push a fighter, crack a panel...).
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
	"skill_1": [KEY_1, KEY_U],
	"skill_2": [KEY_2, KEY_I],
	"skill_3": [KEY_3, KEY_O],
	"restart": [KEY_R],
}
const PAD_BINDINGS := {
	"move_left": JOY_BUTTON_DPAD_LEFT,
	"move_right": JOY_BUTTON_DPAD_RIGHT,
	"move_up": JOY_BUTTON_DPAD_UP,
	"move_down": JOY_BUTTON_DPAD_DOWN,
	"buster": JOY_BUTTON_A,
	"weapon": JOY_BUTTON_B,
	"skill_1": JOY_BUTTON_X,
	"skill_2": JOY_BUTTON_Y,
	"skill_3": JOY_BUTTON_RIGHT_SHOULDER,
	"restart": JOY_BUTTON_START,
}

## Panel colours for each zone.
const ZONE_COLORS := {
	Grid.Zone.PLAYER: Color(0.22, 0.42, 0.85),
	Grid.Zone.NEUTRAL: Color(0.72, 0.62, 0.25),
	Grid.Zone.ENEMY: Color(0.78, 0.28, 0.33),
}

# ---- Panel and terrain numbers (placeholders; tweak freely) ----
## A cracked panel breaks when someone steps off it; it repairs after this long.
const CRACK_BREAK_TIME := 15.0
## break(panels) with no duration: panels repair after this long.
const DEFAULT_BREAK_TIME := 15.0
## Terrain affects whoever stands on it once per this many seconds.
const TERRAIN_TICK := 1.0
## Poison panel: one Poison stack per tick (numbers from effect-system.md).
const POISON_PANEL_STATUS := {"damage": 2, "tick": 1.0, "time": 3.0, "max_stacks": 3}
## Lava panel: Burn while standing on it (placeholder numbers).
const LAVA_BURN := {"damage": 2, "tick": 0.5, "time": 1.5}
## Charged panel: lose this much HP per tick (faster weapons: see player.gd).
const CHARGED_HP_LOSS := 1
const TERRAIN_COLORS := {
	"poison": Color(0.55, 0.95, 0.3, 0.45),
	"lava": Color(1.0, 0.35, 0.1, 0.5),
	"ice": Color(0.75, 0.95, 1.0, 0.5),
	"charged": Color(1.0, 0.95, 0.3, 0.45),
}
## Overdrive (Redline): Skills played during it get this much of their cooldown.
const OVERDRIVE_COOLDOWN_MULT := 0.5

enum Result { RUNNING, WON, LOST }

var result := Result.RUNNING
var player: PlayerScript
var enemies: Array[Fighter] = []
var runner: EffectRunner   # runs Skill and weapon effects

# ---- The Skill hand ----
var deck: Array = []
var hand: Array = ["", "", ""]
var slot_cooldown: Array = [0.0, 0.0, 0.0]      # seconds until each empty slot refills
var slot_cooldown_max: Array = [1.0, 1.0, 1.0]  # that Skill's full cooldown, for the bar
var slot_charges: Array = [1, 1, 1]             # plays left before the slot recharges (charges block)
var slot_boost: Array = [1.0, 1.0, 1.0]         # refill speed multiplier (Overclock)
var slot_boost_time: Array = [0.0, 0.0, 0.0]    # seconds the boost lasts
var played_skills: Array = []                   # ids, oldest first (for copy_last_skill)
var overdrive_time := 0.0                       # > 0 while Overdrive is on (Redline)

# Short-lived visual effects. Each entry is a small Dictionary.
var warnings: Array = []        # panels about to be hit (they blink)
var flashes: Array = []         # panels just hit
var beams: Array = []           # hitscan lines
var fields: Array = []          # lingering damage fields (Ember Trail)
var floating_texts: Array = []  # damage numbers etc.

var overlay: Node2D             # draws on top of the fighters

# ---- The board ----
# Who owns each column right now (Grid.Zone). Starts as the normal layout;
# Area Steal changes it for a while.
var column_owner: Array = []
var steals: Array = []          # active column steals: {col, original, time, duration}
var claims: Dictionary = {}     # single claimed panels (steal_panels): Vector2i -> {time, duration}
var panel_state: Dictionary = {}   # Vector2i -> {state = "cracked" or "broken", time}
var terrain: Dictionary = {}    # Vector2i -> {type = "poison"/"lava"/"ice"/"charged", time}
var terrain_timer := TERRAIN_TICK


func _ready() -> void:
	_setup_input()
	Content.load_all()
	for c in Grid.COLS:
		column_owner.append(Grid.zone_of(c))

	runner = EffectRunner.new()
	runner.battle = self
	add_child(runner)

	# Y-sort: fighters (and shots) lower on the screen are drawn in front of
	# those higher up. Eli is about two panels tall, so without this someone in
	# the row behind could be drawn over his head.
	# The Battle node itself takes part in the sort at y = 0 (the top of the
	# screen), so its own drawing (board, HUD) stays under everything else.
	# That holds as long as fighters and shots stay at y > 0 (they do: the board starts at y 124).
	y_sort_enabled = true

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

	deck = Skills.build_test_deck()
	deck.shuffle()
	_refill_hand()


func _process(delta: float) -> void:
	if result == Result.RUNNING:
		_tick_hand(delta)
		_tick_steals(delta)
		_tick_board(delta)
	_tick_effects(delta)
	if Input.is_action_just_pressed("restart"):
		get_tree().reload_current_scene()
	queue_redraw()
	overlay.queue_redraw()


# ---------------------------------------------------------------- queries

func is_running() -> bool:
	return result == Result.RUNNING


## True once every enemy is beaten (Eli then teleports out).
func is_won() -> bool:
	return result == Result.WON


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


## Who owns this panel right now. A claimed panel is neutral; otherwise it
## belongs to whoever owns its column.
func zone_at(cell: Vector2i) -> int:
	if claims.has(cell):
		return Grid.Zone.NEUTRAL
	return column_owner[cell.x]


## May this fighter stand on this panel right now?
func can_stand_on(f: Fighter, cell: Vector2i) -> bool:
	if not Grid.in_bounds(cell) or is_broken(cell):
		return false
	var zone := zone_at(cell)
	if zone == Grid.Zone.NEUTRAL:
		return f.can_use_neutral
	if f.team == Fighter.Team.PLAYER:
		return zone == Grid.Zone.PLAYER
	return zone == Grid.Zone.ENEMY


func is_broken(cell: Vector2i) -> bool:
	return panel_state.has(cell) and panel_state[cell]["state"] == "broken"


func is_cracked(cell: Vector2i) -> bool:
	return panel_state.has(cell) and panel_state[cell]["state"] == "cracked"


## The panel type on a panel ("" = normal).
func terrain_at(cell: Vector2i) -> String:
	if terrain.has(cell):
		return terrain[cell]["type"]
	return ""


# ---------------------------------------------------------------- area steal / claims

## Eli takes ground for `duration` seconds (steal_columns):
##   1. DENY: if an enemy on the board can use the neutral columns, those
##      columns become Eli's, so the enemy is shut out of them.
##   2. CLAIM: otherwise, the enemy's front column becomes NEUTRAL ground
##      (Mitch's rule: claiming grows the neutral zone into the enemy's side;
##      it never hands enemy panels straight to Eli). The enemy always keeps
##      at least one column of its own.
## Returns false if there was nothing to take.
func steal_area(duration: float) -> bool:
	var targets: Array = []
	var enemy_uses_neutral := enemies.any(func(e): return e.can_use_neutral)
	if enemy_uses_neutral:
		for c in Grid.COLS:
			if column_owner[c] == Grid.Zone.NEUTRAL:
				targets.append(c)
	if targets.is_empty():
		var enemy_cols: Array = []
		for c in Grid.COLS:
			if column_owner[c] == Grid.Zone.ENEMY:
				enemy_cols.append(c)
		if enemy_cols.size() > 1:
			targets.append(enemy_cols.min())
	if targets.is_empty():
		return false
	for c in targets:
		# Remember who owned the column BEFORE any steal. If this column is
		# already stolen, keep that steal's "original" and replace it, so when
		# this one ends the column goes back to its real owner (otherwise two
		# overlapping steals could leave a column changed forever).
		var original = column_owner[c]
		for old in steals:
			if old["col"] == c:
				original = old["original"]
		steals = steals.filter(func(entry): return entry["col"] != c)
		steals.append({"col": c, "original": original, "time": duration, "duration": duration})
		# Deny: neutral -> Eli's. Claim: enemy -> neutral.
		if column_owner[c] == Grid.Zone.NEUTRAL:
			column_owner[c] = Grid.Zone.PLAYER
		else:
			column_owner[c] = Grid.Zone.NEUTRAL
		for y in Grid.ROWS:
			flash_cell(Vector2i(c, y), Color(0.45, 0.7, 1.0))
	_evict_all()
	return true


## steal_panels: one enemy panel becomes NEUTRAL for `duration` seconds
## (same claiming rule as above, for a single panel). Returns false if the
## panel isn't the enemy's right now.
func claim_panel(cell: Vector2i, duration: float) -> bool:
	if not Grid.in_bounds(cell) or zone_at(cell) != Grid.Zone.ENEMY:
		return false
	claims[cell] = {"time": duration, "duration": duration}
	flash_cell(cell, Color(0.45, 0.7, 1.0))
	_evict_all()
	return true


func _tick_steals(delta: float) -> void:
	var expired := false
	for st in steals:
		st["time"] -= delta
		if st["time"] <= 0.0:
			column_owner[st["col"]] = st["original"]
			expired = true
	if expired:
		steals = steals.filter(func(st): return st["time"] > 0.0)
	for cell in claims.keys():
		claims[cell]["time"] -= delta
		if claims[cell]["time"] <= 0.0:
			claims.erase(cell)
			expired = true
	if expired:
		_evict_all()


## Anyone standing where they're no longer allowed gets pushed to the
## nearest panel they can use (sideways moves count double, so it prefers
## staying in the same row).
func _evict_all() -> void:
	for f in get_fighters():
		if f.hp <= 0 or can_stand_on(f, f.cell):
			continue
		var best := Vector2i(-1, -1)
		var best_dist := 9999
		for x in Grid.COLS:
			for y in Grid.ROWS:
				var c := Vector2i(x, y)
				if f.can_move_to(c):
					var d: int = absi(x - f.cell.x) * 2 + absi(y - f.cell.y)
					if d < best_dist:
						best_dist = d
						best = c
		if best.x >= 0:
			f.move_to(best)


# ---------------------------------------------------------------- panels and terrain

## crack: the panel breaks when someone steps off it.
func crack_panel(cell: Vector2i) -> void:
	if not Grid.in_bounds(cell) or is_broken(cell):
		return
	panel_state[cell] = {"state": "cracked", "time": INF}
	flash_cell(cell, Color(0.9, 0.85, 0.7))


## break: the panel becomes a hole nobody can stand on, for `duration` seconds
## (0 = DEFAULT_BREAK_TIME). If someone is standing on it, it only cracks,
## so nobody falls through the floor.
func break_panel(cell: Vector2i, duration: float) -> void:
	if not Grid.in_bounds(cell):
		return
	if fighter_at(cell) != null:
		crack_panel(cell)
		return
	var seconds := duration if duration > 0.0 else DEFAULT_BREAK_TIME
	panel_state[cell] = {"state": "broken", "time": seconds}
	terrain.erase(cell)
	flash_cell(cell, Color(0.2, 0.2, 0.25))


## Called by Fighter.move_to after someone leaves a panel.
func on_fighter_left(cell: Vector2i) -> void:
	if is_cracked(cell):
		break_panel(cell, CRACK_BREAK_TIME)


## terrain: turns a panel into poison/lava/ice/charged ground for `duration` seconds.
func set_terrain(cell: Vector2i, type: String, duration: float) -> void:
	if not Grid.in_bounds(cell) or is_broken(cell):
		return
	terrain[cell] = {"type": type, "time": duration}


func _tick_board(delta: float) -> void:
	for cell in panel_state.keys():
		panel_state[cell]["time"] -= delta
		if panel_state[cell]["time"] <= 0.0:
			panel_state.erase(cell)   # repaired
	for cell in terrain.keys():
		terrain[cell]["time"] -= delta
		if terrain[cell]["time"] <= 0.0:
			terrain.erase(cell)
	# Once per tick, terrain affects whoever stands on it.
	terrain_timer -= delta
	if terrain_timer > 0.0:
		return
	terrain_timer += TERRAIN_TICK
	for f in get_fighters():
		if f.hp <= 0:
			continue
		match terrain_at(f.cell):
			"poison":
				f.add_status("poison", POISON_PANEL_STATUS)
			"lava":
				f.add_status("burn", LAVA_BURN)
			"charged":
				f.lose_hp(CHARGED_HP_LOSS, Color(1, 0.95, 0.3))


## Knockback (dx away from the attacker) and pull (dx toward it), one panel at a
## time along the target's own row. Stops at anything it can't enter: the board
## edge, another fighter, a broken panel, or a column the target may not stand
## on. Knockback with slam_damage deals that damage if it's stopped early.
func push_fighter(f: Fighter, dx: int, slam_damage: int, source) -> void:
	if f == null or f.hp <= 0:
		return
	if f.has_status("unstoppable"):
		spawn_text(f.position + Vector2(0, -48), "immune", Color(1, 0.85, 0.4))
		return
	var dir := signi(dx)
	for i in absi(dx):
		var next := f.cell + Vector2i(dir, 0)
		if not f.can_move_to(next):
			if slam_damage > 0:
				deal_hit(f, slam_damage, source)
			return
		f.move_to(next)


# ---------------------------------------------------------------- attacks

## Every direct hit goes through here, so the attacker's loadout (e.g. the Fire
## Module) applies no matter which attack landed.
func deal_hit(target: Fighter, damage: int, source = null, kind: String = "", ignore_shield: bool = false) -> void:
	if target == null or target.hp <= 0:
		return
	target.take_damage(damage, kind, ignore_shield)
	if is_instance_valid(source) and source.has_method("on_dealt_hit") and target.hp > 0:
		source.on_dealt_hit(target)


## Launches a projectile from the shooter toward the other side.
## rows: which rows it covers (empty = the shooter's row). pierce: keeps going after a hit.
## on_hit: optional; called with each fighter it touches instead of dealing `damage`.
func spawn_shot(shooter: Fighter, damage: int, rows: Array = [], speed: float = 140.0,
		pierce: bool = false, color: Color = Color(1, 0.5, 0.3), on_hit: Callable = Callable()) -> void:
	var s = ShotScript.new()
	s.battle = self
	s.team = shooter.team
	s.source = shooter
	s.damage = damage
	s.direction = -1 if shooter.team == Fighter.Team.ENEMY else 1
	s.speed = speed
	s.pierce = pierce
	s.color = color
	s.rows = rows.duplicate()
	s.on_hit = on_hit
	s.misses = shooter.is_blind()   # Blind: ranged shots miss
	var start_row: int = rows[0] if not rows.is_empty() else shooter.cell.y
	s.position = Grid.cell_center(Vector2i(shooter.cell.x, start_row))
	add_child(s)


func spawn_text(pos: Vector2, text: String, color: Color) -> void:
	floating_texts.append({"pos": pos, "text": text, "color": color, "time": 0.7})


## Visual helpers used by the effect runner.
func flash_cell(cell: Vector2i, color: Color) -> void:
	if Grid.in_bounds(cell):
		flashes.append({"cell": cell, "time": 0.2, "color": color})


## Makes a panel blink for `time` seconds (a telegraph before a delayed hit).
func warn_cell(cell: Vector2i, time: float) -> void:
	if Grid.in_bounds(cell) and time > 0.0:
		warnings.append({"cell": cell, "time": time})


func add_beam(from: Vector2, to: Vector2, color: Color) -> void:
	beams.append({"from": from, "to": to, "time": 0.08, "color": color})


func add_field(cells: Array, duration: float, color: Color) -> void:
	fields.append({"cells": cells.duplicate(), "time": duration, "color": color})


# ---------------------------------------------------------------- Skills (the hand of 3)

## Called when Eli presses a Skill button. Returns the Skill id played, or "".
## The slot starts recharging, unless the Skill still has charges left.
func take_skill(slot: int) -> String:
	if not is_running() or hand[slot] == "":
		return ""
	var id: String = hand[slot]
	var skill := Skills.get_skill(id)
	played_skills.append(id)
	# charges(n): the Skill stays in the slot until its last charge is used.
	slot_charges[slot] -= 1
	if slot_charges[slot] > 0:
		return id
	var cooldown: float = skill.get("cooldown", 5.0)
	if overdrive_time > 0.0:
		cooldown *= OVERDRIVE_COOLDOWN_MULT
	hand[slot] = ""
	slot_cooldown[slot] = cooldown
	slot_cooldown_max[slot] = cooldown
	slot_boost[slot] = 1.0
	slot_boost_time[slot] = 0.0
	return id


func _tick_hand(delta: float) -> void:
	overdrive_time = maxf(overdrive_time - delta, 0.0)
	# Each empty slot counts down the cooldown of the Skill played from it.
	for i in HAND_SIZE:
		if hand[i] != "":
			continue
		var speed: float = 1.0
		if slot_boost_time[i] > 0.0:
			slot_boost_time[i] -= delta
			speed = slot_boost[i]
		slot_cooldown[i] -= delta * speed
		if slot_cooldown[i] <= 0.0:
			_draw_skill(i)


func _refill_hand() -> void:
	for i in HAND_SIZE:
		if hand[i] == "":
			_draw_skill(i)


## Puts the next Skill from the deck into a slot (reshuffles when the deck runs out).
func _draw_skill(slot: int) -> void:
	if deck.is_empty():
		deck = Skills.build_test_deck()
		deck.shuffle()
	if deck.is_empty():
		return   # no playable Skills at all (see the warnings in the Output panel)
	hand[slot] = deck.pop_back()
	slot_cooldown[slot] = 0.0
	slot_charges[slot] = int(Skills.get_skill(hand[slot]).get("charges", 1))


## redraw(n): swap up to n other Skills in the hand for new ones.
## The old Skills go to the bottom of the deck.
func redraw_hand(count: int) -> void:
	var replaced := 0
	for i in HAND_SIZE:
		if replaced >= count:
			return
		if hand[i] == "":
			continue
		var old: String = hand[i]
		_draw_skill(i)
		deck.push_front(old)
		replaced += 1


## overdrive(s): Skills played in the next s seconds get shorter cooldowns.
func start_overdrive(seconds: float) -> void:
	overdrive_time = maxf(overdrive_time, seconds)


## buff(skill_refill_rate, mult, s, already_recharging): slots that are already
## recharging refill `mult` times faster for `seconds`. The slot the buff Skill
## was played from doesn't count (it wasn't recharging yet).
func boost_recharging_slots(mult: float, seconds: float, played_slot: int) -> void:
	for i in HAND_SIZE:
		if i != played_slot and hand[i] == "":
			slot_boost[i] = mult
			slot_boost_time[i] = seconds


## copy_last_skill: the most recent Skill played with this rarity ("" = any),
## skipping Skills that copy Skills themselves. Empty Dictionary = none.
func find_recent_skill(rarity: String) -> Dictionary:
	for k in range(played_skills.size() - 1, -1, -1):
		var skill := Skills.get_skill(played_skills[k])
		if skill.is_empty() or skill.get("copies_skills", false):
			continue
		if rarity == "" or String(skill.get("rarity", "")).to_lower() == rarity:
			return skill
	return {}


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
	for list in [warnings, flashes, beams, fields, floating_texts]:
		for e in list:
			e["time"] -= delta
	warnings = warnings.filter(func(e): return e["time"] > 0.0)
	flashes = flashes.filter(func(e): return e["time"] > 0.0)
	beams = beams.filter(func(e): return e["time"] > 0.0)
	fields = fields.filter(func(e): return e["time"] > 0.0)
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
			_draw_panel(Vector2i(x, y))

	# Stolen columns: a bar under the board shows how long the steal lasts.
	var bar_y: float = Grid.ORIGIN.y + Grid.ROWS * Grid.TILE.y + 3
	for st in steals:
		var x0: float = Grid.ORIGIN.x + st["col"] * Grid.TILE.x + 4
		var w: float = Grid.TILE.x - 8
		draw_rect(Rect2(x0, bar_y, w, 3), Color(0.2, 0.2, 0.25))
		draw_rect(Rect2(x0, bar_y, w * st["time"] / st["duration"], 3), Color(0.45, 0.7, 1.0))

	# Lingering fields glow faintly.
	for fl in fields:
		var fc: Color = fl["color"]
		fc.a = 0.25
		for cell in fl["cells"]:
			draw_rect(Grid.cell_rect(cell).grow(-4), fc)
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


func _draw_panel(cell: Vector2i) -> void:
	var r := Grid.cell_rect(cell).grow(-2)
	if is_broken(cell):
		# A hole: dark, with a faint rim.
		draw_rect(r, Color(0.02, 0.02, 0.04))
		draw_rect(r, Color(0.25, 0.25, 0.3), false, 1.0)
		return
	var base: Color = ZONE_COLORS[zone_at(cell)]
	draw_rect(r, base.darkened(0.45))
	draw_rect(r.grow(-3), base.darkened(0.15))
	draw_rect(r, base.lightened(0.25), false, 1.0)
	if terrain.has(cell):
		draw_rect(r.grow(-3), TERRAIN_COLORS.get(terrain_at(cell), Color(1, 1, 1, 0.3)))
	if is_cracked(cell):
		var a := r.position + Vector2(6, 4)
		draw_line(a, a + Vector2(14, 10), Color(0.1, 0.1, 0.1), 1.0)
		draw_line(a + Vector2(14, 10), a + Vector2(30, 6), Color(0.1, 0.1, 0.1), 1.0)
		draw_line(a + Vector2(14, 10), a + Vector2(18, 20), Color(0.1, 0.1, 0.1), 1.0)
	# Claimed panel: a small timer bar along its bottom edge.
	if claims.has(cell):
		var cl: Dictionary = claims[cell]
		var bar := Rect2(r.position + Vector2(3, r.size.y - 4), Vector2(r.size.x - 6, 2))
		draw_rect(bar, Color(0.2, 0.2, 0.25))
		bar.size.x *= clampf(cl["time"] / cl["duration"], 0.0, 1.0)
		draw_rect(bar, Color(0.45, 0.7, 1.0))


## All positions and font sizes come from the "screen layout" constants in grid.gd.
func _draw_hud(font: Font, screen: Vector2) -> void:
	var m := Grid.HUD_MARGIN
	# Eli's HP.
	var bar := Grid.HP_BAR
	draw_string(font, Vector2(m, bar.end.y), "ELI", HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_LARGE, Color.WHITE)
	var ratio := float(player.hp) / player.max_hp
	draw_rect(bar, Color(0.2, 0.2, 0.25))
	draw_rect(Rect2(bar.position, Vector2(bar.size.x * ratio, bar.size.y)), Color(0.4, 1.0, 0.55) if ratio > 0.3 else Color(1, 0.4, 0.35))
	var hp_text := "%d / %d" % [player.hp, player.max_hp]
	if player.shield_hp > 0:
		hp_text += "  +%d shield" % player.shield_hp
	draw_string(font, Vector2(bar.end.x + 8, bar.end.y), hp_text, HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_NORMAL, Color.WHITE)

	# Weapons and module, and whether Eli can attack right now (top right).
	var ready_col := Color(0.6, 1.0, 0.7) if player.attack_cooldown <= 0.0 else Color(0.55, 0.55, 0.6)
	var mod_name: String = Modules.DATA[player.module]["name"] if player.module != "" else "no module"
	var gear := "%s + %s + %s" % [Weapons.get_weapon(player.ranged_weapon).get("name", "?"),
		Weapons.get_weapon(player.melee_weapon).get("name", "?"), mod_name]
	draw_string(font, Vector2(0, bar.end.y), gear, HORIZONTAL_ALIGNMENT_RIGHT, screen.x - m, Grid.FONT_NORMAL, ready_col)

	# Armor worn, with each piece's bonus (under the HP bar).
	var y := Grid.ARMOR_TEXT_Y
	for id in player.armor:
		var piece: Dictionary = Armor.DATA[id]
		draw_string(font, Vector2(m, y), "%s: %s" % [piece["name"], piece["text"]], HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))
		y += Grid.ARMOR_LINE_GAP

	# Skill hand (under the board).
	var pad := 6.0   # inner margin of a Skill box
	for i in HAND_SIZE:
		var box := Rect2(Grid.HAND_POS + Vector2(i * (Grid.HAND_BOX.x + Grid.HAND_GAP), 0), Grid.HAND_BOX)
		var inner_w: float = box.size.x - pad * 2.0
		draw_rect(box, Color(0.12, 0.13, 0.2))
		var id: String = hand[i]
		if id == "":
			# Recharging: show time left and a bar that fills up.
			draw_rect(box, Color(0.35, 0.35, 0.4), false, 1.0)
			draw_string(font, box.position + Vector2(pad, 17), "[%d]  recharging  %.1fs" % [i + 1, maxf(slot_cooldown[i], 0.0)], HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_NORMAL, Color(0.55, 0.55, 0.6))
			var fill: float = 1.0 - slot_cooldown[i] / maxf(slot_cooldown_max[i], 0.01)
			draw_rect(Rect2(box.position + Vector2(pad, 28), Vector2(inner_w, 6)), Color(0.2, 0.2, 0.25))
			draw_rect(Rect2(box.position + Vector2(pad, 28), Vector2(inner_w * clampf(fill, 0.0, 1.0), 6)), Color(0.5, 0.8, 1.0))
		else:
			var skill := Skills.get_skill(id)
			var color: Color = skill.get("color", Color.WHITE)
			draw_rect(box, color, false, 1.5)
			var title := "[%d]  %s" % [i + 1, skill.get("name", id)]
			if slot_charges[i] > 1:
				title += "  x%d" % slot_charges[i]
			draw_string(font, box.position + Vector2(pad, 17), title, HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_NORMAL, Color.WHITE)
			draw_string(font, box.position + Vector2(0, 17), "CD %ds" % int(skill.get("cooldown", 0.0)), HORIZONTAL_ALIGNMENT_RIGHT, box.size.x - pad, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))
			draw_string(font, box.position + Vector2(pad, 35), _shorten(skill.get("text", ""), 40), HORIZONTAL_ALIGNMENT_LEFT, inner_w, Grid.FONT_SMALL, color)
	if overdrive_time > 0.0:
		draw_string(font, Vector2(m, Grid.OVERDRIVE_TEXT_Y), "OVERDRIVE %.1fs" % overdrive_time, HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_SMALL, Color(1, 0.5, 0.3))

	# Controls.
	draw_string(font, Vector2(0, Grid.CONTROLS_TEXT_Y), "Arrows/WASD move   Z ranged (hold to charge)   X melee   1 2 3 Skills   R restart", HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))


## Cuts long text so it fits in a Skill box.
func _shorten(text: String, max_chars: int) -> String:
	if text.length() <= max_chars:
		return text
	return text.substr(0, max_chars - 3) + "..."


## Drawn above the fighters: damage numbers and the result banner.
func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var screen := get_viewport_rect().size
	for t in floating_texts:
		var c: Color = t["color"]
		c.a = clampf(t["time"] / 0.3, 0.0, 1.0)
		overlay.draw_string(font, t["pos"] - Vector2(30, 0), t["text"], HORIZONTAL_ALIGNMENT_CENTER, 60, Grid.FONT_NORMAL, c)
	if result != Result.RUNNING:
		var band := Grid.RESULT_BANNER
		overlay.draw_rect(Rect2(band.position.x, band.position.y, screen.x, band.size.y), Color(0, 0, 0, 0.7))
		var title := "VICTORY" if result == Result.WON else "ELI WAS DOWNED"
		overlay.draw_string(font, Vector2(0, band.position.y + 30), title, HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_TITLE, Color.WHITE)
		overlay.draw_string(font, Vector2(0, band.position.y + 46), "Press R to restart", HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_SMALL, Color(0.7, 0.75, 0.85))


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
