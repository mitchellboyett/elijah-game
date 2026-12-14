# Elijah (working title): project brief

Read this before working on the project. It is the shared context for every agent.

## The game
A Mega Man Battle Network-style battler set in 2100, where cybernetics meet magic.
Hero: Elijah "Eli", 18, who wields both tech and magic after an accident.
Factions (names TBD): a magic faction ("Nonaturalites", rejects = **Amalgamites**) and a
tech faction ("Techites", rejects = **Clunks**).

**First release is a roguelike**, focused on collectibles, combat and roguelike progression.
The story-driven RPG comes later; don't build RPG systems (overworld, NPCs, dialogue) yet.

## Run structure
1. **Loadout screen:** pick and customize Eli: 5 armor pieces, 2 weapons (one ranged, one melee),
   1 module, and a card deck.
2. **Pick a difficulty** (3 tiers).
3. **15 rounds:** round 10 is a mini boss, round 15 is the final boss.
4. Each round's board may roll **board effects** (see `design/board-effects.md`).

## Combat rules (already in the prototype)
- 8x4 board. Columns 0-2 are Eli's side, 3-4 neutral, 5-7 the enemy side.
- Each side normally moves within a 5x4 area (its 3 columns + the 2 neutral ones).
  Some enemies can't use the neutral columns.
- Eli moves exactly one panel per press. Enemies may move in unusual patterns.
- Eli's two weapons share one attack timer: only one attacks at a time.
- Cards are played mid-battle from a hand of 3. Each card has its own cooldown,
  set by its strength. A played card's slot refills after that cooldown.
- Column ownership can change mid-battle (e.g. Area Steal).

## Content targets (v1)
| Category | Total | Split | Common | Uncommon | Rare | Legendary |
|---|---|---|---|---|---|---|
| Armor | 275 | 55 each: helmet, breastplate, gauntlets, greaves, boots | 25 | 15 | 10 | 5 |
| Weapons | 180 | 60 each: magic, tech, human (mix of melee and ranged) | 26 | 16 | 12 | 6 |
| Modules | 80 | n/a | 40 | 20 | 12 | 8 |
| Cards | 200-250 | every card has a unique effect | n/a | n/a | n/a | n/a |
| Enemies | 71 | 25 Clunks, 25 Amalgamites, 12 mini bosses (4 per difficulty), 9 final bosses (3 per difficulty) | | | | |

Rarity counts are **per armor slot** and **per weapon family**.

## Where things live
| Path | What |
|---|---|
| `scripts/`, `scenes/` | Godot 4.8 game code (GDScript, tabs for indentation) |
| `design/` | Design docs and content sheets: the source of truth for content |
| `design/content/*.csv` | One row per item/card/enemy. Agents add rows here before any code is written. |
| `HOW_IT_WORKS.md` | Beginner-friendly guide to the code. Update it when you add files or systems. |
| `.claude/agents/` | The project's specialist agents |

## Rules for everyone
- **Data, not code, for content.** Items, cards and enemies are rows of data built from shared
  effect building blocks (`design/effect-system.md`). A new card should almost never need new code.
  If an idea needs a new building block, flag it rather than special-casing one item.
- **Mitch is learning to code.** Keep code commented, simple and readable. Explain the why.
- **Godot can't run in the cloud workspace.** Code can't be tested here, so write carefully,
  have `code-reviewer` check it, and say plainly that changes are untested.
- **Mitch decides.** Agents propose; anything that changes the game's direction goes on the
  whiteboard's open questions or to Mitch, not straight into the game.
- Each content row has a `status`: `idea` -> `approved` (Mitch said yes) -> `implemented`.
  Only Mitch moves a row to `approved`.
- Commit small, with clear messages. Mitch pulls and tests on his PC.
