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
    assert http.posts == [("http://game/commands",
                           {"session": "side1", "id": 1, "action": "say", "args": {"text": "pong"}})]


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
