---
sidebar_position: 2
title: Options
---

# Sidecar options

```bash
uv run coa-sidecar [--port PORT] [--echo] [--persona FILE]
                   [--data-dir DIR] [--no-memory]
                   [--events-per-hour N] [--remarks-per-hour N]
                   [--calls-per-day N]
```

| Option | Default | What it does |
|---|---|---|
| `--port PORT` | `7124` | The game's bridge port. The game serves it on 127.0.0.1 only. |
| `--echo` | off | The echo mind: answers pings, no LLM, nothing spent. |
| `--persona FILE` | `sidecar/persona/child.md` | Who the child is: his name, age, story, way of talking. See [the persona](persona.md). |
| `--data-dir DIR` | `$XDG_DATA_HOME/coa-sidecar` (usually `~/.local/share/coa-sidecar`) | Where his memories (one folder per save) and the day's LLM call count are kept. See [memory](memory.md). |
| `--no-memory` | off | Keep memories only while the sidecar runs; write nothing to disk (memories and the budget count). |
| `--events-per-hour N` | `4` | LLM calls he may start **himself** on something urgent (someone hurt, many zombies, ...) per in-game hour. See [the budget](budget.md). |
| `--remarks-per-hour N` | `2` | LLM calls he may start **himself** on what he notices (your wounds, your clothes, his needs, the weather, ...) per in-game hour, apart from the urgent ones. |
| `--calls-per-day N` | no cap | LLM calls per real-world day, **all** included (talking, reacting, folding memories). |

`uv run coa-sidecar --help` prints the same list.

## Examples

```bash
# a cheaper evening: he speaks up by himself at most once a game hour
uv run coa-sidecar --events-per-hour 1 --calls-per-day 100

# another child, kept apart from Theo's memories
uv run coa-sidecar --persona ~/maya.md --data-dir ~/.local/share/coa-maya

# try something without touching his memories
uv run coa-sidecar --no-memory
```

## The model

The mind uses **Claude Sonnet 5.5** at low effort (short, quick replies),
with prompt caching: his persona, the rules and his memories are cached, so
each line you say costs little. The model is set in
`sidecar/src/coa_sidecar/adapters/claude.py` (`MODEL`).
