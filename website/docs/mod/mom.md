---
title: Finding mom
---

# Finding mom

:::warning Spoilers
This page tells what happens to the child's mom. Your child doesn't know.
:::

Your child has a mom, and she is somewhere. He (or she) knows her name, her hair, what
she was wearing, and roughly where the house is that she was staying in. Ask: "What does
your mom look like?", "Where was she?"

She is a real zombie in your world, one of her own: always the same one, with those
clothes and that hair. The game keeps her when you walk away, save and load.

## Who she is

With a **new child**, she is picked when the child appears: a name, her hair, her clothes, and a home
nobody has been in, 150 to 400 tiles from you (farther if there is none).

With a **child from an earlier save**, the mind reads his memories first, so that she is the
mom he told you about: her name, her hair, what she wore. It takes one LLM call, once. With
the sidecar off she stays undecided until it runs.

She is put in that house the first time you come near enough for the game to load it.
From then on she walks, hears and hunts like any other zombie, so she may not be there
any more when you go in.

## When he sees her

The first time, from up to 12 tiles away and with a clear line between them:

- He **freezes** for 5 seconds, staring at her and muttering ("No... no, it's not possible."). He
  doesn't run and doesn't follow you. Being hurt, or a zombie within 3 tiles, ends it at once.
- Then he can move again. He tells you, in his own words, and runs from her as from any other zombie.
- It costs him **30 [hope](home-life.md#hope)**, and he cries as soon as he is safe.

## When she dies

If he **sees it happen, or finds her body**, it costs him **50 hope**, once, and he cries as
soon as he is safe. His mind knows whether you did it.

If you kill her where he can't see, he doesn't know. Whether you tell him is up to you: words
alone cost him 5 at most.

All of this needs the cautious_smart template, the default one.
