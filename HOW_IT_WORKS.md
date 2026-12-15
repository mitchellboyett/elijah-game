# Combat prototype: how it works

Press **F5** in Godot (or the ▶ Play button) to run it.

## Controls
| Action | Keyboard | Controller |
|---|---|---|
| Move one panel | Arrows or WASD | D-pad |
| Buster (tap) / charged shot (hold, release) | Z or J | A |
| Installed weapon (Longsword) | X or K | B |
| Play card in slot 1 / 2 / 3 | 1 2 3 (or U I O) | X / Y / RB |
| Restart | R | Start |

## The files
| File | What it does |
|---|---|
| `scenes/main.tscn` | The scene Godot opens. It holds one node that runs `battle.gd`. |
| `scripts/battle.gd` | The referee: draws the board and HUD, spawns Eli and the enemy, handles the card hand, hits and win/lose. |
| `scripts/grid.gd` | Board numbers (8x4, who may stand where) and helpers to turn a panel into a screen position. |
| `scripts/fighter.gd` | Shared code for anything with HP standing on a panel: moving, taking damage, flashing. |
| `scripts/player.gd` | Eli: one panel per press, buster + charge shot, longsword, what each card does. |
| `scripts/enemy.gd` | "Clunk", the test enemy: random hops on its own side, then a slow 2-row sweep every 3 moves. |
| `scripts/shot.gd` | A projectile that travels down one or more rows. |
| `scripts/cards.gd` | All card data (name, damage, cooldown, colour) and the starter deck. |
| `scripts/weapons.gd` | Buster and installed-weapon data (damage, fire rate, swing speed, reach). |
| `scripts/modules.gd` | Modules, e.g. the Fire Module that makes every attack burn. |
| `scripts/armor.gd` | Armor pieces (helmet, greaves, gauntlets): bonus HP plus one related perk each. |

## Easy things to tweak
- **Card damage or new deck mix:** `scripts/cards.gd`
- **Card cooldowns:** `cooldown` on each card in `scripts/cards.gd`
- **Buster / longsword damage, fire rate, swing speed, reach:** `scripts/weapons.gd`
- **Eli's loadout (weapon, module, armor worn):** the `# ---- Loadout ----` lines at the top of `scripts/player.gd`
- **Burn damage / tick / duration:** `scripts/modules.gd`
- **Armor bonuses:** `scripts/armor.gd`
- **Area Steal length:** `duration` on the card in `scripts/cards.gd`
- **Clunk's HP, move speed, sweep damage and speed:** constants at the top of `scripts/enemy.gd`
- **Board colours:** `ZONE_COLORS` in `scripts/battle.gd`

## Placeholder decisions (change any time)
- Cards are real-time: after you play a card, its slot refills once that card's cooldown runs out.
  Whether battles pause to pick cards is still an open question on the board.
- Buster and longsword share one attack timer, so only one can attack at a time.
- Everything is drawn with rectangles until there's art.

## Loadout systems
- **Fire Module:** every hit Eli lands (buster, longsword, cards) sets the target burning: 2 damage every 0.5s for 3s. A new hit resets the timer; burns don't stack.
- **Armor:** Visor Helmet (+10 HP, buster charges 25% faster), Ground Greaves (+10 HP, 30% less damage from waves and shots along the floor), Carbon Gauntlets (+5 HP, longsword swings 20% faster).
- **Area Steal card:** if the enemy can use the neutral columns, they become Eli's and the enemy is shut out (deny). Otherwise the enemy's front column becomes neutral ground (claim). Either lasts 12s; a bar under the board shows the time left. Anyone standing where they're no longer allowed gets pushed to the nearest legal panel.
