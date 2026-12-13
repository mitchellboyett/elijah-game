class_name Modules
extends RefCounted
## Modules: passive effects that give Eli's attacks a theme.
## Eli has one module slot for now.

const DATA := {
	"fire": {
		"name": "Fire Module",
		"text": "All attacks burn: 2 dmg every 0.5s for 3s",
		"burn_damage": 2,
		"burn_tick": 0.5,       # seconds between burn ticks
		"burn_duration": 3.0,   # a new hit refreshes this; burns don't stack
		"color": Color(1.0, 0.5, 0.15),
	},
}
