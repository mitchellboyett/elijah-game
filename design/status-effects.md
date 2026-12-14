# Status effects (candidates)

Based on League of Legends' crowd-control and status types, adapted to the 8x4 board.
**Nothing here is decided yet.** Mitch marks each one Keep or Cut (also on the whiteboard).
Only kept statuses become building blocks in `effect-system.md`.

## Suggested ground rules
- Control effects stay short (0.5 to 2 seconds).
- After a control effect ends, the target gets a brief immunity, so nothing can be stun-locked.
- Bosses take reduced control (shorter durations).
- Every status shows an icon over the fighter, so it's always readable.

| Type | Status | How it works on the 8x4 board | Claude's take | Mitch's call |
|---|---|---|---|---|
| Movement | Root | Can't move; can still attack and play cards | Keep | |
| Movement | Slow | Waits longer between panel moves | Keep | |
| Movement | Ground | Can't dash or teleport (stops Clunk-style hops) | Keep | |
| Movement | Knockback | Pushed back 1+ panels; bonus damage if it slams into something | Keep | |
| Movement | Pull | Dragged 1+ panels toward the attacker | Keep | |
| Movement | Airborne | Launched: fully disabled ~0.5s; some cards only hit airborne targets | Maybe | |
| Movement | Charm | Every move it makes steps toward the caster | Maybe | |
| Movement | Fear | Moves away from the caster at random; can't attack | Maybe | |
| Actions | Stun | Can't move, attack or play cards | Keep | |
| Actions | Disarm | No weapon attacks; can still move and play cards | Keep | |
| Actions | Silence | Can't play cards; weapons still work | Keep | |
| Actions | Cripple | Weapons attack more slowly | Keep | |
| Actions | Blind | Ranged shots miss; melee still lands | Maybe | |
| Actions | Sleep | Fully disabled until hit; the waking hit deals bonus damage | Keep | |
| Actions | Drowsy | Slowed, then falls asleep unless cleansed | Maybe | |
| Actions | Polymorph | Turned into a critter: no weapons or cards, slowed | Cut | |
| Actions | Taunt | Must aim at the taunter or a decoy | Maybe | |
| Actions | Berserk | Attacks anything nearby, its allies and mystery crystals included | Maybe | |
| Actions | Suppression | Long, total lockdown from one source | Cut | |
| Actions | Stasis | Self-cast: invulnerable but frozen in place | Keep | |
| Actions | Nearsight | Hides enemy warnings or HP | Cut | |
| Damage over time | Burn | Damage every tick; a new hit refreshes it (built) | Keep | |
| Damage over time | Poison | Weaker ticks that stack | Keep | |
| Damage over time | Bleed | Takes damage every time it moves | Keep | |
| Weakness | Armor Break | Takes more damage from all hits for a while | Keep | |
| Weakness | Mark | The next hit deals bonus damage, then it's gone | Maybe | |
| Weakness | Grievous Wounds | Healing is cut in half | Keep | |
| Weakness | Freeze | Rooted in ice; a heavy hit shatters it for bonus damage | Maybe | |
| Boost | Shield | Absorbs damage before HP | Keep | |
| Boost | Haste | Moves and attacks faster | Keep | |
| Boost | Invulnerable | Ignores all hits (short) | Keep | |
| Boost | Unstoppable | Immune to control effects | Keep | |
| Boost | Tenacity | Control effects on you end sooner | Keep | |
| Boost | Stealth | Can't be hit by row shots; area hits still land | Maybe | |
| Boost | Regen | Heals a little every second | Keep | |
