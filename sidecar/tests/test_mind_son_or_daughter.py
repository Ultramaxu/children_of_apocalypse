"""A son or a daughter: the player chooses in the game, the persona follows."""
import pytest

from coa_sidecar.__main__ import DEFAULT_PERSONA
from coa_sidecar.memory import Fact, InMemoryStore, Line, Memory
from coa_sidecar.minds import CHILDREN, Command, TalkingMind, name_from_persona, render_persona
from coa_sidecar.records import RecordError
from fakes import event
from test_talking_mind import FakeLLM, talks

PERSONA = "Your name is {child_name}. You are a {boy_or_girl}."
SON, DAUGHTER = CHILDREN["boy"]["child_name"], CHILDREN["girl"]["child_name"]
FACT = Fact("Bob's sister is Anna.", 3, "day 1")


def hello(sex=None, save_id="s1", present=True):
    context = {"save_id": save_id, "world_hours": 10.0, "player_first_name": "Bob"}
    if sex:
        context["child_sex"] = sex
    return event(1, "hello", {"child": {"present": present}, "context": context})


def spawned(sex=None):
    return event(2, "child_spawned", {"child_sex": sex} if sex else {})


def make(memory=None, llm=None, persona=PERSONA, **kw):
    store = InMemoryStore()
    if memory is not None:
        store.save("s1", memory)
    archived = []
    store.archive = lambda save_id: archived.append(save_id) or InMemoryStore.archive(store, save_id)
    mind = TalkingMind(llm or FakeLLM(), persona=persona, memory=store, log=lambda line: None, **kw)
    return mind, store, archived


def test_a_son_and_a_daughter_have_different_names():
    assert SON != DAUGHTER


@pytest.mark.parametrize("sex", ["boy", "girl"])
def test_the_default_persona_fits_either(sex):
    persona = render_persona(DEFAULT_PERSONA.read_text(), {"child_sex": sex})
    assert name_from_persona(persona) == CHILDREN[sex]["child_name"]
    assert f"ten-year-old {sex}" in persona
    assert "{" not in persona


@pytest.mark.parametrize("sex", [None, "dragon"])
def test_an_unknown_child_is_a_son_as_before_the_choice(sex):
    assert render_persona(PERSONA, {"child_sex": sex}) == f"Your name is {SON}. You are a boy."


def test_the_game_is_told_the_name_of_the_child_it_spawned():
    m, _, _ = make()
    m.handle(hello(present=False))
    assert m.handle(spawned("girl")) == [Command("set_name", {"name": DAUGHTER})]


def test_a_daughter_from_the_save_is_herself():
    llm = FakeLLM(([], "", "done"))
    m, _, _ = make(llm=llm)
    assert m.handle(hello("girl")) == [Command("set_name", {"name": DAUGHTER})]
    m.handle(event(3, "player_said", {"text": "Hi"}))
    assert talks(llm)[0].system.startswith(f"Your name is {DAUGHTER}. You are a girl.")


def test_a_name_written_in_the_persona_or_given_is_kept_for_both():
    m, _, _ = make(persona="Your name is Sam.")
    assert m.handle(hello("girl")) == [Command("set_name", {"name": "Sam"})]
    m, _, _ = make(name="Alex")
    assert m.handle(hello("girl")) == [Command("set_name", {"name": "Alex"})]


def test_a_daughter_does_not_get_the_sons_memories():
    m, store, archived = make(Memory(facts=[FACT]))
    m.handle(hello())
    m.handle(event(2, "child_despawned", {}))
    m.handle(spawned("girl"))
    assert archived == ["s1"], "his are kept aside"
    assert store.load("s1").facts == []
    assert store.load("s1").child_sex == "girl"


def test_the_same_child_again_keeps_the_memories():
    m, store, archived = make(Memory(facts=[FACT], child_sex="girl"))
    m.handle(hello("girl"))
    m.handle(event(2, "child_despawned", {}))
    m.handle(spawned("girl"))
    assert archived == []
    assert store.load("s1").facts == [FACT]


def test_a_daughter_spawned_while_the_sidecar_was_off_starts_afresh():
    m, store, archived = make(Memory(facts=[FACT]))
    m.handle(hello("girl"))
    assert archived == ["s1"]
    assert store.load("s1").facts == []


def test_an_open_talk_of_the_sons_is_not_folded_into_hers():
    memory = Memory(transcript=[Line("Theo", "I'm scared.", 3, "day 1")], recent=[Line("Bob", "Ok.", 3, "day 1")])
    m, store, archived = make(memory)
    m.handle(hello("girl"))
    loaded = store.load("s1")
    assert (loaded.transcript, loaded.recent, loaded.episodes) == ([], [], [])


def test_which_child_the_memories_are_of_is_saved():
    spec = Memory(child_sex="girl").to_spec()
    assert Memory.from_spec(spec).child_sex == "girl"
    assert Memory.from_spec({}).child_sex == "boy", "from before the choice"


def test_memories_from_a_newer_sidecar_are_not_moved_for_another_child():
    m, store, archived = make()

    def newer(save_id):
        raise RecordError("from a newer sidecar")
    store.load = newer
    m.handle(hello())
    m.handle(spawned("girl"))
    assert archived == []
    assert store.memories == {}


def test_a_new_child_after_a_daughter_died_is_a_daughter_unless_told():
    m, store, archived = make(Memory(facts=[FACT], child_sex="girl"))
    m.handle(hello("girl"))
    m.handle(event(2, "child_died", {}))
    assert m.handle(spawned()) == [Command("set_name", {"name": DAUGHTER})]
    assert archived == ["s1"]
    assert store.load("s1").child_sex == "girl"


@pytest.mark.parametrize("gone", ["child_died", "child_despawned", None])  # None: it missed how the last one went
def test_a_new_child_does_not_know_how_the_last_one_was_doing(gone):
    # Until the first heartbeat, an event without a state goes by the last one known: not the last child's.
    llm = FakeLLM()
    m, _, _ = make(llm=llm)
    m.handle(event(1, "heartbeat", {"present": True, "world_hours": 10.0,
                                    "secrets": [{"rule": "no TV", "activity": "tv", "at": "22:30"}]}))
    if gone:
        m.handle(event(2, gone))
    m.handle(spawned("girl"))
    m.handle(event(3, "zombies_many", {"count": 12}))
    assert "no TV" not in talks(llm)[-1].turns[-1].text
