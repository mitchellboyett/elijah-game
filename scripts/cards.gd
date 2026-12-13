class_name Cards
extends RefCounted
## Every battle card, as plain data. Adding a card = adding an entry here
## (plus its effect in player.gd -> play_card). Later this can move into a
## spreadsheet or Godot Resource files so you can edit cards without code.
##
## "cooldown" = seconds before the slot you played it from gets a new card.
## Stronger cards have longer cooldowns.

const DATA := {
	"flask_toss": {
		"name": "Flask Toss",
		"short": "MAGIC  40 dmg, lob 3 ahead",
		"damage": 40,
		"cooldown": 6.0,
		"color": Color(0.75, 0.45, 1.0),
	},
	"cyber_sword": {
		"name": "Cyber Sword",
		"short": "TECH  60 dmg, 3 tiles in front",
		"damage": 60,
		"cooldown": 8.0,
		"color": Color(0.35, 0.9, 1.0),
	},
	"machine_gun": {
		"name": "Machine Gun",
		"short": "HUMAN  5 shots x 8 dmg",
		"damage": 8,
		"cooldown": 4.0,
		"color": Color(1.0, 0.75, 0.3),
	},
	"field_repair": {
		"name": "Field Repair",
		"short": "TECH  heal 40 HP",
		"heal": 40,
		"cooldown": 12.0,
		"color": Color(0.45, 1.0, 0.55),
	},
	"area_steal": {
		"name": "Area Steal",
		"short": "TERRAIN  take ground for 12s",
		"duration": 12.0,
		"cooldown": 14.0,
		"color": Color(0.45, 0.7, 1.0),
	},
}

## The deck Eli brings into battle. Duplicates are allowed.
const STARTER_DECK := [
	"flask_toss", "flask_toss", "flask_toss",
	"cyber_sword", "cyber_sword", "cyber_sword",
	"machine_gun", "machine_gun",
	"field_repair", "field_repair",
	"area_steal", "area_steal",
]
