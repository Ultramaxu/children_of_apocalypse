---
sidebar_position: 11
title: Tuning him
---

# Tuning him

Every number in his behaviour is a setting of his **template**, in the mod's
Lua:

- `ChildrenOfApocalypse/42/media/lua/shared/COA/domain/behaviors/Base.lua`:
  the **basic** child, and the defaults every template starts from.
- `.../behaviors/CautiousSmart.lua`: **cautious_smart**, which adds and
  overrides settings.

Edit the `config = { ... }` table, then restart the game. (The specs read
these values, so tuning them does not break the tests.)

## Every child (Base.lua)

| Setting | Default | What it does |
|---|---|---|
| `followStart` / `followStop` | 3 / 2 | Tiles: starts walking after you beyond this; stops this close. |
| `runStart` / `runStop` | 8 / 4 | Tiles: runs beyond this; walks again under this. |
| `stuckMs` / `stuckAttempts` | 3000 / 3 | No progress this long means stuck; tries this many other squares. |
| `windowMemoryMs` | 15000 | Follows through a window you used this recently. |
| `eatAtHunger` / `drinkAtThirst` | 0.25 / 0.2 | The game's hunger and thirst (0 is full) at which he eats or drinks. |
| `eatPortion` / `drinkPortion` | 1 / 0.5 | How much of the food / of the container. |
| `consumeCooldownMs` | 60000 | Eats (and drinks) at most this often. |
| `treatTiles` / `treatReachTiles` / `treatTries` / `treatGiveUpMs` / `treatSettleMs` | 2.2 / 3.5 / 3 / 30000 / 1500 | He bandages you from this close; goes on while you stay within this; tries this often when cut short; gives up when not there by then; how long after his hands stop he takes it as cut short. |
| `manyZombies` / `manyZombiesRange` / `manyZombiesRearm` | 10 / 20 / 5 | "Many zombies": more than this many within this many tiles; again once down to this. |
| `hurtMinDrop` / `hurtCooldownMs` | 5 / 60000 | Health lost that counts as hurt; told at most this often. |
| `absenceTiles` / `absenceHours` / `backTiles` | 40 / 2 / 10 | "You came back": farther than this, this long (game hours), then this close. |
| `toneUneasy` / `toneScared` / `tonePanicked` | 15 / 50 / 80 | From this alert on, his remarks have that tone (calm below). |
| `noticeTiles` | 10 | He sees what you wear and hold from this close. |
| `weaponMinDamage` / `weaponFamiliarMs` | 0.6 / 1800000 | A weapon does this much damage; it is news again when not seen this long. |
| `bloodMin` / `bloodStep` / `bloodLots` | 0.15 / 0.15 / 0.5 | Blood on you (0 to 1, over the whole body) that he notices; news again with this much more; "a lot". The debug panel shows it. |
| `drunkTipsy` / `drunkVery` | 30 / 50 | Your intoxication (0 to 100) that he calls tipsy, and drunk. |
| `thunderMemoryMs` / `coldBelow` / `weatherAgainHours` | 20000 / 3 / 6 | A clap is worth a remark this long; cold below this (°C); news again after this many game hours without. |
| `tiredPerHour` / `restPerHourBed` / `restPerHourSeat` / `restPerHourGround` | 5 / 8 / 6 / 5 | [Tiredness](home-life.md#getting-tired) (0 to 100): each game hour awake adds this; each one asleep takes this off, in a bed, on a chair or couch, or on the ground. |
| `tiredAt` / `needAgainHours` | 70 / 4 | This tired, he says so; says a need again after this many game hours. |
| `sickFromMealHours` | 6 | Feeling sick, he blames what he ate up to this many game hours before. |
| `wakeHour` | 7 | He gets up at this hour. |
| `noiseVolume` / `noiseAgainMs` | 0.7 / 300000 | Asleep, a TV or radio this loud (0 to 1) within `hearBroadcastTiles` wakes him, at most this often. |
| `hurtWakesTiles` | 15 | Asleep, you getting hurt this close wakes him. |
| `clearingKills` / `clearingGapMs` / `clearingUsedTo` | 3 / 60000 / 4 | You clear zombies out: this many kills, with no longer than this between two. From this many times on he is used to it. |
| `wokeUpMinHours` | 0.5 | Waking up by himself after this many game hours asleep, he may say something about it. |
| `musingEveryHours` | 3 | A thought of his own crosses his mind this often (game hours). |
| `hearBroadcastTiles` / `broadcastLines` | 8 / 5 | He follows a TV or a radio from this close, and may remark on it every this many lines. |
| `broadcastKeepLines` / `broadcastKeepMs` | 8 / 180000 | The last lines he heard, and for how long, that the mind knows (at least `broadcastLines`). |
| `searchLookMs` | 2500 | Looking for something: he looks into each container this long. |
| `thunderAlert` / `thunderAlertMax` | 6 / 45 | Each clap raises his alert by this, up to this (cautious_smart). |
| `hopeZombiesPerHour` / `hopeBodiesPerHour` / `hopeSeenPerDay` | 2 / 1 / 10 | [Hope](home-life.md#hope) (0 to 100) lost per game hour with zombies, and with dead bodies, in sight; both together at most this much a game day (cautious_smart). |
| `hopePastimePerHour` / `hopePastimePerDay` | 2 / 10 | Hope gained per game hour of reading or a show on TV; at most this much a game day (cautious_smart). |
| `hopeRatingMin` / `hopeRatingMax` / `hopeTalkMs` / `hopeRatingsPerDay` | -5 / 10 / 120000 / 20 | What his mind can make of one talk; quiet this long, the next is another; at most this much a game day, each way. |
| `comforts` / `hopeComfortPerDay` / `comfortLineMs` | hug 4 and 1, tears 3 and 0.7, pat 2 and 0.4 / 10 / 20000 | Comforting him: the hope it gives, and the chance it stops his crying; at most this much hope a game day; he has something to say to it at most this often. |
| `lowHope` / `highHope` | 30 / 60 | His spirits: low below the first, high from the second on, mid between. |
| `hopeSmallTalk` | low 0.3, mid 1, high 1.5 | The chance of his small talk, times this (high: only while he is calm). |
| `reactions` | see [what wakes him](what-wakes-him.md) | For each thing he notices: `quietMs` (settled this long), `cooldownMs` (this long after his last remark), `keepMs` (worth saying this long), `minor` (small talk: after the rest) and `chance` by tone (none: he waits to be calmer). |

## cautious_smart (CautiousSmart.lua)

| Setting | Default | What it does |
|---|---|---|
| `evadeGait` | `"run"` | How he gets away from zombies: `"walk"`, `"run"` or `"sprint"`. |
| `evadeCries` | `false` | Cries out ("Ahh!", "Help!") as he gets away. |
| `encounterLineChance` | 0.5 | Safe again, no mind: chance he remarks on it himself. |
| `fleeDistance` / `fleeSafeDistance` / `fleeRadius` | 6 / 10 / 10 | A zombie this close sends him off, until it is this far; within this many tiles of you (or his anchor). |
| `fightRadius` | 8 | A fight goes on while a zombie is this close to you. |
| `escapeSprintDistance` | 10 | Targeted by a zombie this close: he gets away elsewhere; farther, he takes cover. |
| `sightRange` | 15 | Tiles: a zombie he sees within this counts. |
| `flightChance` / `flightPanic` | 0.05 / 80 | Hurt by a zombie: chance he bolts; for as long as he is this scared. |
| `homeRunPanic` / `homeRunDistance` | 80 / 40 | This scared while staying, with home this close: he runs home. |
| `stayRadius` | 3 | "Stay here" keeps within this many tiles. |
| `activityWeights` | wander 0.4, idle 0.4, sit 0.2 | What he does while staying (away from home). |
| `roughSleepAt` | 85 | Told to stay out at night, this tired he falls asleep there. |
| `bedtimeHour` | 21 | Night at home, from this hour to `wakeHour` (a bedtime rule overrides). |
| `napAt` / `napUntil` | 75 / 40 | This tired he goes to bed at any hour, and sleeps until he is down to this. |
| `homeActivityMinMs` / `homeActivityMaxMs` | 60000 / 180000 | How long each activity at home lasts. |
| `homeActivities` | roam .25, window .2, sit .2, read .2, tv .15, see_player .2 | What he does at home, by day (weights: they need not add up to 1). |
| `talkHoldMs` | 30000 | Talked to at home, he stays beside you until nobody has said anything for this long. |
| `seePlayerTiles` | 15 | To see you, or talk with you, he goes out to this many tiles from the house. |
| `chosenMinMs` / `chosenMaxMs` | 180000 / 360000 | How long one his mind chose, or you asked for, lasts. |
| `freeTimeEveryHours` | 2 | With nothing to do at home, his mind may choose at most this often (game hours; an LLM call). |
| `tvZapMs` | 20000 | Watching TV with nothing on, he looks for another channel this often. |
| `tvSeatTiles` | 6 | Watching TV, he takes a seat at most this far from it, else he sits on the floor. |
| `refillBelow` / `supplyAgainHours` | 0.3 / 2 | At home, all his bottles this empty (0 to 1), he goes and [fills them](feeding.md#helping-himself-at-home); for water, or for food, by himself at most this often (game hours). |
| `foodToTake` | 2 | Hungry with nothing on him, he takes up to this many things to eat. |
| `fillReachTiles` / `fillSettleMs` / `fillGiveUpMs` | 2 / 1500 / 60000 | At the tap: he fills from this close; is done this long after his hands stop; gives up after this long. |
| `preferBoost` | 3 | A favoured activity's odds, times this. |
| `obedience` / `lowHopeObedienceDrop` | 0.85 / 0.2 | Keeps a house rule this often; less by this in low spirits. |
| `hopeOdds` | low: sit and window 3; roam, see_player and wander 0.3; read and tv 0. high: see_player 2; roam and wander 1.5; sit, window and idle 0.5 | By his spirits, the odds of what he does by himself, times this (1 if not listed). A rule that favours it counts instead. |
| `cryChance` / `cryAgainHours` | low 0.35, mid 0.04, high 0 / 3 | The chance each game hour that he [cries](home-life.md#crying-and-comfort), by his spirits; not this soon after the last time (game hours). |
| `cryMinMs` / `cryMaxMs` / `crySobMs` | 20000 / 45000 / 9000 | How long he cries, and how often he sobs. |
| `momSightTiles` | 12 | He knows his [mom](mom.md) from this close (tiles). |
| `momFreezeMs` / `momMutterMs` / `momBreakTiles` | 5000 / 1800 / 3 | Seeing her, he freezes this long, muttering this often, or until a zombie is this close. |
| `momKilledMs` | 5000 | Seen walking this shortly before she is dead, she was killed before his eyes. |
| `hopeMomTurned` / `hopeMomDead` | 30 / 50 | The hope it takes to see her turned, and to see her dead; once each. |
| `newsChannels` | Triple-N, WBLN News | TV channels that do not lift his spirits. |
| `lateMaxMinutes` | 60 | Breaking bedtime, up to this much later. |
| `caughtDistance` | 6 | You see him break a rule from this close. |

## The body (ChildBody.lua)

In `shared/COA/domain/ChildBody.lua`.

| Setting | Default | What it does |
|---|---|---|
| `enabled` | `true` | Child-sized; `false` draws an adult-sized child. |
| `size` | 0.78 | The whole body next to an adult's, clothes included. |
| `bones` | `Bip01_Head` 1.15 | Extra scale by bone, with all that is attached to it. |
| `seatHeight` / `bedHeight` | 0.24 / 0.29 | How high a chair's seat and a bed are (a standing adult's hips: 0.505). Higher if the child sinks into them, lower if there is a gap. `bedHeight` is a low bed; the next two lift the child for the others. |
| `mattress` | 0.72 | How high most beds are, in tiles, and any bed not in `mattresses`. |
| `mattresses` | | The other beds' heights, by tileset: first sprite, last sprite, height. |
| `looks` | `boy`, `girl` | Hair styles, skin, voice, starting clothes and body mesh (`mesh`, optional) for each; one of each list is picked. |

Size and heights apply when a child is spawned or loaded; looks when spawned.

Times are in milliseconds of real time unless they say hours.
