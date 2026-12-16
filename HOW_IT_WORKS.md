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
| `scripts/grid.gd` | Board numbers (8x4, who may stand where) and helpers to turn a panel into a screen position. |
| `scripts/fighter.gd` | Shared code for anything with HP standing on a panel: moving, taking damage, shields, and all status effects. |
| `scripts/player.gd` | Eli: one panel per press, his loadout, and the buttons for weapons and Skills. |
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
- Everything is drawn with rectangles until there's art.

## Loadout systems
- **Fire Module:** every hit Eli lands (weapons, Skills) sets the target burning: 2 damage every 0.5s for 3s. A new hit resets the timer; burns don't stack.
- **Armor:** Visor Helmet (+10 HP, ranged charge 25% faster), Ground Greaves (+10 HP, 30% less damage from waves and shots along the floor), Carbon Amulet (+5 HP, melee swings 20% faster; it was Carbon Gauntlets before the slot became Amulets).
- **Area Steal Skill:** if the enemy can use the neutral columns, they become Eli's and the enemy is shut out (deny). Otherwise the enemy's front column becomes neutral ground (claim). Either lasts 12s; a bar under the board shows the time left. Anyone standing where they're no longer allowed gets pushed to the nearest legal panel.
