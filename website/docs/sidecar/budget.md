---
sidebar_position: 5
title: The budget
---

# The LLM budget

Every LLM call costs money. The budget keeps the child from spending freely:

| Kind of call | Capped by |
|---|---|
| **Events**: he reacts to something that happened (zombies, someone hurt, you coming back, ...). See [what wakes him](../mod/what-wakes-him.md). | `--events-per-hour` (default **4** per in-game hour), and the day's cap. |
| **Talk**: you said something to him. | The day's cap only. |
| **Upkeep**: folding his memories. | Never refused (memories must not be lost), but counted. |

The day's cap, `--calls-per-day` (default **300**), counts every call made on
this real-world day, in every save. It is kept in
`~/.local/share/coa-sidecar/budget.json`, so restarting the sidecar does not
reset it. The in-game hour's count is kept only while the sidecar runs.

## Over the budget

- An **event** over its cap: no call; the game has him say one of his own
  built-in lines for it instead (the log says `budget: no call for this event`).
- **Talking** over the day's cap: he says he is too tired to talk ("I'm so
  tired... Can we talk tomorrow?"), without a call.

## Seeing where it stands

The game's [debug panel](../mod/debug-panel.md) shows, after each call:

```
llm: events 1/4 this game hour, calls 37/300 today
llm cost: $0.0842 today, $0.0310 this session
```

The sidecar's log shows each call's tokens and cost too.
