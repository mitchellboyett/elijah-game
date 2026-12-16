# Sprite rules (the sprite reviewer's checklist)

The `sprite-reviewer` agent checks every new sheet against this list. **Mitch adds rules here**
whenever he spots a problem worth catching every time ("the visor sits on the eyes"). Each rule
says how to check it. Numbers come from `design/art-pipeline.md`.

`tools/check_sprites.py` checks the rules marked **[auto]** exactly; the agent judges the others
by looking at the 4x contact sheets it writes to `tools/review_out/`.

## Format [auto]
- Sheet is 384x800: 6 columns x 10 rows of 64x80 frames, rows in the animation order.
- Pixels are fully on or fully off (no half-transparent edges).
- Frames past an animation's frame count are empty; the body is drawn in every frame it should
  be (teleport rows may fade out).
- Palette stays small (48 colours or fewer per sheet). Many more usually means blur or AI noise.

## Feet and placement
- [auto] Soles rest on the feet line (lowest body pixel on row 71) in grounded animations.
  Hops and falls (step, hurt, defeat, teleports) may leave it on purpose.
- [auto] Idle and charge don't drift sideways more than 4 px.
- Eli is centred on x = 32 and is about 38x65 px, the same size in every frame (no shrinking or
  growing head, arms the same length).
- Battle sprites face **right**, toward the enemy side. Only the loadout preview faces the camera.

## Eli's look (decided)
- **No tech or magic emblems on his chest.**
- **Arms bare** (no gauntlets); his mechanical arm is the arm that fires the Buster.
- The amulet sits on his chest, centred between the collarbones.
- Hair, face and clothing colours match the reference (`art/eli/reference/`).

## Gear layers
- [auto] Gear sits on the body: no more than 3 px past the body's outline in the same frame
  (weapons are exempt).
- **Helmet visor is level with the eyes**: the visor's band covers the row of the pupils (±1 px)
  in every frame, and moves with the head when the head bobs.
- Helmets don't cover the face's outline at the jaw; breastplates stop at the waist; greaves
  cover the shins only; boots cover the feet only.
- A gear layer moves with the body: same bob, same lean, in every frame (compare frame to frame
  in the contact sheet, where the body shows faintly underneath).

## Colour accents
- [auto] Accent areas use exactly the three key colours (#FF00FF light, #C800C8 mid, #8C008C
  dark), and never on the body sheet.
- [auto] Every gear item has some accent pixels, or it can't show its card colour.
- Accents are details (trim, gems, lights, stripes), not the whole item: roughly 5-25% of the
  item's pixels. Gold recolours the whole item in-game, so nothing is needed for gold.

## Readability
- The key pose of a quick action (shoot, swing) reads at 1x within 1-2 frames.
- Dark outline around the silhouette so Eli reads against every board colour (blue, yellow and
  pink panels).
- Light comes from the top-left in every sheet.
