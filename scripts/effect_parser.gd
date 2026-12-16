class_name EffectParser
extends RefCounted
## Turns the text in a content row's `effects` column into data the game can run.
##
## Example input (from skills.csv):
##     hitscan_row + damage(25) + if_loadout(tech>=4): status:stun(0.75s)
## Output: a list of SECTIONS. Each section is a list of STEPS (Dictionaries):
##     [ [ {block = "hitscan_row", args = []},
##         {block = "damage", args = ["25"]},
##         {block = "if_loadout", args = ["tech>=4"], inner = [
##             {block = "status:stun", args = ["0.75s"]} ]} ] ]
##
## The grammar (kept small on purpose):
##   a + b + c        Steps, run left to right.
##   a; b             Separate SECTIONS. All sections start when the Skill is played
##                    (a leading "then" is allowed and ignored: "a; then b").
##   wrapper: a + b   A block followed by ":" wraps EVERYTHING after it in the same
##                    section (repeat, chance, if_range, if_loadout, per_loadout,
##                    rider, charged...). Its wrapped steps go in "inner".
##   name(x, y)       A block with arguments. Arguments are split on commas that are
##                    not inside brackets, so nested blocks work: break(tiles_ahead(3), 20s).
##   (2 / 0.5s / 3s)  A single argument with slashes is split on the slashes too
##                    (the burn style used in the sheets).
##   status:burn(..)  "status:" is part of the block name, not a wrapper.
##
## The parser only reads the text. It doesn't know what blocks mean; the
## EffectRunner decides that (and which blocks are built yet).


## Parses a whole effects cell. Returns an Array of sections (each an Array of steps).
static func parse(text: String) -> Array:
	var sections: Array = []
	for part in split_top_level(text, ";"):
		var section_text: String = part.strip_edges()
		if section_text == "":
			continue
		# "a; then b" reads nicely in the sheet; "then" adds nothing for the game.
		if section_text.to_lower().begins_with("then "):
			section_text = section_text.substr(5).strip_edges()
		sections.append(parse_chain(section_text))
	return sections


## Parses one section: "a + b + wrapper: c + d".
static func parse_chain(text: String) -> Array:
	var steps: Array = []
	# New steps are added to this list. After a wrapper ("chance(20%):") it
	# switches to the wrapper's own "inner" list, so later steps go inside it.
	# (Arrays are shared by reference, so appending here appends to the wrapper.)
	var current: Array = steps
	for piece in split_top_level(text, "+"):
		var rest: String = piece.strip_edges()
		while rest != "":
			var colon := find_wrapper_colon(rest)
			if colon < 0:
				current.append(parse_block(rest))
				break
			# "chance(20%): status:burn(...)" -> wrapper "chance", then keep reading
			# the text after the colon as the first wrapped step.
			var wrapper := parse_block(rest.substr(0, colon))
			wrapper["inner"] = []
			current.append(wrapper)
			current = wrapper["inner"]
			rest = rest.substr(colon + 1).strip_edges()
	return steps


## Reads one block like "damage(40)" or "status:burn(2 / 0.5s / 3s)" or "self".
static func parse_block(text: String) -> Dictionary:
	var t := text.strip_edges()
	var block_name := t
	var args: Array = []
	var open := t.find("(")
	if open >= 0 and t.ends_with(")"):
		block_name = t.substr(0, open)
		var inside := t.substr(open + 1, t.length() - open - 2)
		for a in split_top_level(inside, ","):
			args.append(String(a).strip_edges())
		# Burn style "2 / 0.5s / 3s": one argument holding several numbers.
		if args.size() == 1 and String(args[0]).contains("/"):
			var parts: Array = []
			for p in String(args[0]).split("/"):
				parts.append(p.strip_edges())
			args = parts
	return {
		"block": normalize_name(block_name),
		"args": args,
		"text": t,   # the original text, used in warnings
	}


## "Hitscan Row" -> "hitscan_row", "status: stun" -> "status:stun".
## Lets the sheets be a little loose without breaking anything.
static func normalize_name(raw: String) -> String:
	var n := raw.strip_edges().to_lower()
	n = n.replace(": ", ":")
	n = n.replace(" ", "_")
	return n


## Splits text on a one-character separator, ignoring separators inside brackets.
## split_top_level("a(1, 2), b", ",") -> ["a(1, 2)", " b"]
static func split_top_level(text: String, separator: String) -> Array:
	var parts: Array = []
	var depth := 0
	var start := 0
	for i in text.length():
		var ch: String = text[i]
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth = maxi(depth - 1, 0)
		elif ch == separator and depth == 0:
			parts.append(text.substr(start, i - start))
			start = i + 1
	parts.append(text.substr(start))
	return parts


## Position of the ":" that ends a wrapper ("chance(20%): ..."), or -1.
## Skips colons inside brackets and the colon in "status:burn".
static func find_wrapper_colon(text: String) -> int:
	var depth := 0
	for i in text.length():
		var ch: String = text[i]
		if ch == "(":
			depth += 1
		elif ch == ")":
			depth = maxi(depth - 1, 0)
		elif ch == ":" and depth == 0:
			var before := text.substr(0, i).strip_edges().to_lower()
			if before.ends_with("status"):
				continue   # "status:burn" is one block name, not a wrapper
			return i
	return -1


# ---------------------------------------------------------------- number helpers
# Arguments stay as text ("0.75s", "25%", "3 ahead") until a block needs a number.

static var _number_regex: RegEx = null


## The first number in some text: "0.75s" -> 0.75, "hp 20" -> 20, "-2" -> -2.
## Returns `fallback` if there's no number.
static func num(text: String, fallback: float = 0.0) -> float:
	if _number_regex == null:
		_number_regex = RegEx.new()
		_number_regex.compile("-?\\d+(\\.\\d+)?")
	var m := _number_regex.search(text)
	if m == null:
		return fallback
	return m.get_string().to_float()


## The number in argument `index` of a step, or `fallback` if it's missing.
static func arg_num(step: Dictionary, index: int, fallback: float = 0.0) -> float:
	var args: Array = step.get("args", [])
	if index >= args.size():
		return fallback
	return num(String(args[index]), fallback)


## Argument `index` as lowercase text ("" if missing).
static func arg_text(step: Dictionary, index: int) -> String:
	var args: Array = step.get("args", [])
	if index >= args.size():
		return ""
	return String(args[index]).strip_edges().to_lower()


## All arguments joined into one lowercase string, for phrase checks like
## "3 tall in front" or "x, centered 3 ahead".
static func all_args_text(step: Dictionary) -> String:
	var parts: PackedStringArray = PackedStringArray()
	for a in step.get("args", []):
		parts.append(String(a).strip_edges().to_lower())
	return ", ".join(parts)


## True if the text looks like a block call, e.g. "column(4 ahead)".
static func looks_like_block(text: String) -> bool:
	var t := text.strip_edges()
	var open := t.find("(")
	return open > 0 and t.ends_with(")")
