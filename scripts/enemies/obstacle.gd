class_name Obstacle
extends Fighter
## A block on the board: the Picket's pylon, the Repossessor's crates and Lien
## Beacon, Eli's Scrap Wall. Made by the obstacle(...) block (effect_runner.gd).
##
## It has HP and stands on a panel like a fighter (so shots and attacks hit it
## and nobody can walk through it), but it's an "object": no statuses, it can't
## be pushed, and it doesn't count as an enemy for winning the round.
##   team OBJECT: everyone's attacks hit it, so it blocks shots both ways.
##   team ENEMY:  it's on the enemies' side (a pylon): their shots pass it.
## It crumbles after `lifetime` seconds (0 = stays until destroyed).
##
## A mystery crystal is an obstacle too (is_crystal = true): it breaks after
## 3 HITS, whatever their damage, from anyone (collection.md). Lingering
## damage counts: battle.gd calls crystal_hit() for each tick of damaging
## terrain under it. If it's still there when Eli wins, it pays out a card.

var lifetime := 0.0
var lifetime_max := 0.0
var owner_fighter = null   # who placed it (max-crate counts); may be freed later
var is_crystal := false


func setup_obstacle(p_battle, start_cell: Vector2i, obstacle_hp: int, seconds: float, p_team: Team, placed_by) -> void:
	setup(p_battle, start_cell)
	is_object = true
	team = p_team
	max_hp = maxi(obstacle_hp, 1)
	hp = max_hp
	lifetime = seconds
	lifetime_max = seconds
	owner_fighter = placed_by
	can_use_neutral = true
	body_color = Color(0.55, 0.55, 0.6) if team == Team.OBJECT else Color(0.85, 0.35, 0.3)


func _process(delta: float) -> void:
	super(delta)
	if lifetime > 0.0 and battle.is_running():
		lifetime -= delta
		if lifetime <= 0.0 and hp > 0:
			# Crumbles: no damage numbers, it just goes away.
			hp = 0
			died.emit(self)


## Crystals count hits instead of damage; everything else takes damage normally.
func take_damage(amount: int, kind: String = "", ignore_shield: bool = false) -> void:
	if is_crystal:
		crystal_hit()
	else:
		super(amount, kind, ignore_shield)


## One hit on a mystery crystal (any attack, or a tick of lingering damage).
func crystal_hit() -> void:
	if hp <= 0:
		return
	hp -= 1
	flash_time = 0.12
	var message := ("%d left" % hp) if hp > 0 else "shattered"
	battle.spawn_text(position + Vector2(0, -36), message, Color(0.6, 1.0, 1.0))
	if hp <= 0:
		died.emit(self)


func draw_body(col: Color) -> void:
	if is_crystal:
		# A tall six-sided gem with a "?" on it (never a diamond: that shape is
		# kept for rarity pips). Its hits left are shown as dots.
		var gem_col := Color(0.45, 0.95, 1.0) if col != Color.WHITE else col
		var points := PackedVector2Array([Vector2(0, -24), Vector2(8, -18), Vector2(8, -4), Vector2(0, 2), Vector2(-8, -4), Vector2(-8, -18)])
		draw_colored_polygon(points, gem_col)
		var outline := points.duplicate()
		outline.append(points[0])   # close the outline
		draw_polyline(outline, Color(1, 1, 1, 0.8), 1.0)
		draw_string(ThemeDB.fallback_font, Vector2(-10, -7), "?", HORIZONTAL_ALIGNMENT_CENTER, 20, Grid.FONT_NORMAL, Color(0.1, 0.2, 0.4))
		for k in hp:
			draw_rect(Rect2(-7 + k * 5, -32, 3, 3), Color(0.6, 1.0, 1.0))
		return
	# A crate (neutral) or a pylon (the enemy's), with its HP on top.
	if team == Team.OBJECT:
		draw_rect(Rect2(-12, -16, 24, 20), col)
		draw_rect(Rect2(-12, -16, 24, 20), col.darkened(0.4), false, 1.0)
		draw_line(Vector2(-12, -16), Vector2(12, 4), col.darkened(0.4), 1.0)
		draw_line(Vector2(12, -16), Vector2(-12, 4), col.darkened(0.4), 1.0)
	else:
		draw_rect(Rect2(-5, -26, 10, 30), col)
		draw_rect(Rect2(-8, 0, 16, 4), col.darkened(0.3))
		draw_circle(Vector2(0, -28), 4, Color(1, 0.4, 0.3))
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-20, -32), str(hp), HORIZONTAL_ALIGNMENT_CENTER, 40, Grid.FONT_TINY, Color.WHITE)
	if lifetime > 0.0:
		# A small bar shows how long it has left (only when it will crumble).
		draw_rect(Rect2(-10, 6, 20, 2), Color(0.2, 0.2, 0.25))
		draw_rect(Rect2(-10, 6, 20.0 * lifetime / maxf(lifetime_max, 0.01), 2), Color(0.8, 0.8, 0.85))


func shield_rect() -> Rect2:
	return Rect2(-14, -20, 28, 26)
