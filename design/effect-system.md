# Effect building blocks

With 750+ collectibles, nothing gets its own custom code. Every weapon, Skill, module and armor
perk is written as a combination of these blocks, so the game only needs to know how to run each
block once. Example: **Flask Toss** = `lob(3 ahead)` + `delay(0.35s)` + `damage(40)`.

Content rows write effects like this: `block(params) + block(params)`.
`[done]` = already works in the prototype. The game now reads these from the CSVs; the current list
of built blocks (and which Skills wait on which block) is in `pipeline-status.md`.

## 1. Where it hits (shape)
| Block | Meaning |
|---|---|
| `hitscan_row` [done] | Instantly hits the first enemy in your row |
| `tiles_ahead(n)` [done] | The n panels straight ahead |
| `shape(name)` [done: 3 tall] | A named pattern relative to Eli: 3 tall, 3 wide, cross, X, L... |
| `lob(n ahead)` [done] | Arcs over obstacles to a panel n ahead |
| `column(n ahead)` | A whole column |
| `row_pierce` | Everything in your row |
| `area(radius, at)` | Panels around a point |
| `enemy_side_random(n)` | n random panels on the enemy side |
| `self` | Eli himself (buffs, heals) |

## 2. How it arrives (delivery)
| Block | Meaning |
|---|---|
| `instant` [done] | Hits immediately |
| `delay(s)` [done] | Panel blinks, then hits after s seconds |
| `projectile(speed, pierce)` [done] | Travels along its rows |
| `repeat(n x s)` [done] | Do the rest n times, s seconds apart |
| `linger(s, tick)` | Stays on the panels, hitting every tick (fire field, poison pool) |

## 3. What it does (payload)
| Block | Meaning |
|---|---|
| `damage(n)` [done] | Plain damage |
| `heal(n)` [done] | Restore HP |
| `status:burn(dmg / tick / duration)` [done] | Damage over time |
| `status:<name>(...)` | The 26 decided statuses and their parameters: see `status-effects.md`. Use only those. |
| `status:armor_break(pct, s)` | Target takes more damage for a while |
| `shield(n, s)` | Absorbs damage |
| `invuln(s)` | Ignore all hits |
| `buff(stat, mult, s)` | Temporary stat change (damage, attack speed, cooldowns). Haste was cut as a status; check with Mitch before buffing speed. |
| `cleanse` | Remove bad statuses |

## 4. Board
| Block | Meaning |
|---|---|
| `steal_columns(...)` [done] | Deny: neutral columns become Eli's for s seconds. Claim: an enemy column becomes **neutral** for s seconds (claiming never gives enemy panels straight to Eli) |
| `crack(panels)` / `break(panels)` | Damage panels; broken panels can't be stood on |
| `terrain(type, panels, s)` | Lava, ice, grass, poison, holy ground... |
| `obstacle(hp, panel)` | Summon a block that stops shots |

## 5. Movement
| Block | Meaning |
|---|---|
| `push(n)` / `pull(n)` | Move the target |
| `dash(n)` | Move Eli several panels at once (breaks the 1-panel rule on purpose) |
| `swap` | Trade places with the target |

## 6. Skill economy
| Block | Meaning |
|---|---|
| `cooldown_reduce(slot or all, s)` | Speed up Skill slots |
| `redraw` | Replace a Skill in hand |
| `copy_last_skill` | Replay the last Skill |

## 7. Triggers (modules, perks, legendaries)
| Block | Meaning |
|---|---|
| `on_hit` [done] | When one of Eli's attacks lands |
| `on_kill`, `on_hurt`, `on_skill_played`, `on_move` | Other events |
| `every(s)` | On a timer |
| `while(condition)` | e.g. while HP below 30%, while standing on neutral ground |

## Panel types (terrain)
`terrain(type, panels, s)` turns panels into one of these for s seconds. **(decided)** = Mitch said yes.

| Panel | Effect on whoever stands there | Status |
|---|---|---|
| Normal | Nothing | decided |
| Cracked | Breaks when a fighter steps off it | decided |
| Broken | A hole: nobody can stand on it; `break(panels, s)` can restore it after s seconds | decided |
| Poison | Adds a Poison stack (`status:poison(2, 1s, 3s, 3)`) every second | decided |
| Ice | Slippery: moving onto it slides you one more panel in the same direction, if that panel is free | decided (slide rule proposed) |
| Charged | Your weapons attack faster (ranged +100% fire rate, melee +50%), but you lose 1 HP every second | decided (default values set via Live Wire) |
| Lava | Applies Burn while standing on it | decided |
| Healing | Regen while standing on it | decided |
| Holy | Damage taken is reduced while standing on it | proposed |
| Tar | Slow while standing on it | proposed |
| Conveyor | Pushes you one panel in a set direction every 2s | proposed |
| Mirror | Reflects row shots back toward the shooter | proposed |
| Irradiated | Adds a Radiation stack (`status:radiation(2, 1s, 10s, 3, 30)`) every second | proposed (needed by Isotope Vial) |

## Approved mechanics (decided)
| Block | Meaning |
|---|---|
| `charges(n)` | The Skill can be played n times before its cooldown starts (potion-style) |
| `summon(drone, stats)` | Summons a drone helper on Eli's side. Drones do **not** boost each other (decided); drone-boosting gear (e.g. an amulet) can add that later |
| `overdrive(s)` | Overdrive state for s seconds: Skills Eli plays during the window have their cooldown halved (slots already recharging are unaffected). Used by Redline |

Hand-slot adjacency was **rejected**.

## Proposed blocks
Agents add new block ideas here, with the item that needs them. Mitch decides which get built.

| Block | Meaning | Needed by |
|---|---|---|
| `steal_panels(panels, s)` | Like `steal_columns`, but single panels: the claimed enemy panel becomes **neutral** for s seconds | Claim Stake (Skill) |
| `break(panels, s)` duration | Gives `break` an optional duration so panels repair after s seconds | Stage Break (Skill) |
| `rider(weapon:<melee/ranged/any>, next n hits OR s seconds): payload` | Eli's weapon attacks of that type add the payload, for the next n hits or for s seconds. One block covers "next 3 melee hits apply Bleed" and "ranged attacks pierce for 4s" | Whetstone, Tracer Rounds, Heavy Grip, Hexed Rounds, Guard Stance (Skills) |
| `if_loadout(tech/magic >= n): payload` | Payload only happens if Eli has at least n items with that label equipped (armor, module, weapons; max 8) | Arc Conduit (Skill) |
| `per_loadout(tech/magic): payload` | Payload happens once per equipped item with that label (e.g. heal 6 per magic item) | Leyline Tap (Skill) |
| `chance(pct): payload` | Payload happens only pct% of the time. Mostly for weapons, so status procs stay light | Ember Wand (weapon) |
| `ignore_shield` | This hit's damage skips the target's shield and goes straight to HP | Mono Edge (weapon) |
| `pierce(n)` on `hitscan_row` | Lets a hitscan shot continue through n extra targets (like `projectile`'s pierce) | Needle Rifle (weapon) |
| `if_range(n): payload` | Payload only applies to targets hit on the nth panel of the attack (its max range) | Harpoon Pike (Skill) |
| `spawn(at)` | The attack starts from a set panel (e.g. 1 ahead of Eli) instead of from Eli | Hush Sigil, Vine Wave (Skills) |
| `damage(n, once per enemy)` | A piercing/traveling attack hits each enemy at most once per cast | Hush Sigil, Vine Wave (Skills) |
| `projectile(..., path: wave, accel)` | Projectile options: `path: wave` weaves up and down the rows in a sine wave as it travels forward; `accel` makes it speed up as it goes | Hush Sigil, Vine Wave (Skills) |
| `trail(max_panels, linger)` | A traveling attack leaves a damaging trail behind it; at most max_panels are active, the oldest segment fades first. Each enemy is hit once per cast | Vine Wave (Skill) |
| `copy_last_skill(filter)` | Optional filter for `copy_last_skill` (e.g. `common only`): replays the most recent Skill that matches | Echo Chip (Skill) |
| Mark rule: direct hits only (decided, global) | `status:mark` is only triggered and consumed by direct hits (weapons, Skill hits), never by damage-over-time ticks (Burn, Poison, Bleed, Radiation) | All Mark sources (e.g. Target Paint) |
| `buff(skill_refill_rate, mult, s, already_recharging)` | Skill slots that are already recharging when this is played refill mult times faster for s seconds; Skills played during the window don't benefit (that's `overdrive`'s job) | Overclock (Skill) |
| `windup(s, lock_move)` | A weapon attack waits s seconds before hitting; with `lock_move`, Eli can't move during the windup and swing. Not the Root status, so no control immunity afterwards | Sledge (weapon) |
| `origin(back_edge)` | The shape is anchored to the far edge (column 7) instead of Eli, and the hit comes from behind the enemies, toward Eli (knockback pushes toward Eli) | Dimensional Rip I-III (Skills) |
| `all_enemies` | Target every enemy on the board | Magnets (Skill) |
| Pull rules | `pull(n, own_row)` moves the target only along its own row toward Eli's column, never across rows. `pull` stops at obstacles and broken panels, and at the last column the target may stand on (column ownership). Repeated pulls from one Skill count as one control effect for the post-control immunity rule | Magnets (Skill) |
| `pull_over_time(s, step)` (optional) | A smooth version of `repeat(...) + pull(1, own_row)` that keeps pulling along the target's row toward Eli's current column as he moves | Magnets (Skill), if Mitch wants it smooth |
| `lock_on(target)` | Pick a target automatically (e.g. nearest enemy) for the rest of the effect | Battery RAM (Skill) |
| `charge_to(target, s)` | Eli dashes to the panel in front of the target, may stand on enemy-side panels for s seconds (ignores column ownership), then returns to his starting panel (or the nearest free panel on his side) | Battery RAM (Skill) |
| `channel(s): payload` | Eli stays in place doing the payload for s seconds (he can still play Skills); ends early if the target dies | Battery RAM (Skill) |
| Enemy movement patterns | A small reusable set so enemies stay data: `teleport_random`, `step(diagonals yes/no)`, `hop(1-2)`, `loop(path)`, `rail(column)`, `track_row(eli or ally)`, `burrow(prefer: neutral)`, `drift_diagonal`; each with an interval range and a tell time | All 20 enemy ideas (enemies.csv), Repossessor, Facsimile (bosses) |
| Targeting by `at=`: `at=eli`, `at=crystal`, `ally_lowest_hp` | Lets an enemy aim a shape/area/column at Eli's current panel, a mystery crystal, or its weakest ally (`area(radius, at)` already has `at`; extend it to `shape`, `column` and `lob`) | Stamper, Gantry, Chiller, Isotope Hauler, Gloam, Lullmoth, Glintcrow, Aegis Warden, Repossessor, Facsimile |
| `panels(type)` | Every panel of a terrain type, e.g. all Charged panels. Boss extension: also accept an owner, `panels(neutral)` / `panels(eli)` / `panels(enemy)`, meaning every panel that side owns right now (claimed and foreclosed panels included) | Sparkplug (enemy); `panels(neutral)`: Repossessor (Neutral Purge) |
| `dash` / `charge_to` for enemies | Today `dash` moves Eli; let an enemy dash along its row to a set column (stopping at the first fighter or obstacle) | Ramjack, Snapjaw (enemies), Facsimile (Graft Lunge) |
| `summon` for enemies + `on_death` trigger | Enemies summon minions on their own side; `on_death` runs a payload when the fighter dies | Grubsack, Hydraling (enemies); boss helpers: Repossessor, Facsimile |
| `delay(s, interruptible)` | Any hit on the user during the windup cancels the attack | Glintcrow (enemy) |
| Enemy-side `steal_columns` + `until(obstacle destroyed)` | An enemy denies the neutral columns to Eli; the steal ends early if its linked obstacle dies. Overlap rule (decided): an enemy steal also cancels Eli's active claims on that enemy's columns for its duration | Picket (enemy), Repossessor (beacon), Facsimile (Area Steal copy, Overwrite) |
| Immunity to a status/terrain | e.g. immune to Lava and Burn | Cinder Salamander (enemy) |
| Enemy `steal_columns` claim mode | Mirror of the decided claiming rule: an enemy claims one of Eli's columns and it turns **neutral** (never straight to the enemy). Combined with enemy deny, it shifts the whole border one column toward Eli | Repossessor (Foreclosure), Facsimile (Overwrite) |
| `on_hp_below(pct)` | One-shot trigger when HP first drops below pct; used for boss phase changes. A phase change cancels the boss's pending (already-warned) attacks so phases never stack telegraphs | Repossessor, Facsimile (bosses) |
| `obstacle(hp, panel, s)` duration | Optional duration so an obstacle crumbles after s seconds | Repossessor (Repo Crate) |
| `skill_hand(deck, hand n, every s, tell)` | An enemy holds a visible hand of n Skill icons, plays the leftmost every s seconds (icon glows for `tell` first) and draws the next on the right. Skills are written as effect text in the enemy's row, from the enemy's side. Silence pauses it | Facsimile |
| `alternate(s, tell): A \| B` | Switches between two sets of attacks and movement every s seconds, with a tell before each switch (no attacks during the tell) | Facsimile (tech/magic stances) |
| `mirror(eli, lag)` movement | Stands on Eli's mirror panel (column 7 minus Eli's column, same row) and copies his moves lag seconds later; stays put if that panel is taken or outside its area | Facsimile (phase 1) |
