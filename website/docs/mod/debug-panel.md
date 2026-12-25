---
sidebar_position: 10
title: The debug panel
---

# The debug panel

Right-click anywhere in the world and choose **COA debug panel**.

## Buttons

| Button | Does |
|---|---|
| **Spawn a son next to me** / **Spawn a daughter next to me** | Your child appears beside you and follows you. |
| **Follow me** / **Stay here** | His orders. |
| **Mark this spot** / **Go to mark** | Remembers the tile you stand on; sends him there (he stays when he arrives). |
| **Sit** / **Hide (crouch)** | His orders. |
| **Sleep (at home)** | Sends him to one of the beds in his home (none: a chair or a couch, else the floor), at any hour, tired or not. By day he sleeps 3 to 6 minutes. Away from home nothing happens, and the last error says why. Press it again for another try, maybe in another bed. |
| **Heal** | All his wounds are gone, and sickness, hunger and thirst with them. |
| **Hope: max** / **Hope: zero** | Sets his hope to 100 or 0 at once, and starts the day's limits over. |
| **Cry** | He cries at once, whatever his hope, unless he is in danger, asleep, or on his way somewhere (cautious_smart). |
| **Spawn mom (10 tiles away)** | His [mom](mom.md) is about 10 tiles from you, now. If she is somewhere else, she is moved; if she is dead, she is back, and he has not seen her yet (the hope he lost stays lost). If nobody knows yet who she is, the dice decide, for good: with a child from an earlier save, wait until the line below has her name. |
| **Say hello** | He says a line (checks his speech bubble). |
| **Switch template** | cautious_smart / basic, keeping his orders and mood. |
| **Ping mind** | Sends a ping to the sidecar (the echo mind answers "pong"). |
| **Despawn** | Removes him. |

## Status lines

```
pos 10214.5, 9733.5, 0   dist 2.1
cautious_smart: orders follow   activity -
posture stand   gait walk
health 1.00   state idle   tired 35
alert 12.3 (calm)   hope 50.0 (mid)   hardship 0.0 min (x1.00)
hope today: seen -2.0   pastimes +1.5   talk +4.0 -0.0   comfort +4.0
you: in sight   blood 0.00   drunk 0   wounds 0   bodies 0
mom: Dana, walking at 10480,9701,0 (268 tiles east)
mind: online
llm: events 1/4, remarks 0/2 this game hour, calls 37/unlimited today
llm cost: $0.0842 today, $0.0310 this session
```

- **tired**: 0 (rested) to 100, and whether he is asleep. The child panel shows it
  the other way round, as Energy.
- **alert**: with the tone of his remarks (`busy`: none now, in a fight or asleep).
- **hope**: with how it shows: `low`, `mid` or `high`. See [hope](home-life.md#hope).
- **hope today**: what this game day took and gave: zombies and dead bodies seen,
  reading and TV, what his mind made of your talks, and your comforting him.
- **you**: how you look to him: whether there is a clear line between you, the
  blood on you (0 to 1), how drunk you are (0 to 100), your open wounds (seen or
  not), and the dead bodies near him.
- **mom**: where his [mom](mom.md) really is, which he doesn't know: `none yet` (nobody has said who
  she is), `not placed yet` (with her house), `walking`, `walking (not loaded)` (where she was last), `dead`,
  or `lost` (the game doesn't have her any more), and what he has seen of her.
- **mind**: online while the sidecar is connected.
- **llm**: the [budget](../sidecar/budget.md), after the mind's first call.
- An `ERROR ...` line (in red) shows the last error in his code, also written
  to `console.txt`.
