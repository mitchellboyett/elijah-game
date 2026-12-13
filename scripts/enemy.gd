extends Fighter
## "Clunk": a reject robot, used to test enemy patterns.
## Current pattern:
##   - Slowly teleports to random panels on its OWN side (never the neutral columns).
##   - After 3 moves, winds up and launches a slow 2-row sweep across the board.
##     It moves slowly but hits hard.

const MOVES_BEFORE_SWEEP := 3
const MOVE_DELAY := Vector2(1.2, 1.8)   # random wait between moves (min, max seconds)
const WINDUP := 1.0                      # warning time before the sweep
const RECOVER := 1.2                     # pause after the sweep
const SWEEP_DAMAGE := 35
const SWEEP_SPEED := 55.0                # pixels per second (slow)

enum State { WAIT, WINDUP }

var state := State.WAIT
var timer := 1.5
var moves_left := MOVES_BEFORE_SWEEP
var sweep_rows: Array = []


func _ready() -> void:
	team = Team.ENEMY
	max_hp = 150
	hp = max_hp
	min_col = 5                    # own side only: columns 5-7
	max_col = Grid.ENEMY_MAX_COL
	body_color = Color(0.85, 0.35, 0.35)


func _process(delta: float) -> void:
	super(delta)
	if not battle.is_running():
		return
	timer -= delta
	if timer > 0.0:
		return
	match state:
		State.WAIT:
			if moves_left > 0:
				_random_move()
				moves_left -= 1
				timer = randf_range(MOVE_DELAY.x, MOVE_DELAY.y)
			else:
				sweep_rows = _pick_sweep_rows()
				state = State.WINDUP
				timer = WINDUP
		State.WINDUP:
			battle.spawn_shot(self, SWEEP_DAMAGE, sweep_rows, SWEEP_SPEED, true, Color(1, 0.45, 0.2))
			state = State.WAIT
			moves_left = MOVES_BEFORE_SWEEP
			timer = RECOVER


## Jump to any free panel in range (not necessarily next to the current one).
func _random_move() -> void:
	var options := []
	for x in range(min_col, max_col + 1):
		for y in Grid.ROWS:
			var c := Vector2i(x, y)
			if c != cell and can_move_to(c):
				options.append(c)
	if not options.is_empty():
		move_to(options.pick_random())


## The sweep covers Clunk's row plus the neighbouring row closest to Eli.
func _pick_sweep_rows() -> Array:
	var other := cell.y + 1
	if battle.player != null and battle.player.cell.y < cell.y:
		other = cell.y - 1
	if other < 0 or other >= Grid.ROWS:
		other = cell.y - (other - cell.y)   # flip to the other side at the board edge
	return [cell.y, other]


func draw_body(col: Color) -> void:
	# Boxy robot body with a single eye facing left.
	draw_rect(Rect2(-11, -22, 22, 24), col)
	draw_rect(Rect2(-13, -6, 4, 8), col.darkened(0.3))
	draw_rect(Rect2(9, -6, 4, 8), col.darkened(0.3))
	var eye := Color(1, 0.9, 0.3)
	if state == State.WINDUP and int(timer * 16.0) % 2 == 0:
		eye = Color(1, 0.2, 0.2)
	draw_rect(Rect2(-8, -16, 7, 4), eye)
	# HP above its head, Battle Network style.
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-20, -28), str(hp), HORIZONTAL_ALIGNMENT_CENTER, 40, 10, Color.WHITE)
	if state == State.WINDUP:
		draw_string(font, Vector2(-20, -40), "!", HORIZONTAL_ALIGNMENT_CENTER, 40, 12, Color(1, 0.9, 0.3))
