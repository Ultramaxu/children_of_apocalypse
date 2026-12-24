"""TalkingMind at home and on errands: choosing what to do (do_at_home), looking for things (look_for),
and hearing of time to himself, of how the search went, and of what is on TV."""
from coa_sidecar.budget import Budget, InMemoryBudgetStore, Limits
from coa_sidecar.memory import Fact
from coa_sidecar.minds import IF_YOU_LIKE, RULES, WAKEUPS, Command, TalkingMind
from fakes import event
from test_mind_places import result_of
from test_talking_mind import FakeLLM, talks

HOME = {"activities": ["read", "sit", "tv"], "rooms": ["kitchen", "livingroom"],
        "tvs": [{"room": "livingroom", "on": False, "channel": "Triple-N", "showing": ["PawsTV"], "nothing_on": ["Triple-N"]}]}
STATE = {"home": HOME, "home_activity": "sit", "world_hours": 10.0}
QUIET = ([], "", "done")


def mind(llm, **limits):
    budget = Budget(Limits(**limits), store=InMemoryBudgetStore(), today=lambda: "2026-12-20", log=lambda line: None)
    m = TalkingMind(llm, persona="Your name is Maya.", log=lambda line: None, budget=budget)
    m.handle(event(1, "hello", {"context": {"player_first_name": "Bob", "world_hours": 10.0}}))
    return m


def said(text, state=None):
    return event(2, "player_said", {"text": text, "state": STATE if state is None else state})


def call(tool, args, state=None):
    """What the game is told, and what the model hears back of its call."""
    llm = FakeLLM(([(tool, args)], "", "done"), QUIET)
    m = mind(llm)
    commands = m.handle(said("Go on.", state))
    m.handle(said("Well?"))
    [result] = result_of(llm)
    return commands, result


def told(type, data, memory=()):
    llm = FakeLLM(QUIET)
    m = mind(llm)
    m.memory.facts += memory
    m.start_chunk()
    m.handle(event(3, type, {**data, "state": STATE}))
    request = talks(llm)[0]
    return request.system, request.turns[-1].text.split("<event>")[1].split("</event>")[0]


# --- choosing what to do at home ----------------------------------------------


def test_he_does_something_at_home():
    commands, result = call("do_at_home", {"activity": "read", "room": "kitchen"})
    assert commands == [Command("do_at_home", {"activity": "read", "room": "kitchen"})]
    assert not result.is_error


def test_he_puts_on_a_channel():
    args = {"activity": "tv", "channel": "PawsTV", "volume": "quiet"}
    commands, result = call("do_at_home", args)
    assert commands == [Command("do_at_home", args)] and result.content == "done"


def test_a_channel_there_is_not_he_hears_which_there_are():
    commands, result = call("do_at_home", {"activity": "tv", "channel": "Cartoons"})
    assert commands == [Command("do_at_home", {"activity": "tv", "channel": "Cartoons"})], "he watches something else"
    assert result.content == "no such channel, so you find something else; the channels are: PawsTV, Triple-N"
    assert not result.is_error
    bare = {"home": {**HOME, "tvs": [{"room": "livingroom", "on": True, "tape": True, "showing": {}, "nothing_on": {}}]}}
    assert call("do_at_home", {"activity": "tv", "channel": "PawsTV"}, state=bare)[1].content.endswith("the channels are: none")


def test_a_channel_is_known_by_a_part_of_its_name_or_with_more_around_it():
    for channel in ("paws", "PawsTV please"):
        assert call("do_at_home", {"activity": "tv", "channel": channel})[1].content == "done"
    assert call("do_at_home", {"activity": "tv"})[1].content == "done", "none asked for"


def test_what_is_empty_or_unknown_is_left_out():
    commands, _ = call("do_at_home", {"activity": "sit", "room": "", "channel": None, "speed": 3})
    assert commands == [Command("do_at_home", {"activity": "sit"})]


def test_not_at_home_or_nothing_such_there_is_an_error_for_the_model():
    commands, result = call("do_at_home", {"activity": "read"}, state={})
    assert (commands, result.is_error, result.content) == ([], True, "you are not in your home, so you can't")
    commands, result = call("do_at_home", {"activity": "juggling"})
    assert commands == [] and result.is_error
    assert result.content == "unknown activity 'juggling'; there are: get_food, get_water, read, roam, see_player, sit, sleep, tv, tv_off, window"
    no_tv = {"home": {**HOME, "tvs": []}}
    for activity in ("tv", "tv_off"):
        commands, result = call("do_at_home", {"activity": activity}, state=no_tv)
        assert (commands, result.is_error, result.content) == ([], True, "there is no TV that works in your home")


def test_to_the_player_only_when_they_are_near_enough():
    near = {"home": {**HOME, "activities": [*HOME["activities"], "see_player"]}}
    assert call("do_at_home", {"activity": "see_player"}, state=near)[0] == [Command("do_at_home", {"activity": "see_player"})]
    for home in ({**HOME, "activities": ["read"]}, {"tvs": []}):
        commands, result = call("do_at_home", {"activity": "see_player"}, state={"home": home})
        assert (commands, result.is_error, result.content) == ([], True, "the player is too far from the house to go to them")


def test_water_only_where_it_runs():
    runs = {"home": {**HOME, "activities": [*HOME["activities"], "get_water"]}}
    assert call("do_at_home", {"activity": "get_water"}, state=runs)[0] == [Command("do_at_home", {"activity": "get_water"})]
    for home in ({**HOME, "activities": ["read"]}, {"tvs": []}):
        commands, result = call("do_at_home", {"activity": "get_water"}, state={"home": home})
        assert (commands, result.is_error, result.content) == ([], True, "no clean water runs in your home")


def test_he_knows_what_he_will_not_eat():
    for word in ("(rotten)", "(raw", "(closed", "(frozen)", "(burnt)", "(poisonous)", "(tainted water)"):
        assert word in RULES, word


def test_he_can_always_look_for_food():
    assert call("do_at_home", {"activity": "get_food"})[0] == [Command("do_at_home", {"activity": "get_food"})]


def test_the_words_for_what_he_was_caught_at():
    assert "helping yourself to food" in told("broke_rule", {"id": "r1", "rule": "ask", "activity": "get_food", "caught": True})[1]
    assert "taking water" in told("broke_rule", {"id": "r1", "rule": "ask first", "activity": "get_water", "caught": True})[1]
    note = told("broke_rule", {"id": "r1", "rule": "stay inside", "activity": "see_player", "caught": True})[1]
    assert "out with the player" in note


def test_a_list_the_game_sent_empty_is_an_object():
    commands, result = call("do_at_home", {"activity": "tv"}, state={"home": {**HOME, "tvs": {}}})
    assert commands == [] and result.is_error


def test_turning_the_tv_off():
    assert call("do_at_home", {"activity": "tv_off"})[0] == [Command("do_at_home", {"activity": "tv_off"})]


def test_time_to_himself_he_chooses_with_his_memories():
    system, note = told("free_time", {}, [Fact("Bob promised me chips and TV.", 2.0, "day 1, 09:28")])
    assert "Bob promised me chips and TV." in system
    assert "do_at_home" in note and "memories" in note and "promised" in note


def test_over_the_budget_the_dice_choose():
    llm = FakeLLM()
    assert mind(llm, remarks_per_game_hour=0).handle(event(3, "free_time", {"minor": True, "state": STATE})) == []
    assert talks(llm) == []


# --- looking for something ----------------------------------------------------


def test_he_goes_looking_for_what_the_player_needs():
    commands, result = call("look_for", {"what": "a hammer", "words": ["hammer", " mallet ", ""], "room": "garage"})
    assert commands == [Command("look_for", {"what": "a hammer", "words": ["hammer", "mallet"], "room": "garage"})]
    assert (result.is_error, result.content) == (False, "you go looking; you will hear how it went")


def test_without_words_he_goes_by_what_it_is():
    assert call("look_for", {"what": "hammer", "words": []})[0] == [Command("look_for", {"what": "hammer", "words": ["hammer"]})]


def test_looking_for_nothing_is_an_error():
    commands, result = call("look_for", {"what": " ", "words": []})
    assert (commands, result.is_error, result.content) == ([], True, "say what to look for")
    assert call("look_for", {"what": "hammer"})[0] == [Command("look_for", {"what": "hammer", "words": ["hammer"]})]


def test_how_the_search_went():
    _, note = told("search_over", {"what": "a hammer", "outcome": "found", "items": ["Hammer", "Club Hammer"],
                                   "container": "Drawer", "room": "bedroom", "looked": 4})
    assert "a hammer" in note and "Hammer, Club Hammer" in note and "Drawer" in note and "bedroom" in note and "Bob" in note
    _, note = told("search_over", {"what": "a hammer", "outcome": "not_found", "looked": 4})
    assert "a hammer" in note and "4" in note
    for outcome in ("not_inside", "scared"):
        assert "a hammer" in told("search_over", {"what": "a hammer", "outcome": outcome, "looked": 0})[1]


def test_the_player_asked_so_the_answer_has_no_hourly_cap():
    llm = FakeLLM(([("say", {"text": "Found it!"})], "", "done"))
    data = {"what": "a hammer", "outcome": "found", "items": ["Hammer"], "container": "Drawer", "room": "bedroom", "looked": 1}
    m = mind(llm, events_per_game_hour=0, remarks_per_game_hour=0)
    assert m.handle(event(3, "search_over", data)) == [Command("say", {"text": "Found it!"})]
    tired = mind(FakeLLM(), calls_per_day=0)
    assert tired.handle(event(3, "search_over", data)) == [
        Command("say_line", {"key": "searchOver_found", "vars": {"item": "Hammer", "container": "Drawer"}})]
    assert tired.handle(event(4, "search_over", {"what": "x", "outcome": "not_found", "looked": 0})) == [
        Command("say_line", {"key": "searchOver_not_found", "vars": {}})]


# --- the TV and the radio -----------------------------------------------------


def test_what_he_hears_on_tv():
    _, note = told("heard_broadcast", {"source": "tv", "channel": "PawsTV", "lines": ["Hello.", "I am a dog."], "tone": "calm"})
    assert note.startswith(f'You are listening to the TV (PawsTV). It just said: "Hello. / I am a dog." {IF_YOU_LIKE}')
    _, note = told("heard_broadcast", {"source": "radio", "lines": ["Over."], "tone": "calm"})
    assert note.startswith('You are listening to the radio. It just said: "Over." ')


def test_over_the_budget_a_line_of_his_own_about_it():
    m = mind(FakeLLM(), remarks_per_game_hour=0)
    assert m.handle(event(3, "heard_broadcast", {"source": "tv", "channel": "PawsTV", "lines": ["Hi."], "tone": "calm"})) == [
        Command("say_line", {"key": "heardBroadcast_tv_calm", "vars": {}})]


# --- the rules ----------------------------------------------------------------


def test_the_rules_tell_him_to_act_on_what_the_player_says():
    for word in ("look_for", "do_at_home", "nothing_on", "searching", "heard", "see_player", "Dead bodies"):
        assert word in RULES, word
    assert WAKEUPS["search_over"].kind == "talk"
