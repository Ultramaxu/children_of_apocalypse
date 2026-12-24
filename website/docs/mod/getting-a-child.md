---
sidebar_position: 1
title: Getting a child
---

# Getting a child

For now the child arrives through the **debug panel**: right-click anywhere in
the world and choose **COA debug panel**, then **Spawn a son next to me** or
**Spawn a daughter next to me**. Your child appears beside you, dressed, and
follows you.

These pages say "he" for short; everything works the same for a daughter.

- **His name**: "Child" until the mind (the sidecar) tells the game his name
  from the persona (Theo for a son, Maya for a daughter, by default). It then shows in the chat log and on
  his body.
- **Saved with the game**: quit and load, and he is back where he was, with
  his orders, his mood, his places and house rules.
- **Left far behind**, he waits where he was, safe and unseen, and is back when you
  come near. The panel says he is too far away; **Bring here** on the
  [child panel](child-panel.md) puts him next to you.
- **One child per save.**

## If he dies

He dies the vanilla way: bitten, he turns into a zombie. He stays dead after a
reload. A save from before his death brings him back (with his memories); a
new child after it starts afresh.

## Sending him away

**Despawn** on the debug panel removes him (his memories in the sidecar stay).
Spawn a son again and it is the same child. Spawn a daughter instead and she
is a new child, with her own name and memories; his are kept aside.

## How your child looks

Child-sized, with clothes that fit, and never a beard. Until the mod has a
child's model of its own, sons and daughters share the game's male body.
A daughter has a female face on it, and her own skin, hair and voice. Size, hair and clothes are
[settings](tuning.md#the-body-childbodylua).

## His personality: templates

A template is how he behaves. **cautious_smart** is the default; **basic** is
a dead-simple child that just follows and stays, with no care for zombies.
**Switch template** on the debug panel swaps between them, keeping his orders
and mood. See [orders and danger](orders-and-danger.md) for what each does.
