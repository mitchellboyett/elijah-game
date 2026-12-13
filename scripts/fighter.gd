class_name Fighter
extends Node2D
## Base class for anything that stands on a panel and has HP (Eli and enemies).
## player.gd and enemy.gd build on top of this.

signal died(fighter)

enum Team { PLAYER, ENEMY }

var battle = null            # the battle.gd node running this fight (set in setup)
var team := Team.PLAYER
var cell := Vector2i.ZERO    # which panel we're standing on
var max_hp := 100
var hp := 100
var can_use_neutral := true  # may this fighter stand on neutral columns?
var body_color := Color.WHITE
var flash_time := 0.0        # > 0 right after being hit (draws white)
var invuln_time := 0.0       # > 0 means hits are ignored

# Burn (status effect from the Fire Module).
var burn_time := 0.0         # seconds of burning left
var burn_damage := 0         # damage per tick
var burn_tick := 0.5         # seconds between ticks
var burn_timer := 0.0        # countdown to the next tick


func setup(p_battle, start_cell: Vector2i) -> void:
	battle = p_battle
	cell = start_cell
	position = Grid.cell_center(cell)


## True if we're allowed to stand on that panel right now.
## Who owns each column can change mid-battle (e.g. the Area Steal card),
## so we ask the battle instead of using fixed column numbers.
func can_move_to(target: Vector2i) -> bool:
	if not Grid.in_bounds(target):
		return false
	if not battle.can_stand(self, target.x):
		return false
	return battle.fighter_at(target) == null


## Moves to the panel if allowed. Returns whether we moved.
func move_to(target: Vector2i) -> bool:
	if not can_move_to(target):
		return false
	cell = target
	position = Grid.cell_center(cell)
	return true


## kind describes the attack ("ground" for waves and shots along the floor),
## so armor can reduce some kinds of damage.
func take_damage(amount: int, kind: String = "") -> void:
	if hp <= 0 or invuln_time > 0.0:
		return
	amount = modify_incoming_damage(amount, kind)
	hp = maxi(hp - amount, 0)
	flash_time = 0.12
	battle.spawn_text(position + Vector2(0, -40), str(amount), Color.WHITE)
	on_hit()
	if hp == 0:
		died.emit(self)


func heal(amount: int) -> void:
	hp = mini(hp + amount, max_hp)


## Starts or refreshes a burn. Burns don't stack; a new one resets the timer.
func apply_burn(damage: int, tick: float, duration: float) -> void:
	if hp <= 0:
		return
	if burn_time <= 0.0:
		burn_timer = tick
	burn_damage = damage
	burn_tick = tick
	burn_time = duration


## Override to change damage before it's taken (armor does this).
func modify_incoming_damage(amount: int, _kind: String) -> int:
	return amount


## Override in subclasses to react to being hit.
func on_hit() -> void:
	pass


func _process(delta: float) -> void:
	flash_time = maxf(flash_time - delta, 0.0)
	invuln_time = maxf(invuln_time - delta, 0.0)
	_tick_burn(delta)
	queue_redraw()


func _tick_burn(delta: float) -> void:
	if burn_time <= 0.0 or hp <= 0:
		return
	burn_time -= delta
	burn_timer -= delta
	if burn_timer <= 0.0:
		burn_timer += burn_tick
		# Burn ignores invulnerability and doesn't make the target flash white.
		hp = maxi(hp - burn_damage, 0)
		battle.spawn_text(position + Vector2(randf_range(-8, 8), -36), str(burn_damage), Color(1, 0.55, 0.2))
		if hp == 0:
			died.emit(self)


func _draw() -> void:
	# Blink while invulnerable.
	if invuln_time > 0.0 and int(invuln_time * 20.0) % 2 == 0:
		return
	var col := body_color
	if hp <= 0:
		col = Color(0.3, 0.3, 0.3)
	elif flash_time > 0.0:
		col = Color.WHITE
	# Shadow on the panel, then the fighter's own look.
	draw_rect(Rect2(-12, 4, 24, 4), Color(0, 0, 0, 0.35))
	draw_body(col)
	# Flickering flames while burning.
	if burn_time > 0.0 and hp > 0:
		var t := Time.get_ticks_msec() / 90
		for i in 3:
			var x := -8 + i * 8
			var h := 4 + ((t + i * 2) % 4)
			draw_rect(Rect2(x - 2, -24 - h, 4, h), Color(1, 0.5 + 0.1 * i, 0.15, 0.85))


## Override in subclasses to draw the fighter.
func draw_body(_col: Color) -> void:
	pass
