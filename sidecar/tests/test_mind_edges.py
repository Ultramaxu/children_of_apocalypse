"""TalkingMind edges found by mutation testing: tool results, prompts for
folding, what each call is counted as, and the time labels."""
from coa_sidecar.budget import Budget, InMemoryBudgetStore, Limits
from coa_sidecar.memory import Episode, InMemoryStore, Memory
from coa_sidecar.minds import RULES, Command, TalkingMind, house_rule_problem, time_label
from fakes import event
from test_talking_mind import FakeLLM, said, talks

KNOWN = [{"id": "here", "what": "the building you are in", "x": 100, "y": 200}]  # no z: the ground floor
STATE = {"places": {"known": KNOWN}, "house_rules": [{"id": "r1", "text": "no TV"}], "world_hours": 30.0}


class RecordingBudget(Budget):
    """A budget that notes the kind of each call asked for and spent."""

    def __init__(self):
        super().__init__(Limits(events_per_game_hour=9, calls_per_day=99), store=InMemoryBudgetStore(),
                         today=lambda: "d", log=lambda line: None)
        self.asked, self.spent = [], []

    def allows(self, kind, hours, minor=False):
        self.asked.append(kind)
        return super().allows(kind, hours, minor)

    def spend(self, kind, hours, cost_usd):
        self.spent.append(kind)
        super().spend(kind, hours, cost_usd)


def mind(llm, **kw):
    kw.setdefault("budget", RecordingBudget())
    return TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None, **kw)


def results(llm, exchange=1):
    return [(r.content, r.is_error) for r in talks(llm)[exchange].turns[-1].tool_results]


# --- tools ------------------------------------------------------------------

def test_every_successful_tool_call_reports_done_and_no_error():
    calls = [("follow", {}), ("set_home", {"place": "here", "name": "home"}), ("drop_house_rule", {"id": "r1"}),
             ("set_house_rule", {"text": "no TV", "kind": "forbid", "activity": "tv"}), ("remember", {"text": "x"})]
    llm = FakeLLM((calls, "", "done"), ([], "", "done"))
    m = mind(llm)
    m.handle(said("Do it all.", STATE))
    m.handle(said("Well?", STATE))
    assert results(llm) == [("done", False)] * 4 + [("remembered", False)]


def test_a_place_without_a_floor_is_the_ground_floor_and_names_have_defaults():
    llm = FakeLLM(([("set_home", {"place": "here"}), ("avoid_area", {"place": "here"})], "", "done"))
    assert mind(llm).handle(said("Here.", STATE)) == [
        Command("set_home", {"name": "Home", "x": 100, "y": 200, "z": 0}),
        Command("avoid", {"name": "the building you are in", "x": 100, "y": 200, "z": 0, "radius": 30})]


def test_an_unknown_place_lists_what_each_known_one_is():
    llm = FakeLLM(([("set_home", {"place": "nope"})], "", "done"), ([], "", "done"))
    m = mind(llm)
    m.handle(said("There.", STATE))
    m.handle(said("Well?", STATE))
    [(content, is_error)] = results(llm)
    assert is_error and "here (the building you are in)" in content


def test_no_known_places_or_rules_yet_is_said_so():
    llm = FakeLLM(([("set_home", {"place": "x"}), ("drop_house_rule", {"id": "r1"})], "", "done"), ([], "", "done"))
    m = mind(llm)
    m.handle(said("Hi.", {}))
    m.handle(said("Well?", {}))
    assert [c.endswith("none") for c, _ in results(llm)] == [True, True]


def test_remember_with_nothing_to_remember_keeps_nothing():
    llm = FakeLLM(([("remember", {})], "", "done"))
    m = mind(llm)
    m.handle(said("Remember.", STATE))
    assert m.memory.facts == []


def test_a_house_rule_keeps_its_room():
    rule = {"text": "not in the basement", "kind": "forbid", "room": "basement"}
    llm = FakeLLM(([("set_house_rule", rule)], "", "done"))
    assert mind(llm).handle(said("Stay out.", STATE)) == [Command("house_rule", rule)]


def test_house_rule_hours_run_from_0_up_to_not_including_24():
    ok = {"text": "x", "kind": "forbid", "activity": "tv"}
    assert house_rule_problem({**ok, "from": 0, "to": 7}) is None
    assert house_rule_problem({**ok, "from": 22, "to": 24}) is not None
    assert house_rule_problem({**ok, "from": 22, "to": 23.99}) is None
    assert house_rule_problem({**ok, "from": -1, "to": 7}) is not None
    assert house_rule_problem({**ok, "from": True, "to": 7}) is not None, "not a bool"


def test_house_rule_problems_by_kind():
    assert house_rule_problem({"kind": "prefer", "activity": "read"}) is None
    assert house_rule_problem({"kind": "prefer"}) == "a prefer needs an activity"
    assert house_rule_problem({"kind": "forbid", "room": "basement"}) is None
    assert house_rule_problem({"kind": "forbid"}) == "a forbid needs an activity or a room"
    assert house_rule_problem({"kind": "forbid", "activity": "tv", "from": 22}) == "from and to go together"
    assert house_rule_problem({"kind": "bedtime", "at": 21}) is None
    assert house_rule_problem({"kind": "bedtime", "at": 24}) == "a bedtime needs at, an hour of the day, 0 to 24"


# --- what he says and keeps ------------------------------------------------------------

def test_plain_text_with_other_tools_is_said_first():
    llm = FakeLLM(([("follow", {})], "Okay, coming.", "done"))
    assert mind(llm).handle(said("Come.", STATE)) == [Command("say", {"text": "Okay, coming."}), Command("follow")]


def test_only_what_he_says_goes_in_his_transcript_stamped_with_the_time():
    rule = {"text": "no TV after 10", "kind": "forbid", "activity": "tv"}
    llm = FakeLLM(([("say", {"text": "Fine."}), ("set_house_rule", rule)], "", "done"))
    m = mind(llm)
    m.handle(said("No TV after 10.", STATE))
    assert [(l.who, l.text, l.hours) for l in m.memory.transcript] == [
        ("The adult", "No TV after 10.", 30.0), ("Theo", "Fine.", 30.0)]


def test_an_event_goes_in_his_transcript_as_what_happened():
    llm = FakeLLM(([("say", {"text": "Ow."})], "", "done"))
    m = mind(llm)
    m.handle(event(1, "child_hurt", {"state": STATE}))
    assert (m.memory.transcript[0].who, m.memory.transcript[0].text) == ("(what happened)", "You just got hurt.")


def test_a_player_line_without_text_is_an_empty_line():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(event(1, "player_said", {"state": STATE}))
    assert "<player></player>" in talks(llm)[0].turns[-1].text


def test_the_state_goes_as_json_with_sorted_keys_and_the_turn_is_the_users():
    llm = FakeLLM()
    mind(llm).handle(said("Hi.", {"zeta": 1, "alpha": 2}))
    turn = talks(llm)[0].turns[-1]
    assert turn.role == "user"
    assert turn.text.startswith('<game_state>{"alpha": 2, "zeta": 1}</game_state>\n')


def test_before_any_heartbeat_a_line_without_state_still_goes_through():
    llm = FakeLLM()
    mind(llm).handle(event(1, "player_said", {"text": "Hi."}))
    assert "<game_state>{}</game_state>" in talks(llm)[0].turns[-1].text


def test_the_system_prompt_is_persona_rules_then_memories():
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode("We met.", 1, 2, "day 1")]))
    llm = FakeLLM()
    m = mind(llm, memory=store)
    m.handle(event(1, "hello", {"context": {"save_id": "s1"}}))
    m.handle(said("Hi.", STATE))
    system = talks(llm)[0].system
    assert system == "Your name is Theo.\n\n" + RULES + "\n" + m.memory.block() + "\n"


def test_without_memories_the_system_prompt_ends_with_the_rules():
    llm = FakeLLM()
    mind(llm).handle(said("Hi.", STATE))
    assert talks(llm)[0].system == "Your name is Theo.\n\n" + RULES


# --- each call counted as what it is -------------------------------------------------

def test_talk_events_and_upkeep_are_asked_for_and_spent_as_such():
    budget = RecordingBudget()
    llm = FakeLLM(([], "", "done"), ([], "", "done"), ([], "We talked.", "done"))
    m = mind(llm, budget=budget)
    m.handle(said("Hi.", STATE))
    m.handle(event(2, "child_hurt", {"state": STATE}))
    m.handle(event(3, "child_died"))
    assert set(budget.asked) == {"talk", "event"}
    assert budget.spent == ["talk", "event", "upkeep"]


def test_where_the_budget_stands_is_at_the_minds_hour():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(event(2, "child_hurt", {"state": STATE}))
    [status] = m.drain()
    assert status.args["events_this_hour"] == 1, "the event at hour 30 counts at hour 30"


# --- folding memories ---------------------------------------------------------------------

def folding_mind(llm, **kw):
    m = mind(llm, **kw)
    m.handle(event(1, "hello", {"context": {"player_first_name": "Bob"}}))
    return m


def test_folding_asks_without_tools_in_his_name_with_the_lines_one_per_row():
    llm = FakeLLM(([], "", "done"), ([], "We talked.", "done"))
    m = folding_mind(llm)
    m.handle(said("Hi.", STATE))
    m.handle(event(2, "child_died"))
    fold = llm.requests[-1]
    assert fold.tools == ()
    assert "Theo" in fold.system and "Bob" in fold.system
    assert fold.turns[0].role == "user"
    assert fold.turns[0].text == "Bob: Hi."


def test_folding_without_names_uses_the_child_and_the_adult():
    llm = FakeLLM(([], "", "done"), ([], "We talked.", "done"))
    m = TalkingMind(llm, persona="No name here.", log=lambda line: None, budget=RecordingBudget())
    m.handle(said("Hi.", STATE))
    m.handle(event(2, "child_died"))
    assert "The child" in llm.requests[-1].system and "The adult" in llm.requests[-1].system


def test_a_fold_that_came_back_cut_short_or_empty_waits():
    for reply in (([], "A memory.", "truncated"), ([], "  ", "done")):
        llm = FakeLLM(([], "", "done"), reply)
        m = folding_mind(llm)
        m.handle(said("Hi.", STATE))
        m.handle(event(2, "child_died"))
        assert m.memory.episodes == [] and len(m.memory.transcript) == 1, reply


def test_carrying_no_lines_or_one():
    for carry, expected in ((0, []), (1, ["Hi."])):
        llm = FakeLLM(([], "", "done"), ([], "We talked.", "done"))
        m = folding_mind(llm, carry_lines=carry)
        m.handle(said("Hi.", STATE))
        m.handle(event(2, "child_died"))
        assert [l.text for l in m.memory.recent] == expected, carry


def long_ago_mind(llm, episodes):
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode(f"e{i}", i, i, f"day {i}") for i in range(episodes)]))
    m = mind(llm, memory=store, max_episodes=3, keep_episodes=1)
    m.handle(event(1, "hello", {"context": {"save_id": "s1", "player_first_name": "Bob", "world_hours": 100}}))
    return m


def test_exactly_max_episodes_is_not_too_many():
    llm = FakeLLM()
    m = long_ago_mind(llm, 3)
    m.handle(event(2, "child_despawned"))
    assert m.memory.long_ago is None and llm.requests == []


def test_folding_long_ago_asks_without_tools_with_one_memory_per_row():
    llm = FakeLLM(([], "Long ago.", "done"))
    m = long_ago_mind(llm, 4)
    m.handle(event(2, "child_despawned"))
    request = llm.requests[0]
    assert request.tools == () and request.turns[0].role == "user"
    assert request.turns[0].text == "day 0: e0\nday 1: e1\nday 2: e2"
    assert "Theo" in request.system and "Bob" in request.system


def test_a_long_ago_fold_cut_short_or_empty_waits():
    for reply in (([], "Long ago.", "truncated"), ([], " ", "done")):
        m = long_ago_mind(FakeLLM(reply), 4)
        m.handle(event(2, "child_despawned"))
        assert m.memory.long_ago is None and len(m.memory.episodes) == 4, reply


def test_folded_episodes_add_up_over_long_ago_folds():
    llm = FakeLLM(([], "Long ago.", "done"), ([], "Longer ago.", "done"))
    m = long_ago_mind(llm, 4)
    m.handle(event(2, "child_despawned"))
    m.memory.episodes += [Episode(f"n{i}", 50 + i, 50 + i, "") for i in range(3)]
    m.handle(event(3, "child_despawned"))
    assert [e.text for e in m.memory.folded] == ["e0", "e1", "e2", "e3", "n0", "n1"]


# --- saves, names and time -------------------------------------------------------------------

def test_an_older_save_by_more_than_a_moment_starts_a_new_chunk():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(event(1, "hello", {"context": {"save_id": "s", "world_hours": 10.0}}))
    m.handle(said("Hi.", {"world_hours": 10.0}))
    m.handle(event(2, "hello", {"context": {"save_id": "s", "world_hours": 10.0 - 0.01}}))
    m.handle(said("Hi.", {"world_hours": 10.0}))
    assert len(talks(llm)[1].turns) == 3, "0.01 h back: the same moment, same chunk"
    m.handle(event(3, "hello", {"context": {"save_id": "s", "world_hours": 9.5}}))
    m.handle(said("Hi.", {"world_hours": 9.5}))
    assert len(talks(llm)[2].turns) == 1, "half an hour back: a new chunk"


def test_a_new_child_after_his_death_archives_only_a_save_it_may_write():
    class Store(InMemoryStore):
        archived = []

        def archive(self, save_id):
            Store.archived.append(save_id)
    m = mind(FakeLLM(), memory=Store())
    m.handle(event(1, "child_died"))
    m.handle(event(2, "child_spawned"))
    assert Store.archived == [], "no save id: nothing to archive"


def test_a_mind_without_a_name_does_not_name_him():
    m = TalkingMind(FakeLLM(), persona="No name here.", log=lambda line: None)
    assert m.handle(event(1, "child_spawned")) == []


def test_a_mind_without_a_store_keeps_memories_while_it_runs():
    llm = FakeLLM(([("remember", {"text": "Bob likes cats."})], "", "done"))
    m = TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None)
    m.handle(event(1, "hello", {"context": {"save_id": "s1"}}))
    m.handle(said("I like cats.", STATE))
    assert m.store.load("s1").facts[0].text == "Bob likes cats."


def test_time_labels():
    assert time_label({"day": 3, "hour": 7, "minute": 5}, 0) == "day 3, 07:05"
    assert time_label({"day": 3}, 0) == "day 3, 00:00", "no hour or minute: midnight"
    assert time_label(None, 0.0) == "day 1"
    assert time_label(None, 47.9) == "day 2"
    assert time_label(None, 48.0) == "day 3"


def test_html_comments_in_the_persona_may_span_lines():
    from coa_sidecar.minds import render_persona
    assert render_persona("<!-- a note\nover lines -->In {town}.", {"town": "Rosewood"}) == "In Rosewood."


# --- more edges (second round) ----------------------------------------------------------------

TWO_PLACES = [{"id": "here", "what": "the building you are in", "x": 1, "y": 2, "z": 2},
              {"id": "note:1", "what": 'your map note "mall"', "x": 9, "y": 9}]
TWO_RULES = [{"id": "r1", "text": "no TV"}, {"id": "r2", "text": "bed by 9"}]


def test_errors_list_the_known_places_and_rules_one_after_the_other():
    llm = FakeLLM(([("set_home", {"place": "x"}), ("drop_house_rule", {"id": "r9"})], "", "done"), ([], "", "done"))
    m = mind(llm)
    state = {"places": {"known": TWO_PLACES}, "house_rules": TWO_RULES}
    m.handle(said("Hi.", state))
    m.handle(said("Well?", state))
    assert [c for c, _ in results(llm)] == [
        "no known place 'x'; the known places are: here (the building you are in), note:1 (your map note \"mall\")",
        "no house rule 'r9'; the house rules are: r1: no TV; r2: bed by 9"]


def test_a_known_place_upstairs_keeps_its_floor_and_avoiding_it_is_done():
    llm = FakeLLM(([("avoid_area", {"place": "here", "name": "attic", "radius": 10})], "", "done"), ([], "", "done"))
    m = mind(llm)
    state = {"places": {"known": TWO_PLACES}}
    assert m.handle(said("Not up there.", state)) == [Command("avoid", {"name": "attic", "x": 1, "y": 2, "z": 2, "radius": 10})]
    m.handle(said("Ok?", state))
    assert results(llm) == [("done", False)]


def test_an_unknown_rule_activity_lists_them_all():
    assert house_rule_problem({"kind": "forbid", "activity": "juggle"}) == (
        "unknown activity 'juggle'; the activities are: get_food, get_water, harmonica, read, roam, see_player, sit, tv, window")
    assert house_rule_problem({"kind": "forbid", "activity": "tv", "from": 22, "to": 30}) == (
        "from and to are hours of the day, 0 to 24")


def test_said_and_a_say_tool_too_only_the_tool_speaks():
    llm = FakeLLM(([("say", {"text": "Okay."})], "Some thinking out loud.", "done"))
    assert mind(llm).handle(said("Come.", STATE)) == [Command("say", {"text": "Okay."})]


def test_a_line_before_the_game_says_the_time_is_stamped_at_hour_0():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(event(1, "player_said", {"text": "Hi.", "state": {}}))
    assert (m.memory.transcript[0].hours, m.memory.transcript[0].when) == (0.0, "day 1")


def test_folding_puts_each_line_on_its_own_row():
    llm = FakeLLM(([("say", {"text": "Yo."})], "", "done"), ([], "We talked.", "done"))
    m = folding_mind(llm)
    m.handle(said("Hi.", STATE))
    m.handle(event(2, "child_died"))
    assert llm.requests[-1].turns[0].text == "Bob: Hi.\nTheo: Yo."


def test_folding_without_a_name_says_the_child():
    llm = FakeLLM(([], "", "done"), ([], "We talked.", "done"))
    m = TalkingMind(llm, persona="No name here.", log=lambda line: None, budget=RecordingBudget())
    m.handle(said("Hi.", STATE))
    m.handle(event(2, "child_died"))
    assert "memories of The child, " in llm.requests[-1].system


def test_folding_long_ago_is_upkeep_too():
    budget = RecordingBudget()
    store = InMemoryStore()
    store.save("s1", Memory(episodes=[Episode(f"e{i}", i, i, "") for i in range(4)]))
    m = mind(FakeLLM(([], "Long ago.", "done")), memory=store, max_episodes=3, keep_episodes=1, budget=budget)
    m.handle(event(1, "hello", {"context": {"save_id": "s1", "world_hours": 100}}))
    m.handle(event(2, "child_despawned"))
    assert budget.spent == ["upkeep"]


def test_a_memory_it_could_not_read_is_never_archived():
    from coa_sidecar.records import RecordError

    class Unreadable(InMemoryStore):
        archived = []

        def load(self, save_id):
            raise RecordError("newer")

        def archive(self, save_id):
            Unreadable.archived.append(save_id)
    m = mind(FakeLLM(), memory=Unreadable())
    m.handle(event(1, "hello", {"context": {"save_id": "s1"}}))
    m.handle(event(2, "child_died"))
    m.handle(event(3, "child_spawned"))
    assert Unreadable.archived == []
