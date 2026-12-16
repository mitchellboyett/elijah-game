extends Fighter
## Eli. Moves exactly one panel per button press. Attacks with his ranged
## weapon (tap = normal shot; hold then release = charged shot, if the weapon
## has one) or his melee weapon. Only one of the two can attack at a time.
## Also plays Skills (the Cards in his hand of 3).
##
## What each weapon and Skill actually does comes from the content sheets and
## runs through the battle's EffectRunner; this file only handles buttons,
## timers and Eli's loadout.

const HIT_INVULN := 0.8      # seconds of invulnerability after a hit
const SWING_SHOW_TIME := 0.15
const SKILL_BUSY_TIME := 0.2  # Eli can't act for this long after playing a Skill
## Charged panels: weapons attack faster (from Live Wire's review notes).
const CHARGED_RANGED_RATE := 2.0   # +100% fire rate
const CHARGED_MELEE_RATE := 1.5    # +50% fire rate

# ---- Loadout ----
# Weapon ids are rows in design/content/weapons.csv. Try e.g. "needle_rifle",
# "ember_wand", "hand_crossbow" (ranged) or "pulse_lance", "frost_sickle",
# "hatchet" (melee). Unsupported or wrong-type ids fall back to the starters.
var ranged_weapon := "buster"
var melee_weapon := "longsword"
var module := "fire"                                                 # Modules.DATA ("" = none)
var armor := ["visor_helmet", "ground_greaves", "carbon_amulet"]  # Armor.DATA

var charge := 0.0
var attack_cooldown := 0.0   # shared by both weapons: one attack at a time
var busy_time := 0.0         # while > 0, Eli is mid-action and can't act
var swing_show := 0.0        # > 0 while the melee swing is drawn


func _ready() -> void:
	team = Team.PLAYER
	max_hp = 100 + int(armor_bonus("max_hp", 0.0))
	hp = max_hp
	body_color = Color(0.3, 0.55, 1.0)
	ranged_weapon = Weapons.pick(ranged_weapon, "ranged")
	melee_weapon = Weapons.pick(melee_weapon, "melee")


func _process(delta: float) -> void:
	super(delta)
	swing_show = maxf(swing_show - delta, 0.0)
	if not battle.is_running():
		charge = 0.0
		return
	attack_cooldown = maxf(attack_cooldown - delta, 0.0)
	busy_time = maxf(busy_time - delta, 0.0)
	_handle_movement()
	_handle_melee()
	_handle_ranged(delta)
	_handle_skills()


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
		step(dir)  # one panel per press (ice may slide him one more)


## Adds up (for "max_hp") or multiplies (for "_mult" stats) a bonus across all armor.
func armor_bonus(stat: String, base: float) -> float:
	var value := base
	for id in armor:
		var piece: Dictionary = Armor.DATA[id]
		if piece.has(stat):
			if stat.ends_with("_mult"):
				value *= piece[stat]
			else:
				value += piece[stat]
	return value


## How many equipped items are tech or magic (armor, module, both weapons).
## Starter and human weapons have no affinity, so they never count.
func count_affinity(affinity: String) -> int:
	var count := 0
	for id in armor:
		if String(Content.armor().get(id, {}).get("affinity", "")) == affinity:
			count += 1
	if module != "" and String(Content.modules().get(module, {}).get("affinity", "")) == affinity:
		count += 1
	for id in [ranged_weapon, melee_weapon]:
		if String(Weapons.get_weapon(id).get("family", "")) == affinity:
			count += 1
	return count


## Seconds to hold the ranged button for a charged shot (helmets can shorten it).
func charge_time() -> float:
	return Weapons.get_weapon(ranged_weapon).get("charge_time", 1.0) * armor_bonus("charge_time_mult", 1.0)


## Seconds between melee swings (the amulet can shorten it).
func swing_speed() -> float:
	# .get() with a fallback, so a missing weapon row can't crash the game.
	var seconds: float = Weapons.get_weapon(melee_weapon).get("attack_speed", 0.7) * armor_bonus("swing_speed_mult", 1.0)
	if battle.terrain_at(cell) == "charged":
		seconds /= CHARGED_MELEE_RATE
	return seconds * attack_delay_mult()


## Seconds between ranged shots.
func fire_rate() -> float:
	var seconds: float = Weapons.get_weapon(ranged_weapon).get("attack_speed", 0.2)
	if battle.terrain_at(cell) == "charged":
		seconds /= CHARGED_RANGED_RATE
	return seconds * attack_delay_mult()


## Greaves soften attacks that travel along the ground.
func modify_incoming_damage(amount: int, kind: String) -> int:
	if kind == "ground":
		return maxi(roundi(amount * armor_bonus("ground_damage_mult", 1.0)), 1)
	return amount


## Called by the battle whenever one of Eli's attacks lands. This is where
## the module adds its effect, so it works for weapons and Skills alike.
func on_dealt_hit(target) -> void:
	if module == "":
		return
	var m: Dictionary = Modules.DATA[module]
	if m.has("burn_damage"):
		target.apply_burn(m["burn_damage"], m["burn_tick"], m["burn_duration"])


func _can_attack() -> bool:
	return attack_cooldown <= 0.0 and busy_time <= 0.0 and can_attack()


func _handle_ranged(delta: float) -> void:
	var weapon := Weapons.get_weapon(ranged_weapon)
	# Empty = weapons.csv didn't load (see the errors in the Output panel).
	# Do nothing instead of crashing.
	if weapon.is_empty():
		return
	var has_charge: bool = not weapon["charged_steps"].is_empty()
	# Tap: fire a normal shot right away.
	if Input.is_action_just_pressed("buster") and _can_attack():
		battle.runner.run_weapon(weapon, self, false)
		attack_cooldown = fire_rate()
	# Hold: build up a charge (not while swinging), if this weapon can charge.
	if has_charge and Input.is_action_pressed("buster") and swing_show <= 0.0:
		charge += delta
	# Release after a full charge: fire the charged shot.
	if Input.is_action_just_released("buster"):
		if has_charge and charge >= charge_time() and _can_attack():
			battle.runner.run_weapon(weapon, self, true)
			attack_cooldown = fire_rate()
		charge = 0.0


func _handle_melee() -> void:
	if not Input.is_action_just_pressed("weapon") or not _can_attack():
		return
	var weapon := Weapons.get_weapon(melee_weapon)
	if weapon.is_empty():
		return   # weapons.csv didn't load; see the Output panel
	charge = 0.0   # swinging cancels a charge
	battle.runner.run_weapon(weapon, self, false)
	attack_cooldown = swing_speed()
	busy_time = 0.12
	swing_show = SWING_SHOW_TIME


func _handle_skills() -> void:
	if busy_time > 0.0 or not can_play_skills():
		return
	for i in 3:
		# The input actions "skill_1".."skill_3" are set up in battle.gd.
		if Input.is_action_just_pressed("skill_%d" % (i + 1)):
			var id: String = battle.take_skill(i)
			if id != "":
				battle.runner.run_skill(Skills.get_skill(id), self, i)
				busy_time = SKILL_BUSY_TIME
			return


func on_hit() -> void:
	invuln_time = HIT_INVULN


func draw_body(col: Color) -> void:
	# Placeholder look: body, head, visor facing right.
	draw_rect(Rect2(-8, -22, 16, 26), col)
	draw_rect(Rect2(-6, -31, 12, 10), col.lightened(0.25))
	draw_rect(Rect2(0, -28, 6, 3), Color(0.6, 1.0, 1.0))
	# Melee swing: an arc as long as the weapon's reach.
	if swing_show > 0.0:
		var reach: float = Weapons.get_weapon(melee_weapon).get("reach", 1) * Grid.TILE.x
		var a := 1.0 - swing_show / SWING_SHOW_TIME
		draw_arc(Vector2(8, -12), reach, -0.9 + a * 0.6, 0.5 + a * 0.6, 16, Color(0.9, 0.95, 1.0, 0.9), 3.0)
	# Charge ring.
	if charge > 0.15:
		var ratio := minf(charge / charge_time(), 1.0)
		var ring := Color(0.5, 1, 1) if ratio >= 1.0 else Color(1, 1, 1, 0.6)
		draw_arc(Vector2(0, -12), 17, -PI / 2, -PI / 2 + TAU * ratio, 32, ring, 2.0)
