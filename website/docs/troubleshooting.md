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
| The sidecar says `game not reachable` | The game is not running, not in a save yet, or the Java half did not load (above). It keeps retrying. |
| He answers "Huh?" to everything | The mind is offline: start the sidecar. The debug panel says `mind: online` once it is connected. |
| "I'm so tired... Can we talk tomorrow?" | The day's LLM budget is spent (`budget:` lines in the sidecar's log). Raise `--calls-per-day`, or wait for tomorrow. |
| He reacts with his own short lines, not his words, while the sidecar runs | The events budget for this game hour is spent. Raise `--events-per-hour`. |
| He does not know the place you mean | He picks from the building you are in, recent buildings, and your map notes: put a map note on it. |
| A reply never came | Look for `command_dropped` in the sidecar's log: a command that waited over 10 seconds while the game ran is dropped. (Time in the pause menu does not count.) |
| The sidecar cannot reach Claude | Check your credentials (`ant auth login`, or `ANTHROPIC_API_KEY`). Meanwhile he says "Huh? Sorry, I wasn't listening." |

## For developers

- Specs: `lua5.1 tests/run.lua`, `cd sidecar && uv run pytest`,
  `java/build.sh test`.
- A Lua console into the running game: create `~/Zomboid/coa_dev_server`,
  restart the game, then `tools/pzlua 'return getPlayer():getX()'`.
