# Phase 1 spike: the NPC body

Question: what game object is the child's body? Tested on B42.23, single
player, Linux, with ZombieBuddy 2.3.4 for Java patches.

## Option B: an `IsoPlayer` marked as NPC (tested, works)

```lua
local npc = IsoPlayer.new(getCell(), SurvivorFactory.CreateSurvivor(), x, y, z)
npc:setNpc(true)
npc:setSceneCulled(false)
coaNpcRegister(npc)   -- Java: draw it (see below)
```

The constructor adds the NPC to the cell's object list and its square, so the
engine updates it every frame. Vanilla already has NPC groundwork: `isNpc()`
checks in `IsoPlayer`, the pathfinders and combat, and an `AIComponent` with
`AIBrainPlayerControlVars` (a stub that copies `running`/`justMoved` and
attack flags onto the NPC every frame). B42 animals (`IsoAnimal`) are also
`IsoPlayer` subclasses driven by AI.

### What works

- Dies the vanilla way: bitten, he died and rose as a zombie. Vanilla's
  `IsoPlayer.OnDeath` only runs the "you died" parts for local players.

- Follows, runs when far behind, takes stairs (now `COA/domain/Child.lua`
  with the PZ adapters in `COA/adapters/`).

- Survives save and load with position and injuries (`NpcStore.java`).
- The game takes him out of the world with the area he is in, once the player is
  far enough (`IsoChunk.removeFromWorld`). `PZBody:keepIfLost` then keeps him in
  `NpcStore`'s pending bodies: saved with the game, rebuilt when the player is
  near, or next to them with **Bring here** (`PZBody:bringNearPlayer`).

- Spawns with a body (random survivor: skin, hair; no clothes yet).
- Walks along paths with the normal walk animation.
- Opens doors and climbs over fences on its own (vanilla pathfinding).
- Zombies target it, and it plays the push-back reaction.

### What it took

1. **Rendering (Java patch).** In single player B42 draws only the players in
   `IsoPlayer.players` (`FBORenderCell.renderPlayers`). Our NPC is not in that
   array, so it was invisible. `Patches.RenderNpcs` calls the private
   `FBORenderCell.renderPlayer(index, npc)` for each registered NPC right
   after the vanilla players.
2. **Movement: run the pathfinder inside the NPC's update.** A player moves by
   the root motion of its walk animation, applied by
   `PathFindBehavior2.update()` only when the animation updated this frame.
   Calling it from Lua `OnTick` leaves the NPC walking on the spot. Vanilla
   timed actions run inside the character's update, so
   `ISTimedActionQueue.add(ISWalkToTimedAction:new(npc, square))` just works.

### Open questions

- Saving and loading: vanilla does not save the NPC (it vanished on reload,
  no duplicate). `NpcStore.java` saves it with the game's own
  `IsoPlayer.save` into `coa_npcs.json` (was `coa_npcs.bin`; docs/records.md) in the save folder on `OnSave`, and
  rebuilds it on game start like a multiplayer client builds a remote player
  (`new IsoPlayer(cell)` + `load`). Tested: after quit and reload he is
  back once, in the same spot, with his injuries.
- Running when far behind (`AIBrainPlayerControlVars.running`, set with
  `coaNpcSetRunning`).
- Stairs, windows, getting unstuck: not tested yet.
- Right-click "medical check" on the NPC shows up but does nothing.
- The NPC has `playerIndex` 0, the same as the real player. Found so far:
  `IsoPlayer.updateLOS` set every character's alpha for viewer 0 from the
  NPC's line of sight, which made the player invisible when the NPC could not
  see them (another floor). Patched: NPCs skip `updateLOS`. But `updateLOS`
  is also where zombies spot a player (`TestZombieSpotPlayer`), so NPCs run
  `Npcs.zombiesSpot` instead: zombies on the same floor within 40 tiles that
  are close or have a clear line of sight get vanilla's spotting test. Also
  found: `updateInternal2` calls several key handlers without an `isNpc()`
  check (`updateSneakKey`, `updateUseKey`, three debug keys,
  `updateCursorVisibility`), so the NPC crouched when the player did. NPCs
  skip them. Watch for more per-player-index code (UI, sound, lighting).
- Decided: he takes harm from every damage source, zombies included, so no
  `setZombiesDontAttack`.

## Option A: a zombie as the body

Not prototyped. Option B already covers the hard parts (human animations,
doors, fences, pathfinding) with two small fixes, so A was not needed.

## Dev tooling built along the way

- `java/build.sh`: builds the Java half (needs JDK 25).
- Dev server: `DevServer.java` + `COA_Dev.lua`. With `~/Zomboid/coa_dev_server`
  present, `tools/pzlua 'return getPlayer():getX()'` runs Lua in the live game
  (on the Lua thread, one request per tick). 127.0.0.1 only.
- `coaDevField(obj, "name")` reads any Java field from Lua.
- Right-click in the world, "COA debug panel": spawn, walk, follow, stop,
  despawn, with live status.

## Gotchas

- Reloading a save does not reload Lua in `media/lua/shared/` (the domain and
  app layers) or pick up new Lua files: restart the game for those. Changes to
  existing `client/` files are picked up by loading the save again.

- Java state outlives a game: back to the menu and into another save keeps
  the JVM. NPCs from the first save were still registered and got saved into
  the second. `NpcStore.loadAll` now starts from scratch, and `saveAll` only
  writes NPCs in the current world.

- ZombieBuddy inlines patch code into the game class: everything a patch calls
  must be `public`, and patch bodies need try/catch (an exception there breaks
  the patched game method every frame).
- ZombieBuddy asks to approve the jar again after every rebuild.
- The game pauses when its window loses focus (an option); with it on, the
  NPC only moves while the window is focused.
- Kahlua (the game's Lua) has no `math.random`, `table.maxn` or `table.pack`. The
  domain gets randomness injected (`ZombRandFloat` in the game). The tests run
  standard Lua 5.1, so they cannot catch such gaps: check new library calls
  in the game (`tools/pzlua`).
