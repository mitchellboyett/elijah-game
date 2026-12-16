# Collection, colors and progression

Decisions from Mitch are marked **(decided)**. Everything else is a proposal.

## Starting gear (decided)
- Eli starts with two **starter weapons**: the **Buster** (ranged) and the **Longsword**
  (melee: slow, 10 damage, hits 2 panels ahead).
- Unlocked weapons replace them. Starters have no color and work with any loadout.
  They don't count toward the 180 weapons.

## Getting new gear (decided)
1. **After each fight:** a low, fixed chance to unlock a piece of gear or a Skill. The chance
   grows with the round number and the difficulty.
2. **Mystery crystals:** sometimes a crystal spawns on the board during a fight. It breaks after
   **3 hits in total**, from Eli or enemies (Berserk enemies can hit it too). Lingering damage
   counts: each tick of poison, lava, burn and similar terrain or effects is a hit. No enemy
   targets crystals on purpose (decided). If it survives
   until Eli wins, he gets its gear or Skill.
3. **Currency:** can drop after fights, and is always awarded for beating mini bosses and
   final bosses.

## Stages (decided)
Runs are 10 / 15 / 20 rounds (Easy / Normal / Hard). Each round's board is drawn at random from
one shared pool, with no repeats inside a run, so the pool needs at least 20 boards.

## Skill deck (decided)
- 20 Skills per deck, built on the customization screen.
- At most 2 copies of the same Skill.

## Colors (decided)
- Every weapon, armor piece, module and Skill has one of **10 border colors**.
- Armor, modules and weapons are labeled and themed **tech** or **magic**.
  **Human** weapons have no color, so they work with any loadout, but they're generally weaker.
- On the customization screen the player picks **2 colors: one for tech items, one for magic items**.
  - Tech gear must match the tech color; magic gear must match the magic color.
  - Skills aren't tech or magic. The deck can use Skills of either chosen color.
- **Duplicates (decided):** getting a 2nd copy of an item, or a 3rd copy of a Skill, in a color
  you already own lets you change its color for currency:

| Rarity | Recolor cost | Gold recolor cost (+50%) |
|---|---|---|
| Common | 100 | 150 |
| Uncommon | 250 | 375 |
| Rare | 500 | 750 |
| Legendary | 1000 | 1500 |

### The 10 colors (decided)
Red, orange, gold, green, teal, blue, violet, pink, white, black.

**Gold is special:** gold items and Skills drop a bit less often, cost 50% more to recolor into,
and have a faint shimmer on the item card.

**Scale:** each item can exist in 10 colors, so there are about 5,350 gear variants
(535 items x 10), plus 2,000-2,500 Skill variants.

### Color symbols (draft, waiting for Mitch's review)
Every color has a symbol on the border, so colorblind players (about 1 in 12 men) can tell colors
apart. Each symbol is centered in its tile. Colors aren't elements or themes, so the symbols only hint at each color's common
associations instead of showing a literal thing (no flame for red, no leaf for green).
**No symbol uses a diamond shape**, so none can be mistaken for a rarity pip.

| Color | Symbol | Shape | Association it hints at |
|---|---|---|---|
| Red | Surge | Two rising chevrons | Drive, vigor, courage |
| Orange | Unwind | An open, evenly spaced spiral | Creativity, spontaneity |
| Gold | Crown | A simple three-point crown (deliberately more literal) | Value, prestige |
| Green | Branch | A fork that keeps branching | Growth, renewal |
| Teal | Level | A bubble resting on a line | Balance, clarity |
| Blue | Harbor | Nested arches | Protection, loyalty, distance |
| Violet | Eclipse | A disc partly hidden | The unseen, mystery |
| Pink | Bond | Two overlapping rings | Warmth, kindness, connection |
| White | Blank | A square frame broken at the middle of all 4 sides (4 matching corners) | Truth, silence, empty space |
| Black | Weight | A solid downward wedge | Gravity, finality, power |

### Open questions
- Can the tech and magic color be the same?
- Do starter weapons ever get colors?

## Skill rarity and variants (decided)
- Skills have rarity too: common, uncommon, rare, legendary (shown with the same rarity pips).
- A common Skill can have stronger **variants** at higher rarities, named with Roman numerals:
  e.g. **Stage Break** (common: breaks 3 panels straight ahead for 20s), **Stage Break II**
  (uncommon: a 2x3 area ahead), **Stage Break III** (rare: a 3x3 area ahead).
- Variants keep the same idea with a bigger effect and a slightly longer cooldown
  (usually +1 to 2 seconds).
- Not every Skill has variants; some uncommon/rare/legendary Skills stand alone.
- 330 Skills: 150 common, 80 uncommon, 60 rare, 40 legendary. Design rules: `card-design.md`.

## Showing rarity
**Decided: rarity pips**, 1 to 4 small diamonds on the item's name plate
(common 1, uncommon 2, rare 3, legendary 4).

The other options below are parked for later polish.

| # | Idea | How it looks | Notes |
|---|---|---|---|
| A | **Frame shape** | Common: plain frame. Uncommon: notched corners. Rare: double frame. Legendary: ornate frame that breaks the edge | Readable at a glance at any size, and works with every border color |
| B | **Rarity pips** | 1 to 4 small diamonds on the name plate | Colorblind-safe, and easy to sort and filter by |
| C | **Surface finish** | Matte, then brushed metal, then polished, then holographic foil | Feels premium; needs art and shader work |
| D | **Motion** | Rare: a light sweep now and then. Legendary: drifting particles | Best for legendaries only, so they stay special |
| E | **Reveal sound** | A drop sting that grows by rarity; legendary gets its own fanfare | Cheap to build and very satisfying, and a natural fit for your Ableton/Serum work |
| F | **Name plate** | Legendary names on a banner, with their own title (e.g. "the Unbroken") | Adds flavor without adding clutter |

## Collection screen (decided)
- Every collectible (Skill, weapon, armor piece, module) is a **Card** with a unique ID.
- **Display IDs** (Claude's pick for the format): a prefix for the sheet plus 4 digits,
  `SK-0006` (Skills, `skills.csv`), `WP-0001` (weapons, `weapons.csv`), `AR-0001` (armor,
  `armor.csv`), `MD-0001` (modules, `modules.csv`). The number is the row's position in its
  sheet, counting **every** row with an id whatever its status, so a card keeps its number when it
  gets approved. Starters count too (the Buster is `WP-0001`, the Longsword `WP-0002`).
  **Add new rows at the end of a sheet**: inserting or deleting a row renumbers every row after it.
  (If that becomes a problem, a fixed `number` column in each sheet would lock them.)
  Code: `scripts/ui/card_db.gd`.
- A Card does **not** appear in the Collection until it has been collected once. Undiscovered
  cards are hidden, not shown as silhouettes.
- Each entry shows the card, its name and ID, and **all 10 color symbols**. Colors the player
  doesn't own are greyed out.
- Owning a card in **all 10 colors** turns that entry's frame **gold**.
- Colorless cards (human weapons, starters) show "Colorless" instead of the symbols. Proposed:
  they count as complete once owned.
- **Recoloring** spare copies happens in the Collection (decided), at the costs above.

## Colors on equipped gear (decided)
Card colors only **accent** an equipped armor piece or weapon: the item keeps its own design and
only its accent pixels take the color. **Gold** is the exception and recolors the whole item (with
its shimmer). Previews and icons show the item uncolored. Art spec: `design/art-pipeline.md`.

## Full card view (design: "Card full view" artboard on the ELI menus canvas)
Opens from Collection, Deck edit, and the "New card!" pop-up after a round. Card anatomy, top to
bottom: card-color border + color symbol, name, rarity pips, cooldown badge; art window; type bar
(card type, tech/magic/human family, tier); stat boxes (damage, the Skill's special stat, a mini
8x4 board showing the hit area); rules text; flavor text; footer with the Card ID and color.
Beside it: colors owned with copies, stronger versions found, decks it's in, Add to deck,
Recolor a spare, Close.
