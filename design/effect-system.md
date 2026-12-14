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

## Proposed blocks
Agents add new block ideas here, with the item that needs them. Mitch decides which get built.

| Block | Meaning | Needed by |
|---|---|---|
| `steal_panels(panels, s)` | Like `steal_columns`, but claims single panels instead of whole columns (BN PanelGrab-style) | Claim Stake (card) |
| `crack` rules | Not a new block, but `crack` needs defined behavior. Proposal: a cracked panel breaks when a fighter steps off it | Fault Line (card) |
| `terrain(poison, ...)` rules | Not a new block; poison terrain needs a defined effect. Proposal: applies `status:poison(2, 1s, 3s, 3)` each second a fighter stands on it | Toxic Spill (card) |
| `break(panels, s)` duration | Gives `break` an optional duration so panels repair after s seconds | Stage Break (card) |
