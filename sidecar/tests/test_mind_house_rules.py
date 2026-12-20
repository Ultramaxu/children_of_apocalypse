"""TalkingMind and house rules: set by agreeing in words, dropped, and being caught breaking one."""
from coa_sidecar.budget import Budget, InMemoryBudgetStore, Limits
from coa_sidecar.minds import RULES, Command, TalkingMind
from fakes import event
from test_mind_places import result_of
from test_talking_mind import FakeLLM, talks

STATE = {"house_rules": [{"id": "r1", "text": "no TV after 10 pm"}], "home_activity": "read"}


def said(text, state=None):
    return event(1, "player_said", {"text": text, "state": state or STATE})


def mind(llm):
    budget = Budget(Limits(events_per_game_hour=9, calls_per_day=99), store=InMemoryBudgetStore(),
                    today=lambda: "2026-12-20", log=lambda line: None)
    m = TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None, budget=budget)
    m.handle(event(1, "hello", {"context": {"player_first_name": "Bob"}}))
    return m


def test_agreeing_to_a_rule_sets_it():
    rule = {"text": "no TV after 10 pm", "kind": "forbid", "activity": "tv", "from": 22, "to": 7}
    llm = FakeLLM(([("say", {"text": "Fine..."}), ("set_house_rule", rule)], "", "done"))
    assert mind(llm).handle(said("No TV after ten, ok?")) == [
        Command("say", {"text": "Fine..."}), Command("house_rule", rule)]


def test_a_bedtime():
    rule = {"text": "bed by nine", "kind": "bedtime", "at": 21}
    llm = FakeLLM(([("set_house_rule", rule)], "", "done"))
    assert mind(llm).handle(said("Bed by nine.")) == [Command("house_rule", rule)]


def test_a_rule_the_game_cannot_follow_is_an_error_for_the_model():
    bad = [{"text": "be good", "kind": "forbid"},
           {"text": "x", "kind": "forbid", "activity": "juggling"},
           {"text": "x", "kind": "bedtime"},
           {"text": "x", "kind": "forbid", "activity": "tv", "from": 22},
           {"text": "x", "kind": "forbid", "activity": "tv", "from": 22, "to": 25}]
    for rule in bad:
        llm = FakeLLM(([("set_house_rule", rule)], "", "done"), ([], "", "done"))
        m = mind(llm)
        assert m.handle(said("A rule.")) == [], rule
        m.handle(said("Well?"))
        [result] = result_of(llm)
        assert result.is_error, rule


def test_dropping_a_rule_by_its_id():
    llm = FakeLLM(([("drop_house_rule", {"id": "r1"})], "", "done"))
    assert mind(llm).handle(said("Watch TV if you like.")) == [Command("drop_house_rule", {"id": "r1"})]


def test_dropping_an_unknown_rule_is_an_error_listing_them():
    llm = FakeLLM(([("drop_house_rule", {"id": "r9"})], "", "done"), ([], "", "done"))
    m = mind(llm)
    assert m.handle(said("Forget that rule.")) == []
    m.handle(said("Well?"))
    [result] = result_of(llm)
    assert result.is_error and "r1" in result.content and "no TV after 10 pm" in result.content


def test_caught_breaking_a_rule_wakes_him():
    llm = FakeLLM(([("say", {"text": "I wasn't watching!"})], "", "done"))
    commands = mind(llm).handle(event(5, "broke_rule", {"id": "r1", "rule": "no TV after 10 pm",
                                                        "activity": "tv", "caught": True}))
    assert commands == [Command("say", {"text": "I wasn't watching!"})]
    text = talks(llm)[0].turns[-1].text
    assert "<event>" in text and "Bob" in text and "no TV after 10 pm" in text and "TV" in text


def test_the_rules_tell_him_he_may_argue_and_keep_secrets():
    assert "set_house_rule" in RULES and "refuse" in RULES and "secrets" in RULES


def test_the_rules_explain_his_willingness():
    assert "willingness" in RULES


def test_his_willingness_goes_to_the_model_with_the_state():
    llm = FakeLLM()
    mind(llm).handle(said("Bed by nine.", dict(STATE, willingness=40)))
    assert '"willingness": 40' in talks(llm)[0].turns[-1].text
