class_name Enemy
extends Fighter
## One enemy on the board. There's no code per enemy: everything it does comes
## from data.
##   - enemies.csv (via Content.enemies()): name, faction, HP, columns it may use.
##   - scripts/enemies/enemy_ai.gd: its movement pattern and attack triggers.
##   - scripts/enemies/enemy_moves.gd: how each movement pattern works.
##   - scripts/effect_runner.gd: what each attack block does (the same blocks
##     Eli's Skills use, aimed the other way).
## This file only runs timers: when to move, when each attack starts, boss
## phases, stances and the Facsimile's hand. And it draws the placeholder body.
##
## The rhythm (Battle Network style): an enemy moves on its own timer; when an
## attack starts it stands still and shows a warning (the attack's delay/tell),
## then the hit lands. One attack at a time, with a short gap after each.
## Statuses: Stun and Sleep pause everything; Disarm stops attacks; Root/Freeze
## stop moves; Slow stretches its move timer; Cripple stretches its attack timers.

## Pause after an attack before the same enemy can start another one.
const ATTACK_GAP := 0.4
## Extra wait before an enemy's first attacks in a round (min, max seconds),
## so a round never opens with every enemy firing at once.
const FIRST_ATTACK_DELAY := Vector2(0.6, 1.6)
## Placeholder colours by faction (Clunks orange, Amalgamites purple).
const FACTION_COLORS := {
	"clunk": Color(0.95, 0.55, 0.2),
	"amalgamite": Color(0.62, 0.35, 0.9),
	"cybyte": Color(0.8, 0.3, 0.35),
	"hybrid": Color(0.85, 0.4, 0.75),
}
const ATTACK_COLORS := {
	"clunk": Color(1.0, 0.6, 0.25),
	"amalgamite": Color(0.8, 0.45, 1.0),
	"cybyte": Color(1.0, 0.35, 0.35),
	"hybrid": Color(1.0, 0.45, 0.85),
}
## How many of the Facsimile's next Skills float over its head.
const HAND_SHOWN := 3

# ---- who it is
var enemy_id := ""            # the id it was spawned as (e.g. "clunk_rivet")
var behaviour_id := ""        # whose behaviour it runs (itself, or a stand-in)
var display_name := ""
var initials := ""
var faction := ""
var tier := "regular"
var def: Dictionary = {}      # its entry in EnemyAI.DEFS
var variants: Array = []      # difficulty keys to look for, e.g. ["hard_late", "hard"]
var gap_mult := 1.0           # bosses: Easy waits longer between attacks, Hard less
var summoner = null           # who summoned it (for "max 2" counts); may be freed
var tech_tint := Color(0.2, 0.7, 0.7)    # the Facsimile wears Eli's colours
var magic_tint := Color(0.5, 0.3, 0.8)

# ---- moving
var move: Dictionary = {}     # parsed movement pattern (EnemyMoves.parse)
var move_timer := 1.0
var move_state: Dictionary = {}          # memory for the pattern (rail direction...)
var pending_cell := Vector2i(-1, -1)     # where a told move will land
var pending_time := 0.0                  # > 0 while showing where it's going
var pending_kind := ""                   # "teleport", "hop" or "burrow"

# ---- attacking
var triggers: Array = []      # every(...) triggers that are active now
var phase_triggers: Array = []
var stance_triggers: Array = []
var on_death_steps: Array = []
var on_move_steps: Array = []
var busy := 0                 # > 0 while an attack is running (it stands still)
var rest_time := 0.0          # gap after an attack
var pose := ""                # "windup", "recover", "phase", "stance" (for drawing)
var pose_time := 0.0
var sweep_upward := false     # row_sweep alternates top-down / bottom-up

# ---- bosses
var phases: Array = []
var phase_index := 0
var stances: Array = []
var stance_index := 0
var stance_timer := 0.0
var stance_every := 0.0
var stance_tell := 1.0
var stance_tell_time := 0.0   # > 0 while it switches stance (no attacks)
var hand_cards: Array = []    # [{name, steps}]
var hand_queue: Array = []    # indexes into hand_cards; the first HAND_SHOWN are shown
var hand_timer := 0.0
var hand_every := 0.0
var hand_tell := 1.0
var hand_glow := 0.0          # > 0 while the Skill being played glows (its tell)
var hand_playing := ""        # name of the Skill being played


## Sets everything up from the data. Called by battle.gd before the enemy is
## added to the board. variant_keys: see EnemyAI.pick (difficulty versions).
func setup_enemy(p_battle, id: String, start_cell: Vector2i, variant_keys: Array) -> void:
	setup(p_battle, start_cell)
	team = Team.ENEMY
	enemy_id = id
	variants = variant_keys
	behaviour_id = EnemyAI.resolve_id(id)
	def = EnemyAI.get_def(behaviour_id)
	# Stats come from the enemy's CSV row (minions have none: their stats are
	# in enemy_ai.gd). A stand-in keeps the real enemy's name and HP.
	var row: Dictionary = Content.enemies().get(id, {})
	if row.is_empty():
		row = Content.enemies().get(behaviour_id, {})
	display_name = String(row.get("name", def.get("name", id)))
	if behaviour_id != id:
		display_name += " (stand-in)"
	faction = String(row.get("faction", def.get("faction", "clunk"))).to_lower()
	tier = String(row.get("tier", "minion"))
	initials = _make_initials(display_name)
	max_hp = _starting_hp(row)
	hp = max_hp
	can_use_neutral = _uses_neutral(row)
	immune = def.get("immune", []).duplicate()
	gap_mult = float(EnemyAI.pick(def, "gap_mult", variants, 1.0))
	body_color = FACTION_COLORS.get(faction, FACTION_COLORS["clunk"])
	# A small shade shift per enemy type, so two kinds side by side look different.
	body_color = body_color.lightened(float(absi(hash(behaviour_id)) % 5) * 0.05)
	attack_color = ATTACK_COLORS.get(faction, ATTACK_COLORS["clunk"])
	# Phases: bosses list them; everyone else has a single phase made of the def itself.
	phases = EnemyAI.pick(def, "phases", variants, [def])
	_setup_hand()
	_enter_phase(0, false)
	move_timer = _roll(float(move.get("min", 1.0)), float(move.get("max", 1.0))) + randf_range(0.0, 0.4)


## HP: bosses (per difficulty) and minions give it in enemy_ai.gd;
## regular enemies use the `hp` column of enemies.csv.
func _starting_hp(row: Dictionary) -> int:
	if behaviour_id == enemy_id:
		var from_def = EnemyAI.pick(def, "hp", variants, null)
		if from_def != null:
			return maxi(int(from_def), 1)
	var text := String(row.get("hp", ""))
	if text.is_valid_int():
		return maxi(text.to_int(), 1)
	return 150


## "own side + neutral (3-7)" -> true; "own side only (5-7)" -> false.
func _uses_neutral(row: Dictionary) -> bool:
	if def.has("neutral"):
		return bool(def["neutral"])
	var columns := String(row.get("columns", "")).to_lower()
	return columns.begins_with("own side + neutral")


## "Rivet Turret" -> "RT", "Bilehopper" -> "BI".
static func _make_initials(full_name: String) -> String:
	var words := full_name.replace("(stand-in)", "").replace("The ", "").strip_edges().split(" ", false)
	if words.is_empty():
		return "?"
	if words.size() == 1:
		return words[0].substr(0, 2).to_upper()
	return (words[0].substr(0, 1) + words[1].substr(0, 1)).to_upper()


# ---------------------------------------------------------------- phases, stances, hand

## Starts a phase: its movement, its attacks, its stances. A phase change
## (bosses at 50%, 65%...) cancels every pending attack (epoch + 1), makes it
## invulnerable for a moment and runs the phase's "enter" steps (helpers).
func _enter_phase(index: int, announce: bool) -> void:
	phase_index = index
	var phase: Dictionary = phases[index]
	if announce:
		epoch += 1          # attacks already warned about are cancelled
		busy = 0
		rest_time = 0.0
		pending_time = 0.0
		pending_kind = ""   # a told move (teleport, burrow) is cancelled too
		battle.clear_warnings_from(self)
		invuln_time = maxf(invuln_time, float(phase.get("invuln", 1.5)))
		set_pose("phase", invuln_time)
		battle.spawn_text(position + Vector2(0, -60), "PHASE %d" % (index + 1), Color(1, 0.4, 0.4))
	if phase.has("neutral"):
		can_use_neutral = bool(phase["neutral"])
	move = EnemyMoves.parse(String(EnemyAI.pick(phase, "move", variants, "still")))
	move_state = {}
	phase_triggers = _build_triggers(EnemyAI.pick(phase, "attacks", variants, []))
	stances = EnemyAI.pick(phase, "stances", variants, [])
	stance_triggers = []
	if not stances.is_empty():
		stance_every = float(EnemyAI.pick(phase, "stance_every", variants, 8.0)) * gap_mult
		stance_tell = float(EnemyAI.pick(phase, "stance_tell", variants, 1.0))
		_set_stance(0)
	triggers = phase_triggers + stance_triggers
	var enter_text := String(EnemyAI.pick(phase, "enter", variants, ""))
	if enter_text != "":
		battle.runner.run_enemy_attack(self, EnemyAI.parse_attack(enter_text), false)


func _set_stance(index: int) -> void:
	stance_index = index
	stance_timer = stance_every
	var stance: Dictionary = stances[index]
	move = EnemyMoves.parse(String(EnemyAI.pick(stance, "move", variants, "still")))
	move_state = {}
	stance_triggers = _build_triggers(EnemyAI.pick(stance, "attacks", variants, []))
	triggers = phase_triggers + stance_triggers


## The Facsimile's hand: a shuffled queue of its Skill copies.
func _setup_hand() -> void:
	var hand: Dictionary = EnemyAI.pick(def, "hand", variants, {})
	if hand.is_empty():
		return
	hand_every = float(hand.get("every", 6.0)) * gap_mult
	hand_tell = float(hand.get("tell", 1.0))
	hand_timer = hand_every
	for card in hand.get("cards", []):
		hand_cards.append({"name": card["name"], "steps": EnemyAI.parse_attack(String(card["effects"]))})
	_refill_hand_queue()


func _refill_hand_queue() -> void:
	while hand_queue.size() < HAND_SHOWN + 1 and not hand_cards.is_empty():
		var order: Array = range(hand_cards.size())
		order.shuffle()
		hand_queue.append_array(order)


## Turns attack texts into trigger Dictionaries:
##   {steps, min, max, timer, passive, once, fired, eli_in_row, within, on_neutral, needs, arrived}
## on_death / on_move texts are stored separately (they aren't timed).
func _build_triggers(texts: Array) -> Array:
	var out: Array = []
	for text in texts:
		var steps: Array = EnemyAI.parse_attack(String(text))
		if steps.is_empty():
			continue
		var head: Dictionary = steps[0]
		var trigger_name := String(head["block"])
		if trigger_name == "on_death":
			on_death_steps = head.get("inner", [])
			continue
		if trigger_name == "on_move":
			on_move_steps = head.get("inner", [])
			continue
		if trigger_name != "every":
			push_warning("Enemy %s: attack should start with every(...), on_death: or on_move: (%s)" % [enemy_id, text])
			continue
		var options := EffectParser.all_args_text(head)
		var times := EnemyMoves._range_of(EffectParser.arg_text(head, 0))
		var t := {
			"steps": head.get("inner", []),
			"min": times.x,
			"max": times.y,
			"passive": options.contains("passive"),
			"once": options.contains("once"),
			"fired": false,
			"eli_in_row": options.contains("eli_in_row"),
			"within": 0,
			"on_neutral": options.contains("on_neutral"),
			"needs": "",
			"arrived": options.contains("arrived"),
		}
		var within_at := options.find("eli_within")
		if within_at >= 0:
			t["within"] = int(EffectParser.num(options.substr(within_at), 2.0))
		var needs_at := options.find("needs")
		if needs_at >= 0:
			var words := options.substr(needs_at).split(" ", false)
			t["needs"] = String(words[1]).trim_suffix(",") if words.size() > 1 else ""
		# When the first one comes.
		var first_at := options.find("first")
		if first_at >= 0:
			t["timer"] = EffectParser.num(options.substr(first_at), 1.0)
		else:
			t["timer"] = _roll(times.x, times.y) * gap_mult * randf_range(0.5, 1.0) + randf_range(FIRST_ATTACK_DELAY.x, FIRST_ATTACK_DELAY.y)
		out.append(t)
	return out


func _roll(low: float, high: float) -> float:
	return randf_range(low, high) if high > low else low


# ---------------------------------------------------------------- every frame

func _process(delta: float) -> void:
	super(delta)
	if not battle.is_running() or hp <= 0:
		return
	pose_time = maxf(pose_time - delta, 0.0)
	if pose_time <= 0.0:
		pose = ""
	hand_glow = maxf(hand_glow - delta, 0.0)
	_check_phase()
	# Stunned or asleep: everything pauses (its timers stop too).
	if has_status("stun") or has_status("sleep"):
		return
	_tick_stance(delta)
	_tick_triggers(delta)
	_tick_hand(delta)
	_tick_move(delta)


## Bosses: move on to the next phase when HP drops below its threshold.
func _check_phase() -> void:
	if phase_index + 1 >= phases.size():
		return
	var next_phase: Dictionary = phases[phase_index + 1]
	if float(hp) / float(max_hp) < float(next_phase.get("below", 0.0)):
		_enter_phase(phase_index + 1, true)


func _tick_stance(delta: float) -> void:
	if stances.is_empty():
		return
	if stance_tell_time > 0.0:
		stance_tell_time -= delta
		if stance_tell_time <= 0.0:
			_set_stance((stance_index + 1) % stances.size())
		return
	stance_timer -= delta
	if stance_timer <= 0.0 and busy == 0:
		# The tell: the half taking over glows, and no attacks happen meanwhile.
		stance_tell_time = stance_tell
		set_pose("stance", stance_tell)


## Can it start an attack right now?
func _free_to_attack() -> bool:
	return busy == 0 and rest_time <= 0.0 and stance_tell_time <= 0.0 and pending_time <= 0.0 and can_attack()


func _tick_triggers(delta: float) -> void:
	rest_time = maxf(rest_time - delta, 0.0)
	var rate := 1.0 / attack_delay_mult()   # Cripple: attacks come more slowly
	for t in triggers:
		t["timer"] -= delta * rate
		if t["timer"] > 0.0:
			continue
		if t["once"] and t["fired"]:
			continue
		if not _conditions_met(t):
			continue
		if not t["passive"] and not _free_to_attack():
			continue   # waits (timer stays at 0) until it's free
		t["fired"] = true
		t["timer"] = _roll(t["min"], t["max"]) * gap_mult
		battle.runner.run_enemy_attack(self, t["steps"], not t["passive"])
		if not t["passive"]:
			return   # one attack per frame


## The extra conditions a trigger can have (see enemy_ai.gd).
func _conditions_met(t: Dictionary) -> bool:
	var eli: Fighter = battle.player
	var eli_ok: bool = eli != null and is_instance_valid(eli) and eli.hp > 0
	if t["eli_in_row"] and not (eli_ok and eli.cell.y == cell.y):
		return false
	if int(t["within"]) > 0:
		if not (eli_ok and eli.cell.y == cell.y):
			return false
		var gap_cols := cell.x - eli.cell.x
		if gap_cols < 1 or gap_cols > int(t["within"]):
			return false
	if t["on_neutral"] and battle.zone_at(cell) != Grid.Zone.NEUTRAL:
		return false
	if String(t["needs"]) != "" and battle.panels_matching(String(t["needs"])).is_empty():
		return false
	if t["arrived"] and not bool(move_state.get("arrived", false)):
		return false
	return true


## The Facsimile's hand: plays the leftmost Skill every hand_every seconds.
## Silence pauses it (that's what Silence is for on an enemy).
func _tick_hand(delta: float) -> void:
	if hand_cards.is_empty() or has_status("silence"):
		return
	hand_timer -= delta
	if hand_timer > 0.0 or not _free_to_attack():
		return
	hand_timer = hand_every
	var card: Dictionary = hand_cards[hand_queue.pop_front()]
	_refill_hand_queue()
	hand_glow = hand_tell
	hand_playing = String(card["name"])
	battle.spawn_text(position + Vector2(0, -70), card["name"], Color(1, 0.8, 1))
	# Its icon glows for the tell, then the Skill's own warning plays.
	var steps: Array = [EffectParser.parse_block("tell(%s)" % hand_tell)]
	steps.append_array(card["steps"])
	battle.runner.run_enemy_attack(self, steps, true)


func _tick_move(delta: float) -> void:
	if pending_time > 0.0:
		pending_time -= delta
		if pending_time <= 0.0:
			_finish_move()
		return
	if busy > 0 or stance_tell_time > 0.0 or not can_step():
		return
	move_timer -= delta
	if move_timer > 0.0:
		return
	move_timer = _roll(float(move["min"]), float(move["max"])) * move_delay_mult()
	EnemyMoves.take_turn(self)


# ---------------------------------------------------------------- moving

## A move with a tell: show the destination first, then go.
## kind: "teleport" (blink there), "hop" (squat, then jump), "burrow" (sink,
## can't be hit, then surface). tell 0 = go right away.
func start_move(target: Vector2i, tell: float, kind: String) -> void:
	if tell <= 0.0 and kind != "burrow":
		_jump_to(target, kind)
		return
	pending_cell = target
	pending_time = maxf(tell, 0.05)
	pending_kind = kind
	battle.warn_cell(target, pending_time, "move", self)
	if kind == "burrow":
		invuln_time = maxf(invuln_time, pending_time + 0.05)   # underground: can't be hit
	elif kind == "hop":
		set_pose("squat", pending_time)


func _finish_move() -> void:
	var target := pending_cell
	var kind := pending_kind
	pending_kind = ""
	pending_cell = Vector2i(-1, -1)
	if can_move_to(target):
		_jump_to(target, kind)


func _jump_to(target: Vector2i, kind: String) -> void:
	var old_position := position
	if move_to(target) and bool(move.get("afterimage", false)):
		battle.add_afterimage(old_position, body_color)
	if kind == "teleport" or kind == "burrow":
		battle.flash_cell(target, Color(0.8, 0.6, 1.0, 0.6))


## Every move (steps, teleports, knockback) runs the on_move trigger, with
## "landing" = the panel it just left (the Cinder Salamander's lava trail).
func move_to(target: Vector2i) -> bool:
	var old_cell := cell
	if not super(target):
		return false
	if not on_move_steps.is_empty() and battle.is_running():
		battle.runner.run_enemy_attack(self, on_move_steps, false, old_cell)
	return true


## Called by battle.gd when it's defeated, before it's removed.
func run_death_trigger() -> void:
	if on_death_steps.is_empty():
		return
	battle.runner.run_enemy_attack(self, on_death_steps, false, cell, true)


func set_pose(pose_name: String, seconds: float) -> void:
	pose = pose_name
	pose_time = seconds


## Underground (burrowing) it's drawn as a mound instead of blinking.
func is_blinked_out() -> bool:
	if pending_kind == "burrow":
		return false
	if pose == "phase":
		return false   # phase change: drawn glowing, not blinking
	return super()


func is_burrowed() -> bool:
	return pending_kind == "burrow" and pending_time > 0.0


# ---------------------------------------------------------------- drawing

func draw_body(col: Color) -> void:
	EnemyLook.draw(self, col)


func shield_rect() -> Rect2:
	var size := EnemyLook.body_size(self)
	return Rect2(-size.x / 2.0 - 3.0, Grid.FEET_Y - size.y - 3.0, size.x + 6.0, size.y + 6.0)
