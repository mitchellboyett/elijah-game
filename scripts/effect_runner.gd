class_name EffectRunner
extends Node
## Runs parsed effects (see effect_parser.gd) using the building blocks from
## design/effect-system.md. Every Skill, weapon AND enemy attack goes through
## here, so a new Skill or enemy that only uses built blocks needs no new code.
##
## How a chain runs: steps go left to right and share a "context" (Ctx below):
##   1. SHAPE steps pick panels (or fighters): hitscan_row, tiles_ahead, shape,
##      lob, column, row_pierce, area, enemy_side_random, self, all_enemies.
##      Two shapes in a row add together (Dimensional Rip III's T shape).
##   2. DELIVERY steps decide when/how: delay (panels blink, then the rest
##      runs), projectile (the rest runs on whoever the shot touches),
##      repeat, linger.
##   3. PAYLOAD steps do something to the fighters on those panels: damage,
##      heal, shield, status:..., knockback, pull... The first payload after a
##      shape (or after a delay) looks up who is standing there; later payloads
##      in the same chain hit the same fighters, even if one moved them.
##   4. BOARD and SKILL steps act on panels or the hand: crack, break, terrain,
##      steal_columns, steal_panels, obstacle, redraw, overdrive...
## If a chain has no shape before a payload, the payload targets the caster
## ("heal(40)" heals Eli). Damage and harmful statuses never hit the caster that way.
##
## "Ahead" always means "toward the other side": right for Eli, left for enemies.
## So the same blocks work for both (an enemy's lob(4 ahead) lands 4 panels to
## its left). Enemies also use a few extra blocks (ENEMY_SHAPE_BLOCKS and
## ENEMY_BLOCKS below); see design/run-and-enemies.md.
##
## The runner is a Node (a child of the battle) because delays need timers.

## Blocks the game knows how to run. Anything else marks the row unsupported.
const SHAPE_BLOCKS := [
	"hitscan_row", "tiles_ahead", "shape", "lob", "column", "row_pierce", "area",
	"enemy_side_random", "self", "all_enemies",
]
const DELIVERY_BLOCKS := ["instant", "delay", "projectile", "repeat", "linger"]
const OTHER_BLOCKS := [
	# payload
	"damage", "heal", "shield", "invuln", "cleanse", "knockback", "pull",
	# board
	"steal_columns", "steal_panels", "crack", "break", "terrain", "obstacle",
	# movement
	"dash",
	# Skill economy
	"redraw", "charges", "overdrive", "buff", "copy_last_skill",
	# conditions, wrappers and modifiers
	"chance", "if_loadout", "per_loadout", "if_range", "pierce", "ignore_shield",
	"origin", "charged",
]
## Shapes only enemies use so far (Eli's Skills don't need them yet):
##   rows(3 around | 2 toward eli | own | all)  the lanes a projectile flies down
##   row(at=eli, cols 0-2)                      part of one row
##   panels(charged | neutral | eli | enemy)    every panel of a terrain type or owner
##   ally_lowest_hp                             the caster's most hurt ally (or itself)
const ENEMY_SHAPE_BLOCKS := ["rows", "row", "panels", "ally_lowest_hp"]
## Other blocks only enemies use so far:
##   row_sweep(first, gap): ...  paints rows one at a time, firing the rest per row (one row stays safe)
##   tell(s)       the enemy glows for s seconds (no panel warning)
##   recover(s)    the enemy stands still for s seconds (its punish window)
##   wait(s)       the chain pauses, but the enemy may move meanwhile
##   return        the enemy goes back to where the attack started
##   summon(id, count, where, max n)   brings in minions or helpers
##   die           the caster defeats itself (a Grubling bursting)
##   melee         this attack is a melee hit (shatters Freeze)
##   style(name)   how the next warning looks: hit, lane, shadow, steal
const ENEMY_BLOCKS := ["row_sweep", "tell", "recover", "wait", "return", "summon", "die", "melee", "style"]

## Built statuses, and what each argument means, in order.
## status:slow(20%, 1s) -> {pct = 0.2, time = 1.0}. See fighter.gd for what they do.
const STATUS_PARAMS := {
	"burn": ["damage", "tick", "time"],
	"poison": ["damage", "tick", "time", "max_stacks"],
	"radiation": ["damage", "tick", "time", "max_stacks", "blast"],
	"bleed": ["damage", "time"],
	"regen": ["heal", "tick", "time"],
	"root": ["time"],
	"stun": ["time"],
	"ground": ["time"],
	"disarm": ["time"],
	"silence": ["time"],
	"blind": ["time"],
	"stealth": ["time"],
	"unstoppable": ["time"],
	"grievous": ["time"],
	"slow": ["pct", "time"],
	"cripple": ["pct", "time"],
	"armor_break": ["pct", "time"],
	"sleep": ["time", "bonus"],
	"freeze": ["time", "bonus"],
	"mark": ["bonus"],
}
## Statuses that help whoever gets them. These may land on the caster when a
## chain has no shape ("self" is implied); all others are treated as harmful.
const HELPFUL_STATUSES := ["regen", "stealth", "unstoppable"]

## Panel types terrain() can make (see battle.gd for what they do).
const BUILT_TERRAIN := ["poison", "lava", "ice", "charged"]

## Projectile speeds in pixels per second.
const PROJECTILE_SPEEDS := {"slow": 80.0, "medium": 140.0, "fast": 260.0}

## Blocks that travel down a row. A delay before one of these, with no panels
## picked, lights up the caster's row (the "lane") so the attack is readable.
const LANE_BLOCKS := ["projectile", "hitscan_row", "dash", "row_sweep"]

const NO_CELL := Vector2i(-99, -99)

var battle = null   # the battle.gd node (set by the battle when it creates us)


## Everything a chain needs to remember while it runs.
class Ctx:
	var caster: Fighter = null       # who used the Skill, weapon or attack
	var color: Color = Color.WHITE   # colour for flashes and beams
	var slot: int = -1               # hand slot the Skill came from (-1 = weapon or enemy)
	var cells: Array = []            # panels the current shape covers
	var targets: Array = []          # fighters the payloads will affect
	var targets_ready: bool = false  # false = look up who stands on `cells` when needed
	var from_cells: bool = false     # true = targets come from panels (flash them on hit)
	var implicit_self: bool = true   # true until a shape is named ("heal(40)" = heal Eli)
	var landing: Vector2i = Vector2i(-99, -99)  # the point "landing"/"at target" refer to
	var cell_range: Dictionary = {}  # panel -> distance from Eli (for if_range)
	var push_dir: int = 1            # knockback direction: 1 = away from the caster, -1 = toward it
	var pierce: int = 0              # extra targets a hitscan passes through (pierce block)
	var ignore_shield: bool = false  # damage skips shields (ignore_shield block)
	var melee: bool = false          # true = a melee attack (a "heavy hit" that shatters Freeze)
	var ground: bool = false         # true = an enemy shot along the floor (Ground Greaves soften it)
	# ---- used by enemy attacks
	var rows: Array = []             # rows a projectile flies down (rows block); empty = the caster's row
	var warn_style: String = "hit"   # how a delay's warning looks (see battle.warn_cell)
	var tether: bool = false         # true = the target is an ally being helped (draw a tether, not a warning)
	var epoch: int = 0               # the caster's epoch when this started (see Fighter.epoch)
	var blocking: bool = false       # true = the enemy stands still until this attack ends
	var allow_dead: bool = false     # true = keeps running after the caster died (on_death)
	var start_cell: Vector2i = Vector2i(-99, -99)  # where the caster stood when it started (return)
	var obstacle = null              # the last obstacle this chain placed (for "until obstacle")

	func copy() -> Ctx:
		var c := Ctx.new()
		c.caster = caster
		c.color = color
		c.slot = slot
		c.cells = cells.duplicate()
		c.targets = targets.duplicate()
		c.targets_ready = targets_ready
		c.from_cells = from_cells
		c.implicit_self = implicit_self
		c.landing = landing
		c.cell_range = cell_range.duplicate()
		c.push_dir = push_dir
		c.pierce = pierce
		c.ignore_shield = ignore_shield
		c.melee = melee
		c.ground = ground
		c.rows = rows.duplicate()
		c.warn_style = warn_style
		c.tether = tether
		c.epoch = epoch
		c.blocking = blocking
		c.allow_dead = allow_dead
		c.start_cell = start_cell
		c.obstacle = obstacle
		return c


# ---------------------------------------------------------------- starting effects

## Plays a Skill: every section starts now, each from Eli.
func run_skill(skill: Dictionary, caster: Fighter, slot: int) -> void:
	for section in skill.get("sections", []):
		run_chain(section, _new_ctx(caster, skill.get("color", Color.WHITE), slot))


## Fires a weapon. charged = the held-then-released attack.
func run_weapon(weapon: Dictionary, caster: Fighter, charged: bool) -> void:
	var steps: Array = weapon["charged_steps"] if charged else weapon["tap_steps"]
	var color: Color = weapon["color"]
	if charged:
		color = color.lightened(0.4)
	var ctx := _new_ctx(caster, color, -1)
	# Mitch's rule: any melee attack on a frozen target is a "heavy hit".
	ctx.melee = String(weapon.get("type", "")) == "melee"
	run_chain(steps, ctx)


## Runs one enemy attack (the steps inside its every(...) or on_death trigger).
## blocking = the enemy stands still and starts no other attack until this one
## ends. landing = a panel the chain can call "landing" (on_move uses the panel
## the enemy just left). allow_dead = keep going even though the enemy has
## died (on_death summons).
## The runner, not the enemy, waits for the chain to finish: the runner lives
## as long as the battle, while an enemy can be removed mid-attack.
func run_enemy_attack(enemy: Enemy, steps: Array, blocking: bool, landing: Vector2i = NO_CELL, allow_dead: bool = false) -> void:
	var ctx := _new_ctx(enemy, enemy.attack_color, -1)
	ctx.blocking = blocking
	ctx.allow_dead = allow_dead
	if landing != NO_CELL:
		ctx.landing = landing
	var started_epoch: int = enemy.epoch
	if blocking:
		enemy.busy += 1
	await run_chain(steps, ctx)
	# A phase change resets busy itself, so only count down if this attack
	# belongs to the current phase.
	if blocking and is_instance_valid(enemy) and enemy.epoch == started_epoch:
		enemy.busy = maxi(enemy.busy - 1, 0)
		enemy.rest_time = Enemy.ATTACK_GAP


func _new_ctx(caster: Fighter, color: Color, slot: int) -> Ctx:
	var ctx := Ctx.new()
	ctx.caster = caster
	ctx.color = color
	ctx.slot = slot
	# Until a shape says otherwise, payloads land on the caster ("heal(40)").
	ctx.targets = [caster]
	ctx.targets_ready = true
	ctx.cells = []   # no panels picked yet
	ctx.epoch = caster.epoch
	ctx.start_cell = caster.cell
	return ctx


## A clean context for a wrapped chain that starts over from the caster
## (each shot of repeat(5 x 0.08s) aims from wherever the caster is now).
func _fresh_ctx(ctx: Ctx) -> Ctx:
	var fresh := _new_ctx(ctx.caster, ctx.color, ctx.slot)
	fresh.pierce = ctx.pierce
	fresh.ignore_shield = ctx.ignore_shield
	fresh.push_dir = ctx.push_dir
	fresh.melee = ctx.melee
	fresh.epoch = ctx.epoch
	fresh.blocking = ctx.blocking
	fresh.allow_dead = ctx.allow_dead
	fresh.start_cell = ctx.start_cell
	fresh.rows = ctx.rows.duplicate()
	return fresh


# ---------------------------------------------------------------- the main loop

## Runs steps[start..] in order. It can pause (delay, repeat), so it's a
## coroutine: callers that don't need to wait for it just call it without `await`.
func run_chain(steps: Array, ctx: Ctx, start: int = 0) -> void:
	if start == 0:
		_read_modifiers(steps, ctx)
	var prev_was_shape := false
	var i := start
	while i < steps.size():
		if not _still_valid(ctx):
			return
		var step: Dictionary = steps[i]
		var block: String = step["block"]

		if SHAPE_BLOCKS.has(block) or ENEMY_SHAPE_BLOCKS.has(block):
			_apply_shape(step, ctx, prev_was_shape)
			prev_was_shape = true
			i += 1
			continue
		prev_was_shape = false

		if block.begins_with("status:"):
			_apply_status(block.substr(7), step, ctx)
			i += 1
			continue

		match block:
			# ---- delivery
			"instant":
				pass
			"delay":
				var delay_time := EffectParser.arg_num(step, 0, 0.0)
				_telegraph(steps, i + 1, ctx, delay_time)
				_set_pose(ctx, "windup", delay_time)
				await _wait(delay_time)
				if _interrupted(ctx):
					return   # a stunned or sleeping enemy loses its attack
				if ctx.from_cells:
					ctx.targets_ready = false   # look again: who is standing there NOW?
			"projectile":
				_fire_projectile(step, steps, i + 1, ctx)
				return   # the rest of the chain runs when the shot hits someone
			"repeat":
				await _run_repeat(step, ctx)
				return   # repeat wraps the rest of the section
			"linger":
				await _run_linger(step, steps, i + 1, ctx)
				return   # linger re-runs the rest of the chain every tick
			"row_sweep":
				await _run_row_sweep(step, ctx)
				return   # row_sweep wraps the rest of the section
			"tell":
				var tell_time := EffectParser.arg_num(step, 0, 0.5)
				_set_pose(ctx, "windup", tell_time)
				await _wait(tell_time)
				if _interrupted(ctx):
					return
			"recover":
				var rest := EffectParser.arg_num(step, 0, 1.0)
				_set_pose(ctx, "recover", rest)
				await _wait(rest)
			"wait":
				await _wait_free(EffectParser.arg_num(step, 0, 1.0), ctx)

			# ---- payload
			"damage":
				_apply_damage(step, ctx)
			"heal":
				var heal_amount := int(EffectParser.arg_num(step, 0, 0.0))
				for t in _targets(ctx):
					t.heal(heal_amount)
					battle.spawn_text(t.position + Vector2(0, -40), "+%d" % heal_amount, Color(0.45, 1.0, 0.55))
			"shield":
				for t in _targets(ctx):
					t.add_shield(int(EffectParser.arg_num(step, 0, 0.0)), EffectParser.arg_num(step, 1, 5.0))
			"invuln":
				for t in _targets(ctx):
					t.invuln_time = maxf(t.invuln_time, EffectParser.arg_num(step, 0, 0.0))
			"cleanse":
				for t in _targets(ctx):
					t.cleanse()
			"knockback":
				var push_dist := int(EffectParser.arg_num(step, 0, 1.0))
				var slam := int(EffectParser.arg_num(step, 1, 0.0))
				for t in _hostile_targets(ctx):
					battle.push_fighter(t, push_dist * ctx.push_dir * _facing(ctx), slam, ctx.caster)
			"pull":
				var pull_dist := int(EffectParser.arg_num(step, 0, 1.0))
				for t in _hostile_targets(ctx):
					# Pulls only ever move along the target's own row, toward the caster.
					battle.push_fighter(t, -pull_dist * _facing(ctx), 0, ctx.caster)
			"die":
				# A Grubling bursting: the caster defeats itself.
				ctx.caster.lose_hp(ctx.caster.hp, ctx.color)
				return

			# ---- board
			"steal_columns":
				_steal_columns(step, ctx)
			"steal_panels":
				var took_any := false
				for cell in _panels_from_arg(EffectParser.arg_text(step, 0), ctx):
					if battle.claim_panel(cell, EffectParser.arg_num(step, 1, 10.0)):
						took_any = true
				if not took_any:
					_say(ctx, "no panel to claim")
			"crack":
				for cell in _panels_from_arg(EffectParser.arg_text(step, 0), ctx):
					battle.crack_panel(cell)
			"break":
				for cell in _panels_from_arg(EffectParser.arg_text(step, 0), ctx):
					battle.break_panel(cell, EffectParser.arg_num(step, 1, 0.0))
			"terrain":
				var terrain_type := EffectParser.arg_text(step, 0)
				var terrain_time := EffectParser.arg_num(step, 2, 10.0)
				for cell in _panels_from_arg(EffectParser.arg_text(step, 1), ctx):
					battle.set_terrain(cell, terrain_type, terrain_time)
			"obstacle":
				_place_obstacle(step, ctx)
			"summon":
				_summon(step, ctx)

			# ---- movement
			"dash":
				await _dash(step, ctx)
			"return":
				battle.return_fighter(ctx.caster, ctx.start_cell)

			# ---- Skill economy
			"redraw":
				battle.redraw_hand(int(EffectParser.arg_num(step, 0, 1.0)))
			"charges":
				pass   # read by the battle when the Skill is drawn (see Content)
			"overdrive":
				battle.start_overdrive(EffectParser.arg_num(step, 0, 4.0))
			"buff":
				# Only buff(skill_refill_rate, mult, s, already_recharging) is built.
				battle.boost_recharging_slots(EffectParser.arg_num(step, 1, 2.0), EffectParser.arg_num(step, 2, 4.0), ctx.slot)
			"copy_last_skill":
				_copy_last_skill(step, ctx)

			# ---- conditions and wrappers (they wrap the rest of the section)
			"chance":
				if randf() * 100.0 < EffectParser.arg_num(step, 0, 0.0):
					await run_chain(step.get("inner", []), ctx)
				return
			"if_range":
				await _run_if_range(step, ctx)
				return
			"if_loadout":
				if _loadout_ok(EffectParser.arg_text(step, 0), ctx):
					await run_chain(step.get("inner", []), ctx)
				return
			"per_loadout":
				var item_count: int = ctx.caster.count_affinity(EffectParser.arg_text(step, 0))
				for k in item_count:
					run_chain(step.get("inner", []), ctx.copy())
				return
			"charged":
				await run_chain(step.get("inner", []), ctx)
				return

			# ---- modifiers (already read by _read_modifiers)
			"pierce", "ignore_shield", "melee":
				pass
			"style":
				ctx.warn_style = EffectParser.arg_text(step, 0)
			"origin":
				# origin(back_edge): the hit comes from the far edge toward Eli,
				# so knockback pushes targets toward him.
				if EffectParser.arg_text(step, 0) == "back_edge":
					ctx.push_dir = -1
			_:
				# The loader already flags these rows, so this only shows up if
				# someone plays an unsupported row on purpose.
				push_warning("EffectRunner: block '%s' isn't built yet; skipped" % step.get("text", block))
		i += 1


## Some blocks change how the whole chain works no matter where they're written:
## "hitscan_row + damage(7) + pierce(1)" pierces even though pierce comes last.
func _read_modifiers(steps: Array, ctx: Ctx) -> void:
	for step in steps:
		match step["block"]:
			"pierce":
				ctx.pierce = int(EffectParser.arg_num(step, 0, 1.0))
			"ignore_shield":
				ctx.ignore_shield = true
			"melee":
				ctx.melee = true


## Should this chain keep going? It stops if the fight is over, the caster is
## gone or defeated (unless it's an on_death chain), or the caster's attacks
## were cancelled (a boss phase change raises its epoch).
func _still_valid(ctx: Ctx) -> bool:
	if battle == null or not battle.is_running():
		return false
	if not is_instance_valid(ctx.caster):
		return false
	if ctx.caster.epoch != ctx.epoch:
		return false
	return ctx.allow_dead or ctx.caster.hp > 0


## After an enemy's warning: a stunned or sleeping enemy loses the attack.
## (That's how Stun counters the Aegis Warden's shield tether.)
func _interrupted(ctx: Ctx) -> bool:
	if not _still_valid(ctx):
		return true
	if ctx.caster.team != Fighter.Team.ENEMY:
		return false
	return ctx.caster.has_status("stun") or ctx.caster.has_status("sleep")


## Waits a number of seconds. The timer is our child, so if the battle is
## restarted (and we're freed) the waiting chain simply stops.
func _wait(seconds: float) -> void:
	if seconds <= 0.0:
		return
	var timer := Timer.new()
	timer.one_shot = true
	timer.wait_time = seconds
	add_child(timer)
	timer.start()
	await timer.timeout
	timer.queue_free()


## wait(s): like a pause in the chain, but the enemy counts as free meanwhile,
## so it can keep moving (the Gloam blinking around while it's stealthed).
func _wait_free(seconds: float, ctx: Ctx) -> void:
	var enemy := ctx.caster as Enemy
	var started_epoch := ctx.epoch
	if ctx.blocking and enemy != null:
		enemy.busy = maxi(enemy.busy - 1, 0)
	await _wait(seconds)
	if ctx.blocking and is_instance_valid(enemy) and enemy.epoch == started_epoch:
		enemy.busy += 1


## Tells an enemy which pose to show (winding up, recovering). Eli ignores it.
func _set_pose(ctx: Ctx, pose_name: String, seconds: float) -> void:
	var enemy := ctx.caster as Enemy
	if enemy != null and seconds > 0.0:
		enemy.set_pose(pose_name, seconds)


# ---------------------------------------------------------------- telegraphs

## Before a delayed hit, show where it will land:
##   - an ally being helped: a tether line from the caster to it;
##   - picked panels: they blink (style "hit"), or show a lob shadow, a lane...;
##   - no panels, but a shot/dash comes next (enemies): the caster's row(s) light up.
func _telegraph(steps: Array, next_index: int, ctx: Ctx, seconds: float) -> void:
	if ctx.tether:
		for t in ctx.targets:
			if is_instance_valid(t):
				battle.add_tether(ctx.caster, t, seconds)
		return
	if not ctx.cells.is_empty():
		for cell in ctx.cells:
			battle.warn_cell(cell, seconds, ctx.warn_style, ctx.caster)
		return
	if ctx.caster.team == Fighter.Team.ENEMY and _chain_has(steps, next_index, LANE_BLOCKS):
		var lane_rows: Array = ctx.rows if not ctx.rows.is_empty() else [ctx.caster.cell.y]
		for r in lane_rows:
			for cell in _lane_cells(ctx.caster, int(r)):
				battle.warn_cell(cell, seconds, "lane", ctx.caster)


## True if steps[from..] (or anything they wrap) uses one of these blocks.
func _chain_has(steps: Array, from: int, names: Array) -> bool:
	for k in range(from, steps.size()):
		var step: Dictionary = steps[k]
		if names.has(step["block"]):
			return true
		if step.has("inner") and _chain_has(step["inner"], 0, names):
			return true
	return false


## The panels in front of a fighter in one row (where its shot would fly).
func _lane_cells(caster: Fighter, row: int) -> Array:
	var cells: Array = []
	var dir := 1 if caster.team == Fighter.Team.PLAYER else -1
	var x := caster.cell.x + dir
	while x >= 0 and x < Grid.COLS:
		cells.append(Vector2i(x, row))
		x += dir
	return cells


# ---------------------------------------------------------------- targets

## Fighters the payload affects. If the shape picked panels, this looks up who
## is standing on them (enemies of the caster) the first time it's asked.
func _targets(ctx: Ctx) -> Array:
	if not ctx.targets_ready:
		var found: Array = []
		for cell in ctx.cells:
			var f: Fighter = battle.fighter_at(cell)
			if f != null and f.team != ctx.caster.team:
				found.append(f)
		ctx.targets = found
		ctx.targets_ready = true
	var alive: Array = []
	for f in ctx.targets:
		if is_instance_valid(f) and f.hp > 0:
			alive.append(f)
	return alive


## Like _targets, but never the caster by default: damage with no shape hits nobody.
func _hostile_targets(ctx: Ctx) -> Array:
	if ctx.implicit_self:
		return []
	return _targets(ctx)


## +1 for Eli (he faces right), -1 for enemies (they face left).
func _facing(ctx: Ctx) -> int:
	return 1 if ctx.caster.team == Fighter.Team.PLAYER else -1


func _say(ctx: Ctx, text: String) -> void:
	battle.spawn_text(ctx.caster.position + Vector2(0, -40), text, ctx.color)


## Eli, wherever he is (for enemies aiming at=eli). null if he's gone.
func _eli() -> Fighter:
	var p: Fighter = battle.player
	if p != null and is_instance_valid(p) and p.hp > 0:
		return p
	return null


# ---------------------------------------------------------------- shapes

func _apply_shape(step: Dictionary, ctx: Ctx, add_to_previous: bool) -> void:
	var block: String = step["block"]
	ctx.implicit_self = false
	ctx.tether = false
	var origin: Vector2i = ctx.caster.cell
	var dir := _facing(ctx)
	match block:
		"hitscan_row":
			_hitscan(ctx)
			return
		"self":
			ctx.targets = [ctx.caster]
			ctx.targets_ready = true
			ctx.from_cells = false
			ctx.cells = [ctx.caster.cell]
			return
		"all_enemies":
			var foes: Array = []
			for f in battle.get_fighters():
				if f.hp > 0 and f.team != ctx.caster.team:
					foes.append(f)
			ctx.targets = foes
			ctx.targets_ready = true
			ctx.from_cells = false
			ctx.cells = foes.map(func(f): return f.cell)
			return
		"ally_lowest_hp":
			var ally := _lowest_hp_ally(ctx.caster)
			ctx.targets = [ally]
			ctx.targets_ready = true
			ctx.from_cells = false
			ctx.cells = [ally.cell]
			ctx.tether = ally != ctx.caster   # draw a tether to it while the delay runs
			return

	# Lobs (and shapes added to a lob) show a shadow; row lanes show a lane.
	var style := "hit"
	if block == "lob":
		style = "shadow"
	elif block == "rows":
		style = "lane"
	if add_to_previous and ctx.from_cells and ctx.warn_style == "shadow":
		style = "shadow"

	var cells: Array = []
	ctx.cell_range = {}
	match block:
		"tiles_ahead":
			var tile_count := int(EffectParser.arg_num(step, 0, 1.0))
			for k in range(1, tile_count + 1):
				var tile := origin + Vector2i(k * dir, 0)
				cells.append(tile)
				ctx.cell_range[tile] = k
		"lob":
			# lob(3 ahead) lands 3 panels ahead; lob(at=eli) on Eli's panel.
			var lob_text := EffectParser.all_args_text(step)
			var lob_anchor := anchor_kind(lob_text)
			if lob_anchor != "" and lob_anchor != "ahead":
				cells = _anchor_cells(lob_text, ctx)
			else:
				cells.append(origin + Vector2i(_ahead_count(lob_text) * dir, 0))
		"column":
			# column(3 ahead), column(at=eli) or column(col 2).
			var col_text := EffectParser.all_args_text(step)
			var col := origin.x + _ahead_count(col_text) * dir
			var col_anchor := anchor_kind(col_text)
			if col_anchor == "eli" or col_anchor == "col":
				var anchored := _anchor_cells(col_text, ctx)
				if anchored.is_empty():
					col = -1
				else:
					col = anchored[0].x
			for y in Grid.ROWS:
				cells.append(Vector2i(col, y))
			ctx.landing = Vector2i(col, origin.y)
		"row_pierce":
			var row_cell := origin + Vector2i(dir, 0)
			while Grid.in_bounds(row_cell):
				cells.append(row_cell)
				row_cell.x += dir
		"area":
			var radius := int(EffectParser.arg_num(step, 0, 1.0))
			var centers := _anchor_cells(EffectParser.arg_text(step, 1), ctx)
			for center in centers:
				for dx in range(-radius, radius + 1):
					for dy in range(-radius, radius + 1):
						cells.append(center + Vector2i(dx, dy))
			if not centers.is_empty():
				ctx.landing = centers[0]
		"enemy_side_random":
			# Random panels on the OTHER side: the enemies' side for Eli, Eli's
			# side for an enemy (blocks are always relative to the caster).
			var wanted_zone: int = Grid.Zone.ENEMY if ctx.caster.team == Fighter.Team.PLAYER else Grid.Zone.PLAYER
			var options: Array = []
			for x in Grid.COLS:
				for y in Grid.ROWS:
					var panel := Vector2i(x, y)
					if battle.zone_at(panel) == wanted_zone and not battle.is_broken(panel):
						options.append(panel)
			options.shuffle()
			var pick_count := int(EffectParser.arg_num(step, 0, 1.0))
			cells = options.slice(0, pick_count)
		"shape":
			cells = _shape_cells(step, ctx)
		"rows":
			ctx.rows = _pick_rows(EffectParser.all_args_text(step), ctx)
			for r in ctx.rows:
				cells.append_array(_lane_cells(ctx.caster, int(r)))
		"row":
			cells = _row_cells(EffectParser.all_args_text(step), ctx)
		"panels":
			cells = battle.panels_matching(EffectParser.arg_text(step, 0))

	# Keep only real panels, without duplicates.
	var clean: Array = []
	for c in cells:
		if Grid.in_bounds(c) and not clean.has(c):
			clean.append(c)
	if add_to_previous and ctx.from_cells:
		for c in ctx.cells:
			if not clean.has(c):
				clean.append(c)
	ctx.cells = clean
	ctx.targets_ready = false
	ctx.from_cells = true
	ctx.warn_style = style
	# lob / single random panel: that's the "landing" point for later steps.
	if (block == "lob" or block == "enemy_side_random" or block == "tiles_ahead") and not clean.is_empty():
		ctx.landing = clean[clean.size() - 1] if block == "tiles_ahead" else clean[0]


## Instantly hits the first fighter of the other side in the caster's row (more with pierce).
func _hitscan(ctx: Ctx) -> void:
	var caster := ctx.caster
	var dir := _facing(ctx)
	var hits: Array = []
	var c := caster.cell + Vector2i(dir, 0)
	var end_cell := Vector2i(Grid.COLS if dir > 0 else -1, caster.cell.y)
	while Grid.in_bounds(c):
		var f: Fighter = battle.fighter_at(c)
		# Stealth: row shots pass right through.
		if f != null and f.team != caster.team and not f.has_status("stealth"):
			hits.append(f)
			end_cell = c
			if hits.size() > ctx.pierce:
				break
		c.x += dir
	if caster.is_blind():
		hits = []   # Blind: ranged shots miss
		end_cell = Vector2i(Grid.COLS if dir > 0 else -1, caster.cell.y)
		_say(ctx, "miss")
	battle.add_beam(caster.position + Vector2(10 * dir, Grid.SHOT_Y), Grid.cell_center(end_cell) + Vector2(0, Grid.SHOT_Y), ctx.color)
	ctx.targets = hits
	ctx.targets_ready = true
	ctx.from_cells = false
	ctx.cells = hits.map(func(f): return f.cell)
	ctx.landing = hits[0].cell if not hits.is_empty() else NO_CELL


## Named patterns: "3 tall", "2 tall", "3 wide", "cross", "X", "2x2",
## "row from N ahead to edge", "row of N from back edge".
## Centred on an anchor (default: 1 panel ahead).
func _shape_cells(step: Dictionary, ctx: Ctx) -> Array:
	var text := EffectParser.all_args_text(step)
	var pattern := shape_pattern(text)
	var origin: Vector2i = ctx.caster.cell
	var dir := _facing(ctx)
	var cells: Array = []
	if pattern == "row_to_edge":
		var c := origin + Vector2i(_ahead_count(text) * dir, 0)
		while Grid.in_bounds(c):
			cells.append(c)
			c.x += dir
		return cells
	if pattern == "row_of":
		var back_col := Grid.COLS - 1 if dir > 0 else 0
		var n := int(EffectParser.num(text.substr(text.find("row of")), 3.0))
		for k in n:
			cells.append(Vector2i(back_col - k * dir, origin.y))
		return cells

	var centers := _anchor_cells(text, ctx)
	if anchor_kind(text) == "":
		centers = [origin + Vector2i(dir, 0)]   # no anchor named: right in front of the caster
	var offsets: Array = []
	match pattern:
		"tall3":
			offsets = [Vector2i(0, -1), Vector2i(0, 0), Vector2i(0, 1)]
		"wide3":
			offsets = [Vector2i(-1, 0), Vector2i(0, 0), Vector2i(1, 0)]
		"cross":
			offsets = [Vector2i(0, 0), Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
		"x":
			offsets = [Vector2i(0, 0), Vector2i(1, 1), Vector2i(-1, -1), Vector2i(1, -1), Vector2i(-1, 1)]
		"tall2":
			# The panel plus the one above OR below it (picked at random, kept on the board).
			var up_down: Array = [-1, 1]
			up_down.shuffle()
			var extra: int = up_down[0]
			if not centers.is_empty():
				var row: int = centers[0].y
				if row + extra < 0 or row + extra >= Grid.ROWS:
					extra = -extra
			offsets = [Vector2i(0, 0), Vector2i(0, extra)]
		"sq2":
			offsets = _square_offsets(centers, ctx)
	for center in centers:
		for off in offsets:
			cells.append(center + off)
	return cells


## A 2x2 square that includes the centre panel: one of the 4 possible squares,
## picked at random, kept on the board and (if it can be) on the target's side.
func _square_offsets(centers: Array, ctx: Ctx) -> Array:
	if centers.is_empty():
		return []
	var center: Vector2i = centers[0]
	var good: Array = []
	var fallback: Array = []
	for corner in [Vector2i(0, 0), Vector2i(-1, 0), Vector2i(0, -1), Vector2i(-1, -1)]:
		var offs: Array = []
		var on_board := true
		var on_their_side := true
		for d in [Vector2i(0, 0), Vector2i(1, 0), Vector2i(0, 1), Vector2i(1, 1)]:
			var off: Vector2i = corner + d
			var c: Vector2i = center + off
			offs.append(off)
			if not Grid.in_bounds(c):
				on_board = false
			elif ctx.caster.team == Fighter.Team.ENEMY and c.x > Grid.PLAYER_MAX_COL - 2:
				on_their_side = false   # spills past column 2 (Eli's own columns)
		if on_board:
			fallback.append(offs)
			if on_their_side:
				good.append(offs)
	var pool: Array = good if not good.is_empty() else fallback
	if pool.is_empty():
		return [Vector2i(0, 0)]
	return pool.pick_random()


## Which named pattern a shape's text asks for ("" = not built yet).
static func shape_pattern(text: String) -> String:
	var t := text.to_lower()
	if t.contains("row from") and t.contains("edge"):
		return "row_to_edge"
	if t.contains("row of"):
		return "row_of"
	if t.contains("3 tall"):
		return "tall3"
	if t.contains("2 tall"):
		return "tall2"
	if t.contains("3 wide"):
		return "wide3"
	if t.contains("2x2"):
		return "sq2"
	if t.begins_with("cross"):
		return "cross"
	if t == "x" or t.begins_with("x,") or t.begins_with("x "):
		return "x"
	return ""


## rows(...): which rows a projectile volley covers.
##   "own" = the caster's row; "all" = every row;
##   "3 around" = its row and the ones above and below (shifted at the board
##   edge, so it's always 3 rows and one row stays safe);
##   "2 toward eli" = its row and the next row toward Eli.
func _pick_rows(text: String, ctx: Ctx) -> Array:
	var y: int = ctx.caster.cell.y
	if text.contains("all"):
		return range(Grid.ROWS)
	if text.contains("around"):
		var top := clampi(y - 1, 0, Grid.ROWS - 3)
		return [top, top + 1, top + 2]
	if text.contains("toward"):
		var other := y + 1
		var eli := _eli()
		if eli != null and eli.cell.y < y:
			other = y - 1
		if other < 0 or other >= Grid.ROWS:
			other = y - (other - y)   # flip to the other side at the board edge
		return [y, other]
	return [y]


## row(at=eli, cols 0-2): part of one row. Without "cols", every panel in
## front of the caster.
func _row_cells(text: String, ctx: Ctx) -> Array:
	var row: int = ctx.caster.cell.y
	if anchor_kind(text) == "eli":
		var eli := _eli()
		if eli == null:
			return []
		row = eli.cell.y
	var cells: Array = []
	var range_cols := _cols_range(text)
	if range_cols.x >= 0:
		for x in range(range_cols.x, range_cols.y + 1):
			cells.append(Vector2i(x, row))
		return cells
	var dir := _facing(ctx)
	var x := ctx.caster.cell.x + dir
	while x >= 0 and x < Grid.COLS:
		cells.append(Vector2i(x, row))
		x += dir
	return cells


static var _cols_regex: RegEx = null


## "cols 0-2" -> Vector2i(0, 2), "cols 3" -> Vector2i(3, 3). (-1, -1) if missing.
## Only the plural "cols" counts: "col 3" means one panel (see anchor_kind).
static func _cols_range(text: String) -> Vector2i:
	if _cols_regex == null:
		_cols_regex = RegEx.new()
		_cols_regex.compile("\\bcols\\s*(\\d)(\\s*-\\s*(\\d))?")
	var m := _cols_regex.search(text)
	if m == null:
		return Vector2i(-1, -1)
	var a := m.get_string(1).to_int()
	var b := a
	if m.get_string(3) != "":
		b = m.get_string(3).to_int()
	return Vector2i(mini(a, b), maxi(a, b))


## The ally with the lowest share of its HP left (the caster itself if it has
## no living allies). Objects (pylons, crates) don't count.
func _lowest_hp_ally(caster: Fighter) -> Fighter:
	var best: Fighter = caster
	var best_ratio := 2.0
	for f in battle.get_fighters():
		if f == caster or f.hp <= 0 or f.is_object or f.team != caster.team:
			continue
		var ratio := float(f.hp) / float(maxi(f.max_hp, 1))
		if ratio < best_ratio:
			best_ratio = ratio
			best = f
	return best


# ---------------------------------------------------------------- anchors and panels
# Words the sheets use to say WHERE something happens.

static var _col_anchor_regex: RegEx = null


## What kind of place some text refers to ("" = not understood).
static func anchor_kind(text: String) -> String:
	var t := text.to_lower()
	# Enemies aim at Eli: "at=eli" / "at eli".
	if t.contains("at=eli") or t.contains("at eli"):
		return "eli"
	if t.contains("first enemy-side panel") or t.contains("first enemy panel"):
		return "first_enemy_panel"
	if t.contains("enemy front column"):
		return "enemy_front_column"
	if t.contains("nearest enemy"):
		return "nearest_enemy"
	if t.contains("back column") or t.contains("back edge"):
		return "back_edge"
	# "col 3": column 3, in the caster's row.
	if _col_anchor_regex == null:
		_col_anchor_regex = RegEx.new()
		_col_anchor_regex.compile("\\bcol(umn)?\\s*\\d")
	if _col_anchor_regex.search(t) != null:
		return "col"
	if t.contains("landing") or t.contains("its panel"):
		return "landing"
	if t.contains("target"):
		return "target"
	if t.contains("self") or t.contains("your panel"):
		return "self"
	if t.contains("ahead") or t.contains("in front"):
		return "ahead"
	return ""


static var _ahead_regex: RegEx = null


## "3 ahead" -> 3, "in front" -> 1, "-2 ahead" -> -2. Defaults to 1.
static func _ahead_count(text: String) -> int:
	if _ahead_regex == null:
		_ahead_regex = RegEx.new()
		_ahead_regex.compile("(-?\\d+)\\s*ahead")
	var m := _ahead_regex.search(text)
	if m != null:
		return m.get_string(1).to_int()
	return 1


## The panel(s) an anchor phrase points at, right now.
func _anchor_cells(text: String, ctx: Ctx) -> Array:
	var origin: Vector2i = ctx.caster.cell
	var dir := _facing(ctx)
	match anchor_kind(text):
		"eli":
			var eli := _eli()
			return [eli.cell] if eli != null else []
		"col":
			# "col 3" -> column 3 in the caster's row.
			var col_num := int(EffectParser.num(text.substr(text.find("col")), 0.0))
			return [Vector2i(col_num, origin.y)]
		"ahead":
			return [origin + Vector2i(_ahead_count(text) * dir, 0)]
		"self":
			return [origin]
		"landing":
			return [ctx.landing] if ctx.landing != NO_CELL else []
		"target":
			var target_cells: Array = []
			for t in _hostile_targets(ctx):
				target_cells.append(t.cell)
			# If the first hit already defeated the target, use the panel it
			# was hit on, so splash damage (Scatter Shell) still goes off.
			if target_cells.is_empty() and ctx.landing != NO_CELL and not ctx.implicit_self:
				target_cells.append(ctx.landing)
			return target_cells
		"nearest_enemy":
			var nearest = null
			var best := 9999
			for f in battle.get_fighters():
				if f.hp > 0 and f.team != ctx.caster.team and not f.is_object:
					var d: int = absi(f.cell.x - origin.x) + absi(f.cell.y - origin.y)
					if d < best:
						best = d
						nearest = f
			return [nearest.cell] if nearest != null else []
		"back_edge":
			return [Vector2i(Grid.COLS - 1 if dir > 0 else 0, origin.y)]
		"first_enemy_panel":
			var scan := origin + Vector2i(dir, 0)
			while Grid.in_bounds(scan):
				if battle.zone_at(scan) == Grid.Zone.ENEMY:
					return [scan]
				scan.x += dir
			return []
		"enemy_front_column":
			# The enemy-owned column closest to Eli.
			var x := origin.x + dir
			while x >= 0 and x < Grid.COLS:
				if battle.column_owner[x] == Grid.Zone.ENEMY:
					var col: Array = []
					for y in Grid.ROWS:
						col.append(Vector2i(x, y))
					return col
				x += dir
			return []
	return []


## Panels for board blocks: crack(enemy front column), break(tiles_ahead(3), 20s),
## terrain(ice, area(1, 4 ahead), 10s)... The argument can be a shape block,
## an anchor phrase, or empty (= the current shape's panels).
func _panels_from_arg(text: String, ctx: Ctx) -> Array:
	var t := text.strip_edges()
	if t == "":
		return ctx.cells.duplicate()
	if EffectParser.looks_like_block(t):
		var sub := EffectParser.parse_block(t)
		var scratch := ctx.copy()
		_apply_shape(sub, scratch, false)
		return scratch.cells
	var cells: Array = []
	for c in _anchor_cells(t, ctx):
		if Grid.in_bounds(c):
			cells.append(c)
	return cells


# ---------------------------------------------------------------- payloads

func _apply_damage(step: Dictionary, ctx: Ctx) -> void:
	var amount := int(EffectParser.arg_num(step, 0, 0.0))
	if ctx.from_cells:
		for cell in ctx.cells:
			battle.flash_cell(cell, ctx.color)
	for t in _hostile_targets(ctx):
		if t == ctx.caster:
			t.take_damage(amount)   # "self + damage(8)": an HP cost, not an attack
		else:
			# kind "melee" lets a melee hit shatter Freeze; "ground" is an enemy
			# shot along the floor (see Fighter.take_damage and Ground Greaves).
			var hit_kind := ""
			if ctx.melee:
				hit_kind = "melee"
			elif ctx.ground:
				hit_kind = "ground"
			battle.deal_hit(t, amount, ctx.caster, hit_kind, ctx.ignore_shield)


func _apply_status(status_name: String, step: Dictionary, ctx: Ctx) -> void:
	if not STATUS_PARAMS.has(status_name):
		push_warning("EffectRunner: status '%s' isn't built yet; skipped" % status_name)
		return
	var params := status_params(status_name, step)
	var targets: Array = _targets(ctx) if HELPFUL_STATUSES.has(status_name) else _hostile_targets(ctx)
	for t in targets:
		t.add_status(status_name, params)


## Turns status arguments into named numbers: status:slow(20%, 1s) -> {pct = 0.2, time = 1}.
static func status_params(status_name: String, step: Dictionary) -> Dictionary:
	var keys: Array = STATUS_PARAMS[status_name]
	var params: Dictionary = {}
	for k in keys.size():
		var text := EffectParser.arg_text(step, k)
		if text == "":
			continue
		var key: String = keys[k]
		var value := EffectParser.num(text, 0.0)
		if key == "pct" and (text.contains("%") or value > 1.0):
			value /= 100.0   # "25%" -> 0.25
		params[key] = value
	return params


static var _to_col_regex: RegEx = null


## dash(n): move n panels ahead (negative = back). Enemies also use
## dash(to col 3) and dash(to front) ("as far toward Eli as it may go"),
## with an optional second number: seconds per panel, so the dash is visible.
## A dash stops at the first fighter, obstacle or panel the caster can't use.
func _dash(step: Dictionary, ctx: Ctx) -> void:
	var caster := ctx.caster
	if caster.has_status("ground") or not caster.can_step():
		_say(ctx, "can't dash")
		return
	var text := EffectParser.arg_text(step, 0)
	var step_time := EffectParser.arg_num(step, 1, 0.0)
	var step_dir := Vector2i.ZERO
	var distance := 0
	if text.contains("front"):
		step_dir = Vector2i(_facing(ctx), 0)
		distance = Grid.COLS
	elif text.contains("col"):
		if _to_col_regex == null:
			_to_col_regex = RegEx.new()
			_to_col_regex.compile("col(umn)?\\s*(\\d)")
		var m := _to_col_regex.search(text)
		var target_col: int = m.get_string(2).to_int() if m != null else caster.cell.x
		step_dir = Vector2i(signi(target_col - caster.cell.x), 0)
		distance = absi(target_col - caster.cell.x)
	else:
		var n := int(EffectParser.num(text, 1.0))
		step_dir = Vector2i(signi(n) * _facing(ctx), 0)
		distance = absi(n)
	for k in distance:
		if not caster.move_to(caster.cell + step_dir):
			break
		if step_time > 0.0:
			await _wait(step_time)
			if not _still_valid(ctx):
				return


func _copy_last_skill(step: Dictionary, ctx: Ctx) -> void:
	# "copy_last_skill(common only)" -> only Skills of that rarity count.
	var words := EffectParser.arg_text(step, 0).split(" ", false)
	var rarity: String = words[0] if words.size() > 0 else ""
	var skill: Dictionary = battle.find_recent_skill(rarity)
	if skill.is_empty():
		_say(ctx, "nothing to copy")
		return
	_say(ctx, skill["name"])
	run_skill(skill, ctx.caster, ctx.slot)


# ---------------------------------------------------------------- board helpers

## steal_columns for Eli uses the Area Steal rule (battle.steal_area).
## For an enemy: steal_columns(deny, 3-4, 6s, until obstacle) takes neutral
## columns for the enemy side; steal_columns(claim, 2, 8s) turns one of Eli's
## columns neutral. "until obstacle" ends it early when this chain's last
## obstacle (a pylon, a beacon) is destroyed.
func _steal_columns(step: Dictionary, ctx: Ctx) -> void:
	if ctx.caster.team == Fighter.Team.PLAYER:
		var steal_time := EffectParser.num(EffectParser.all_args_text(step), 12.0)
		if not battle.steal_area(steal_time):
			_say(ctx, "no ground to take")
		return
	var mode := EffectParser.arg_text(step, 0)
	var cols_text := EffectParser.arg_text(step, 1)
	var cols: Array = []
	var parts := cols_text.split("-")
	var first := int(EffectParser.num(parts[0], -1.0))
	var last := int(EffectParser.num(parts[1], float(first))) if parts.size() > 1 else first
	for c in range(first, last + 1):
		if c >= 0 and c < Grid.COLS:
			cols.append(c)
	var seconds := EffectParser.arg_num(step, 2, 6.0)
	var linked = ctx.obstacle if EffectParser.all_args_text(step).contains("until") else null
	battle.enemy_steal(cols, mode == "claim", seconds, linked)


## obstacle(hp, panel, s, ally, max n): puts a block on the board.
##   - Normally a neutral object: everyone's attacks hit it, so it blocks shots
##     both ways (Scrap Wall, the Repossessor's crates).
##   - "ally": it belongs to the caster's side, so the caster's own shots pass
##     it (the Picket's pylon, the Repossessor's beacon).
##   - "col 3": if that panel is taken, another free panel in column 3 is used.
##   - "max 2": at most 2 of this caster's obstacles at once.
##   - s = seconds before it crumbles (0 or missing = stays until destroyed).
func _place_obstacle(step: Dictionary, ctx: Ctx) -> void:
	var obstacle_hp := int(EffectParser.arg_num(step, 0, 20.0))
	var where := EffectParser.arg_text(step, 1)
	var seconds := EffectParser.arg_num(step, 2, 0.0)
	var all_text := EffectParser.all_args_text(step)
	var is_ally := all_text.contains("ally")
	var max_count := 0
	var max_at := all_text.find("max")
	if max_at >= 0:
		max_count = int(EffectParser.num(all_text.substr(max_at), 0.0))
	if max_count > 0 and battle.count_obstacles(ctx.caster) >= max_count:
		return
	var options: Array = _panels_from_arg(where, ctx)
	if anchor_kind(where) == "col" and not options.is_empty():
		# Any free panel in that column, nearest to the caster's row first.
		var col: int = options[0].x
		options = []
		for y in Grid.ROWS:
			options.append(Vector2i(col, y))
		var row: int = ctx.caster.cell.y
		options.sort_custom(func(a, b): return absi(a.y - row) < absi(b.y - row))
	for cell in options:
		if Grid.in_bounds(cell) and battle.fighter_at(cell) == null and not battle.is_broken(cell):
			var team: Fighter.Team = ctx.caster.team if is_ally else Fighter.Team.OBJECT
			ctx.obstacle = battle.spawn_obstacle(cell, obstacle_hp, seconds, team, ctx.caster)
			return


## summon(id, count, where, max n): an enemy brings in other enemies.
##   where: "beside" (next to the caster), "col 5" (a free panel in column 5),
##   or "random" (any free panel it may stand on). "max 2" caps how many of the
##   caster's summons may be alive at once.
func _summon(step: Dictionary, ctx: Ctx) -> void:
	var enemy_id := EffectParser.arg_text(step, 0)
	var count := int(EffectParser.arg_num(step, 1, 1.0))
	var where := EffectParser.arg_text(step, 2)
	var all_text := EffectParser.all_args_text(step)
	var max_alive := 0
	var max_at := all_text.find("max")
	if max_at >= 0:
		max_alive = int(EffectParser.num(all_text.substr(max_at), 0.0))
	for k in count:
		if max_alive > 0 and battle.count_summons(ctx.caster) >= max_alive:
			return
		battle.summon_enemy(enemy_id, ctx.caster, where)


# ---------------------------------------------------------------- delivery and wrappers

## projectile(speed, pierce): a shot travels down the caster's row (or each row
## picked by rows(...)). Whoever it touches gets the rest of the chain.
## A piercing shot over several rows is one tall wave; otherwise each row gets
## its own shot.
func _fire_projectile(step: Dictionary, steps: Array, next_index: int, ctx: Ctx) -> void:
	var speed_text := EffectParser.arg_text(step, 0)
	var speed: float = PROJECTILE_SPEEDS.get(speed_text, EffectParser.num(speed_text, 140.0))
	var pierce_text := EffectParser.arg_text(step, 1)
	var pierce := pierce_text != "" and pierce_text != "0" and not pierce_text.begins_with("no")
	var on_hit := func(target: Fighter) -> void:
		_continue_after_hit(steps, next_index, ctx, target)
	var shot_rows: Array = ctx.rows.duplicate()
	if shot_rows.is_empty():
		shot_rows = [ctx.caster.cell.y]
	if pierce or shot_rows.size() == 1:
		battle.spawn_shot(ctx.caster, 0, shot_rows, speed, pierce, ctx.color, on_hit)
	else:
		for r in shot_rows:
			battle.spawn_shot(ctx.caster, 0, [r], speed, pierce, ctx.color, on_hit)


func _continue_after_hit(steps: Array, next_index: int, ctx: Ctx, target: Fighter) -> void:
	# The rest of the chain reads the shooter (its team, its position), so if
	# the shooter node no longer exists at all, the shot just fizzles.
	# (Defeated enemies are only hidden, not freed, so this is a safety net.)
	if not is_instance_valid(target) or not is_instance_valid(ctx.caster):
		return
	var hit := ctx.copy()
	hit.implicit_self = false
	hit.targets = [target]
	hit.targets_ready = true
	hit.from_cells = false
	hit.cells = [target.cell]
	hit.landing = target.cell
	# Enemy shots run along the floor (Ground Greaves soften them).
	hit.ground = ctx.caster.team == Fighter.Team.ENEMY
	# The shot is already flying: let it land even if its shooter just died.
	hit.allow_dead = true
	run_chain(steps, hit, next_index)


## repeat(5 x 0.08s): the wrapped steps run 5 times, 0.08s apart, each aimed
## from wherever the caster is at that moment.
func _run_repeat(step: Dictionary, ctx: Ctx) -> void:
	var text := EffectParser.all_args_text(step)   # "5 x 0.08s"
	var parts := text.split("x")
	var count := int(EffectParser.num(parts[0], 1.0))
	var interval := EffectParser.num(parts[1], 0.0) if parts.size() > 1 else 0.0
	for k in count:
		if not _still_valid(ctx):
			return
		run_chain(step.get("inner", []), _fresh_ctx(ctx))
		if k < count - 1:
			await _wait(interval)


## row_sweep(first, gap, skip n): paints the rows one at a time (top to bottom,
## then bottom to top on the next volley) and runs the wrapped steps (a shot)
## down each row. The first row warns for `first` seconds, the next ones for
## `gap` seconds each. n random rows (default 1) are skipped and shown green
## from the start, so there's always a safe row (Strafer, Facsimile's Rail Sweep).
func _run_row_sweep(step: Dictionary, ctx: Ctx) -> void:
	var first := EffectParser.arg_num(step, 0, 0.6)
	var gap := EffectParser.arg_num(step, 1, 0.4)
	var skip := 1
	var all_text := EffectParser.all_args_text(step)
	if all_text.contains("skip"):
		skip = int(EffectParser.num(all_text.substr(all_text.find("skip")), 1.0))
	var order: Array = range(Grid.ROWS)
	var enemy := ctx.caster as Enemy
	if enemy != null:
		if enemy.sweep_upward:
			order.reverse()
		enemy.sweep_upward = not enemy.sweep_upward
	var safe: Array = range(Grid.ROWS)
	safe.shuffle()
	safe = safe.slice(0, skip)
	var total := first + gap * float(Grid.ROWS)
	for r in safe:
		for cell in _lane_cells(ctx.caster, int(r)):
			battle.warn_cell(cell, total, "safe", ctx.caster)
	var k := 0
	for r in order:
		if safe.has(r):
			continue
		var warn_time := first if k == 0 else gap
		for cell in _lane_cells(ctx.caster, int(r)):
			battle.warn_cell(cell, warn_time, "lane", ctx.caster)
		_set_pose(ctx, "windup", warn_time)
		await _wait(warn_time)
		if _interrupted(ctx):
			return
		var row_ctx := _fresh_ctx(ctx)
		row_ctx.rows = [r]
		run_chain(step.get("inner", []), row_ctx)
		k += 1


## linger(4s, 0.5s): the rest of the chain hits the same panels every 0.5s for 4s.
func _run_linger(step: Dictionary, steps: Array, next_index: int, ctx: Ctx) -> void:
	var duration := EffectParser.arg_num(step, 0, 1.0)
	var tick := maxf(EffectParser.arg_num(step, 1, 0.5), 0.1)
	battle.add_field(ctx.cells, duration, ctx.color)
	var ticks := maxi(roundi(duration / tick), 1)
	for k in ticks:
		if not _still_valid(ctx):
			return
		var tick_ctx := ctx.copy()
		tick_ctx.targets_ready = not tick_ctx.from_cells   # re-check who's standing there
		run_chain(steps, tick_ctx, next_index)
		await _wait(tick)


## if_range(3): the wrapped steps only affect targets hit on the 3rd panel.
func _run_if_range(step: Dictionary, ctx: Ctx) -> void:
	var wanted := int(EffectParser.arg_num(step, 0, 1.0))
	var sub := ctx.copy()
	var picked: Array = []
	for t in _hostile_targets(ctx):
		if int(ctx.cell_range.get(t.cell, -1)) == wanted:
			picked.append(t)
	sub.targets = picked
	sub.targets_ready = true
	sub.from_cells = false
	await run_chain(step.get("inner", []), sub)


## "tech>=4" -> does the caster wear at least 4 tech items?
func _loadout_ok(text: String, ctx: Ctx) -> bool:
	var parts := text.split(">=")
	if parts.size() != 2:
		return false
	return ctx.caster.count_affinity(parts[0].strip_edges()) >= parts[1].strip_edges().to_int()


# ---------------------------------------------------------------- support checks
# Used by Content when loading, so unsupported rows are known up front.

## Every reason these sections can't run yet (empty Array = fully supported).
## allow_enemy_blocks = true when checking an enemy's attacks (they may also
## use ENEMY_SHAPE_BLOCKS and ENEMY_BLOCKS).
static func find_unsupported(sections: Array, allow_enemy_blocks: bool = false) -> Array:
	var reasons: Array = []
	for section in sections:
		_check_steps(section, reasons, allow_enemy_blocks)
	return reasons


static func _check_steps(steps: Array, reasons: Array, allow_enemy_blocks: bool) -> void:
	for step in steps:
		var block: String = step["block"]
		var problem := ""
		var enemy_block := ENEMY_SHAPE_BLOCKS.has(block) or ENEMY_BLOCKS.has(block)
		if block.begins_with("status:"):
			var status_name := block.substr(7)
			if not STATUS_PARAMS.has(status_name):
				problem = "%s not built yet" % block
			else:
				# A status with no time would never wear off (fighter.gd treats a
				# missing time as "forever", which only Mark is meant to use).
				var time_index: int = STATUS_PARAMS[status_name].find("time")
				if time_index >= 0 and EffectParser.arg_text(step, time_index) == "":
					problem = "%s is missing its time" % step.get("text", block)
		elif enemy_block and not allow_enemy_blocks:
			problem = "block '%s' is only built for enemies so far" % block
		elif not (SHAPE_BLOCKS.has(block) or DELIVERY_BLOCKS.has(block) or OTHER_BLOCKS.has(block) or enemy_block):
			problem = "block '%s' not built yet" % block
		else:
			problem = _check_args(step)
		if problem != "" and not reasons.has(problem):
			reasons.append(problem)
		if step.has("inner"):
			_check_steps(step["inner"], reasons, allow_enemy_blocks)


## Blocks that are built but only for some arguments.
static func _check_args(step: Dictionary) -> String:
	var block: String = step["block"]
	var text := EffectParser.all_args_text(step)
	match block:
		"shape":
			if shape_pattern(text) == "":
				return "shape '%s' not built yet" % text
		"area":
			if anchor_kind(EffectParser.arg_text(step, 1)) == "":
				return "area anchor '%s' not understood" % EffectParser.arg_text(step, 1)
		"projectile":
			if text.contains("path") or text.contains("accel"):
				return "projectile path/accel options not built yet"
		"damage":
			if step.get("args", []).size() > 1:
				return "damage option '%s' not built yet" % EffectParser.arg_text(step, 1)
		"buff":
			if EffectParser.arg_text(step, 0) != "skill_refill_rate":
				return "buff(%s) not built yet (only skill_refill_rate)" % EffectParser.arg_text(step, 0)
		"terrain":
			var kind := EffectParser.arg_text(step, 0)
			if not BUILT_TERRAIN.has(kind):
				return "terrain type '%s' not built yet" % kind
			return _check_panels(EffectParser.arg_text(step, 1))
		"crack", "break", "steal_panels":
			return _check_panels(EffectParser.arg_text(step, 0))
		"obstacle":
			return _check_panels(EffectParser.arg_text(step, 1))
		"if_loadout":
			if not text.contains(">="):
				return "if_loadout needs 'tech>=n' or 'magic>=n'"
		"origin":
			if text != "back_edge":
				return "origin(%s) not built yet" % text
	return ""


static func _check_panels(text: String) -> String:
	if text == "":
		return ""
	if EffectParser.looks_like_block(text):
		var sub := EffectParser.parse_block(text)
		if not (SHAPE_BLOCKS.has(sub["block"]) or ENEMY_SHAPE_BLOCKS.has(sub["block"])):
			return "panels '%s' must be a shape block" % text
		return _check_args(sub)
	if anchor_kind(text) == "":
		return "panels '%s' not understood" % text
	return ""
