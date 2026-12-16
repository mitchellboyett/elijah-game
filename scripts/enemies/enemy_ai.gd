class_name EnemyAI
extends RefCounted
## What every enemy DOES: how it moves and how it attacks, written as data
## (text in the same building-block language as Skills; see effect-system.md).
## enemy.gd reads this table; it has no enemy-specific code.
##
## Where each fact lives:
##   design/content/enemies.csv   name, faction, HP, which columns it may use,
##                                and the design (what the attacks should feel like)
##   this file                    the numbers the game runs (timings, damage)
##   scenes.csv / run_manager.gd  where enemies stand at the start of a round
## Keep the two in sync: if you change a number here, update the CSV text too.
##
## One entry per enemy id:
##   "move":    ONE movement pattern, e.g. "rail(1.0s)" (patterns: enemy_moves.gd)
##   "attacks": a list of triggers. Each is "trigger: steps", e.g.
##                  "every(3s): delay(0.8) + projectile(104, 0) + damage(12)"
##              Triggers:
##                every(3s) / every(2.5-3.5s)   start an attack every so often
##                  options after the time, separated by commas:
##                    eli_in_row       only while Eli is in its row
##                    eli_within 2     only while Eli is 1-2 panels in front of it, same row
##                    on_neutral       only while it stands on a neutral panel
##                    needs charged    only while some panel is Charged (any terrain name)
##                    arrived          only once its crawl has arrived (Grubling)
##                    passive          doesn't stop it moving or attacking (buffs on itself)
##                    once             only once per stance (bosses)
##                    first 1          the first one comes after 1s (default: a bit after the round starts)
##                on_death: steps     when it's defeated (summon its heads...)
##                on_move: steps      every time it moves ("landing" = the panel it left)
##   "look":    placeholder drawing: box, turret, tall, wide (Clunks) /
##              blob, bird, worm, plant, moth (Amalgamites) / boss (bosses).
##   "size":    [width, height] of the placeholder body, in pixels.
##   "immune":  statuses/terrain it ignores, e.g. ["burn", "lava"].
##   Minions (not rows in enemies.csv) also give "name", "faction", "hp" and
##   "neutral" (may it stand on the neutral columns?).
##
## Difficulty versions: any key can have a "_easy" / "_normal" / "_hard"
## version that wins on that difficulty ("attacks_hard"), and the Hard
## second mini boss (round 14) first looks for "_hard_late".
## Bosses list "phases" (see the Repossessor) and may have a "hand" (Facsimile).
##
## Every attack must be dodgeable: each one has a warning (delay / tell /
## a lit lane) long enough to step out of. See design/run-and-enemies.md.

# ---------------------------------------------------------------- boss attacks
# Written once here and reused in several phases below.

const REPO_CLAW := "every(4s): delay(0.9) + projectile(260, 0) + damage(12) + pull(1)"
## Hard: a second claw 0.4s after the first, in the same row.
const REPO_CLAW_HARD := "every(4s): delay(0.9) + repeat(2 x 0.4s): projectile(260, 0) + damage(12) + pull(1)"
const REPO_CRATE := "every(6s): lob(at=eli) + delay(1.2) + damage(15) + obstacle(20, landing, 6s, max 2)"
const REPO_FORECLOSE := "every(15s, first 0.5): column(col 2) + style(steal) + delay(2.0) + obstacle(40, col 3, 8s, ally) + steal_columns(claim, 2, 8s, until obstacle)"
const REPO_FORECLOSE_EASY := "every(15s, first 0.5): column(col 2) + style(steal) + delay(2.0) + obstacle(30, col 3, 6s, ally) + steal_columns(claim, 2, 6s, until obstacle)"
const REPO_FORECLOSE_HARD := "every(15s, first 0.5): column(col 2) + style(steal) + delay(2.0) + obstacle(50, col 3, 10s, ally) + steal_columns(claim, 2, 10s, until obstacle)"
const REPO_PURGE := "every(6s): panels(neutral) + delay(1.5) + damage(18)"

const FAX_BUSTER := "every(3s): delay(0.6) + repeat(3 x 0.15s): projectile(180, 0) + damage(6)"
const FAX_BUSTER_EASY := "every(3s): delay(0.6) + repeat(2 x 0.15s): projectile(180, 0) + damage(6)"
const FAX_BUSTER_HARD := "every(3s): delay(0.6) + repeat(4 x 0.15s): projectile(180, 0) + damage(6)"
const FAX_SWORD := "every(0.3s, eli_within 2): tiles_ahead(2) + delay(0.7) + melee + damage(18)"   # shape first, so the 2 panels light up during the 0.7s warning
const FAX_SWEEP := "every(1.5s, once): row_sweep(0.8, 0.4): projectile(208, 0) + damage(12)"
const FAX_GIRDER := "every(4.5s, once): column(at=eli) + delay(1.2) + damage(20)"
const FAX_LUNGE := "every(1.0s, eli_in_row): delay(0.9) + dash(to front, 0.06) + tiles_ahead(2) + damage(20) + status:bleed(2, 4s) + recover(1.5) + return"
const FAX_SPORES := "every(3s, once): shape(2x2, at=eli) + delay(1.5) + terrain(poison, , 6s)"
const FAX_OVERWRITE := "every(16s, first 0.5): column(col 2) + column(col 3) + column(col 4) + style(steal) + delay(2.0) + steal_columns(deny, 3-4, 8s) + steal_columns(claim, 2, 8s) + self + status:armor_break(25%, 8s)"
const FAX_OVERWRITE_HARD := "every(16s, first 0.5): column(col 2) + column(col 3) + column(col 4) + style(steal) + delay(2.0) + steal_columns(deny, 3-4, 10s) + steal_columns(claim, 2, 10s) + self + status:armor_break(25%, 10s)"

## Facsimile's two stances (phases 2-3): it swaps between them.
const FAX_TECH_STANCE := {
	"name": "TECH",
	"move": "rail(0.8s, col 7)",
	"attacks": [FAX_SWEEP, FAX_GIRDER],
}
const FAX_MAGIC_STANCE := {
	"name": "MAGIC",
	"move": "hop(0.8-1.4s, tell 0.3, diag, toward eli)",
	"attacks": [FAX_LUNGE, FAX_SPORES],
}
const FAX_MIRROR_PHASE := {
	"move": "mirror(0.5s)",
	"attacks": [FAX_BUSTER, FAX_SWORD],
	"attacks_easy": [FAX_BUSTER_EASY, FAX_SWORD],
	"attacks_hard": [FAX_BUSTER_HARD, FAX_SWORD],
}

# ---------------------------------------------------------------- the table

const DEFS := {
	# ======================== Clunks (Cybyte rejects): boxy, orange
	"clunk_test": {
		# The prototype's test enemy: random teleports, then a slow 2-row wave.
		"move": "teleport(1.2-1.8s)",
		"attacks": ["every(4.5s): rows(2 toward eli) + delay(1.0) + projectile(55, pierce) + damage(35)"],
		"look": "box",
	},
	"clunk_rivet": {
		"move": "rail(1.0s)",
		"attacks": ["every(3s): delay(0.8) + projectile(104, 0) + damage(12)"],
		# Hard: 2 rivets 0.3s apart, so a late dodge still eats the second.
		"attacks_hard": ["every(3s): delay(0.8) + repeat(2 x 0.3s): projectile(104, 0) + damage(12)"],
		"look": "turret",
		"size": [20, 20],
	},
	"clunk_stamper": {
		"move": "loop(1.4s)",
		"attacks": ["every(4s): area(0, at=eli) + delay(1.0) + damage(15) + crack"],
		"look": "tall",
		"size": [20, 30],
	},
	"clunk_sparkplug": {
		"move": "teleport(2.0-2.5s)",
		"attacks": [
			"every(7s): enemy_side_random(2) + delay(1.2) + terrain(charged, , 8s)",
			"every(2.5s, needs charged): panels(charged) + delay(0.8) + damage(14)",
		],
		"look": "box",
		"size": [22, 22],
	},
	"clunk_ramjack": {
		"move": "track_row(1.2s, eli, cols 6-7)",
		"attacks": ["every(1.0s, eli_in_row): delay(1.0) + dash(to col 3, 0.08) + tiles_ahead(1) + damage(20) + knockback(1, 10) + recover(1.5) + return"],
		"look": "wide",
		"size": [30, 22],
	},
	"clunk_gantry": {
		"move": "rail(1.0s, col 7)",   # its rail is column 7 (enemies.csv)
		"attacks": [
			"every(5s): column(at=eli) + delay(1.2) + damage(22)",
			"every(1.6s): delay(0.6) + projectile(80, 0) + damage(10)",
		],
		"look": "tall",
		"size": [24, 34],
	},
	"clunk_chiller": {
		"move": "wander(1.3s, diag, prefer middle)",
		"attacks": [
			# The recover(1.5) keeps it quiet after a spray, so a frozen Eli is never chained.
			"every(6s): row(at=eli, cols 0-2) + delay(1.0) + damage(8) + status:freeze(1.0s, 15) + terrain(ice, , 8s) + recover(1.5)",
			"every(2s): delay(0.5) + projectile(156, 0) + damage(12)",
		],
		"look": "box",
		"size": [26, 24],
	},
	"clunk_picket": {
		"move": "rail(1.6s)",
		"attacks": [
			"every(12s): column(col 3) + column(col 4) + style(steal) + delay(1.5) + obstacle(30, col 3, 6s, ally) + steal_columns(deny, 3-4, 6s, until obstacle)",
			"every(2.5s): delay(0.6) + projectile(130, 0) + damage(10)",
		],
		"look": "tall",
		"size": [18, 30],
	},
	"clunk_isotope": {
		"move": "wander(1.8s)",
		"attacks": [
			"every(4s): shape(2 tall, at=eli) + delay(1.2) + damage(12) + status:radiation(2, 1s, 10s, 3, 30)",
			# Its leak: always a little irradiated, so it explodes when defeated.
			"every(9s, passive, first 0.1): self + status:radiation(1, 2s, 10s, 1, 30)",
		],
		"look": "wide",
		"size": [30, 24],
	},
	"clunk_strafer": {
		"move": "wander(0.8s, vertical, cols 6-7)",
		"attacks": ["every(5s): row_sweep(0.6, 0.4): projectile(208, 0) + damage(10)"],
		"look": "turret",
		"size": [24, 22],
	},
	"clunk_warden": {
		"move": "track_row(1.2s, ally)",
		"attacks": [
			"every(8s): ally_lowest_hp + delay(1.0) + shield(40, 6s)",
			"every(3s): delay(0.8) + projectile(70, pierce) + damage(16)",
		],
		"look": "tall",
		"size": [26, 32],
	},

	# ======================== Amalgamites (Wixer rejects): blobby, purple
	"amal_bilehopper": {
		"move": "hop(0.8-1.6s, tell 0.3, diag, far 25%)",
		"attacks": ["every(2.5-3.5s): lob(4 ahead) + delay(0.9) + damage(10) + status:slow(30%, 2s)"],
		"look": "blob",
		"size": [20, 16],
	},
	"amal_snapjaw": {
		"move": "wander(0.6-1.2s, toward eli, cols 5-7)",
		"attacks": ["every(1.2s, eli_in_row): delay(0.8) + dash(to col 3, 0.06) + tiles_ahead(2) + damage(16) + status:bleed(2, 4s) + recover(1.2) + return"],
		"look": "worm",
		"size": [28, 16],
	},
	"amal_glintcrow": {
		"move": "teleport(1.5-2.5s, tell 0.4)",
		"attacks": ["every(3s): shape(x, at=eli) + delay(1.0) + damage(9)"],
		"look": "bird",
		"size": [22, 18],
	},
	"amal_grubsack": {
		"move": "wander(3-4s, cols 6-7)",
		"attacks": ["every(6s): delay(1.0) + summon(amal_grubling, 1, col 5, max 2)"],
		"look": "blob",
		"size": [30, 24],
	},
	"amal_cinder": {
		"move": "hop(0.9-1.5s, diag, far 50%)",
		"attacks": [
			"on_move: terrain(lava, landing, 4s)",
			"every(3s): lob(3 ahead) + shape(3 tall, at landing) + delay(1.0) + damage(10) + terrain(lava, , 5s)",
		],
		"immune": ["burn", "lava"],
		"look": "worm",
		"size": [26, 14],
	},
	"amal_mirebloom": {
		"move": "burrow(6-8s, tell 0.6)",
		"attacks": [
			"every(5s): shape(2x2, at=eli) + delay(1.5) + terrain(poison, , 6s) + status:poison(2, 1s, 3s, 3)",
			"every(4s): row_pierce + delay(0.8) + damage(12) + status:root(0.8s)",
		],
		"look": "plant",
		"size": [24, 26],
	},
	"amal_leyleech": {
		"move": "burrow(2-3s, tell 0.5, prefer neutral)",
		"attacks": [
			"every(1s, passive, on_neutral, first 0.1): self + status:regen(4, 1s, 1.5s)",
			"every(3.5s, eli_in_row): delay(0.8) + hitscan_row + damage(10) + pull(1) + status:grievous(5s)",
		],
		"look": "worm",
		"size": [24, 14],
	},
	"amal_gloam": {
		"move": "teleport(1.2-2.0s, afterimage)",
		# 4s stealthed (it keeps blinking), then solid: two sigils.
		"attacks": ["every(6s): self + status:stealth(4s) + wait(4.0) + area(0, at=eli) + enemy_side_random(1) + delay(1.2) + damage(15) + status:blind(1.5s)"],
		"look": "blob",
		"size": [22, 22],
	},
	"amal_hydraling": {
		"move": "hop(1.0-1.4s, diag, no_repeat)",
		"attacks": [
			"every(3.5s): rows(3 around) + delay(1.0) + projectile(100, 0) + damage(14) + status:poison(2, 1s, 3s, 3)",
			"on_death: summon(amal_hydrahead, 2, beside)",
		],
		"look": "worm",
		"size": [30, 26],
	},
	"amal_lullmoth": {
		"move": "drift(1.0s)",
		"attacks": [
			"every(6s): shape(3 wide, at=eli) + delay(1.2) + status:sleep(1.5s, 10)",
			"every(3s): rows(2 toward eli) + delay(0.7) + projectile(90, pierce) + damage(10) + knockback(1, 0)",
		],
		"look": "moth",
		"size": [26, 20],
	},

	# ======================== minions (part of other enemies' designs; not in enemies.csv)
	"amal_grubling": {
		"name": "Grubling", "faction": "amalgamite", "hp": 10, "neutral": true,
		"move": "crawl(1.0s, to col 3)",
		"attacks": ["every(0.2s, arrived, first 0.2): area(1, self) + delay(0.8) + damage(12) + status:poison(2, 1s, 3s, 3) + die"],
		"look": "worm",
		"size": [14, 8],
	},
	"amal_hydrahead": {
		"name": "Hydrahead", "faction": "amalgamite", "hp": 60, "neutral": false,
		"move": "wander(1.6-2.4s)",
		"attacks": ["every(2.5s): delay(0.8) + projectile(100, 0) + damage(10)"],
		"look": "blob",
		"size": [16, 16],
	},

	# ======================== bosses (simplified first versions; see run-and-enemies.md)
	"boss_repossessor": {
		"hp": 650, "hp_easy": 500, "hp_hard": 700, "hp_hard_late": 850,
		# Warnings never get shorter; only the gaps between attacks do.
		"gap_mult_easy": 1.2, "gap_mult_hard": 0.85,
		"look": "boss",
		"size": [36, 40],
		# Helpers standing with it at the start ("id@col,row").
		"start_helpers_hard": ["clunk_rivet@7,0"],
		"start_helpers_hard_late": ["clunk_rivet@7,0", "clunk_ramjack@7,3"],
		"phases": [
			{   # Phase 1, Collection (100-50%): claw + crates.
				"move": "track_row(1.0s, eli, cols 6-6)",
				"attacks": [REPO_CLAW, REPO_CRATE],
				"attacks_hard": [REPO_CLAW_HARD, REPO_CRATE],
			},
			{   # Phase 2, Foreclosure (50-0%): it rolls into the neutral zone.
				"below": 0.5, "invuln": 1.5, "neutral": true,
				"move": "track_row(0.9s, eli, cols 3-4)",
				"attacks": [REPO_CLAW, REPO_FORECLOSE, REPO_PURGE],
				"attacks_easy": [REPO_CLAW, REPO_FORECLOSE_EASY, REPO_PURGE],
				"attacks_hard": [REPO_CLAW_HARD, REPO_FORECLOSE_HARD, REPO_PURGE],
				"attacks_hard_late": [REPO_CLAW_HARD, REPO_CRATE, REPO_FORECLOSE_HARD, REPO_PURGE],
				# Normal: it radios in a Rivet Turret.
				"enter_normal": "summon(clunk_rivet, 1, col 7)",
			},
		],
	},
	"boss_facsimile": {
		"hp": 1200, "hp_easy": 900, "hp_hard": 1500,
		"gap_mult_easy": 1.2, "gap_mult_hard": 0.85,
		"look": "boss",
		"size": [30, 44],
		# Its hand: 3 Skill names float over its head; it plays the leftmost every
		# `every` seconds (that name glows for `tell` seconds first).
		"hand": {
			"every": 6.0, "tell": 1.0,
			"cards": [
				{"name": "Flask Toss", "effects": "lob(at=eli) + delay(1.2) + damage(18)"},
				{"name": "Pillar Strike", "effects": "column(at=eli) + delay(1.2) + damage(20)"},
				{"name": "Anvil Drop II", "effects": "shape(x, at=eli) + delay(1.4) + damage(22)"},
				{"name": "Area Steal", "effects": "column(col 3) + column(col 4) + style(steal) + delay(1.5) + steal_columns(deny, 3-4, 6s)"},
				{"name": "Barrier Plate", "effects": "self + shield(40, 6s)"},
				{"name": "Toxic Spill", "effects": "column(at=eli) + delay(1.2) + terrain(poison, , 6s)"},
			],
		},
		"phases": [
			FAX_MIRROR_PHASE,
			{   # Phase 2, Rejection (65-30%): stances swap every 8s.
				"below": 0.65, "invuln": 2.0, "neutral": true,
				"stances": [FAX_TECH_STANCE, FAX_MAGIC_STANCE], "stance_every": 8.0, "stance_tell": 1.0,
				"attacks": [],
				"enter_normal": "summon(clunk_rivet, 1, col 7)",
				"enter_hard": "summon(clunk_rivet, 1, col 7)",
			},
			{   # Phase 3, Overwrite (30-0%): faster swaps, and it shifts the border.
				"below": 0.30, "invuln": 2.0, "neutral": true,
				"stances": [FAX_TECH_STANCE, FAX_MAGIC_STANCE], "stance_every": 5.0, "stance_tell": 1.0,
				"attacks": [FAX_OVERWRITE],
				"attacks_hard": [FAX_OVERWRITE_HARD],
				"enter_hard": "summon(amal_bilehopper, 1, random)",
			},
		],
		# Easy: only 2 phases (Mirror, then Rejection from 50% to the end).
		"phases_easy": [
			FAX_MIRROR_PHASE,
			{
				"below": 0.5, "invuln": 2.0, "neutral": true,
				"stances": [FAX_TECH_STANCE, FAX_MAGIC_STANCE], "stance_every": 8.0, "stance_tell": 1.0,
				"attacks": [],
			},
		],
	},
}

## Enemies that aren't built yet borrow the behaviour of the closest built one
## (the round still plays; a warning says which). Everything in DEFS is built,
## so this only matters for new rows added to enemies.csv later.
const STAND_INS := {}
## Used when an enemy has no entry in DEFS and no stand-in above.
const FALLBACK_ID := "clunk_test"

## Ids already warned about, so each warning shows once per session.
static var _warned: Dictionary = {}
## Parsed attack text, cached: text -> sections (see EffectParser.parse).
static var _parsed: Dictionary = {}


## Is there a behaviour for this enemy?
static func has_def(id: String) -> bool:
	return DEFS.has(id)


## The id whose behaviour this enemy uses: itself if it's built, else its
## stand-in (with one warning).
static func resolve_id(id: String) -> String:
	if DEFS.has(id):
		return id
	var stand_in: String = STAND_INS.get(id, FALLBACK_ID)
	if not _warned.has(id):
		_warned[id] = true
		push_warning("EnemyAI: '%s' has no behaviour yet; '%s' stands in for it (add it to scripts/enemies/enemy_ai.gd)" % [id, stand_in])
	return stand_in


static func get_def(id: String) -> Dictionary:
	return DEFS.get(id, {})


## Looks up `key` in a def (or a phase), preferring a difficulty version:
## variants ["hard_late", "hard"] tries "attacks_hard_late", then "attacks_hard",
## then plain "attacks".
static func pick(d: Dictionary, key: String, variants: Array, fallback = null):
	for v in variants:
		var versioned: String = key + "_" + String(v)
		if d.has(versioned):
			return d[versioned]
	return d.get(key, fallback)


## Parses one attack text into steps (cached). Returns the first section.
static func parse_attack(text: String) -> Array:
	if not _parsed.has(text):
		var sections: Array = EffectParser.parse(text)
		_parsed[text] = sections[0] if not sections.is_empty() else []
	return _parsed[text]


## Checks every enemy's attacks once and warns about blocks that aren't built,
## so a typo in this table shows up in the Output panel right away.
static func check_all() -> void:
	if _warned.has("__checked"):
		return
	_warned["__checked"] = true
	for id in DEFS:
		var texts: Array = []
		_collect_texts(DEFS[id], texts)
		for text in texts:
			var reasons := EffectRunner.find_unsupported(EffectParser.parse(text), true)
			# Trigger wrappers (every, on_death, on_move) are read by enemy.gd.
			reasons = reasons.filter(func(r): return not (String(r).contains("'every'") or String(r).contains("'on_death'") or String(r).contains("'on_move'")))
			if not reasons.is_empty():
				push_warning("EnemyAI: %s has an attack the game can't fully run: %s (%s)" % [id, "; ".join(PackedStringArray(reasons)), text])


## Every attack text inside a def (all phases, stances, difficulty versions, hand).
static func _collect_texts(value, out: Array) -> void:
	if value is String:
		var s: String = value
		if s.begins_with("every") or s.begins_with("on_") or s.contains(" + "):
			out.append(s)
	elif value is Array:
		for v in value:
			_collect_texts(v, out)
	elif value is Dictionary:
		for k in value:
			if String(k).begins_with("move") or String(k) == "name" or String(k) == "look":
				continue
			_collect_texts(value[k], out)
