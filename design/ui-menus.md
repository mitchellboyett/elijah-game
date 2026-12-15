# Menus: main menu, loadout (teleporter), deck edit

Mockups (1920x1080): the "ELI menus" design canvas on claude.ai
(https://claude.ai/artifact/C1d2HboZeNHrTB7UbQ9g8C). Status: **draft for Mitch to review**.
Nothing here is built yet.

## Flow
Main menu → **Start run** → Loadout (teleporter) → **Edit deck** → Deck edit → back to Loadout
→ pick difficulty → **Teleport** → round 1.

## Main menu
- Title, Eli standing on a small teleporter pad, city skyline behind.
- Buttons: **Start run** (primary), Collection (gear, Skills, enemies seen), Records (runs and
  unlocks), Settings, Quit.
- Footer: credits, best run, decks open (x / 5).

## Loadout screen (decided: runs start here)
Eli stands on the teleporter in the middle. **Every equipped item changes his look**: helmet,
breastplate, greaves, boots, amulet, both weapons, and the two run colors (tech color tints tech
gear, magic color tints magic gear).

| Area | What it holds |
|---|---|
| Left column | The 5 armor slots (**helmet, breastplate, greaves, boots, amulet**; no gauntlets, decided) and the module slot. Each shows name, perk, rarity pips and its tech/magic color badge. Selecting a slot opens the list of unlocked pieces for it. |
| Centre | Eli on the teleporter, with HP and the tech/magic item counts above him. |
| Right column | Ranged and melee weapon; tech color and magic color pickers (with the color symbols); the selected Skill deck with **Edit deck**. |
| Bottom bar | Difficulty (Easy 10 rounds, heal 10%; Normal 15, heal 10%; Hard 20, no healing) and **Teleport**. |

Rules the screen enforces: armor, modules and tech/magic weapons must match the side's chosen
color; human weapons and starters fit anything; the deck must be complete (20) to teleport.

## Deck edit screen
- **5 saved deck slots** (decided). 2 are open from the start; one more unlocks for clearing a run
  on Easy, one for Normal, one for Hard. Locked slots show what unlocks them.
- Deck rules: 20 Skills, max 2 copies of a Skill, and only Skills of one of the run's two colors
  (the "Run colors" filter is on by default).
- Left: the Skills in the deck, sorted by cooldown, with − / + for copies.
- Right: the player's unlocked Skills with search and filters (run colors, all colors, tech, magic,
  human, rarity) and **+ Add** (shows 2 / 2 when maxed).
- Footer: which slot is being edited; **Use this deck** sets it as the run's deck and returns to the
  loadout.

## Open questions for Mitch
1. Are the deck slots player-built saves (as drawn) or fixed premade decks?
2. Should the loadout (gear and colors) also have saved presets, like decks?
3. If a saved deck has Skills that don't match the run's colors, should it be blocked, or should
   those Skills just be skipped?
4. Where do recoloring and other currency spending live: Collection, or a shop on the loadout screen?
