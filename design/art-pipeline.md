# Art pipeline: Eli's sprites (spec)

How to draw and export art for Eli so it drops straight into the game. The code side is explained
in `HOW_IT_WORKS.md` ("Eli's sprites"); this page is the artist's checklist.

## Screen
- The game draws at **640x360** and is scaled up by whole numbers: **3x on a 1920x1080 screen**
  (2x at 720p, 4x at 1440p, 6x at 4K). One art pixel = 3x3 screen pixels at 1080p.
- No filtering: pixels are copied, never blurred (Nearest). Don't anti-alias edges against
  transparency; hard edges stay sharp at every scale.
- Board panels are **56x32** px; Eli is about two panels tall, like Mega Man in Battle Network.

## Frames
- Every frame is **64x80** px.
- **Feet line: y = 72** (8 px above the bottom of the frame). Eli's soles rest on it in every
  frame, except when he jumps or falls on purpose. The game puts this line a little below the
  middle of the panel he stands on and draws his shadow there.
- Eli is centred left-to-right (x = 32 is his middle). His body is about **38x65** (the prototype
  sits at x 13-50, y 7-71). He faces **right**, toward the enemy side.
- The space above his head and around him is for weapons, swings and effects.
- Reference: `art/eli/reference/eli_prototype_38x65.png` (Mitch's prototype at true size).

## Animations (one row each, in this order)
| Row | Name | Frames | Plays | Loops? |
|---|---|---|---|---|
| 0 | `idle` | 4 | standing still | loops |
| 1 | `step` | 4 | after moving one panel (the move itself is instant) | once |
| 2 | `shoot` | 3 | ranged attack (tap or charged) | once |
| 3 | `charge` | 4 | while holding the ranged button | loops |
| 4 | `swing` | 6 | melee attack | once |
| 5 | `cast` | 4 | playing a Skill | once |
| 6 | `hurt` | 2 | taking a hit | once |
| 7 | `defeat` | 5 | HP reaches 0 | once, then holds the last frame |
| 8 | `teleport_in` | 6 | arriving on the board | once |
| 9 | `teleport_out` | 6 | leaving after a win | once, then holds the last frame |

- "Once" animations go back to idle (or charge) when they end, so their last frame should lead
  back into idle.
- Frame speeds (fps) are set in code, so you can draw first and tune later: `ANIMATIONS` in
  `scripts/eli_sprite.gd`. Current speeds: idle 6, step 20, shoot 15, charge 12, swing 30,
  cast 16, hurt 8, defeat 8, teleport in/out 15.
- Actions are fast (a swing is about 0.2 s), so keep the key pose readable in 1-2 frames.

## Sheet layout
- **6 columns x 10 rows = 384x800 px** for every sheet. Row = animation (order above), frames
  left to right from column 0. Shorter animations leave the rest of their row transparent.
- Every layer's sheet uses the same grid, so the same cell is the same moment in every file.
- The game warns in the Output panel if a sheet isn't 384x800.

## Layers ("paper doll")
Eli is drawn as stacked layers, back to front:

1. `body`
2. `boots`
3. `greaves`
4. `breastplate`
5. `amulet`
6. `helmet`
7. `weapon_melee`
8. `weapon_ranged`

(No gauntlets: Eli's arms stay visible.) Each layer only contains its own item; anything an item
should hide on the body must be covered by the item's own pixels. If an item needs to go behind
the body somewhere (a cape, a sword on the back), tell Claude: it needs a layer-order change, not
a hack in the art.

## File names
- Body: `art/eli/body/body.png`
- Gear: `art/eli/<layer>/<item id>.png`, using the item's `id` from `design/content/armor.csv` or
  `weapons.csv`:
  - `art/eli/helmet/visor_helmet.png`
  - `art/eli/greaves/ground_greaves.png`
  - `art/eli/amulet/carbon_amulet.png`
  - `art/eli/weapon_ranged/buster.png`
  - `art/eli/weapon_melee/longsword.png`
- A missing file hides that layer (one warning); a missing body falls back to the old rectangle Eli.

## Card colours: accents only (gold is the exception)
Mitch's rule: a card colour **never** repaints a whole item. It only recolours the item's accent
pixels, so the item keeps its own look with a trace of the colour.

Paint accents with these three **reserved key colours**, exactly (no blending, no soft brushes,
no transparency on them):

| Key | Hex | Becomes in game |
|---|---|---|
| light accent | `#FF00FF` | light shade of the card colour |
| mid accent | `#C800C8` | the card colour |
| dark accent | `#8C008C` | dark shade of the card colour |

- Never use these three colours for anything else, on any layer (including the body).
- The shades are made in code (`scripts/card_colors.gd`: 35% toward white / black).
- Colourless items (human weapons, the starter Buster and Longsword) may also use key colours:
  they become a neutral grey.
- **Gold**: a gold item is recoloured **entirely**: every visible pixel is mapped by brightness onto
  a gold gradient (dark `#5a3d08`, mid `#d4a62a`, light `#ffe9a0`), key-colour accents become
  bright gold, and a light stripe sweeps across it (the shimmer). So gold items look best with a
  good spread of light and dark values in their normal art.
- The 10 card colours: red `#d33a3a`, orange `#f08a24`, gold `#d4a62a`, green `#3aa655`,
  teal `#179c94`, blue `#3370d6`, violet `#7a4fd1`, pink `#e36fa8`, white `#f4f4f4`,
  black `#202020`. Check that accents read on all of them (in game: F1/F2 cycle the colours, F3
  toggles gold).

## Aseprite setup and export
Setup (one `.aseprite` file for Eli plus his gear is easiest):
- Canvas **64x80**. A guide or reference layer at **y = 72** for the feet line (hide it when
  exporting).
- One Aseprite **layer per gear piece** (named like the item id), plus `body`.
- One **tag per animation**, named exactly like the rows above, **in that order** along the
  timeline: idle, step, shoot, charge, swing, cast, hurt, defeat, teleport_in, teleport_out.
- Set the colour mode to RGBA (not Indexed) so the key colours export exactly.

Export (**File > Export Sprite Sheet**), once per gear piece:
- **Layout:** Sheet type **By Rows**, Constraints **Fixed # of Columns = 6**.
- **Sprite:** Layers = just the one layer being exported (do one export per layer); Frames = all
  frames; **Split Tags** on, so each tag starts its own row. (With **Split Layers** on and all
  layers selected, Aseprite puts every layer in one big image instead; that's handy for checking,
  but the game wants one file per item.)
- **Borders:** Border padding 0, Spacing 0, Inner padding 0. **Trim** off, **Ignore Empty** off,
  **Merge Duplicates** off: empty and repeated frames must keep their place in the grid.
- **Output:** PNG, saved as `art/eli/<layer>/<item id>.png`. No JSON data needed.
- Check the result is **384x800**.

Menu names are from Aseprite 1.3; if yours differ, what matters is the result: 64x80 cells,
6 per row, one row per animation in the order above, one PNG per item.

Godot imports new PNGs automatically when you switch to the editor. The project default filter is
already Nearest, so no import settings are needed.

## Placeholders
Until real art exists, `tools/make_placeholder_sheets.py` draws the sheets (body = the prototype
nudged per frame; gear = simple shapes with key-colour accents). It overwrites the files it makes:
don't run it after real art is in place.

## PixelLab drafts (first test)
`art/eli/drafts/` holds two 4-frame drafts made in PixelLab from Mitch's prototype sprite:
- `pixellab_idle_draft_4f.png`: usable as a starting point (breathing, a blink, hand glow pulse).
- `pixellab_shoot_draft_4f.png`: not usable. The prototype faces the camera, so the AI fired from
  the wrong hand. **Lesson:** battle sprites should face right (a 3/4 or side view toward the
  enemy side), like Battle Network, so arm-cannon and sword poses read clearly. A front-facing
  pose still suits the loadout preview.

## Eli's design notes (decided)
- **No tech or magic emblems on Eli's chest** in any future art or animation (Mitch: too busy next
  to the amulet). The prototype sprite and the placeholder body sheet still show them; new art
  drops them.
- Arms stay bare (no gauntlets); the amulet sits on the chest.
