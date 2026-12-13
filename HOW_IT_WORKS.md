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

## Easy things to tweak
- **Card damage or new deck mix:** `scripts/cards.gd`
- **Card cooldowns:** `cooldown` on each card in `scripts/cards.gd`
- **Buster / longsword damage, fire rate, swing speed, reach:** `scripts/weapons.gd`
- **Eli's HP:** `scripts/player.gd`
- **Clunk's HP, move speed, sweep damage and speed:** constants at the top of `scripts/enemy.gd`
- **Board colours:** `ZONE_COLORS` in `scripts/battle.gd`

## Placeholder decisions (change any time)
- Cards are real-time: after you play a card, its slot refills once that card's cooldown runs out.
  Whether battles pause to pick cards is still an open question on the board.
- Buster and longsword share one attack timer, so only one can attack at a time.
- Everything is drawn with rectangles until there's art.
