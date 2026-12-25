# The bridge: game <-> mind

The game serves, the mind (the sidecar) polls. The game never calls out, so
it never waits on the network; the sidecar can start, stop or crash at any
time. 127.0.0.1 only, port 7124 (Java `BridgeServer`; the dev server is 7123).

```
Game (Java BridgeServer)                    Sidecar (Python)
  GET  /events?after=N&wait=S  <-- long-poll --  GameLink.poll()
  POST /commands               <-- commands ---  GameLink.send()
  GET  /image?id=N&wait=S      <-- a picture ---  GameLink.image()  (look_at's)
  GET  /status                                   (debugging)
```

## Checked against a schema

Both kinds of message have a JSON Schema, the only full list of their fields:
`Event.v1.json` and `Command.v1.json` in `sidecar/src/coa_sidecar/schemas/`.
Whoever receives a message checks it: the sidecar events (`runner.py`), Java
commands (`Commands.java`, for Lua). One that does not fit is logged with
where and why, skipped, and the other side told: `command_failed`, or
`event_refused` (below). The player is told once per game, in red text.

- Fields and types a side does not know are let through: the mod and the
  sidecar may be of different versions, and a message is not stored.
- Lua cannot tell an empty list from an empty object: it sends `{}` for both.
  A number that is not finite is sent as `null`.
- The tests are stricter: every field must be in the schema. The game's own
  code makes `sidecar/tests/examples/events.jsonl` (`tests/protocol_test.lua`),
  which the sidecar's tests check and give to the mind; the mind makes
  `commands.jsonl` (`test_protocol.py`), which Java checks and the game applies.

To add or change a message: the schema, the code, then make the examples again
with `COA_WRITE_EXAMPLES=1` before `lua5.1 tests/run.lua` and `uv run pytest`,
and read their diff.

## Events (game -> mind)

`GET /events?after=N&wait=S` returns the events with `id > N`, waiting up to
`S` seconds (at most 30) for one:

```json
{ "session": "<game session id>",
  "events": [ { "id": 7, "t": 1734700000000, "type": "ping", "data": {} } ] }
```

- `id` counts up from 1 in each game session. A new `session` (a new game,
  or the game restarted) means: start over with `after=0`.
- `t` is the game's clock in ms.
- No events are made while the game is paused. At most 1000 are kept.

| type | data |
|---|---|
| `hello` | `{ game_session, child, context }`: the game started (child: see heartbeat; context: `{ save_id, world_hours, player_name, player_first_name, town, child_sex }`: which save and how old it is in game hours, and what the persona template needs) |
| `heartbeat` | every 10 s: `{ present, template, orders, pos, alert, hope, time, world_hours, places, health, food, water, energy, asleep?, asleep_on?, sick? = { how, ate? }, outside, zombies_near, bodies_near, player_distance }` (or `{ present = false }`); `bodies_near`: the dead bodies he sees now (they are nothing to him: only for when the player asks); `spirits`: how his hope shows, `low`, `mid` or `high`; `crying`: `true` while he cries, else left out; `mom`: `{ name, looks, house? = { direction?, how_far }, seen? = "turned" or "dead" }`, what he knows of his mom (`house`: from where he is, left out once he has seen her), never more than that; left out until the game knows who she is; `world_hours` stamps his memories, the model doesn't see it; `places`: `{ home = { name, distance, direction }?, avoid = [ { name, radius, distance, direction } ], known = [ { id, what, rooms?, x, y, z, distance, direction? } ] }`, distances and directions from the player; `known` ids: `here`, `building:<id>`, `note:<n>`; `player_look`: `{ wearing = { name, ... }, holding = name? }` (the player as he last saw them: clothes, never underwear, and the weapon in hand); `carrying`: `{ wearing, food, drink, other = { name, ... }, bag = name? }` (what the child has on them; the same things counted, "Nails x20", what he will not eat or drink marked: "Steak (raw)", at most 12 names a list); `first_aid`: `{ your_wounds, player_wounds? = { "Neck (bitten, bleeding)", ... }, your_bandages, player_bandages }` (the child's wounds, the player's that he sees, left out when they are out of sight, and how many clean bandages each has); `player_clearing`: `{ kills, times?, habit? = "first", "again" or "used_to_it" }` while the player is killing zombies and a minute after: how many, how many times he has seen them do it, how used to it he is; `energy`: how rested he is, 100 less his tiredness (docs/templates.md); `asleep`: `true` while he sleeps, else left out; `willingness`: how ready he is to go along with what he is told, 0..100 (his obedience; cautious_smart only); home life: `home_activity` (roam, window, sit, read, tv, see_player, idle, sleep, hide, or talk: beside the player, talking), `house_rules` (`[ { id, text } ]`), `secrets` (`[ { rule, activity, at } ]`: rules he broke unseen); `home` (only when he is in it, or just out of it with the player): `{ activities, rooms, tvs = [ { room, on, tape, channel, showing, nothing_on } ] }`, what there is to do there, with the channels that have something on now and those that don't; `heard`: `{ source, channel, lines }`, the last he heard on a TV or a radio, for 3 minutes; `searching`: `{ what, looked, left? }` while he looks for something |
| `ping` | from the debug panel's "Ping mind" |
| `player_said` | `{ text, state }`: the player talked to him (the talk box); `state` as in heartbeat |
| `look_at` | `{ image, distance, state }`: the player pointed at something for him to look at (the child panel's **Look at this**). `image`: the id of its picture, 800x800 screen pixels around the click, the world without the UI (Java `LookCapture`). The sidecar fetches it with `GET /image?id=N&wait=S`: `{ id, media_type = "image/jpeg", data = base64 }`, waiting up to `S` seconds (at most 10) while it is taken, or 404; the game keeps the last 8. `distance`: tiles from him to the spot. The mind's call is talk (the player asked); with no mind, or no picture, he says a line of his own (`lookAt`) |
| `child_spawned` | `{ child_sex }`: `boy` or `girl`, a son or a daughter. Not the child the memories are of: those are kept aside and the new child starts afresh |
| `child_despawned`, `child_died` | `{}` |
| `orders_changed` | the new orders: `{ kind, x?, y?, z? }` |
| `entered_avoid_area` | `{ name }`: he came into an area to avoid (once per visit; with no mind online he says a line himself) |
| `zombies_many` | `{ count }`: more than 10 zombies within 20 tiles of him (again only once down to 5) |
| `player_hurt` | `{}`: the player lost 5+ health (at most once a minute) |
| `child_hurt` | `{ by? }`: he lost 5+ health (`by`: `"zombie"` or `"other"`; at most once a minute) |
| `sickness_hurts` | `{}`: the same, but it was being sick |
| `player_bitten` | `{ where = { name, ... } }`: he sees a bite on the player that he did not know of, by body part: not under a bandage or whole clothes |
| `player_back` | `{ hours }`: the player came back within 10 tiles after 2+ game hours farther than 40 |
| `belongings` | `{ given?, taken?, put_on?, took_off? = { name, ... }, tone }`: what the player gave the child, took, put on them or took off them (the inventory window, right-click, or any vanilla transfer). One event for several changes: sent 3 s after the last (scared, he waits to be calmer, at most 5 minutes), and nothing for what was undone. Never underwear. Only while a mind is online: there is no line of the child's own for it, so with no mind, or the budget spent, nothing is said |
| `player_armed` | `{ weapon, kind = "gun" or "melee", tone }`: he sees a weapon in the player's hands that he does not know, or has not seen for 30 minutes |
| `player_outfit` | `{ put_on?, took_off? = { name, ... }, tone }`: he sees the player dressed otherwise: clothes put on; a hat, a mask or a bag taken off. Never underwear, nor the player undressing |
| `treated_player` | `{ outcome, where?, tone }`: how treating the player went (`treat_player`, or the player asked): `done`, `no_wound` (none he sees, or not that one), `no_bandage`, `scared`, `gave_up` (the player moved, or he could not get there) |
| `was_treated` | `{ where = { name, ... }, tone }`: the player bandaged these wounds of his |
| `player_wounded` | `{ where = { name, ... }, tone }`: he sees the player bleed, by body part (not a bite, nor under a bandage or clothes) |
| `player_bloody` | `{ amount = "some" or "lots", tone }`: blood on the player, theirs or not |
| `player_drunk` | `{ level = "tipsy" or "drunk", tone }` |
| `own_needs` | `{ need = "thirsty", "hungry" or "tired", tone }`: thirsty or hungry with nothing on him for it (`looked = true`: he went for it at home, in vain); tired: up too long |
| `feeling_sick` | `{ how = "queasy", "sick" or "awful", ate?, tone }`: he feels sick: when it comes on, gets worse, or lasts (every 4 game hours). `ate`: what he ate last, up to 6 game hours before it came on; left out when he is bitten or among rotting bodies |
| `weather` | `{ what = "thunder", "rain" or "cold", tone }` |
| `musing` | `{ about = "world", "before", "player", "future", "here" or "silly", tone }`: a thought of his own crosses his mind; the words are the mind's |
| `woken` | `{ by = "tv" or "radio", channel? }`: asleep, a loud one near him woke him, at most every 5 minutes; he comes to the player if they are in the house |
| `woke_up` | `{ hours, on = "bed", "seat" or "ground", tone }`: he woke up by himself, in the morning or rested, after half a game hour or more: how long he slept, to the nearest half hour, and on what (`seat`: a chair or a couch; `asleep_on` in the heartbeat is the same, while he sleeps). Not when something woke him: a talk, orders, a zombie, a scare, a loud TV. It takes the place of a `free_time` |
| `heard_broadcast` | `{ source = "tv" or "radio", channel?, lines = { text, ... }, tone }`: what he hears on a TV or a radio near him, every 5 lines: the last 8, oldest first |
| `got_supplies` | `{ what = "water" or "food", outcome = "got" or "none", room?, container?, items?, tone? }`: at home, he went to the tap, or to find something to eat (`items` from `container`): told to (`do_at_home`; no `tone`), or of his own accord (then only `got`, with a `tone`, as small talk) |
| `free_time` | `{}`: at home, with nothing given to do, at most every 2 game hours: the mind may choose what he does (`do_at_home`). Only while a mind is online; the dice choose meanwhile |
| `crying` | `{}`: he has started to cry, with nothing wrong just now (docs/templates.md). Only while a mind is online; else he only sobs |
| `comforted` | `{ how = "hug", "pat" or "tears", crying?, calmed? }`: the player comforted him; `crying`: he was, `calmed`: and it stopped him (each `true` or left out). His hope has counted it already. At most every 20 s, unless it stopped him |
| `mom_wanted` | `{}`: who is the child's mom? Asked once for each child (three times at most in a game session, a minute apart, while a mind is online); the answer is `set_mom` |
| `saw_mom` | `{ seen = "turned" or "dead", how? = "killed" or "found", by_player? }`: he has seen his mom, a zombie, for the first time (sent once he is no longer frozen), or dead: killed before his eyes or found so; `by_player`: `true` if the player killed her, else left out. His hope has counted it already. With no mind online he says a line |
| `search_over` | `{ what, outcome, looked, items?, container?, room? }`: how looking for something went (`look_for`): `found` (then what, in which container, in which room), `not_found`, `not_inside` (he is in no building), `scared`; `looked`: how many places. The player asked for it, so the mind's call for it counts as talk, with no hourly cap |
| `encounter_over` | `{ seconds, zombies, kills?, times?, habit? }`: safe again after zombies (a fight or a flee): how long, how many around him at most, and, if the player was killing them, what `player_clearing` says (below 3 kills: only `kills`). The mind may say something, or not; like the wakeups, only while a mind is online, else he may say a line |
| `broke_rule` | `{ id, rule, activity, caught = true }`: the player saw him break a house rule (`activity` `sleep`: up past bedtime). Like the wakeups: only while a mind is online, else he says a line |

`belongings`, `own_needs`, `feeling_sick`, `woke_up`, `got_supplies`, `weather`, `musing`, `heard_broadcast`, `treated_player`, `was_treated` and the `player_...` ones
with a `tone` are what he notices
(`COA/domain/Senses.lua`). His alert decides whether he remarks on it at all,
and the `tone`: `calm`, `uneasy`, `scared` or `panicked`, which the mind is
told in words. With no mind online, or over its budget, he says his own line
for that tone (`playerArmed_uneasy`, ...); `belongings` has none. Their calls
are "remarks", with an hourly budget apart from the urgent events'. `minor =
true` marks small talk (`player_armed`, `player_outfit`, `weather`, `musing`, `heard_broadcast`, `woke_up`, `got_supplies` of his own accord, `free_time`, `crying`): it leaves
the hour's last remark for the others.

`zombies_many`, `player_hurt`, `child_hurt`, `sickness_hurts`, `player_bitten`, `player_back` and `woken` wake the mind whatever his alert (`COA/domain/Wakeups.lua`; the numbers are his
template's config). They are sent only while a mind is online; with none,
he says a line of his own. The mind makes an LLM call for each, within its
budget (`coa_sidecar/budget.py`); over it, it sends `say_line` instead.
| `command_done` | `{ reply_to, ok, error? }` |
| `command_failed` | `{ reply_to?, error }`: unknown action, bad JSON, or it does not fit its schema |
| `command_dropped` | `{ reply_to, reason = "stale" }`: it waited over 10 s (e.g. the game was paused) |

## Commands (mind -> game)

`POST /commands` with one command:

```json
{ "session": "<sidecar session id>", "id": 1, "action": "say", "args": { "text": "Hi!" } }
```

- `id` counts up from 1 in each sidecar session; the game applies each
  `(session, id)` once. A restarted sidecar uses a new session.
- Applied on the game's Lua thread, at most 10 per tick, never while paused.

| action | args |
|---|---|
| `say` | `{ text }` |
| `say_line` | `{ key, vars? }`: one of his own lines (his template's `LINES[key]`), `{placeholders}` filled from `vars` |
| `mind_status` | `{ events_this_hour, events_per_game_hour, remarks_this_hour, remarks_per_game_hour, calls_today, calls_per_day, cost_today_usd, cost_session_usd }`: where the mind's LLM budget stands, for the debug panel (sent after each call; no `calls_per_day`: no cap) |
| `follow`, `stay`, `hide` | `{}` |
| `eat`, `drink` | `{}`: eat or drink some of what he carries now (with nothing, he says so) |
| `treat_player` | `{ part? }`: go to the player and bandage that wound (a body part as in `first_aid`, or one the player told him of), else the worst he sees. How it went comes as `treated_player` |
| `look_for` | `{ what, words = { word, ... }, room? }`: look for it in the containers of the building he is in, one after the other. `words`: item names or kinds that would do. How it went comes as `search_over` |
| `do_at_home` | `{ activity, room?, channel?, volume? }`: do that at home now: `roam`, `window`, `sit`, `read`, `tv`, `tv_off`, `sleep`, `see_player` (to the player, near the house too; `home.activities` has it when they are near enough), `get_water` (fill his bottles at a tap, when `home.activities` has it) or `get_food` (find something to eat in the house, and take some; how either went comes as `got_supplies`); `channel` (a name, or a part of it) and `volume` (`quiet`, `normal`, `loud`) for `tv`. He stays, if he was not staying. It fails when he is not in his home |
| `goto` | `{ x, y, z }` |
| `set_name` | `{ name }`: his name (shown in the chat log, given to his body) |
| `set_mom` | `{ name?, hair?, hair_color?, top?, top_color? }`: who his mom is, as far as he has told of her, in words the game knows (the schema has them); the game picks the rest. Who she is already, she stays |
| `set_home` | `{ name, x, y, z }`: home is the building there (any floor), or that spot; a house mark on the player's map |
| `go_home` | `{}`: he walks home, then stays there (no home: he says so) |
| `avoid` | `{ name, x, y, z, radius }`: an area to avoid (same name: replaced); an X mark on the map |
| `unavoid` | `{ name }`: forget that area (and its mark) |
| `house_rule` | `{ text, kind, activity?, room?, from?, to?, at? }`: a house rule (`COA/domain/HouseRules.lua`); one he cannot follow fails |
| `drop_house_rule` | `{ id }`: that house rule no longer holds |
| `change_hope` | `{ by }`, -5 to 10: what was said to him, or what he heard on a TV or a radio, changed his hope. The game decides how much of it counts (`COA/domain/Hope.lua`: a whole talk, and a day, have their bounds) |
| `event_refused` | `{ event, reason, error }`: the mind could not take that event. `reason`: `mismatch` (it does not fit its schema) or `error` (the mind failed on it). Sent once per game for the same trouble |
| `memory_trouble` | `{ what, error }`: the mind cannot `read` the save's memories (the file is left alone, and nothing is remembered until it can), or `save` them (tried again after each talk). The player is told |
| `hello` | `{}`: send `hello` again. The sidecar asks when it reaches a game whose hello it missed (it started, or restarted, after the game) |

## The mind online

The game counts the mind as online while a poll is waiting, or for 5 s after
one ended (`coaBridgeMindOnline`). The debug panel shows it.
