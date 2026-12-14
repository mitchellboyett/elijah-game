class_name Weapons
extends RefCounted
## Eli's weapons, as plain data.
## Eli carries two weapons: one ranged and one melee. The buster and the
## longsword are the starter pair; unlocked weapons replace them.
## Only one of the two can attack at a time.
##
## fire_rate / swing_speed = seconds before Eli can attack again (lower = faster).

const BUSTER := {
	"name": "Buster",
	"damage": 2,
	"charged_damage": 20,
	"charge_time": 1.0,
	"fire_rate": 0.18,
}

const DATA := {
	"longsword": {
		"name": "Longsword",
		"damage": 10,
		"swing_speed": 0.7,
		"reach": 2,             # hits this many panels straight ahead
		"color": Color(0.9, 0.95, 1.0),
	},
}
