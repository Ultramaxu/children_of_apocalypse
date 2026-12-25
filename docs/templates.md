# Behaviour templates (Phase 1.5)

A template is a personality for the child: a behaviour in the domain
(`media/lua/shared/COA/domain/behaviors/`). The child is created with one:
`Child.new({ template = Templates.cautious_smart })`. Every rule is written
test-first (`tests/`).

Every template extends **basic** (`behaviors/Base.lua`), the default child,
and overrides only what it changes: its tree (`buildTree`: e.g. reflexes
above the orders), the order actions (`follow`, `stay`, `sit`, `hide`,
`goto`, and `onAbort` when one is interrupted), `posture`,
`windowDecision`, `onOrder`, and its settings (`config`). So templates can differ as much as
needed without one class knowing them all.

## basic (the default)

Dead simple: follows the player (mirroring their stance), through any window
they used without checking it. "Stay" stops him where he is, in whatever
stance he is in. Sit, hide (crouch), go to. No care for zombies, noise or
cover. He still gets unstuck (that is body mechanics, not personality).

The domain decides *when* and *what* (flee, hide, wander, sit), and the body
adapter decides *where* (which square, by PZ geometry).

## cautious_smart

A cautious and smart child.

### Always

- **Avoids zombies.** If a zombie gets too close (`fleeDistance`, same floor)
  he stands up and gets away at a run (`evadeGait`), quietly (`evadeCries`
  off), to the spot nearest the player (following) or his anchor (staying,
  home) that is out of its reach (`fleeSafeDistance`), within 10 tiles of
  them. Once the zombie is that far he goes back to what he was doing.
  **Safe again**, the mind hears how it went (`encounter_over`) and may say
  something about it, or not. He knows what of it was the player's doing: he
  follows their kills (`COA/domain/Clearing.lua`), so he does not take a fight
  for being left behind, and gets used to it. With no mind online he remarks on it himself
  half the time (`encounterLineChance`).
- **Follows the player's lead on crouching** (while following): the player
  crouches, he crouches; the player stands, he stands. Panicked (80+) while
  the player crouches, every 5 seconds there is a 5% chance he does not follow
  that lead and stays standing (until the next check). Staying is hiding, so
  he crouches then.
- **Windows.** Same as before, at a higher threshold: below panic 80 he only
  uses a safe window (no broken glass); at 80+ he does not check.
- **Quiet steps.** While the player crouches, he avoids tiles that make noise:
  broken glass, trees and bushes. (The vanilla pathfinder takes no custom tile
  costs, so this means not choosing them as places to go, and is not perfect.)

### States (orders)

- **Following**: follows the player as in Phase 1. A zombie within 4 tiles
  starts a **fight episode** instead of a simple flee:
  - a zombie within reach: he gets away, standing (as above);
  - a zombie targets him: (with `evadeCries`, "Help!", once) he gets away
    elsewhere if it is within 6 tiles, or takes cover where he is;
  - zombies still within 8 tiles of the player: he watches the fight from
    where he is, crouched, facing the player, looking behind him for 2 s
    every 8 s;
  - none left: he waits 3 s, the encounter is over (safe again, above), and
    he follows again.
  The phases are re-checked every tick in that order. Staying and hiding
  keep the simple flee (and go back to their spot).
- **Stay here**: stays within a small radius (3 tiles) of the point, in hiding
  behaviour: if possible hugging a wall or some cover. A path that leaves the
  radius is rejected, even when its target is inside: he tries another spot
  (3 tries), then gives it up (a wander becomes hiding; with no way to a
  hiding spot he stays put). Coming back from outside (after fleeing) is fine.
  No wandering while he perceives a zombie: he hears it (within his vanilla
  hearing range, 3.5 tiles through walls, adjusted by traits) or sees it
  (clear line of sight, within 15 tiles). A wander roll becomes idle, and if
  he is wandering he goes back to hiding. He may still sit or idle.
- **Hide**: takes cover: the best cover within 3 tiles (by a wall or
  furniture, the same way as staying), then stays there crouched, with no
  activities. Back to it after fleeing. At any hiding spot he faces out of
  his cover, not at the wall. (The basic child just crouches where he is.)
- **This is our home**: walks freely around the home building, assuming it is
  secure, but goes back to hiding when there is danger:
  - a zombie within 10 tiles
  - a zombie inside the home
  - panic 50+
  - a loud noise nearby

  He stays hidden until things have been calm for a while.

### Activities

When he is not following, he picks an activity now and then (every 15 to 40
seconds):

- **wander to** a spot (within his radius when staying, anywhere in the home
  at home)
- **idle** (in hiding: by a wall)
- **sit**

Starting odds: wander 40%, idle 40%, sit 20%.

## Voice lines

Each template's `LINES` maps a moment to a list of lines (or one line); one
is picked at random, never the same twice in a row
(`COA/domain/Lines.lua`). A template without a moment falls back to the
basic child's. Moments so far: `scared` (a zombie gets close; at most every
8 s), `help` (a zombie targets him), `fightOver`, `stuckFollowing`,
`stuckGoing`. These are placeholders for the mind (Phase 3), which will
speak in his own words.

## Mood (alert and hope)

Mood is the child's emotional state, separate from behaviour: it updates
every tick from what happens, and behaviour reads it. Rules are per template.

- **Alert (panic)**, 0 to 100.
  - basic: does not rise on its own.
  - cautious_smart: every 5 s, +0.5 x (zombies he sees, or saw in the last
    10 s, at most 10) x his hardship efficiency.
  - Decay, every 10 s: -1 x (1 + ln(100 / panic)): slow at high panic,
    quick at low panic (-1 at 100, -1.7 at 50, -2.6 at 20, -4 at 5).
  - Damage: from anything but a zombie, alert goes up to at least 45; from a
    zombie, to at least 85.
  - cautious_smart: each clap of thunder raises it by `thunderAlert`, up to
    45 (`thunderAlertMax`): uneasy, never scared by that alone.
  - Dead bodies do not raise it, and he does not remark on them. The status
    says how many he sees (`bodies_near`), in case the player asks. A corpse
    being dragged (the game makes it a zombie for that) and a zombie playing
    dead are no zombies to him.
- **Hardship**: the total time he has spent with alert above 50, over the
  whole game. It wears down how much a sighting rattles him (efficiency):
  0.95 after 5 minutes, then -0.05 per further 10 minutes, down to 0.8.
  For now it never recovers.
- **Hope**, 0 to 100, 50 for a new child: see below.

### Hope (cautious_smart)

`COA/domain/Hope.lua`; the numbers are the template's config. A day is a
game day, and what it had so far is saved with his mood.

| What happens | Hope |
|---|---|
| Zombies he sees | -2 per game hour, however many |
| Dead bodies he sees | -1 per game hour, however many |
| ...both together | at most -10 a day |
| Reading, or a show or a tape on TV (`Spirits:pastime`) | +2 per game hour, at most +10 a day |
| A talk with the player, or what he hears on TV or the radio | -5 to +10, the mind's rating (`change_hope`); at most +20 and -20 a day |
| The player comforts him (`comforts`): a hug, wiping his tears, a pat on the head | +4, +3, +2; at most +10 a day (every template) |

- Asleep he sees nothing, so nothing wears it down.
- The news (`newsChannels`) lifts nothing by itself; the mind may rate it.
- Ratings less than 2 minutes apart are of one talk: together they stay
  within -5 to +10. The game has the last word, whatever the mind sends.
- Dead bodies do so silently: he still does not remark on them.
- It shows as his **spirits** (`Hope.spirits`), which the mind is told too
  (`spirits`):

| Spirits | Hope | By himself | Small talk (`hopeSmallTalk`) | The mind |
|---|---|---|---|---|
| low | below 30 (`lowHope`) | mostly sits or looks out of a window; neither reads nor watches TV | x0.3, nothing silly | sad and withdrawn, never about harming himself |
| mid | 30 to 60 | the usual odds | x1 | quiet, a bit worried, a rare joke: the persona as written |
| high | 60 (`highHope`) and up | roams, and comes to see the player, more; sits around less | x1.5, silly things most often | a child again: curious, silly, playful |

- The odds of what he does by himself: `hopeOdds`. Low, he still does what he is
  told to, and a house rule that favours it gets him to it; he also keeps rules
  less (`lowHopeObedienceDrop`).
- High spirits show only while he is calm: uneasy or scared, the fear comes
  first.
- With no mind online only the ratings are missing.
- basic: it changes only by the mind's ratings, comfort and the debug panel.

### Crying (cautious_smart), and comfort (every child)

`cautious_smart/Crying.lua`. In the tree it comes after danger, first aid and
errands, and before his orders.

- Every game hour a chance of it (`cryChance`): 35% low, 4% mid, never high. The
  roll waits until nothing is wrong: calm, no zombie about, not talking, walking or
  doing what he was told to; orders to follow (the player within `followStart`), stay,
  sit or none.
- It lasts 20 to 45 s, hands over his face, with a sob every 9 s. Following he stands;
  otherwise he sits, on the seat he was on or on the ground.
- It ends at once with a zombie about, when he is scared, with new orders, or when the
  player he follows walks on. Then not again for 3 game hours (`cryAgainHours`).
- The mind hears of it (`crying`, small talk) and sees it in his state.

Comforted (`Child:comfort`, from `COA_Comfort.lua`) he gains hope, and may stop crying:
a hug always does it, wiping the tears 70% of the time, a pat 40%. For a hug he gets
up, stands still and hugs back (`Care`). The mind hears of it (`comforted`); with none
online he says a line, at most every 20 s (`comfortLineMs`).

### His mom (cautious_smart)

One zombie is the child's mom. Who she is, is in `COA/domain/Mom.lua`; `COA/app/MomService.lua`
finds her a house, makes her there and follows her; `cautious_smart/Mother.lua` is what he
does about her.

- **Who**: `mom_wanted` asks the mind (three times at most in a game session, a minute apart), which answers `set_mom`
  from his memories. With no mind online, or no answer, the dice decide for a new child; for one from
  an earlier save the game waits, as he may have told of her.
- **Where**: a residential building nobody has been in, 150 to 400 tiles from the player (else
  up to 1500). She is made once the game has loaded all of it.
- **What keeps her**: the game forgets its zombies when they are unloaded, but not players who
  died and rose (`ReanimatedPlayers`, `reanimated.bin` in the save). She is made as one of
  those, in real clothes, with a mark in her mod data that her corpse keeps (`Mom.java`).
- **What he knows** (`Mom.lead`, the state's `mom`): her name, her looks, and the way to her house. That she
  has turned, or died, is not in it until he has seen it.
- **Seeing her** (`momSightTiles`, a clear line, awake): in the tree, below a hurt-flight and above
  fights and fleeing, he stands frozen for `momFreezeMs`. A wound or a zombie within
  `momBreakTiles` ends it; new orders don't. Then `saw_mom`.
- **Hope**: -30 seeing her turned, -50 seeing her dead (`Hope.lose`: no part of a day's limits).
  Once each. He cries as soon as it is safe (`grieves`).
- basic: she exists, and he does not know her when he sees her.

## What he notices, and his tone (every child)

He notices things about the player and himself (`COA/domain/Senses.lua`; each
sense is a file in `COA/domain/senses/`):

- **the player armed**: a weapon in hand that he does not know, or has not
  seen for `weaponFamiliarMs`. The game counts pens and spoons as weapons, so
  it must do `weaponMinDamage`;
- **the player's clothes**: something put on, or a hat, mask or bag taken off.
  Never underwear, nor the player undressing;
- **the player bleeding** (not a bite: that is a wakeup), **bloody**, or
  **drunk**. What a bandage or whole clothes hide, he does not see
  (`COA/domain/Sight.lua`);
- **his own things**: what the player gave, took, put on him or took off him;
- **his own needs**: thirsty or hungry with nothing on him, or up late;
- **a thought of his own**: every `musingEveryHours`, with the player in sight.
- **the weather**: thunder, rain, cold;
- **the TV or the radio**: every `broadcastLines` lines he hears within
  `hearBroadcastTiles`.

For what is on the player he must see them: a clear line, the same floor,
within `noticeTiles`. What changed out of his sight he notices when he sees
them again.

His alert (or the game's panic, if higher) decides whether he remarks on it,
and how. It gives a **tone** (`Base:tone`): calm, uneasy (15+), scared (50+),
panicked (80+). `reactions` has, for each sense, the chance of a remark in each
tone. No chance in this tone: he waits until he is calmer, and lets it go when
it is old news (`keepMs`). `minor` ones
(small talk: the weapon, the clothes, the weather, his own thoughts) go last,
never make the others wait, and wait while the player talks to him. `cooldownMs` keeps remarks apart (the
mind's budget for them is its own, apart from urgent things'). cautious_smart has no tone (no remarks)
in a fight, fleeing, bolting or asleep: his alert rises slowly, so it can
still be low then.

The mind hears it with the tone in words; without one, he says a line of
`<line>_<tone>`, or `<line>_<variant>_<tone>` (`weather_rain_calm`). A new sense is a file, a line in `Senses.LIST`, a reaction in
`Base.config`, its lines, and its event (docs/protocol.md).

## Places

Every child goes **home** when told: he walks to home's spot, then stays
there (without a home he says so and stays). cautious_smart also runs home
by himself when he is scared (80+) while staying or hiding, with home within
40 tiles (retrying at most once a minute), and his wandering while staying
rejects paths through an **area to avoid**. Coming into an area to avoid
wakes the mind (or, with none online, he says a line naming it).

## First aid (every child)

`behaviors/Care.lua`, mixed into Base: a branch above the orders, below the
reflexes. `w.child.cared` (the player has his health window open, or is
treating him): he stands still. Asked to treat the player
(`Child:treatPlayer`): he walks up to them, bandages a wound
(`COA/domain/FirstAid.lua`: which, and with what), and tells how it went. A
reflex interrupts it, and he starts over after. Told to go elsewhere, he drops
it. The bandaging itself is the game's own action, with him as the doctor; it goes
on while the player is within `treatReachTiles`, and a bandage of the
player's he did not use goes back to them.

## Eating and drinking (every child)

Give him food or drink: right-click next to him ("Give Theo"), or Give on
the child panel, or the inventory window; what you pick goes into his bag or
pockets (`COA/domain/Belongings.lua`; the mind hears of it, and may thank
you; there is no built-in line for it). He eats and drinks from both. Hungry enough (`eatAtHunger`, the game's
"Hungry") with food on him, he eats some (`eatPortion`: all of it); thirsty
enough (`drinkAtThirst`) with a drink, he drinks some (`drinkPortion` of the
container). Thirst first, one at a time, each at most every
`consumeCooldownMs`; not while panicked. What is bad for him he never has
(`COA/domain/Pantry.lua`, `PZWorld.badness`): `rotten`, `raw` (dangerous uncooked),
`closed` (a can), `frozen`, `burnt`, known `poison`, `tainted` water, or `inedible` as it
is (flour, a spice). He says why, unasked once for each thing. With nothing else on him he
is as hungry or thirsty as with nothing. Told to (the mind's `eat` / `drink`), he does it now, or says he has
nothing. For now he eats and drinks instantly, without the animation.

## Being sick (every child)

The game makes him sick as it does the player: poison in food or drink, rotting bodies near
him, a zombie's bite. `PZWorld.sickOf` reads the game's own mood for it (0 to 4), and
`COA/domain/Sickness.lua` puts it in a word: `queasy`, `sick`, `awful`. What he ate last
(`c.lastMeal`), up to `sickFromMealHours` (6) before it came on, is what he blames, until he
is well; nothing when he is bitten or rotting bodies are what does it. He says so
(`feeling_sick`) when it comes on, when it gets worse, and every `needAgainHours`; the mind
has it in his state (`sick`) all the while.

A little health lost in a tick while sick, and not bleeding, is the sickness (`hurt.source =
"sickness"`): it
does not raise his alert, and is told as `sickness_hurts`, not `child_hurt`.

## Seeing to his own needs (cautious_smart, at home)

`cautious_smart/Supplies.lua`. In his home (away from it he only says he is
thirsty or hungry), before the dice choose his next activity and in the middle of one they
chose, he looks at what he carries:

- **`get_water`**: everything he can carry water in is `refillBelow` (30%) full or
  less, or he has nothing of the kind, no drink, and is thirsty. He goes to the nearest
  tap on his floor (any, else), drinks if thirsty, and fills every bottle that is not
  full, with the game's own action (`PZBody:fill`, `ISTakeWaterAction`).
- **`get_food`**: hungry (`eatAtHunger`), with nothing on him he would eat. He asks
  for the containers of the house (`Child:wantsHouse`: `w.house`, as for `look_for`) and
  goes from one to the next: where he found food last (`c.foodAt`), then the kitchen's,
  then the rest, the nearest first. He looks into each for `searchLookMs`; the first with
  something to eat, he takes up to `foodToTake` things (`intent.take`), and eats.

It is a wish of his own (`c.wish.own`), so a talk, danger, sleep and what his mind
chose go first, and he takes it up again after them. He tries at most every
`supplyAgainHours`. A house rule can forbid it (`get_water`, `get_food`, or the room the tap is
in): he keeps it, or not, like any other. For food he passes over the containers of a
room he is to keep out of. The mind can ask for it too
(`do_at_home`). At the tap he is done `fillSettleMs` after his hands stop, or gives up after
`fillGiveUpMs`; too far from the tap (`fillReachTiles`: he could not get to it), he
fills nothing.

How it went is `got_supplies`: he has more than before (for food, what, and from where),
or none. Told to, the mind
hears either at once; of his own accord, only that he got some, as small talk. In vain,
his next `own_needs` says he looked (`c.lookedFor`). While he sees to it he does not
complain of it.

What counts (`PZWorld`): **to fill**, a container of 3 litres at most, empty or with
only clean water in it; **a tap** (`home.water` in the layout), anything in the house
the game says has clean water, toilets aside. Not tainted water, and nothing outdoors:
a rain barrel in the garden is not in a room of the house. **To eat** (`PZHouse`), what
is not [bad for him](#eating-and-drinking-every-child). Not what lies on the floor. He takes
nothing he has no room for.

## Tiredness (cautious_smart)

`COA/domain/Tiredness.lua`, 0 (rested) to 100, saved with his mood. Ours, not the
game's fatigue, which would also change what he hears and sees. Each game hour
awake adds `tiredPerHour` (5); each one asleep takes off `restPerHourBed` (8) in a
bed, `restPerHourSeat` (6) on a chair or a couch, `restPerHourGround` (5) on the ground. By the world's hours, so sleeping
through the night with the player counts in full. A new child, or one from an
older save, starts as if he got up at `wakeHour`. The basic child, who never
sleeps, does not tire (`MOOD_RULES.tires`).

With these settings a day up (7:00 to 21:00) makes 70, and a night in bed undoes it.

- `tiredAt` (70): he says he is tired (`own_needs`), again every
  `needAgainHours`. That is all it does while following.
- `napAt` (75), at home: he goes to bed, whatever the hour, and sleeps until he is
  down to `napUntil` (40), or till morning if night falls first. So after a night
  on the ground he goes to bed earlier, and after a night up he naps in the
  morning. A wish of his mind's or a talk keeps him up meanwhile.
- `roughSleepAt` (85), told to **stay** away from home, between `bedtimeHour` and
  `wakeHour`: at the time for his next activity he falls asleep where he hides,
  on the ground, till morning (`Staying:sleepsRough`). A zombie about, a scare or
  a talk wakes him; he hides, and goes back to sleep later the same night unless
  he is below `napUntil`. Told to hide, he stays awake.

**What wakes him early**: a talk; new orders; a zombie he hears (or being very
scared); being hurt; the player hurt within `hurtWakesTiles` (15); a TV or a radio
at `noiseVolume` (0.7) or louder within `hearBroadcastTiles` (8), at most every
`noiseAgainMs` (5 minutes), event `woken`. The game's TVs start at full volume. For
the last three he gets up as for a talk (`Child:wake`): at home he comes to the
player if they are in the house, and is back in bed `talkHoldMs` after the last
word. Otherwise his eyes are shut (`COA/domain/Asleep.lua`, on the snapshot): no
zombies seen, nothing noticed about the player, nothing heard on TV; a crowd, a
bite or the player coming back is news once he is awake.

**Waking up by himself**, in the morning or rested, after `wokeUpMinHours` (0.5) or
more, is small talk (`woke_up`, `COA/domain/Slept.lua`): how long he slept, and on
what. What woke him early is no such news: the mind hears of that itself. He is not
asked what to do with his time (`free_time`) as he gets up: `woke_up` does that too.

Asleep is the posture `sleep`, once he is there (`c.sleeping`: `bed`, `seat` or `ground`),
and he makes no remarks. On the ground he sleeps sitting up: the game has the clip
(`Bob_SitGround_SleepIdle`) but nothing that plays it, so the mod adds that
(`media/AnimSets/player/sitonground-sitting/COA_sit_asleep.xml`, on the variable
`COAAsleep`). On a seat there is no such clip: he just sits still.

## Home life and house rules (cautious_smart)

Staying inside his home (its layout read from the game: rooms, windows,
seats, beds, TVs), he lives there instead of hiding by the spot. The stay
branch of his tree becomes:

```
stay
├─ at home?  → home life
│              ├─ a zombie about (heard, seen, or panicked)? → hide in the house, crouched
│              ├─ talking with the player?                   → to them, and beside them
│              ├─ night (bedtime to 7:00), or too tired?     → to the nearest bed (else seat), asleep
│              └─ otherwise                                  → one activity after another
└─ otherwise → stay as above
```

The reflexes above the orders (hurt-flight, fleeing) still come first.
Activities (`homeActivities`, each 1 to 3 minutes): **roam** to another
room (25%), look out of a **window** (20%), **sit** (20%), **read**,
sitting (20%), watch **TV** (15%: sits facing it, turns it on, and off
when done), see what the player is up to (**see_player**, 20%). The odds are
weights: they need not add up to 100. One the house has no place for is skipped; sit and read happen
where he is if there is no seat, and so does a nap he is asked for if there is nothing to sleep on.

Before the dice, what he needs: [his water and food](#seeing-to-his-own-needs-cautious_smart-at-home).

**What he sleeps on**: the nearest bed on his floor (any, else); with no bed in the
house, the nearest seat with a back (`back` in the layout: a chair, a couch or an
armchair, not a stool, a bench or an ottoman); with none either, the ground where
he is. Told to nap in a room with a couch and no bed, he takes that couch. That
is for a nap by day: at night, or too tired, he goes to bed.

**On chairs and in beds**: once there, the intent says what he is on (`intent.on`,
a seat or a bed, and its tile), as well as his posture. The body (`PZBody:settle`)
gets him on it with the game's own actions, the ones "Rest" uses for a seat, and
for a bed `ISGetOnBedAction`, which the game ships with its animations but never
uses. How the bed lies, and where to get in from, is ours (`COA/domain/Bed.lua`): the
game's own `onGetOnBed` goes by the side one sits on, and fails for many beds. He gets
into a bed only once he has turned to it: the animation carries him the way his body points,
and the game lets him through walls meanwhile. So he is held on it too, and lies in the middle
(`Bed.keepOn`; the log says "off the bed at ..."). A bed he can't lie in, he sits on.
If it is gone, taken, out of reach, or the game has no way onto it, he sits on the ground there. He is up before he walks off. Reading, he holds a book, for show:
it is no item. To watch TV he takes the nearest seat in front of it that does not
look away, up to `tvSeatTiles` from it, else the ground. A smaller body would sink
into the furniture, so Java lifts it onto it (`Proportions`; `seatHeight` and
`bedHeight` in `ChildBody.lua`); his feet dangle. The game's lying animation fits only its
low beds, so he is lifted by the height of the bed he is in (`ChildBody.onBed`).

**What his mind chooses** (`Child:wishFor`, the tool `do_at_home`) replaces the
dice: one of those activities, `tv_off` or `sleep` (a nap), in a room, on a
channel, so loud. It starts at once, lasts longer (`chosenMinMs` to
`chosenMaxMs`), keeps him up past his bedtime, and goes on after danger; new
orders end it. The mind picks when the player asks for something, or by itself:
before the dice, at most every `freeTimeEveryHours`, it is told he has time to
himself (`free_time`), and it knows his memories and promises. The dice go on
meanwhile, so nothing waits for it.

**Talking** (`Child:talkedTo`): the player talks to him, and he comes and stays
beside them, standing and facing them, until nobody has said anything for
`talkHoldMs`. Then he goes back to what he was doing, for the time it had left.
If he sat beside them already (`followStart`), he stays seated. What he is told to
do in the talk he goes and does at once, however long it goes on, and that ends the
talk: done with it, he goes on with his day until the next word. New orders ("go
home", "stay here") end it at once. Danger comes first; asleep, he gets up for a
talk.

**To the player, out of the house**: for `see_player` and for a talk he also goes
out, by day, while the player is within `seePlayerTiles` of its edge and not in
an area to avoid (`HomeLife:playerNear`). A rule against `see_player` ("stay
inside") keeps him in for both. Out there it is still home life (`c.out`):
the player too far, night, or the end of it take him back in, and with a zombie
about he runs home and hides. His orders keep his home's spot meanwhile, so he
comes back after fleeing or a reload too.

**Watching TV** (`COA/domain/Television.lua`): he sits in front of it, turns it
on if it is off, and finds a channel with something on, unless he wants a given
one. Every `tvZapMs` he looks again: the show is over, he zaps; nothing on
anywhere, he says so and gets up. A TV that was on already is someone else's: by
the dice, he leaves its channel alone, and never turns it off. His own he turns
off when done, unless the player is there watching. One he left on he goes and turns
off before bed, unless the player is within `tvSeatTiles` of it.

## Looking for something (every template)

`COA/domain/behaviors/Search.lua`, a branch below his reflexes and first aid
and above his orders. Asked to (the tool `look_for`), he goes from container to
container in the building he is in, the nearest first, his floor before the
others, and looks into each for `searchLookMs`. What counts as found is in
`COA/domain/Finding.lua`: whole words of the item's name, its English type or
its category. He stops at the first one that has it, tells where it is, and
leaves it there; then he is back to his orders. Danger interrupts it, new orders
end it. The first time a container is opened the game fills it, as when the
player opens it.

**House rules** (`COA/domain/HouseRules.lua`) come from the player in
words: the mind agrees to one (or not) and calls `set_house_rule`. A rule
forbids an activity and/or a room (at some hours, or always), favours an
activity (`preferBoost`: odds x3), or sets his bedtime (21:00 without one).
Saved with the game, as a `HouseRules` record. Each time a rule matters
(picking an activity; bedtime, once a night) he keeps it with his
`obedience` (85%; 65% with hope below 30). Breaking bedtime, he stays up to
an hour longer. If the player sees him (within 6 tiles, same floor), that
wakes the mind (`broke_rule`); if not, it is his secret, which the mind
sees and may own up to, or not.

Agreeing to a rule is the mind's choice, in character. It sees the same
obedience as `willingness` (0 to 100) in his state: the lower it is, the
more he argues, bargains or refuses. So a gloomy child both agrees less
readily and keeps rules less.

## Hurt-flight (cautious_smart)

Each time a zombie injures him there is a 5% chance he bolts: he sprints to a
random tile within 30 tiles. The flight ends when he is hit again (that new
injury rolls again) or his alert drops below 80; then he goes back to his
orders.

## How behaviours are built

Behaviours are behaviour trees (`media/lua/shared/COA/domain/bt/`):
sequences (do this, then that), priorities (the first branch that applies
wins), conditions, actions, and guards. The tree is evaluated from the top
every tick, so a higher-priority branch interrupts a lower one (damage,
a close zombie), and the interrupted branch is aborted to clean up.

A big template is split in parts. `behaviors/CautiousSmart.lua` holds its
settings, voice lines, tree and hooks; `behaviors/cautious_smart/` holds
the parts (Reflexes, Following, Staying, HomeLife, Obedience), each a table
of methods mixed into the template when it loads (a method defined twice is
an error). A part reads the others' methods through `self`, so the order
they load in does not matter.
