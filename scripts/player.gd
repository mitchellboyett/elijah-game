extends Fighter
## Eli. Moves exactly one panel per button press. Attacks with his buster
## (tap = weak shot, hold = charged shot) or his installed weapon (a longsword
## for now). Only one of the two can attack at a time. Also plays cards.

const HIT_INVULN := 0.8      # seconds of invulnerability after a hit
const SWING_SHOW_TIME := 0.15

var installed_weapon := "longsword"   # key into Weapons.DATA

var charge := 0.0
var attack_cooldown := 0.0   # shared by buster and weapon: one attack at a time
var busy_time := 0.0         # while > 0, Eli is mid-action and can't act
var swing_show := 0.0        # > 0 while the sword swing is drawn


func _ready() -> void:
	team = Team.PLAYER
	max_hp = 100
	hp = max_hp
	min_col = Grid.PLAYER_MIN_COL
	max_col = Grid.PLAYER_MAX_COL
	body_color = Color(0.3, 0.55, 1.0)


func _process(delta: float) -> void:
	super(delta)
	swing_show = maxf(swing_show - delta, 0.0)
	if not battle.is_running():
		charge = 0.0
		return
	attack_cooldown = maxf(attack_cooldown - delta, 0.0)
	busy_time = maxf(busy_time - delta, 0.0)
	_handle_movement()
	_handle_weapon()
	_handle_buster(delta)
	_handle_cards()


func _handle_movement() -> void:
	if busy_time > 0.0:
		return
	var dir := Vector2i.ZERO
	if Input.is_action_just_pressed("move_left"):
		dir = Vector2i.LEFT
	elif Input.is_action_just_pressed("move_right"):
		dir = Vector2i.RIGHT
	elif Input.is_action_just_pressed("move_up"):
		dir = Vector2i.UP
	elif Input.is_action_just_pressed("move_down"):
		dir = Vector2i.DOWN
	if dir != Vector2i.ZERO:
		move_to(cell + dir)  # one panel per press, never more


func _can_attack() -> bool:
	return attack_cooldown <= 0.0 and busy_time <= 0.0


func _handle_buster(delta: float) -> void:
	var buster: Dictionary = Weapons.BUSTER
	# Tap: fire a weak shot right away.
	if Input.is_action_just_pressed("buster") and _can_attack():
		battle.fire_hitscan(self, buster["damage"], Color(1, 1, 0.7))
		attack_cooldown = buster["fire_rate"]
	# Hold: build up a charge (not while swinging).
	if Input.is_action_pressed("buster") and swing_show <= 0.0:
		charge += delta
	# Release after a full charge: fire the charged shot.
	if Input.is_action_just_released("buster"):
		if charge >= buster["charge_time"] and _can_attack():
			battle.fire_hitscan(self, buster["charged_damage"], Color(0.5, 1, 1))
			attack_cooldown = buster["fire_rate"]
		charge = 0.0


func _handle_weapon() -> void:
	if not Input.is_action_just_pressed("weapon") or not _can_attack():
		return
	var weapon: Dictionary = Weapons.DATA[installed_weapon]
	charge = 0.0   # swinging cancels a buster charge
	for i in range(1, weapon["reach"] + 1):
		battle.strike_tile(cell + Vector2i(i, 0), weapon["damage"], team, weapon["color"])
	attack_cooldown = weapon["swing_speed"]
	busy_time = 0.12
	swing_show = SWING_SHOW_TIME


func _handle_cards() -> void:
	if busy_time > 0.0:
		return
	for i in 3:
		if Input.is_action_just_pressed("card_%d" % (i + 1)):
			var id: String = battle.take_card(i)
			if id != "":
				play_card(id)
			return


## What each card does. New cards get a new branch here.
func play_card(id: String) -> void:
	var card: Dictionary = Cards.DATA[id]
	match id:
		"flask_toss":
			# Lands 3 panels ahead after a short flight; the target panel blinks first.
			battle.telegraph_tile(cell + Vector2i(3, 0), card["damage"], team, 0.35, card["color"])
			busy_time = 0.2
		"cyber_sword":
			# Hits the panel in front plus the ones above and below it.
			for dy in [-1, 0, 1]:
				battle.strike_tile(cell + Vector2i(1, dy), card["damage"], team, card["color"])
			busy_time = 0.25
		"machine_gun":
			busy_time = 0.45
			for i in 5:
				if not is_inside_tree() or not battle.is_running():
					return
				battle.fire_hitscan(self, card["damage"], card["color"])
				await get_tree().create_timer(0.08).timeout
		"field_repair":
			heal(card["heal"])
			battle.spawn_text(position + Vector2(0, -40), "+%d" % card["heal"], card["color"])


func on_hit() -> void:
	invuln_time = HIT_INVULN


func draw_body(col: Color) -> void:
	# Placeholder look: body, head, visor facing right.
	draw_rect(Rect2(-8, -22, 16, 26), col)
	draw_rect(Rect2(-6, -31, 12, 10), col.lightened(0.25))
	draw_rect(Rect2(0, -28, 6, 3), Color(0.6, 1.0, 1.0))
	# Longsword swing: an arc reaching two panels ahead.
	if swing_show > 0.0:
		var reach: float = Weapons.DATA[installed_weapon]["reach"] * Grid.TILE.x
		var a := 1.0 - swing_show / SWING_SHOW_TIME
		draw_arc(Vector2(8, -12), reach, -0.9 + a * 0.6, 0.5 + a * 0.6, 16, Color(0.9, 0.95, 1.0, 0.9), 3.0)
	# Charge ring.
	var buster: Dictionary = Weapons.BUSTER
	if charge > 0.15:
		var ratio := minf(charge / buster["charge_time"], 1.0)
		var ring := Color(0.5, 1, 1) if ratio >= 1.0 else Color(1, 1, 1, 0.6)
		draw_arc(Vector2(0, -12), 17, -PI / 2, -PI / 2 + TAU * ratio, 32, ring, 2.0)
