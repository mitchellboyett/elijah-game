class_name Content
extends RefCounted
## Loads the content sheets in design/content/*.csv so the game uses the same
## data the design docs do. Editing a row in the sheet changes the game; no code.
##
## Only rows whose `status` is "approved" or "implemented" are loaded.
## Rows marked "idea" stay in the sheet but the game ignores them.
##
## Skills and weapons also get their `effects` text parsed into steps
## (see effect_parser.gd) and checked against the building blocks that are
## built so far (see effect_runner.gd). Rows that use a block that isn't built
## yet still load, but are marked `supported = false` with a list of reasons,
## and the game skips them (with a warning in Godot's Output/Debugger panel).
##
## Everything is loaded once, the first time it's asked for, and kept for the
## whole session ("static var" = one copy shared by the whole game, which
## survives pressing R to restart the battle).

const CONTENT_DIR := "res://design/content/"
const PLAYABLE_STATUSES := ["approved", "implemented"]

## Placeholder colours until Skills and weapons get a `color` column.
## Skills are shown in their family's colour.
const FAMILY_COLORS := {
	"magic": Color(0.75, 0.45, 1.0),
	"tech": Color(0.35, 0.9, 1.0),
	"human": Color(1.0, 0.75, 0.3),
	"neutral": Color(0.45, 0.7, 1.0),
	"default": Color(1.0, 1.0, 0.7),   # starter weapons
}

static var _sheets: Dictionary = {}   # sheet name -> { id -> row Dictionary }


## Loads every sheet the game uses right now. Safe to call more than once.
static func load_all() -> void:
	skills()
	weapons()
	armor()
	modules()
	enemies()


## All loaded Skills (the Cards played mid-battle), by id, from skills.csv.
## Each row is the CSV row plus:
##   cooldown (float), charges (int), color (Color), sections (parsed effects),
##   supported (bool), unsupported (Array of reasons), copies_skills (bool).
static func skills() -> Dictionary:
	if not _sheets.has("skills"):
		var rows := _load_sheet("skills")
		for id in rows:
			_prepare_skill(rows[id])
		_sheets["skills"] = rows
		_report("Skill", rows)
	return _sheets["skills"]


## All loaded weapons, by id. Each row is the CSV row plus:
##   attack_speed (float), color (Color), tap_steps, charged_steps,
##   charge_time (float), reach (int), supported, unsupported.
static func weapons() -> Dictionary:
	if not _sheets.has("weapons"):
		var rows := _load_sheet("weapons")
		for id in rows:
			_prepare_weapon(rows[id])
		_sheets["weapons"] = rows
		_report("Weapon", rows)
	return _sheets["weapons"]


## Armor and modules are only read for their `affinity` (tech/magic) for now,
## so Skills like Arc Conduit can count Eli's tech items. Their perks still come
## from armor.gd and modules.gd until those move to the effect blocks too.
static func armor() -> Dictionary:
	if not _sheets.has("armor"):
		_sheets["armor"] = _load_sheet("armor")
	return _sheets["armor"]


static func modules() -> Dictionary:
	if not _sheets.has("modules"):
		_sheets["modules"] = _load_sheet("modules")
	return _sheets["modules"]


## Enemies and bosses from enemies.csv, by id: name, faction, tier, hp,
## columns... What they DO is in scripts/enemies/enemy_ai.gd.
static func enemies() -> Dictionary:
	if not _sheets.has("enemies"):
		_sheets["enemies"] = _load_sheet("enemies")
	return _sheets["enemies"]


# ---------------------------------------------------------------- reading CSV files

## Reads design/content/<sheet_name>.csv and keeps the playable rows, by id.
static func _load_sheet(sheet_name: String) -> Dictionary:
	var by_id: Dictionary = {}
	var skipped := 0
	for row in read_csv(CONTENT_DIR + sheet_name + ".csv"):
		var id: String = row.get("id", "")
		if id == "":
			continue
		if not PLAYABLE_STATUSES.has(String(row.get("status", "")).to_lower()):
			skipped += 1
			continue
		by_id[id] = row
	print("Content: %s.csv -> %d rows loaded, %d skipped (not approved yet)" % [sheet_name, by_id.size(), skipped])
	return by_id


## Reads any CSV file into an Array of Dictionaries (one per row, keyed by the
## header names in the first line). Godot's get_csv_line() understands quotes,
## so commas inside "quoted text" stay in one cell.
static func read_csv(path: String) -> Array:
	var rows: Array = []
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null:
		push_error("Content: can't open %s (error %d). Is the file there and set to 'Keep File' in the Import tab?" % [path, FileAccess.get_open_error()])
		return rows
	var headers: PackedStringArray = file.get_csv_line()
	if headers.size() > 0:
		# Some editors put an invisible "byte order mark" (character 0xFEFF)
		# before the first header. String.chr() spells it out, so it can't be
		# lost the way a pasted invisible character can.
		headers[0] = headers[0].trim_prefix(String.chr(0xFEFF))
	while not file.eof_reached():
		var values: PackedStringArray = file.get_csv_line()
		# Blank lines (often the very last line) come back as one empty value.
		if values.size() <= 1 and (values.size() == 0 or values[0].strip_edges() == ""):
			continue
		var row: Dictionary = {}
		for i in headers.size():
			var value := ""
			if i < values.size():
				value = values[i].strip_edges()
			row[headers[i].strip_edges()] = value
		rows.append(row)
	return rows


# ---------------------------------------------------------------- preparing rows

static func _prepare_skill(row: Dictionary) -> void:
	var family: String = String(row.get("family", "")).to_lower()
	row["color"] = FAMILY_COLORS.get(family, Color.WHITE)
	row["cooldown"] = maxf(String(row.get("cooldown", "")).to_float(), 0.5)
	row["sections"] = EffectParser.parse(row.get("effects", ""))
	row["charges"] = 1
	row["copies_skills"] = false
	for section in row["sections"]:
		for step in section:
			if step["block"] == "charges":
				row["charges"] = maxi(int(EffectParser.arg_num(step, 0, 1.0)), 1)
			if step["block"] == "copy_last_skill":
				row["copies_skills"] = true   # so Echo Chip never copies itself
	var reasons: Array = []
	if String(row.get("effects", "")).strip_edges() == "":
		reasons.append("effects column is empty")
	reasons.append_array(EffectRunner.find_unsupported(row["sections"]))
	row["unsupported"] = reasons
	row["supported"] = reasons.is_empty()


static func _prepare_weapon(row: Dictionary) -> void:
	var family: String = String(row.get("family", "")).to_lower()
	row["color"] = FAMILY_COLORS.get(family, Color.WHITE)
	row["attack_speed"] = maxf(String(row.get("attack_speed", "")).to_float(), 0.05)
	row["tap_steps"] = []
	row["charged_steps"] = []
	row["charge_time"] = 0.0
	var sections: Array = EffectParser.parse(row.get("effects", ""))
	for section in sections:
		if section.is_empty():
			continue
		var first: Dictionary = section[0]
		if first["block"] == "charged":
			# "charged(0.8s): ..." = what a held-then-released attack does.
			row["charged_steps"] = first.get("inner", [])
			row["charge_time"] = EffectParser.arg_num(first, 0, 0.0)
		elif row["tap_steps"].is_empty():
			row["tap_steps"] = section
	# "charged:" without a time: read "hold 1.2s" from the pattern column,
	# otherwise use 1 second.
	if not row["charged_steps"].is_empty() and row["charge_time"] <= 0.0:
		row["charge_time"] = _hold_time_from_pattern(row.get("pattern", ""))
	# "charged(0.8s): damage(14)" names no shape: it reuses the normal attack's
	# shape (the steps before its first payload), e.g. hitscan_row.
	if not row["charged_steps"].is_empty() and not _has_shape(row["charged_steps"]):
		var shaped: Array = _leading_shape_steps(row["tap_steps"])
		shaped.append_array(row["charged_steps"])
		row["charged_steps"] = shaped
	row["reach"] = _melee_reach(row["tap_steps"])

	var reasons: Array = []
	if row["tap_steps"].is_empty():
		reasons.append("effects column is empty")
	reasons.append_array(EffectRunner.find_unsupported([row["tap_steps"], row["charged_steps"]]))
	row["unsupported"] = reasons
	row["supported"] = reasons.is_empty()


static func _has_shape(steps: Array) -> bool:
	for step in steps:
		if EffectRunner.SHAPE_BLOCKS.has(step["block"]):
			return true
	return false


## The shape/delivery steps at the start of an attack, before its first payload.
## "hitscan_row + damage(5)" -> [hitscan_row]
static func _leading_shape_steps(steps: Array) -> Array:
	var out: Array = []
	for step in steps:
		if EffectRunner.SHAPE_BLOCKS.has(step["block"]) or EffectRunner.DELIVERY_BLOCKS.has(step["block"]):
			out.append(step)
		else:
			break
	return out


## "hitscan row; hold 1.2s to charge" -> 1.2. Falls back to 1 second.
static func _hold_time_from_pattern(pattern: String) -> float:
	var regex := RegEx.new()
	regex.compile("hold\\s+(\\d+(\\.\\d+)?)\\s*s")
	var m := regex.search(pattern.to_lower())
	if m == null:
		return 1.0
	return m.get_string(1).to_float()


## How far a melee weapon reaches, only used to draw the swing arc.
static func _melee_reach(steps: Array) -> int:
	for step in steps:
		if step["block"] == "tiles_ahead":
			return maxi(int(EffectParser.arg_num(step, 0, 1.0)), 1)
	return 1


## Prints one warning per unsupported row, so it's clear why a Skill or weapon is missing.
static func _report(kind: String, rows: Dictionary) -> void:
	var ok := 0
	for id in rows:
		var row: Dictionary = rows[id]
		if row["supported"]:
			ok += 1
		else:
			push_warning("%s '%s' isn't playable yet: %s" % [kind, id, "; ".join(PackedStringArray(row["unsupported"]))])
	print("Content: %d of %d %ss are fully supported" % [ok, rows.size(), kind.to_lower()])
