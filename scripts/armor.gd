class_name Armor
extends RefCounted
## Armor pieces, one per slot. Each gives some HP plus a bonus tied to
## what that body part does:
##   helmet    -> head / aiming:  the buster charges faster
##   greaves   -> legs / footing: less damage from attacks along the ground
##   amulet    -> worn charm:     the melee weapon swings faster (placeholder perk)
## (Mitch swapped Gauntlets for Amulets: Eli's arms stay visible in his design.)
##
## Bonuses are stat modifiers. "_mult" values multiply a base number
## (0.75 = 25% less), "max_hp" adds to Eli's HP.

const DATA := {
	"visor_helmet": {
		"slot": "helmet",
		"name": "Visor Helmet",
		"text": "+10 HP, buster charges 25% faster",
		"max_hp": 10,
		"charge_time_mult": 0.75,
	},
	"ground_greaves": {
		"slot": "greaves",
		"name": "Ground Greaves",
		"text": "+10 HP, -30% damage from ground attacks",
		"max_hp": 10,
		"ground_damage_mult": 0.7,
	},
	"carbon_amulet": {
		"slot": "amulet",
		"name": "Carbon Amulet",
		"text": "+5 HP, weapon swings 20% faster",
		"max_hp": 5,
		"swing_speed_mult": 0.8,
	},
}
