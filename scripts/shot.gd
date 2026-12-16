extends Node2D
## A projectile that travels along one or more rows and damages
## fighters from the other team that it touches.

var battle = null
var source = null            # who fired it
var team := Fighter.Team.ENEMY
var damage := 10
var direction := -1          # -1 = moving left, 1 = moving right
var speed := 140.0           # pixels per second
var color := Color(1, 0.5, 0.3)
var rows: Array = []         # rows it covers; empty = just the row it starts in
var pierce := false          # true = keeps going after hitting someone
var misses := false          # true = the shooter was Blind: it hits nobody
## Optional: what happens to whoever it touches. Skill and weapon shots use this
## to run the rest of their effect (damage, statuses...) on the target.
## If it's empty, the shot just deals `damage`.
var on_hit: Callable = Callable()
var already_hit: Array = []


func _ready() -> void:
	if rows.is_empty():
		rows = [Grid.pos_to_cell(position).y]


func _process(delta: float) -> void:
	if not battle.is_running():
		queue_free()
		return
	position.x += direction * speed * delta
	var col := Grid.pos_to_cell(position).x
	if col < 0 or col >= Grid.COLS:
		queue_free()
		return
	if misses:
		queue_redraw()
		return
	for r in rows:
		var target = battle.fighter_at(Vector2i(col, r))
		if target == null or target.team == team or already_hit.has(target):
			continue
		# Stealth: row shots pass right through.
		if target.has_status("stealth"):
			continue
		already_hit.append(target)
		if on_hit.is_valid():
			on_hit.call(target)
		else:
			battle.deal_hit(target, damage, source, "ground")
		if not pierce:
			queue_free()
			return
	queue_redraw()


func _draw() -> void:
	if rows.size() <= 1:
		# Drawn at arm height (Grid.SHOT_Y); it still hits by panel, not by pixels.
		draw_circle(Vector2(0, Grid.SHOT_Y), 5, color)
		draw_circle(Vector2(0, Grid.SHOT_Y), 2.5, Color.WHITE)
		return
	# A tall wave spanning every row it covers.
	var top: int = rows.min()
	var bottom: int = rows.max()
	var first: int = rows[0]
	var y0: float = (top - first) * Grid.TILE.y - Grid.TILE.y * 0.5 + 3.0
	var h: float = (bottom - top + 1) * Grid.TILE.y - 6.0
	draw_rect(Rect2(-7, y0, 14, h), color)
	draw_rect(Rect2(-2, y0 + 3, 4, h - 6), Color(1, 0.95, 0.8))
