# Children of the Apocalypse

A Project Zomboid (Build 42, single player) mod: a child companion whose
mind is an LLM. You talk to them in your own words ("This will be our home
now", "Best stay clear of the mall"), and they understand, remember, and act.

Written from scratch. It shares no code or assets with other NPC mods.

## Decisions so far

| Topic     | Choice |
|-----------|--------|
| NPC body  | Our own, built from scratch (spawning, walking, following, doors, saving) |
| LLM       | Through an adapter so the model can change; the Claude API comes first |
| Character | A kid the player looks after |

## Architecture

Project Zomboid's Lua has no network access, so the game and the LLM talk
through files in `~/Zomboid/Lua/`:

```
Game (Lua mod)                        Sidecar (Python, on the same PC)
 senses + events  ──► coa_out.jsonl ──►  agent loop: LLM + tool calls
 runs actions     ◄── coa_in.jsonl  ◄──  say / set_home / avoid_area / go_to ...
```

- **Lua = body and reflexes.** Following, pathfinding, doors, danger, and
  checks on a timer ("is the player near an area to avoid?"). The mod keeps
  working without the sidecar; the child just falls back to simple lines.
- **Sidecar = mind.** Works out what the player means, speaks in character,
  and keeps memory (facts, places, a summary of past talks).
- Rule: **nothing time-critical waits on the LLM.** The LLM decides what
  something means and what to say. Lua checks state on every tick.

## Layout

```
ChildrenOfApocalypse/     the mod (copy or symlink into ~/Zomboid/mods/)
  42/mod.info
  42/media/lua/client/    game-side code
  common/                 required by B42 (may stay empty)
sidecar/                  the Python "mind" (not written yet)
blender/                  .blend source files for models
```

## Status

Scaffold only.
