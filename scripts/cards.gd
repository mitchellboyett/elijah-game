class_name Cards
extends RefCounted
## Helpers for cards (called "Skills" on screen).
##
## The card data itself now lives in design/content/cards.csv and is loaded by
## content.gd. Adding a card = adding a row there (status "approved") using the
## building blocks in design/effect-system.md. No code needed, unless the row
## uses a block that isn't built yet (see design/pipeline-status.md).

## The prototype's test deck. Leave it empty to bring ONE copy of every card
## the game can fully run, so every built card can be tried. Or list card ids
## (duplicates allowed) to test a specific mix, e.g.:
##     const TEST_DECK := ["flask_toss", "flask_toss", "hook_chain", "redline"]
## Unknown or unsupported ids are skipped with a warning.
const TEST_DECK: Array = []


## A card's data by id (empty Dictionary if there's no such playable card).
static func get_card(id: String) -> Dictionary:
	return Content.cards().get(id, {})


## Every card id the game can fully run right now.
static func supported_ids() -> Array:
	var ids: Array = []
	var all := Content.cards()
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
		var card := get_card(id)
		if card.is_empty():
			push_warning("Cards.TEST_DECK: no approved card '%s'" % id)
		elif not card["supported"]:
			push_warning("Cards.TEST_DECK: '%s' uses blocks that aren't built yet" % id)
		else:
			deck.append(id)
	return deck
