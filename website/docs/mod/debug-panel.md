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
alert 12.3 (calm)   hope 50   hardship 0.0 min (x1.00)
you: in sight   blood 0.00   drunk 0   wounds 0   bodies 0
mind: online
llm: events 1/4, remarks 0/2 this game hour, calls 37/unlimited today
llm cost: $0.0842 today, $0.0310 this session
```

- **tired**: 0 (rested) to 100, and whether he is asleep. The child panel shows it
  the other way round, as Energy.
- **alert**: with the tone of his remarks (`busy`: none now, in a fight or asleep).
- **you**: how you look to him: whether there is a clear line between you, the
  blood on you (0 to 1), how drunk you are (0 to 100), your open wounds (seen or
  not), and the dead bodies near him.
- **mind**: online while the sidecar is connected.
- **llm**: the [budget](../sidecar/budget.md), after the mind's first call.
- An `ERROR ...` line (in red) shows the last error in his code, also written
  to `console.txt`.
