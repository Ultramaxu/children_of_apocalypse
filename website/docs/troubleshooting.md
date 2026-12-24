---
sidebar_position: 99
title: Troubleshooting
---

# Troubleshooting

## Where to look

- **The game**: `~/Zomboid/console.txt`. The mod's lines start with `[COA]`,
  `[COA-Child]`, `[COA-Bridge]`, `[COA-Places]`, `[COA-Feed]`, `[COA-Java]`.
- **The sidecar**: the terminal it runs in.
- **The debug panel**: its status lines and the last error (in red).

## Common problems

| You see | Why, and what to do |
|---|---|
| `[COA] Java half not loaded` in console.txt | ZombieBuddy is missing or disabled, the launch option `-javaagent:ZombieBuddy.jar --` is missing, or its approval of the mod's jar is pending. After rebuilding the jar, restart the game fully and approve it again. |
| A box: "... is not fully running" | The same as above: the Java half did not load. |
| A box: "Theo couldn't be loaded" (or Maya) | The game could not rebuild your child from the save. They stay in the save, and it tries again at each load. Look for `rebuilding an NPC failed` in console.txt, and don't spawn a new child meanwhile: you would end up with both. |
| A box: "The file with your child in this save can't be read" | `coa_npcs.json` in the save folder is damaged, or from a newer version of the mod (then update the mod); console.txt says where it does not fit (`reading NPCs failed`). It is left alone, and no child is saved in that game. |
| The child is stuck, or you can't find him | **Bring here** on the child panel. |
| Red text: "... couldn't be brought here" | Look for `[COA-Java]` and `[COA-Child]` in console.txt. He is still where he was, or waits in the save. |
| Red text: "... couldn't be saved" | Look for `[COA-Java]` in console.txt. The last good copy of your child stays in the save. |
| Red text: "...'s mind and the mod don't match" | The mod and the sidecar are of different versions. Update both, build the jar again (`java/build.sh`), and restart the game and the sidecar. console.txt says what did not fit. |
| Red text: "Something went wrong in ...'s mind" | The sidecar failed on something the game told it, skipped it and went on. The sidecar's window says where (`could not take ...`). |
| Red text: "...'s memories couldn't be saved" | The sidecar could not write its file: is the disk full? It tries again after each talk. console.txt says why. |
| The sidecar says `game not reachable` | The game is not running, not in a save yet, or the Java half did not load (above). It keeps retrying. |
| He answers "Huh?" to everything | The mind is offline: start the sidecar. The debug panel says `mind: online` once it is connected. |
| "I'm so tired... Can we talk tomorrow?" | The day's LLM budget is spent (`budget:` lines in the sidecar's log). Raise `--calls-per-day` or leave it out, or wait for tomorrow. |
| He reacts with his own short lines, not his words, while the sidecar runs | The budget for this game hour is spent. Raise `--events-per-hour` (urgent things) or `--remarks-per-hour` (what he notices). |
| He does not know the place you mean | He picks from the building you are in, recent buildings, and your map notes: put a map note on it. |
| A reply never came | Look for `command_dropped` in the sidecar's log: a command that waited over 10 seconds while the game ran is dropped. (Time in the pause menu does not count.) |
| A box: "Theo's memories can't be read" (or Maya's), and the child forgot everything | The save's `memory.json` is damaged, or from a newer sidecar (then update it). console.txt and the sidecar's window say what does not fit; repair it, then restart the sidecar. The file is left alone, so the memories come back once it can be read, but what you talk about meanwhile is not kept. |
| The sidecar cannot reach Claude | Check your credentials (`ant auth login`, or `ANTHROPIC_API_KEY`). Meanwhile he says "Huh? Sorry, I wasn't listening." |

## For developers

- Specs: `lua5.1 tests/run.lua`, `tools/kahlua.sh` (the same on the game's own Lua),
  `cd sidecar && uv run pytest`,
  `java/build.sh test`.
- A Lua console into the running game: create `~/Zomboid/coa_dev_server`,
  restart the game, then `tools/pzlua 'return getPlayer():getX()'`.
