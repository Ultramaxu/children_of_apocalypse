---
sidebar_position: 1
title: Running it
---

# Running the sidecar

The sidecar is the child's mind. It runs in a terminal beside the game:

```bash
cd sidecar
uv run coa-sidecar
```

It prints what it is and where it looks for the game:

```
coa-sidecar: claude-sonnet-5-5 mind, memories in ~/.local/share/coa-sidecar,
budget 4 event call(s) and 2 remark call(s) per game hour, unlimited calls per day, game at 127.0.0.1:7124 (Ctrl+C to stop)
```

Stop it with **Ctrl+C**.

## Start order does not matter

- **Sidecar first**: it waits for the game, retrying every 1, 2, 4, 8, then
  10 seconds, and says `game not reachable` once.
- **Game first**: when the sidecar connects it asks the game for the `hello`
  it missed (which save, how old it is, your character's name), then loads
  that save's memories.
- **Restart it any time** mid-game: nothing is lost. The open conversation is
  saved after every exchange, and folded into a memory when it starts again.

While it runs, the child counts the mind as **online**. Offline (sidecar
stopped, or crashed), he keeps doing everything except speak in his own words:
he answers with short lines of his own ("Huh?") and reacts with built-in lines.

## What it prints

Every event from the game, every command it sends, and every LLM call with
its tokens and cost:

```
event 41 player_said {'text': 'This is our home now.', 'state': {...}}
llm talk: in 412 (+3105 cached, 0 written) out 61, $0.0021, total $0.0140
command 12 say {'text': 'Okay... home.'}
command 13 set_home {'name': 'the yellow house', 'x': 10214, 'y': 9733, 'z': 0}
memory: remembered 'This yellow house is our home now.'
```

Lines starting with `memory:` and `budget:` tell you what it kept and when
it held back a call.

## A mind without an LLM

```bash
uv run coa-sidecar --echo
```

The echo mind answers pings ("pong" from the debug panel's **Ping mind**) and
greets the child. It is for checking the bridge without spending anything.

See [all options](options.md).
