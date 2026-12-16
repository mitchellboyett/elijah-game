extends Node
## RunManager (autoload): one roguelike run, from the teleporter to the results.
##
## It only holds the run's DATA (difficulty, which round, Eli's HP, rewards)
## and picks each round's enemies. The battle scene (battle.gd) does the
## fighting and asks this node what to set up, then tells it how the round went:
##
##   Loadout screen --start_run("easy")--> battle.tscn, round 1
##   battle won  --complete_round()-->  rewards, heal --next_round()--> reload battle.tscn
##   last round won, or Eli downed --> results panel --leave_run()--> main menu
##
## Being an autoload means Godot creates it once when the game starts and it
## stays alive while scenes change, which is how Eli's HP and the round number
## survive from one battle to the next. Use it from anywhere as `RunManager`
## (project.godot registers it). battle.gd looks it up by path instead, so the
## battle still runs if the autoload isn't registered yet.
##
## Everything it needs from the save file comes from GameState (the UI stream's
## autoload). Every use is guarded: if GameState isn't there (running
## battle.tscn on its own with F6), a default loadout and deck are used.
## Rules: CLAUDE.md "Run structure". Guide: design/run-and-enemies.md.

signal round_started(round_number: int)
signal run_ended(cleared: bool)

const BATTLE_SCENE := "res://scenes/battle.tscn"
const MENU_SCENE := "res://scenes/ui/main_menu.tscn"
const SCENES_CSV := "res://design/content/scenes.csv"

## Run length, mini boss rounds and healing between rounds (CLAUDE.md).
## The final boss is always the last round.
const RUN_RULES := {
	"easy": {"rounds": 10, "mini_boss_rounds": [5], "heal_pct": 0.10},
	"normal": {"rounds": 15, "mini_boss_rounds": [8], "heal_pct": 0.10},
	"hard": {"rounds": 20, "mini_boss_rounds": [7, 14], "heal_pct": 0.0},
}

# ---- Rewards (placeholder numbers: tweak freely) ----
## Credits after every round won: base + per round number, times the difficulty.
const CREDITS_BASE := 10
const CREDITS_PER_ROUND := 2
const CREDITS_DIFFICULTY_MULT := {"easy": 1.0, "normal": 1.5, "hard": 2.0}
## Extra credits for beating a boss.
const CREDITS_MINI_BOSS := 100
const CREDITS_FINAL_BOSS := 250
## Chance to find a card after a round: base + per round, times the difficulty,
## plus a bonus on boss rounds (collection.md: "grows with the round number and difficulty").
const UNLOCK_CHANCE_BASE := 0.05
const UNLOCK_CHANCE_PER_ROUND := 0.005
const UNLOCK_CHANCE_DIFFICULTY_MULT := {"easy": 1.0, "normal": 1.25, "hard": 1.5}
const UNLOCK_CHANCE_BOSS_BONUS := 0.25
## Gold drops less often than the other colours (collection.md): its weight
## when picking a colour, where every other colour weighs 1.
const GOLD_WEIGHT := 0.5
## Chance that a mystery crystal appears during a round (collection.md). If it
## survives until Eli wins, it pays out a card.
const CRYSTAL_CHANCE := 0.3

## Used when there's no GameState (F6 on battle.tscn) or its loadout is empty.
const DEFAULT_LOADOUT := {
	"armor": {"helmet": "visor_helmet", "breastplate": "", "greaves": "ground_greaves", "boots": "", "amulet": "carbon_amulet"},
	"ranged": "buster",
	"melee": "longsword",
	"module": "fire",
	"tech_color": "teal",
	"magic_color": "violet",
}
## Where bosses start (helpers come from enemy_ai.gd: start_helpers).
const BOSS_START_CELL := Vector2i(6, 1)
## Used if scenes.csv has no scene for a round (it shouldn't happen).
const FALLBACK_ENEMIES := "clunk_test@6,2"

# ---- The contract (design/architecture-v1.md) ----
var difficulty: String = ""
var round_number: int = 0
var eli_hp: int = -1            # carried between rounds; -1 = start at full HP

# ---- More run state
var eli_max_hp: int = 0         # set by the battle (it depends on the armor)
var loadout: Dictionary = {}    # what Eli wears this run
var deck: Array = []            # Skill ids of this run's deck
var current_round: Dictionary = {}   # {kind, name, enemies: [{id, cell}]}
var rounds_cleared: int = 0
var credits_earned: int = 0
var cards_found: Array = []     # [{id, name, color}]
var last_result_cleared := false
var abandoned := false

var _in_run := false
var _scenes: Array = []         # approved rows of scenes.csv (read once)


# ---------------------------------------------------------------- the contract

## Starts a run on "easy", "normal" or "hard". Reads the loadout and deck from
## GameState, sets up round 1 and opens the battle scene.
## open_battle = false: battle.gd is already open and only needs the data (F6 testing).
func start_run(new_difficulty: String, open_battle: bool = true) -> void:
	if not RUN_RULES.has(new_difficulty):
		push_warning("RunManager: unknown difficulty '%s'; using easy" % new_difficulty)
		new_difficulty = "easy"
	Content.load_all()
	difficulty = new_difficulty
	round_number = 1
	eli_hp = -1
	eli_max_hp = 0
	rounds_cleared = 0
	credits_earned = 0
	cards_found = []
	abandoned = false
	last_result_cleared = false
	loadout = _read_loadout()
	deck = _read_deck()
	_in_run = true
	_build_round()
	if open_battle:
		_change_scene(BATTLE_SCENE)


func is_in_run() -> bool:
	return _in_run


# ---------------------------------------------------------------- run facts

func total_rounds() -> int:
	return int(RUN_RULES.get(difficulty, RUN_RULES["easy"])["rounds"])


## "regular", "mini_boss" or "final_boss" for a round number.
func round_kind(number: int) -> String:
	if number >= total_rounds():
		return "final_boss"
	var minis: Array = RUN_RULES.get(difficulty, RUN_RULES["easy"])["mini_boss_rounds"]
	if minis.has(number):
		return "mini_boss"
	return "regular"


func is_boss_round() -> bool:
	return round_kind(round_number) != "regular"


## Which difficulty versions enemies should use (see EnemyAI.pick):
## ["hard_late", "hard"] for the second Hard mini boss, else just [difficulty].
func variant_keys() -> Array:
	var keys: Array = []
	var minis: Array = RUN_RULES.get(difficulty, RUN_RULES["easy"])["mini_boss_rounds"]
	if minis.size() > 1 and round_number == minis[minis.size() - 1]:
		keys.append(difficulty + "_late")
	keys.append(difficulty)
	return keys


## Called by the battle when a round's board appears.
func begin_round() -> void:
	round_started.emit(round_number)


# ---------------------------------------------------------------- rounds

## Picks the enemies for the current round:
##   regular rounds: a random approved scene for this difficulty and round
##     (scenes.csv; each round has its own scenes, so none repeat in a run);
##   boss rounds: a random boss of that tier for this difficulty (enemies.csv),
##     plus its helpers (enemy_ai.gd "start_helpers").
func _build_round() -> void:
	var kind := round_kind(round_number)
	current_round = {"kind": kind, "name": "", "enemies": []}
	if kind == "regular":
		var options: Array = []
		for row in _get_scenes():
			if String(row.get("difficulty", "")) == difficulty and String(row.get("round", "")).to_int() == round_number:
				options.append(row)
		if options.is_empty():
			push_warning("RunManager: no approved scene for %s round %d; using a test Clunk" % [difficulty, round_number])
			current_round["enemies"] = parse_enemies(FALLBACK_ENEMIES)
			return
		var scene_row: Dictionary = options.pick_random()
		current_round["name"] = String(scene_row.get("name", ""))
		current_round["enemies"] = parse_enemies(String(scene_row.get("enemies", "")))
		return
	var boss_id := _pick_boss(kind)
	var boss_def := EnemyAI.get_def(boss_id)
	var list: Array = [{"id": boss_id, "cell": BOSS_START_CELL}]
	var helpers: Array = EnemyAI.pick(boss_def, "start_helpers", variant_keys(), [])
	list.append_array(parse_enemies("; ".join(PackedStringArray(helpers))))
	current_round["enemies"] = list
	current_round["name"] = String(Content.enemies().get(boss_id, {}).get("name", boss_id))


## A random boss of this tier ("mini_boss" / "final_boss") that may appear on
## this difficulty (enemies.csv `difficulty` column: "all" or a list).
func _pick_boss(tier: String) -> String:
	var options: Array = []
	var all_enemies := Content.enemies()
	for id in all_enemies:
		var row: Dictionary = all_enemies[id]
		if String(row.get("tier", "")) != tier:
			continue
		var allowed := String(row.get("difficulty", "all")).to_lower()
		if allowed == "all" or allowed.contains(difficulty):
			options.append(id)
	if options.is_empty():
		push_warning("RunManager: no %s in enemies.csv for %s; using a test Clunk" % [tier, difficulty])
		return "clunk_test"
	return options.pick_random()


## "clunk_rivet@6,1; amal_bilehopper@5,3" -> [{id, cell}, ...]
static func parse_enemies(text: String) -> Array:
	var out: Array = []
	for part in text.split(";", false):
		# String(...) gives `piece` a known type, so `:=` can infer it.
		var piece := String(part).strip_edges()
		var at := piece.find("@")
		if at < 0:
			continue
		var coords := piece.substr(at + 1).split(",")
		if coords.size() < 2:
			continue
		out.append({
			"id": piece.substr(0, at).strip_edges(),
			"cell": Vector2i(coords[0].strip_edges().to_int(), coords[1].strip_edges().to_int()),
		})
	return out


func _get_scenes() -> Array:
	if _scenes.is_empty():
		for row in Content.read_csv(SCENES_CSV):
			if Content.PLAYABLE_STATUSES.has(String(row.get("status", "")).to_lower()):
				_scenes.append(row)
	return _scenes


## The battle calls this the moment a round is won. Gives the rewards, heals
## between rounds (Easy/Normal) and remembers Eli's HP. Returns what happened,
## for the round-clear banner: {credits, card ({} or {id, name, color}), healed, run_cleared}.
func complete_round(hp: int, max_hp: int) -> Dictionary:
	var kind := round_kind(round_number)
	rounds_cleared = round_number
	eli_max_hp = max_hp
	var credits := roundi((CREDITS_BASE + CREDITS_PER_ROUND * round_number) * float(CREDITS_DIFFICULTY_MULT.get(difficulty, 1.0)))
	if kind == "mini_boss":
		credits += CREDITS_MINI_BOSS
	elif kind == "final_boss":
		credits += CREDITS_FINAL_BOSS
	credits_earned += credits
	_gs_call("add_credits", [credits])
	var card := _roll_card(kind)
	var run_cleared := round_number >= total_rounds()
	var healed := 0
	if not run_cleared:
		var heal_pct: float = RUN_RULES[difficulty]["heal_pct"]
		healed = mini(ceili(max_hp * heal_pct) if heal_pct > 0.0 else 0, max_hp - hp)
	eli_hp = hp + healed
	if run_cleared:
		end_run(true)
	return {"credits": credits, "card": card, "healed": healed, "run_cleared": run_cleared}


## Moves on to the next round (the battle then reloads its scene).
func next_round() -> void:
	round_number += 1
	_build_round()


## Ends the run. cleared = every round won. quit = the player quit from the pause menu.
func end_run(cleared: bool, quit: bool = false) -> void:
	if not _in_run:
		return
	_in_run = false
	last_result_cleared = cleared
	abandoned = quit
	if cleared:
		_gs_call("record_run_cleared", [difficulty])
	_gs_call("save_game", [])
	run_ended.emit(cleared)


## After the results panel: back to the main menu (or, if the menus aren't
## there yet, start a fresh test run in the battle scene).
func leave_run() -> void:
	if ResourceLoader.exists(MENU_SCENE):
		_change_scene(MENU_SCENE)
	else:
		_change_scene(BATTLE_SCENE)


# ---------------------------------------------------------------- rewards

## The small chance to find a card: a random approved card in a random colour.
func _roll_card(kind: String) -> Dictionary:
	var chance := UNLOCK_CHANCE_BASE + UNLOCK_CHANCE_PER_ROUND * round_number
	chance *= float(UNLOCK_CHANCE_DIFFICULTY_MULT.get(difficulty, 1.0))
	if kind != "regular":
		chance += UNLOCK_CHANCE_BOSS_BONUS
	if randf() >= chance:
		return {}
	return _give_random_card()


## A mystery crystal survived the round: it always pays out a card.
func award_crystal() -> Dictionary:
	return _give_random_card()


## Picks a random card in a random colour, gives it to the player (GameState)
## and remembers it for the results. {} if there are no cards at all.
func _give_random_card() -> Dictionary:
	var pool := _card_pool()
	if pool.is_empty():
		return {}
	var picked: Dictionary = pool.pick_random()
	var color := "none" if picked["colorless"] else random_color()
	_gs_call("add_card", [picked["id"], color])
	var found := {"id": picked["id"], "name": picked["name"], "color": color}
	cards_found.append(found)
	return found


## Every card that can drop: playable Skills, weapons (not the starters),
## armor and modules. Human weapons are colourless.
func _card_pool() -> Array:
	var pool: Array = []
	var skills := Content.skills()
	for id in skills:
		if skills[id].get("supported", false):
			pool.append({"id": id, "name": skills[id].get("name", id), "colorless": false})
	var weapons := Content.weapons()
	for id in weapons:
		var family := String(weapons[id].get("family", "")).to_lower()
		if family == "default" or not weapons[id].get("supported", false):
			continue   # the starter Buster and Longsword never drop
		pool.append({"id": id, "name": weapons[id].get("name", id), "colorless": family == "human"})
	for sheet in [Content.armor(), Content.modules()]:
		for id in sheet:
			pool.append({"id": id, "name": sheet[id].get("name", id), "colorless": false})
	return pool


## A random card colour; gold is rarer (GOLD_WEIGHT).
static func random_color() -> String:
	var total := 0.0
	for c in CardColors.ORDER:
		total += GOLD_WEIGHT if c == "gold" else 1.0
	var roll := randf() * total
	for c in CardColors.ORDER:
		roll -= GOLD_WEIGHT if c == "gold" else 1.0
		if roll <= 0.0:
			return c
	return "red"


# ---------------------------------------------------------------- GameState (guarded)

## The GameState autoload, or null if it isn't there (F6 on battle.tscn).
## Found through the SceneTree, so this works even before RunManager itself is
## added to the tree.
func _game_state() -> Node:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return null
	return tree.root.get_node_or_null("GameState")


## Calls a GameState function if GameState and that function exist.
func _gs_call(method: String, args: Array):
	var gs := _game_state()
	if gs == null or not gs.has_method(method):
		return null
	return gs.callv(method, args)


func _read_loadout() -> Dictionary:
	var result: Dictionary = DEFAULT_LOADOUT.duplicate(true)
	var gs := _game_state()
	if gs == null:
		return result
	var saved = gs.get("loadout")
	if not (saved is Dictionary) or saved.is_empty():
		return result
	# duplicate(true) = a deep copy (the inner armor Dictionary too), so nothing
	# the run does to its loadout can change the saved one, and vice versa.
	var saved_copy: Dictionary = saved.duplicate(true)
	for key in saved_copy:
		result[key] = saved_copy[key]
	return result


func _read_deck() -> Array:
	var ids: Array = []
	var from_save = _gs_call("get_active_deck", [])
	if from_save is Array:
		for id in from_save:
			if not Skills.get_skill(String(id)).is_empty():
				ids.append(String(id))
	if ids.is_empty():
		ids = Skills.build_test_deck()   # no save (F6) or an empty deck: every built Skill
	return ids


func _change_scene(path: String) -> void:
	var tree := Engine.get_main_loop() as SceneTree
	if tree == null:
		return
	tree.paused = false   # never leave the next scene paused
	tree.change_scene_to_file.call_deferred(path)
