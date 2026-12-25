---
sidebar_position: 8
title: Clothes, backpack and inventory
---

# Clothes, backpack and inventory

You look after what your child wears and carries. It works the same for a son
and a daughter: the clothes in the game fit both.

## The inventory window

Open it with **Inventory** on the [child panel](child-panel.md), or
right-click next to the child and pick **Theo's things** (or Maya's).

- **Left: what they wear**, head to feet. The main places show a `-` when
  there is nothing there.
- **Right: what they carry**, food and drink first, then the rest. *in bag*
  marks what is in the backpack; *rotten*, *raw*, *closed*, *tainted
  water* and the like what they will not eat or drink; *torn* what is no good.
- **Bottom: the load**, out of what a child can carry.

| To | Do |
|---|---|
| Put something of yours on them | Drag it onto the left side. |
| Give them something | Drag it onto the right side. |
| Take something back | Double-click it on the right (or right-click, **Take**). |
| Put on clothes they carry | Double-click them on the right. |
| Take something off them | Double-click it on the left: it goes in their bag. Right-click, **Take**, to have it yourself. |
| Have them eat or drink that one now | Right-click, **Eat this now** / **Drink this now**. |
| Move things in or out of the backpack | Right-click, **Put in the bag** / **Move to the pockets**. |

You walk up to them first, from up to 3 tiles away. If they walk off while you
are dressing them, it stops: tell them to stay.

What new clothes replace goes in the bag, or stays in their pockets.

Your child always stays dressed: the last top and the last trousers, skirt or
dress do not come off, you put others on instead. Underwear and swimwear are
not part of this at all: not shown, and never given, put on or taken off.

## The backpack

Drag any bag you can wear (a school bag, a satchel, a fanny pack) onto the
left side. From then on:

- What you give goes in the bag first, and weighs less on them there.
- Next to them, their bag also shows in the **loot window**, like any
  container: drag things in and out, or loot all of it. Their pockets and
  clothes do not, so "Loot all" never undresses them.
- They eat and drink from the bag too. See [feeding](feeding.md).

Taking the bag back takes what is in it.

## How much they carry

8 at most (`maxLoad` in `COA/domain/Belongings.lua`), clothes and bag
included; what is worn or in a bag counts for less, as it does for you. You
say so when something is too heavy. Favorite items stay with you: unmark them
first.

## What they make of it

Your child knows what they are wearing and carrying, and notices when you
give, take or change something. They hear of it once you are done (3 seconds
after the last change), as one thing, so sorting a whole backpack is one
remark, in their own words, or none. Too scared, they wait until they are
calmer. With the sidecar off (or its budget
spent) they say nothing about it.
