"""GameLink: the sidecar's side of the bridge (docs/protocol.md)."""
import pytest

from coa_sidecar.game import GameLink, GameUnavailable
from fakes import FakeHttp, event


def link(http):
    return GameLink(http, base_url="http://game", wait_s=25, session="side1")


def test_polls_events_after_its_cursor_and_moves_it():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello"), event(2, "ping")]}])
    game = link(http)
    events = game.poll()
    assert [e["type"] for e in events] == ["hello", "ping"]
    assert http.gets[0] == "http://game/events?after=0&wait=25"
    game.poll()
    assert http.gets[1] == "http://game/events?after=2&wait=25"


def test_a_new_game_session_starts_the_cursor_over():
    http = FakeHttp([
        {"session": "g1", "events": [event(1, "hello"), event(2, "ping")]},
        {"session": "g2", "events": []},                 # the game was restarted
        {"session": "g2", "events": [event(1, "hello")]},
    ])
    game = link(http)
    game.poll()
    assert game.poll() == []                       # sees the new session, starts over
    assert [e["id"] for e in game.poll()] == [1]
    assert http.gets[2] == "http://game/events?after=0&wait=25"


def test_sends_commands_numbered_in_its_own_session():
    http = FakeHttp()
    game = link(http)
    game.send("say", text="hi")
    game.send("follow")
    assert http.posts == [
        ("http://game/commands", {"session": "side1", "id": 1, "action": "say", "args": {"text": "hi"}}),
        ("http://game/commands", {"session": "side1", "id": 2, "action": "follow", "args": {}}),
    ]


def test_a_game_that_is_not_running_is_reported():
    http = FakeHttp()
    http.down = True
    with pytest.raises(GameUnavailable):
        link(http).poll()
