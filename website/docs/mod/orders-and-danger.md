---
sidebar_position: 4
title: Orders and danger
---

# Orders and danger

What he does depends on his orders and his template. Everything here is
**cautious_smart**, the default, unless it says **basic**.

## Following

- Walks after you from 3 tiles away, stops within 2; runs to catch up beyond
  8 tiles, walks again under 4.
- **Your lead on crouching**: you crouch, he crouches; you stand, he stands.
  Very scared (80+), he may not follow your lead now and then.
- **Windows**: he climbs after you through a window you used in the last 15
  seconds. Calm, only a safe one (no broken glass); very scared, any.
- **Getting unstuck**: stuck for 3 seconds, he tries other squares, three
  times, then says so and waits a moment.

## Staying and hiding

- **Stay here**: he stays within 3 tiles of the spot, hiding by a wall or some
  cover, and now and then does something: wanders a little, idles, or sits
  (no wandering while he hears or sees a zombie). A way that would take him
  out of the 3 tiles (around the house, outside) is not taken. **At home**,
  "stay" means he lives there: see [home life](home-life.md). Elsewhere, late at
  night and very tired, he [falls asleep there](home-life.md#getting-tired).
- **Hide**: he takes the best cover near the spot, crouched, and stays put.
- **Go to mark** (debug panel only, for now): he walks to the spot you marked
  and stays there.

## Zombies

- **A zombie close** (6 tiles): he gets away **at a run, quietly**, to the
  spot nearest you (or his anchor: his spot when staying, his home) that is
  out of its reach (10 tiles), never more than 10 tiles from you. Once it is
  that far he goes back to what he was doing.
- **A fight while following** (a zombie within reach): he gets away; if one
  targets him he gets away elsewhere, or takes cover where he is if it is
  farther; while zombies are near you he **watches the fight** from where he
  is, crouched, facing you, looking behind him now and then.
- **Safe again**: the mind hears how it went and he may say something about
  it, or not (with the sidecar off, a line of his own half the time).
- **Hurt by a zombie**: there is a 5% chance he bolts, sprinting somewhere
  nearby, for as long as he is very scared.
- **Very scared while staying or hiding**, with home within 40 tiles: he runs
  home.

His **alert** rises with each zombie he sees (and stays up for a while after
he loses sight of it) and jumps when he is hurt; thunder raises
it some too, dead bodies do not. It decays slowly when high and quickly when low. Time spent very scared wears him down: sightings rattle
him a little less.

## The basic template

Follows you (mirroring your stance, through any window you used), stays put,
sits, hides, goes places. No care for zombies, cover or noise.
