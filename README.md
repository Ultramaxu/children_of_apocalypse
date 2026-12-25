# Children of the Apocalypse

A Project Zomboid (Build 42, single player) mod: a child companion whose
mind is an LLM. You talk to them in your own words ("This will be our home
now", "Best stay clear of the mall"), and they understand, remember, and act.

Written from scratch. It shares no code or assets with other NPC mods.
The daughter's body mesh (`GirlBody.x`) is made from the game's own two bodies
by `tools/make_girl_body.py`, until there is a child's mesh of our own. The clips of
crying and comforting (`anims_X/Bob/Bob_COA_*.x`) are made from the game's idle clip by
`tools/make_comfort_clips.py`.

**Reviewing or maintaining it:** start with [Reviewing this code](#reviewing-this-code).

**How to install and play:** the docs site in [`website/`](website/) (`cd website && npm install && npm start`).

## Decisions so far

| Topic     | Choice |
|-----------|--------|
| NPC body  | Our own, built from scratch (spawning, walking, following, doors, saving) |
| LLM       | Through an adapter so the model can change; the Claude API comes first |
| Character | A kid the player looks after |
| Harm      | He takes harm from every damage source (zombies included); his injuries persist |

## Architecture

Project Zomboid's Lua has no network access, but the mod's Java half does:
it serves a small bridge on 127.0.0.1 that the sidecar polls
([docs/protocol.md](docs/protocol.md)):

```
Game (Lua mod + Java bridge)               Sidecar (Python, on the same PC)
 senses + events  ──► GET /events (long-poll) ──►  agent loop: LLM + tool calls
 runs actions     ◄── POST /commands         ◄──  say / follow / stay / go_to ...
```

- **Lua = body and reflexes.** Following, pathfinding, doors, danger, and
  checks on a timer ("is the player near an area to avoid?"). The mod keeps
  working without the sidecar; the child just falls back to simple lines.
- **Sidecar = mind.** Works out what the player means, speaks in character,
  and keeps memory (facts, places, a summary of past talks).
- Rule: **nothing time-critical waits on the LLM.** The LLM decides what
  something means and what to say. Lua checks state on every tick.

## Code structure (hexagonal, test-first)

The child's logic is pure Lua that never calls the game, so it is written
test-first and runs outside Project Zomboid:

```
media/lua/shared/COA/domain/   the child's decisions: orders + world snapshot -> intent
  Child.lua                    his orders and state; a behaviour decides
  behaviors/Base.lua           the basic child (the default) and the hooks
  behaviors/CautiousSmart.lua  a template: its settings, lines and tree; overrides
                               only what it changes
  behaviors/cautious_smart/    its parts: Reflexes, Following, Staying, HomeLife,
                               Obedience (methods mixed into the template)
  HouseRules.lua, Places.lua,  what he knows: house rules, places, what wakes
  Wakeups.lua, Mood.lua        the mind, his mood
  Belongings.lua               what he wears and carries: slots, bag, load, news
  Senses.lua, senses/          what he notices (your wounds, blood and clothes, his
                               needs, the weather, ...), and whether his alert lets
                               him remark on it; Sight.lua: what he can see
  FirstAid.lua, behaviors/Care.lua  bandaging the player, holding still for them
  Finding.lua, behaviors/Search.lua  looking for something in the house
  Television.lua               the TVs: their channels, and what is on
  Templates.lua                templates by name
  Mom.lua                      the child's mom: who she is, what the child knows of her
media/lua/shared/COA/app/      ChildService: wires the domain to its ports;
                               MomService: finds her a house, makes her, follows her;
                               Notices: what the player is told when loading or saving fails
media/lua/client/COA/adapters/ Project Zomboid side of the ports:
                               PZWorld (reads the game into a snapshot),
                               PZBody (carries out intents), PZStore (ModData),
                               PZInventory (his items: reads them, dresses him),
                               PZHouse (the containers of the house, and what is in them),
                               PZMom (the child's mom, one zombie),
                               PZNotice (dialogs and passing texts for the player)
media/lua/client/COA_Child.lua wiring and game events; COA.Child is the API
media/lua/client/COA_ChildPanel.lua the player's panel (sidebar button): gauges, orders
media/lua/client/COA_InventoryWindow.lua, COA_Belongings.lua  the inventory window, and
                               giving, taking and dressing
media/lua/client/COA_FirstAid.lua the child's health window, and asking to be treated
media/lua/client/COA_Comfort.lua a hug, a pat on the head, wiping the tears
java/                          what Lua cannot reach (draw, save, input patches)
tests/                         specs for domain and app, with fake ports
```

Run the tests with `lua5.1 tests/run.lua`. New behaviour starts as a failing
spec in `tests/`, then the domain changes to pass it. Rules that depend on the
world read it only through the snapshot (`PZWorld`), so they stay testable.

### The game's Lua

The game runs Lua on Kahlua, which is not quite Lua 5.1: a spec can pass on
`lua5.1` and the code still break in the game. `tools/kahlua.sh` (2 s) runs the
same specs on the engine in the game's own jar, with the game closed or not: run
it after any change to the Lua code. What differs, so far:

- no `next`, `xpcall`, `io` or `math.random`;
- `%` keeps the sign: `-9 % 24` is `-9`, not `15`;
- strings are UTF-16: `string.char(233)` is `é`, and `é` or `…` written in a
  Lua file is garbled (the tool refuses those);
- `gsub` with a function that gives `nil` puts in the capture, not the whole match;
- after `{ ... }` in a function called with no arguments there, a call that
  leaves an argument out can get a leftover value instead of `nil`: pass `nil`.

The tool also refuses `getPlayer()`: it is whichever player the game updated last,
and the child counts as one. `getSpecificPlayer(0)` is always the real player.

It cannot show what the game's own objects do: the specs' fakes stand in for them.

### Mutation testing

Each tool makes small changes to the code, one at a time (`<` to `<=`, `and`
to `or`, `+` to `-`, `true` to `false`, a number off by one, ...) and runs the
tests on each: a change no test notices is a missing test, or a change that
makes no difference. All three are at 100% (equivalent changes listed, with why).

| Code | Run | Changes that make no difference |
|---|---|---|
| Lua (domain, app, lib) | `python3 tools/mutate_lua.py` (13 s) | `tools/mutation-ignore-lua.txt` |
| Python (sidecar) | `cd sidecar && uv run mutmut run`, then `uv run mutmut results` (30 s) | `# pragma: no mutate` in the code |
| Java (Records, Schema, NpcFile, KeptBodies, Proportions) | `tools/pitest.sh` (Pitest; report in `java/build/pitest-report/`) | none so far |

The Lua tool is ours (no Lua mutation tool fits our test runner); config
tables are left alone, since you tune them and the specs read them. The
sidecar's log lines are not mutated. Pitest gets the Java half's own tests
through a JUnit adapter (`java/pitest/`), so the mod and `java/build.sh test`
stay framework-free; the rest of the Java half talks to the game.

## Reviewing this code

Most of this code, and its tests, were written by an AI agent (Claude Code),
faster than anyone can read line by line. So don't review it commit by commit:
read what exists today, closely where a mistake is expensive, lightly elsewhere.

**Green tests are not a review.** The same agent wrote the code and the specs,
so both can share a wrong idea. 100% in mutation testing means the specs notice
when the code changes, not that the code does the right thing. The specs also
run on fakes: nothing in them proves that the game behaves as we assume.

### How closely to read what

| | Code | Why |
|---|---|---|
| **Every line** | `java/`: `NpcStore`, `KeptBodies`, `NpcFile`, `Patches`, `Npcs`. `sidecar/`: `minds.py`, `memory.py`, `budget.py`. Lua: `COA/app/` | Can lose a save, break the game for the player, or spend money |
| **The specs, then skim** | `COA/domain/` with `tests/` | Pure logic: ask whether the spec describes what you *want* |
| **Play it** | `client/COA/adapters/`, panels and windows | Only the game can tell |
| **When it breaks** | `Json`, `tools/`, debug panel, dev server | A mistake here is cheap or obvious |

A good order for a first read: `docs/protocol.md`, `ChildService.lua`,
`Child.lua`, `behaviors/Base.lua`, `minds.py`, `memory.py`, `NpcStore.java`,
`Patches.java`.

### What to look for

**Saves** (`NpcStore`, `NpcFile`, `PZStore`, `memory.py`, the three `Records`)
- On every failure path: is the old file still there afterwards?
- A changed saved shape needs a new version and a migration, or must be
  optional on read ([docs/records.md](docs/records.md)). `Records` exists in
  Lua, Python and Java: a rule changed in one must change in all three.
- Is it right after loading an *older* save, and for the *next* child after
  one died or was despawned? State kept in memory is easily forgotten here.

**Game patches** (`Patches`, `Npcs`, `watchTransfers` in `PZInventory`)
- Does it touch only our NPCs (`Npcs.isOurs`)? They share `playerIndex` 0 with
  the real player, so a missing check changes the player's own game.
- Is every advice body in try/catch, and cheap? Some run every frame.
- What it assumes of the game can change with any B42 update: check these
  first after one.

**The mind** (`minds.py`, `budget.py`, `adapters/claude.py`)
- Can anything call the LLM without `budget.allows`, or in a loop? The day's
  cap counts calls, not money, and folding memories is never capped.
- Model output is untrusted input: is every tool argument checked, here or in
  the game's handler, before it changes anything?
- Does the child still act sensibly with the sidecar off, slow or crashed?
  Nothing urgent may wait on the LLM.

**The child's logic** (`COA/domain`, `COA/app`)
- Domain and app never call the game; adapters make no decisions.
- Does it hold for a son *and* a daughter?
- The child stays dressed, and underwear is never shown or handled
  (`Belongings.lua`). Enforced in `PZInventory`, not only in the window.
- Is it what a player would want? No test answers that one.

### Known weak spots

Found while writing this section, not fixed yet:

- [ ] **The local ports have no authentication.** Any program on the PC, and
      possibly a web page, can post to the bridge (7124), and to the dev server
      (7123), which runs any Lua it gets. The dev server is off unless
      `~/Zomboid/coa_dev_server` exists: keep it off when you just play.

### For each change

Keep it to one feature and about 400 lines of production code, so that it can
be read. The author, human or agent, writes in the pull request:

1. what changes for the player, and what was left out on purpose;
2. which files to read closely, and what they are least sure of;
3. what was tried **in the game**, and what was only tested outside it.

The reviewer merges when they have played it, and can explain how it works
without looking.

## Layout

```
ChildrenOfApocalypse/     the mod (copy or symlink into ~/Zomboid/mods/)
  42/mod.info
  42/media/lua/client/    game-side code
  common/                 required by B42 (may stay empty)
sidecar/                  the Python "mind": uv run coa-sidecar --echo
blender/                  .blend source files for models
```

## Plan

Each phase ends with something you can play and test. Phases 1 to 4 are the
core. The model and look (phase 6) can run in parallel with them in Blender.

### Phase 0: Scaffold and tools (done)

- [x] Repo, B42 mod layout, `mod.info`, entry stub
- [x] Blender + Blender MCP installed and connected to Claude Code
- [x] Mod symlinked into `~/Zomboid/mods/`, and the load line seen in `console.txt`

### Phase 1: The body

The hardest part, and everything else depends on it. The child must be a
real presence in the world that survives saving and loading.

- [x] **Spike: choose the body tech.** Chosen: an `IsoPlayer` marked as NPC
      (option B). It walks, opens doors, climbs fences and survives saving,
      with two Java patches through [ZombieBuddy](https://github.com/zed-0xff/ZombieBuddy).
      See [docs/spike-body.md](docs/spike-body.md).
- [x] Spawn him near the player. Respawn him on load from saved state
      (position, health, injuries, outfit): the body is saved with the game's
      own `IsoPlayer.save` into the save folder, his mode in ModData
- [x] Not hostile: he never attacks the player. Zombies target him and he
      takes harm from every damage source (a game rule we chose)
- [x] Follow the player at a set distance, run when the player runs
- [x] Pathfinding: doors, windows, stairs, getting unstuck. Through a window
      only by the child's rules: calm, a safe window only; panicked, any
- [x] Action primitives that Lua exposes: `follow`, `stay`, `go_to(x,y,z)`,
      `sit`, `hide`, `say(text)` (a speech bubble), in `COA.Child`
- [x] Death and loss handled cleanly: no ghost bodies, no duplicates after
      reload. He dies the vanilla way (bitten, he rises as a zombie), stays
      dead after a reload, and NPCs never leak into another save

**Done when:** he follows you across a town, through doors and up stairs,
and is still there, unchanged, after quitting and loading.

### Phase 2: The bridge (game ↔ sidecar)

- [x] Protocol over local HTTP served by the game's Java half
      ([docs/protocol.md](docs/protocol.md)), instead of the JSONL files
      first planned: the game serves, the sidecar long-polls
  - `GET /events` (game → mind): `{id, t, type, data}` events
  - `POST /commands` (mind → game): `{session, id, action, args}` commands
- [x] Lua: emit events, take commands each tick, apply each once (per
      sidecar session), drop stale ones (`COA/app/Bridge.lua`, specs)
- [x] Heartbeat both ways. If the mind goes quiet he falls back to
      built-in lines and simple behavior, with no errors and no stalls
      (game heartbeat every 10 s; the mind counts as online while it polls;
      the child never waits on the mind)
- [x] Sidecar skeleton (Python + uv, standard library only): poll the events,
      dispatch them to a mind, send commands; an echo mode without an LLM
      (`uv run coa-sidecar --echo`; tests: `uv run pytest`)
- [ ] Pause awareness: no events while the game is paused, and stale
      commands are dropped *(written and specified; to test in the game)*

**Done when:** an event raised in the game reaches the sidecar and a
command comes back and runs, with the sidecar started, stopped, and
restarted mid-game.

### Phase 3: Talking

- [x] A text box to talk to him (the single-player chat is hidden, so we
      add our own small UI with a hotkey): the chat key (T), and Talk on the
      child panel (`COA_Talk.lua`)
- [x] An LLM adapter in the sidecar: one interface, Claude first, local
      models (e.g. Ollama) later (`llm.py` port; `adapters/claude.py`:
      Claude Sonnet 5.5, low effort, prompt caching)
- [x] A persona file: name, age, personality, backstory, way of speaking
      (`sidecar/persona/child.md`: Theo or Maya, ten)
- [ ] A state snapshot sent with every request: time, weather, his needs and
      mood, where you are, nearby danger, home set or not
- [ ] Tool use: the LLM answers by calling `say`, `follow`, `stay`,
      `go_to`, ... never with raw text the game has to parse
- [ ] A "…" bubble while he's thinking. Short, kid-sized replies

**Done when:** you can chat with him in your own words, he answers in
character, and he can be told "wait here" and "come on".

### Phase 4: Memory and places

The reason for an LLM-first design: plain-language instructions that stick.

- [x] **Home.** "This will be our home now" → `set_home` (current
      building). Shown on the map. He can go home by himself (when told, or
      when scared and close enough)
- [x] **Places to avoid.** "Best stay clear of the mall" → `avoid_area`.
      Coming into one sends an event, and he reminds you in his own words
      (with a built-in line if the mind is offline). His wandering keeps out
- [x] **Resolving places.** The game sends known places (the current
      building, recent ones and their room types, home, map notes), with
      distance and direction. The LLM picks one or asks "Which mall?"
- [x] **Memory store** in the sidecar, one per save
      (`~/.local/share/coa-sidecar/saves/<save id>/memory.json`, a versioned
      `ChildMemory` record): facts he chooses to keep (a `remember` tool),
      and episodes, each a closed chunk of talk folded into a few sentences
      in his words. They open each chunk's system prompt (cached)
- [x] Memory survives restarting the game and the sidecar, and stays in step
      with the save: a save id, plus the game hours, so reloading an older
      save forgets what came after it. His death is kept (a save from before
      brings him back); a new child after it starts afresh, the old memory
      kept aside
- [x] Places are kept in the save (a `ChildPlaces` record), so they are
      always in step with it, and he acts on them with the sidecar off
- [x] When episodes pile up (more than 12), the oldest fold into one "long
      ago" summary (keeping the last 6). The folded episodes stay on file,
      out of the prompt, so an older save than the summary rebuilds it

**Done when:** you set a home and an area to avoid, quit, come back days
later, and he still remembers both, and acts on them.

### Phase 5: A life of his own

- [ ] Needs: hunger, thirst, sleep, fear, boredom. Hunger and thirst are the
      game's own; give him food and drink (right-click, or the child panel)
      and he eats and drinks by himself when he needs to. An inventory
      window: change the child's clothes, give a backpack, manage what is in
      it *(to test in the game)*. He tires while he is up and recovers asleep:
      he says so, goes to bed early or naps when it is too much, and told to stay
      out late he falls asleep there *(to test in the game)*. At home he fills
      his bottles at the tap and finds himself something to eat *(to test in
      the game)*. He refuses what would make him sick, and when he is sick
      all the same he says so, and what he ate *(to test in the game)*. Fear
      and boredom still to do
- [ ] First aid both ways: the child's health window, and the child bandaging
      the player, asked or by choice *(to test in the game)*. Still to do:
      ripping clothes for bandages, disinfecting, stitching
- [ ] Events that wake the mind on their own (with limits): the game emits
      an event, the mind reacts with an LLM call (he says something, changes
      what he does). Built (`COA/domain/Wakeups.lua`): more than 10 zombies
      within 20 tiles; the player getting injured; the child getting
      injured; you came back after a long time; a bite on you. And what he
      notices (`COA/domain/Senses.lua`), as calm as he is: your wounds,
      blood, drink, weapon and clothes, his own needs, the weather;
      a TV or radio playing, and thoughts of his own
- [ ] Simple autonomy at home: wander between rooms, sleep at night, hide
      when there's danger. Built in the domain (cautious_smart home life:
      roam, window, sit, read, TV; bed at night; hiding in the house) with
      **house rules** set in words ("no TV after 10 pm"), which he mostly
      keeps ([docs/templates.md](docs/templates.md)). His mind can choose what
      he does there, from what he remembers or was asked: put on a TV channel,
      turn it off, read, go to a room, nap *(to test in the game)*. Talked to, he
      comes and stays beside the player until 30 s after the last word, then goes
      back to it; and he goes to see what the player is up to, near the house too
      *(to test in the game)*. He sits on
      chairs and couches, sleeps lying in the bed, and holds a book when he
      reads *(to test in the game)*
- [ ] Errands: "I'm looking for a hammer" sends him through the cupboards
      until he finds one, and he tells you where it is *(to test in the
      game)*. Still to do: bringing it to you
- [x] **Budget:** a cap on LLM calls per in-game hour and per real-time day,
      shown in a debug panel with the cost so far (`coa_sidecar/budget.py`:
      per game hour 4 calls he starts himself on urgent things and 2 on what
      he notices, no cap per day unless you set one, `--events-per-hour`,
      `--remarks-per-hour`, `--calls-per-day`; over it he says his own lines)

### Phase 6: The look (Blender, can run in parallel)

- [ ] Study how B42 builds characters: the shared adult skeleton, how
      clothing and models attach, which formats it accepts (`.glb`/`.fbx`/`.X`)
- [ ] A child body: scale or retarget the skeleton, and check that the
      vanilla animations still look right
- [ ] Textures (skin, hair), a few outfits
- [ ] Fix the animations that break at child proportions (climbing, sitting,
      reaching)

### Phase 7: Polish and release

- [ ] Sandbox options and an in-game settings panel (model, persona, budget)
- [ ] Sidecar setup that's easy: one command, the API key in `.env`, never in the mod
- [ ] Docs: install, setup, troubleshooting, privacy (what's sent to the LLM)
- [ ] Decide on Workshop publishing (the sidecar has to be installed separately)

## Tools the mind can call (draft)

| Tool | What it does |
|------|--------------|
| `say(text, mood?)` | Speech bubble (and later a voice) |
| `follow()` / `stay()` | Follow the player or wait where he is |
| `go_to(place)` | Walk to a known place or coordinates |
| `go_home()` | Walk home by himself |
| `set_home()` | Make the current building home |
| `add_avoid_area(name, place, radius)` / `remove_avoid_area(name)` | Places to stay away from |
| `remember(fact)` / `forget(fact)` | Long-term memory (stored in the sidecar) |
| `emote(kind)` | Small animations: wave, hug, hide, cry, laugh |

## Ideas for later

Not planned in detail yet; noted so they shape what we build.

- **Versioned persistent data, with migrations.** *(Built:
  [docs/records.md](docs/records.md); the game's orders, mood and identity,
  and the NPC body file, are records.)* Everything we save
  (orders, mood, memories, behaviours, the body file) is a record annotated
  like a Kubernetes object: `apiVersion` (e.g. `coa/v1`) and `kind` (e.g.
  `Mood`). On load, an older record goes through migrations up to the
  current version, so saves survive the mod changing.
- **Memories.** He remembers important events in a few sentences each:
  getting hurt, what you talked about ("you told me the world is doomed"),
  places, promises. A loop lets him, when he is not alert, sometimes start a
  conversation about one of those memories himself. (Builds on Phase 4's
  memory store and Phase 5's events that wake the mind.)
- **Character growth: the mind edits his behaviour.** The LLM can change his
  template at run time, so what you tell him in plain words becomes part of
  who he is. Say "go to bed after 10 pm": he does it, and his "at home"
  behaviours now include it, saved with him (as a versioned record, above).

## Open questions

- Which body tech? (phase 1 spike)
- How much does he do without being asked, compared to only reacting? It
  affects cost
- Voice: text bubbles only, or local TTS later?
- Multiplayer: out of scope for now (single player only)

## Requirements

- Project Zomboid Build 42, single player
- [ZombieBuddy](https://steamcommunity.com/sharedfiles/filedetails/?id=3619862853)
  installed as a Java agent (`-javaagent:ZombieBuddy.jar --` in the launch
  options). The mod's Java half (`java/`, built with `java/build.sh`, JDK 25)
  needs it.

## Status

Phase 1 done: the child's body (an `IsoPlayer` NPC). Phase 1.5 far enough: behaviour templates on behaviour trees (basic, cautious_smart), mood, voice lines, the child panel; home and quiet steps for cautious_smart wait. Phase 2 done: the bridge works in the game (ping -> pong, sidecar restarted mid-game); pause awareness still to check in the game. Next: Phase 3, talking.
