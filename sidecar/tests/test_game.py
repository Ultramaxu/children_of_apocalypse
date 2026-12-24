"""GameLink: the sidecar's side of the bridge (docs/protocol.md)."""
import pytest

from coa_sidecar.game import GameLink, GameUnavailable
from coa_sidecar.llm import Image
from fakes import FakeHttp, event
from test_edges import TimedHttp


def link(http):
    # clock at 0: the fakes' events (t = 0) are all recent
    return GameLink(http, base_url="http://game", wait_s=25, session="side1", clock_ms=lambda: 0)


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


def timed(id, type, t):
    e = event(id, type)
    e["t"] = t
    return e


def test_first_contact_skips_old_history_but_keeps_recent_events():
    # A restarted sidecar must not replay what the game said long ago.
    http = FakeHttp([{"session": "g1", "events": [
        timed(1, "hello", 1_000), timed(2, "ping", 50_000), timed(3, "heartbeat", 95_000)]}])
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1",
                    history_ms=10_000, clock_ms=lambda: 100_000)
    assert [e["id"] for e in game.poll()] == [3], "only the last 10 s"
    assert game.after == 3, "but the cursor moves past all of them"


def test_after_first_contact_every_event_counts():
    http = FakeHttp([
        {"session": "g1", "events": [timed(1, "hello", 99_000)]},
        {"session": "g1", "events": [timed(2, "ping", 1_000)]},   # late, but live
    ])
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1",
                    history_ms=10_000, clock_ms=lambda: 100_000)
    game.poll()
    assert [e["id"] for e in game.poll()] == [2]


def test_a_new_game_session_is_first_contact_again():
    http = FakeHttp([
        {"session": "g1", "events": [timed(1, "hello", 99_000)]},
        {"session": "g2", "events": []},
        {"session": "g2", "events": [timed(1, "hello", 1_000), timed(2, "ping", 99_500)]},
    ])
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1",
                    history_ms=10_000, clock_ms=lambda: 100_000)
    game.poll()
    game.poll()
    assert [e["id"] for e in game.poll()] == [2]


@pytest.mark.parametrize("reply", [
    [], {"session": "g1", "events": None}, {"session": "g1", "events": ["hi"]}, {"session": "g1", "events": [{"type": "ping"}]},
    {"session": "g1", "events": [{"id": "1"}]}, {"session": "g1", "events": [{"id": 1, "t": "noon"}]}])
def test_an_answer_that_is_not_the_games_is_as_no_game(reply):
    # It could not move its cursor past them: it would ask again and again, without a pause.
    with pytest.raises(GameUnavailable, match="^not the game's answer$"):
        link(FakeHttp([reply])).poll()


def test_fetches_an_image_the_game_keeps_waiting_a_little_for_it():
    http = TimedHttp([{"id": 7, "media_type": "image/jpeg", "data": "AAAA"}])
    assert link(http).image(7) == Image(media_type="image/jpeg", data="AAAA")
    assert http.gets == ["http://game/image?id=7&wait=5"]
    assert http.timeouts == [10], "longer than the game may wait"


def test_what_the_game_says_is_wrong_is_told():
    with pytest.raises(GameUnavailable, match="^no image 7, it failed$"):
        link(FakeHttp([{"error": "no image 7, it failed"}])).image(7)
    with pytest.raises(GameUnavailable, match="^no image 7$"):
        link(FakeHttp([["AAAA"]])).image(7)


@pytest.mark.parametrize("reply", [{"error": "no image 7"}, {"media_type": "image/jpeg"}, {"data": "AAAA"},
                                   {"media_type": 5, "data": "AAAA"}, ["AAAA"]])
def test_an_image_the_game_does_not_have_is_as_no_game(reply):
    with pytest.raises(GameUnavailable):
        link(FakeHttp([reply])).image(7)
