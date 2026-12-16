# Status effects (decided)

Mitch picked these from a League of Legends-inspired list, plus **Radiation** (his own idea).
These are the only statuses content may use. New ones need Mitch's OK.

## Ground rules (proposed)
- Control effects stay short (0.5 to 2 seconds), with deliberate exceptions on specific cards
  (e.g. Flashbang's 3s Blind, Battery RAM's 3s Root).
- After a control effect ends, the target gets a brief immunity, so nothing can be stun-locked.
- Bosses take reduced control (shorter durations).
- Every status shows an icon over the fighter, so it's always readable.

## Kept (26)

| Type | Status | How it works on the 8x4 board | Building block |
|---|---|---|---|
| Movement | Root | Can't move; can still attack and play Skills | `status:root(s)` |
| Movement | Slow | Waits longer between panel moves | `status:slow(pct, s)` |
| Movement | Ground | Can't dash or teleport | `status:ground(s)` |
| Movement | Knockback | Pushed back 1+ panels; bonus damage if it slams into something | `knockback(n, slam_dmg)` |
| Movement | Pull | Dragged 1+ panels toward the attacker | `pull(n)` |
| Actions | Stun | Can't move, attack or play Skills | `status:stun(s)` |
| Actions | Disarm | No weapon attacks; can still move and play Skills | `status:disarm(s)` |
| Actions | Silence | Can't play Skills; weapons still work. Enemies don't use Skills (unless one is designed to), so Silence mostly targets Eli; use Disarm on enemies | `status:silence(s)` |
| Actions | Blind | Ranged shots miss; melee still lands | `status:blind(s)` |
| Actions | Cripple | Weapons attack more slowly | `status:cripple(pct, s)` |
| Actions | Sleep | Fully disabled until hit (max 2s, decided); the waking hit deals bonus damage | `status:sleep(s, wake_bonus)` |
| Actions | Berserk | Attacks anything nearby, its allies and mystery crystals included | `status:berserk(s)` |
| Damage over time | Burn | Damage every tick; a new hit refreshes it (built) | `status:burn(dmg, tick, s)` |
| Damage over time | Poison | Weaker ticks that stack | `status:poison(dmg, tick, s, max_stacks)` |
| Damage over time | Bleed | Takes damage every time it moves | `status:bleed(dmg_per_move, s)` |
| Damage over time | Radiation | Stacking ticks, weaker and longer than poison. If the target dies while irradiated, it explodes: damage + Radiation to everyone on the 8 panels around it | `status:radiation(dmg, tick, s, max_stacks, blast_dmg)` |
| Weakness | Armor Break | Takes more damage from all hits for a while | `status:armor_break(pct, s)` |
| Weakness | Mark | The next direct hit deals bonus damage, then it's gone. Damage-over-time ticks (Burn, Poison, Bleed, Radiation) never trigger or use up a Mark | `status:mark(bonus)` |
| Weakness | Grievous Wounds | Healing is cut in half | `status:grievous(s)` |
| Weakness | Freeze | Rooted in ice; a **heavy hit** shatters it for bonus damage. Heavy hit (decided) = any melee attack on a frozen target; works both ways (Eli's melee on frozen enemies, enemy melee on a frozen Eli) | `status:freeze(s, shatter_dmg)` |
| Boost | Shield | Absorbs damage before HP | `shield(n, s)` |
| Boost | Invulnerable | Ignores all hits (short) | `invuln(s)` |
| Boost | Unstoppable | Immune to control effects | `status:unstoppable(s)` |
| Boost | Tenacity | Control effects on you end sooner | `stat: tenacity(pct)` |
| Boost | Stealth | Can't be hit by row shots; area hits still land | `status:stealth(s)` |
| Boost | Regen | Heals a little every second | `status:regen(hp, tick, s)` |

## Radiation details (decided)
- Stacks like Poison, but each tick does less damage and it lasts longer.
- If an irradiated fighter dies, it explodes, damaging **everyone** on the 8 panels around it,
  Eli included, and applying Radiation to everyone the blast hits.
- Blasts can chain: a blast can kill another irradiated fighter, which then explodes too.
- Like any damage, a blast destroys a mystery crystal on a nearby panel.
- Enemies can irradiate Eli. If Eli dies while irradiated, he explodes and the run is over
  (no extra effect; it's a game over like any other).

## Cut

Airborne, Charm, Fear, Drowsy, Polymorph, Taunt, Suppression, Stasis, Nearsight, Haste.

Haste was a Keep suggestion that ended up unticked; listed as cut until Mitch says otherwise.
