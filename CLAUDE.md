# ELI: Cybernetic Sorcerer (working title): project brief

Read this before working on the project. It is the shared context for every agent.

## The game
A Mega Man Battle Network-style battler set in 2100, where cybernetics meet magic.
Hero: Elijah "Eli", 18, who wields both tech and magic after an accident.
Factions: the magic faction **Wixers** (rejects = **Amalgamites**) and the tech faction
**Cybytes** (rejects = **Clunks**). Eli fights **in person** (no cyber world): the loadout screen is
a teleporter pad; starting a run teleports him onto board 1, and after each round he teleports
to the next board.

**Naming (decided, updated):** every collectible is a **Card**: Skills, weapons, armor and modules
are all Cards, each with a unique ID (shown as `SK-0006`, `WP-0001`, `AR-0045`, `MD-0001`; the
prefixes are Claude's pick). **Skills** are the Cards played mid-battle; their sheet and code are
`design/content/skills.csv` and `scripts/skills.gd` (class `Skills`). "Card" is only the umbrella
term: in code and docs, say "Skill" when you mean the battle ones. Ids must stay unique across
every content sheet.

**First release is a roguelike**, focused on collectibles, combat and roguelike progression.
The story-driven RPG comes later; don't build RPG systems (overworld, NPCs, dialogue) yet.

## Run structure
1. **Loadout screen:** pick and customize Eli: 5 armor pieces (helmet, breastplate, greaves, boots,
   amulet; no gauntlets, Eli's arms stay visible), 2 weapons (one ranged, one melee),
   1 module, a 20-Skill deck (max 2 copies of a Skill), and 2 colors (one for tech gear, one
   for magic gear).
2. **Pick a difficulty** (3 tiers). The difficulty sets the run length and healing:

   | Difficulty | Rounds | Mini boss | Final boss | Healing between rounds |
   |---|---|---|---|---|
   | Easy | 10 | round 5 | round 10 | 10% of max HP |
   | Normal | 15 | round 8 | round 15 | 10% of max HP |
   | Hard | 20 | rounds 7 and 14 | round 20 | none |

   Mini boss rounds are "halfway" (Hard has two, at the thirds); exact rounds are Claude's pick.
3. **Rounds:** regular rounds have
   2-4 enemies (3 is the sweet spot). 4 enemies = at most 2 different types. 2 enemies only early
   in the run or when both are stronger enemies. Boss rounds have 1-3 fighters in total (the boss
   plus any helpers). Each round's board is **drawn at random from a shared pool** (no repeats
   within a run; the pool needs at least 20 boards so Hard never repeats).
4. Each round's board may roll **board effects** (see `design/board-effects.md`).
5. **Rewards:** a small chance to unlock gear/Skills after each fight, mystery crystals that
   pay out if they survive the fight, and currency. Details: `design/collection.md`.

## Collection rules (see `design/collection.md`)
- Starters: Buster (ranged) and Longsword (melee, slow, 10 dmg, 2 panels ahead). No color;
  replaced by unlocks; not counted in the 180 weapons.
- 10 border colors. Armor, modules and tech/magic weapons are labeled `tech` or `magic` and must
  match the color chosen for that side. Human weapons have no color, fit any loadout, and are
  generally weaker. Skills have colors but no tech/magic label.
- Colors: red, orange, gold, green, teal, blue, violet, pink, white, black. Gold drops less
  often, costs 50% more to recolor, and shimmers. Each color has a symbol (see collection.md).
- **Colors are accents (decided):** an equipped armor piece or weapon keeps its own sprite; only
  its accent pixels take the card color. **Gold** is the one color that recolors the whole item.
  Item previews/icons stay uncolored. How the art does this: `design/art-pipeline.md`.
- **Color never shows rarity.** Rarity = rarity pips: 1-4 small diamonds on the name plate.
  Color symbols never use a diamond shape.

## Skills
Every Skill stays playable all game; rarer Skills feel clearly stronger (drawbacks optional and light). Rules and references: `design/card-design.md`.

## Status effects
26 decided statuses (incl. Radiation) in `design/status-effects.md`. Content uses only those.

## Resolution and art (decided)
Game resolution is **640x360**, scaled 3x to 1920x1080 (pixel-perfect integer scaling). Eli is
drawn as layered sprite sheets (body + one sheet per gear piece), 64x80 frames. Spec:
`design/art-pipeline.md`.

## Combat rules (already in the prototype)
- 8x4 board. Columns 0-2 are Eli's side, 3-4 neutral, 5-7 the enemy side.
- Each side normally moves within a 5x4 area (its 3 columns + the 2 neutral ones).
  Some enemies can't use the neutral columns.
- Eli moves exactly one panel per press. Enemies may move in unusual patterns.
- Eli's two weapons share one attack timer: only one attacks at a time.
- Skills are played mid-battle from a hand of 3. Each Skill has its own cooldown,
  set by its strength. A played Skill's slot refills after that cooldown.
- Column ownership can change mid-battle (e.g. Area Steal).
- **Real-time** (decided): no pause to pick Skills.
- **Claiming** (decided): claiming enemy panels doesn't make them Eli's; it turns them **neutral**,
  growing the neutral zone into the enemy's side. Neutral panels can be cracked.

## Content targets (v1)
| Category | Total | Split | Common | Uncommon | Rare | Legendary |
|---|---|---|---|---|---|---|
| Armor | 275 | 55 each: helmet, breastplate, greaves, boots, amulet | 25 | 15 | 10 | 5 |
| Weapons | 180 | 60 each: magic, tech, human (mix of melee and ranged) | 26 | 16 | 12 | 6 |
| Modules | 80 | n/a | 40 | 20 | 12 | 8 |
| Skills | 330 | unique effects; commons can have stronger II/III/IV variants (see `design/card-design.md`) | 150 | 80 | 60 | 40 |
| Enemies | 71 | 25 Clunks, 25 Amalgamites, 12 mini bosses (4 per difficulty), 9 final bosses (3 per difficulty) | | | | |

Rarity counts are **per armor slot** and **per weapon family**.

## Where things live
| Path | What |
|---|---|
| `scripts/`, `scenes/` | Godot 4.8 game code (GDScript, tabs for indentation) |
| `design/` | Design docs and content sheets: the source of truth for content |
| `design/content/*.csv` | One row per item/Skill/enemy (Skills are in `skills.csv`). Agents add rows here before any code is written. Armor and modules have an `affinity` column (tech/magic). |
| `design/collection.md` | Unlocks, crystals, currency, colors, rarity display |
| `design/ui-menus.md` | Main menu, loadout (teleporter) and deck edit screens; 5 saved deck slots |
| `design/art-pipeline.md` | Art spec: 640x360, 64x80 frames, animation rows, layers, accent key colors |
| `design/sprite-rules.md` | Sprite review checklist (Mitch adds rules); checked by the `sprite-reviewer` agent and `tools/check_sprites.py` |
| `art/` | Sprite sheets and shaders (`art/eli/<slot>/<item_id>.png`, `art/shaders/`) |
| `HOW_IT_WORKS.md` | Beginner-friendly guide to the code. Update it when you add files or systems. |
| `.claude/agents/` | The project's specialist agents |

## Rules for everyone
- **Data, not code, for content.** Items, Skills and enemies are rows of data built from shared
  effect building blocks (`design/effect-system.md`). A new Skill should almost never need new code.
  If an idea needs a new building block, flag it rather than special-casing one item.
- **Mitch is learning to code.** Keep code commented, simple and readable. Explain the why.
- **Godot can't run in the cloud workspace.** Code can't be tested here, so write carefully,
  have `code-reviewer` check it, and say plainly that changes are untested.
- **Mitch decides.** Agents propose; anything that changes the game's direction goes on the
  whiteboard's open questions or to Mitch, not straight into the game.
- Each content row has a `status`: `idea` -> `approved` (Mitch said yes) -> `implemented`.
  Only Mitch moves a row to `approved`.
- Commit small, with clear messages. Mitch pulls and tests on his PC.
