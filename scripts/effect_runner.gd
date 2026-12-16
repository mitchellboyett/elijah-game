class_name EffectRunner
extends Node
## Runs parsed effects (see effect_parser.gd) using the building blocks from
## design/effect-system.md. Every Skill and weapon goes through here, so a new
## Skill that only uses built blocks needs no new code at all.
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
##      steal_columns, steal_panels, redraw, overdrive...
## If a chain has no shape before a payload, the payload targets Eli himself
## ("heal(40)" heals Eli). Damage and harmful statuses never hit Eli that way.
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
	"steal_columns", "steal_panels", "crack", "break", "terrain",
	# movement
	"dash",
	# Skill economy
	"redraw", "charges", "overdrive", "buff", "copy_last_skill",
	# conditions, wrappers and modifiers
	"chance", "if_loadout", "per_loadout", "if_range", "pierce", "ignore_shield",
	"origin", "charged",
]

## Built statuses, and what each argument means, in order.
## status:slow(20%, 1s) -> {pct = 0.2, time = 1.0}. See fighter.gd for what they do.
const STATUS_PARAMS := {
	"burn": ["damage", "tick", "time"],
	"poison": ["damage", "tick", "time", "max_stacks"],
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
## Statuses that help whoever gets them. These may land on Eli when a chain has
## no shape ("self" is implied); all others are treated as harmful.
const HELPFUL_STATUSES := ["regen", "stealth", "unstoppable"]

## Panel types terrain() can make (see battle.gd for what they do).
const BUILT_TERRAIN := ["poison", "lava", "ice", "charged"]

## Projectile speeds in pixels per second.
const PROJECTILE_SPEEDS := {"slow": 80.0, "medium": 140.0, "fast": 260.0}

const NO_CELL := Vector2i(-99, -99)

var battle = null   # the battle.gd node (set by the battle when it creates us)


## Everything a chain needs to remember while it runs.
class Ctx:
	var caster: Fighter = null       # who used the Skill or weapon (Eli)
	var color: Color = Color.WHITE   # colour for flashes and beams
	var slot: int = -1               # hand slot the Skill came from (-1 = weapon)
	var cells: Array = []            # panels the current shape covers
	var targets: Array = []          # fighters the payloads will affect
	var targets_ready: bool = false  # false = look up who stands on `cells` when needed
	var from_cells: bool = false     # true = targets come from panels (flash them on hit)
	var implicit_self: bool = true   # true until a shape is named ("heal(40)" = heal Eli)
	var landing: Vector2i = Vector2i(-99, -99)  # the point "landing"/"at target" refer to
	var cell_range: Dictionary = {}  # panel -> distance from Eli (for if_range)
	var push_dir: int = 1            # knockback direction: 1 = away from Eli, -1 = toward him
	var pierce: int = 0              # extra targets a hitscan passes through (pierce block)
	var ignore_shield: bool = false  # damage skips shields (ignore_shield block)
	var melee: bool = false          # true = a melee weapon attack (a "heavy hit" that shatters Freeze)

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


func _new_ctx(caster: Fighter, color: Color, slot: int) -> Ctx:
	var ctx := Ctx.new()
	ctx.caster = caster
	ctx.color = color
	ctx.slot = slot
	# Until a shape says otherwise, payloads land on the caster ("heal(40)").
	ctx.targets = [caster]
	ctx.targets_ready = true
	ctx.cells = []   # no panels picked yet
	return ctx


## A clean context for a wrapped chain that starts over from the caster
## (each shot of repeat(5 x 0.08s) aims from wherever Eli is now).
func _fresh_ctx(ctx: Ctx) -> Ctx:
	var fresh := _new_ctx(ctx.caster, ctx.color, ctx.slot)
	fresh.pierce = ctx.pierce
	fresh.ignore_shield = ctx.ignore_shield
	fresh.push_dir = ctx.push_dir
	fresh.melee = ctx.melee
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

		if SHAPE_BLOCKS.has(block):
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
				for cell in ctx.cells:
					battle.warn_cell(cell, delay_time)
				await _wait(delay_time)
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
					# Pulls only ever move along the target's own row, toward Eli.
					battle.push_fighter(t, -pull_dist * _facing(ctx), 0, ctx.caster)

			# ---- board
			"steal_columns":
				var steal_time := EffectParser.num(EffectParser.all_args_text(step), 12.0)
				if not battle.steal_area(steal_time):
					_say(ctx, "no ground to take")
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

			# ---- movement
			"dash":
				_dash(int(EffectParser.arg_num(step, 0, 1.0)), ctx)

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
			"pierce", "ignore_shield":
				pass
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


func _still_valid(ctx: Ctx) -> bool:
	return battle != null and battle.is_running() and is_instance_valid(ctx.caster) and ctx.caster.hp > 0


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


## Like _targets, but never Eli by default: damage with no shape hits nobody.
func _hostile_targets(ctx: Ctx) -> Array:
	if ctx.implicit_self:
		return []
	return _targets(ctx)


func _facing(ctx: Ctx) -> int:
	return 1 if ctx.caster.team == Fighter.Team.PLAYER else -1


func _say(ctx: Ctx, text: String) -> void:
	battle.spawn_text(ctx.caster.position + Vector2(0, -40), text, ctx.color)


# ---------------------------------------------------------------- shapes

func _apply_shape(step: Dictionary, ctx: Ctx, add_to_previous: bool) -> void:
	var block: String = step["block"]
	ctx.implicit_self = false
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
			cells.append(origin + Vector2i(_ahead_count(EffectParser.arg_text(step, 0)) * dir, 0))
		"column":
			var col := origin.x + _ahead_count(EffectParser.arg_text(step, 0)) * dir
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
			var options: Array = []
			for x in Grid.COLS:
				for y in Grid.ROWS:
					var panel := Vector2i(x, y)
					if battle.zone_at(panel) == Grid.Zone.ENEMY and not battle.is_broken(panel):
						options.append(panel)
			options.shuffle()
			var pick_count := int(EffectParser.arg_num(step, 0, 1.0))
			cells = options.slice(0, pick_count)
		"shape":
			cells = _shape_cells(step, ctx)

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
	# lob / single random panel: that's the "landing" point for later steps.
	if (block == "lob" or block == "enemy_side_random" or block == "tiles_ahead") and not clean.is_empty():
		ctx.landing = clean[clean.size() - 1] if block == "tiles_ahead" else clean[0]


## Instantly hits the first enemy in the caster's row (more with pierce).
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


## Named patterns: "3 tall", "3 wide", "cross", "X", "row from N ahead to edge",
## "row of N from back edge". Centred on an anchor (default: 1 panel ahead).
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
	var centers := _anchor_cells(text, ctx)
	if anchor_kind(text) == "":
		centers = [origin + Vector2i(dir, 0)]   # no anchor named: right in front of Eli
	for center in centers:
		for off in offsets:
			cells.append(center + off)
	return cells


## Which named pattern a shape's text asks for ("" = not built yet).
static func shape_pattern(text: String) -> String:
	var t := text.to_lower()
	if t.contains("row from") and t.contains("edge"):
		return "row_to_edge"
	if t.contains("row of"):
		return "row_of"
	if t.contains("3 tall"):
		return "tall3"
	if t.contains("3 wide"):
		return "wide3"
	if t.begins_with("cross"):
		return "cross"
	if t == "x" or t.begins_with("x,") or t.begins_with("x "):
		return "x"
	return ""


# ---------------------------------------------------------------- anchors and panels
# Words the sheets use to say WHERE something happens.

## What kind of place some text refers to ("" = not understood).
static func anchor_kind(text: String) -> String:
	var t := text.to_lower()
	if t.contains("first enemy-side panel") or t.contains("first enemy panel"):
		return "first_enemy_panel"
	if t.contains("enemy front column"):
		return "enemy_front_column"
	if t.contains("nearest enemy"):
		return "nearest_enemy"
	if t.contains("back column") or t.contains("back edge"):
		return "back_edge"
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
				if f.hp > 0 and f.team != ctx.caster.team:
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
			# kind "melee" lets a melee weapon shatter Freeze (see Fighter.take_damage).
			var hit_kind := "melee" if ctx.melee else ""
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


func _dash(distance: int, ctx: Ctx) -> void:
	var caster := ctx.caster
	if caster.has_status("ground") or not caster.can_step():
		_say(ctx, "can't dash")
		return
	var step_dir := Vector2i(signi(distance) * _facing(ctx), 0)
	for k in absi(distance):
		if not caster.move_to(caster.cell + step_dir):
			break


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


# ---------------------------------------------------------------- delivery and wrappers

## projectile(speed, pierce): a shot travels down the caster's row. Whoever it
## touches gets the rest of the chain (damage, statuses...).
func _fire_projectile(step: Dictionary, steps: Array, next_index: int, ctx: Ctx) -> void:
	var speed_text := EffectParser.arg_text(step, 0)
	var speed: float = PROJECTILE_SPEEDS.get(speed_text, EffectParser.num(speed_text, 140.0))
	var pierce_text := EffectParser.arg_text(step, 1)
	var pierce := pierce_text != "" and pierce_text != "0"
	var on_hit := func(target: Fighter) -> void:
		_continue_after_hit(steps, next_index, ctx, target)
	battle.spawn_shot(ctx.caster, 0, [], speed, pierce, ctx.color, on_hit)


func _continue_after_hit(steps: Array, next_index: int, ctx: Ctx, target: Fighter) -> void:
	if not is_instance_valid(target):
		return
	var hit := ctx.copy()
	hit.implicit_self = false
	hit.targets = [target]
	hit.targets_ready = true
	hit.from_cells = false
	hit.cells = [target.cell]
	hit.landing = target.cell
	run_chain(steps, hit, next_index)


## repeat(5 x 0.08s): the wrapped steps run 5 times, 0.08s apart, each aimed
## from wherever Eli is at that moment.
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
static func find_unsupported(sections: Array) -> Array:
	var reasons: Array = []
	for section in sections:
		_check_steps(section, reasons)
	return reasons


static func _check_steps(steps: Array, reasons: Array) -> void:
	for step in steps:
		var block: String = step["block"]
		var problem := ""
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
		elif not (SHAPE_BLOCKS.has(block) or DELIVERY_BLOCKS.has(block) or OTHER_BLOCKS.has(block)):
			problem = "block '%s' not built yet" % block
		else:
			problem = _check_args(step)
		if problem != "" and not reasons.has(problem):
			reasons.append(problem)
		if step.has("inner"):
			_check_steps(step["inner"], reasons)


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
		if not SHAPE_BLOCKS.has(sub["block"]):
			return "panels '%s' must be a shape block" % text
		return _check_args(sub)
	if anchor_kind(text) == "":
		return "panels '%s' not understood" % text
	return ""
