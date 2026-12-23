---
sidebar_position: 4
title: Memory
---

# Memory

The child remembers **per save**: each save has its own child, with his own
memories, kept by the sidecar in

```
~/.local/share/coa-sidecar/saves/<save id>/memory.json
```

(under `--data-dir`, if you set it). The save id is made by the mod the first
time, and kept in the save.

## What he remembers

| Kind | What | Where it comes from |
|---|---|---|
| **Facts** | Things he chose to keep: plans and goals, promises, names, what happened, what you told him about yourself. | He calls his `remember` tool while talking ("You said your sister is called Anna"). |
| **Episodes** | Each closed conversation, folded into a few sentences in his own words. | When a conversation closes (after 40 exchanges, another save, his death), it is folded by one LLM call. |
| **The last lines** | The last 6 lines of the previous conversation, word for word, so the next one picks up where you left off. | Kept when a conversation is folded. |
| **Long ago** | When more than 12 episodes pile up, the oldest fold into one "long ago" summary (the last 6 stay as they are). | One LLM call. |

His memories open each conversation (and are cached, so they cost little).

## It stays in step with the save

- **Restarting** the game or the sidecar loses nothing.
- **Loading an older save** forgets what happened after it: that future never
  happened for this child. ("memory: an older save; forgot 3 thing(s) from
  after it" in the sidecar's log.) A long-ago summary that knew too much is
  rebuilt from the episodes before the save.
- **His death** is remembered with the save. A save from before it brings him
  back with his memories. A new child after it starts afresh; the old memory
  is kept aside, as `memory-<time>.json`.

## Places and house rules are in the save

His home, the areas to avoid and the house rules are kept **in the game's
save**, not by the sidecar, so they hold with the sidecar off and always match
the save you loaded. See [places](../mod/places.md) and [house rules](../mod/home-life.md#house-rules).

## Starting over

Stop the sidecar and delete (or move) that save's folder under
`saves/`. To keep nothing at all, run with `--no-memory`.
