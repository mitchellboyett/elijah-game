# Board effects: the 3-roll system

When a round starts, the game may give the board special effects. Three rolls decide them:

1. **How many?** 0, 1, 2 or 3 effects.
2. **Which ones?** Picked from the effect list (no repeats in one round).
3. **How strong?** Each effect rolls weak, normal or strong.

## Keeping the numbers simple: weights, not percentages
Every table uses **weights**: whole numbers where bigger means more likely. The game turns them
into chances automatically, so you never have to make anything add up to 100.
Example: weights `0: 6, 1: 3, 2: 1` give 60% / 30% / 10%.

Each table can have one column per difficulty, so harder runs roll more and stronger effects.

### Roll 1: number of effects (draft)
| Effects | Easy | Normal | Hard |
|---|---|---|---|
| 0 | 6 | 4 | 2 |
| 1 | 3 | 4 | 4 |
| 2 | 1 | 2 | 3 |
| 3 | 0 | 0 | 1 |

### Roll 2: which effect
Each effect in `content/board_effects.csv` gets a weight (common effects higher, wild ones lower).
Effects can be limited to certain stages or difficulties.

### Roll 3: strength (draft)
| Strength | Easy | Normal | Hard |
|---|---|---|---|
| Weak | 6 | 3 | 1 |
| Normal | 3 | 5 | 4 |
| Strong | 1 | 2 | 5 |

## Open questions
- Should boss rounds (mini and final bosses) roll effects, use fixed ones, or have none?
- Should some effects help Eli, not just hurt him?
- Should the player see the board's effects before the round starts?
