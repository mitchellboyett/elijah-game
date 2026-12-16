# Menus: main menu, loadout (teleporter), deck edit

Mockups (1920x1080): the "ELI menus" design canvas on claude.ai
(https://claude.ai/artifact/C1d2HboZeNHrTB7UbQ9g8C). Status: **first build in code, untested in
Godot** (see "Built so far" at the end). How to use the screens: `HOW_IT_WORKS.md`, "Menus and the
save file".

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

## Decided (Mitch)
1. Deck slots are **player-built saves**. Slot 1 starts as the premade Starter deck (the initial
   20 Skills) and stays editable.
2. **Saved loadouts:** gear and colors can be saved as presets too (drawn as named slots in the
   loadout header; how many is open, drawn with 3).
3. **Changing a run color unequips every card of the old color**, gear and Skills alike. Example:
   colors Orange + Gold, switch Orange to Blue: every Orange card comes off, and the player now
   picks from Blue, Gold and colorless cards.
4. Recoloring and other credit spending live in the **Collection**.

## Collection screen
Rules in `design/collection.md` ("Collection screen"). Layout: tabs All / Skills / Weapons /
Armor / Modules; a grid of found cards, each with its 10 color symbols (greyed when missing, gold
frame when all 10 are owned); a detail panel for the selected card with colors owned, copies per
color, and **Recolor a spare copy**.

## Settings screen
Tabs Controls / Audio / Video / Gameplay. Only **Controls** works for now: every battle action
(move x4, ranged, melee, Skill 1-3, pause, restart) with 2 keyboard keys and 1 controller button,
press-to-rebind, a warning when two actions share a key, **Reset to defaults**. Saved in
`user://settings.cfg`. The other tabs say "coming soon".

## Built so far (UI stream, untested in Godot)
All five screens are built in code (`scenes/ui/`, `scripts/ui/`), with save data in
`scripts/game_state.gd`. Choices made while building (Mitch can change any of them):
- **Deck colors:** decks store Skill ids only (per the architecture contract), so a deck Skill
  counts as whichever run color you own it in, and a deck may hold as many copies as you own in
  the two run colors (max 2).
- **Color change rule, applied literally:** all gear of the changed side comes off, even if you
  also own it in the new color (re-equip it from the picker). Deck Skills come off unless you own
  enough copies in the *other* run color.
- **Tech and magic color may be the same** (open question in collection.md; nothing blocks it).
- **Saved loadouts:** 3 slots; each opens a small menu (Load / Save current loadout here / Rename).
  Loading one whose cards were recolored since leaves those slots empty and says so.
- **Difficulty** buttons show rounds and healing; the last pick is remembered.
- **Records** is a "coming soon" button. The footer shows credits, decks open, difficulties cleared
  (no "best run" yet: nothing records it).
- Main menu: Esc / B jumps to Quit instead of quitting.
- Color symbols are drawn in code as 9x9 pixel pictures (`scripts/ui/color_symbol.gd`), not PNGs.
- Menus use Godot's built-in font with smoothing off until a pixel font is dropped in
  `art/ui/fonts/pixel_font.ttf`.
