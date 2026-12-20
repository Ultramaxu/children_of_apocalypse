"""TalkingMind and places: home and areas to avoid, picked from what the game knows."""
from coa_sidecar.minds import Command, TalkingMind
from fakes import event
from test_talking_mind import FakeLLM, talks

KNOWN = [
    {"id": "here", "what": "the building you are in", "rooms": "kitchen, bedroom", "x": 100, "y": 200, "z": 0,
     "distance": 0},
    {"id": "note:3", "what": 'your map note "mall"', "x": 400, "y": 120, "z": 0, "distance": 300,
     "direction": "north-east"},
]


def said(text):
    return event(1, "player_said", {"text": text, "state": {"places": {"known": KNOWN, "avoid": []}}})


def mind(llm):
    return TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None)


def result_of(llm, exchange=1):
    """The tool results sent back at the start of the next exchange."""
    return talks(llm)[exchange].turns[-1].tool_results


def test_set_home_on_a_known_place():
    llm = FakeLLM(([("set_home", {"place": "here", "name": "the yellow house"})], "", "done"))
    assert mind(llm).handle(said("This is our home now.")) == [
        Command("set_home", {"name": "the yellow house", "x": 100, "y": 200, "z": 0})]


def test_avoid_an_area_around_a_known_place():
    llm = FakeLLM(([("avoid_area", {"place": "note:3", "name": "the mall", "radius": 60})], "", "done"))
    assert mind(llm).handle(said("Best stay clear of the mall.")) == [
        Command("avoid", {"name": "the mall", "x": 400, "y": 120, "z": 0, "radius": 60})]


def test_an_unknown_place_is_an_error_that_lists_the_known_ones():
    llm = FakeLLM(([("set_home", {"place": "building:999", "name": "x"})], "", "done"), ([], "", "done"))
    m = mind(llm)
    assert m.handle(said("Home!")) == []
    m.handle(said("Well?"))
    [result] = result_of(llm)
    assert result.is_error and "here" in result.content and "note:3" in result.content


def test_go_home_and_forget_an_area():
    llm = FakeLLM(([("go_home", {}), ("forget_area", {"name": "the mall"})], "", "done"))
    assert mind(llm).handle(said("Go home. And the mall is fine now.")) == [
        Command("go_home"), Command("unavoid", {"name": "the mall"})]


def test_coming_into_an_area_to_avoid_wakes_him():
    llm = FakeLLM(([("say", {"text": "Wait, isn't this the mall?"})], "", "done"))
    m = mind(llm)
    m.handle(event(1, "heartbeat", {"alert": 20}))
    commands = m.handle(event(2, "entered_avoid_area", {"name": "the mall"}))
    assert commands == [Command("say", {"text": "Wait, isn't this the mall?"})]
    turn = talks(llm)[0].turns[-1].text
    assert "<event>" in turn and "the mall" in turn and "<player>" not in turn
    assert '"alert": 20' in turn, "with the latest state"


def test_the_rules_explain_places():
    from coa_sidecar.minds import RULES
    assert "known" in RULES and "ask" in RULES.lower()
