# Effect building blocks

With 750+ collectibles, nothing gets its own custom code. Every weapon, card, module and armor
perk is written as a combination of these blocks, so the game only needs to know how to run each
block once. Example: **Flask Toss** = `lob(3 ahead)` + `delay(0.35s)` + `damage(40)`.

Content rows write effects like this: `block(params) + block(params)`.
`[done]` = already works in the prototype.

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
| `steal_columns(...)` [done] | Deny the neutral zone or claim enemy columns for s seconds |
| `crack(panels)` / `break(panels)` | Damage panels; broken panels can't be stood on |
| `terrain(type, panels, s)` | Lava, ice, grass, poison, holy ground... |
| `obstacle(hp, panel)` | Summon a block that stops shots |

## 5. Movement
| Block | Meaning |
|---|---|
| `push(n)` / `pull(n)` | Move the target |
| `dash(n)` | Move Eli several panels at once (breaks the 1-panel rule on purpose) |
| `swap` | Trade places with the target |

## 6. Card economy
| Block | Meaning |
|---|---|
| `cooldown_reduce(slot or all, s)` | Speed up card slots |
| `redraw` | Replace a card in hand |
| `copy_last_card` | Replay the last card |

## 7. Triggers (modules, perks, legendaries)
| Block | Meaning |
|---|---|
| `on_hit` [done] | When one of Eli's attacks lands |
| `on_kill`, `on_hurt`, `on_card_played`, `on_move` | Other events |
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
| Charged | Your weapons deal bonus damage, but you lose a little HP every second | decided (numbers TBD) |
| Lava | Applies Burn while standing on it | decided |
| Healing | Regen while standing on it | decided |
| Holy | Damage taken is reduced while standing on it | proposed |
| Tar | Slow while standing on it | proposed |
| Conveyor | Pushes you one panel in a set direction every 2s | proposed |
| Mirror | Reflects row shots back toward the shooter | proposed |

## Approved mechanics (decided)
| Block | Meaning |
|---|---|
| `charges(n)` | The card can be played n times before its cooldown starts (potion-style) |
| `summon(drone, stats)` | Summons a drone helper on Eli's side; drones get stronger the more are on the board |
| `overdrive(s)` | Overdrive state for s seconds: Eli's card cooldowns are halved |

Hand-slot adjacency was **rejected**.

## Proposed blocks
Agents add new block ideas here, with the item that needs them. Mitch decides which get built.

| Block | Meaning | Needed by |
|---|---|---|
| `steal_panels(panels, s)` | Like `steal_columns`, but claims single panels instead of whole columns (BN PanelGrab-style) | Claim Stake (card) |
| `break(panels, s)` duration | Gives `break` an optional duration so panels repair after s seconds | Stage Break (card) |
| `rider(weapon:<melee/ranged/any>, next n hits OR s seconds): payload` | Eli's weapon attacks of that type add the payload, for the next n hits or for s seconds. One block covers "next 3 melee hits apply Bleed" and "ranged attacks pierce for 4s" | Whetstone, Tracer Rounds, Heavy Grip, Hexed Rounds, Guard Stance (cards) |
| `if_loadout(tech/magic >= n): payload` | Payload only happens if Eli has at least n items with that label equipped (armor, module, weapons; max 8) | Arc Conduit (card) |
| `per_loadout(tech/magic): payload` | Payload happens once per equipped item with that label (e.g. heal 6 per magic item) | Leyline Tap (card) |
| `chance(pct): payload` | Payload happens only pct% of the time. Mostly for weapons, so status procs stay light | Ember Wand (weapon) |
| `ignore_shield` | This hit's damage skips the target's shield and goes straight to HP | Mono Edge (weapon) |
| `pierce(n)` on `hitscan_row` | Lets a hitscan shot continue through n extra targets (like `projectile`'s pierce) | Needle Rifle (weapon) |
