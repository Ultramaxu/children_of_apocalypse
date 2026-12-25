"""TalkingMind and the child's mom: telling the game who she is, from what the child remembers,
and seeing her again, turned or dead."""
import pytest

from coa_sidecar.llm import LlmError
from coa_sidecar.memory import Episode, Fact, InMemoryStore, Line
from coa_sidecar.minds import MOM_COUNTED, MOM_SYSTEM, MOM_TOOL, RULES, WAKEUPS, Command
from coa_sidecar.schema import load_schema
from fakes import event
from test_mind_memory import hello
from test_mind_wakeups import noticed, wake
from test_talking_mind import FakeLLM, mind

DANA = {"name": "Dana", "hair": "curly", "hair_color": "brown", "top": "jacket", "top_color": "green"}
WANTED = event(2, "mom_wanted", {})


def asked(*replies, facts=("My mom is Dana.",), llm=None):
    """The game asks who she is: the commands, the model's requests, and the mind."""
    llm = llm or FakeLLM(*replies)
    m = mind(llm, memory=InMemoryStore())
    m.handle(hello())
    m.memory.facts = [Fact(f, 1.0, "day 1, 10:00") for f in facts]
    return m.handle(WANTED), llm.requests, m


def describes(args):
    return ([(MOM_TOOL.name, args)], "", "done")


def test_who_she_is_is_read_in_the_childs_memories():
    commands, [request], m = asked(describes(DANA))
    assert commands == [Command("set_mom", DANA)]
    assert request.system == MOM_SYSTEM.format(name="The child", player="Bob")
    assert request.tools == (MOM_TOOL,)
    [turn] = request.turns
    assert turn.role == "user" and "My mom is Dana." in turn.text
    assert m.cost_usd == 0.001 and m.budget_changed, "it is paid for like the rest"
    assert m.turns == [], "and is no part of the talk"


def test_all_of_them_the_old_and_the_talk_that_is_still_open():
    llm = FakeLLM(describes({}))
    m = mind(llm, memory=InMemoryStore())
    m.handle(hello())
    m.memory.facts = [Fact(f"Fact {i}.", 1.0, "day 1, 10:00") for i in range(100)]
    m.memory.episodes = [Episode(f"Episode {i}.", 1.0, 1.0, "day 1, 10:00") for i in range(30)]
    m.memory.transcript = [Line("Bob", "What was she wearing?", 2.0, "day 1, 11:00"), Line("Theo", "Her green jacket.", 2.0, "day 1, 11:00")]
    m.handle(WANTED)
    text = llm.requests[0].turns[0].text
    assert all(part in text for part in ("Fact 0.", "Episode 0.", "Bob: What was she wearing?\nTheo: Her green jacket."))


def test_it_is_upkeep_no_part_of_the_hourly_calls():
    m = mind(FakeLLM(describes(DANA)), memory=InMemoryStore())
    m.handle(hello())
    m.memory.facts = [Fact("My mom is Dana.", 1.0, "day 1, 10:00")]
    spent, m.budget.spend = [], lambda kind, hours, cost_usd: spent.append(kind)
    m.handle(WANTED)
    assert spent == ["upkeep"]


def test_nothing_remembered_there_is_nothing_to_ask():
    assert asked(facts=())[:2] == ([Command("set_mom", {})], [])


@pytest.mark.parametrize("reply", [([], "I don't know.", "done"), ([], "", "refused"), ([("say", {"text": "Dana"})], "", "done")])
def test_no_answer_to_speak_of_it_is_up_to_the_game(reply):
    assert asked(reply)[0] == [Command("set_mom", {})]


def test_only_what_the_game_knows_goes_to_it():
    told = {"name": "  " + "D" * 40, "hair": "Curly ", "hair_color": "turquoise", "top": None, "top_color": 3, "mood": "sad"}
    assert asked(describes(told))[0] == [Command("set_mom", {"name": "D" * 30, "hair": "curly"})]
    assert asked(describes({"name": " "}))[0] == asked(describes({}))[0] == [Command("set_mom", {})]


def test_the_model_out_of_reach_the_game_will_ask_again():
    class Down(FakeLLM):
        def complete(self, request):
            raise LlmError("down")
    assert asked(llm=Down())[0] == []


def test_whose_memories_are_not_known_or_not_readable_nothing_is_said_of_her():
    llm = FakeLLM()
    m = mind(llm)
    assert m.handle(WANTED) == [], "the hello was missed"
    assert llm.requests == []


def test_the_words_are_the_games():
    ours = MOM_TOOL.parameters["properties"]
    theirs = load_schema("Command", "coa/v1")["$defs"]["set_mom"]["properties"]
    assert set(ours) == set(theirs)
    for key in set(ours) - {"name"}:
        assert ours[key]["enum"] == theirs[key]["enum"], key


# --- seeing her ---------------------------------------------------------------------------


def test_she_has_turned():
    text, _ = noticed("saw_mom", {"seen": "turned"})
    assert text == ("You have just seen your mom, for the first time since it started. She is one of the biters now, and she "
                    "didn't know you. You froze, and couldn't do anything but stare; now you can move again. Bob may not know "
                    f"it was her. Say what comes out, a few broken words, or nothing. {MOM_COUNTED}")


@pytest.mark.parametrize("data, words", [
    ({"how": "killed", "by_player": True}, "Bob has just killed your mom, in front of you."),
    ({"how": "killed"}, "Your mom has just been killed, in front of you."),
    ({"how": "found"}, "You have just found your mom's body."),
    ({"how": "found", "by_player": True}, "You have just found your mom's body."),
])
def test_she_is_dead(data, words):
    text, _ = noticed("saw_mom", {"seen": "dead", **data})
    assert text.startswith(words)
    assert "don't call change_hope for it" in text


def test_it_happens_once_so_no_hourly_cap_swallows_it_and_there_is_a_line_for_each():
    assert WAKEUPS["saw_mom"].kind == "talk"
    assert [WAKEUPS["saw_mom"].line_for({"seen": s}) for s in ("turned", "dead")] == ["sawMom_turned", "sawMom_dead"]


def test_the_rules_tell_what_the_state_says_of_her():
    assert "<game_state> mom" in RULES
    m = mind(FakeLLM())
    assert m.handle(wake("crying")) == []
