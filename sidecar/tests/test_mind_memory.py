"""TalkingMind with memory: per save, across chunks, sessions and restarts."""
import json

from coa_sidecar.memory import Episode, Fact, FileMemoryStore, InMemoryStore, Line, Memory
from coa_sidecar.minds import Command, TalkingMind
from fakes import event
from test_talking_mind import FakeLLM, talks

PERSONA = "Your name is Theo."


def state(hours, day=1, hour=9, minute=0):
    return {"orders": {"kind": "follow"}, "world_hours": hours,
            "time": {"day": day, "hour": hour, "minute": minute}}


def said(text, hours=10.0, **time):
    return event(1, "player_said", {"text": text, "state": state(hours, **time)})


def hello(save_id="s1", hours=10.0, present=True):
    return event(1, "hello", {"child": {"present": present},
                              "context": {"save_id": save_id, "world_hours": hours, "player_first_name": "Bob"}})


def make(llm, store=None, **kw):
    store = store if store is not None else InMemoryStore()
    return TalkingMind(llm, persona=PERSONA, memory=store, log=lambda line: None, **kw), store


def folds(llm):
    return [r for r in llm.requests if not r.tools]


def test_remember_keeps_a_fact_with_the_game_time():
    llm = FakeLLM(([("remember", {"text": "Bob's sister is Anna."})], "", "done"))
    m, store = make(llm)
    m.handle(hello())
    assert m.handle(said("My sister is Anna.", hours=12.5, day=1, hour=19, minute=30)) == [], "no game command"
    assert store.load("s1").facts == [Fact("Bob's sister is Anna.", 12.5, "day 1, 19:30")]


def test_remember_is_answered_like_any_tool():
    llm = FakeLLM(([("remember", {"text": "x"})], "", "done"), ([], "", "done"))
    m, _ = make(llm)
    m.handle(hello())
    m.handle(said("a"))
    m.handle(said("b"))
    [result] = talks(llm)[1].turns[2].tool_results
    assert not result.is_error


def test_every_exchange_is_written_down_as_it_happens():
    llm = FakeLLM(([("say", {"text": "Yeah."})], "", "done"))
    m, store = make(llm)
    m.handle(hello())
    m.handle(said("Are you ok?", hours=11, day=1, hour=18))
    assert [(line.who, line.text, line.when) for line in store.load("s1").transcript] == [
        ("Bob", "Are you ok?", "day 1, 18:00"), ("Theo", "Yeah.", "day 1, 18:00")]


def test_a_closed_chunk_becomes_an_episode_in_his_words():
    llm = FakeLLM(([("say", {"text": "Yeah."})], "", "done"), ([], "", "done"),
                  ([], "Bob asked if I was ok. I said yes.", "done"), ([], "", "done"))
    m, store = make(llm, max_exchanges=2)
    m.handle(hello())
    m.handle(said("Are you ok?", hours=11, day=1, hour=18))
    m.handle(said("Good.", hours=11.5))
    m.handle(said("Let's go.", hours=12))  # the third: the chunk closes first
    [fold] = folds(llm)
    assert "Bob: Are you ok?" in fold.turns[0].text and "Theo: Yeah." in fold.turns[0].text
    memory = store.load("s1")
    assert memory.episodes == [Episode("Bob asked if I was ok. I said yes.", 11, 11.5, "day 1, 18:00")]
    assert [line.text for line in memory.transcript] == ["Let's go."], "the new chunk's lines"


def test_the_new_chunk_starts_with_his_memories():
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode("We hid in a barn.", 1, 2, "day 1, 08:00")],
                            facts=[Fact("Bob's sister is Anna.", 3, "day 1, 10:00")]))
    llm = FakeLLM()
    m, _ = make(llm, store)
    m.handle(hello())
    m.handle(said("Hi"))
    system = talks(llm)[0].system
    assert system.startswith("Your name is Theo."), "the persona first: the stable, cached part"
    assert "day 1, 08:00: We hid in a barn." in system and "Bob's sister is Anna." in system


def test_a_sidecar_restart_folds_what_was_left_open():
    store = InMemoryStore()
    store.save("s1", Memory(transcript=[Line("Bob", "Stay here.", 5, "day 1, 12:00"),
                                        Line("Theo", "Ok...", 5, "day 1, 12:00")]))
    llm = FakeLLM(([], "Bob told me to stay. I didn't like it.", "done"), ([], "", "done"))
    m, _ = make(llm, store)
    m.handle(hello(hours=6))
    m.handle(said("I'm back."))
    assert store.load("s1").episodes[0].text == "Bob told me to stay. I didn't like it."
    assert "Bob told me to stay." in talks(llm)[0].system


def test_if_folding_fails_the_lines_wait_for_the_next_time():
    from test_talking_mind import BrokenLLM
    store = InMemoryStore()
    store.save("s1", Memory(transcript=[Line("Bob", "Hi", 5, "day 1")]))
    m, _ = make(BrokenLLM(), store)
    m.handle(hello())
    assert [line.text for line in store.load("s1").transcript] == ["Hi"]


def test_reloading_an_older_save_forgets_its_future():
    store = InMemoryStore()
    store.save("s1", Memory(facts=[Fact("early", 5, "day 1"), Fact("later", 50, "day 3")]))
    llm = FakeLLM()
    m, _ = make(llm, store)
    m.handle(hello(hours=20))
    m.handle(said("Hi", hours=20))
    assert [f.text for f in store.load("s1").facts] == ["early"]
    assert "later" not in talks(llm)[0].system


def test_going_back_in_time_mid_session_starts_a_fresh_conversation():
    llm = FakeLLM()
    m, _ = make(llm)
    m.handle(hello(hours=30))
    m.handle(said("Hi", hours=30))
    m.handle(hello(hours=20))  # the player loaded an older save
    m.handle(said("Hi", hours=20))
    assert len(talks(llm)[1].turns) == 1


def test_each_save_has_its_own_memory():
    llm = FakeLLM(([("remember", {"text": "in save one"})], "", "done"))
    m, store = make(llm)
    m.handle(hello("s1"))
    m.handle(said("x"))
    m.handle(hello("s2"))
    m.handle(said("y"))
    assert "in save one" not in talks(llm)[1].system
    assert store.load("s2") is not None and store.load("s2").facts == []


def test_after_he_dies_a_new_child_starts_afresh_and_the_old_memory_is_kept_aside():
    store = InMemoryStore()
    store.save("s1", Memory(facts=[Fact("Bob's sister is Anna.", 3, "day 1")]))
    archived = []
    store.archive = lambda save_id: archived.append(save_id) or InMemoryStore.archive(store, save_id)
    m, _ = make(FakeLLM(), store)
    m.handle(hello(hours=10))
    m.handle(event(2, "child_died", {}))
    assert store.load("s1").died_at == 10
    m.handle(event(3, "child_spawned", {}))
    assert archived == ["s1"]
    assert store.load("s1").facts == []


def test_a_respawn_without_a_death_keeps_him():
    store = InMemoryStore()
    store.save("s1", Memory(facts=[Fact("Bob's sister is Anna.", 3, "day 1")]))
    m, _ = make(FakeLLM(), store)
    m.handle(hello())
    m.handle(event(2, "child_despawned", {}))
    m.handle(event(3, "child_spawned", {}))
    assert [f.text for f in store.load("s1").facts] == ["Bob's sister is Anna."]


def test_the_game_hours_are_not_shown_to_him():
    llm = FakeLLM()
    m, _ = make(llm)
    m.handle(hello())
    m.handle(said("Hi", hours=12.25))
    assert "world_hours" not in talks(llm)[0].turns[-1].text


def test_a_memory_from_a_newer_sidecar_is_left_alone():
    from coa_sidecar.records import RecordError

    class NewerStore(InMemoryStore):
        saved = []

        def load(self, save_id):
            raise RecordError("newer")

        def save(self, save_id, memory):
            self.saved.append(save_id)

    store = NewerStore()
    llm = FakeLLM(([("say", {"text": "Hi."})], "", "done"))
    m, _ = make(llm, store)
    m.handle(hello())
    assert m.handle(said("Hi")) == [Command("say", {"text": "Hi."})], "he still talks"
    assert store.saved == [], "and never overwrites it"


def test_a_damaged_memory_file_does_not_stop_him_and_is_kept(tmp_path):
    path = tmp_path / "saves" / "s1" / "memory.json"
    path.parent.mkdir(parents=True)
    damaged = json.dumps({"apiVersion": "coa/v1", "kind": "ChildMemory", "metadata": {},
                          "spec": {"facts": [{"text": "The mall is dangerous"}]}})
    path.write_text(damaged)
    llm = FakeLLM(([("say", {"text": "Hi."})], "", "done"))
    m, _ = make(llm, FileMemoryStore(tmp_path))
    m.handle(hello())
    [trouble] = m.drain()
    assert (trouble.action, trouble.args["what"]) == ("memory_trouble", "read"), "the player is to know"
    assert "$.facts[0]" in trouble.args["error"], "and where to look"
    assert m.handle(said("Hi")) == [Command("say", {"text": "Hi."})], "he still talks"
    assert path.read_text() == damaged
    assert [c.action for c in m.drain()] == ["mind_status"], "told once"


def test_a_memory_that_can_be_read_or_is_not_there_is_no_trouble(tmp_path):
    m, _ = make(FakeLLM(), FileMemoryStore(tmp_path))
    m.handle(hello())
    assert m.drain() == []


def test_a_memory_that_cannot_be_saved_is_told_and_he_talks_on():
    class Full(InMemoryStore):
        def save(self, save_id, memory):
            raise OSError("disk full")

    m, _ = make(FakeLLM(([("say", {"text": "Hi."})], "", "done")), Full())
    m.handle(hello())
    m.drain()
    assert m.handle(said("Hi")) == [Command("say", {"text": "Hi."})]
    trouble, status = m.drain()
    assert trouble == Command("memory_trouble", {"what": "save", "error": "disk full"})
    assert status.action == "mind_status"


def test_closing_a_chunk_keeps_its_last_lines_word_for_word():
    llm = FakeLLM(*[([("say", {"text": f"answer {i}"})], "", "done") for i in range(8)],
                  ([], "We talked a lot.", "done"), ([], "", "done"))
    m, store = make(llm, max_exchanges=8, carry_lines=4)
    m.handle(hello())
    for i in range(8):
        m.handle(said(f"line {i}"))
    m.handle(said("and now?"))  # the chunk closes first
    memory = store.load("s1")
    assert [line.text for line in memory.recent] == ["line 6", "answer 6", "line 7", "answer 7"]
    system = talks(llm)[-1].system
    assert "Bob: line 7" in system and "Theo: answer 7" in system
    assert "line 5" not in system


def test_the_rules_ask_him_to_remember_plans():
    from coa_sidecar.minds import RULES, TOOLS
    remember = next(t for t in TOOLS if t.name == "remember")
    assert "plan" in RULES and "plan" in remember.description


def test_when_episodes_pile_up_the_oldest_fold_into_long_ago():
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode(f"episode {i}", i, i + 0.5, f"day {i}") for i in range(5)],
                            transcript=[Line("Bob", "Hi", 9, "day 9")]))
    llm = FakeLLM(([], "We said hi.", "done"), ([], "Long ago: episodes 0 to 2.", "done"), ([], "", "done"))
    m, _ = make(llm, store, max_episodes=5, keep_episodes=3)
    m.handle(hello(hours=10))  # folds the transcript: 6 episodes, more than 5
    memory = store.load("s1")
    assert memory.long_ago.text == "Long ago: episodes 0 to 2."
    assert (memory.long_ago.from_hours, memory.long_ago.to_hours, memory.long_ago.when) == (0, 2.5, "day 0")
    assert [e.text for e in memory.episodes] == ["episode 3", "episode 4", "We said hi."]
    assert [e.text for e in memory.folded] == ["episode 0", "episode 1", "episode 2"]
    long_ago_request = folds(llm)[1]
    assert "episode 0" in long_ago_request.turns[0].text and "episode 3" not in long_ago_request.turns[0].text


def test_the_previous_long_ago_is_folded_in_too():
    store = InMemoryStore()
    store.save("s1", Memory(long_ago=Episode("The very start.", 0, 1, "day 0"),
                            episodes=[Episode(f"episode {i}", i + 2, i + 2.5, f"day {i}") for i in range(6)]))
    llm = FakeLLM(([], "New long ago.", "done"), ([], "", "done"))
    m, _ = make(llm, store, max_episodes=5, keep_episodes=3)
    m.handle(hello(hours=10))
    assert "The very start." in folds(llm)[0].turns[0].text
    memory = store.load("s1")
    assert memory.long_ago.from_hours == 0 and memory.long_ago.when == "day 0", "it still starts at the start"


def test_if_long_ago_fails_the_episodes_stay():
    from test_talking_mind import BrokenLLM
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode(f"e{i}", i, i, "d") for i in range(6)]))
    m, _ = make(BrokenLLM(), store, max_episodes=5, keep_episodes=3)
    m.handle(hello(hours=10))
    assert len(store.load("s1").episodes) == 6 and store.load("s1").long_ago is None


def test_leaving_the_save_forgets_how_the_child_was_doing_there():
    llm = FakeLLM(([], "", "done"), ([("say", {"text": "Run!"})], "", "done"))
    m, _ = make(llm)
    m.handle(event(1, "hello", {"child": {"present": False, "home_activity": "harmonica"}, "context": {"save_id": "s1"}}))
    m.handle(event(2, "zombies_many", {"count": 12}))
    assert "harmonica" in talks(llm)[-1].turns[-1].text, "an event without a state: the last one known"
    m.leave_save()
    assert m.handle(event(3, "zombies_many", {"count": 12})) == [Command("say", {"text": "Run!"})]
    assert "harmonica" not in talks(llm)[-1].turns[-1].text
