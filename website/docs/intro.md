---
slug: /
sidebar_position: 1
title: Introduction
---

# Children of the Apocalypse

A Project Zomboid (Build 42, single player) mod: a child companion whose mind
is an LLM. You talk to him in your own words ("This is our home now", "Best
stay clear of the mall", "No TV after 10 pm"), and he understands, remembers,
and acts on it, in character.

## Two halves

| Part | What it does | Runs |
|---|---|---|
| **The mod** (Lua + a small Java half) | His body and reflexes: following you, doors and windows, getting away from zombies, staying and hiding, life at home, eating and drinking, his house rules and places. | In the game. |
| **The sidecar** (Python) | His mind: what you mean, what he says, what he remembers. It talks to Claude. | Beside the game, on the same PC, in a terminal. |

```
Game (Lua mod + Java bridge)               Sidecar (Python, same PC)
 what happens  ──►  GET /events  (long-poll)  ──►  the mind: Claude + tools
 what he does  ◄──  POST /commands            ◄──  say / follow / set_home ...
```

The game never waits for the mind. Without the sidecar the child still
follows, flees, hides, lives at home and eats; he just answers with short
lines of his own instead of his own words.

## Where to start

1. [Install](installation.md) the mod, its Java half, and the sidecar.
2. [Run the sidecar](sidecar/running.md) and [get a child](mod/getting-a-child.md).
3. Open the [child panel](mod/child-panel.md) and [talk to him](mod/talking.md).
