"""Contract: the messages between the game and the mind (docs/protocol.md) fit
their schemas, on both sides.

tests/examples/events.jsonl    made by the game's own code (tests/protocol_test.lua)
tests/examples/commands.jsonl  made here, by the mind; the game's tests apply
                               them, and Java checks them. After a change on
                               purpose: COA_WRITE_EXAMPLES=1 uv run pytest
"""
import json
import os
from pathlib import Path

import pytest
from jsonschema import Draft202012Validator

from coa_sidecar.budget import Budget, InMemoryBudgetStore, Limits
from coa_sidecar.game import GameLink
from coa_sidecar.memory import InMemoryStore
from coa_sidecar.minds import TOOLS, WAKEUPS, TalkingMind
from coa_sidecar.records import RecordError
from coa_sidecar.runner import Runner
from coa_sidecar.schema import load_schema
from fakes import FakeHttp, event
from test_talking_mind import FakeLLM

EXAMPLES = Path(__file__).parent / "examples"
EVENTS = [json.loads(line) for line in (EXAMPLES / "events.jsonl").read_text().splitlines()]


def strict(schema):
    """The schema, with no unknown field let through."""
    if isinstance(schema, list):
        return [strict(s) for s in schema]
    if not isinstance(schema, dict):
        return schema
    out = {key: strict(value) for key, value in schema.items()}
    if out.get("type") == "object" and "properties" in out:
        out.setdefault("additionalProperties", False)
    return out


def kinds(schema, key):
    return {rule["if"]["properties"][key]["const"] for rule in schema["allOf"]}


@pytest.mark.parametrize("sent", EVENTS, ids=lambda e: f"{e['id']} {e['type']}")
def test_what_the_game_sends_fits_field_by_field(sent):
    schema = load_schema("Event", "coa/v1")
    assert sent["type"] in kinds(schema, "type")
    Draft202012Validator(strict(schema)).validate(sent)


def test_the_mind_takes_everything_the_game_sends():
    http = FakeHttp([{"session": "g1", "events": EVENTS}])
    logs = []
    mind = TalkingMind(FakeLLM(), persona="Your name is {child_name}.", log=lambda line: None)
    Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=logs.append).step()
    assert [body for _, body in http.posts if body["action"] == "event_refused"] == []
    assert len([line for line in logs if line.startswith("event ")]) == len(EVENTS)


# What Claude calls each tool with, and the game's answer: the known places and
# the house rule are those of the game's own example.
CALLS = [
    ("say", {"text": 'I\'m "fine".'}), ("follow", {}), ("stay_here", {}), ("hide", {}), ("eat", {}), ("drink", {}), ("treat_player", {"part": "Neck"}), ("treat_player", {}),
    ("look_for", {"what": "a hammer", "words": ["hammer"], "room": "kitchen"}),
    ("do_at_home", {"activity": "tv", "room": "livingroom", "channel": "PawsTV", "volume": "quiet"}),
    ("remember", {"text": "We go north."}),
    ("set_home", {"place": "here", "name": "home"}), ("go_home", {}),
    ("avoid_area", {"place": "note:1", "name": "the shed", "radius": 15}), ("forget_area", {"name": "the shed"}),
    ("set_house_rule", {"text": "no TV after 10 pm", "kind": "forbid", "activity": "tv", "room": "bedroom", "from": 22, "to": 7}),
    ("set_house_rule", {"text": "in bed by 9:30 pm", "kind": "bedtime", "at": 21.5}),
    ("drop_house_rule", {"id": "r1"}), ("change_hope", {"change": 4}),
]


MOM = {"name": "Dana", "hair": "curly", "hair_color": "brown", "top": "jacket", "top_color": "green"}


class Unreadable(InMemoryStore):
    """One save's memory cannot be read."""

    def load(self, save_id):
        if save_id == "unreadable":
            raise RecordError("damaged")
        return super().load(save_id)


def everything_the_mind_sends():
    said = next(e for e in EVENTS if e["type"] == "player_said")
    at_home = next(e["data"]["home"] for e in EVENTS if e["type"] == "heartbeat" and "home" in e["data"])
    said = {**said, "data": {**said["data"], "state": {**said["data"]["state"], "home": at_home}}}
    hello = [e for e in EVENTS if e["type"] == "hello"][-1]
    http = FakeHttp([{"session": "g1", "events": [event(1, "ping")]},  # it missed the hello: asks for it
                     {"session": "g1", "events": [event(2, "nonsense", data=[1])]},
                     {"session": "g1", "events": [{**hello, "id": 3}, {**said, "id": 4}, event(5, "mom_wanted")]},
                     {"session": "g1", "events": [event(6 + i, kind, WAKEUP_DATA[kind]) for i, kind in enumerate(WAKEUPS)]},
                     {"session": "g1", "events": [event(50, "hello", {"child": {"present": False}, "context": {"save_id": "unreadable"}})]}])
    budget = Budget(Limits(events_per_game_hour=0, remarks_per_game_hour=0, calls_per_day=10), store=InMemoryBudgetStore(), today=lambda: "2026-12-20")
    mind = TalkingMind(FakeLLM((CALLS, "", "done"), ([("describe_mom", MOM)], "", "done")), persona="Your name is {child_name}.", log=lambda line: None, budget=budget,
                       memory=Unreadable())
    runner = Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=lambda line: None)
    for _ in range(5):
        runner.step()
    return [body for _, body in http.posts]


WAKEUP_DATA = {e["type"]: e["data"] for e in EVENTS}


def test_what_the_mind_sends_fits_field_by_field_and_is_what_the_game_is_tested_with():
    assert {name for name, _ in CALLS} == {tool.name for tool in TOOLS}, "a call of every tool"
    sent = everything_the_mind_sends()
    schema = load_schema("Command", "coa/v1")
    for command in sent:
        Draft202012Validator(strict(schema)).validate(command)
    assert {c["action"] for c in sent} == kinds(schema, "action") - {"goto"}, "every action (no tool walks him to a spot)"
    lines = "".join(json.dumps(c, ensure_ascii=False) + "\n" for c in sent)
    if os.environ.get("COA_WRITE_EXAMPLES"):
        (EXAMPLES / "commands.jsonl").write_text(lines)
    assert (EXAMPLES / "commands.jsonl").read_text() == lines, "see the top of this file"
