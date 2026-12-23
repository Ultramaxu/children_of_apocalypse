---
sidebar_position: 9
title: What wakes him
---

# What wakes him

Some things happening in the game are worth a thought of his own: the game
tells the mind, which may have him say something (an LLM call, within the
[budget](../sidecar/budget.md)). With the sidecar off, or the budget spent, he
says a line of his own instead, where there is one.

| What happens | When exactly | His own line (no mind) |
|---|---|---|
| **Many zombies** | More than 10 within 20 tiles of him; again only once they are down to 5. | "There's so many of them..." |
| **You are hurt** | You lose 5 or more health; at most once a minute. | "Are you okay?!" |
| **He is hurt** | He loses 5 or more health (by a zombie, or something else); at most once a minute. | "Ow! It hurts!" |
| **You come back** | You were more than 40 tiles away for 2+ game hours, and come within 10. | "You came back!" |
| **Safe again** | A fight or a flight from zombies is over. | "Is it over?" (half the time) |
| **An area to avoid** | He comes into one (once per visit). | "We said we'd stay away from the mall." |
| **Caught breaking a house rule** | You see him (within 6 tiles). | "I wasn't doing anything!" |

The mind may also decide nothing needs saying.

## What he notices

Smaller things he only remarks on when he is calm enough. His **alert** decides
whether he says anything, and in which tone: below 25 he is calm (curious, a
joke), from 25 uneasy (short, quiet), from 50 scared (only what matters), and
from 80 he says nothing. In a fight, running away or asleep, nothing either.

| What he notices | When exactly | Calm / uneasy / scared | His own line (no mind) |
|---|---|---|---|
| **You are armed** | A weapon in your hands he does not know, or has not seen for 30 minutes. | 60% / 80% / 30% | "Do you know how to use that?", "Is something out there?", "Please don't miss." |
| **Your clothes** | You put something on, or took off a hat, a mask or a bag. | 70% / 30% / waits | "You look different." |
| **You gave, took or changed his things** | Anything, clothes and bag too: once, 3 seconds after the last change. See [inventory](inventory.md). | always / always / waits | None: only the mind reacts to it. |

He has to see you for the first two: within 10 tiles, on the same floor, with
nothing in between. When he waits, he speaks once he is calmer, or forgets it
after a minute (his own things: 5 minutes). For the first two he also waits
until 90 seconds after his last remark on any of these.

The mind also knows what you wear and hold, as he last saw you, when you talk.

The mind's calls for these have a [budget](../sidecar/budget.md) of their own (2
per game hour), so they never use up the ones for urgent things.

All the numbers are settings: see [tuning](tuning.md).
