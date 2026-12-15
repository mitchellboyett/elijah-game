class_name Weapons
extends RefCounted
## Helpers for Eli's weapons.
##
## Weapon data now lives in design/content/weapons.csv and is loaded by
## content.gd. Each row's `effects` column says what one attack does, e.g.
##     tiles_ahead(3) + damage(8)
## and an optional charged attack after a ";":
##     hitscan_row + damage(2); charged(1s): hitscan_row + damage(20)
## `attack_speed` = seconds before Eli can attack again (lower = faster).
##
## Eli carries two weapons: one ranged and one melee. The Buster and the
## Longsword are the starter pair; unlocked weapons replace them.
## Only one of the two can attack at a time.

const STARTER_RANGED := "buster"
const STARTER_MELEE := "longsword"


## A weapon's data by id (empty Dictionary if there's no such playable weapon).
static func get_weapon(id: String) -> Dictionary:
	return Content.weapons().get(id, {})


## Returns `id` if it's a supported weapon of the right type ("ranged" or
## "melee"); otherwise warns and returns the matching starter weapon.
static func pick(id: String, type: String) -> String:
	var starter := STARTER_RANGED if type == "ranged" else STARTER_MELEE
	var weapon := get_weapon(id)
	if weapon.is_empty():
		push_warning("Weapons: no approved weapon '%s'; using %s" % [id, starter])
		return starter
	if String(weapon.get("type", "")) != type:
		push_warning("Weapons: '%s' isn't a %s weapon; using %s" % [id, type, starter])
		return starter
	if not weapon["supported"]:
		push_warning("Weapons: '%s' uses blocks that aren't built yet; using %s" % [id, starter])
		return starter
	return id
