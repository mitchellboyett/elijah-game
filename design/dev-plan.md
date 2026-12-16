# Development plan: roguelike v1

## Phases
| # | Phase | What "done" looks like |
|---|---|---|
| 1 | **Combat core** (done) | 8x4 board, movement, buster + longsword, Skills with cooldowns, Fire Module, armor, Area Steal, test Clunk |
| 2 | **Data pipeline** | Content loads from `design/content/*.csv`; Skills/items run on the effect building blocks; no hard-coded items |
| 3 | **Loadout screen** | Pick 5 armor pieces, a ranged + a melee weapon, a module and a deck; customize Eli |
| 4 | **Run loop** | Pick difficulty; 10/15/20 rounds (Easy/Normal/Hard); mini boss halfway (Hard: 2), final boss last; random boards from a pool; 10% heal between rounds on Easy/Normal; rewards between rounds, win/lose, board effects |
| 5 | **Enemy roster** | 25 Clunks, 25 Amalgamites, 12 mini bosses, 9 final bosses |
| 6 | **Content fill** | 275 armor, 180 weapons, 80 modules, 200-250 Skills |
| 7 | **Progression and balance** | Unlocks between runs, drop rates, tuning |
| 8 | **Art and audio** | Sprites, effects, music and SFX |

Content (phases 5-6) is designed in parallel with building phases 2-4, in batches.

## While travelling (2 weeks, phone only)
You can't test the game on the road, so use the time for **design**, which needs no testing.
Code written on the road waits until you can run it, so keep it to phase 2 (the data pipeline):
it's mostly plumbing, and testing it is quick when you're back.

### Week 1: foundations
1. Answer the open questions on the whiteboard (loadout rules, drops, unlocks, stages).
2. Lock the effect building blocks with `content-designer` (`design/effect-system.md`).
3. Names and lore pass with `lore-writer`: faction names, game title, tone.
4. First content batch: 30 Skills and one weapon family's commons.

### Week 2: enemies and runs
1. `encounter-designer`: 10 Clunks, 10 Amalgamites, 1 mini boss and 1 final boss per difficulty.
2. Stage themes for the board pool (20+ boards), plus a first list of board effects.
3. `balance-analyst`: check batch 1 and turn the board-effect tables into final weights.
4. Review and approve: mark the rows you like as `approved`.

### When you're back
Pull, test the phase 2 code, then build phases 3-4 on top of the approved content.

## How to brainstorm from your phone
Talk to me normally, and name an agent when you want a specialist. For example:
- "Use content-designer to draft 15 common magic weapons, mostly ranged."
- "Use encounter-designer for 3 Amalgamites that punish standing still."
- "Use lore-writer to give me 10 faction name options for the magic faction."
- "Use balance-analyst to check the Skills we have so far."
- "Show me the rare Skills so far" / "Approve rows 4, 7 and 9 of the Skills."

Everything they produce lands in `design/` in the repo, and I'll keep the whiteboard in step.
