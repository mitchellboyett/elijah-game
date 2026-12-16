extends Node
## GameState: everything that lasts between runs, and the save file.
## It's an "autoload": Godot creates it once when the game starts (before the
## first screen) and keeps it alive, so any script can write GameState.credits,
## GameState.add_card(...), and so on. Set up in Project > Project Settings >
## Globals > Autoload (GameState must stay ABOVE RunManager in that list).
##
## What's saved (as JSON text in user://save.json, so it's easy to read):
##   credits, the collection (which cards you own, in which colours), the 5
##   deck slots, the equipped loadout, saved loadout presets, cleared difficulties.
## Key bindings are saved separately in user://settings.cfg, so deleting the
## save file doesn't reset your controls.
##
## Where is user://? On Windows: %APPDATA%\Godot\app_userdata\<project name>\.
## In Godot: Project > Open User Data Folder. Delete save.json there to start over.
##
## The rules for all of this live in design/architecture-v1.md (the shared
## contract), design/collection.md and design/ui-menus.md.

## Sent whenever credits, cards, decks or the loadout change, so an open
## screen can redraw itself.
signal changed

const SAVE_PATH := "user://save.json"
const SETTINGS_PATH := "user://settings.cfg"
const SAVE_VERSION := 1

## DEBUG: true = you own every approved card in 2-3 colours, plus some credits,
## so the Collection, Loadout and Deck edit screens have something to show.
## Set to false for real play. (Cards it already granted stay in the save file:
## delete user://save.json for a true fresh start.)
const DEBUG_UNLOCK_ALL := true
const DEBUG_CREDITS := 5000

# ---------------------------------------------------------------- game rules (tunable)
## The colour name stored for colourless cards (human weapons, the starters).
const NO_COLOR := "none"
const DECK_SIZE := 20             # Skills in a deck
const MAX_COPIES := 2             # copies of one Skill in a deck
const DECK_SLOT_COUNT := 5        # saved decks (slots 3-5 unlock by clearing runs)
const LOADOUT_PRESET_COUNT := 3   # saved loadouts in the loadout screen's header
const DIFFICULTIES := ["easy", "normal", "hard"]
const ARMOR_SLOTS := ["helmet", "breastplate", "greaves", "boots", "amulet"]
## Eli's HP before armor. Keep in step with player.gd (100 + armor max_hp).
const ELI_BASE_HP := 100
## A new game's run colours (the same ones player.gd used before the loadout screen).
const NEW_GAME_TECH_COLOR := "teal"
const NEW_GAME_MAGIC_COLOR := "violet"
## The gear a new game starts with (ids from armor.csv / modules.csv).
const STARTER_ARMOR := ["visor_helmet", "ground_greaves", "carbon_amulet"]
const STARTER_MODULE := "fire"
## How many different Skills the premade Starter deck uses (2 copies each = 20).
const STARTER_DECK_DIFFERENT_SKILLS := 10
## Recolouring a spare copy (design/collection.md). Gold costs 50% more.
const RECOLOR_COSTS := {"common": 100, "uncommon": 250, "rare": 500, "legendary": 1000}
const GOLD_RECOLOR_MULT := 1.5
## How many copies of a card you keep before the rest count as "spare"
## (recolourable): a 2nd copy of an item, or a 3rd copy of a Skill.
const KEEP_COPIES_GEAR := 1
const KEEP_COPIES_SKILL := 2

# ---------------------------------------------------------------- input actions
## Every action the game uses, in the order Settings > Controls lists them.
const ACTIONS := [
	"move_up", "move_down", "move_left", "move_right",
	"buster", "weapon", "skill_1", "skill_2", "skill_3",
	"pause", "restart",
]
## What Settings shows for each action.
const ACTION_NAMES := {
	"move_up": "Move up",
	"move_down": "Move down",
	"move_left": "Move left",
	"move_right": "Move right",
	"buster": "Ranged weapon (hold to charge)",
	"weapon": "Melee weapon",
	"skill_1": "Skill slot 1",
	"skill_2": "Skill slot 2",
	"skill_3": "Skill slot 3",
	"pause": "Pause / quit run",
	"restart": "Restart (test battle)",
}
## Default keyboard keys (physical keys, so they sit in the same place on any
## keyboard layout). These match battle.gd's KEY_BINDINGS, plus pause.
const DEFAULT_KEYS := {
	"move_left": [KEY_LEFT, KEY_A],
	"move_right": [KEY_RIGHT, KEY_D],
	"move_up": [KEY_UP, KEY_W],
	"move_down": [KEY_DOWN, KEY_S],
	"buster": [KEY_Z, KEY_J],
	"weapon": [KEY_X, KEY_K],
	"skill_1": [KEY_1, KEY_U],
	"skill_2": [KEY_2, KEY_I],
	"skill_3": [KEY_3, KEY_O],
	"pause": [KEY_ESCAPE],
	"restart": [KEY_R],
}
## Default controller buttons. These match battle.gd's PAD_BINDINGS:
## Start pauses, Back restarts the round (a debug key).
const DEFAULT_PADS := {
	"move_left": [JOY_BUTTON_DPAD_LEFT],
	"move_right": [JOY_BUTTON_DPAD_RIGHT],
	"move_up": [JOY_BUTTON_DPAD_UP],
	"move_down": [JOY_BUTTON_DPAD_DOWN],
	"buster": [JOY_BUTTON_A],
	"weapon": [JOY_BUTTON_B],
	"skill_1": [JOY_BUTTON_X],
	"skill_2": [JOY_BUTTON_Y],
	"skill_3": [JOY_BUTTON_RIGHT_SHOULDER],
	"pause": [JOY_BUTTON_START],
	"restart": [JOY_BUTTON_BACK],   # Start is Pause; restart is a debug key
}
## How many bindings each action can have: 2 keys and 1 controller button.
const KEY_SLOTS := 2
const PAD_SLOTS := 1
## Names for controller buttons (Xbox layout).
const PAD_BUTTON_NAMES := {
	JOY_BUTTON_A: "A", JOY_BUTTON_B: "B", JOY_BUTTON_X: "X", JOY_BUTTON_Y: "Y",
	JOY_BUTTON_BACK: "Back", JOY_BUTTON_GUIDE: "Guide", JOY_BUTTON_START: "Start",
	JOY_BUTTON_LEFT_STICK: "L-stick click", JOY_BUTTON_RIGHT_STICK: "R-stick click",
	JOY_BUTTON_LEFT_SHOULDER: "LB", JOY_BUTTON_RIGHT_SHOULDER: "RB",
	JOY_BUTTON_DPAD_UP: "D-pad up", JOY_BUTTON_DPAD_DOWN: "D-pad down",
	JOY_BUTTON_DPAD_LEFT: "D-pad left", JOY_BUTTON_DPAD_RIGHT: "D-pad right",
	JOY_BUTTON_MISC1: "Share", JOY_BUTTON_PADDLE1: "Paddle 1", JOY_BUTTON_PADDLE2: "Paddle 2",
	JOY_BUTTON_PADDLE3: "Paddle 3", JOY_BUTTON_PADDLE4: "Paddle 4", JOY_BUTTON_TOUCHPAD: "Touchpad",
}

# ---------------------------------------------------------------- the saved data
var credits: int = 0
## card_id -> {color_name: copies}. Colourless cards use "none" as the colour.
var collection: Dictionary = {}
## card_id -> true once the card was ever collected (the Collection only shows these).
var discovered: Dictionary = {}
## DECK_SLOT_COUNT dicts: {name: String, skills: Array of Skill ids, unlocked: bool}
var decks: Array = []
## Which deck the next run uses (index into decks).
var active_deck: int = 0
## {armor: {helmet, breastplate, greaves, boots, amulet: id or ""},
##  ranged: id, melee: id, module: id or "", tech_color: String, magic_color: String}
var loadout: Dictionary = {}
## LOADOUT_PRESET_COUNT presets: {name: String, loadout: Dictionary ({} = empty slot)}
var saved_loadouts: Array = []
## {"easy": bool, "normal": bool, "hard": bool}: runs cleared at least once.
var cleared: Dictionary = {}
## The difficulty picked last time on the loadout screen.
var last_difficulty: String = "easy"

## Key bindings: action -> Array of physical key codes / controller button numbers.
var key_binds: Dictionary = {}
var pad_binds: Dictionary = {}


func _ready() -> void:
	# Controls first, so input works even if the save file has a problem.
	load_settings()
	apply_input_map()
	load_game()


# ================================================================ contract API

## The Skill ids of the active deck (a copy, so changing it can't change the save).
func get_active_deck() -> Array:
	if active_deck < 0 or active_deck >= decks.size():
		return []
	var deck: Dictionary = decks[active_deck]
	var skills: Array = deck["skills"]
	return skills.duplicate()


## Do we own this card? color "" = in any colour.
func owns(card_id: String, color := "") -> bool:
	if color == "":
		var colors: Dictionary = collection.get(card_id, {})
		for c in colors:
			if int(colors[c]) > 0:
				return true
		return false
	return copies(card_id, color) > 0


## Gives the player one copy of a card in a colour (and marks it discovered).
## Colourless cards always go in as "none", whatever colour is passed.
## A coloured card given "" or "none" gets a random colour.
func add_card(card_id: String, color: String) -> void:
	_add_copies(card_id, _fix_color(card_id, color), 1)
	save_game()
	changed.emit()


func add_credits(amount: int) -> void:
	credits = maxi(credits + amount, 0)
	save_game()
	changed.emit()


## Called by RunManager when a run is won: remembers it and unlocks the deck
## slot that difficulty opens (Easy -> slot 3, Normal -> slot 4, Hard -> slot 5).
func record_run_cleared(difficulty: String) -> void:
	if not DIFFICULTIES.has(difficulty):
		push_warning("GameState: unknown difficulty '%s'" % difficulty)
		return
	cleared[difficulty] = true
	_apply_deck_unlocks()
	save_game()
	changed.emit()


func save_game() -> void:
	var data := {
		"version": SAVE_VERSION,
		"credits": credits,
		"collection": collection,
		"discovered": discovered,
		"decks": decks,
		"active_deck": active_deck,
		"loadout": loadout,
		"saved_loadouts": saved_loadouts,
		"cleared": cleared,
		"last_difficulty": last_difficulty,
	}
	var file := FileAccess.open(SAVE_PATH, FileAccess.WRITE)
	if file == null:
		push_error("GameState: can't write %s (error %d)" % [SAVE_PATH, FileAccess.get_open_error()])
		return
	# "\t" = indent with tabs, so the file is readable in a text editor.
	file.store_string(JSON.stringify(data, "\t"))


# ================================================================ loading and new games

## Reads user://save.json. Starts from new-game defaults and then copies over
## whatever the file has, checking each part, so an old or damaged save can't crash the game.
func load_game() -> void:
	_new_game()
	if FileAccess.file_exists(SAVE_PATH):
		var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(SAVE_PATH))
		if parsed is Dictionary:
			_read_save(parsed)
		else:
			push_warning("GameState: %s isn't valid JSON; starting a new game (the old file is overwritten on the next save)" % SAVE_PATH)
	if DEBUG_UNLOCK_ALL:
		_debug_grant_all()
	_apply_deck_unlocks()
	_drop_invalid_gear()
	save_game()


## Fills every variable with a brand-new game.
func _new_game() -> void:
	credits = 0
	collection = {}
	discovered = {}
	cleared = {"easy": false, "normal": false, "hard": false}
	last_difficulty = "easy"
	loadout = _empty_loadout()
	loadout["tech_color"] = NEW_GAME_TECH_COLOR
	loadout["magic_color"] = NEW_GAME_MAGIC_COLOR

	# Starter weapons: colourless, always owned.
	_add_copies(Weapons.STARTER_RANGED, NO_COLOR, 1)
	_add_copies(Weapons.STARTER_MELEE, NO_COLOR, 1)
	# Starter armor and the Fire Module: one copy each, in the run colour of
	# their side (tech gear in the tech colour, magic gear in the magic colour),
	# and equipped.
	var armor_slots: Dictionary = loadout["armor"]
	for id in STARTER_ARMOR:
		var card := CardDb.get_card(id)
		if card.is_empty():
			continue
		_add_copies(id, _starter_color(card), 1)
		if armor_slots.has(card["slot"]):
			armor_slots[card["slot"]] = id
	var module_card := CardDb.get_card(STARTER_MODULE)
	if not module_card.is_empty():
		_add_copies(STARTER_MODULE, _starter_color(module_card), 1)
		loadout["module"] = STARTER_MODULE

	# Deck slots: 1 = the premade Starter deck, 2 = empty, 3-5 locked.
	decks = []
	for i in DECK_SLOT_COUNT:
		decks.append({"name": "Deck %d" % (i + 1), "skills": [], "unlocked": i < 2})
	decks[0]["name"] = "Starter"
	decks[0]["skills"] = _make_starter_deck()
	active_deck = 0

	saved_loadouts = []
	for i in LOADOUT_PRESET_COUNT:
		saved_loadouts.append({"name": "Loadout %d" % (i + 1), "loadout": {}})


## The premade Starter deck: 2 copies each of the first playable common Skills
## in skills.csv, and the player is given those copies (magic-family Skills in
## the magic colour, all others in the tech colour; see _starter_color).
func _make_starter_deck() -> Array:
	var picked: Array = []
	for id in CardDb.ids_of_kind("skill"):
		var card := CardDb.get_card(id)
		if card["rarity"] == "common" and card["supported"]:
			picked.append(id)
		if picked.size() >= STARTER_DECK_DIFFERENT_SKILLS:
			break
	var deck: Array = []
	for id in picked:
		var card := CardDb.get_card(id)
		_add_copies(id, _starter_color(card), MAX_COPIES)
		deck.append(id)
		deck.append(id)
	return deck


## The colour a starter card comes in: magic things in the magic colour,
## everything else in the tech colour; colourless cards get "none".
func _starter_color(card: Dictionary) -> String:
	if card["colorless"]:
		return NO_COLOR
	if card["affinity"] == "magic" or card["family"] == "magic":
		return NEW_GAME_MAGIC_COLOR
	return NEW_GAME_TECH_COLOR


func _empty_loadout() -> Dictionary:
	var armor := {}
	for slot in ARMOR_SLOTS:
		armor[slot] = ""
	return {
		"armor": armor,
		"ranged": Weapons.STARTER_RANGED,
		"melee": Weapons.STARTER_MELEE,
		"module": "",
		"tech_color": NEW_GAME_TECH_COLOR,
		"magic_color": NEW_GAME_MAGIC_COLOR,
	}


## Copies the parts of a loaded save file over the new-game defaults.
## JSON turns every number into a decimal (5 -> 5.0), hence all the int().
func _read_save(data: Dictionary) -> void:
	credits = maxi(_as_int(data.get("credits"), 0), 0)

	var file_collection: Variant = data.get("collection")
	if file_collection is Dictionary:
		collection = {}
		for card_id in file_collection:
			var colors: Variant = file_collection[card_id]
			if not (colors is Dictionary):
				continue
			for color in colors:
				var n := _as_int(colors[color], 0)
				if n > 0:
					_set_copies(String(card_id), String(color), n)

	var file_discovered: Variant = data.get("discovered")
	if file_discovered is Dictionary:
		for card_id in file_discovered:
			discovered[String(card_id)] = true
	for card_id in collection:
		discovered[card_id] = true   # anything owned counts as discovered

	var file_decks: Variant = data.get("decks")
	if file_decks is Array:
		for i in mini(file_decks.size(), DECK_SLOT_COUNT):
			var d: Variant = file_decks[i]
			if not (d is Dictionary):
				continue
			var deck: Dictionary = decks[i]
			deck["name"] = _as_text(d.get("name"), deck["name"])
			var skill_ids: Array = []
			var file_skills: Variant = d.get("skills")
			if file_skills is Array:
				for id in file_skills:
					if id is String:   # skip anything that isn't a Skill id
						skill_ids.append(id)
			deck["skills"] = skill_ids
	active_deck = clampi(_as_int(data.get("active_deck"), 0), 0, DECK_SLOT_COUNT - 1)

	var file_loadout: Variant = data.get("loadout")
	if file_loadout is Dictionary:
		loadout = _clean_loadout(file_loadout)

	var file_presets: Variant = data.get("saved_loadouts")
	if file_presets is Array:
		for i in mini(file_presets.size(), LOADOUT_PRESET_COUNT):
			var p: Variant = file_presets[i]
			if not (p is Dictionary):
				continue
			var preset: Dictionary = saved_loadouts[i]
			preset["name"] = _as_text(p.get("name"), preset["name"])
			var preset_loadout: Variant = p.get("loadout")
			if preset_loadout is Dictionary and not preset_loadout.is_empty():
				preset["loadout"] = _clean_loadout(preset_loadout)

	var file_cleared: Variant = data.get("cleared")
	if file_cleared is Dictionary:
		for difficulty in DIFFICULTIES:
			var was_cleared: Variant = file_cleared.get(difficulty, false)
			cleared[difficulty] = was_cleared is bool and was_cleared

	var file_difficulty := _as_text(data.get("last_difficulty"), "easy")
	if DIFFICULTIES.has(file_difficulty):
		last_difficulty = file_difficulty


## A loadout from a file, with every missing or broken part replaced by a default.
func _clean_loadout(raw: Dictionary) -> Dictionary:
	var clean := _empty_loadout()
	var raw_armor: Variant = raw.get("armor")
	if raw_armor is Dictionary:
		var armor: Dictionary = clean["armor"]
		for slot in ARMOR_SLOTS:
			armor[slot] = _as_text(raw_armor.get(slot), "")
	for key in ["ranged", "melee", "module"]:
		clean[key] = _as_text(raw.get(key), clean[key])
	for key in ["tech_color", "magic_color"]:
		var color := _as_text(raw.get(key), clean[key])
		if CardColors.ORDER.has(color):
			clean[key] = color
	return clean


## A value from the save file as text, or `fallback` if it isn't text.
## (String(5) is an error in Godot 4, so a hand-edited file with a number
## where a name should be would otherwise stop the game from loading.)
func _as_text(value: Variant, fallback: Variant) -> String:
	if value is String:
		return value
	return str(fallback)


## A value from the save file as a whole number, or `fallback` if it isn't a
## number. JSON gives every number back as a decimal (5 -> 5.0), so int() it.
func _as_int(value: Variant, fallback: int) -> int:
	if value is int or value is float:
		return int(value)
	return fallback


## Deck slots 1-2 are always open; slot 3/4/5 opens once Easy/Normal/Hard is cleared.
func _apply_deck_unlocks() -> void:
	for i in decks.size():
		var deck: Dictionary = decks[i]
		deck["unlocked"] = i < 2 or bool(cleared.get(DIFFICULTIES[i - 2], false))
	if not bool(decks[active_deck]["unlocked"]):
		active_deck = 0


## What unlocks a deck slot, for the locked slot's label ("" if it's open).
func deck_unlock_text(slot: int) -> String:
	if slot < 2 or slot - 2 >= DIFFICULTIES.size():
		return ""
	return "Clear a run on %s" % String(DIFFICULTIES[slot - 2]).capitalize()


## DEBUG_UNLOCK_ALL: own every approved card in 2-3 colours. One of them is
## always a new game's run colour for that card, so the default loadout and
## deck screens have plenty to pick from. Skills get 3 copies and gear 2, so
## there's a spare copy of each to try recolouring.
func _debug_grant_all() -> void:
	for id in CardDb.all_ids():
		var card := CardDb.get_card(id)
		var count := KEEP_COPIES_SKILL + 1 if card["kind"] == "skill" else KEEP_COPIES_GEAR + 1
		if card["colorless"]:
			_ensure_copies(id, NO_COLOR, count)
			continue
		# A fixed "random" pick from the id, so it's the same every time the game starts.
		var h := absi(hash(id))
		var colors: Array = [_starter_color(card), CardColors.ORDER[h % 10], CardColors.ORDER[(h / 10) % 10]]
		for color in colors:
			_ensure_copies(id, color, count)
	credits = maxi(credits, DEBUG_CREDITS)


# ================================================================ the collection

## How many copies of a card we own in one colour.
func copies(card_id: String, color: String) -> int:
	var colors: Dictionary = collection.get(card_id, {})
	return int(colors.get(color, 0))


## Total copies of a card across all colours.
func total_copies(card_id: String) -> int:
	var total := 0
	var colors: Dictionary = collection.get(card_id, {})
	for c in colors:
		total += int(colors[c])
	return total


## The colours we own a card in (in CardColors.ORDER order; ["none"] for colourless).
func owned_colors(card_id: String) -> Array:
	var out: Array = []
	if copies(card_id, NO_COLOR) > 0:
		out.append(NO_COLOR)
	for color in CardColors.ORDER:
		if copies(card_id, color) > 0:
			out.append(color)
	return out


func is_discovered(card_id: String) -> bool:
	return discovered.has(card_id)


## True when a card is owned in all 10 colours (its Collection frame turns gold).
## Colourless cards count as complete once owned (proposal in collection.md).
func is_complete(card_id: String) -> bool:
	var card := CardDb.get_card(card_id)
	if card.is_empty():
		return false
	if card["colorless"]:
		return owns(card_id)
	for color in CardColors.ORDER:
		if copies(card_id, color) <= 0:
			return false
	return true


## Copies in this colour you can recolour: a 2nd+ copy of gear, a 3rd+ copy of a Skill.
func spare_copies(card_id: String, color: String) -> int:
	var card := CardDb.get_card(card_id)
	if card.is_empty() or card["colorless"]:
		return 0
	var keep := KEEP_COPIES_SKILL if card["kind"] == "skill" else KEEP_COPIES_GEAR
	return maxi(copies(card_id, color) - keep, 0)


## Credits to recolour one spare copy into to_color (gold costs 50% more).
func recolor_cost(card_id: String, to_color: String) -> int:
	var card := CardDb.get_card(card_id)
	var cost: int = RECOLOR_COSTS.get(String(card.get("rarity", "common")), 100)
	if to_color == "gold":
		cost = roundi(cost * GOLD_RECOLOR_MULT)
	return cost


## Turns one spare copy from one colour into another, paying credits.
## Returns false (and changes nothing) if it isn't allowed or affordable.
func recolor(card_id: String, from_color: String, to_color: String) -> bool:
	if from_color == to_color or not CardColors.ORDER.has(to_color):
		return false
	if spare_copies(card_id, from_color) <= 0:
		return false
	if not spend_credits(recolor_cost(card_id, to_color)):
		return false
	_set_copies(card_id, from_color, copies(card_id, from_color) - 1)
	_add_copies(card_id, to_color, 1)
	save_game()
	changed.emit()
	return true


## Pays credits if there are enough. Returns false (and pays nothing) if not.
func spend_credits(amount: int) -> bool:
	if amount > credits:
		return false
	credits -= amount
	save_game()
	changed.emit()
	return true


func _add_copies(card_id: String, color: String, amount: int) -> void:
	_set_copies(card_id, color, copies(card_id, color) + amount)


## Makes sure we own at least `amount` copies (used by the debug unlock, so
## starting the game again doesn't keep adding more).
func _ensure_copies(card_id: String, color: String, amount: int) -> void:
	if copies(card_id, color) < amount:
		_set_copies(card_id, color, amount)


func _set_copies(card_id: String, color: String, amount: int) -> void:
	if not collection.has(card_id):
		collection[card_id] = {}
	var colors: Dictionary = collection[card_id]
	if amount <= 0:
		colors.erase(color)
	else:
		colors[color] = amount
		discovered[card_id] = true


## The colour a new copy should be stored under (see add_card).
func _fix_color(card_id: String, color: String) -> String:
	var card := CardDb.get_card(card_id)
	if not card.is_empty() and card["colorless"]:
		return NO_COLOR
	if CardColors.ORDER.has(color):
		return color
	return String(CardColors.ORDER.pick_random())


# ================================================================ the loadout

## The colour an equipped card shows: tech gear in the tech colour, magic gear
## in the magic colour, "" (neutral grey) for colourless cards and Skills.
func run_color_for(card_id: String) -> String:
	var card := CardDb.get_card(card_id)
	match String(card.get("affinity", "")):
		"tech":
			return String(loadout["tech_color"])
		"magic":
			return String(loadout["magic_color"])
	return ""


## Can this piece of gear be equipped right now? Colourless gear: if owned.
## Tech/magic gear: only if owned in that side's run colour.
func can_equip(card_id: String) -> bool:
	var card := CardDb.get_card(card_id)
	if card.is_empty() or card["kind"] == "skill":
		return false
	if card["colorless"]:
		return owns(card_id)
	return owns(card_id, run_color_for(card_id))


## Puts a card in a loadout slot: an armor slot name, "module", "ranged" or "melee".
## id "" empties an armor/module slot; an empty weapon slot gets its starter back.
func equip(slot: String, card_id: String) -> void:
	if card_id != "" and not can_equip(card_id):
		push_warning("GameState: can't equip '%s' (not owned in the run colour)" % card_id)
		return
	var armor: Dictionary = loadout["armor"]
	if armor.has(slot):
		armor[slot] = card_id
	elif slot == "module":
		loadout["module"] = card_id
	elif slot == "ranged":
		loadout["ranged"] = card_id if card_id != "" else Weapons.STARTER_RANGED
	elif slot == "melee":
		loadout["melee"] = card_id if card_id != "" else Weapons.STARTER_MELEE
	else:
		push_warning("GameState: no loadout slot called '%s'" % slot)
		return
	save_game()
	changed.emit()


## The card id in a loadout slot ("" = empty).
func equipped(slot: String) -> String:
	var armor: Dictionary = loadout["armor"]
	if armor.has(slot):
		return String(armor[slot])
	return String(loadout.get(slot, ""))


## Every equipped gear id (armor, module, both weapons), skipping empty slots.
func equipped_ids() -> Array:
	var ids: Array = []
	for slot in ARMOR_SLOTS + ["module", "ranged", "melee"]:
		var id := equipped(slot)
		if id != "":
			ids.append(id)
	return ids


## Eli's max HP with the equipped armor.
func max_hp() -> int:
	var hp := ELI_BASE_HP
	for id in equipped_ids():
		hp += int(CardDb.get_card(id).get("max_hp", 0))
	return hp


## How many equipped items are tech (or magic). Colourless items never count.
func count_affinity(affinity: String) -> int:
	var n := 0
	for id in equipped_ids():
		if CardDb.get_card(id).get("affinity", "") == affinity:
			n += 1
	return n


## Rule (decided): changing a run colour unequips every equipped card of the
## OLD colour, gear and deck Skills alike. This lists what would come off,
## without changing anything, so the screen can ask "are you sure?" first.
## side = "tech" or "magic". Returns {"gear": [slot names], "skills": [Skill ids, one per copy]}.
func color_change_losses(side: String, new_color: String) -> Dictionary:
	var losses := {"gear": [], "skills": []}
	var old_color := String(loadout[side + "_color"])
	if new_color == old_color:
		return losses
	# Gear: everything of this side's affinity shows the old colour, so it all comes off.
	for slot in ARMOR_SLOTS + ["module", "ranged", "melee"]:
		var id := equipped(slot)
		if id != "" and CardDb.get_card(id).get("affinity", "") == side:
			losses["gear"].append(slot)
	# Skills: the deck only stores ids, so each copy counts as the colour that's
	# staying (the other side's colour) while we own enough copies in it; the
	# rest were the old colour and come off.
	var other_side := "magic" if side == "tech" else "tech"
	var kept_color := String(loadout[other_side + "_color"])
	var seen: Dictionary = {}
	for id in get_active_deck():
		var kept_allowed := mini(copies(id, kept_color), MAX_COPIES)
		var n: int = seen.get(id, 0)
		seen[id] = n + 1
		if n >= kept_allowed:
			losses["skills"].append(id)
	return losses


## Changes the tech or magic colour and takes off everything of the old colour
## (see color_change_losses).
func set_run_color(side: String, new_color: String) -> void:
	if not CardColors.ORDER.has(new_color):
		return
	var losses := color_change_losses(side, new_color)
	for slot in losses["gear"]:
		equip_silently(slot, "")
	var deck: Array = decks[active_deck]["skills"]
	for id in losses["skills"]:
		# erase() removes one copy (the first match); every copy of an id is the
		# same Skill, so which one doesn't matter.
		deck.erase(id)
	loadout[side + "_color"] = new_color
	save_game()
	changed.emit()


## Like equip(), but without the ownership check or saving (used while
## changing colours and loading presets, which save once at the end).
func equip_silently(slot: String, card_id: String) -> void:
	var armor: Dictionary = loadout["armor"]
	if armor.has(slot):
		armor[slot] = card_id
	elif slot == "module":
		loadout["module"] = card_id
	elif slot == "ranged":
		loadout["ranged"] = card_id if card_id != "" else Weapons.STARTER_RANGED
	elif slot == "melee":
		loadout["melee"] = card_id if card_id != "" else Weapons.STARTER_MELEE


## Takes off any gear we can't equip any more (not owned in its run colour,
## removed from the sheets...). Returns the names of what came off.
func _drop_invalid_gear() -> Array:
	var removed: Array = []
	for slot in ARMOR_SLOTS + ["module", "ranged", "melee"]:
		var id := equipped(slot)
		if id == "" or can_equip(id):
			continue
		# A starter weapon that's missing from the collection is given back.
		if id == Weapons.STARTER_RANGED or id == Weapons.STARTER_MELEE:
			_add_copies(id, NO_COLOR, 1)
			continue
		removed.append(String(CardDb.get_card(id).get("name", id)))
		equip_silently(slot, "")
	return removed


# ---------------------------------------------------------------- saved loadouts (presets)

func preset_is_empty(index: int) -> bool:
	var preset: Dictionary = saved_loadouts[index]
	var preset_loadout: Dictionary = preset["loadout"]
	return preset_loadout.is_empty()


## Saves the current gear and colours into a preset slot.
func save_preset(index: int) -> void:
	var preset: Dictionary = saved_loadouts[index]
	preset["loadout"] = loadout.duplicate(true)
	save_game()
	changed.emit()


## Loads a preset. Returns the names of any pieces that couldn't be put back
## on (e.g. recoloured since), so the screen can say so.
func load_preset(index: int) -> Array:
	var preset: Dictionary = saved_loadouts[index]
	var preset_loadout: Dictionary = preset["loadout"]
	if preset_loadout.is_empty():
		return []
	loadout = _clean_loadout(preset_loadout)
	var removed := _drop_invalid_gear()
	save_game()
	changed.emit()
	return removed


func rename_preset(index: int, new_name: String) -> void:
	var preset: Dictionary = saved_loadouts[index]
	preset["name"] = _clean_name(new_name, preset["name"])
	save_game()
	changed.emit()


# ================================================================ decks

## How many copies of a Skill a deck may hold with the current run colours:
## copies owned in the tech colour + the magic colour, capped at MAX_COPIES.
func usable_copies(skill_id: String) -> int:
	var tech := String(loadout["tech_color"])
	var magic := String(loadout["magic_color"])
	var n := copies(skill_id, tech)
	if magic != tech:
		n += copies(skill_id, magic)
	return mini(n, MAX_COPIES)


## Copies of one Skill in a deck.
func count_in_deck(slot: int, skill_id: String) -> int:
	var skills: Array = decks[slot]["skills"]
	return skills.count(skill_id)


## How many of a deck's Skills can actually be played with the current run
## colours (owned in a run colour, built, within the copy limit).
func playable_deck_count(slot: int) -> int:
	var skills: Array = decks[slot]["skills"]
	var used: Dictionary = {}
	var ok := 0
	for id in skills:
		var n: int = used.get(id, 0)
		used[id] = n + 1
		var card := CardDb.get_card(id)
		if card.is_empty() or not card["supported"]:
			continue
		if n < usable_copies(id):
			ok += 1
	return ok


## True when the active deck has exactly 20 playable Skills (Teleport needs this).
func is_active_deck_ready() -> bool:
	var skills: Array = decks[active_deck]["skills"]
	return skills.size() == DECK_SIZE and playable_deck_count(active_deck) == DECK_SIZE


## Why a Skill can't be added to a deck right now ("" = it can).
func add_problem(slot: int, skill_id: String) -> String:
	var deck: Dictionary = decks[slot]
	var skills: Array = deck["skills"]
	var card := CardDb.get_card(skill_id)
	if not deck["unlocked"]:
		return "Slot locked"
	if card.is_empty() or not card["supported"]:
		return "Not built yet"
	if skills.count(skill_id) >= MAX_COPIES:
		return "%d/%d" % [MAX_COPIES, MAX_COPIES]
	if usable_copies(skill_id) <= 0:
		return "Not in run colors"
	if skills.count(skill_id) >= usable_copies(skill_id):
		return "Own %d" % usable_copies(skill_id)
	if skills.size() >= DECK_SIZE:
		return "Deck full"
	return ""


func deck_add(slot: int, skill_id: String) -> bool:
	if add_problem(slot, skill_id) != "":
		return false
	var skills: Array = decks[slot]["skills"]
	skills.append(skill_id)
	save_game()
	changed.emit()
	return true


func deck_remove(slot: int, skill_id: String) -> void:
	var skills: Array = decks[slot]["skills"]
	skills.erase(skill_id)
	save_game()
	changed.emit()


func rename_deck(slot: int, new_name: String) -> void:
	var deck: Dictionary = decks[slot]
	deck["name"] = _clean_name(new_name, deck["name"])
	save_game()
	changed.emit()


func set_active_deck(slot: int) -> void:
	if slot < 0 or slot >= decks.size() or not bool(decks[slot]["unlocked"]):
		return
	active_deck = slot
	save_game()
	changed.emit()


## Number of unlocked deck slots (the main menu shows "Decks open: 2 / 5").
func open_deck_count() -> int:
	var n := 0
	for deck in decks:
		if deck["unlocked"]:
			n += 1
	return n


## Trims a typed name; an empty name keeps the old one. Max 16 letters so it fits the buttons.
func _clean_name(new_name: String, old_name: Variant) -> String:
	var n := new_name.strip_edges().left(16)
	return n if n != "" else String(old_name)


# ================================================================ controls (input actions)

## Creates every action in Godot's InputMap from key_binds / pad_binds.
## battle.gd skips actions that already exist, so these bindings win.
func apply_input_map() -> void:
	for action in ACTIONS:
		if InputMap.has_action(action):
			InputMap.action_erase_events(action)
		else:
			# 0.5 = how far a stick must be pushed to count (unused by buttons).
			InputMap.add_action(action, 0.5)
		for code in key_binds[action]:
			var key_event := InputEventKey.new()
			key_event.physical_keycode = code
			# -1 = "all devices" (what the editor's Input Map uses), so the
			# binding works whatever device number Godot gives the keyboard.
			key_event.device = -1
			InputMap.action_add_event(action, key_event)
		for button in pad_binds[action]:
			var pad_event := InputEventJoypadButton.new()
			pad_event.button_index = button
			# -1 = any controller. Without it only controller number 0 works,
			# so a second pad (or one Windows re-numbered) would be ignored.
			pad_event.device = -1
			InputMap.action_add_event(action, pad_event)


## Reads saved bindings from user://settings.cfg (defaults for anything missing).
func load_settings() -> void:
	_set_default_bindings()
	var cfg := ConfigFile.new()
	if cfg.load(SETTINGS_PATH) != OK:
		return   # no settings saved yet: keep the defaults
	for action in ACTIONS:
		var keys: Variant = cfg.get_value("keys", action, null)
		if keys is Array:
			key_binds[action] = _int_list(keys, KEY_SLOTS)
		var pads: Variant = cfg.get_value("pad", action, null)
		if pads is Array:
			pad_binds[action] = _int_list(pads, PAD_SLOTS)


func save_settings() -> void:
	var cfg := ConfigFile.new()
	# Keep any other settings already in the file (audio/video later).
	cfg.load(SETTINGS_PATH)
	for action in ACTIONS:
		cfg.set_value("keys", action, key_binds[action])
		cfg.set_value("pad", action, pad_binds[action])
	var err := cfg.save(SETTINGS_PATH)
	if err != OK:
		push_error("GameState: can't write %s (error %d)" % [SETTINGS_PATH, err])


## Sets one binding. device = "key" or "pad"; slot = 0 or 1 for keys, 0 for the pad.
## code = a physical key code (KEY_...) or a controller button (JOY_BUTTON_...).
func set_binding(action: String, device: String, slot: int, code: int) -> void:
	var list: Array = key_binds[action] if device == "key" else pad_binds[action]
	# Already bound to this action (in either slot): nothing to change.
	if list.has(code):
		return
	if slot < list.size():
		list[slot] = code
	else:
		list.append(code)
	apply_input_map()
	save_settings()


## Removes one binding (the slot shows "-" afterwards).
func clear_binding(action: String, device: String, slot: int) -> void:
	var list: Array = key_binds[action] if device == "key" else pad_binds[action]
	if slot < list.size():
		list.remove_at(slot)
	apply_input_map()
	save_settings()


## Every action back to its default keys and buttons.
func reset_bindings() -> void:
	_set_default_bindings()
	apply_input_map()
	save_settings()


## Other actions that already use this key/button (for the conflict warning).
func binding_conflicts(action: String, device: String, code: int) -> Array:
	var out: Array = []
	var binds: Dictionary = key_binds if device == "key" else pad_binds
	for other in ACTIONS:
		if other == action:
			continue
		var list: Array = binds[other]
		if list.has(code):
			out.append(other)
	return out


## A key or button as text: "Z", "Escape", "A", "D-pad left"...
func binding_text(device: String, code: int) -> String:
	if device == "key":
		# Bindings are PHYSICAL keys (a spot on the keyboard). Ask the OS which
		# letter is printed on that spot in the player's layout, so an AZERTY
		# keyboard shows "Q" for the key a QWERTY keyboard calls "A".
		var shown: int = DisplayServer.keyboard_get_keycode_from_physical(code)
		if shown == KEY_NONE:
			shown = code
		return OS.get_keycode_string(shown)
	return String(PAD_BUTTON_NAMES.get(code, "Button %d" % code))


func _set_default_bindings() -> void:
	key_binds = {}
	pad_binds = {}
	for action in ACTIONS:
		# duplicate(): the defaults are constants and must never be changed.
		var keys: Array = DEFAULT_KEYS[action]
		var pads: Array = DEFAULT_PADS[action]
		key_binds[action] = keys.duplicate()
		pad_binds[action] = pads.duplicate()


## A list of whole numbers from a file, at most `limit` long.
func _int_list(values: Array, limit: int) -> Array:
	var out: Array = []
	for v in values:
		if out.size() >= limit:
			break
		out.append(int(v))
	return out
