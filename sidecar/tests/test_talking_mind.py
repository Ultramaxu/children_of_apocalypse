"""TalkingMind: the child's mind on an LLM (behind the port, faked here)."""
from coa_sidecar.llm import LlmReply, ToolCall, Turn, Usage
from coa_sidecar.minds import Command, TalkingMind
from fakes import event


class FakeLLM:
    """Returns scripted replies (as tool-call lists) and records requests."""

    def __init__(self, *replies):
        self.replies = list(replies)
        self.requests = []

    def complete(self, request):
        self.requests.append(request)
        calls, text, stop = self.replies.pop(0) if self.replies else ([], "", "done")
        tool_calls = tuple(ToolCall(f"call{len(self.requests)}_{i}", name, args)
                           for i, (name, args) in enumerate(calls))
        turn = Turn(role="assistant", raw={"reply": len(self.requests)})
        return LlmReply(text=text, tool_calls=tool_calls, assistant_turn=turn,
                        usage=Usage(input_tokens=100, output_tokens=20, cost_usd=0.001), stop=stop)


def talks(llm):
    """The conversation's requests (folding memories is a request without tools)."""
    return [r for r in llm.requests if r.tools]


def said(text, state=None):
    return event(1, "player_said", {"text": text, "state": state or {"orders": {"kind": "follow"}}})


def mind(llm, **kw):
    return TalkingMind(llm, persona="You are Theo, 9.", log=lambda line: None, **kw)


def test_answers_the_player_through_the_say_tool():
    llm = FakeLLM(([("say", {"text": "Yeah, whatever."})], "", "done"))
    assert mind(llm).handle(said("Are you ok?")) == [Command("say", {"text": "Yeah, whatever."})]


def test_the_request_has_the_persona_the_tools_and_what_was_said_with_the_state():
    llm = FakeLLM()
    mind(llm).handle(said("Are you ok?", {"orders": {"kind": "stay"}, "alert": 12}))
    request = llm.requests[0]
    assert "You are Theo, 9." in request.system
    assert [t.name for t in request.tools] == ["say", "follow", "stay_here", "hide", "remember",
                                              "set_home", "go_home", "avoid_area", "forget_area",
                                              "set_house_rule", "eat", "drink", "treat_player", "look_for", "do_at_home",
                                              "drop_house_rule", "change_hope"]
    assert "Are you ok?" in request.turns[-1].text
    assert '"alert": 12' in request.turns[-1].text, "the game state, as JSON"


def test_movement_tools_become_orders():
    llm = FakeLLM(([("follow", {}), ("stay_here", {}), ("hide", {})], "", "done"))
    assert mind(llm).handle(said("Move!")) == [Command("follow"), Command("stay"), Command("hide")]


def test_the_next_turn_reports_the_tool_calls_done_and_keeps_history_as_it_was():
    llm = FakeLLM(([("say", {"text": "Fine."})], "", "done"), ([], "", "done"))
    m = mind(llm)
    m.handle(said("Hi"))
    m.handle(said("Follow me"))
    first, second = llm.requests
    assert second.turns[:2] == first.turns + (Turn(role="assistant", raw={"reply": 1}),), "append-only"
    results = second.turns[2].tool_results
    assert [(r.call_id, r.content) for r in results] == [("call1_0", "done")]


def test_plain_text_without_a_say_call_is_still_spoken():
    llm = FakeLLM(([], "  I'm hungry.  ", "done"))
    assert mind(llm).handle(said("Hi")) == [Command("say", {"text": "I'm hungry."})]


def test_a_refusal_gets_a_line_in_character():
    llm = FakeLLM(([], "", "refused"))
    [command] = mind(llm).handle(said("..."))
    assert command.action == "say" and command.args["text"]


def test_an_unknown_tool_is_reported_back_as_an_error():
    llm = FakeLLM(([("fly", {})], "", "done"), ([], "", "done"))
    m = mind(llm)
    assert m.handle(said("Fly")) == []
    m.handle(said("Ok"))
    [result] = llm.requests[1].turns[2].tool_results
    assert result.is_error


def test_uses_the_latest_heartbeat_when_the_event_has_no_state():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(event(1, "heartbeat", {"alert": 42}))
    m.handle(event(2, "player_said", {"text": "Hey"}))
    assert '"alert": 42' in llm.requests[0].turns[-1].text


def test_starts_a_fresh_conversation_when_it_gets_long():
    llm = FakeLLM()
    m = mind(llm, max_exchanges=2)
    for _ in range(3):
        m.handle(said("Hi"))
    assert len(talks(llm)[1].turns) == 3, "second exchange: the first one and the new line"
    assert len(talks(llm)[2].turns) == 1, "third: a fresh conversation"


def test_starts_fresh_when_the_child_dies():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(said("Hi"))
    m.handle(event(2, "child_died"))
    m.handle(said("Hi"))
    assert len(talks(llm)[1].turns) == 1


def test_adds_up_what_it_costs():
    llm = FakeLLM()
    m = mind(llm)
    m.handle(said("Hi"))
    m.handle(said("Hi"))
    assert abs(m.cost_usd - 0.002) < 1e-9


class BrokenLLM:
    def __init__(self):
        self.calls = 0

    def complete(self, request):
        from coa_sidecar.llm import LlmError
        self.calls += 1
        raise LlmError("no network")


def test_when_the_llm_fails_he_says_a_line_and_forgets_the_failed_turn():
    m = mind(BrokenLLM())
    [command] = m.handle(said("Hi"))
    assert command.action == "say" and command.args["text"]
    assert m.turns == [], "the failed exchange is not kept"


def test_tells_the_game_his_name_when_it_says_hello_with_a_child():
    m = TalkingMind(FakeLLM(), persona="Your name is Theo.", name="Theo", log=lambda line: None)
    with_child = event(1, "hello", {"child": {"present": True}})
    without = event(1, "hello", {"child": {"present": False}})
    assert m.handle(with_child) == [Command("set_name", {"name": "Theo"})]
    assert m.handle(without) == []


def test_tells_the_game_his_name_when_he_spawns():
    m = TalkingMind(FakeLLM(), persona="Your name is Theo.", name="Theo", log=lambda line: None)
    assert m.handle(event(1, "child_spawned")) == [Command("set_name", {"name": "Theo"})]


def test_the_name_comes_from_the_persona():
    from coa_sidecar.minds import name_from_persona
    assert name_from_persona("# Who\n\nYour name is Theo. You are ten.") == "Theo"
    assert name_from_persona("No name here.") is None


def test_the_persona_template_is_filled_from_the_game_context():
    from coa_sidecar.minds import render_persona
    template = "You were in {town}. {player_first_name} found you. {not_a_key} stays."
    assert render_persona(template, {"town": "Rosewood", "player_first_name": "Bob"}) == \
        "You were in Rosewood. Bob found you. {not_a_key} stays."


def test_missing_context_falls_back_to_defaults():
    from coa_sidecar.minds import render_persona
    assert render_persona("In {town}, {player_first_name}.", {}) == "In a small town, the adult."
    assert render_persona("In {town}.", {"town": None}) == "In a small town."


def test_hello_fills_the_persona_for_this_save():
    llm = FakeLLM()
    m = TalkingMind(llm, persona="Your name is Theo. You were in {town} with {player_first_name}.",
                    log=lambda line: None)
    m.handle(event(1, "hello", {"child": {"present": True}, "context": {"town": "Rosewood", "player_first_name": "Bob"}}))
    m.handle(said("Hi"))
    assert "You were in Rosewood with Bob." in llm.requests[0].system


def test_another_save_starts_a_fresh_conversation():
    llm = FakeLLM()
    m = TalkingMind(llm, persona="Your name is Theo. In {town}.", log=lambda line: None)
    m.handle(event(1, "hello", {"context": {"town": "Rosewood"}}))
    m.handle(said("Hi"))
    m.handle(event(1, "hello", {"context": {"town": "Riverside"}}))
    m.handle(said("Hi"))
    assert len(talks(llm)[1].turns) == 1, "a fresh conversation"
    assert "In Riverside." in talks(llm)[1].system


def test_the_same_save_again_keeps_the_conversation():
    llm = FakeLLM()
    m = TalkingMind(llm, persona="Your name is Theo. In {town}.", log=lambda line: None)
    m.handle(event(1, "hello", {"context": {"town": "Rosewood"}}))
    m.handle(said("Hi"))
    m.handle(event(1, "hello", {"context": {"town": "Rosewood"}}))
    m.handle(said("Hi"))
    assert len(llm.requests[1].turns) == 3


def test_comments_in_the_persona_are_for_people_not_the_model():
    from coa_sidecar.minds import render_persona
    assert render_persona("<!-- {town}: the town -->\nIn {town}.", {"town": "Rosewood"}).strip() == "In Rosewood."


def test_he_may_say_nothing_at_all():
    llm = FakeLLM(([], "", "done"))
    assert mind(llm).handle(said("Okay, bye.")) == []


def test_a_stage_direction_in_plain_text_is_not_said():
    for text in ("*nods*", "(says nothing)", "[stays quiet]", "  *shrugs*  "):
        llm = FakeLLM(([], text, "done"))
        assert mind(llm).handle(said("Okay, bye.")) == [], text


def test_the_rules_say_he_need_not_answer():
    from coa_sidecar.minds import RULES
    assert "need not answer" in RULES


def test_eat_and_drink_tools_become_commands():
    llm = FakeLLM(([("eat", {}), ("drink", {})], "", "done"))
    assert mind(llm).handle(said("Eat something.")) == [Command("eat"), Command("drink")]


def test_treating_the_player_names_the_wound_or_leaves_it_to_the_game():
    llm = FakeLLM(([("treat_player", {"part": " Left Hand "}), ("treat_player", {}), ("treat_player", {"part": " "})], "", "done"))
    assert mind(llm).handle(said("Help me with this.")) == [
        Command("treat_player", {"part": "Left Hand"}), Command("treat_player"), Command("treat_player")]


def test_the_rules_explain_first_aid():
    from coa_sidecar.minds import RULES
    assert "first_aid" in RULES and "treat_player" in RULES


def test_the_rules_explain_the_player_clearing_zombies():
    from coa_sidecar.minds import RULES
    assert "player_clearing" in RULES


def test_the_rules_explain_what_he_carries():
    from coa_sidecar.minds import RULES
    assert "carrying" in RULES and "eat" in RULES
