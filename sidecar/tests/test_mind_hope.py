"""TalkingMind and his hope: rating a talk (change_hope), and speaking as his spirits are."""
import pytest

from coa_sidecar.minds import CALM, IF_YOU_LIKE, TONES, Command
from fakes import event
from test_mind_home import QUIET, call, mind
from test_talking_mind import FakeLLM, talks


@pytest.mark.parametrize("change", [-5, -1, 0, 3, 10])
def test_what_was_said_changes_his_hope(change):
    commands, result = call("change_hope", {"change": change})
    assert commands == [Command("change_hope", {"by": change})]
    assert (result.content, result.is_error) == ("done", False)


@pytest.mark.parametrize("change, by", [(-80, -5), (-6, -5), (11, 10), (100, 10)])
def test_never_more_than_one_rating_can_be(change, by):
    commands, _ = call("change_hope", {"change": change})
    assert commands == [Command("change_hope", {"by": by})]


@pytest.mark.parametrize("args", [{}, {"change": "a lot"}, {"change": True}, {"change": None}])
def test_no_number_no_change_and_the_model_hears_why(args):
    commands, result = call("change_hope", args)
    assert commands == []
    assert result.is_error and result.content == "change is a number from -5 to 10"


def test_he_answers_and_rates_in_one_call():
    llm = FakeLLM(([("say", {"text": "Promise?"}), ("change_hope", {"change": 5})], "", "done"))
    commands = mind(llm).handle(event(2, "player_said", {"text": "We'll find her.", "state": {"world_hours": 10.0}}))
    assert commands == [Command("say", {"text": "Promise?"}), Command("change_hope", {"by": 5})]
    assert len(talks(llm)) == 1


def how(tone, state):
    llm = FakeLLM(QUIET)
    mind(llm).handle(event(3, "weather", {"what": "rain", "tone": tone, "state": {"world_hours": 10.0, **state}}))
    text = talks(llm)[0].turns[-1].text
    return text.split(IF_YOU_LIKE + " ")[1].split("</event>")[0]


def test_calm_he_is_as_his_spirits_are():
    assert how("calm", {}) == TONES["calm"], "a game that does not say"
    assert how("calm", {"spirits": "mid"}) == CALM["mid"]
    assert how("calm", {"spirits": "low"}) == CALM["low"]
    assert how("calm", {"spirits": "high"}) == CALM["high"]
    assert len(set(CALM.values())) == 3


@pytest.mark.parametrize("spirits", ["low", "mid", "high"])
@pytest.mark.parametrize("tone", ["uneasy", "scared", "panicked"])
def test_in_danger_the_fear_comes_first(tone, spirits):
    assert how(tone, {"spirits": spirits}) == TONES[tone]
