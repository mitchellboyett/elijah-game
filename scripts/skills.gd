class_name Skills
extends RefCounted
## Helpers for Skills: the Cards Eli plays mid-battle from his hand of 3.
## ("Card" is the umbrella word for every collectible: Skills, weapons,
## armor and modules. This file is only about Skills.)
##
## The Skill data itself lives in design/content/skills.csv and is loaded by
## content.gd. Adding a Skill = adding a row there (status "approved") using the
## building blocks in design/effect-system.md. No code needed, unless the row
## uses a block that isn't built yet (see design/pipeline-status.md).

## The prototype's test deck. Leave it empty to bring ONE copy of every Skill
## the game can fully run, so every built Skill can be tried. Or list Skill ids
## (duplicates allowed) to test a specific mix, e.g.:
##     const TEST_DECK := ["flask_toss", "flask_toss", "hook_chain", "redline"]
## Unknown or unsupported ids are skipped with a warning.
const TEST_DECK: Array = []


## A Skill's data by id (empty Dictionary if there's no such playable Skill).
static func get_skill(id: String) -> Dictionary:
	return Content.skills().get(id, {})


## Every Skill id the game can fully run right now.
static func supported_ids() -> Array:
	var ids: Array = []
	var all := Content.skills()
	for id in all:
		if all[id]["supported"]:
			ids.append(id)
	return ids


## The deck Eli brings into the prototype battle (not shuffled yet).
static func build_test_deck() -> Array:
	if TEST_DECK.is_empty():
		return supported_ids()
	var deck: Array = []
	for id in TEST_DECK:
		var skill := get_skill(id)
		if skill.is_empty():
			push_warning("Skills.TEST_DECK: no approved Skill '%s'" % id)
		elif not skill["supported"]:
			push_warning("Skills.TEST_DECK: '%s' uses blocks that aren't built yet" % id)
		else:
			deck.append(id)
	return deck
