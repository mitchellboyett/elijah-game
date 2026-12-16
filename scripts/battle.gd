extends Node2D
## battle.gd: runs one round of a run on the 8x4 board.
## It owns the board (who owns each panel, cracked/broken panels, terrain),
## the fighters, the Skill hand, hit effects, the HUD, the round banners and
## the pause menu.
## What Skills, weapons and enemy attacks DO is decided by effect_runner.gd,
## using data from design/content/*.csv and scripts/enemies/enemy_ai.gd. This
## file only provides the board-level tools the runner calls (push a fighter,
## crack a panel, spawn an enemy...).
##
## A round: Eli teleports in, a banner shows "ROUND 4 / 10" (nobody acts yet),
## the fight runs, and when every enemy is down Eli teleports out, the rewards
## show, and the scene reloads for the next round. RunManager (run_manager.gd)
## remembers the run between rounds. Running this scene on its own (F6)
## starts a quick Easy run.
## Everything is drawn with simple shapes for now; art comes later.

const PlayerScript := preload("res://scripts/player.gd")
const ShotScript := preload("res://scripts/shot.gd")
const RunManagerScript := preload("res://scripts/run_manager.gd")

const HAND_SIZE := 3

## Keyboard and controller bindings, created when the game starts (unless
## GameState already made them, with the player's own remaps).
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
	"pause": [KEY_ESCAPE],
	"restart": [KEY_R],
}
## Start pauses; Back restarts the round (same as GameState's defaults).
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
	"pause": JOY_BUTTON_START,
	"restart": JOY_BUTTON_BACK,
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

# ---- Round flow (seconds) ----
## The "ROUND 4 / 10" banner at the start. Nobody moves or attacks meanwhile.
const INTRO_TIME := 1.4
## After the last enemy falls: Eli teleports out and the rewards show.
const OUTRO_TIME := 2.4
## After Eli is downed, before the results panel.
const DEFEAT_TIME := 1.6
## The results panel ignores buttons for this long (so a held button doesn't skip it).
const RESULTS_LOCK_TIME := 0.6
## Debug: R restarts the current round (same enemies, same starting HP).
const DEBUG_ROUND_RESTART := true

# ---- Mystery crystals (collection.md) ----
## How many hits a crystal takes before it shatters.
const CRYSTAL_HITS := 3
## When it appears, if this round has one (seconds after the fight starts, min/max).
## The chance per round is CRYSTAL_CHANCE in run_manager.gd.
const CRYSTAL_SPAWN_DELAY := Vector2(3.0, 8.0)

## Colours of the warnings (telegraphs) shown before attacks land.
const WARN_COLORS := {
	"hit": Color(1, 0.9, 0.3, 0.6),      # this panel is about to be hit
	"lane": Color(1, 0.4, 0.25, 0.45),   # a shot/dash is about to come down this row
	"shadow": Color(0, 0, 0, 0.55),      # something is falling here (lob)
	"safe": Color(0.35, 1, 0.45, 0.35),  # this row is the safe one (row sweeps)
	"steal": Color(1, 0.25, 0.25, 0.5),  # this column is about to change owner
	"move": Color(0.8, 0.55, 1, 0.9),    # an enemy is about to appear here
}

enum Result { RUNNING, WON, LOST }

var result := Result.RUNNING
var player: PlayerScript
var enemies: Array[Fighter] = []   # everything Eli must defeat to win the round
var objects: Array[Fighter] = []   # crates, pylons, walls (see enemies/obstacle.gd)
var runner: EffectRunner           # runs Skill, weapon and enemy effects
var run: RunManagerScript          # the RunManager autoload (the run's data)

# ---- Round flow
var intro_time := INTRO_TIME
var outro_time := 0.0
var round_reward: Dictionary = {}  # what complete_round() returned (for the banner)
var show_results := false
var results_lock := 0.0
var paused := false
var pause_index := 0               # 0 = Resume, 1 = Quit run
var leaving := false               # true once a scene change has been asked for
var crystal_timer := -1.0          # counts down to a crystal appearing (-1 = none this round)
var crystal: Obstacle = null       # the round's mystery crystal, while it stands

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
var warnings: Array = []        # panels about to be hit (telegraphs)
var flashes: Array = []         # panels just hit
var beams: Array = []           # hitscan lines
var fields: Array = []          # lingering damage fields (Ember Trail)
var floating_texts: Array = []  # damage numbers etc.
var tethers: Array = []         # lines from an enemy to the ally it's helping
var afterimages: Array = []     # fading copies left by blinking enemies

var overlay: Node2D             # draws on top of everything; keeps running while paused

# ---- The board ----
# Who owns each column right now (Grid.Zone). Starts as the normal layout;
# Area Steal (and some enemies) change it for a while.
var column_owner: Array = []
var steals: Array = []          # active column steals: {col, original, time, duration, team, has_link, linked}
var claims: Dictionary = {}     # single claimed panels (steal_panels): Vector2i -> {time, duration}
var panel_state: Dictionary = {}   # Vector2i -> {state = "cracked" or "broken", time}
var terrain: Dictionary = {}    # Vector2i -> {type = "poison"/"lava"/"ice"/"charged", time}
var terrain_timer := TERRAIN_TICK


## Draws the top layer (banners, pause menu, results) and reads the pause
## menu's buttons. It's its own node with process_mode ALWAYS, so it keeps
## working while the rest of the battle is paused.
class TopLayer extends Node2D:
	var battle_ref = null

	func _process(delta: float) -> void:
		if battle_ref != null:
			battle_ref.top_layer_process(delta)
		queue_redraw()


func _ready() -> void:
	_setup_input()
	Content.load_all()
	EnemyAI.check_all()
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

	var top := TopLayer.new()
	top.battle_ref = self
	top.process_mode = Node.PROCESS_MODE_ALWAYS
	top.z_index = 100
	overlay = top
	add_child(overlay)
	overlay.draw.connect(_draw_overlay)

	# The run: if none is going (F6 on this scene), start a quick Easy run.
	run = _find_run()
	if not run.is_in_run():
		run.start_run("easy", false)

	player = PlayerScript.new()
	player.apply_loadout(run.loadout)
	add_child(player)
	player.setup(self, Vector2i(1, 1))
	player.died.connect(_on_player_died)
	# HP carries over between rounds (-1 = a fresh run: full HP).
	if run.eli_hp > 0:
		player.hp = clampi(run.eli_hp, 1, player.max_hp)
	run.eli_max_hp = player.max_hp

	for entry in run.current_round.get("enemies", []):
		spawn_enemy(String(entry["id"]), entry["cell"], null)
	if enemies.is_empty():
		spawn_enemy("clunk_test", Vector2i(6, 2), null)   # never an empty board

	deck = _fresh_deck()
	_refill_hand()
	if randf() < RunManagerScript.CRYSTAL_CHANCE:
		crystal_timer = randf_range(CRYSTAL_SPAWN_DELAY.x, CRYSTAL_SPAWN_DELAY.y)
	run.begin_round()


## The RunManager autoload. If project.godot doesn't register it (yet), make
## one so this scene still runs; it's added to the root, so it survives the
## scene reloading between rounds just like a real autoload.
func _find_run() -> RunManagerScript:
	var found := get_node_or_null("/root/RunManager")
	if found != null:
		return found as RunManagerScript
	var made: RunManagerScript = RunManagerScript.new()
	made.name = "RunManager"
	get_tree().root.add_child.call_deferred(made)
	return made


func _process(delta: float) -> void:
	if intro_time > 0.0:
		intro_time -= delta
	if is_running():
		_tick_hand(delta)
		_tick_steals(delta)
		_tick_board(delta)
		_tick_crystal(delta)
	_tick_effects(delta)
	_tick_round_flow(delta)
	if DEBUG_ROUND_RESTART and result == Result.RUNNING and Input.is_action_just_pressed("restart") \
			and not Input.is_action_just_pressed("pause"):
		_reload()
	queue_redraw()


# ---------------------------------------------------------------- queries

## True while the fight is on (not during the round banner, not after it ends).
func is_running() -> bool:
	return result == Result.RUNNING and intro_time <= 0.0


## True once every enemy is beaten (Eli then teleports out).
func is_won() -> bool:
	return result == Result.WON


func get_fighters() -> Array:
	var all: Array = []
	if player != null:
		all.append(player)
	all.append_array(enemies)
	all.append_array(objects)
	return all


## The living fighter (or object) standing on a panel, or null.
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
	if f.is_object:
		return true   # crates and pylons sit wherever they were put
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


## panels(...) for enemy attacks: every unbroken panel that is a terrain type
## ("charged", "lava"...) or owned by a side right now ("neutral", "eli", "enemy").
func panels_matching(what: String) -> Array:
	var out: Array = []
	for x in Grid.COLS:
		for y in Grid.ROWS:
			var cell := Vector2i(x, y)
			if is_broken(cell):
				continue
			var ok := false
			match what:
				"neutral":
					ok = zone_at(cell) == Grid.Zone.NEUTRAL
				"eli", "player":
					ok = zone_at(cell) == Grid.Zone.PLAYER
				"enemy":
					ok = zone_at(cell) == Grid.Zone.ENEMY
				_:
					ok = terrain_at(cell) == what
			if ok:
				out.append(cell)
	return out


# ---------------------------------------------------------------- spawning

## Puts an enemy on the board. If its panel is taken or not allowed, the
## nearest panel it may stand on is used instead.
func spawn_enemy(id: String, cell: Vector2i, summoner: Fighter) -> Enemy:
	var e := Enemy.new()
	e.setup_enemy(self, id, cell, run.variant_keys())
	if not e.can_move_to(cell):
		var free_cell := _nearest_free(e, cell)
		if free_cell.x < 0:
			e.free()   # never added to the board, so it can be freed right away
			return null
		e.cell = free_cell
		e.position = Grid.cell_center(free_cell)
	_add_enemy(e, summoner)
	return e


## summon(...) from an enemy attack: "beside" the summoner, in a column
## ("col 5"), or anywhere it may stand ("random").
func summon_enemy(id: String, summoner: Fighter, where: String) -> Enemy:
	var e := Enemy.new()
	e.setup_enemy(self, id, summoner.cell, run.variant_keys())
	var options: Array = []
	if where.contains("beside"):
		for d in EnemyMoves.DIRS_8:
			var c: Vector2i = summoner.cell + d
			if e.can_move_to(c):
				options.append(c)
		options.shuffle()
	elif EffectRunner.anchor_kind(where) == "col":
		var col := int(EffectParser.num(where, 5.0))
		for y in Grid.ROWS:
			var c := Vector2i(col, y)
			if e.can_move_to(c):
				options.append(c)
		var row: int = summoner.cell.y
		options.sort_custom(func(a, b): return absi(a.y - row) < absi(b.y - row))
	if options.is_empty():
		# "random", or nowhere free where it asked: any panel it may stand on.
		for x in Grid.COLS:
			for y in Grid.ROWS:
				var c := Vector2i(x, y)
				if e.can_move_to(c):
					options.append(c)
		options.shuffle()
	if options.is_empty():
		e.free()
		return null
	var spot: Vector2i = options[0]
	e.cell = spot
	e.position = Grid.cell_center(spot)
	_add_enemy(e, summoner)
	flash_cell(spot, Color(0.8, 0.55, 1.0))
	return e


func _add_enemy(e: Enemy, summoner: Fighter) -> void:
	e.summoner = summoner
	# The Facsimile wears Eli's run colours.
	e.tech_tint = CardColors.base(player.tech_color)
	e.magic_tint = CardColors.base(player.magic_color)
	add_child(e)
	e.died.connect(_on_enemy_died)
	enemies.append(e)


## How many of this enemy's summons are still alive ("max 2").
func count_summons(summoner: Fighter) -> int:
	var count := 0
	for f in enemies:
		var e := f as Enemy
		if e != null and e.hp > 0 and e.summoner == summoner:
			count += 1
	return count


## obstacle(...): a block on a panel (see enemies/obstacle.gd).
func spawn_obstacle(cell: Vector2i, obstacle_hp: int, seconds: float, team: Fighter.Team, placed_by) -> Obstacle:
	var o := Obstacle.new()
	o.setup_obstacle(self, cell, obstacle_hp, seconds, team, placed_by)
	add_child(o)
	o.died.connect(_on_object_died)
	objects.append(o)
	flash_cell(cell, Color(0.8, 0.8, 0.85))
	return o


## Counts down to the round's mystery crystal, then puts it on a free panel
## in the neutral columns (where both sides' attacks can reach it).
func _tick_crystal(delta: float) -> void:
	if crystal_timer < 0.0:
		return
	crystal_timer -= delta
	if crystal_timer > 0.0:
		return
	crystal_timer = -1.0
	var options: Array = []
	for x in Grid.COLS:
		for y in Grid.ROWS:
			var c := Vector2i(x, y)
			if fighter_at(c) == null and not is_broken(c) and zone_at(c) == Grid.Zone.NEUTRAL:
				options.append(c)
	if options.is_empty():
		return   # no free neutral panel: no crystal this round
	var spot: Vector2i = options.pick_random()
	crystal = spawn_obstacle(spot, CRYSTAL_HITS, 0.0, Fighter.Team.OBJECT, null)
	crystal.is_crystal = true
	spawn_text(Grid.cell_center(spot) + Vector2(0, -40), "CRYSTAL!", Color(0.6, 1.0, 1.0))


## How many of this fighter's obstacles are standing ("max 2" crates).
func count_obstacles(placed_by) -> int:
	var count := 0
	for f in objects:
		var o := f as Obstacle
		if o != null and o.hp > 0 and o.owner_fighter == placed_by:
			count += 1
	return count


## The free panel nearest to `around` that this fighter may stand on
## (sideways moves count double, so it prefers staying in the same row).
## (-1, -1) if there's none.
func _nearest_free(f: Fighter, around: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_dist := 9999
	for x in Grid.COLS:
		for y in Grid.ROWS:
			var c := Vector2i(x, y)
			if f.can_move_to(c):
				var d: int = absi(x - around.x) * 2 + absi(y - around.y)
				if d < best_dist:
					best_dist = d
					best = c
	return best


## return: puts a fighter back where an attack started (Ramjack reversing,
## Snapjaw scrambling back), or as close to it as it can get.
func return_fighter(f: Fighter, cell: Vector2i) -> void:
	if f == null or f.hp <= 0 or f.cell == cell:
		return
	if f.move_to(cell):
		return
	var spot := _nearest_free(f, cell)
	if spot.x >= 0:
		f.move_to(spot)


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
		# Deny: neutral -> Eli's. Claim: enemy -> neutral.
		var new_owner: int = Grid.Zone.PLAYER if column_owner[c] == Grid.Zone.NEUTRAL else Grid.Zone.NEUTRAL
		_steal_column(c, new_owner, duration, Fighter.Team.PLAYER, null)
		for y in Grid.ROWS:
			flash_cell(Vector2i(c, y), Color(0.45, 0.7, 1.0))
	_evict_all()
	return true


## An enemy takes ground (steal_columns from an enemy attack):
##   deny (claim = false): neutral columns become the enemy's (Picket's Cordon);
##   claim (claim = true): Eli's columns turn neutral (Repossessor's Foreclosure).
## linked: an obstacle (pylon, beacon); destroying it ends the steal early.
## Decided overlap rule: an enemy steal cancels Eli's own steals and claims
## on the enemy's half of the board.
func enemy_steal(cols: Array, claim: bool, duration: float, linked) -> void:
	_cancel_player_steals()
	for c in cols:
		var col: int = c
		var now_owner: int = column_owner[col]
		if claim and now_owner == Grid.Zone.PLAYER:
			_steal_column(col, Grid.Zone.NEUTRAL, duration, Fighter.Team.ENEMY, linked)
		elif not claim and now_owner == Grid.Zone.NEUTRAL:
			_steal_column(col, Grid.Zone.ENEMY, duration, Fighter.Team.ENEMY, linked)
		else:
			continue
		for y in Grid.ROWS:
			flash_cell(Vector2i(col, y), Color(1, 0.35, 0.3))
	_evict_all()


## Ends Eli's column steals and panel claims on columns 3-7 right away.
func _cancel_player_steals() -> void:
	var keep: Array = []
	for st in steals:
		if st["team"] == Fighter.Team.PLAYER and int(st["col"]) >= Grid.ENEMY_MIN_COL:
			column_owner[st["col"]] = st["original"]
		else:
			keep.append(st)
	steals = keep
	for cell in claims.keys():
		claims.erase(cell)


## Changes who owns a column for `duration` seconds, remembering who owned it
## BEFORE any steal. If the column is already stolen, that steal is replaced
## but keeps its "original", so when this one ends the column goes back to its
## real owner (otherwise overlapping steals could change a column forever).
func _steal_column(col: int, new_owner: int, duration: float, team: Fighter.Team, linked) -> void:
	var original = column_owner[col]
	for old in steals:
		if old["col"] == col:
			original = old["original"]
	steals = steals.filter(func(entry): return entry["col"] != col)
	steals.append({
		"col": col, "original": original, "time": duration, "duration": duration,
		"team": team, "has_link": linked != null, "linked": linked,
	})
	column_owner[col] = new_owner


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
		# A steal linked to an obstacle ends early once that obstacle is gone.
		if st["has_link"] and (not is_instance_valid(st["linked"]) or st["linked"].hp <= 0):
			st["time"] = 0.0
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
## nearest panel they can use.
func _evict_all() -> void:
	for f in get_fighters():
		if f.hp <= 0 or f.is_object or can_stand_on(f, f.cell):
			continue
		var best := _nearest_free(f, f.cell)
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
		var kind := terrain_at(f.cell)
		if kind == "":
			continue
		if f.is_object:
			# Lingering damage counts as a hit on a mystery crystal (ice doesn't hurt).
			var gem := f as Obstacle
			if gem != null and gem.is_crystal and kind != "ice":
				gem.crystal_hit()
			continue
		if f.immune.has(kind):
			continue   # e.g. the Cinder Salamander ignores lava
		match kind:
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
	if f == null or f.hp <= 0 or f.is_object:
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


## Radiation rule: an irradiated fighter that dies explodes, hitting everyone
## on the 8 panels around it (Eli, enemies, objects) for its blast damage and
## irradiating them. Blasts can chain. Called by Fighter.lose_hp.
func radiation_blast(center: Vector2i, params: Dictionary) -> void:
	if not is_running():
		return
	var blast := int(params.get("blast", 0))
	var rad := {
		"damage": params.get("damage", 2), "tick": params.get("tick", 1.0),
		"time": params.get("time", 10.0), "max_stacks": params.get("max_stacks", 3),
		"blast": blast,
	}
	spawn_text(Grid.cell_center(center) + Vector2(0, -30), "BLAST", Color(0.85, 1.0, 0.2))
	for dx in range(-1, 2):
		for dy in range(-1, 2):
			if dx == 0 and dy == 0:
				continue
			var cell := center + Vector2i(dx, dy)
			if not Grid.in_bounds(cell):
				continue
			flash_cell(cell, Color(0.85, 1.0, 0.2))
			var f := fighter_at(cell)
			if f != null:
				deal_hit(f, blast, null)
				f.add_status("radiation", rad)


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


## A telegraph: marks a panel for `time` seconds before something happens there.
## style: "hit", "lane", "shadow", "safe", "steal" or "move" (see WARN_COLORS).
## made_by: who made it, so a boss's phase change can clear its warnings.
## (Not called "owner": every Node already has an `owner` property.)
func warn_cell(cell: Vector2i, time: float, style: String = "hit", made_by = null) -> void:
	if Grid.in_bounds(cell) and time > 0.0:
		warnings.append({"cell": cell, "time": time, "duration": time, "style": style, "owner": made_by})


## Removes every warning this fighter made (its attacks were cancelled).
func clear_warnings_from(made_by) -> void:
	warnings = warnings.filter(func(w): return w["owner"] != made_by)


func add_beam(from: Vector2, to: Vector2, color: Color) -> void:
	beams.append({"from": from, "to": to, "time": 0.08, "color": color})


func add_field(cells: Array, duration: float, color: Color) -> void:
	fields.append({"cells": cells.duplicate(), "time": duration, "color": color})


## A line from an enemy to the ally it's about to help (Aegis Warden's shield link).
func add_tether(from: Fighter, to: Fighter, seconds: float) -> void:
	tethers.append({"from": from, "to": to, "time": seconds})


## A fading copy left where a blinking enemy was (Gloam).
func add_afterimage(pos: Vector2, color: Color) -> void:
	afterimages.append({"pos": pos, "color": color, "time": 0.5})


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


## The run's deck, shuffled: only Skills the game can fully run. If none are
## left (or the deck is empty), every built Skill (the old test deck).
func _fresh_deck() -> Array:
	var ids: Array = []
	for id in run.deck:
		if Skills.get_skill(String(id)).get("supported", false):
			ids.append(String(id))
	if ids.is_empty():
		ids = Skills.build_test_deck()
	ids.shuffle()
	return ids


## Puts the next Skill from the deck into a slot (reshuffles when the deck runs out).
func _draw_skill(slot: int) -> void:
	if deck.is_empty():
		deck = _fresh_deck()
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


# ---------------------------------------------------------------- win / lose / round flow

func _on_enemy_died(f: Fighter) -> void:
	# on_death first (the Hydraling's heads appear before the win check).
	var e := f as Enemy
	if e != null:
		e.run_death_trigger()
	clear_warnings_from(f)
	enemies.erase(f)
	# Hidden and switched off, NOT freed: its shots may still be flying and its
	# on_death steps may still be running, and those read the enemy (who fired,
	# which way it faces). Reading a freed node stops the game with an error.
	# The whole scene (and this enemy with it) is freed when the round ends.
	f.visible = false
	f.process_mode = Node.PROCESS_MODE_DISABLED
	if enemies.is_empty() and result == Result.RUNNING:
		_win()


func _on_object_died(f: Fighter) -> void:
	if f == crystal:
		crystal = null
	objects.erase(f)
	f.queue_free()


func _on_player_died(_f: Fighter) -> void:
	if result == Result.RUNNING:
		result = Result.LOST
		outro_time = 0.0


## The round is won: rewards and healing are worked out right away (so a
## lingering Burn can't change the HP that's carried over).
func _win() -> void:
	result = Result.WON
	outro_time = 0.0
	# A crystal that survived pays out a card (before complete_round, which
	# saves and may end the run).
	var crystal_card: Dictionary = {}
	if crystal != null and is_instance_valid(crystal) and crystal.hp > 0:
		crystal_card = run.award_crystal()
	round_reward = run.complete_round(player.hp, player.max_hp)
	round_reward["crystal"] = crystal_card


## After the round ends: the round-clear banner, then the next round (a fresh
## copy of this scene), or the results panel when the run is over.
func _tick_round_flow(delta: float) -> void:
	if show_results or leaving:
		return
	if result == Result.WON:
		outro_time += delta
		if outro_time >= OUTRO_TIME:
			if run.is_in_run():
				run.next_round()
				_reload()
			else:
				_show_results()
	elif result == Result.LOST:
		outro_time += delta
		if outro_time >= DEFEAT_TIME:
			run.end_run(false)
			_show_results()


func _show_results() -> void:
	show_results = true
	results_lock = RESULTS_LOCK_TIME


## Pause menu: Resume / Quit run. Quitting ends the run (credits and cards
## already found are kept) and shows the results.
func _quit_run() -> void:
	result = Result.LOST
	run.end_run(false, true)
	_show_results()


func _set_paused(on: bool) -> void:
	paused = on
	pause_index = 0
	get_tree().paused = on


func _reload() -> void:
	leaving = true
	get_tree().paused = false
	get_tree().reload_current_scene.call_deferred()


## Runs every frame, even while paused (see TopLayer): the pause menu and the
## results panel read their buttons here.
func top_layer_process(delta: float) -> void:
	if leaving:
		return
	if show_results:
		results_lock = maxf(results_lock - delta, 0.0)
		if results_lock <= 0.0 and (_confirm_pressed() or Input.is_action_just_pressed("buster") or Input.is_action_just_pressed("pause")):
			leaving = true
			run.leave_run()
		return
	var pause_pressed := Input.is_action_just_pressed("pause")
	if paused:
		if pause_pressed:
			_set_paused(false)
			return
		if Input.is_action_just_pressed("move_up") or Input.is_action_just_pressed("move_down") \
				or Input.is_action_just_pressed("ui_up") or Input.is_action_just_pressed("ui_down"):
			pause_index = 1 - pause_index
		if _confirm_pressed():
			var quit := pause_index == 1
			_set_paused(false)
			if quit:
				_quit_run()
		return
	if pause_pressed and result == Result.RUNNING:
		_set_paused(true)


## Enter / Space / the controller's A button (Godot's built-in "ui_accept").
func _confirm_pressed() -> bool:
	return Input.is_action_just_pressed("ui_accept")


# ---------------------------------------------------------------- effects

func _tick_effects(delta: float) -> void:
	for list in [warnings, flashes, beams, fields, floating_texts, tethers, afterimages]:
		for e in list:
			e["time"] -= delta
	warnings = warnings.filter(func(e): return e["time"] > 0.0)
	flashes = flashes.filter(func(e): return e["time"] > 0.0)
	beams = beams.filter(func(e): return e["time"] > 0.0)
	fields = fields.filter(func(e): return e["time"] > 0.0)
	floating_texts = floating_texts.filter(func(e): return e["time"] > 0.0)
	tethers = tethers.filter(func(e): return e["time"] > 0.0)
	afterimages = afterimages.filter(func(e): return e["time"] > 0.0)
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

	# Stolen columns: a bar under the board shows how long the steal lasts
	# (blue = Eli took it, red = an enemy did).
	var bar_y: float = Grid.ORIGIN.y + Grid.ROWS * Grid.TILE.y + 3
	for st in steals:
		var x0: float = Grid.ORIGIN.x + st["col"] * Grid.TILE.x + 4
		var w: float = Grid.TILE.x - 8
		var bar_color := Color(0.45, 0.7, 1.0) if st["team"] == Fighter.Team.PLAYER else Color(1, 0.4, 0.35)
		draw_rect(Rect2(x0, bar_y, w, 3), Color(0.2, 0.2, 0.25))
		draw_rect(Rect2(x0, bar_y, w * st["time"] / st["duration"], 3), bar_color)

	# Lingering fields glow faintly.
	for fl in fields:
		var fc: Color = fl["color"]
		fc.a = 0.25
		for cell in fl["cells"]:
			draw_rect(Grid.cell_rect(cell).grow(-4), fc)
	# Telegraphs: where something is about to happen.
	for w in warnings:
		_draw_warning(w)
	for fl in flashes:
		var c: Color = fl["color"]
		c.a = fl["time"] / 0.2
		draw_rect(Grid.cell_rect(fl["cell"]).grow(-2), c)
	for b in beams:
		draw_line(b["from"], b["to"], b["color"], 2.0)

	_draw_hud(font, screen)


## One telegraph, by style (see WARN_COLORS).
func _draw_warning(w: Dictionary) -> void:
	var r := Grid.cell_rect(w["cell"]).grow(-2)
	var style: String = w["style"]
	var col: Color = WARN_COLORS.get(style, WARN_COLORS["hit"])
	var blink_on := int(float(w["time"]) * 20.0) % 2 == 0
	match style:
		"lane":
			# A glowing strip across the panel, along the row.
			var strip := Rect2(r.position.x, r.get_center().y - 4, r.size.x, 8)
			draw_rect(strip, col if blink_on else col.darkened(0.3))
		"shadow":
			# A shadow that grows as the lob falls.
			var progress := 1.0 - float(w["time"]) / maxf(float(w["duration"]), 0.01)
			var radius := lerpf(4.0, r.size.y * 0.45, progress)
			draw_colored_polygon(_ellipse(r.get_center(), radius * 1.6, radius), col)
		"safe":
			draw_rect(r, col)
		"steal":
			draw_rect(r, col if blink_on else Color(col.r, col.g, col.b, col.a * 0.5))
			for k in 3:
				var x := r.position.x + 6.0 + k * 16.0
				draw_line(Vector2(x, r.end.y - 2), Vector2(x + 10, r.position.y + 2), Color(1, 0.9, 0.3, 0.8), 2.0)
		"move":
			draw_arc(r.get_center(), r.size.y * 0.4, 0.0, TAU, 20, col, 1.5)
		_:
			if blink_on:
				draw_rect(r, col)


## Points around an ellipse (for lob shadows).
func _ellipse(center: Vector2, rx: float, ry: float) -> PackedVector2Array:
	var points := PackedVector2Array()
	for k in 16:
		var a := TAU * k / 16.0
		points.append(center + Vector2(cos(a) * rx, sin(a) * ry))
	return points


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

	# Round counter (top middle-right) and credits found this run.
	var round_text := "ROUND %d / %d" % [run.round_number, run.total_rounds()]
	draw_string(font, Vector2(0, Grid.ROUND_TEXT_Y), round_text, HORIZONTAL_ALIGNMENT_RIGHT, screen.x - m, Grid.FONT_NORMAL, Color(1, 0.85, 0.5))
	draw_string(font, Vector2(0, Grid.ROUND_TEXT_Y + 12), "%s   %d cr" % [run.difficulty.to_upper(), run.credits_earned], HORIZONTAL_ALIGNMENT_RIGHT, screen.x - m, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))

	# Weapons and module, and whether Eli can attack right now (top right).
	var ready_col := Color(0.6, 1.0, 0.7) if player.attack_cooldown <= 0.0 else Color(0.55, 0.55, 0.6)
	var gear := "%s + %s + %s" % [Weapons.get_weapon(player.ranged_weapon).get("name", "?"),
		Weapons.get_weapon(player.melee_weapon).get("name", "?"), _module_name()]
	draw_string(font, Vector2(0, bar.end.y), gear, HORIZONTAL_ALIGNMENT_RIGHT, screen.x - m, Grid.FONT_NORMAL, ready_col)

	# Armor worn, with each piece's bonus (under the HP bar).
	var y := Grid.ARMOR_TEXT_Y
	for id in player.armor:
		draw_string(font, Vector2(m, y), _armor_line(id), HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))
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
	draw_string(font, Vector2(0, Grid.CONTROLS_TEXT_Y), "Arrows/WASD move   Z ranged (hold to charge)   X melee   1 2 3 Skills   Esc pause", HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_SMALL, Color(0.6, 0.65, 0.75))


## "Visor Helmet: +10 HP, Buster charges 25% faster" (armor.csv, or armor.gd as a fallback).
func _armor_line(id: String) -> String:
	var row: Dictionary = Content.armor().get(id, {})
	if not row.is_empty():
		return "%s: +%s HP, %s" % [row.get("name", id), row.get("max_hp", "0"), row.get("perk_text", "")]
	if Armor.DATA.has(id):
		return "%s: %s" % [Armor.DATA[id]["name"], Armor.DATA[id]["text"]]
	return id


func _module_name() -> String:
	if player.module == "":
		return "no module"
	if Modules.DATA.has(player.module):
		return Modules.DATA[player.module]["name"]
	return String(Content.modules().get(player.module, {}).get("name", player.module))


## Cuts long text so it fits in a Skill box.
func _shorten(text: String, max_chars: int) -> String:
	if text.length() <= max_chars:
		return text
	return text.substr(0, max_chars - 3) + "..."


## Drawn above the fighters: damage numbers, tethers, banners, pause menu, results.
func _draw_overlay() -> void:
	var font := ThemeDB.fallback_font
	var screen := get_viewport_rect().size
	for g in afterimages:
		var gc: Color = g["color"]
		gc.a = 0.5 * float(g["time"]) / 0.5
		overlay.draw_rect(Rect2(g["pos"] + Vector2(-10, Grid.FEET_Y - 22), Vector2(20, 22)), gc)
	for t in tethers:
		# Defeated enemies are hidden (see _on_enemy_died): no tether to or from them.
		if is_instance_valid(t["from"]) and is_instance_valid(t["to"]) and t["from"].visible and t["to"].visible:
			var tether_from: Vector2 = t["from"].position + Vector2(0, -12)
			var tether_to: Vector2 = t["to"].position + Vector2(0, -12)
			overlay.draw_line(tether_from, tether_to, Color(0.5, 0.8, 1.0, 0.9), 2.0)
	for t in floating_texts:
		var c: Color = t["color"]
		c.a = clampf(t["time"] / 0.3, 0.0, 1.0)
		overlay.draw_string(font, t["pos"] - Vector2(30, 0), t["text"], HORIZONTAL_ALIGNMENT_CENTER, 60, Grid.FONT_NORMAL, c)

	if show_results:
		_draw_results(font, screen)
		return
	if intro_time > 0.0:
		var subtitle := String(run.current_round.get("name", ""))
		match String(run.current_round.get("kind", "regular")):
			"mini_boss":
				subtitle = "MINI BOSS: " + subtitle
			"final_boss":
				subtitle = "FINAL BOSS: " + subtitle
		_draw_banner(font, screen, "ROUND %d / %d" % [run.round_number, run.total_rounds()], subtitle)
	elif result == Result.WON:
		_draw_banner(font, screen, "ROUND CLEAR", _reward_text())
	elif result == Result.LOST:
		_draw_banner(font, screen, "ELI WAS DOWNED", "")
	if paused:
		_draw_pause_menu(font, screen)


## A dark band across the middle with a big title and a small line under it.
func _draw_banner(font: Font, screen: Vector2, title: String, subtitle: String) -> void:
	var band := Grid.RESULT_BANNER
	overlay.draw_rect(Rect2(band.position.x, band.position.y, screen.x, band.size.y), Color(0, 0, 0, 0.7))
	overlay.draw_string(font, Vector2(0, band.position.y + 30), title, HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_TITLE, Color.WHITE)
	if subtitle != "":
		overlay.draw_string(font, Vector2(0, band.position.y + 46), subtitle, HORIZONTAL_ALIGNMENT_CENTER, screen.x, Grid.FONT_SMALL, Color(0.8, 0.85, 0.95))


## "+24 credits   +11 HP   Found: Flask Toss (red)"
func _reward_text() -> String:
	if round_reward.is_empty():
		return ""
	var parts: PackedStringArray = PackedStringArray()
	parts.append("+%d credits" % int(round_reward.get("credits", 0)))
	if int(round_reward.get("healed", 0)) > 0:
		parts.append("+%d HP" % int(round_reward["healed"]))
	var card: Dictionary = round_reward.get("card", {})
	if not card.is_empty():
		parts.append("Found: %s" % _card_label(card))
	var gem_card: Dictionary = round_reward.get("crystal", {})
	if not gem_card.is_empty():
		parts.append("Crystal: %s" % _card_label(gem_card))
	return "   ".join(parts)


func _card_label(card: Dictionary) -> String:
	var color := String(card.get("color", "none"))
	if color == "none":
		return String(card.get("name", "?"))
	return "%s (%s)" % [card.get("name", "?"), color]


func _draw_pause_menu(font: Font, screen: Vector2) -> void:
	overlay.draw_rect(Rect2(Vector2.ZERO, screen), Color(0, 0, 0, 0.55))
	var box := Rect2(screen.x / 2.0 - 90.0, 110.0, 180.0, 96.0)
	overlay.draw_rect(box, Color(0.067, 0.094, 0.188))
	overlay.draw_rect(box, Color(0.165, 0.216, 0.4), false, 1.0)
	overlay.draw_string(font, Vector2(box.position.x, box.position.y + 24), "PAUSED", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, Grid.FONT_LARGE, Color.WHITE)
	var options := ["Resume", "Quit run"]
	for k in options.size():
		var selected := k == pause_index
		var label: String = ("> %s <" % options[k]) if selected else String(options[k])
		var col := Color(0.235, 0.94, 1.0) if selected else Color(0.7, 0.75, 0.85)
		overlay.draw_string(font, Vector2(box.position.x, box.position.y + 50 + k * 18), label, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, Grid.FONT_NORMAL, col)
	overlay.draw_string(font, Vector2(box.position.x, box.end.y - 6), "Up/Down, Enter or A", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, Grid.FONT_TINY, Color(0.55, 0.6, 0.7))


func _draw_results(font: Font, screen: Vector2) -> void:
	overlay.draw_rect(Rect2(Vector2.ZERO, screen), Color(0, 0, 0, 0.7))
	var box := Rect2(screen.x / 2.0 - 150.0, 60.0, 300.0, 230.0)
	overlay.draw_rect(box, Color(0.067, 0.094, 0.188))
	overlay.draw_rect(box, Color(0.165, 0.216, 0.4), false, 1.0)
	var title := "RUN CLEARED" if run.last_result_cleared else ("RUN ABANDONED" if run.abandoned else "ELI WAS DOWNED")
	var title_col := Color(1, 0.77, 0.36) if run.last_result_cleared else Color(1, 0.24, 0.33)
	overlay.draw_string(font, Vector2(box.position.x, box.position.y + 30), title, HORIZONTAL_ALIGNMENT_CENTER, box.size.x, Grid.FONT_TITLE, title_col)
	var x := box.position.x + 20.0
	var y := box.position.y + 58.0
	var lines := [
		"Difficulty: %s" % run.difficulty.capitalize(),
		"Rounds cleared: %d / %d" % [run.rounds_cleared, run.total_rounds()],
		"Credits earned: %d" % run.credits_earned,
		"Cards found: %d" % run.cards_found.size(),
	]
	for line in lines:
		overlay.draw_string(font, Vector2(x, y), line, HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_NORMAL, Color.WHITE)
		y += 16.0
	for k in mini(run.cards_found.size(), 6):
		overlay.draw_string(font, Vector2(x + 10.0, y), "- " + _card_label(run.cards_found[k]), HORIZONTAL_ALIGNMENT_LEFT, -1, Grid.FONT_SMALL, Color(0.235, 0.94, 1.0))
		y += 12.0
	if results_lock <= 0.0:
		overlay.draw_string(font, Vector2(box.position.x, box.end.y - 10), "Press Enter or A to continue", HORIZONTAL_ALIGNMENT_CENTER, box.size.x, Grid.FONT_SMALL, Color(0.7, 0.75, 0.85))


# ---------------------------------------------------------------- input

## Creates the input actions, unless they already exist (GameState makes them
## first, with the player's remaps from Settings, and those win).
func _setup_input() -> void:
	for action in KEY_BINDINGS:
		if InputMap.has_action(action):
			continue
		InputMap.add_action(action)
		for key in KEY_BINDINGS[action]:
			var ev := InputEventKey.new()
			ev.physical_keycode = key
			InputMap.action_add_event(action, ev)
		if PAD_BINDINGS.has(action):
			var pad := InputEventJoypadButton.new()
			pad.button_index = PAD_BINDINGS[action]
			InputMap.action_add_event(action, pad)
