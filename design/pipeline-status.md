# Data pipeline status (roadmap phase 2)

What the game can run from the content sheets right now. **Untested in Godot**: written in the cloud
workspace, where Godot can't run. Check this list against what you see in-game.

How it works (beginner version): `HOW_IT_WORKS.md`. Code: `scripts/content.gd` (loads the CSVs),
`scripts/effect_parser.gd` (reads the `effects` text), `scripts/effect_runner.gd` (runs the blocks).

## Summary
| Sheet | Rows loaded (approved/implemented) | Fully supported | Waiting on blocks |
|---|---|---|---|
| `skills.csv` | 67 | 55 (Scrap Wall now runs: `obstacle` is built) | 12 |
| `weapons.csv` | 12 | 11 | 1 (Sledge) |
| `armor.csv` | 3 | `max_hp`, `perk_stat`, `perk_value`, `affinity`, `slot` are read (armor.gd is only a fallback) | |
| `modules.csv` | 1 | `name`, `affinity` read; the Fire Module's burn still comes from `modules.gd` | |
| `enemies.csv` | 22 + test Clunk | all 22 (behaviours in `scripts/enemies/enemy_ai.gd`; see `run-and-enemies.md`) | 0 |
| `scenes.csv` | 380 | all (read by `run_manager.gd`) | |

In a run, Eli's deck is the active deck from the save (GameState), filtered to supported Skills. With no save
(F6 on `battle.tscn`) it's **one copy of every supported Skill** (change it with `TEST_DECK` in `scripts/skills.gd`).
Unsupported rows still load, print a warning naming the missing block, and are left out of the deck.

## Building blocks that are built
### Shapes (where it hits)
| Block | Notes |
|---|---|
| `hitscan_row` (also `hitscan row`) | First enemy in Eli's row. Passes through Stealth. Misses if Eli is Blind. |
| `pierce(n)` | Hitscan continues through n extra targets. Works wherever it's written in the chain. |
| `tiles_ahead(n)` | Also remembers each panel's distance for `if_range`. |
| `shape(...)` | Patterns: `3 tall`, `3 wide`, `cross`, `X`, `row from N ahead to edge`, `row of N from back edge`. Anchors: `in front` / `N ahead` (default 1 ahead), `nearest enemy`, `its panel`, `back column` / `back edge`. |
| `lob(n ahead)` | Targets the panel n ahead; sets the "landing" point. (No arc visual yet; the `delay` blink shows where it lands.) |
| `column(n ahead)` | All 4 rows of that column. |
| `row_pierce` | Every panel ahead in Eli's row. |
| `area(radius, at)` | Square around a point: `landing`, `at target`, `N ahead`, `nearest enemy`. Includes the centre panel. |
| `enemy_side_random(n)` | n random enemy-owned, unbroken panels. |
| `self`, `all_enemies` | Eli himself / every living enemy. |
| `origin(back_edge)` | Knockback from these hits pushes toward Eli. (The shapes anchor on the back column themselves.) |

### Delivery
`instant`, `delay(s)` (panels blink first), `projectile(slow/medium/fast or a speed, pierce)`,
`repeat(n x s): ...`, `linger(s, tick)` (re-hits the same panels every tick; panels glow).

### Payload
`damage(n)`, `heal(n)`, `shield(n, s)`, `invuln(s)`, `cleanse`, `knockback(n, slam_dmg)`, `pull(n)`,
`ignore_shield`, and these statuses (`status:<name>(...)`):

| Built | burn, poison, **radiation** (stacks; death blast on the 8 panels around, chains), bleed, regen, root, slow, ground, stun, disarm, silence, blind, cripple, sleep, freeze, mark, armor_break, grievous, stealth, unstoppable |
|---|---|
| **Not built** | **berserk** (needs enemy AI that attacks allies and crystals), tenacity (a stat, not a block) |

### Board
`steal_columns(...; s)` (the existing Area Steal deny/claim rule), `steal_panels(panels, s)` (claimed
panel becomes **neutral**), `crack(panels)`, `break(panels, s)`, `obstacle(hp, panel, s)` (a neutral block
that stops shots both ways; enemies can add `ally` and `max n`), `terrain(type, panels, s)` for
**poison, lava, ice, charged**. Panels can be a shape block (`column(4 ahead)`, `area(1, 4 ahead)`,
`shape(3 tall, at nearest enemy)`, `tiles_ahead(3)`) or a phrase (`self panel`, `landing panel`,
`target panel`, `enemy front column`, `first enemy-side panel in your row`).

### Movement, Skill economy, conditions
`dash(n)` (negative = back; blocked by Ground and Root), `redraw(n)`, `charges(n)`, `overdrive(s)`,
`buff(skill_refill_rate, mult, s, already_recharging)` (only this buff), `copy_last_skill(rarity only)`,
`chance(pct): ...`, `if_loadout(tech>=n): ...`, `per_loadout(tech/magic): ...`, `if_range(n): ...`,
`charged(s): ...` (weapons).

## Skills
### Fully supported (54)
flask_toss, cyber_sword, machine_gun, field_repair, area_steal, stage_break, rail_spike, slug_round,
pillar_strike, scrap_grenade, harpoon_pike, sky_rune, static_cross, ember_trail, lunge_strike,
scatter_shell, anvil_drop, anvil_drop_ii, serrated_throw, rime_bolt, lullaby_chime, hook_chain,
flashbang, barrier_plate, mirage_cloak, mending_moss, purge_stim, fault_line, claim_stake, toxic_spill,
target_paint, reshuffle, overclock, arc_conduit, leyline_tap, leyline_tap_ii, leyline_tap_iii,
tonic_flask, redline, frost_floor, live_wire, magma_seep, sunder, snare_net, snare_net_ii,
steel_nerves, phase_shift, phase_shift_ii, phase_shift_iii, echo_chip, dimensional_rip,
dimensional_rip_ii, dimensional_rip_iii, magnets

The 5 original prototype Skills (Flask Toss, Cyber Sword, Machine Gun, Field Repair, Area Steal) now
run from their CSV rows.

Also supported now: **scrap_wall** (55 in total).

### Unsupported (12): what each is waiting on
| Skill | Missing |
|---|---|
| hush_sigil | `spawn(at)`, `projectile(..., path: wave, accel)`, `damage(n, once per enemy)` |
| vine_wave | `spawn(at)`, `projectile(..., path: wave)`, `trail(...)`, `damage(n, once per enemy)` |
| isotope_vial | `terrain(irradiated, ...)` (Irradiated panel is still *proposed*; Radiation itself is built now) |
| whetstone | `rider(...)` |
| tracer_rounds | `rider(...)` |
| heavy_grip | `rider(...)`, `buff(damage, mult)` |
| hexed_rounds | `rider(...)` |
| guard_stance | `rider(...)` |
| spotter_drone | `summon(drone, ...)` for Eli (only enemy summons are built), `every(s)` |
| patch_drone | `summon(drone, ...)` for Eli (only enemy summons are built), `every(s)` |
| berserk_spores | `status:berserk` (needs enemy AI that picks allies/crystals as targets) |
| battery_ram | `lock_on`, `charge_to`, `channel`, the `target:` part, melee weapon attacks as a payload |

Biggest wins next: **rider** (5 Skills), **summon + every** (2 Skills, and the planned drone theme),
**spawn + wave path + once per enemy** (2 Skills).

## Enemies (run stream)
Every batch-1 enemy and both bosses run from data: `enemies.csv` (stats) + `scripts/enemies/enemy_ai.gd`
(movement and attacks in the block language). Guide and full block list: `design/run-and-enemies.md`.

| Built for enemies | Notes |
|---|---|
| Movement patterns | `still, rail, loop, teleport, hop, wander, track_row, burrow, drift, crawl, mirror` + options (tell, diag, far, cols...) |
| Triggers | `every(s or a-b s, options)`, `on_death`, `on_move`; options `eli_in_row, eli_within n, on_neutral, needs <terrain>, arrived, passive, once, first s` |
| Targeting | `at=eli` (area, shape, column, lob, row), `col N`, `ally_lowest_hp`, `panels(type or owner)` |
| Shapes | `shape(2 tall)`, `shape(2x2)`, `rows(...)`, `row(at=eli, cols a-b)` |
| Delivery | `row_sweep(first, gap): ...` (one safe row), `tell(s)`, `recover(s)`, `wait(s)`; `delay` warnings now have styles (hit, lane, shadow, safe, steal, move) |
| Board | enemy `steal_columns(deny/claim, cols, s, until obstacle)` (cancels Eli's steals and claims on columns 3-7), `obstacle(..., ally, max n)` |
| Other | `dash(to col N / to front, s per panel)`, `return`, `summon(id, n, where, max n)`, `die`, `melee`, immunities (`immune` list), interrupt (Stun/Sleep during a warning cancels the attack), boss phases (`on_hp_below` as `phases` + `below`), stances (`alternate`), the Facsimile's `skill_hand`, `mirror` movement |
| Not built | Facsimile's Final Draft (Hard, 10%); Glintcrow's second attack (still an open design question); `delay(s, interruptible)` (only needed by the cut crystal hunt) |

## Weapons
| Supported (11) | buster, longsword, needle_rifle, ward_carbine, pulse_lance, mono_edge, ember_wand, rune_lobber, frost_sickle, hand_crossbow, hatchet |
|---|---|
| **Unsupported (1)** | **sledge**: needs `windup(s, lock_move)` |

Buster and Longsword stay the default loadout (`scripts/player.gd`); change `ranged_weapon` /
`melee_weapon` there to try the others. Unsupported or wrong-type ids fall back to the starters.

## Sheet changes made
- `weapons.csv`: Buster and Longsword had empty `effects` cells. Filled in from their existing
  pattern/damage columns (no change in meaning): `hitscan_row + damage(2); charged(1s): hitscan_row + damage(20)`
  and `tiles_ahead(2) + damage(10)`.
- No approved rows were changed.

## Rows I'd suggest rewording (not changed; the parser copes for now)
| Row | Now | Suggested | Why |
|---|---|---|---|
| machine_gun | `hitscan row` | `hitscan_row` | Consistency (the parser accepts spaces) |
| field_repair | `heal(40)` | `self + heal(40)` | Explicit; no shape already means "Eli" |
| ward_carbine | `charged:` | `charged(1.2s):` | The hold time is only in the `pattern` column; the loader reads "hold 1.2s" from there |
| hand_crossbow | `charged(0.8s): damage(14)` | `charged(0.8s): hitscan_row + damage(14)` | The loader reuses the tap attack's shape when a charged attack names none |
| sky_rune | `...delay(1.4) + shape(cross, centered on its panel)...` | `enemy_side_random(1) + shape(cross, centered on its panel) + delay(1.4) + damage(35)` | Right now only the centre panel blinks before the cross lands; moving the shape before the delay telegraphs the whole cross |
| area_steal | `steal_columns(deny neutral or claim front; 12s)` | fine | Only the `12s` is read; deny/claim is decided by the existing rule |
| lunge_strike | `dash(-2)` | maybe `dash(back)` (return to start) | If the forward dash is blocked after 1 panel, `dash(-2)` ends 1 panel behind where Eli started |
| patch_drone | `heal Eli(4)` | `self + heal(4)` | Not block syntax (Skill is unsupported anyway) |
| battery_ram | `target: status:root(3s) + channel(3s): melee weapon attacks + ...` | rewrite once its blocks are designed | `target:` and `melee weapon attacks` aren't blocks |

## My picks where the design docs don't say (placeholders for Mitch)
- **Freeze shatter** (decided by Mitch): any **melee weapon** hit on a frozen target is a heavy hit and shatters it. Open: should melee-style Skills (Lunge Strike, Harpoon Pike...) count too? Right now only melee weapons do.
- **Sleep** is capped at 2s (decided), enforced in `Fighter.add_status` (`SLEEP_MAX_TIME`).
- **Lava**: Burn 2 dmg / 0.5s, refreshed every second you stand on it (lasts 1.5s after you step off).
- **Broken panels**: a cracked panel that breaks stays broken for **15s**; `break(...)` with no time also 15s.
  Breaking a panel someone is standing on **cracks** it instead, so nobody falls through.
- **Knockback slam** also triggers on the board edge and on panels the target can't enter.
- **Sleep** is only woken by direct hits (Burn/Poison ticks don't wake it), mirroring the Mark rule.
- **Shields** from several sources add up; the longest timer wins. Damage-over-time ticks skip shields
  and invulnerability (the old Burn already ignored invulnerability).
- **Mark** has no timer: it lasts until a direct hit uses it.
- **Armor Break** boosts direct hits only, not damage-over-time ticks.
- **Poison** stacks share one timer that refreshes on each new stack; each tick deals damage x stacks.
- **Bleed** also hurts on forced moves (knockback, pull, being pushed off a stolen column).
- **Slow / Cripple** only affect enemy timers for now: Eli moves one panel per press with no timer to slow.
- **Ground** on Clunk: it can only move to a neighbouring panel instead of teleporting.
- **Pull** only moves along the target's row and stops where it can't stand (so Clunk, which can't use
  neutral columns, can't be pulled past column 5).
- **Redraw** puts the replaced Skills at the bottom of the deck.
- **Echo Chip** replays the Skill's effects; it never copies itself or other copy Skills.
- **All Skills** lock Eli for 0.2s after playing (Machine Gun used to be 0.45s).
- **Skill colours** come from `family` (magic violet, tech cyan, human orange, neutral blue) until Skills get a colour column.
- **Status icons** are short text labels under each fighter for now.
- **Post-control immunity** (status-effects.md ground rule, proposed) is **not built**, so control effects can chain.
