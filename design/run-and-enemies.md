# The run and the enemies: how it works

A beginner-friendly guide to the roguelike run (`scripts/run_manager.gd`, `scripts/battle.gd`) and the
data-driven enemies (`scripts/enemy.gd`, `scripts/enemies/`). **Untested in Godot**: it was written in
the cloud workspace, where Godot can't run.

## 1. A run, start to finish
1. The Loadout screen (UI stream) calls `RunManager.start_run("easy")`. RunManager reads
   `GameState.loadout` and `GameState.get_active_deck()`, picks round 1's enemies and opens
   `scenes/battle.tscn`.
2. **Round start:** Eli teleports in and a banner shows `ROUND 1 / 10` (plus the scene's name, or
   `MINI BOSS: ...` / `FINAL BOSS: ...`). Nobody moves or attacks for `INTRO_TIME` (1.4s).
3. **The fight.** Eli's HP carries over from the last round. `Esc` / Start pauses (Resume / Quit run).
4. **Round won:** the moment the last enemy falls, RunManager gives the rewards (credits, maybe a
   card, a surviving mystery crystal's card) and heals Eli 10% of his max HP (Easy and Normal only).
   Eli teleports out, a `ROUND CLEAR` banner lists the rewards, then the battle scene **reloads**
   for the next round. Reloading the scene is the simplest way to get a clean board; RunManager is
   an autoload, so it survives and remembers the run.
5. **Run over** (last round won, Eli downed, or Quit run): a results panel shows cleared / downed /
   abandoned, rounds cleared, credits earned and cards found. Enter / A goes back to
   `scenes/ui/main_menu.tscn` (or, if that doesn't exist, starts a fresh test run).
   A cleared run calls `GameState.record_run_cleared(difficulty)`.

**Pressing F6 on `battle.tscn`** (run the current scene) starts a quick Easy run with a default
loadout (Visor Helmet, Ground Greaves, Carbon Amulet, Buster, Longsword, Fire Module, teal/violet)
and every built Skill as the deck. Every GameState call is guarded, so this works even with no save
file and no GameState at all. If the `RunManager` autoload isn't registered, the battle makes one itself.

**R** restarts the current round (same enemies, same starting HP). It's a test key:
`DEBUG_ROUND_RESTART` at the top of `battle.gd` turns it off.

### Which enemies each round has
| Round | Where the enemies come from |
|---|---|
| Regular | A random approved scene for that difficulty and round from `design/content/scenes.csv` (`id@col,row; ...`). Each round has its own 10 scenes, so a run never repeats one. |
| Mini boss (Easy 5, Normal 8, Hard 7 and 14) | A random `mini_boss` row of `enemies.csv` allowed on this difficulty, at column 6, row 1, plus its helpers (`start_helpers` in `enemy_ai.gd`). |
| Final boss (the last round: 10 / 15 / 20) | A random `final_boss` row, same way. |

### Numbers to tweak (all at the top of `scripts/run_manager.gd` unless noted)
| What | Constant | Now |
|---|---|---|
| Rounds, mini boss rounds, healing | `RUN_RULES` | 10/15/20; 5 / 8 / 7+14; 10% on Easy and Normal |
| Credits per round | `CREDITS_BASE` + `CREDITS_PER_ROUND` x round, x `CREDITS_DIFFICULTY_MULT` | 10 + 2/round; x1 / x1.5 / x2 |
| Boss credits | `CREDITS_MINI_BOSS`, `CREDITS_FINAL_BOSS` | 100, 250 |
| Card drop chance | `UNLOCK_CHANCE_BASE` + `UNLOCK_CHANCE_PER_ROUND` x round, x difficulty, + `UNLOCK_CHANCE_BOSS_BONUS` | 5% + 0.5%/round; x1 / x1.25 / x1.5; +25% on bosses |
| Gold is rarer | `GOLD_WEIGHT` | half as likely as each other colour |
| Mystery crystal chance per round | `CRYSTAL_CHANCE` | 30% |
| Crystal hits, when it appears | `CRYSTAL_HITS`, `CRYSTAL_SPAWN_DELAY` (battle.gd) | 3 hits; 3-8s into the fight |
| Banner and outro times | `INTRO_TIME`, `OUTRO_TIME`, `DEFEAT_TIME` (battle.gd) | 1.4s, 2.4s, 1.6s |
| Slow on Eli | `SLOW_STEP_GAP_PER_PCT` (player.gd) | Slow 30% = 0.24s wait between steps |

Dropped cards are a random playable Skill, weapon (never the starters), armor piece or module, in a
random colour (human weapons are colourless: `"none"`), given with `GameState.add_card(id, color)`.

### Mystery crystals
On about 30% of rounds a crystal appears 3-8 seconds in, on a free panel in the neutral columns.
It breaks after **3 hits from anyone** (Eli's shots too, since it blocks his row), and every tick of
damaging ground under it (poison, lava, charged) is a hit. If it's still standing when Eli wins, it
pays out a card. No enemy aims at it on purpose.

## 2. Enemies are data
An enemy has **no code of its own**. Three places describe it:

| File | Holds |
|---|---|
| `design/content/enemies.csv` | name, faction, tier, **HP**, which columns it may use (`own side + neutral ...` lets it stand on columns 3-4), and the design text |
| `scripts/enemies/enemy_ai.gd` | **what it does**: one movement pattern and a list of attack triggers, in the effect-block language |
| `design/content/scenes.csv` | where it stands at the start of each round |

`scripts/enemy.gd` reads the table and runs the timers. `scripts/enemies/enemy_moves.gd` knows the
movement patterns. The attacks run through `scripts/effect_runner.gd`, the same runner as Eli's
Skills. "Ahead" always means toward the other side, so `lob(4 ahead)` from an enemy lands 4 panels
to its **left**. `scripts/enemies/enemy_look.gd` draws the placeholder bodies, and
`scripts/enemies/obstacle.gd` handles crates, pylons, beacons, Scrap Wall and crystals.

### Example: the Rivet Turret
```
"clunk_rivet": {
	"move": "rail(1.0s)",
	"attacks": ["every(3s): delay(0.8) + projectile(104, 0) + damage(12)"],
	"attacks_hard": ["every(3s): delay(0.8) + repeat(2 x 0.3s): projectile(104, 0) + damage(12)"],
	"look": "turret",
	"size": [20, 20],
},
```
Read it as: *slides up and down its column, one row per second. Every 3 seconds, its row lights up
for 0.8s (the warning), then it fires a rivet at 104 px/s that deals 12 damage. On Hard it fires two.*

### How an enemy behaves
- It **moves** on its own timer (the first number in `move`).
- When an attack **starts**, it stops moving and shows its warning: blinking panels, a lit row, a
  lob shadow, a glowing "!" over its head. Then the hit lands. One attack at a time, with a 0.4s gap
  after each (`ATTACK_GAP`).
- `every(3s)` counts from the start of one attack to the start of the next.
- **Stun or Sleep** pause everything, and an enemy stunned during a warning loses that attack (that's
  how Stun cancels the Aegis Warden's shield tether). **Disarm** stops attacks, **Root/Freeze** stop
  moves, **Slow** stretches the move timer, **Cripple** the attack timers, and **Silence** pauses the
  Facsimile's hand.

### Warnings you'll see on the board
| Look | Means |
|---|---|
| Yellow blinking panel | This panel is about to be hit |
| Orange strip along a row | A shot, tongue or dash is about to come down this row |
| Dark shadow growing | Something is falling here (lobs) |
| Green row | The safe row of a row sweep |
| Red panel with stripes | This column is about to change owner |
| Purple ring | An enemy is about to appear here (teleport, burrow, hop) |
| Blue line between enemies | The Aegis Warden is about to shield that ally |
| Mound of dirt | An enemy is underground (can't be hit) |

### Adding a new enemy (usually no code)
1. Add its row to `enemies.csv` (Mitch approves it).
2. Add an entry to `DEFS` in `scripts/enemies/enemy_ai.gd` using the blocks below. Give every
   attack a warning (`delay`, `tell` or a lit lane) long enough to step out of.
3. Add it to `START_COLUMNS` in `tools/generate_scenes.py` and put it in some scenes.
4. Run the game: `EnemyAI.check_all()` prints a warning in the Output panel if an attack uses a
   block that isn't built (or has a typo).

An enemy in a scene with **no** entry in `DEFS` still appears, using the test Clunk's behaviour
(or the one named in `STAND_INS`), with one warning in the Output panel.

### Movement patterns (`"move"`)
`still`, `rail(1.0s)` (up and down its column; `col 7` = ride that column), `loop(1.4s)` (clockwise 2x2
square), `teleport(1.2-1.8s)`, `hop(0.8-1.6s)`, `wander(1.3s)`, `track_row(1.2s, eli)` or
`track_row(1.2s, ally)`, `burrow(6-8s)`, `drift(1.0s)` (diagonal, bouncing), `crawl(1.0s, to col 3)`,
`mirror(0.5s)` (Eli's mirror panel).
Options: `tell 0.4`, `diag`, `far 25%`, `cols 6-7`, `toward eli`, `prefer middle`, `prefer neutral`,
`vertical`, `no_repeat`, `afterimage`. Details are at the top of `enemy_moves.gd`.

### Attack triggers (`"attacks"`)
- `every(3s): ...` or `every(2.5-3.5s): ...`, with options after the time: `eli_in_row`,
  `eli_within 2`, `on_neutral`, `needs charged`, `arrived`, `passive`, `once`, `first 1`.
- `on_death: ...` runs when it's defeated (the Hydraling's heads).
- `on_move: ...` runs whenever it moves; `landing` = the panel it left (the Cinder's lava trail).

### Blocks enemies use (in addition to the Skill blocks)
| Block | Does |
|---|---|
| `at=eli` in `area`, `shape`, `column`, `lob`, `row` | aims at Eli's panel when the attack starts (it does NOT follow him) |
| `col 3` in `column`, `obstacle`, `summon` | a fixed column (in the enemy's own row) |
| `shape(2 tall)`, `shape(2x2)` | Eli's panel + one above or below; a 2x2 that includes his panel |
| `rows(3 around)`, `rows(2 toward eli)`, `rows(own)`, `rows(all)` | the lanes the next projectile flies down |
| `row(at=eli, cols 0-2)` | part of a row |
| `panels(charged)`, `panels(neutral)` | every panel of a terrain type, or every panel a side owns |
| `ally_lowest_hp` | its most hurt ally (or itself) |
| `row_sweep(first, gap): ...` | paints rows one at a time and fires down each; one random row stays safe |
| `dash(to col 3, 0.08)`, `dash(to front, 0.06)` | drives along its row, stopping at the first fighter or obstacle |
| `recover(1.5)` | stands still (the punish window); `return` goes back to where it started |
| `tell(1.0)` | glows without marking a panel; `wait(4)` pauses the attack but lets it move |
| `obstacle(hp, panel, s, ally, max n)` | a crate (neutral: blocks shots both ways) or, with `ally`, a pylon of its side |
| `steal_columns(deny, 3-4, 6s, until obstacle)` | takes the neutral columns for the enemy side; `claim, 2` turns Eli's column 2 neutral. Ends early if the obstacle placed earlier in the same attack is destroyed. It cancels Eli's own steals and claims on columns 3-7. |
| `summon(id, count, beside / col 5 / random, max n)` | brings in minions or helpers |
| `die` | defeats itself (a Grubling bursting) |
| `melee` | the hit is a melee hit (shatters a frozen Eli) |
| `style(steal)` | how the next warning looks |
| `status:radiation(dmg, tick, s, max_stacks, blast)` | now built for everyone: stacks like Poison; an irradiated fighter that dies explodes on the 8 panels around it |

### Bosses
A boss lists `"phases"`. Each phase has its own `move` and `attacks`; `"below": 0.5` starts it at 50%
HP. A phase change cancels every pending attack and warning, makes the boss invulnerable for
`invuln` seconds and runs its `enter` steps (e.g. summoning a helper). A phase may have `"stances"`
that swap every `stance_every` seconds with a 1s tell (no attacks during the tell). `gap_mult_easy` /
`gap_mult_hard` stretch or shrink the gaps between attacks; warnings never get shorter.

Difficulty versions: any key can have `_easy`, `_normal`, `_hard` (and `_hard_late` for the round 14
mini boss) versions, e.g. `attacks_hard`, `hp_easy`, `enter_normal`, `phases_easy`.

## 3. What's built, and what's simplified
All 20 batch-1 enemies and both bosses have behaviours (marked `implemented` in `enemies.csv`).
Simplifications to check in play:
- **Glintcrow** only has its feather volley. Its second attack is still an open question (the crystal
  hunt was cut).
- **Leyleech** is invulnerable for its 0.5s burrow (the design only says that for the Mirebloom).
- **Grubling** bursts where it is if something blocks its crawl.
- **Picket** pylon: the Cordon cancels **all** of Eli's steals and claims on columns 3-7, not only
  those on the Picket's own columns.
- **Repossessor:** both phases, crates (max 2), double claw on Hard, Foreclosure with the Lien Beacon,
  Neutral Purge, and helpers per difficulty. Its phase 2 tracks Eli's row in columns 3-4 (it doesn't
  step into column 2 during Foreclosure).
- **Facsimile:** the Skill hand (3 shown, one played every 6s with a 1s tell), phase 1 mirror with
  Counterfeit Buster (2/3/4 shots) and Longsword, phase 2 stances (tech: rail + Rail Sweep + Girder;
  magic: hops + Graft Lunge + Spore Bloom), phase 3 faster stances + Overwrite (+25% damage taken via
  Armor Break), Easy has 2 phases, helpers per difficulty. **Not built:** Hard's Final Draft at 10%,
  skipping its Area Steal copy while Overwrite holds, and the "lunge starts from column 2" detail.
- Enemy shots in flight do nothing if their shooter is defeated before they land.
- Minions (Grubling, Hydrahead) are defined in `enemy_ai.gd`, not `enemies.csv` (they're parts of
  approved enemies, not separate rows).
