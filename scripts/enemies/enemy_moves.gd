class_name EnemyMoves
extends RefCounted
## Enemy movement patterns: the "move" text in enemy_ai.gd, e.g.
##     "hop(0.8-1.6s, tell 0.3, diag, far 25%)"
## The first number is how long the enemy waits between moves (a range = random).
## Options (any order, separated by commas):
##   tell 0.4        show where it's going for 0.4s first (a ring on the panel)
##   diag            may move diagonally
##   far 25%         25% of hops go 2 panels
##   cols 6-7        only ever moves within these columns
##   toward eli      prefers steps that bring it to Eli's row
##   prefer middle   prefers the two middle rows
##   prefer neutral  (burrow) surfaces on a neutral panel when it can
##   vertical        only moves up and down
##   no_repeat       never moves in the same direction twice in a row
##   afterimage      (teleport) leaves a fading copy where it was
##   eli / ally      (track_row) whose row to follow: Eli's, or its weakest ally's
##   col 7           (rail) rides this column (goes there first if it isn't in it)
##   to col 3        (crawl) where the crawl stops
##
## Patterns:
##   still          never moves
##   rail           up and down its column, one row per move, bouncing at the edges
##   loop           a clockwise 2x2 square (right, down, left, up)
##   teleport       jumps to any free panel it may stand on
##   hop            jumps to a neighbouring panel (squats first if it has a tell)
##   wander         steps to a neighbouring panel
##   track_row      steps up or down toward Eli's row (or an ally's)
##   burrow         sinks (can't be hit), then surfaces somewhere else
##   drift          moves diagonally, bouncing off the edges like a screensaver
##   crawl          creeps straight toward Eli until it reaches a column
##   mirror         stands on Eli's mirror panel (column 7 minus his column)
##
## Statuses: Root/Freeze/Stun/Sleep stop moves (enemy.gd checks), Slow stretches
## the wait, and Ground turns teleports, hops and burrows into a plain step.

const DIRS_4 := [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]
const DIRS_8 := [
	Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1),
	Vector2i(1, 1), Vector2i(1, -1), Vector2i(-1, 1), Vector2i(-1, -1),
]
## The loop pattern's clockwise square: right, down, left, up.
const LOOP_DIRS := [Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0), Vector2i(0, -1)]


## Turns "hop(0.8-1.6s, tell 0.3, diag, far 25%)" into a Dictionary:
## {kind, min, max, tell, diag, far, cols, ...}.
static func parse(text: String) -> Dictionary:
	var step := EffectParser.parse_block(text if text != "" else "still")
	var all_text := EffectParser.all_args_text(step)
	var spec := {
		"kind": String(step["block"]),
		"min": 1.0,
		"max": 1.0,
		"tell": 0.0,
		"diag": all_text.contains("diag"),
		"far": 0.0,
		"cols": EffectRunner._cols_range(all_text),
		"toward_eli": all_text.contains("toward eli"),
		"prefer_middle": all_text.contains("prefer middle"),
		"prefer_neutral": all_text.contains("prefer neutral"),
		"vertical": all_text.contains("vertical"),
		"no_repeat": all_text.contains("no_repeat"),
		"afterimage": all_text.contains("afterimage"),
		"follow_ally": all_text.contains("ally"),
		"col": -1,
	}
	# The first argument is the wait between moves: "1.2s" or "0.8-1.6s".
	var times := _range_of(EffectParser.arg_text(step, 0))
	spec["min"] = times.x
	spec["max"] = times.y
	var tell_at := all_text.find("tell")
	if tell_at >= 0:
		spec["tell"] = EffectParser.num(all_text.substr(tell_at), 0.0)
	var far_at := all_text.find("far")
	if far_at >= 0:
		spec["far"] = EffectParser.num(all_text.substr(far_at), 0.0) / 100.0
	# "col 7" (rail) or "to col 3" (crawl): one column. ("cols 6-7" is a range, above.)
	var col_regex := RegEx.new()
	col_regex.compile("\\bcol\\s+(\\d)")
	var m := col_regex.search(all_text)
	if m != null:
		spec["col"] = m.get_string(1).to_int()
	return spec


## "0.8-1.6s" -> (0.8, 1.6); "1.2s" -> (1.2, 1.2). Shared with enemy.gd's every(...).
static func _range_of(text: String) -> Vector2:
	var regex := RegEx.new()
	regex.compile("(\\d+(\\.\\d+)?)\\s*(-\\s*(\\d+(\\.\\d+)?))?")
	var m := regex.search(text)
	if m == null:
		return Vector2(1.0, 1.0)
	var low := m.get_string(1).to_float()
	var high := low
	if m.get_string(4) != "":
		high = m.get_string(4).to_float()
	return Vector2(minf(low, high), maxf(low, high))


## One move for this enemy, following its pattern. Called by enemy.gd when its
## move timer runs out (and it isn't busy attacking).
static func take_turn(e: Enemy) -> void:
	var spec: Dictionary = e.move
	var grounded := e.has_status("ground")
	match String(spec["kind"]):
		"still":
			pass
		"rail":
			_rail(e, spec)
		"loop":
			_loop(e)
		"teleport":
			if grounded:
				_wander(e, spec)
			else:
				var options := free_cells(e, spec)
				if not options.is_empty():
					var target: Vector2i = options.pick_random()
					e.start_move(target, float(spec["tell"]), "teleport")
		"hop":
			if grounded:
				_wander(e, spec)
			else:
				_hop(e, spec)
		"wander":
			_wander(e, spec)
		"track_row":
			_track_row(e, spec)
		"burrow":
			if grounded:
				_wander(e, spec)
			else:
				_burrow(e, spec)
		"drift":
			_drift(e)
		"crawl":
			_crawl(e, spec)
		"mirror":
			_mirror(e)
		_:
			push_warning("EnemyMoves: unknown movement '%s' for %s" % [spec["kind"], e.enemy_id])


# ---------------------------------------------------------------- helpers

## May this enemy go to that panel under its own pattern (free, allowed, and
## inside its "cols" range)?
static func can_go(e: Enemy, c: Vector2i, spec: Dictionary) -> bool:
	if c == e.cell or not e.can_move_to(c):
		return false
	var cols: Vector2i = spec["cols"]
	if cols.x >= 0 and (c.x < cols.x or c.x > cols.y):
		return false
	return true


## Every panel it could teleport/burrow to.
static func free_cells(e: Enemy, spec: Dictionary) -> Array:
	var options: Array = []
	for x in Grid.COLS:
		for y in Grid.ROWS:
			var c := Vector2i(x, y)
			if can_go(e, c, spec):
				options.append(c)
	return options


## Neighbouring panels it could step to (4 or 8 directions).
static func neighbours(e: Enemy, spec: Dictionary) -> Array:
	var dirs: Array = DIRS_8 if bool(spec["diag"]) else DIRS_4
	if bool(spec["vertical"]):
		dirs = [Vector2i(0, 1), Vector2i(0, -1)]
	var out: Array = []
	for d in dirs:
		var c: Vector2i = e.cell + d
		if can_go(e, c, spec):
			out.append(c)
	return out


static func _eli_row(e: Enemy) -> int:
	var p: Fighter = e.battle.player
	if p == null or not is_instance_valid(p) or p.hp <= 0:
		return -1
	return p.cell.y


# ---------------------------------------------------------------- patterns

static func _rail(e: Enemy, spec: Dictionary) -> void:
	var col: int = spec["col"]
	if col >= 0 and e.cell.x != col:
		# Not on its rail yet: jump to the nearest free panel of that column.
		var best := Vector2i(-1, -1)
		for y in Grid.ROWS:
			var c := Vector2i(col, y)
			if e.can_move_to(c) and (best.x < 0 or absi(y - e.cell.y) < absi(best.y - e.cell.y)):
				best = c
		if best.x >= 0:
			e.start_move(best, 0.0, "teleport")
		return
	var dir: int = e.move_state.get("dir", 1)
	if not e.step(Vector2i(0, dir)):
		dir = -dir   # bounce at the edge (or at someone in the way)
		e.step(Vector2i(0, dir))
	e.move_state["dir"] = dir


static func _loop(e: Enemy) -> void:
	var index: int = e.move_state.get("loop", 0)
	# Try the next side of the square; if it's blocked, turn and try the next.
	for k in LOOP_DIRS.size():
		var d: Vector2i = LOOP_DIRS[(index + k) % LOOP_DIRS.size()]
		if e.step(d):
			e.move_state["loop"] = (index + k + 1) % LOOP_DIRS.size()
			return


static func _hop(e: Enemy, spec: Dictionary) -> void:
	var dirs: Array = (DIRS_8 if bool(spec["diag"]) else DIRS_4).duplicate()
	dirs.shuffle()
	var last: Vector2i = e.move_state.get("last_dir", Vector2i.ZERO)
	# Prefer directions toward Eli's row, if the pattern asks for it.
	if bool(spec["toward_eli"]):
		var row := _eli_row(e)
		if row >= 0:
			dirs.sort_custom(func(a, b): return absi(e.cell.y + a.y - row) < absi(e.cell.y + b.y - row))
	var far := randf() < float(spec["far"])
	for d in dirs:
		if bool(spec["no_repeat"]) and d == last:
			continue
		var target: Vector2i = e.cell + d * (2 if far else 1)
		if not can_go(e, target, spec):
			target = e.cell + d   # the 2-panel hop doesn't fit: hop 1
			if not can_go(e, target, spec):
				continue
		e.move_state["last_dir"] = d
		e.start_move(target, float(spec["tell"]), "hop")
		return


static func _wander(e: Enemy, spec: Dictionary) -> void:
	var options := neighbours(e, spec)
	if options.is_empty():
		return
	options.shuffle()
	var row := _eli_row(e)
	if bool(spec["toward_eli"]) and row >= 0 and randf() < 0.7:
		# Usually step toward Eli's row (but not always, so it overshoots sometimes).
		options.sort_custom(func(a, b): return absi(a.y - row) < absi(b.y - row))
	elif bool(spec["prefer_middle"]) and randf() < 0.75:
		options.sort_custom(func(a, b): return _middle_distance(a.y) < _middle_distance(b.y))
	e.move_to(options[0])


## How far a row is from the two middle rows (rows 1 and 2): 0 or 1.
static func _middle_distance(row: int) -> int:
	return 0 if row == 1 or row == 2 else 1


static func _track_row(e: Enemy, spec: Dictionary) -> void:
	# First get back inside its columns, if it was pushed out of them.
	var cols: Vector2i = spec["cols"]
	if cols.x >= 0 and (e.cell.x < cols.x or e.cell.x > cols.y):
		var dx := 1 if e.cell.x < cols.x else -1
		e.step(Vector2i(dx, 0))
		return
	var row := -1
	if bool(spec["follow_ally"]):
		row = _weakest_ally_row(e)
	else:
		row = _eli_row(e)
	if row < 0 or row == e.cell.y:
		return
	# One row per move: always a step behind, never snapping onto the row.
	e.step(Vector2i(0, signi(row - e.cell.y)))


static func _weakest_ally_row(e: Enemy) -> int:
	var best_ratio := 2.0
	var row := -1
	for f in e.battle.get_fighters():
		if f == e or f.hp <= 0 or f.is_object or f.team != e.team:
			continue
		var ratio := float(f.hp) / float(maxi(f.max_hp, 1))
		if ratio < best_ratio:
			best_ratio = ratio
			row = f.cell.y
	return row


static func _burrow(e: Enemy, spec: Dictionary) -> void:
	var options := free_cells(e, spec)
	if options.is_empty():
		return
	if bool(spec["prefer_neutral"]):
		var neutral: Array = options.filter(func(c): return e.battle.zone_at(c) == Grid.Zone.NEUTRAL)
		if not neutral.is_empty():
			options = neutral
	var target: Vector2i = options.pick_random()
	e.start_move(target, maxf(float(spec["tell"]), 0.3), "burrow")


static func _drift(e: Enemy) -> void:
	var d: Vector2i = e.move_state.get("drift", Vector2i(-1, 1))
	# Try the current direction, then bounce off whichever edge is in the way.
	for candidate in [d, Vector2i(-d.x, d.y), Vector2i(d.x, -d.y), Vector2i(-d.x, -d.y)]:
		if e.step(candidate):
			e.move_state["drift"] = candidate
			return


static func _crawl(e: Enemy, spec: Dictionary) -> void:
	var stop_col: int = spec["col"] if int(spec["col"]) >= 0 else 3
	if e.cell.x <= stop_col:
		e.move_state["arrived"] = true
		return
	if not e.step(Vector2i(-1, 0)):
		e.move_state["arrived"] = true   # blocked: it bursts where it is


static func _mirror(e: Enemy) -> void:
	var p: Fighter = e.battle.player
	if p == null or not is_instance_valid(p) or p.hp <= 0:
		return
	var target := Vector2i(Grid.COLS - 1 - p.cell.x, p.cell.y)
	if target != e.cell and e.can_move_to(target):
		e.move_to(target)
