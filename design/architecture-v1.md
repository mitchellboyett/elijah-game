# v1 architecture: screens, save data, and the run (shared contract)

Two workstreams build against this contract at the same time. Keep to the names below so the
pieces fit together when merged. Godot 4.8, GDScript, tabs, beginner-friendly comments.

## Ownership
| Part | Owner | Files |
|---|---|---|
| Screens + save data | **UI stream** | `scripts/game_state.gd` (autoload `GameState`), `scenes/ui/*.tscn`, `scripts/ui/*.gd`, `art/ui/` |
| Run + enemies | **Run stream** | `scripts/run_manager.gd` (autoload `RunManager`), `scripts/enemies/*`, `battle.gd`, `player.gd`, `enemy.gd`, `effect_runner.gd`, other combat scripts, `scenes/battle.tscn` |
| `project.godot` | both | UI stream sets `run/main_scene` to the main menu and adds autoload `GameState`; Run stream adds autoload `RunManager`. Autoload order: **GameState first**, then RunManager. |

Don't edit the other stream's files. If you need something from the other side, call the API
below; if it's missing, write a clearly marked stub in your OWN files and list it in your report.

## Scene flow
Main menu (`scenes/ui/main_menu.tscn`, the project's main scene) →
- **Start run** → Loadout (`scenes/ui/loadout.tscn`) → **Teleport** calls
  `RunManager.start_run(difficulty)` → battle rounds → results → back to the main menu.
- Loadout → **Edit deck** → Deck edit (`scenes/ui/deck_edit.tscn`) → back.
- **Collection** (`scenes/ui/collection.tscn`), **Settings** (`scenes/ui/settings.tscn`, only
  **Controls** works for now), **Quit**.
Today's `scenes/main.tscn` (the battle) becomes `scenes/battle.tscn` (Run stream renames it).

## GameState (autoload, UI stream): the save file
Saved as JSON at `user://save.json` (keybinds may live in `user://settings.cfg`). Loads on start.
```
var credits: int
var collection: Dictionary        # card_id -> {color_name: copies}. Colorless cards use "none".
var decks: Array                   # 5 dicts: {name: String, skills: Array[String] (ids), unlocked: bool}
var active_deck: int               # index into decks
var loadout: Dictionary            # {armor: {helmet, breastplate, greaves, boots, amulet: id or ""},
                                   #  ranged: id, melee: id, module: id or "",
                                   #  tech_color: String, magic_color: String}
var saved_loadouts: Array          # presets: {name, loadout}
var cleared: Dictionary            # {"easy": bool, "normal": bool, "hard": bool}

func get_active_deck() -> Array          # the 20 Skill ids of the active deck
func owns(card_id: String, color := "") -> bool
func add_card(card_id: String, color: String) -> void   # also marks it discovered
func add_credits(amount: int) -> void
func record_run_cleared(difficulty: String) -> void     # unlocks the next deck slot
func save_game() -> void
```
- New game: Starter deck (slot 1, premade 20 Skills from approved/implemented rows), slot 2
  empty but unlocked, slots 3-5 locked (cleared Easy / Normal / Hard). Owns the starter Buster
  and Longsword plus the starter armor and Fire Module, each in one color.
- A debug switch `DEBUG_UNLOCK_ALL` (const at the top) grants every approved card in 2-3 colors
  so the Collection and Loadout can be tested.
- **Input actions:** GameState registers every action at startup (defaults below), applying
  saved remaps. battle.gd already skips actions that exist, so GameState's bindings win.
  Actions: move_left, move_right, move_up, move_down, buster, weapon, skill_1, skill_2,
  skill_3, restart, plus `pause` (Esc / Start) for the battle's pause and quit-run menu.
  Defaults match `battle.gd` KEY_BINDINGS / PAD_BINDINGS.

## RunManager (autoload, Run stream)
```
signal round_started(round_number: int)
signal run_ended(cleared: bool)
var difficulty: String             # "easy" | "normal" | "hard"
var round_number: int
var eli_hp: int                    # carried between rounds
func start_run(difficulty: String) -> void
func is_in_run() -> bool
```
- Reads `GameState.loadout` and `GameState.get_active_deck()` at the start of a run.
- Run rules from CLAUDE.md: 10 / 15 / 20 rounds, mini boss rounds 5 / 8 / 7+14, final boss last,
  heal 10% of max HP between rounds on Easy/Normal, none on Hard; regular rounds pick a random
  scene for that difficulty and round from `design/content/scenes.csv`; boss rounds use the
  boss pool in `enemies.csv`.
- Rewards: credits after each round (always from bosses), a small chance to unlock a random card
  in a random color, via `GameState.add_card` / `add_credits`. Mystery crystals can come later.
- On clear: `GameState.record_run_cleared(difficulty)`. On a run's end: a short results panel,
  then back to the main menu.

## Shared visual style
640x360, pixel font, colors from the "ELI menus" design canvas: background #0a0d1a, panels
#111830 with #2a3766 borders, cyan #3cf0ff, magenta #ff4fd0, primary red #ff3d55, gold #ffc45c.
Every menu is fully usable with keyboard and controller (focus moves with arrows / d-pad).
