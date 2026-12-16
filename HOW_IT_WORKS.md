# Combat prototype: how it works

Press **F5** in Godot (or the ▶ Play button) to run it.

## Controls
| Action | Keyboard | Controller |
|---|---|---|
| Move one panel | Arrows or WASD | D-pad |
| Ranged weapon (tap) / charged shot (hold, release) | Z or J | A |
| Melee weapon | X or K | B |
| Play the Skill in slot 1 / 2 / 3 | 1 2 3 (or U I O) | X / Y / RB |
| Restart | R | Start |
| *Debug:* next tech colour / next magic colour | F1 / F2 | |
| *Debug:* make all coloured gear gold (on/off) | F3 | |
| *Debug:* play Eli's next animation | F4 | |

The F1-F4 keys are only for testing the sprite colours and animations. Turn them off with
`DEBUG_ART_KEYS` at the top of `scripts/player.gd`.

## The big idea: content is data
**Skills** (the moves Eli plays from his hand of 3) and weapons are no longer written in code. They're
rows in the spreadsheets in `design/content/`.

> **A word about names.** "Card" is the umbrella word for *every* collectible: Skills, weapons,
> armor and modules are all Cards. So the code says "Skill" whenever it means the battle ones.
> The Skill files used to be called `cards.csv` / `cards.gd`; they were renamed to `skills.csv` /
> `skills.gd`, and names inside the code followed (for example `take_card` became `take_skill`,
> `run_card` became `run_skill`, and the effect blocks `copy_last_card` / `card_refill_rate`
> became `copy_last_skill` / `skill_refill_rate`) so the two ideas don't get mixed up.

When the game starts it:

1. **Loads** `skills.csv` and `weapons.csv` (`scripts/content.gd`). Only rows whose `status` is
   `approved` or `implemented` are loaded; `idea` rows are ignored.
2. **Parses** each row's `effects` text into a list of steps (`scripts/effect_parser.gd`).
   `lob(3 ahead) + delay(0.35) + damage(40)` becomes three steps: lob, delay, damage.
3. **Checks** every step against the building blocks that are built so far
   (`scripts/effect_runner.gd`). If a row uses a block that isn't built yet, it still loads but is
   marked *unsupported*, a warning appears in Godot's **Output** / **Debugger** panel saying which
   block it's waiting for, and it's left out of the deck.
4. **Runs** the steps when Eli attacks or plays a Skill (`scripts/effect_runner.gd`).

So a new Skill that only uses built blocks is just a new row: no code. The list of what's built
and what each unsupported Skill is waiting for is in `design/pipeline-status.md`.

### How the effects text is read
- `a + b + c`: steps, run left to right.
- **Shape** steps pick panels: `hitscan_row`, `tiles_ahead(3)`, `shape(cross, centered on nearest enemy)`,
  `lob(3 ahead)`, `column(3 ahead)`, `row_pierce`, `area(1, landing)`, `enemy_side_random(2)`,
  `self`, `all_enemies`. Two shapes in a row add together.
- **Payload** steps then hit whoever stands there: `damage(40)`, `heal(10)`, `shield(30, 8s)`,
  `status:root(1s)`, `knockback(1, 10)`, `pull(2)`...
- `delay(0.5)` makes the panels blink, then the rest of the steps happen.
- `projectile(fast, 0)` fires a shot; the steps after it happen to whoever the shot touches.
- `wrapper: a + b`: a block followed by `:` wraps everything after it, e.g.
  `chance(20%): status:burn(2 / 0.5s / 2s)` or `repeat(5 x 0.08s): hitscan_row + damage(8)`.
- `a; b`: separate parts that both start when the Skill is played (`; then` is fine too).
  Weapons use `; charged(1s): ...` for what a held-then-released shot does.
- No shape at all (`heal(40)`) means "Eli himself". Damage never hits Eli that way.

## The files
| File | What it does |
|---|---|
| `scenes/main.tscn` | The scene Godot opens. It holds one node that runs `battle.gd`. |
| `scripts/battle.gd` | The referee: draws the board and HUD, spawns Eli and the enemy, runs the Skill hand, and owns the board (column/panel ownership, cracked and broken panels, terrain). |
| `scripts/content.gd` | Reads the CSV sheets in `design/content/` and prepares Skills and weapons. |
| `scripts/effect_parser.gd` | Turns `effects` text into steps. Knows the grammar, not what blocks mean. |
| `scripts/effect_runner.gd` | Runs the steps: every building block lives here, once. Also checks which blocks are built. |
| `scripts/grid.gd` | Board numbers (8x4, who may stand where), helpers to turn a panel into a screen position, and **every screen layout number** (panel size, HUD positions, font sizes). |
| `scripts/fighter.gd` | Shared code for anything with HP standing on a panel: moving, taking damage, shields, and all status effects. |
| `scripts/player.gd` | Eli: one panel per press, his loadout and run colours, the buttons for weapons and Skills, and which sprite animation plays when. |
| `scripts/eli_sprite.gd` | Draws Eli as stacked sprite-sheet layers (body + gear) and plays their animations. Holds the animation table and the layer order. |
| `scripts/card_colors.gd` | The 10 card colours and the light/mid/dark shades used for gear accents. |
| `art/shaders/accent.gdshader` | The shader that paints a card colour onto a gear layer's accent pixels (or turns the whole item gold). |
| `art/eli/` | Eli's sprite sheets: `body/body.png`, then one folder per gear layer (`helmet/visor_helmet.png`...). `reference/` holds the 1x prototype drawing. |
| `tools/make_placeholder_sheets.py` | Python + Pillow script that draws the placeholder sheets in `art/eli/`. Not part of the game. |
| `scripts/enemy.gd` | "Clunk", the test enemy: random hops on its own side, then a slow 2-row sweep every 3 moves. |
| `scripts/shot.gd` | A projectile that travels down one or more rows. |
| `scripts/skills.gd` | Skill helpers (the `Skills` class) and the **test deck** setting. |
| `scripts/weapons.gd` | Weapon helpers and the starter weapon ids. |
| `scripts/modules.gd` | Modules, e.g. the Fire Module that makes every attack burn (not moved to the CSV yet). |
| `scripts/armor.gd` | Armor pieces: bonus HP plus one perk each (not moved to the CSV yet). |
| `design/content/*.csv.import` | Tells Godot to keep the CSV files as plain files (see below). |
| `design/content/scenes.csv` | Enemy placements ("scenes") for every regular round: 10 per round per difficulty. Not read by the game yet. See "Scenes" below. |
| `tools/generate_scenes.py` | Python script that builds `scenes.csv` and checks it against the rules. Not part of the game (`tools/.gdignore` tells Godot to skip the folder). |

## Easy things to tweak
- **Any Skill or weapon number** (damage, cooldown, range, status length): edit its row in
  `design/content/skills.csv` or `weapons.csv`, save, press F5. No code.
- **Which Skills are in the test deck:** `TEST_DECK` at the top of `scripts/skills.gd`. Empty = one copy of
  every supported Skill (so you can try them all). Or list ids, e.g. `["hook_chain", "hook_chain", "redline"]`.
- **Eli's weapons, module, armor:** the `# ---- Loadout ----` lines at the top of `scripts/player.gd`.
  Weapon ids are the `id` column of `weapons.csv` (ranged ids go in `ranged_weapon`, melee in `melee_weapon`).
  Equipping tech gear changes Arc Conduit; magic gear changes Leyline Tap.
- **Panel numbers:** constants at the top of `scripts/battle.gd`: how long broken panels stay broken
  (`CRACK_BREAK_TIME`, `DEFAULT_BREAK_TIME`), poison/lava/charged ground strength, Overdrive's cooldown cut.
- **Charged-ground weapon speed:** `CHARGED_RANGED_RATE`, `CHARGED_MELEE_RATE` in `scripts/player.gd`.
- **Freeze shatter**: any melee weapon hit breaks the ice (the `"melee"` hit kind, see `take_damage` in `scripts/fighter.gd`).
- **Sleep cap** (longest Sleep can last): `SLEEP_MAX_TIME` in `scripts/fighter.gd`.
- **Projectile speeds** (`slow`, `medium`, `fast`): `PROJECTILE_SPEEDS` in `scripts/effect_runner.gd`.
- **Burn damage / tick / duration from the Fire Module:** `scripts/modules.gd`
- **Armor bonuses:** `scripts/armor.gd`
- **Clunk's HP, move speed, sweep damage and speed:** constants at the top of `scripts/enemy.gd`
- **Board colours:** `ZONE_COLORS` and `TERRAIN_COLORS` in `scripts/battle.gd`
- **Screen layout** (panel size, where the board sits, HUD and Skill-box positions, font sizes):
  the "screen layout" constants in `scripts/grid.gd`. Panels are `TILE` = 56x32 and the board's
  top-left corner is `ORIGIN` = (96, 124). Keep every number whole (no halves) so pixels stay crisp.
- **Eli's run colours:** `tech_color` and `magic_color` in the loadout lines of `scripts/player.gd`
  (any of `red orange gold green teal blue violet pink white black`).
- **Animation speeds:** the `fps` of each row in `ANIMATIONS` at the top of `scripts/eli_sprite.gd`.
- **Sprite layer order** (what's drawn on top of what): `LAYERS` in `scripts/eli_sprite.gd`, back to front.
- **How light/dark the accent shades are:** `SHADE_AMOUNT` in `scripts/card_colors.gd` (0.35 = 35%).
- **Gold shimmer** strength, speed and width: the `shimmer_*` uniforms in `art/shaders/accent.gdshader`.

## Reading the screen
- Small labels under a fighter are its statuses (placeholders for icons): `ROOT`, `STUN`, `SLOW`,
  `BRN` (burn), `PSN` (poison), `ZZZ` (sleep), `ICE` (freeze), `MARK`, `ABRK` (armor break)...
- A blue box around a fighter is a shield. Eli's shield also shows next to his HP.
- Dark holes are broken panels; lines on a panel mean it's cracked (it breaks when someone steps off).
  Tinted panels are terrain: green poison, orange lava, pale blue ice, yellow charged.
- A small blue bar on a panel = it's claimed (neutral) for that long. Bars under the board = stolen columns.

## Making sure the CSV files are in the game (and in exports)
Godot normally treats `.csv` files as *translation* tables and tries to convert them. The
`design/content/*.csv.import` files tell it to **keep them as plain files** instead, so the game can
read them with `FileAccess` and they're copied into exported builds as they are.
- If Godot ever shows translation import errors for these files: click the CSV in the FileSystem
  dock, open the **Import** tab, set **Import As** to **Keep File (exported as is)**, and click **Reimport**.
- When you add a new sheet, give it the same kind of `.csv.import` file (or use the Import tab as above).
- Belt and braces for exports: in **Project > Export > Resources**, you can also add
  `design/content/*.csv` to **Filters to export non-resource files/folders**.

## Scenes: who stands where in each round
A **scene** is a preset enemy placement for one regular round, e.g. `clunk_rivet@6,1; amal_bilehopper@5,3`
means a Rivet Turret on column 6, row 1 and a Bilehopper on column 5, row 3 (columns 0-7 left to right,
rows 0-3 top to bottom). Each regular round has 10 scenes per difficulty (380 in total); boss rounds have none.
They live in `design/content/scenes.csv` (status `idea` until Mitch approves them).

`tools/generate_scenes.py` builds that file and checks it. It needs Python 3 (nothing to install):
- `python tools/generate_scenes.py --check`: checks the current `scenes.csv` against every rule (2-4 enemies,
  max 2 types in a 4-enemy scene, 2-enemy scenes only early or with two 150+ HP enemies, each enemy only in
  the rounds and columns `enemies.csv` allows, no duplicates) and prints counts and enemy usage. Run this
  after editing `scenes.csv` by hand.
- `python tools/generate_scenes.py`: rebuilds `scenes.csv` from scratch (same result every time).
  **This overwrites hand edits.** To keep a hand-made scene, add it to `CURATED_SCENES` in the script.
- The script reads each enemy's rounds and HP from `enemies.csv`, but the columns an enemy may start in
  are typed into `START_COLUMNS` at the top of the script: update both if an enemy's columns change.

## Placeholder decisions (change any time)
- Skills are real-time: after you play one, its slot refills once that Skill's cooldown runs out.
- Both weapons share one attack timer, so only one can attack at a time.
- Skill colours come from the Skill's family (magic, tech, human, neutral) until Skills get a colour column.
- Several numbers the design docs don't pin down yet are placeholders (see `design/pipeline-status.md`).
- Eli uses placeholder sprite sheets (see "Eli's sprites" below); enemies and the board are still
  drawn with rectangles until there's art.

## Loadout systems
- **Fire Module:** every hit Eli lands (weapons, Skills) sets the target burning: 2 damage every 0.5s for 3s. A new hit resets the timer; burns don't stack.
- **Armor:** Visor Helmet (+10 HP, ranged charge 25% faster), Ground Greaves (+10 HP, 30% less damage from waves and shots along the floor), Carbon Amulet (+5 HP, melee swings 20% faster; it was Carbon Gauntlets before the slot became Amulets).
- **Area Steal Skill:** if the enemy can use the neutral columns, they become Eli's and the enemy is shut out (deny). Otherwise the enemy's front column becomes neutral ground (claim). Either lasts 12s; a bar under the board shows the time left. Anyone standing where they're no longer allowed gets pushed to the nearest legal panel.

## Screen size and pixel-perfect scaling
The game is drawn on a small 640x360 "canvas" and then blown up to fill the window, so pixel art
stays sharp. These are the settings in `project.godot` (**Project > Project Settings > Display >
Window** in Godot; turn on **Advanced Settings** to see them all), and why:

| Setting | Value | Why |
|---|---|---|
| Viewport Width / Height | 640 x 360 | The game's real resolution. Every position in the code is in these pixels. 640x360 fits a 16:9 screen exactly 3 times at 1920x1080 (2x at 1280x720, 4x at 2560x1440, 6x at 4K). |
| Window Width / Height Override | 1920 x 1080 | How big the window opens on your PC. Only the window size: the game still draws at 640x360. |
| Stretch Mode | `viewport` | Draw everything at 640x360 first, then scale that picture up. (The old `canvas_items` mode re-drew shapes at the big size, which looks smooth instead of pixelated.) |
| Stretch Aspect | `keep` | Never squash or stretch the picture; if the window is a different shape, black bars fill the gap. |
| Stretch Scale Mode | `integer` | Only scale by whole numbers (2x, 3x, 4x...). At 2.5x some pixels would be 2 screen pixels wide and some 3, which looks uneven. If the window is a bit too small for 3x, it uses 2x with black borders. |
| Default Texture Filter (Rendering > Textures > Canvas Textures) | `Nearest` | When an image is scaled, copy the nearest pixel instead of blending neighbours, so sprites stay crisp instead of blurry. |

Note: with **integer** scaling, a 1920x1080 window that doesn't quite fit on a 1080p monitor
(title bar, taskbar) drops to 2x with black borders. Fullscreen (Project Settings > Display >
Window > Mode) always gets the full 3x on a 1080p screen.

## Eli's sprites: layered sprite sheets ("paper doll")
Eli's look changes with his gear, so he isn't one picture: he's a **stack of layers**, all showing
the same animation frame at the same moment. Back to front:

`body`, `boots`, `greaves`, `breastplate`, `amulet`, `helmet`, `weapon_melee`, `weapon_ranged`

(`LAYERS` in `scripts/eli_sprite.gd`; reorder that list to change what's drawn on top.)
Enemies still use their rectangle drawings.

### What a sprite sheet is
A **sprite sheet** is one PNG that holds every frame of every animation, laid out in a grid. Ours:
- Every frame is **64x80** pixels. Eli's feet stand on a line **8 px above the bottom** of the
  frame (y = 72), centred left-to-right. His body is about 38x65.
- **One row per animation**, frames left to right. The sheet is 6 frames wide (384 px) and 10 rows
  tall (800 px); shorter animations leave the rest of their row empty.
- Rows, in order (frames, speed): idle (4, loops), step (4), shoot (3), charge (4, loops),
  swing (6), cast (4), hurt (2), defeat (5, stays on the last frame), teleport_in (6),
  teleport_out (6, stays on the last frame). The exact speeds are in `ANIMATIONS` in
  `scripts/eli_sprite.gd`.
- **Every layer uses the same grid**, so frame 2 of "shoot" is in the same spot in the helmet
  sheet as in the body sheet. That's what keeps the gear on Eli when he moves.

### Where the files go
- `art/eli/body/body.png`: Eli himself.
- `art/eli/<layer>/<item id>.png`: one sheet per item, named after its `id` in `armor.csv` or
  `weapons.csv`. Examples: `art/eli/helmet/visor_helmet.png`, `art/eli/greaves/ground_greaves.png`,
  `art/eli/amulet/carbon_amulet.png`, `art/eli/weapon_ranged/buster.png`,
  `art/eli/weapon_melee/longsword.png`.
- A missing sheet just hides that layer, with one warning in the Output panel. If `body.png` is
  missing, Eli goes back to the old rectangle drawing.

### When each animation plays (`scripts/player.gd`)
idle by default; **charge** (looping) while the ranged button is held; **step** when he moves;
**shoot** on a ranged attack; **swing** on a melee attack; **cast** when he plays a Skill;
**hurt** when he's hit; **defeat** when his HP hits 0; **teleport_in** when the battle starts;
**teleport_out** after a win. One-shot animations go back to idle (or charge) when they finish.
Press **F4** to play every animation in turn (forced, so you can also preview defeat and
teleport_out; press F4 again to move on).

### Card colours on gear: accent pixels only (Mitch's rule)
A card's colour never repaints a whole item: it only recolours the item's **accent pixels**, so the
item keeps its own design with a trace of the colour. **Gold** is the exception: a gold item turns
completely gold, and shimmers.

How it works: the artist paints accent areas with three reserved **key colours**, which must never
be used for anything else:

| Key colour | Hex | Becomes |
|---|---|---|
| light accent | `#FF00FF` | a lighter shade of the card colour |
| mid accent | `#C800C8` | the card colour |
| dark accent | `#8C008C` | a darker shade of the card colour |

The shader `art/shaders/accent.gdshader` finds exactly those colours and swaps in the card colour's
shades (worked out in `scripts/card_colors.gd`). In gold mode it recolours every pixel by its
brightness along a gold gradient (`#5a3d08` dark, `#d4a62a` mid, `#ffe9a0` light) and sweeps a
bright stripe across it.

Which colour an item gets: **tech** gear shows the run's tech colour, **magic** gear the magic
colour (armor's `affinity` column; weapons by `family`). Human weapons and the starter Buster and
Longsword have no colour: their accent pixels become a neutral grey, so magenta never shows.

Only the gear Eli wears in battle gets accents. Item icons and previews in menus (when they exist)
are still uncoloured; whoever builds those screens can reuse the same shader on them.

### Swapping in real art (from Aseprite)
1. Draw on a 64x80 canvas, feet on y = 72, one Aseprite layer per gear piece, one **tag** per
   animation (named exactly like the rows above, in the same order).
2. Export with **File > Export Sprite Sheet**, one file per gear piece: Layout **By Rows** with
   **6 columns**, tags split onto their own rows, no padding or trimming. Save each as
   `art/eli/<layer>/<item id>.png`; it must come out 384x800. Full checklist:
   `design/art-pipeline.md`.
3. Open Godot: it imports the PNGs automatically. Press F5.

The current sheets are placeholders made by `tools/make_placeholder_sheets.py` (needs Python 3 and
Pillow: `pip install pillow`). Run `python tools/make_placeholder_sheets.py` to rebuild them;
**it overwrites the sheets it makes**, so don't run it once real art is in those files. The body
placeholder is Mitch's prototype drawing at true size (`art/eli/reference/eli_prototype_38x65.png`),
nudged a little per frame so each animation looks different.
