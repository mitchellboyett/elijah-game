# Skill design rules

Skills are the Cards Eli plays mid-battle ("Card" is the umbrella word for every collectible;
this file keeps its old name). Their sheet is `design/content/skills.csv`.

Read this before designing any Skill. Decisions from Mitch are marked **(decided)**.

## Targets (decided)
330 Skills: **150 common, 80 uncommon, 60 rare, 40 legendary.**
Variants (e.g. Stage Break II/III) count as separate Skills toward these numbers.

## Every Skill stays playable all game (decided)
A common should never become dead weight once rares show up. Ways a lower tier stays worth it:
- **Shorter cooldown.** Fast, cheap Skills fire more often, which matters for anything that triggers
  "when you play a Skill" (`on_skill_played` modules, armor perks, legendaries).
- **A different feel.** A common is simple and quick to fire; higher tiers are stronger but often slower.
- **A different job.** A common can set up something a rare pays off.

Example: a player may pick **Stage Break I** (short cooldown) over **Stage Break III** because
their module heals them every time they play a Skill.

## Higher rarity = clearly stronger (decided, updated)
Rarer Skills are harder to get and **should feel more powerful**. Players should never skip a rare
Skill because of its drawback. Drawbacks are **optional and light**: some Skills have one for
flavor or interesting decisions, but most variants are simply better (more damage, bigger area,
longer effect, or a slightly shorter cooldown). A variant's cooldown stays the same as its base
or goes up by at most 1 second when its effect is clearly bigger.
Commons stay viable through short cooldowns, simplicity and synergies, not by matching rares in power.
Light drawback ideas (use sparingly):
- Longer cooldown, or it puts another Skill slot on cooldown too
- Costs Eli HP, or applies a status to Eli (Slow, Bleed, Radiation...)
- Limited **charges** per fight (like a potion)
- Discards or locks another Skill in hand
- Only works in a condition (low HP, standing on neutral ground, enemy statused...)
- Helps the enemy a little (heals it, cleanses it, gives back a stolen column early)

## Reference games
| Game | What to borrow |
|---|---|
| Mega Man Battle Network | Chip shapes on the grid, Area Steal, panel breaking, simple readable attacks |
| Slay the Spire | Attack / skill / power roles, setup and payoff, card-economy effects |
| One Step From Eden | Spells on a grid in real time |
| **The Bazaar: Dooley** (tech) | A central "core" item that other items upgrade; Friends that grow stronger the more you have; speeding up neighbouring items; positioning matters |
| **The Bazaar: Stelle** (tech) | Machines and vehicles; mechanics that repair or upgrade other items; a "flying" state that changes how items behave |
| **The Bazaar: Mak** (magic) | Alchemy: potions with limited uses, poison, regeneration, transforming items |

Tech Skills lean Dooley/Stelle; magic Skills lean Mak. Human Skills stay straightforward.

### Bazaar ideas (Mitch's calls)
**Approved:** charges, drones, overdrive (halves Skill cooldowns for a while). **Rejected:** hand-slot adjacency.
Blocks for the approved ones are in `effect-system.md`.
- **Hand-slot adjacency:** a Skill affects the Skill in the slot next to it (e.g. "when played,
  the Skill to its right recharges 2s faster"). Translates Dooley's positioning into Eli's 3-slot hand.
- **Charges:** a Skill can be played N times before its cooldown starts (Mak's potions).
- **Drones:** summoned helpers (Dooley's Friends). Extra drones do **not** make the others stronger (decided). Gear can boost drones instead; see the drone theme below.
- **Overdrive state:** a temporary mode that changes what Eli's other Skills do (Stelle's flying).

## Planned theme: drones (Mitch, decided to explore later)
Design a set of weapons, armor, modules and skills built around drones. Drones never boost each
other on their own; boosts come from gear. Mitch's example: an **amulet** that makes drones
stronger the more are on the board. Amulets are now an armor slot (decided), so drone-boosting amulets fit naturally.
