"""TalkingMind: the player points at something, and he looks (look_at, with its picture)."""
from coa_sidecar.budget import Limits
from coa_sidecar.llm import Image
from coa_sidecar.minds import FAR_STEPS, Command
from fakes import event
from test_mind_wakeups import mind
from test_talking_mind import FakeLLM, talks

PICTURE = Image(media_type="image/jpeg", data="AAAA")


def look(distance=3.2, picture=PICTURE):
    data = {"image": 7, "distance": distance, "state": {"world_hours": 10.0, "alert": 30}}
    if picture is not None:
        data["picture"] = picture
    return event(5, "look_at", data)


def test_he_sees_the_picture_and_is_told_the_player_points_at_it():
    llm = FakeLLM(([("say", {"text": "Why are they in their underwear?"})], "", "done"))
    commands = mind(llm).handle(look())
    assert commands == [Command("say", {"text": "Why are they in their underwear?"})]
    turn = talks(llm)[-1].turns[-1]
    assert turn.images == (PICTURE,)
    assert "<event>Bob points at something and asks you to look at it." in turn.text
    assert "It is 3 steps away from you." in turn.text, "close by: not far"
    assert ("from you. The image is what you see there, with your own eyes. "
            "Never call it an image, a picture or a game. React in character") in turn.text
    assert '"alert": 30' in turn.text, "with the game state"


def test_the_player_asked_so_it_is_talk_not_one_of_his_remarks():
    m = mind(FakeLLM(), Limits(events_per_game_hour=0, remarks_per_game_hour=0, calls_per_day=5))
    m.handle(look())
    assert m.budget.status(10.0)["calls_today"] == 1


def test_far_away_he_is_told_so():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(look(distance=FAR_STEPS))
    assert "far from you" not in talks(llm)[-1].turns[-1].text, "just near enough"
    m.handle(look(distance=FAR_STEPS + 1))
    assert f"It is {FAR_STEPS + 1} steps away, far from you: you can only make out what is big." \
        in talks(llm)[-1].turns[-1].text


def test_no_distance_it_is_right_there():
    llm = FakeLLM()
    mind(llm).handle(look(distance=None))
    assert "It is 0 steps away from you." in talks(llm)[-1].turns[-1].text


def test_no_picture_he_could_not_make_it_out():
    llm = FakeLLM()
    mind(llm).handle(look(picture=None))
    turn = talks(llm)[-1].turns[-1]
    assert turn.images == ()
    assert "from you. You look, but you can't make out what it is. React in character" in turn.text
    assert "with your own eyes" not in turn.text


def test_the_picture_is_not_kept_in_his_memory_only_that_he_was_shown_something():
    llm = FakeLLM(([("say", {"text": "Gross."})], "", "done"))
    m = mind(llm)
    m.handle(look())
    whos = [(line.who, line.text) for line in m.memory.transcript]
    assert ("Bob", "(points at something for you to look at)") in whos
    assert whos[-1][1] == "Gross."
