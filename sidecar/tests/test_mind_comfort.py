"""TalkingMind when the child cries, and when the player comforts him."""
import pytest

from coa_sidecar.minds import COMFORT_WORDS, CRYING_NOTE, IF_YOU_LIKE, Command
from coa_sidecar.schema import load_schema
from test_mind_home import QUIET, mind
from test_talking_mind import FakeLLM, talks
from test_mind_wakeups import noticed, wake


def test_crying_he_may_say_something_through_it():
    text, _ = noticed("crying", {"minor": True})
    assert text == f"{CRYING_NOTE} {IF_YOU_LIKE}"


@pytest.mark.parametrize("how", sorted(COMFORT_WORDS))
def test_comforted_he_knows_how_and_that_it_has_counted(how):
    text, _ = noticed("comforted", {"how": how})
    assert text == (COMFORT_WORDS[how].format(player="Bob") + " How you take it is up to you and how you feel about them: "
                    "hold on tight, go stiff, squirm, pretend you didn't need it. Your hope already counts it: don't call "
                    "change_hope for it. " + IF_YOU_LIKE)


def test_comforted_while_crying_he_knows_whether_it_helped():
    text, _ = noticed("comforted", {"how": "hug", "crying": True, "calmed": True})
    assert "Bob hugs you. You were crying, and it helps: you stop. How you take it" in text
    text, _ = noticed("comforted", {"how": "pat", "crying": True})
    assert "Bob pats you on the head. You are still crying. How you take it" in text


def test_the_words_for_comfort_are_the_games():
    assert set(COMFORT_WORDS) == set(load_schema("Event", "coa/v1")["$defs"]["comforted"]["properties"]["how"]["enum"])


def test_the_player_did_it_so_it_is_talk_with_no_hourly_cap():
    llm = FakeLLM(*[QUIET] * 3)
    m = mind(llm, remarks_per_game_hour=0, events_per_game_hour=0)
    for _ in range(3):
        assert m.handle(wake("comforted", {"how": "hug"})) == []
    assert len(talks(llm)) == 3
    assert m.handle(wake("crying")) == [], "a remark: none left, and he has no line for it but his sobs"
    assert len(talks(llm)) == 3


def test_the_days_calls_spent_he_has_a_line_for_each():
    m = mind(FakeLLM(), calls_per_day=0)
    for how in COMFORT_WORDS:
        assert m.handle(wake("comforted", {"how": how})) == [Command("say_line", {"key": f"comforted_{how}", "vars": {}})]
