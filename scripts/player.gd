extends Fighter
## Eli. Moves exactly one panel per button press. Attacks with his ranged
## weapon (tap = normal shot; hold then release = charged shot, if the weapon
## has one) or his melee weapon. Only one of the two can attack at a time.
## Also plays Skills (the Cards in his hand of 3).
##
## He is drawn with layered sprite sheets (eli_sprite.gd): body + one layer per
## piece of gear, each gear layer tinted with the run's tech or magic colour.
## If the body sheet is missing, the old rectangle Eli is drawn instead.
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
## Slow on Eli: he moves one panel per press, so Slow instead makes him wait
## between steps: this many seconds per 100% of Slow (Slow 30% -> 0.24s).
const SLOW_STEP_GAP_PER_PCT := 0.8

# ---- Loadout ----
# In a run these are replaced by the loadout from the Loadout screen (see
# apply_loadout, called by battle.gd with RunManager.loadout). The values
# below are only used if there is none.
# Weapon ids are rows in design/content/weapons.csv. Try e.g. "needle_rifle",
# "ember_wand", "hand_crossbow" (ranged) or "pulse_lance", "frost_sickle",
# "hatchet" (melee). Unsupported or wrong-type ids fall back to the starters.
var ranged_weapon := "buster"
var melee_weapon := "longsword"
var module := "fire"                                                 # modules.csv id ("" = none)
var armor := ["visor_helmet", "ground_greaves", "carbon_amulet"]  # armor.csv ids
# The run's two colours (CardColors.ORDER): tech gear shows the tech colour on
# its accents, magic gear the magic colour. "gold" turns those items fully gold.
var tech_color := "teal"
var magic_color := "violet"

# ---- Debug: art test keys (remove or set to false once the loadout screen exists) ----
# F1 = next tech colour, F2 = next magic colour, F3 = make all coloured gear gold,
# F4 = play Eli's next animation (to preview every row of the sprite sheets).
const DEBUG_ART_KEYS := true
var debug_force_gold := false
var _debug_anim_row := 0

## Below this much charge, holding the button doesn't show the charge animation
## or ring yet (so a quick tap doesn't flicker).
const CHARGE_SHOW_TIME := 0.15

var charge := 0.0
var attack_cooldown := 0.0   # shared by both weapons: one attack at a time
var busy_time := 0.0         # while > 0, Eli is mid-action and can't act
var swing_show := 0.0        # > 0 while the melee swing is drawn
var eli_sprite: EliSprite    # the layered sprite (see eli_sprite.gd)
var step_gap := 0.0          # > 0 = Slowed and must wait before the next step


## Puts on a loadout from the Loadout screen (GameState.loadout's shape):
##   {armor: {helmet: id, breastplate: id, greaves: id, boots: id, amulet: id},
##    ranged: id, melee: id, module: id, tech_color: name, magic_color: name}
## Empty ids ("") mean nothing in that slot. Call it before adding Eli to the
## board, because _ready works out his max HP from the armor.
func apply_loadout(loadout: Dictionary) -> void:
	ranged_weapon = String(loadout.get("ranged", ranged_weapon))
	melee_weapon = String(loadout.get("melee", melee_weapon))
	module = String(loadout.get("module", module))
	tech_color = String(loadout.get("tech_color", tech_color))
	magic_color = String(loadout.get("magic_color", magic_color))
	var armor_slots = loadout.get("armor", null)
	if armor_slots is Dictionary:
		armor = []
		for slot in armor_slots:
			var id := String(armor_slots[slot])
			if id == "":
				continue
			if Content.armor().has(id) or Armor.DATA.has(id):
				armor.append(id)
			else:
				push_warning("Player: no approved armor '%s'; slot %s left empty" % [id, slot])


func _ready() -> void:
	team = Team.PLAYER
	max_hp = 100 + int(armor_bonus("max_hp", 0.0))
	hp = max_hp
	body_color = Color(0.3, 0.55, 1.0)
	ranged_weapon = Weapons.pick(ranged_weapon, "ranged")
	melee_weapon = Weapons.pick(melee_weapon, "melee")
	# The layered sprite. It stands on Eli's feet line and is drawn BEHIND this
	# node's own drawing, so the swing arc, charge ring, flames, shield box and
	# status labels (drawn in _draw) appear on top of him.
	eli_sprite = EliSprite.new()
	eli_sprite.position = Vector2(0, Grid.FEET_Y)
	eli_sprite.show_behind_parent = true
	add_child(eli_sprite)
	_dress_sprite()
	eli_sprite.play("teleport_in")   # Eli beams onto the board


func _process(delta: float) -> void:
	super(delta)
	swing_show = maxf(swing_show - delta, 0.0)
	_update_sprite()
	if not battle.is_running():
		charge = 0.0
		return
	attack_cooldown = maxf(attack_cooldown - delta, 0.0)
	busy_time = maxf(busy_time - delta, 0.0)
	step_gap = maxf(step_gap - delta, 0.0)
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
		if step_gap > 0.0:
			return   # Slowed: still catching his breath from the last step
		if step(dir):  # one panel per press (ice may slide him one more)
			_play_anim("step")
			if has_status("slow"):
				step_gap = float(statuses["slow"].get("pct", 0.0)) * SLOW_STEP_GAP_PER_PCT


## Adds up (for "max_hp") or multiplies (for "_mult" stats) a bonus across all armor.
## Reads armor.csv (max_hp, perk_stat, perk_value); armor.gd is the fallback for
## a piece with no CSV row.
func armor_bonus(stat: String, base: float) -> float:
	var value := base
	for id in armor:
		var row: Dictionary = Content.armor().get(id, {})
		var amount := 0.0
		var has_it := false
		if not row.is_empty():
			if stat == "max_hp":
				amount = String(row.get("max_hp", "0")).to_float()
				has_it = true
			elif String(row.get("perk_stat", "")) == stat:
				amount = String(row.get("perk_value", "0")).to_float()
				has_it = true
		elif Armor.DATA.has(id) and Armor.DATA[id].has(stat):
			amount = float(Armor.DATA[id][stat])
			has_it = true
		if not has_it:
			continue
		if stat.ends_with("_mult"):
			value *= amount
		else:
			value += amount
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
	if module == "" or not Modules.DATA.has(module):
		return   # no module, or one whose effect isn't built yet (see modules.gd)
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
		_play_anim("shoot")
	# Hold: build up a charge (not while swinging), if this weapon can charge.
	if has_charge and Input.is_action_pressed("buster") and swing_show <= 0.0:
		charge += delta
	# Release after a full charge: fire the charged shot.
	if Input.is_action_just_released("buster"):
		if has_charge and charge >= charge_time() and _can_attack():
			battle.runner.run_weapon(weapon, self, true)
			attack_cooldown = fire_rate()
			_play_anim("shoot")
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
	_play_anim("swing")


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
				_play_anim("cast")
			return


func on_hit() -> void:
	invuln_time = HIT_INVULN
	_play_anim("hurt")


# ---------------------------------------------------------------- sprite

## Eli is drawn by sprite sheets whenever the body sheet loaded.
func uses_sprite() -> bool:
	return eli_sprite != null and eli_sprite.has_body()


## The shield box fits the taller sprite.
func shield_rect() -> Rect2:
	if uses_sprite():
		return Rect2(-21, Grid.FEET_Y - 68, 42, 72)
	return super()


## Starts a sprite animation (does nothing if there's no sprite).
func _play_anim(anim_name: String) -> void:
	if eli_sprite != null:
		eli_sprite.play(anim_name)


## Puts Eli's gear on the sprite layers and gives each piece its colour.
## Call again whenever the loadout or the run colours change.
func _dress_sprite() -> void:
	if eli_sprite == null:
		return
	eli_sprite.set_layer("body", "body")
	# Which item goes on which layer. Armor goes on its slot's layer
	# (armor.csv `slot` column); the weapons have a layer each.
	var gear := {"weapon_melee": melee_weapon, "weapon_ranged": ranged_weapon}
	for id in armor:
		var slot := String(Content.armor().get(id, {}).get("slot", ""))
		if slot == "" and Armor.DATA.has(id):
			slot = Armor.DATA[id]["slot"]   # fallback if the CSV row is missing
		if slot != "":
			gear[slot] = id
	for layer_name in EliSprite.LAYERS:
		if layer_name == "body":
			continue
		var item_id: String = gear.get(layer_name, "")
		eli_sprite.set_layer(layer_name, item_id)
		if item_id == "":
			continue
		var color_name := _item_color(layer_name, item_id)
		# Gold turns the whole item gold. The F3 debug toggle forces it on every
		# coloured item; colourless items (human weapons, starters) never go gold.
		var gold := color_name == "gold" or (debug_force_gold and color_name != "")
		eli_sprite.set_accent(layer_name, CardColors.shades(color_name), gold)


## The card colour an equipped item shows: the run's tech colour for tech gear,
## the magic colour for magic gear, "" (neutral grey) for everything else.
## Armor says tech/magic in its `affinity` column; weapons in their `family`.
func _item_color(layer_name: String, id: String) -> String:
	var affinity := ""
	if layer_name.begins_with("weapon_"):
		affinity = String(Weapons.get_weapon(id).get("family", ""))
	else:
		affinity = String(Content.armor().get(id, {}).get("affinity", ""))
	# Lower-case it, so "Tech" typed in the sheet still counts as "tech".
	affinity = affinity.strip_edges().to_lower()
	if affinity == "tech":
		return tech_color
	if affinity == "magic":
		return magic_color
	return ""


## Every frame: picks the animation to return to, and shows hits, blinking
## and freeze on the sprite (the old shapes did this with colours in _draw).
func _update_sprite() -> void:
	if eli_sprite == null:
		return
	if hp <= 0:
		eli_sprite.play("defeat")
	elif battle.is_won():
		eli_sprite.play("teleport_out")   # Eli beams out after a win
	# Holding a charge loops the charge animation instead of idle.
	eli_sprite.base_anim = "charge" if charge > CHARGE_SHOW_TIME else "idle"
	# No body sheet: hide the layers; draw_body() draws the old shapes.
	# Blink while invulnerable, but only during the fight: the killing hit and
	# a win can leave invuln_time running, and blinking would hide most of the
	# defeat / teleport_out animation.
	var blinking: bool = is_blinked_out() and battle.is_running()   # typed: `battle` has no declared type, so Godot cannot infer it
	eli_sprite.visible = eli_sprite.has_body() and not blinking
	# modulate multiplies every pixel's colour: above 1 brightens (hit flash),
	# a blue tint shows Freeze.
	var tint := Color.WHITE
	if hp > 0 and flash_time > 0.0:
		tint = Color(2.5, 2.5, 2.5)
	elif hp > 0 and has_status("freeze"):
		tint = Color(0.7, 0.9, 1.0)
	eli_sprite.modulate = tint


## Debug keys F1-F4 (see DEBUG_ART_KEYS at the top). _unhandled_input gets
## key presses the game's actions didn't already use.
func _unhandled_input(event: InputEvent) -> void:
	if not DEBUG_ART_KEYS or eli_sprite == null:
		return
	var key := event as InputEventKey
	if key == null or not key.pressed or key.echo:
		return
	var message := ""
	match key.physical_keycode:
		KEY_F1:
			tech_color = CardColors.next(tech_color)
			message = "tech colour: " + tech_color
		KEY_F2:
			magic_color = CardColors.next(magic_color)
			message = "magic colour: " + magic_color
		KEY_F3:
			debug_force_gold = not debug_force_gold
			message = "all gold: " + ("on" if debug_force_gold else "off")
		KEY_F4:
			_debug_anim_row = (_debug_anim_row + 1) % EliSprite.ANIMATIONS.size()
			var anim_name: String = EliSprite.ANIMATIONS[_debug_anim_row]["name"]
			eli_sprite.play(anim_name, true)
			message = "anim: " + anim_name
		_:
			return
	_dress_sprite()
	battle.spawn_text(position + Vector2(0, -78), message, Color(1, 1, 0.7))


func draw_body(col: Color) -> void:
	var arm := Vector2(8, -12)   # where swings and the charge ring are centred
	if uses_sprite():
		arm = Vector2(10, -26)     # roughly Eli's arm on the 64x80 sprite
	else:
		# Fallback look (no sprite sheet): body, head, visor facing right.
		draw_rect(Rect2(-8, -22, 16, 26), col)
		draw_rect(Rect2(-6, -31, 12, 10), col.lightened(0.25))
		draw_rect(Rect2(0, -28, 6, 3), Color(0.6, 1.0, 1.0))
	# Melee swing: an arc as long as the weapon's reach.
	if swing_show > 0.0:
		var reach: float = Weapons.get_weapon(melee_weapon).get("reach", 1) * Grid.TILE.x
		var a := 1.0 - swing_show / SWING_SHOW_TIME
		draw_arc(arm, reach, -0.9 + a * 0.6, 0.5 + a * 0.6, 16, Color(0.9, 0.95, 1.0, 0.9), 3.0)
	# Charge ring.
	if charge > CHARGE_SHOW_TIME:
		var ratio := minf(charge / charge_time(), 1.0)
		var ring := Color(0.5, 1, 1) if ratio >= 1.0 else Color(1, 1, 1, 0.6)
		var radius := 22.0 if uses_sprite() else 17.0
		draw_arc(Vector2(0, arm.y), radius, -PI / 2, -PI / 2 + TAU * ratio, 32, ring, 2.0)
