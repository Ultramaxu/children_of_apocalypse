---
sidebar_position: 3
title: The persona
---

# The persona

The persona file says who the child is. The default is
`sidecar/persona/child.md`: **Theo** (a son) or **Maya** (a daughter), ten, found hiding in a laundromat three
weeks after the world ended. Write your own and pass it with
`--persona FILE`.

## What goes in it

Plain Markdown, written to the child ("You are..."): his name and age, what
happened to him, how he comes across, what is underneath, how he talks. The
default has sections for each; keep them short and concrete.

**His name** is taken from the line `Your name is <Name>.`: the game shows
it, gives it to his body, and writes it in the chat log. Keep that line. A
name written there is used for a son and a daughter alike; with
`{child_name}` each has their own.

## Placeholders

These are filled from the game when it starts (once per game session):

| Placeholder | Becomes | When the game does not know |
|---|---|---|
| `{town}` | The town where this save started (the nearest spawn region) | `a small town` |
| `{player_first_name}` | Your character's first name | `the adult` |
| `{player_name}` | Your character's full name | `the adult` |
| `{child_name}` | `Theo` for a son, `Maya` for a daughter | `Theo` |
| `{boy_or_girl}` | `boy` or `girl`, as you chose in the game | `boy` |

An unknown `{placeholder}` is left as it is.

## Notes for people

HTML comments are for whoever edits the persona and are never sent to the
model:

```markdown
<!-- {town}: where the save started -->
You were at your aunt's in {town} when it started.
```

## How it is used

The persona opens every conversation, followed by the rules of the game (how
to use his tools, what the game state means) and his memories. Changing the
persona file takes effect the next time the sidecar starts.
