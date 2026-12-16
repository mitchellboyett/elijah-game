class_name Fighter
extends Node2D
## Base class for anything that stands on a panel and has HP (Eli and enemies).
## player.gd and enemy.gd build on top of this.
##
## Status effects (design/status-effects.md) live here, so they work the same
## on Eli and on every enemy. Each active status is one entry in `statuses`:
##     statuses["root"] = {time = 1.0}
##     statuses["burn"] = {damage = 2, tick = 0.5, time = 3.0, timer = 0.5}
## "time" counts down; at 0 the status ends.

signal died(fighter)

## PLAYER = Eli, ENEMY = enemies (and their own pylons/beacons),
## OBJECT = neutral things on the board (crates, Scrap Wall) that BOTH sides'
## attacks hit, so they block shots both ways.
enum Team { PLAYER, ENEMY, OBJECT }

## Statuses that stop or steer a fighter. Unstoppable blocks all of these.
const CONTROL_STATUSES := ["root", "slow", "ground", "stun", "disarm", "silence", "blind", "cripple", "sleep", "freeze"]
## Statuses that help. Cleanse removes everything else.
const HELPFUL_STATUSES := ["regen", "stealth", "unstoppable"]
## Short labels drawn under a fighter (placeholder for real status icons).
const STATUS_LABELS := {
	"burn": "BRN", "poison": "PSN", "bleed": "BLD", "regen": "RGN",
	"root": "ROOT", "slow": "SLOW", "ground": "GND", "stun": "STUN",
	"disarm": "DSRM", "silence": "SIL", "blind": "BLND", "cripple": "CRPL",
	"sleep": "ZZZ", "freeze": "ICE", "mark": "MARK", "armor_break": "ABRK",
	"grievous": "GRV", "stealth": "STLH", "unstoppable": "UNST",
	"radiation": "RAD",
}
## Statuses that stack (each new hit adds a stack, up to max_stacks; every tick
## deals damage x stacks).
const STACKING_STATUSES := ["poison", "radiation"]
## Mitch's rule: Sleep never lasts longer than this many seconds, whatever the Skill says.
const SLEEP_MAX_TIME := 2.0

var battle = null            # the battle.gd node running this fight (set in setup)
var team := Team.PLAYER
var cell := Vector2i.ZERO    # which panel we're standing on
var max_hp := 100
var hp := 100
var can_use_neutral := true  # may this fighter stand on neutral columns?
var body_color := Color.WHITE
var flash_time := 0.0        # > 0 right after being hit (draws white)
var invuln_time := 0.0       # > 0 means hits are ignored
## Objects (crates, pylons, walls) aren't fighters: no statuses, never pushed,
## and they don't count as enemies for winning. See enemies/obstacle.gd.
var is_object := false
## Status and terrain names this fighter ignores, e.g. ["burn", "lava"].
var immune: Array = []
## Colour of this fighter's attacks (flashes, shots).
var attack_color := Color(1, 0.5, 0.3)
## Goes up by one whenever this fighter's pending attacks must be cancelled
## (a boss phase change). An attack that started under an older number stops.
var epoch := 0

var statuses: Dictionary = {}   # status name -> its numbers (see the top of this file)
var shield_hp := 0              # absorbs direct-hit damage before HP
var shield_time := 0.0          # seconds until the shield fades


func setup(p_battle, start_cell: Vector2i) -> void:
	battle = p_battle
	cell = start_cell
	position = Grid.cell_center(cell)


# ---------------------------------------------------------------- moving

## True if we're allowed to stand on that panel right now.
## Who owns each column (and panel) can change mid-battle, and panels can be
## broken, so we ask the battle instead of using fixed column numbers.
func can_move_to(target: Vector2i) -> bool:
	if not Grid.in_bounds(target):
		return false
	if not battle.can_stand_on(self, target):
		return false
	return battle.fighter_at(target) == null


## Moves to the panel if allowed. Returns whether we moved.
## Used for every kind of move: steps, teleports, knockback, being pushed out.
func move_to(target: Vector2i) -> bool:
	if not can_move_to(target):
		return false
	var old_cell := cell
	cell = target
	position = Grid.cell_center(cell)
	battle.on_fighter_left(old_cell)   # a cracked panel breaks when you step off
	# Bleed: every move hurts.
	if has_status("bleed"):
		lose_hp(int(statuses["bleed"].get("damage", 0)), Color(0.85, 0.1, 0.2))
	return true


## A deliberate one-panel step (Eli's d-pad, an enemy walking).
## Checks movement statuses and makes ice slide you one extra panel.
func step(dir: Vector2i) -> bool:
	if not can_step():
		return false
	if not move_to(cell + dir):
		return false
	if battle.terrain_at(cell) == "ice":
		move_to(cell + dir)   # slide one more panel, if it's free
	return true


# ---------------------------------------------------------------- what statuses allow

func can_step() -> bool:
	return not (has_status("root") or has_status("stun") or has_status("sleep") or has_status("freeze"))


func can_attack() -> bool:
	return not (has_status("stun") or has_status("sleep") or has_status("disarm"))


func can_play_skills() -> bool:
	return not (has_status("stun") or has_status("sleep") or has_status("silence"))


func is_blind() -> bool:
	return has_status("blind")


## Multiplier for waiting between moves (Slow). 1.0 = normal, 1.2 = 20% slower.
func move_delay_mult() -> float:
	if has_status("slow"):
		return 1.0 + float(statuses["slow"].get("pct", 0.0))
	return 1.0


## Multiplier for waiting between weapon attacks (Cripple).
func attack_delay_mult() -> float:
	if has_status("cripple"):
		return 1.0 + float(statuses["cripple"].get("pct", 0.0))
	return 1.0


## How many equipped items have this affinity ("tech" or "magic").
## Only Eli has a loadout; player.gd overrides this.
func count_affinity(_affinity: String) -> int:
	return 0


# ---------------------------------------------------------------- taking hits

## A direct hit (weapon, Skill, slam). kind describes the attack ("ground" for
## waves and shots along the floor, "melee" for melee weapons), so armor can
## reduce some kinds of damage and melee hits can shatter Freeze.
## Damage over time (burn, poison...) uses lose_hp() instead, so it never
## triggers Mark, wakes a sleeper, or shatters Freeze.
func take_damage(amount: int, kind: String = "", ignore_shield: bool = false) -> void:
	if hp <= 0 or invuln_time > 0.0:
		return
	amount = modify_incoming_damage(amount, kind)
	# Bonus damage from statuses that a direct hit uses up.
	if has_status("mark"):
		amount += int(statuses["mark"].get("bonus", 0))
		statuses.erase("mark")
	if has_status("sleep"):
		amount += int(statuses["sleep"].get("bonus", 0))   # the waking hit hurts more
		statuses.erase("sleep")
	# Mitch's rule: a "heavy hit" is any melee attack on a frozen target.
	# It works both ways (Eli's melee on enemies, enemy melee on Eli).
	if has_status("freeze") and kind == "melee":
		amount += int(statuses["freeze"].get("bonus", 0))  # the heavy hit shatters the ice
		statuses.erase("freeze")
	if has_status("armor_break"):
		amount = roundi(amount * (1.0 + float(statuses["armor_break"].get("pct", 0.0))))
	# Shield soaks up what it can.
	if shield_hp > 0 and not ignore_shield:
		var absorbed := mini(shield_hp, amount)
		shield_hp -= absorbed
		amount -= absorbed
	flash_time = 0.12
	on_hit()
	lose_hp(amount, Color.WHITE)


## Loses HP with no extra rules (used by damage over time and by take_damage).
func lose_hp(amount: int, text_color: Color) -> void:
	if hp <= 0 or amount <= 0:
		return
	hp = maxi(hp - amount, 0)
	battle.spawn_text(position + Vector2(randf_range(-6, 6), -40), str(amount), text_color)
	if hp == 0:
		# Radiation rule: an irradiated fighter explodes when it dies. The blast
		# is "deferred" (runs at the end of this frame) so a chain of blasts
		# doesn't all happen inside one another.
		if has_status("radiation"):
			battle.call_deferred("radiation_blast", cell, statuses["radiation"].duplicate())
		died.emit(self)


func heal(amount: int) -> void:
	if hp <= 0:
		return
	if has_status("grievous"):
		amount = floori(amount * 0.5)   # Grievous Wounds: healing is cut in half
	hp = mini(hp + amount, max_hp)


## Shields from several sources add up; the longest timer wins.
func add_shield(amount: int, duration: float) -> void:
	shield_hp += amount
	shield_time = maxf(shield_time, duration)


## Override to change damage before it's taken (armor does this).
func modify_incoming_damage(amount: int, _kind: String) -> int:
	return amount


## Override in subclasses to react to being hit.
func on_hit() -> void:
	pass


# ---------------------------------------------------------------- statuses

func has_status(status_name: String) -> bool:
	return statuses.has(status_name)


## Starts or refreshes a status. params holds its numbers, e.g.
## {"time": 1.5} for root or {"damage": 2, "tick": 0.5, "time": 3} for burn.
## Re-applying a status replaces its numbers (refresh), except:
##   - damage/heal over time keeps its tick timer running, so spamming it
##     doesn't delay the next tick;
##   - poison gains a stack (up to max_stacks).
func add_status(status_name: String, params: Dictionary) -> void:
	if hp <= 0 or is_object:
		return
	if immune.has(status_name):
		battle.spawn_text(position + Vector2(0, -48), "immune", Color(1, 0.85, 0.4))
		return
	if CONTROL_STATUSES.has(status_name) and has_status("unstoppable"):
		battle.spawn_text(position + Vector2(0, -48), "immune", Color(1, 0.85, 0.4))
		return
	var entry: Dictionary = params.duplicate()
	if not entry.has("time"):
		entry["time"] = INF   # e.g. Mark lasts until a direct hit uses it
	if status_name == "sleep":
		entry["time"] = minf(float(entry["time"]), SLEEP_MAX_TIME)   # Sleep is capped at 2s
	var old: Dictionary = statuses.get(status_name, {})
	if entry.has("tick"):
		entry["tick"] = maxf(float(entry["tick"]), 0.05)
		entry["timer"] = old.get("timer", entry["tick"])
	if STACKING_STATUSES.has(status_name):
		var max_stacks := maxi(int(entry.get("max_stacks", 1)), 1)
		entry["stacks"] = mini(int(old.get("stacks", 0)) + 1, max_stacks)
	statuses[status_name] = entry


## Starts or refreshes a burn (used by the Fire Module). Burns don't stack.
func apply_burn(damage: int, tick: float, duration: float) -> void:
	add_status("burn", {"damage": damage, "tick": tick, "time": duration})


## Removes every harmful status (Purge Stim, Mending Moss III...).
func cleanse() -> void:
	for status_name in statuses.keys():
		if not HELPFUL_STATUSES.has(status_name):
			statuses.erase(status_name)


func _tick_statuses(delta: float) -> void:
	if hp <= 0:
		return
	# Statuses freeze outside the fight (round intro, after a win), so a Burn
	# can't knock Eli out after he has already won.
	if battle == null or not battle.is_running():
		return
	# keys() makes a copy, so erasing while looping is safe.
	for status_name in statuses.keys():
		var s: Dictionary = statuses[status_name]
		s["time"] -= delta
		if s.has("tick"):
			s["timer"] -= delta
			if s["timer"] <= 0.0:
				s["timer"] += s["tick"]
				_status_tick(status_name, s)
				if hp <= 0:
					return
		if s["time"] <= 0.0:
			statuses.erase(status_name)
	if shield_time > 0.0:
		shield_time -= delta
		if shield_time <= 0.0:
			shield_hp = 0


## One tick of a damage/heal-over-time status. These ignore invulnerability
## and shields, and don't make the target flash.
func _status_tick(status_name: String, s: Dictionary) -> void:
	match status_name:
		"burn":
			lose_hp(int(s.get("damage", 0)), Color(1, 0.55, 0.2))
		"poison":
			lose_hp(int(s.get("damage", 0)) * int(s.get("stacks", 1)), Color(0.6, 1.0, 0.3))
		"radiation":
			lose_hp(int(s.get("damage", 0)) * int(s.get("stacks", 1)), Color(0.85, 1.0, 0.2))
		"regen":
			heal(int(s.get("heal", 0)))


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	flash_time = maxf(flash_time - delta, 0.0)
	invuln_time = maxf(invuln_time - delta, 0.0)
	_tick_statuses(delta)
	queue_redraw()


func _draw() -> void:
	# Blink while invulnerable.
	if is_blinked_out():
		return
	var col := body_color
	if hp <= 0:
		col = Color(0.3, 0.3, 0.3)
	elif flash_time > 0.0:
		col = Color.WHITE
	elif has_status("freeze"):
		col = col.lerp(Color(0.7, 0.9, 1.0), 0.6)
	# Shadow on the panel, then the fighter's own look. Fighters drawn with
	# sprite sheets (Eli) draw their shadow under the sprite themselves.
	if not uses_sprite():
		draw_rect(Rect2(-12, Grid.FEET_Y, 24, 4), Color(0, 0, 0, 0.35))
	draw_body(col)
	if hp <= 0:
		return
	# Flickering flames while burning.
	if has_status("burn"):
		var t := Time.get_ticks_msec() / 90
		for i in 3:
			var x := -8 + i * 8
			var h := 4 + ((t + i * 2) % 4)
			draw_rect(Rect2(x - 2, -24 - h, 4, h), Color(1, 0.5 + 0.1 * i, 0.15, 0.85))
	# Shield: a blue outline around the body.
	if shield_hp > 0:
		draw_rect(shield_rect(), Color(0.5, 0.8, 1.0, 0.8), false, 1.5)
	_draw_status_labels()


## Placeholder status "icons": short labels under the fighter's feet.
func _draw_status_labels() -> void:
	var labels: PackedStringArray = PackedStringArray()
	for status_name in statuses:
		if STATUS_LABELS.has(status_name):
			labels.append(STATUS_LABELS[status_name])
	if labels.is_empty():
		return
	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(-30, 15), " ".join(labels), HORIZONTAL_ALIGNMENT_CENTER, 60, Grid.FONT_TINY, Color(1, 0.95, 0.6))


## True during the "off" half of the invulnerability blink (draw nothing then).
func is_blinked_out() -> bool:
	return invuln_time > 0.0 and int(invuln_time * 20.0) % 2 == 0


## Override in subclasses to draw the fighter.
func draw_body(_col: Color) -> void:
	pass


## True if this fighter is drawn with sprite sheets instead of draw_body()
## shapes. Only Eli can be, for now (see player.gd and eli_sprite.gd).
func uses_sprite() -> bool:
	return false


## The box drawn around the fighter while it has a shield. Override for
## fighters of a different size.
func shield_rect() -> Rect2:
	return Rect2(-14, -34, 28, 40)
