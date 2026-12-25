---
sidebar_position: 5
title: The budget
---

# The LLM budget

Every LLM call costs money. The budget keeps the child from spending freely:

| Kind of call | Capped by |
|---|---|
| **Events**: he reacts to something that happened (zombies, someone hurt, you coming back, ...). See [what wakes him](../mod/what-wakes-him.md). | `--events-per-hour` (default **4** per in-game hour), and the day's cap. |
| **Remarks**: he comments on [what he notices](../mod/what-wakes-him.md#what-he-notices) (your wounds, blood or clothes, his needs, the weather, ...). | `--remarks-per-hour` (default **2** per in-game hour), and the day's cap. |
| **Talk**: you said something to him. | The day's cap only. |
| **Upkeep**: folding his memories. | Never refused (memories must not be lost), but counted. |

Small talk (your weapon, your clothes, the weather, how he slept, his own thoughts) leaves the hour's last remark
for what matters. Events and remarks are counted apart: however much he remarks on, the urgent
calls are still there when someone gets hurt.

The day's cap is **off** unless you set one with `--calls-per-day`. It counts every call made on
this real-world day, in every save. It is kept in
`~/.local/share/coa-sidecar/budget.json`, so restarting the sidecar does not
reset it. The in-game hour's counts are kept only while the sidecar runs.

## Over the budget

- An **event** or a **remark** over its cap: no call; the game has him say one of his own
  built-in lines for it instead, where there is one (the log says `budget: no
  call for this event`, or `remark`).
- **Talking** over the day's cap: he says he is too tired to talk ("I'm so
  tired... Can we talk tomorrow?"), without a call.

## Seeing where it stands

The game's [debug panel](../mod/debug-panel.md) shows, after each call:

```
llm: events 1/4, remarks 0/2 this game hour, calls 37/unlimited today
llm cost: $0.0842 today, $0.0310 this session
```

The sidecar's log shows each call's tokens and cost too.
