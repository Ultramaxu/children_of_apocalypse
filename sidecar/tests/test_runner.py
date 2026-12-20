"""Runner: poll, think, act; and patience when the game is not there."""
from coa_sidecar.game import GameLink
from coa_sidecar.minds import EchoMind
from coa_sidecar.runner import Runner
from fakes import FakeHttp, event


def runner(http, sleeps, logs):
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1", clock_ms=lambda: 0)
    return Runner(game, EchoMind(), sleep=sleeps.append, log=logs.append)


def test_a_step_turns_events_into_commands():
    http = FakeHttp([{"session": "g1", "events": [event(1, "ping")]}])
    runner(http, [], []).step()
    pong = [body for _, body in http.posts if body["action"] == "say"]
    assert pong == [{"session": "side1", "id": 2, "action": "say", "args": {"text": "pong"}}], \
        "after asking for the hello it missed"


def test_waits_longer_and_longer_while_the_game_is_away_then_recovers():
    http = FakeHttp()
    http.down = True
    sleeps, logs = [], []
    r = runner(http, sleeps, logs)
    for _ in range(6):
        r.step()
    assert sleeps == [1, 2, 4, 8, 10, 10]
    assert sum("not reachable" in line for line in logs) == 1, "says so once"
    http.down = False
    r.step()
    assert any("connected" in line for line in logs), "says when it is back"
    http.down = True
    r.step()
    assert sleeps[-1] == 1, "starts over at 1 s"


def actions(http):
    return [body["action"] for _, body in http.posts]


def test_a_sidecar_that_missed_the_games_hello_asks_for_it():
    # Restarted while the game runs: the game's hello is long gone.
    http = FakeHttp([{"session": "g1", "events": [event(5, "heartbeat")]}])
    runner(http, [], []).step()
    assert actions(http) == ["hello"]


def test_no_need_to_ask_when_the_hello_is_there():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello")]}])
    runner(http, [], []).step()
    assert "hello" not in actions(http)


def test_asks_once_per_game_session():
    http = FakeHttp([{"session": "g1", "events": []}, {"session": "g1", "events": [event(1, "heartbeat")]}])
    r = runner(http, [], [])
    r.step()
    r.step()
    assert actions(http) == ["hello"]


class StatusMind:
    """Answers nothing, but has something of its own to send."""

    def handle(self, event):
        return []

    def drain(self):
        from coa_sidecar.minds import Command
        return [Command("mind_status", {"calls_today": 1})]


def test_after_the_events_it_sends_what_the_mind_has_of_its_own():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello")]}])
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1", clock_ms=lambda: 0)
    Runner(game, StatusMind(), sleep=lambda s: None, log=lambda line: None).step()
    assert [body["action"] for _, body in http.posts] == ["mind_status"]
