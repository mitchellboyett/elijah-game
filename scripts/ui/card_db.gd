class_name CardDb
extends RefCounted
## One list of every Card (Skills, weapons, armor, modules) with the facts the
## menus need, in the same shape for all four kinds. The data itself still
## comes from the content sheets via content.gd; this only re-arranges it.
##
## Each card is a Dictionary:
##   id           "visor_helmet"           (unique across every sheet)
##   kind         "skill" | "weapon" | "armor" | "module"
##   name         "Visor Helmet"
##   rarity       "common" | "uncommon" | "rare" | "legendary"
##   pips         1..4 (rarity pips)
##   affinity     "tech" | "magic" | ""    (gear only; "" = colourless or a Skill)
##   family       Skills/weapons: the sheet's family column (tech/magic/human/neutral/default)
##   colorless    true for human weapons and the starters: they have no colour at all
##   slot         armor: helmet/breastplate/greaves/boots/amulet; weapons: "ranged"/"melee";
##                modules: "module"; Skills: ""
##   text         one line of rules text (Skill text, weapon pattern, armor perk...)
##   cooldown     Skills only (seconds), 0 otherwise
##   max_hp       armor only (bonus HP), 0 otherwise
##   supported    false = uses an effect block that isn't built yet (can't be played)
##   number       its position in its sheet (1 = first row)
##   display_id   "SK-0006", "WP-0001", "AR-0001", "MD-0001"
##
## Display IDs (design/collection.md): prefix + the row's position in its sheet,
## counting EVERY row with an id (idea rows too), so a card keeps its number when
## it gets approved. That's why new rows must be added at the END of a sheet.

const KINDS := ["skill", "weapon", "armor", "module"]
const SHEETS := {"skill": "skills", "weapon": "weapons", "armor": "armor", "module": "modules"}
const PREFIXES := {"skill": "SK", "weapon": "WP", "armor": "AR", "module": "MD"}
const RARITIES := ["common", "uncommon", "rare", "legendary"]
## Shown on tabs and headers.
const KIND_NAMES := {"skill": "Skill", "weapon": "Weapon", "armor": "Armor", "module": "Module"}

static var _cards: Dictionary = {}   # id -> card Dictionary
static var _order: Array = []        # ids: Skills, then weapons, armor, modules, each in sheet order


## Every playable card id (approved or implemented rows), in display order.
static func all_ids() -> Array:
	_build()
	return _order


## Ids of one kind ("skill", "weapon", "armor" or "module"), in sheet order.
static func ids_of_kind(kind: String) -> Array:
	_build()
	var out: Array = []
	for id in _order:
		if _cards[id]["kind"] == kind:
			out.append(id)
	return out


## One card's facts (empty Dictionary if there's no such playable card).
static func get_card(id: String) -> Dictionary:
	_build()
	return _cards.get(id, {})


static func has_card(id: String) -> bool:
	_build()
	return _cards.has(id)


## "common" -> 1 ... "legendary" -> 4. Unknown rarities count as common.
static func rarity_pips(rarity: String) -> int:
	var i := RARITIES.find(rarity.strip_edges().to_lower())
	return maxi(i, 0) + 1


# ---------------------------------------------------------------- building the list

static func _build() -> void:
	if not _cards.is_empty():
		return
	for kind in KINDS:
		var sheet: String = SHEETS[kind]
		var numbers := _sheet_numbers(sheet)
		var rows: Dictionary = {}
		match kind:
			"skill":
				rows = Content.skills()
			"weapon":
				rows = Content.weapons()
			"armor":
				rows = Content.armor()
			"module":
				rows = Content.modules()
		for id in rows:
			var row: Dictionary = rows[id]
			var card := _make_card(kind, String(id), row)
			var number: int = numbers.get(id, 0)
			card["number"] = number
			card["display_id"] = "%s-%04d" % [PREFIXES[kind], number]
			_cards[id] = card
			_order.append(id)


## The card Dictionary for one sheet row (see the list at the top of this file).
static func _make_card(kind: String, id: String, row: Dictionary) -> Dictionary:
	var rarity := String(row.get("rarity", "common")).strip_edges().to_lower()
	var family := String(row.get("family", "")).strip_edges().to_lower()
	var card := {
		"id": id,
		"kind": kind,
		"name": String(row.get("name", id)),
		"rarity": rarity,
		"pips": rarity_pips(rarity),
		"affinity": "",
		"family": family,
		"colorless": false,
		"slot": "",
		"text": "",
		"cooldown": 0.0,
		"max_hp": 0,
		"supported": bool(row.get("supported", true)),
	}
	match kind:
		"skill":
			# Skills always come in colours, but are never tech/magic gear.
			card["text"] = String(row.get("text", ""))
			card["cooldown"] = float(row.get("cooldown", 0.0))
		"weapon":
			# Tech and magic weapons take the run's colour; human weapons and the
			# starters ("default" family) have no colour.
			if family == "tech" or family == "magic":
				card["affinity"] = family
			card["colorless"] = card["affinity"] == ""
			card["slot"] = String(row.get("type", "")).strip_edges().to_lower()
			card["text"] = String(row.get("pattern", ""))
		"armor":
			card["affinity"] = String(row.get("affinity", "")).strip_edges().to_lower()
			card["colorless"] = card["affinity"] == ""
			card["slot"] = String(row.get("slot", "")).strip_edges().to_lower()
			card["max_hp"] = String(row.get("max_hp", "0")).to_int()
			card["text"] = "+%d HP, %s" % [card["max_hp"], String(row.get("perk_text", ""))]
		"module":
			card["affinity"] = String(row.get("affinity", "")).strip_edges().to_lower()
			card["colorless"] = card["affinity"] == ""
			card["slot"] = "module"
			card["text"] = String(row.get("text", ""))
	return card


## id -> position in the sheet file (1 = first row with an id), counting
## every row whatever its status, so numbers don't shift when rows get approved.
static func _sheet_numbers(sheet: String) -> Dictionary:
	var numbers: Dictionary = {}
	var n := 0
	for row in Content.read_csv(Content.CONTENT_DIR + sheet + ".csv"):
		var id := String(row.get("id", "")).strip_edges()
		if id == "":
			continue
		n += 1
		numbers[id] = n
	return numbers
