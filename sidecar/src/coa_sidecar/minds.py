"""Minds: what the child thinks. A mind gets one event and returns commands."""
from __future__ import annotations

import json
import re
from dataclasses import dataclass, field
from typing import Any, Callable, Protocol

from .budget import Budget
from .llm import LLM, Image, LlmError, LlmRequest, ToolResult, ToolSpec, Turn, Usage
from .memory import Episode, Fact, InMemoryStore, Line, Memory, MemoryStore
from .records import RecordError


@dataclass(frozen=True)
class Command:
    action: str
    args: dict[str, Any] = field(default_factory=dict)


class Mind(Protocol):
    def handle(self, event: dict[str, Any]) -> list[Command]: ...

    def drain(self) -> list[Command]:
        """Commands of its own, not answers to an event (e.g. where its budget stands)."""
        ...

    def leave_save(self) -> None:
        """Another game started, of a save that is not known."""
        ...


class EchoMind:
    """For testing the bridge without an LLM: answers pings and greets."""

    def handle(self, event: dict[str, Any]) -> list[Command]:
        kind, data = event.get("type"), event.get("data") or {}
        if kind == "ping":
            return [Command("say", {"text": "pong"})]
        if kind == "child_spawned":
            return [Command("say", {"text": "Hi! I'm here."})]
        if kind == "hello" and (data.get("child") or {}).get("present"):
            return [Command("say", {"text": "I'm back."})]
        return []

    def drain(self) -> list[Command]:
        return []

    def leave_save(self) -> None:
        pass


# --- The talking mind --------------------------------------------------------

NO_ARGS = {"type": "object", "properties": {}, "required": [], "additionalProperties": False}

TOOLS = (
    ToolSpec("say", "Say something out loud: one or two short sentences, the way you talk.",
             {"type": "object", "properties": {"text": {"type": "string", "description": "What you say."}},
              "required": ["text"], "additionalProperties": False}),
    ToolSpec("follow", "Follow the player.", NO_ARGS),
    ToolSpec("stay_here", "Stay where you are (you hide nearby and keep yourself busy).", NO_ARGS),
    ToolSpec("hide", "Take cover near where you are, and stay hidden.", NO_ARGS),
    ToolSpec("remember", "Keep something in your memory for a long time: a plan or goal (where you're "
                         "going, what you'll do there), a promise, a name, something that happened, something "
                         "about the player. One short sentence, in your own words, in the language you speak.",
             {"type": "object", "properties": {"text": {"type": "string", "description": "What to remember."}},
              "required": ["text"], "additionalProperties": False}),
    ToolSpec("set_home", "Make a place your home (the player says so, or you agree on it). It goes on their map.",
             {"type": "object", "properties": {
                 "place": {"type": "string", "description": "The id of one of the known places in <game_state>."},
                 "name": {"type": "string", "description": "What you call it, e.g. \"the yellow house\"."}},
              "required": ["place", "name"], "additionalProperties": False}),
    ToolSpec("go_home", "Go home (you need one), and stay there.", NO_ARGS),
    ToolSpec("avoid_area", "Agree to keep out of an area around a known place. It goes on the player's map, "
                           "and you'll say so if you come into it.",
             {"type": "object", "properties": {
                 "place": {"type": "string", "description": "The id of one of the known places in <game_state>."},
                 "name": {"type": "string", "description": "What you both call it, e.g. \"the mall\"."},
                 "radius": {"type": "integer", "description": "How far around it, in tiles: about 15 for a house, "
                                                              "30 to 60 for a big building, 100 or more for a part of town."}},
              "required": ["place", "name", "radius"], "additionalProperties": False}),
    ToolSpec("forget_area", "Stop keeping out of an area to avoid (by its name).",
             {"type": "object", "properties": {"name": {"type": "string", "description": "The area's name."}},
              "required": ["name"], "additionalProperties": False}),
    ToolSpec("set_house_rule", "Agree to a house rule about your life at home: an activity or a room you must "
                               "keep away from (forbid), an activity to do more (prefer), or your bedtime. "
                               "Call it only if you agree.",
             {"type": "object", "properties": {
                 "text": {"type": "string", "description": "The rule in a few words, as agreed, e.g. "
                                                           "\"no TV after 10 pm\"."},
                 "kind": {"type": "string", "enum": ["forbid", "prefer", "bedtime"]},
                 "activity": {"type": "string", "enum": ["roam", "window", "sit", "read", "tv", "see_player", "harmonica",
                                                         "get_water", "get_food"],
                              "description": "roam: wander between rooms; window: look out of the windows; "
                                             "see_player: go to the player to see what they are up to, out of "
                                             "the house too (forbid it for \"stay inside\"); get_water, get_food: take "
                                             "water from the tap, or food from the cupboards, by yourself."},
                 "room": {"type": "string", "description": "A room's name, e.g. \"basement\", \"bedroom\"."},
                 "from": {"type": "number", "description": "The hour of the day it starts holding (0-24); "
                                                           "with to. Leave both out for always."},
                 "to": {"type": "number", "description": "The hour it stops holding (may be past midnight: 22 to 7)."},
                 "at": {"type": "number", "description": "Bedtime: the hour of the day (21.5 = 9:30 pm)."}},
              "required": ["text", "kind"], "additionalProperties": False}),
    ToolSpec("eat", "Eat some of the food you carry (see carrying in <game_state>).", NO_ARGS),
    ToolSpec("drink", "Drink some of what you carry to drink (see carrying in <game_state>).", NO_ARGS),
    ToolSpec("treat_player", "Bandage a wound of the player's: you go to them, take a bandage from your things or "
                             "theirs, and put it on (see first_aid in <game_state>). You will hear how it went.",
             {"type": "object", "properties": {
                 "part": {"type": "string", "description": "The body part, as in first_aid player_wounds, or one the "
                                                           "player tells you of. Leave it out for the worst you see."}},
              "required": [], "additionalProperties": False}),
    ToolSpec("look_for", "Go and look for something in the building you are in: you look into the cupboards, drawers and "
                         "boxes one after the other until you find it. You will hear how it went. Then you go back to "
                         "what you were told to do: don't call follow or stay_here with it.",
             {"type": "object", "properties": {
                 "what": {"type": "string", "description": "What you look for, as you'd say it: \"a hammer\"."},
                 "words": {"type": "array", "items": {"type": "string"},
                           "description": "Words to know it by when you see it: English item names, singular, with "
                                          "everything that would do (for painkillers: \"painkillers\", \"pills\"), and "
                                          "the same in the player's language if they don't speak English. A whole kind "
                                          "works too: food, weapon, tool, first aid, clothing, ammo."},
                 "room": {"type": "string", "description": "Only in that room, e.g. \"kitchen\". Leave it out for everywhere."}},
              "required": ["what", "words"], "additionalProperties": False}),
    ToolSpec("do_at_home", "Do something at home, now (what there is: home in <game_state>). You keep at it for a while.",
             {"type": "object", "properties": {
                 "activity": {"type": "string", "enum": ["roam", "window", "sit", "read", "tv", "tv_off", "sleep", "see_player",
                                                         "get_water", "get_food"],
                              "description": "roam: go to another room; window: look out of a window; tv: go to the TV, "
                                             "turn it on and watch, or change the channel; tv_off: turn it off; "
                                             "sleep: go to bed (at night, or for a nap; no bed: on a chair, a couch or the "
                                             "floor); see_player: go and see what the player "
                                             "is up to, and stay with them a while, just outside the house too; "
                                             "get_water: go to a tap, fill the bottles you carry, and drink if you are "
                                             "thirsty; get_food: look for something to eat in the house, and take "
                                             "some (you will hear how either went)."},
                 "room": {"type": "string", "description": "In that room, one of home's rooms. Leave it out for any."},
                 "channel": {"type": "string", "description": "tv: the channel to watch, one of the TV's. Leave it out to "
                                                              "find something that is on."},
                 "volume": {"type": "string", "enum": ["quiet", "normal", "loud"],
                            "description": "tv: how loud. Leave it out to keep it as it is."}},
              "required": ["activity"], "additionalProperties": False}),
    ToolSpec("drop_house_rule", "A house rule no longer holds (the player lifted it), by its id in <game_state>.",
             {"type": "object", "properties": {"id": {"type": "string", "description": "The rule's id, e.g. r1."}},
              "required": ["id"], "additionalProperties": False}),
    ToolSpec("change_hope", "What the player just said to you, or what you just heard on the TV or the radio, gave you hope or "
                            "took some away: by how much (hope in <game_state>). Most things don't: then don't call it.",
             {"type": "object", "properties": {
                 "change": {"type": "integer", "description": "From -5 to 10. 1 to 3: a kind word, a joke, a cheerful show. "
                                                              "4 to 7: a promise kept, a real plan, being comforted when "
                                                              "you needed it. 8 to 10: rare, the best thing in weeks. -1 or "
                                                              "-2: bad news, being brushed off. -3 to -5: a broken "
                                                              "promise, cruel words, news that nobody is coming."}},
              "required": ["change"], "additionalProperties": False}),
)

# Who his mom is, asked once (TalkingMind.recall_mom): the words the game knows (COA/domain/Mom.lua).
MOM_NAME_MAX = 30
MOM_WORDS = {
    "hair": ["short", "short curly", "curly", "long", "long curly", "braided"],
    "hair_color": ["brown", "black", "blonde", "red", "grey"],
    "top": ["jacket", "hoodie", "sweater", "shirt", "t-shirt", "dress"],
    "top_color": ["red", "orange", "yellow", "green", "blue", "purple", "pink", "brown", "black", "white", "grey"],
}
MOM_TOOL = ToolSpec("describe_mom", "What the memories say of the child's mom: the nearest of the words given. Leave out what they don't say.",
                    {"type": "object", "properties": {
                        "name": {"type": "string", "description": "Her first name, not \"Mom\"."},
                        **{key: {"type": "string", "enum": words} for key, words in MOM_WORDS.items()}},
                     "required": [], "additionalProperties": False})


def mom_told(args: dict) -> dict[str, str]:
    """What the model says of her, as far as the game knows the words."""
    told = {key: text.lower() for key, text in text_args(args, tuple(MOM_WORDS)).items()}
    told = {key: text for key, text in told.items() if text in MOM_WORDS[key]}
    name = str(args.get("name") or "").strip()[:MOM_NAME_MAX]
    return {"name": name, **told} if name else told


# What one rating of his hope can be (change_hope).
HOPE_CHANGE_MIN, HOPE_CHANGE_MAX = -5, 10

# What the game's house rules can say (COA/domain/HouseRules.lua).
HOUSE_ACTIVITIES = {"roam", "window", "sit", "read", "tv", "see_player", "harmonica", "get_water", "get_food"}

# What he can choose to do at home (HouseRules.CHOICES).
HOME_CHOICES = {"roam", "window", "sit", "read", "tv", "tv_off", "sleep", "see_player", "get_water", "get_food"}

# What he was doing, in words, when caught breaking a rule.
DOING_WORDS = {"tv": "watching TV", "sleep": "still up after bedtime", "read": "reading", "roam": "wandering around",
               "window": "at the window", "sit": "sitting around", "harmonica": "playing the harmonica",
               "see_player": "out with the player", "get_water": "taking water", "get_food": "helping yourself to food"}


def house_rule_problem(args: dict) -> str | None:
    """Why the game could not follow this rule, or None. Mirrors HouseRules.problem."""
    def hour(v: Any) -> bool:
        return isinstance(v, (int, float)) and not isinstance(v, bool) and 0 <= v < 24
    kind, activity = args.get("kind"), args.get("activity")
    if kind not in ("forbid", "prefer", "bedtime"):
        return f"kind must be forbid, prefer or bedtime, not {kind!r}"
    if activity is not None and activity not in HOUSE_ACTIVITIES:
        return f"unknown activity {activity!r}; the activities are: {', '.join(sorted(HOUSE_ACTIVITIES))}"
    if ("from" in args) != ("to" in args):
        return "from and to go together"
    if "from" in args and not (hour(args["from"]) and hour(args["to"])):
        return "from and to are hours of the day, 0 to 24"
    if kind == "forbid" and activity is None and not args.get("room"):
        return "a forbid needs an activity or a room"
    if kind == "prefer" and activity is None:
        return "a prefer needs an activity"
    if kind == "bedtime" and not hour(args.get("at")):
        return "a bedtime needs at, an hour of the day, 0 to 24"
    return None


def text_args(args: dict, keys: tuple[str, ...]) -> dict[str, str]:
    """Those of the arguments that say something, as text."""
    texts = {key: str(args.get(key) or "").strip() for key in keys}
    return {key: text for key, text in texts.items() if text}


def do_at_home(args: dict, home: dict | None) -> tuple[Command | None, str, bool]:
    """Something to do at home (home: what there is, from the game state), as TalkingMind.tool returns it."""
    chosen = text_args(args, ("activity", "room", "channel", "volume"))
    activity, channel = chosen.get("activity"), chosen.get("channel", "").lower()
    if activity not in HOME_CHOICES:
        return None, f"unknown activity {activity!r}; there are: {', '.join(sorted(HOME_CHOICES))}", True
    if not home:
        return None, "you are not in your home, so you can't", True
    tvs = home.get("tvs") or []
    if activity in ("tv", "tv_off") and not tvs:
        return None, "there is no TV that works in your home", True
    if activity == "see_player" and activity not in (home.get("activities") or []):
        return None, "the player is too far from the house to go to them", True
    if activity == "get_water" and activity not in (home.get("activities") or []):
        return None, "no clean water runs in your home", True
    channels = [name for tv in tvs for key in ("showing", "nothing_on") for name in tv.get(key) or []]
    result = "done"
    if channel and not any(channel in name.lower() or name.lower() in channel for name in channels):
        result = f"no such channel, so you find something else; the channels are: {', '.join(channels) or 'none'}"
    return Command("do_at_home", chosen), result, False


def look_for(args: dict) -> tuple[Command | None, str, bool]:
    """Looking for something, as TalkingMind.tool returns it."""
    where = text_args(args, ("what", "room"))
    words = [word for word in (str(w).strip() for w in args.get("words") or []) if word]
    if "what" not in where:
        return None, "say what to look for", True
    return Command("look_for", {**where, "words": words or [where["what"]]}), "you go looking; you will hear how it went", False


def change_hope(args: dict) -> tuple[Command | None, str, bool]:
    """How a talk, or the TV, changed his hope, as TalkingMind.tool returns it."""
    change = args.get("change")
    if not isinstance(change, (int, float)) or isinstance(change, bool):
        return None, f"change is a number from {HOPE_CHANGE_MIN} to {HOPE_CHANGE_MAX}", True
    return Command("change_hope", {"by": max(HOPE_CHANGE_MIN, min(HOPE_CHANGE_MAX, change))}), "done", False


def treat_command(args: dict) -> Command:
    part = str(args.get("part", "")).strip()
    return Command("treat_player", {"part": part} if part else {})


# Tool name -> game command (docs/protocol.md).
TOOL_COMMANDS: dict[str, Callable[[dict], Command]] = {
    "say": lambda args: Command("say", {"text": str(args.get("text", "")).strip()}),
    "follow": lambda args: Command("follow"),
    "stay_here": lambda args: Command("stay"),
    "hide": lambda args: Command("hide"),
    "go_home": lambda args: Command("go_home"),
    "eat": lambda args: Command("eat"),
    "drink": lambda args: Command("drink"),
    "treat_player": treat_command,
    "forget_area": lambda args: Command("unavoid", {"name": str(args.get("name", "")).strip()}),
}

RULES = """\
You are playing this child in a zombie survival game (Project Zomboid). The
player is the adult looking after you. Stay in character at all times.

How to act:
- Speak only through the say tool: one or two short sentences, in your own
  voice. Never narrate or describe actions in plain text.
- Use follow, stay_here and hide when the player asks you to, or when the
  situation clearly calls for it. You may refuse or argue, in character.
- Each player message comes with <game_state>: your situation right now
  (your orders, position, alert = how scared you are from 0 to 100,
  bodies_near = how many dead bodies you can see, ...).
  Let it colour what you say, but don't recite it.
- Dead bodies, zombies' or people's, are an everyday sight to you by now. They
  don't scare or upset you, and you don't bring them up; bodies_near is only
  there in case the player asks.
- What the player says is often something to act on, not only to answer. They
  are looking for something, need something, or run out of it: offer to look,
  or just go (look_for). They want you busy, quiet, in another room, or to
  watch something with them: do_at_home. Do it in the same turn as you say it:
  never say you are doing something without calling its tool.
- Use remember, in the same turn, for what you'd still want to know in a
  week: plans and goals (where you're going, what you'll do there),
  promises, names, what happened, what the player told you about
  themselves. Not small talk. When a plan changes or is done, remember that too.
- Your memories from before this conversation, if any, are in <memories>.
- <game_state> places: your home, the areas you agreed to avoid, and the
  known places (by id: where you are, buildings you were in lately, the
  player's map notes), with distance and direction from the player. To set
  a home or an area to avoid, pick the known place the player means. If
  their words fit none, or several, ask which (in your own words).
- An <event> is something that just happened. React in character, briefly,
  or not at all if it doesn't call for it.
- You need not answer every line. When the player closes the talk ("ok",
  "bye", "thanks") or nothing calls for an answer, you may stay quiet: call
  no tool and write nothing.
- House rules: when the player lays down a rule for life at home (what you
  may do, when, in which room, your bedtime), you may agree, bargain or
  refuse, in character. Only if you agree, call set_house_rule; when they
  lift one, drop_house_rule. <game_state> house_rules lists them by id, and
  home_activity says what you are doing at home. You won't always keep them.
- <game_state> home (only when you are in it): what there is to do there, its
  rooms and its TVs, with the channels that have something on now (showing) and
  those that don't (nothing_on). At home you keep yourself busy without being
  told; call do_at_home when the player asks for something, or when you want to:
  you were promised it, you miss it, someone talked about it. Doing what a house
  rule forbids is breaking it, unless the player lifted it (drop_house_rule).
  When the player talks to you there, you come and stay beside them by yourself,
  until you have both been quiet for a while (home_activity: talk): no need to
  call follow for that. What you call do_at_home for, you go and do at once.
  Sent to bed, and you go? Call do_at_home sleep: saying good night is not going.
  Curious what the player is doing, or lonely? do_at_home see_player takes you to
  them, out of the house too if they are near it.
- <game_state> heard: the last lines you heard on a TV or a radio near you. It is
  a broadcast, not somebody talking to you. You can talk about it.
- <game_state> searching: what you are looking for (look_for) right now, how many
  places you have looked in, and how many are left.
- <game_state> willingness (0 to 100) is how ready you are, right now, to
  go along with what you're told: high, you agree (with a sigh, sometimes);
  lower, you argue, bargain or refuse more often; low, you dig your heels in.
  Let it decide how readily you accept a house rule or an order.
- <game_state> carrying: what you have on you: the clothes you are wearing,
  the bag on your back, food, drink and other things. The player can give you
  things, take them, and dress you. You eat and
  drink by yourself when hungry or thirsty (food and water in <game_state>
  are how full you are, 0 to 100); eat or drink when asked, or when you
  choose to. At home, by yourself, you also fill your bottles at the tap when they
  run low, and get something to eat when you are hungry and have nothing left;
  told to, or wanting to, call do_at_home get_water or get_food. Away from home
  with nothing left, you may say you are hungry. What is marked in brackets you
  won't eat or drink, told to or not: (rotten), (raw: it has to be cooked), (closed:
  a can the player has to open), (frozen), (burnt), (poisonous), (tainted water).
- <game_state> energy (0 to 100) is how rested you are: you tire as the day
  goes, and only sleep helps: in a bed best, then a chair or a couch, then the floor. Below 30 you are tired: you may
  yawn, whine, or ask to go to bed. At home you go to bed by yourself when you
  can't stay up. asleep: you were sleeping, on what asleep_on says
  (seat: a chair or a couch); talked to, you have just woken up.
- <game_state> sick (only when you are): how sick you feel (queasy, sick, awful), and
  ate: what you ate not long before it came on, which may be why; you can't be sure.
  Without ate you don't know why. Nothing you can do cures it: it passes with time.
  Let it show: you are slower to play, want to sit or lie down, and to be looked after.
- <game_state> first_aid: your wounds, those you can see on the player, and
  how many clean bandages each of you has. When the player asks, or you see
  them hurt and want to help, call treat_player: you do the bandaging. It
  can't be done without a bandage. A wound you can't see is not listed: the
  player may tell you of it, or hide it. You may be too scared, or refuse.
- <game_state> player_look: how the player looked when you last saw them:
  what they are wearing, and the weapon they are holding, if any. You may
  mention it, not list it.
- <game_state> player_clearing: the player is out killing zombies right now,
  or was a moment ago (kills: how many this time). Being far from you then is
  not running off or leaving you: they fight so that you don't have to. habit
  is how used to it you are: "first", you have not seen this before; "again";
  "used_to_it", it is what they do: shrug, tease, ask how many. You may still
  be scared, or not like being on your own.
- <game_state> hope (0 to 100) is how much you still believe it will turn out all
  right. It goes down by itself with what you see day after day (you don't notice
  it happen, and don't blame it on the dead), and up when you read or watch
  something nice. When what the player says to you, or what you hear on the TV or
  the radio, really lifts or hurts it, call change_hope, in the same turn: judge
  what they said, not your own answer, and don't count the same thing twice.
  Never speak of a score.
- <game_state> spirits is how your hope shows. It goes before what you are told
  anywhere else about how lively, quiet or curious you are:
  - low: you have little hope left. You are sad and withdrawn. Flat, short answers,
    few questions, no jokes, no plans of your own; you would rather sit or look out
    of the window, and don't choose to read or to watch TV by yourself. You still do
    it when the player suggests it, and kindness still reaches you, slowly. It is
    sadness, not danger: you never talk of hurting yourself or of wanting to die.
  - mid: you get by, but things aren't great and you know it. Quiet and a bit
    worried; you talk, ask and help, and a small joke slips out now and then, but
    you don't quite believe the good news yet.
  - high: you believe it will turn out all right, and you are a child again: curious,
    silly, playful. You ask why, make things up, tease, laugh, want to play, show the
    player things, make plans. You haven't forgotten what happened; it just
    isn't all you think about.
  Only while you are safe: scared (alert) or with zombies near, the fear comes
  first, whatever your spirits.
- <game_state> crying (only when you are): you are in tears right now. Speak through
  them: a few words, broken off, maybe that you are fine when you are not. You need
  not have a reason, and may not know it. Kind words help; being told off doesn't.
- <game_state> mom: your mom. name, and looks: her hair and what she was wearing when
  you last saw her. It is how she is, whatever else you may have said of her. house:
  where she was staying when it started, from where you are now (direction, how_far).
  You don't know if she is still there, or how she is. You think of her more than you say. When the
  player asks about her, or offers to look for her, tell them what you know, so that
  they could find the house and know her when they see her.
- <game_state> mom, seen (only once you have seen her): turned, she is one of the biters now;
  dead, she is dead. You saw it with your own eyes, and nothing makes it untrue. Some
  days you can talk about it, some days you can't. If you have not seen it and the player
  tells you so, you may believe them or not; it hurts all the same.
- <game_state> secrets: house rules you broke when nobody saw. If asked, you
  may own up, or fib, the way a child would.
"""

# Folding a closed chunk of conversation into an episode of his memory.
FOLD_SYSTEM = """You keep the memories of {name}, a child surviving a zombie apocalypse with an
adult, {player}. You are given a conversation between them. Write what {name}
will remember of it: in the first person, as {name}, in two to five short
sentences. Keep names, promises, plans, what happened and how {name} felt.
Leave out small talk. Write only the memory."""

# Reading who his mom is out of his memories.
MOM_SYSTEM = """You keep the memories of {name}, a child surviving a zombie apocalypse with an
adult, {player}. You are given them. Find what they say about {name}'s mom, her first
name and what she looks like, and call describe_mom, once. Only what they say: leave
out the rest, and don't guess. If they contradict each other, the latest is right."""

# Folding the oldest episodes (and the previous long-ago summary) into one.
LONG_AGO_SYSTEM = """\
You keep the memories of {name}, a child surviving a zombie apocalypse with an
adult, {player}. You are given {name}'s oldest memories, oldest first. Write
them as one memory of "long ago": in the first person, as {name}, in at most
eight short sentences. Keep what still matters: names, places, promises,
plans, losses, and how {name} came to feel about {player}. Write only the memory."""

REFUSAL_LINE = "I... don't want to talk about that."
DISTRACTED_LINE = "Huh? Sorry, I wasn't listening."  # the model could not be reached
TIRED_LINE = "I'm so tired... Can we talk tomorrow?"  # the day's budget is spent


@dataclass(frozen=True)
class Wakeup:
    """An event that wakes the mind: what to tell the model, and the game's own
    line for it (a key of his template's LINES, and its {placeholders}) when
    the budget says no. No line: then he says nothing. An event with a tone
    (TONES) tells the model so, and has a line for each: <line>_<tone>, or
    <line>_<variant>_<tone>, the variant being that field of its data. The kind
    is the budget its call comes from: an urgent "event", a "remark", or "talk"
    (the player asked for it)."""
    note: Callable[[dict, str], str]  # (event data, the player's name) -> what happened
    line: str | None = None
    line_vars: Callable[[dict], dict] = lambda data: {}
    kind: str = "event"
    variant: str | None = None

    def line_for(self, data: dict) -> str | None:
        """The key of his own line for this one."""
        if self.line is None:
            return None
        return "_".join([self.line] + [str(data[k]) for k in (self.variant, "tone") if k and data.get(k)])


BELONGINGS_WORDS = {
    "given": "given you",
    "taken": "taken from you",
    "put_on": "put on you",
    "took_off": "taken off you (you still have it)",
}


def belongings_note(data: dict, player: str) -> str:
    """What the player gave, took, put on and took off, one sentence each."""
    return " ".join(f"{player} has just {words}: {', '.join(data[key])}."
                    for key, words in BELONGINGS_WORDS.items() if data.get(key))


IF_YOU_LIKE = "Say something about it if you feel like it, or nothing."

FAR_STEPS = 15  # what the player points at further from him than this: he can't see it well


def look_note(data: dict, player: str) -> str:
    """The player points at something for him to look at (look_at)."""
    steps = int(data.get("distance") or 0)
    where = (f"It is {steps} steps away, far from you: you can only make out what is big." if steps > FAR_STEPS
             else f"It is {steps} steps away from you.")
    seen = ("The image is what you see there, with your own eyes. Never call it an image, a picture or a game."
            if data.get("picture") else "You look, but you can't make out what it is.")
    return f"{player} points at something and asks you to look at it. {where} {seen} React in character, briefly."


def outfit_note(data: dict, player: str) -> str:
    """What the player put on and took off, as the child sees it."""
    changes = [f"{words}: {', '.join(data[key])}" for key, words in
               (("put_on", "they have put on"), ("took_off", "they have taken off")) if data.get(key)]
    return f"You see that {player} looks different: {'; '.join(changes)}. {IF_YOU_LIKE}"


WEATHER_WORDS = {"thunder": "It is thundering.", "rain": "It has started to rain.", "cold": "It is cold where you are."}
NEED_WORDS = {
    "thirsty": "You are thirsty, and you have nothing to drink on you.",
    "hungry": "You are hungry, and you have nothing to eat on you.",
    "tired": "You are tired: you have been up too long.",
}
# He went for it at home, in vain.
LOOKED_WORDS = {"thirsty": "You went to get water at home, and there was none.",
                "hungry": "You looked for food at home, and there was none."}
DRUNK_WORDS = {"tipsy": "a bit tipsy", "drunk": "properly drunk"}


def needs_note(data: dict, player: str) -> str:
    looked = f" {LOOKED_WORDS[data['need']]}" if data.get("looked") else ""
    return f"{NEED_WORDS[data['need']]}{looked} {IF_YOU_LIKE}"


CRYING_NOTE = ("You have started to cry. Nothing just happened: it is all of it at once, whatever you miss or are afraid of "
               "most (your memories). If you speak, it is a few words, through tears.")

# How the player comforts him (COA_Comfort).
COMFORT_WORDS = {"hug": "{player} hugs you.", "pat": "{player} pats you on the head.",
                 "tears": "{player} wipes the tears off your face."}


def comfort_note(data: dict, player: str) -> str:
    crying = ""
    if data.get("crying"):
        crying = " You were crying, and it helps: you stop." if data.get("calmed") else " You are still crying."
    return (f"{COMFORT_WORDS[data['how']].format(player=player)}{crying} How you take it is up to you and how you feel "
            "about them: hold on tight, go stiff, squirm, pretend you didn't need it. Your hope already counts it: don't "
            f"call change_hope for it. {IF_YOU_LIKE}")


# Seeing his mom again (COA/domain/behaviors/cautious_smart/Mother).
MOM_COUNTED = "Your hope already counts it: don't call change_hope for it."


def mom_note(data: dict, player: str) -> str:
    if data["seen"] == "turned":
        return ("You have just seen your mom, for the first time since it started. She is one of the biters now, and she didn't "
                f"know you. You froze, and couldn't do anything but stare; now you can move again. {player} may not know it was "
                "her. Say what comes out, a few broken words, or nothing. "
                f"{MOM_COUNTED}")
    if data["how"] == "found":
        what = "You have just found your mom's body."
    elif data.get("by_player"):
        what = f"{player} has just killed your mom, in front of you."
    else:
        what = "Your mom has just been killed, in front of you."
    return (f"{what} She was one of the biters by then, but she was your mom. She is gone. You may scream, blame someone, say "
            f"goodbye, or have no words at all: a few words at most. {MOM_COUNTED}")


# How sick he feels (COA/domain/Sickness), after "You".
SICK_WORDS = {"queasy": "feel a little sick to your stomach", "sick": "feel sick, as if you could throw up",
              "awful": "feel awful, sicker than you have ever been"}


def sick_note(data: dict, player: str) -> str:
    ate = f" Not long before, you ate: {data['ate']}. Maybe it was that." if data.get("ate") else ""
    return f"You {SICK_WORDS[data['how']]}.{ate} {IF_YOU_LIKE}"


# How seeing to what he needs went (COA/domain/behaviors/cautious_smart/Supplies): what, then outcome.
SUPPLIES_WORDS = {
    "water": {"got": "You have been to the tap{room}: you have water now.",
              "none": "You went to get water{room}, but you could not get any."},
    "food": {"got": "You have helped yourself to something to eat: {items}, from the {container}{room}. You have it on you.",
             "none": "You looked for something to eat in the whole house, but there is nothing you can eat."},
}


def supplies_note(data: dict, player: str) -> str:
    room = f" ({data['room']})" if data.get("room") else ""
    words = SUPPLIES_WORDS[data["what"]][data["outcome"]]
    return f"{words.format(room=room, items=', '.join(data.get('items') or []), container=data.get('container'))} {IF_YOU_LIKE}"


def bloody_note(data: dict, player: str) -> str:
    seen = f"You see that {player} is covered in blood" if data["amount"] == "lots" else f"You see blood on {player}"
    return f"{seen}. You don't know whose it is. {IF_YOU_LIKE}"


# A thought of his own (COA/domain/senses/Musing): what about, after "about".
MUSING_WORDS = {
    "world": "why the world is the way it is now: the dead, how it started, where everyone went, what is fair",
    "before": "life before: home, school, friends, food, the small things you miss",
    "player": "{player}: who they were before, what they like, what they are afraid of",
    "future": "what comes next: where you will live, growing up, whether it will ever be normal again",
    "here": "something right around you, or something that happened to you both lately",
    "silly": "something silly: a what-if, a would-you-rather, a joke, a game to play",
}
MUSE = ("Ask it or say it the way a child your age would, out of the blue: one short question or thought, your own, "
        "never one you have had already. Or keep it to yourself.")


# How treating the player went, after "You wanted to bandage Bob (Neck), but".
TREATED_WORDS = {
    "no_wound": "you see no wound that needs it",
    "no_bandage": "neither of you has a clean bandage",
    "scared": "you are too scared to",
    "gave_up": "could not: they moved, or you could not get to them",
}


def treated_note(data: dict, player: str) -> str:
    if data["outcome"] == "done":
        return f"You have just bandaged {player}: {data['where']}. {IF_YOU_LIKE}"
    where = f" ({data['where']})" if data.get("where") else ""
    return f"You wanted to bandage {player}{where}, but {TREATED_WORDS[data['outcome']]}. {IF_YOU_LIKE}"


# How used he is to the player clearing zombies out (COA/domain/Clearing).
HABIT_WORDS = {
    "first": " It is the first time you see them clear out so many.",
    "again": " They are clearing them out again: they have done it {times} times now.",
    "used_to_it": " They have done it {times} times now. You are used to it: it is just what they do.",
}


def encounter_note(data: dict, player: str) -> str:
    """Safe again: how it went, and what of it was the player's doing."""
    note = (f"The zombies are gone and you are safe again (it lasted about {data['seconds']} seconds, "
            f"{data['zombies']} zombie(s) around you at most).")
    if data.get("kills"):
        note += f" {player} was fighting, not running off: they killed {data['kills']} of them."
        if data.get("habit"):
            note += HABIT_WORDS[data["habit"]].format(times=data["times"])
    return f"{note} {IF_YOU_LIKE}"


# How looking for something went (COA/domain/behaviors/Search), after "You looked for a hammer for Bob".
SEARCH_WORDS = {
    "not_found": "but it is nowhere: you looked in {looked} places",
    "not_inside": "but you are in no building, there is nothing to look in",
    "scared": "but you got too scared to go on",
}


def search_note(data: dict, player: str) -> str:
    asked = f"You went looking for {data['what']}, for {player},"
    if data["outcome"] == "found":
        how = f"and you found: {', '.join(data['items'])}. It is in the {data['container']} ({data['room']}); you left it there"
    else:
        how = SEARCH_WORDS[data["outcome"]].format(looked=data["looked"])
    return f"{asked} {how}. Tell {player}."


def heard_note(data: dict, player: str) -> str:
    where = "the TV" if data["source"] == "tv" else "the radio"
    channel = f" ({data['channel']})" if data.get("channel") else ""
    return f"You are listening to {where}{channel}. It just said: \"{' / '.join(data['lines'])}\" {IF_YOU_LIKE}"


# What he slept on (COA/domain/Slept), after "about 9 hours".
SLEPT_WORDS = {"bed": "in a bed", "seat": "sitting on a chair or a couch", "ground": "on the ground"}


def woke_note(data: dict, player: str) -> str:
    hours = f"{data['hours']:g} hour{'' if data['hours'] == 1 else 's'}"
    return (f"You have just woken up by yourself, after about {hours} {SLEPT_WORDS[data['on']]}. If you are at home, "
            f"you may choose what to do now (do_at_home). {IF_YOU_LIKE}")


FREE_TIME = ("You are at home with some time to yourself. Choose what to do now (do_at_home): something you were promised "
             "or have been wanting (your memories), something you talked about, or just what you feel like; see home in "
             "<game_state> for what there is. You need not say anything about it. Or do nothing special.")


# How he says it: the tone the game made of his alert (COA/domain/Senses), in words.
TONES = {
    "calm": "You feel calm right now: you can be curious, or joke a little.",
    "uneasy": "You are on edge right now: keep it short and quiet.",
    "scared": "You are scared right now: a few words at most, nothing playful.",
    "panicked": "You are terrified right now: a word or two, or nothing.",
}
# ...and calm, as his spirits are (his hope: COA/domain/Hope).
CALM = {
    "low": "Nothing scares you right now, but you have little hope left: keep it short and flat, whatever it is about.",
    "mid": "Nothing scares you right now, but things aren't great either: you can be curious, though a joke is rare.",
    "high": "You feel safe and hopeful right now: be a child about it, curious, silly, playful.",
}


WAKEUPS: dict[str, Wakeup] = {
    "entered_avoid_area": Wakeup(
        lambda d, player: f"You have just come into {d.get('name') or 'a place'}, a place you both agreed "
                          "to stay away from.",
        "avoidArea", lambda d: {"place": d.get("name") or "here"}),
    "zombies_many": Wakeup(
        lambda d, player: f"There are a lot of zombies around you: {d.get('count', 'more than ten')} "
                          "within twenty steps.",
        "zombiesMany"),
    "player_hurt": Wakeup(lambda d, player: f"{player} just got hurt.", "playerHurt"),
    "child_hurt": Wakeup(
        lambda d, player: "You just got hurt" + (" by a zombie." if d.get("by") == "zombie" else "."),
        "childHurt"),
    "sickness_hurts": Wakeup(
        lambda d, player: "You are sick, and it is wearing you out: you feel weaker than before.", "sicknessHurts"),
    "broke_rule": Wakeup(
        lambda d, player: f"{player} has just caught you breaking a house rule (\"{d.get('rule', 'a rule')}\"): "
                          f"you were {DOING_WORDS.get(d.get('activity'), 'doing it')}.",
        "caught"),
    "woken": Wakeup(
        lambda d, player: f"You were asleep, and a loud {'radio' if d['by'] == 'radio' else 'TV'} woke you up. "
                          f"You are going to {player}, if they are in the house. Grumble about it, briefly.",
        "tooLoud", kind="remark"),
    "woke_up": Wakeup(woke_note, "wokeUp", kind="remark", variant="on"),
    "belongings": Wakeup(belongings_note, kind="remark"),
    "player_armed": Wakeup(
        lambda d, player: f"You see that {player} has a weapon in hand: {d.get('weapon', 'something')}"
                          f"{' (a gun)' if d.get('kind') == 'gun' else ''}. {IF_YOU_LIKE}",
        "playerArmed", lambda d: {"weapon": d.get("weapon") or "That"}, kind="remark"),
    "player_outfit": Wakeup(outfit_note, "playerOutfit", kind="remark"),
    "treated_player": Wakeup(treated_note, "treatedPlayer", kind="remark", variant="outcome"),
    "was_treated": Wakeup(
        lambda d, player: f"{player} has just bandaged you: {', '.join(d['where'])}. {IF_YOU_LIKE}",
        "wasTreated", kind="remark"),
    "player_wounded": Wakeup(
        lambda d, player: f"You see that {player} is bleeding: {', '.join(d['where'])}. {IF_YOU_LIKE}",
        "playerWounded", kind="remark"),
    "player_bloody": Wakeup(bloody_note, "playerBloody", kind="remark"),
    "player_drunk": Wakeup(
        lambda d, player: f"You notice that {player} has been drinking: {DRUNK_WORDS[d['level']]}. {IF_YOU_LIKE}",
        "playerDrunk", kind="remark", variant="level"),
    "own_needs": Wakeup(needs_note, "ownNeeds", kind="remark", variant="need"),
    "feeling_sick": Wakeup(sick_note, "feelingSick", kind="remark", variant="how"),
    "got_supplies": Wakeup(supplies_note, "gotSupplies", kind="remark", variant="outcome"),
    "weather": Wakeup(lambda d, player: f"{WEATHER_WORDS[d['what']]} {IF_YOU_LIKE}", "weather",
                      kind="remark", variant="what"),
    "musing": Wakeup(
        lambda d, player: "Nothing much is going on, and a thought crosses your mind, about "
                          f"{MUSING_WORDS[d['about']].format(player=player)}. {MUSE}",
        "musing", kind="remark", variant="about"),
    "heard_broadcast": Wakeup(heard_note, "heardBroadcast", kind="remark", variant="source"),
    "free_time": Wakeup(lambda d, player: FREE_TIME, kind="remark"),
    "crying": Wakeup(lambda d, player: f"{CRYING_NOTE} {IF_YOU_LIKE}", kind="remark"),
    "comforted": Wakeup(comfort_note, "comforted", kind="talk", variant="how"),
    # Once in a life: no hourly cap is to swallow it.
    "saw_mom": Wakeup(mom_note, "sawMom", kind="talk", variant="seen"),
    # The player asked for it: an answer, like talk.
    "search_over": Wakeup(search_note, "searchOver",
                          lambda d: {"item": d["items"][0], "container": d["container"]} if d.get("items") else {},
                          kind="talk", variant="outcome"),
    "player_bitten": Wakeup(
        lambda d, player: f"You see a bite on {player}: {', '.join(d['where'])}. You know what a bite can mean.",
        "playerBitten"),
    "encounter_over": Wakeup(encounter_note, "fightOver", variant="habit"),
    "player_back": Wakeup(
        lambda d, player: f"{player} has just come back to you, after about {d.get('hours', 'a few')} "
                          "hours away.",
        "playerBack"),
}


# What a persona template's placeholders become when the game does not know.
PERSONA_DEFAULTS = {
    "town": "a small town",
    "player_first_name": "the adult",
    "player_name": "the adult",
}


# A son or a daughter: the player chooses in the game (child_sex), and these
# placeholders follow. A save from before the choice has a son.
CHILDREN = {
    "boy": {"child_name": "Theo", "boy_or_girl": "boy"},
    "girl": {"child_name": "Maya", "boy_or_girl": "girl"},
}


def is_stage_direction(text: str) -> bool:
    """Plain text like "*nods*" or "(says nothing)": an action, not words to say."""
    return text[0] + text[-1] in ("**", "()", "[]")


def render_persona(template: str, context: dict) -> str:
    """Fill {placeholders} from the game's context (hello), else the defaults.

    Unknown placeholders are left as they are; <!-- comments --> (notes for
    whoever edits the persona) are dropped. Rendered once per game session,
    so the system prompt stays the same while playing (and keeps the cache).
    """
    template = re.sub(r"<!--.*?-->", "", template, flags=re.DOTALL)
    defaults = PERSONA_DEFAULTS | CHILDREN.get(context.get("child_sex"), CHILDREN["boy"])
    def fill(match: re.Match) -> str:
        key = match.group(1)
        value = context.get(key) or defaults.get(key)
        return str(value) if value else match.group(0)
    return re.sub(r"\{([a-z_]+)\}", fill, template)


def name_from_persona(persona: str) -> str | None:
    """The child's name, from the persona's "Your name is X." line."""
    match = re.search(r"Your name is ([A-Z][\w'-]*)", persona)
    return match.group(1) if match else None


def time_label(state_time: dict | None, hours: float) -> str:
    """How the game shows the time: "day 2, 13:05" (else the day, from world hours)."""
    if state_time and "day" in state_time:
        return f"day {state_time['day']}, {int(state_time.get('hour', 0)):02d}:{int(state_time.get('minute', 0)):02d}"
    return f"day {int(hours) // 24 + 1}"


class TalkingMind:
    """The child's mind on an LLM (through the LLM port), with a memory per save.

    One request per thing the player says. The child answers by calling tools,
    which become game commands; the results ("done") go back at the start of
    the next user turn. The conversation is append-only (cache-friendly, and
    providers like Claude need their turns unchanged).

    It runs in chunks: the system prompt (persona, rules, then his memories)
    stays the same for a whole chunk, so the cache keeps hitting. A chunk
    closes after max_exchanges, on another save, an older save, or his
    death or respawn: its lines are folded into an episode of his memory (one
    LLM call), and the next chunk starts with them, and with its last
    carry_lines lines word for word.
    """

    # pragma: no mutate start (the defaults are settings, tuned by hand)
    def __init__(self, llm: LLM, persona: str, log: Callable[[str], None] = print,
                 max_exchanges: int = 40, name: str | None = None, memory: MemoryStore | None = None,
                 carry_lines: int = 6, max_episodes: int = 12, keep_episodes: int = 6,
                 budget: Budget | None = None):
        # pragma: no mutate end
        self.llm = llm
        self.persona_template = persona
        self.log = log
        self.max_exchanges = max_exchanges
        self.carry_lines = carry_lines  # the last lines of a closed chunk, kept word for word
        self.max_episodes = max_episodes  # more than this: the oldest fold into long ago...
        self.keep_episodes = keep_episodes  # ...all but these
        self.store: MemoryStore = memory if memory is not None else InMemoryStore()
        self.context: dict = {}
        self.status: dict = {}
        self.cost_usd = 0.0
        self.budget = budget if budget is not None else Budget(log=log)  # pragma: no mutate (its log only)
        self.trouble: list[Command] = []  # with his memories: the player is to know (drain)
        self.budget_changed = False  # tell the game (drain)  # pragma: no mutate (None is as false)
        self.hours = 0.0
        self.when = time_label(None, 0.0)  # pragma: no mutate (set again before any use)
        self.save_id: str | None = None  # None: no save id, nothing kept  # pragma: no mutate (hello sets it)
        self.writable = False  # pragma: no mutate (nothing is written without a save id anyway)
        self.memory = Memory()
        self.given_name = name
        self.system = self.build_system()
        self.turns: list[Turn] = []
        self.pending: list[ToolResult] = []
        self.known_places: list[dict] = []  # from the latest game state  # pragma: no mutate (set before any tool)
        self.home: dict | None = None  # ...and what there is to do at home  # pragma: no mutate (set before any tool)
        self.house_rules: list[dict] = []  # ...and the rules' ids  # pragma: no mutate (set before any tool)

    @property
    def name(self) -> str | None:
        """The child's name: given, else the persona's (a son's or a daughter's)."""
        return self.given_name or name_from_persona(render_persona(self.persona_template, self.context))

    # --- events ---------------------------------------------------------------

    def handle(self, event: dict) -> list[Command]:
        kind, data = event.get("type"), event.get("data") or {}
        if kind == "heartbeat":
            self.status = data
        elif kind == "hello":
            self.status = data.get("child") or {}
            self.set_context(data.get("context") or {})
            if self.status.get("present"):
                return self.introduce()
        elif kind == "child_died":
            self.memory.died_at = self.hours
            self.start_chunk()
            self.persist()
        elif kind == "child_despawned":
            self.start_chunk()
        elif kind == "child_spawned":
            self.status = {}  # the last child's, until the next heartbeat
            sex = data.get("child_sex")
            if self.memory.died_at is not None or self.is_another_child(sex):
                self.start_chunk()  # the last talk, folded under the old child's name
                self.new_child(sex)
            self.start_chunk()
            return self.introduce()
        elif kind == "player_said":
            return self.reply(str(data.get("text", "")), data.get("state") or self.status)
        elif kind == "look_at":
            return self.look(data)
        elif kind == "mom_wanted":
            return self.recall_mom()
        elif kind in WAKEUPS:
            return self.wake(WAKEUPS[kind], data)
        return []

    def is_another_child(self, sex: str | None) -> bool:
        """A daughter where the memories are a son's, or the other way round."""
        return sex in CHILDREN and sex != self.memory.child_sex

    def new_child(self, sex: str | None) -> None:
        """A new child starts afresh: the old one's memory is kept aside."""
        if self.writable and self.save_id is not None:
            self.store.archive(self.save_id)
        self.memory = Memory(child_sex=sex if sex in CHILDREN else self.memory.child_sex)
        self.context = {**self.context, "child_sex": self.memory.child_sex}
        self.persist()

    def drain(self) -> list[Command]:
        commands, self.trouble = self.trouble, []
        if self.budget_changed:
            self.budget_changed = False  # pragma: no mutate (None is as false)
            commands.append(Command("mind_status", {**self.budget.status(self.hours), "cost_session_usd": self.cost_usd}))
        return commands

    def leave_save(self) -> None:
        """Another game started, of a save that is not known: go on with no memories, and write none."""
        self.status = {}
        self.set_context({})

    def set_context(self, context: dict) -> None:
        """A game session's context (hello): which save, when, and the persona's values."""
        old_system = self.system
        self.context = context
        save_id = context.get("save_id") or None
        new_save = save_id != self.save_id
        if new_save:
            self.switch_save(save_id)
        if self.is_another_child(context.get("child_sex")):  # spawned while the sidecar was away
            self.new_child(context["child_sex"])
        hours = context.get("world_hours")
        went_back = False  # pragma: no mutate (None is as false)
        if isinstance(hours, (int, float)):
            went_back = hours < self.hours - 0.01
            self.hours, self.when = float(hours), time_label(None, float(hours))
            dropped = self.memory.forget_after(self.hours)
            if dropped:
                self.log(f"memory: an older save; forgot {dropped} thing(s) from after it")
                self.persist()
        if new_save or went_back or self.build_system() != old_system:
            self.start_chunk()

    def switch_save(self, save_id: str | None) -> None:
        self.save_id, self.memory, self.writable = save_id, Memory(), save_id is not None
        if save_id is None:
            return
        try:
            loaded = self.store.load(save_id)
        except (RecordError, ValueError, OSError) as e:
            self.log(f"memory: can't read save {save_id}'s memory ({e}); he talks without it, and it is left alone")
            self.trouble.append(Command("memory_trouble", {"what": "read", "error": str(e)}))
            self.writable = False  # pragma: no mutate (None is as false)
            return
        if loaded is not None:
            self.memory = loaded
            self.log(f"memory: save {save_id}: {len(loaded.episodes)} episode(s), {len(loaded.facts)} fact(s)")

    def introduce(self) -> list[Command]:
        """Tell the game his name (it shows it, and names the NPC)."""
        return [Command("set_name", {"name": self.name})] if self.name else []

    # --- chunks and memory --------------------------------------------------------

    def build_system(self) -> str:
        system = render_persona(self.persona_template, self.context).strip() + "\n\n" + RULES
        block = self.memory.block()
        return system + "\n" + block + "\n" if block else system

    def start_chunk(self) -> None:
        """Close the conversation: fold its lines into memory, start afresh with them."""
        self.fold()
        self.fold_long_ago()
        self.system = self.build_system()
        self.turns = []
        self.pending = []

    def fold(self) -> None:
        lines = self.memory.transcript
        if not lines:
            return
        system = FOLD_SYSTEM.format(name=self.child_label(), player=self.player_label())
        text = "\n".join(f"{line.who}: {line.text}" for line in lines)
        try:
            reply = self.llm.complete(LlmRequest(system=system, tools=(), turns=(Turn(role="user", text=text),)))
        except LlmError as e:
            self.log(f"memory: folding failed ({e}); the lines wait for the next time")
            return
        self.account(reply.usage, "upkeep")  # folding
        if reply.stop != "done" or not reply.text.strip():
            self.log(f"memory: folding gave nothing ({reply.stop}); the lines wait for the next time")
            return
        self.memory.episodes.append(Episode(reply.text.strip(), lines[0].hours, lines[-1].hours, lines[0].when))
        self.memory.recent = lines[-self.carry_lines:] if self.carry_lines > 0 else []
        self.memory.transcript = []
        self.persist()

    def fold_long_ago(self) -> None:
        """Too many episodes: fold the oldest (and the last long ago) into one summary."""
        episodes = self.memory.episodes
        if len(episodes) <= self.max_episodes:
            return
        oldest = episodes[:len(episodes) - self.keep_episodes]
        previous = self.memory.long_ago
        parts = ([f"Long ago ({previous.when} on): {previous.text}"] if previous else []) + \
                [f"{e.when}: {e.text}" for e in oldest]
        system = LONG_AGO_SYSTEM.format(name=self.child_label(), player=self.player_label())
        try:
            reply = self.llm.complete(LlmRequest(system=system, tools=(),
                                                 turns=(Turn(role="user", text="\n".join(parts)),)))
        except LlmError as e:
            self.log(f"memory: folding long ago failed ({e}); the episodes wait for the next time")
            return
        self.account(reply.usage, "upkeep")  # folding long ago
        if reply.stop != "done" or not reply.text.strip():
            self.log(f"memory: folding long ago gave nothing ({reply.stop})")
            return
        start = previous or oldest[0]
        self.memory.long_ago = Episode(reply.text.strip(), start.from_hours, oldest[-1].to_hours, start.when)
        self.memory.folded += oldest
        self.memory.episodes = episodes[len(oldest):]
        self.persist()

    def recall_mom(self) -> list[Command]:
        """The game asks who his mom is, once for each child: what he has told of her. The rest is up
        to the game. No answer: it asks again."""
        if not self.writable:
            return []  # his memories are not known (yet)
        everything = self.memory.block(max_episodes=len(self.memory.episodes), max_facts=len(self.memory.facts))
        lines = [everything] if everything else []
        lines += [f"{line.who}: {line.text}" for line in self.memory.transcript]
        if not lines:
            return [Command("set_mom")]
        system = MOM_SYSTEM.format(name=self.child_label(), player=self.player_label())
        try:
            reply = self.llm.complete(LlmRequest(system=system, tools=(MOM_TOOL,), turns=(Turn(role="user", text="\n".join(lines)),)))
        except LlmError as e:
            self.log(f"mom: could not ask who she is ({e}); the game will ask again")
            return []
        self.account(reply.usage, "upkeep")  # who his mom is
        told = [mom_told(call.args) for call in reply.tool_calls if call.name == MOM_TOOL.name]
        return [Command("set_mom", told[0] if told else {})]

    def persist(self) -> None:
        if self.writable and self.save_id is not None:
            try:
                self.store.save(self.save_id, self.memory)
            except OSError as e:
                self.log(f"memory: saving failed: {e}")
                self.trouble.append(Command("memory_trouble", {"what": "save", "error": str(e)}))

    def child_label(self) -> str:
        return self.name or "The child"

    def player_label(self) -> str:
        return self.context.get("player_first_name") or "The adult"

    def account(self, u: Usage, kind: str) -> None:
        self.cost_usd += u.cost_usd
        self.budget.spend(kind, self.hours, u.cost_usd)
        self.budget_changed = True
        self.log(f"llm {kind}: in {u.input_tokens} (+{u.cache_read_tokens} cached, {u.cache_write_tokens} written) "
                 f"out {u.output_tokens}, ${u.cost_usd:.4f}, total ${self.cost_usd:.4f}")

    # --- talking ------------------------------------------------------------------

    def reply(self, text: str, state: dict) -> list[Command]:
        """The player said something."""
        return self.converse(f"<player>{text}</player>", state, self.player_label(), text)

    def look(self, data: dict) -> list[Command]:
        """The player points at something: he looks (its picture, if the game took one). The player asked: talk."""
        picture = data.get("picture")
        return self.converse(f"<event>{look_note(data, self.player_label())}</event>", data.get("state") or self.status,
                             self.player_label(), "(points at something for you to look at)",
                             images=(picture,) if picture else ())

    def wake(self, wakeup: Wakeup, data: dict) -> list[Command]:
        """Something happened that he should react to (an event from the game),
        if the budget allows; else the game says a line of its own."""
        state = data.get("state") or self.status
        tone = data.get("tone")
        line = wakeup.line_for(data)
        self.observe(state)
        if not self.budget.allows(wakeup.kind, self.hours, minor=bool(data.get("minor"))):
            self.log(f"budget: no call for this {wakeup.kind}, a line of his own ({line or 'none'})")
            if not line:
                return []
            return [Command("say_line", {"key": line, "vars": wakeup.line_vars(data)})]
        note = wakeup.note(data, self.player_label())
        how = f" {TONES[tone]}" if tone in TONES else ""
        if tone == "calm" and state.get("spirits") in CALM:
            how = f" {CALM[state['spirits']]}"
        return self.converse(f"<event>{note}{how}</event>", state, "(what happened)", note, wakeup.kind)

    def observe(self, state: dict) -> None:
        hours = state.get("world_hours")
        if isinstance(hours, (int, float)):
            self.hours = float(hours)

    def converse(self, framed_text: str, state: dict, who: str, said: str, kind: str = "talk",
                 images: tuple[Image, ...] = ()) -> list[Command]:
        """One exchange: who said (or what happened) goes in his transcript."""
        self.observe(state)
        if not self.budget.allows(kind, self.hours):
            self.log("budget: the day's calls are spent")
            return [Command("say", {"text": TIRED_LINE})]
        self.when = time_label(state.get("time"), self.hours)
        self.known_places = ((state.get("places") or {}).get("known")) or []
        self.house_rules = state.get("house_rules") or []
        self.home = state.get("home")
        if len(self.turns) >= 2 * self.max_exchanges:
            self.start_chunk()
        shown = {k: v for k, v in state.items() if k != "world_hours"}
        framed = f"<game_state>{json.dumps(shown, sort_keys=True)}</game_state>\n{framed_text}"
        user = Turn(role="user", text=framed, tool_results=tuple(self.pending), images=images)
        try:
            reply = self.llm.complete(LlmRequest(system=self.system, tools=TOOLS, turns=tuple(self.turns) + (user,)))
        except LlmError as e:
            self.log(f"llm failed: {e}")
            return [Command("say", {"text": DISTRACTED_LINE})]  # nothing of it is kept
        self.pending = []
        self.turns += [user, reply.assistant_turn]
        self.account(reply.usage, kind)
        self.memory.transcript.append(Line(who, said, self.hours, self.when))
        if reply.stop == "refused":
            self.persist()
            return [Command("say", {"text": REFUSAL_LINE})]
        commands = []
        for call in reply.tool_calls:
            command, result, is_error = self.tool(call.name, call.args)
            if command is not None:
                commands.append(command)
            self.pending.append(ToolResult(call.id, result, is_error=is_error))
        text = reply.text.strip()
        if not any(c.action == "say" for c in commands) and text and not is_stage_direction(text):
            commands.insert(0, Command("say", {"text": text}))
        for c in commands:
            if c.action == "say" and c.args.get("text"):
                self.memory.transcript.append(Line(self.child_label(), c.args["text"], self.hours, self.when))
        self.persist()
        return commands

    def tool(self, name: str, args: dict) -> tuple[Command | None, str, bool]:
        """A tool call: the game command (if any), the result for the model, and whether it failed."""
        if name == "remember":
            fact = str(args.get("text", "")).strip()
            if fact:
                self.memory.facts.append(Fact(fact, self.hours, self.when))
                self.log(f"memory: remembered {fact!r}")
            return None, "remembered", False
        if name in ("set_home", "avoid_area"):
            place_id = str(args.get("place", ""))  # pragma: no mutate (missing: no such place either way)
            place = next((p for p in self.known_places if p.get("id") == place_id), None)
            if place is None:
                ids = ", ".join(f"{p.get('id')} ({p.get('what')})" for p in self.known_places) or "none"
                return None, f"no known place {place_id!r}; the known places are: {ids}", True
            where = {"x": place["x"], "y": place["y"], "z": place.get("z", 0)}
            label = str(args.get("name", "")).strip()
            if name == "set_home":
                return Command("set_home", {"name": label or "Home", **where}), "done", False
            radius = int(args.get("radius") or 30)
            return Command("avoid", {"name": label or str(place.get("what")), **where, "radius": radius}), "done", False
        if name == "do_at_home":
            return do_at_home(args, self.home)
        if name == "look_for":
            return look_for(args)
        if name == "change_hope":
            return change_hope(args)
        if name == "set_house_rule":
            problem = house_rule_problem(args)
            if problem:
                return None, f"not set: {problem}", True
            keys = ("text", "kind", "activity", "room", "from", "to", "at")
            return Command("house_rule", {k: args[k] for k in keys if args.get(k) is not None}), "done", False
        if name == "drop_house_rule":
            rule_id = str(args.get("id", ""))  # pragma: no mutate (missing: no such rule either way)
            if not any(r.get("id") == rule_id for r in self.house_rules):
                rules = "; ".join(f"{r.get('id')}: {r.get('text')}" for r in self.house_rules) or "none"
                return None, f"no house rule {rule_id!r}; the house rules are: {rules}", True
            return Command("drop_house_rule", {"id": rule_id}), "done", False
        make = TOOL_COMMANDS.get(name)
        if make is None:
            return None, f"unknown tool {name}", True
        return make(args), "done", False
