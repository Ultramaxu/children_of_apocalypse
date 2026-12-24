"""Runner: poll, think, act; and patience when the game is not there."""
from coa_sidecar.game import GameLink
from coa_sidecar.llm import Image
from coa_sidecar.memory import FileMemoryStore
from coa_sidecar.minds import EchoMind, TalkingMind
from coa_sidecar.runner import Runner
from fakes import FakeHttp, event
from test_talking_mind import FakeLLM, talks


HELLO = {"child": {"present": False}, "context": {}}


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
    http = FakeHttp([{"session": "g1", "events": [event(5, "heartbeat", {"present": False})]}])
    runner(http, [], []).step()
    assert actions(http) == ["hello"]


def test_no_need_to_ask_when_the_hello_is_there():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello", HELLO)]}])
    runner(http, [], []).step()
    assert "hello" not in actions(http)


def test_asks_once_per_game_session():
    http = FakeHttp([{"session": "g1", "events": []}, {"session": "g1", "events": [event(1, "heartbeat", {"present": False})]}])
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
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello", HELLO)]}])
    game = GameLink(http, base_url="http://game", wait_s=25, session="side1", clock_ms=lambda: 0)
    Runner(game, StatusMind(), sleep=lambda s: None, log=lambda line: None).step()
    assert [body["action"] for _, body in http.posts] == ["mind_status"]


# --- events it cannot take -----------------------------------------------------

BAD_SAID = {"text": 5, "state": {"present": True}}


class Mind:
    """Remembers what it was given; fails on a ping."""

    def __init__(self):
        self.given = []

    def handle(self, event):
        self.given.append((event["type"], event["data"]))
        if event["type"] == "ping":
            raise KeyError("oops")
        return []

    def drain(self):
        return []


def step(*polls):
    http = FakeHttp([{"session": session, "events": events} for session, events in polls])
    mind, logs = Mind(), []
    r = Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=logs.append)
    for _ in polls:
        r.step()
    refused = [body["args"] for _, body in http.posts if body["action"] == "event_refused"]
    return mind.given, refused, logs


def test_an_event_that_does_not_fit_is_skipped_and_the_game_told_where():
    given, refused, logs = step(("g1", [event(1, "hello", HELLO), event(2, "player_said", BAD_SAID),
                                        event(3, "child_died")]))
    assert given == [("hello", HELLO), ("child_died", {})], "the next ones go on"
    assert refused == [{"event": "player_said", "reason": "mismatch",
                        "error": "$.data.text: 5 is not of type 'string'"}]
    assert [line for line in logs if not line.startswith(("event ", "command ", "connected "))] == [
        "could not take player_said (mismatch): $.data.text: 5 is not of type 'string'"]


def test_an_event_the_mind_fails_on_is_skipped_too():
    given, refused, logs = step(("g1", [event(1, "hello", HELLO), event(2, "ping"), event(3, "child_died")]))
    assert given[-1] == ("child_died", {})
    assert refused == [{"event": "ping", "reason": "error", "error": "KeyError: 'oops'"}]
    assert any("Traceback" in line and "raise KeyError" in line for line in logs), "where, for whoever fixes it"


def test_the_same_trouble_is_told_once_per_game():
    bad = event(2, "player_said", BAD_SAID)
    other = event(4, "player_said", {"text": "hi"})
    _, refused, logs = step(("g1", [event(1, "hello", HELLO), bad, {**bad, "id": 3}, other]), ("g2", []),
                            ("g2", [event(1, "hello", HELLO), bad]))
    assert [r["error"][:12] for r in refused] == ["$.data.text:", "$.data: 'sta", "$.data.text:"]
    assert sum("could not take" in line for line in logs) == 3


def test_after_a_hello_that_does_not_fit_the_last_saves_memory_is_left_alone(tmp_path):
    def said(id, text):
        return event(id, "player_said", {"text": text, "state": {"present": True, "world_hours": 10.0}})

    http = FakeHttp([
        {"session": "g1", "events": [event(1, "hello", {"child": {"present": True}, "context": {"save_id": "s1", "world_hours": 10.0}}),
                                     said(2, "I'm Bob")]},
        {"session": "g2", "events": []},  # another game, of a save it does not say
        {"session": "g2", "events": [event(1, "hello", {"child": {"present": True}, "context": {"save_id": 5}}),
                                     said(2, "I'm Anna")]}])
    llm = FakeLLM(([("say", {"text": "Hi Bob."})], "", "done"), ([("say", {"text": "Hi Anna."})], "", "done"))
    mind = TalkingMind(llm, persona="Your name is Theo.", log=lambda line: None, memory=FileMemoryStore(tmp_path))
    r = Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=lambda line: None)
    r.step()
    file = tmp_path / "saves" / "s1" / "memory.json"
    kept = file.read_text()
    assert "I'm Bob" in kept
    r.step()
    r.step()
    assert file.read_text() == kept, "nothing of the new game is in it"
    assert list(tmp_path.rglob("*.json")) == [file], "nor anywhere else"
    assert [body["args"]["text"] for _, body in http.posts if body["action"] == "say"] == ["Hi Bob.", "Hi Anna."], "the child still talks"
    assert "Bob" not in str(talks(llm)[-1]), "and does not know the other save's player"
    assert [body["args"]["event"] for _, body in http.posts if body["action"] == "event_refused"] == ["hello"]


def test_an_echo_mind_takes_a_hello_that_does_not_fit():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello", {}), event(2, "ping")]}])
    runner(http, [], []).step()
    assert actions(http) == ["event_refused", "say"]


# --- what the player points at ---------------------------------------------------

LOOK = {"image": 7, "distance": 3.5, "state": {"present": True}}
PICTURE = {"id": 7, "media_type": "image/jpeg", "data": "AAAA"}


def test_the_picture_of_what_the_player_points_at_goes_to_the_mind_with_it():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello", HELLO), event(2, "look_at", LOOK)]}, PICTURE])
    mind = Mind()
    Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=lambda line: None).step()
    assert mind.given[-1] == ("look_at", {**LOOK, "picture": Image("image/jpeg", "AAAA")})
    assert http.gets[-1].endswith("/image?id=7&wait=5")


def test_no_picture_from_the_game_the_mind_has_the_event_without():
    http = FakeHttp([{"session": "g1", "events": [event(1, "hello", HELLO), event(2, "look_at", LOOK)]},
                     {"error": "no image 7"}])
    mind, logs = Mind(), []
    Runner(GameLink(http, session="side1", clock_ms=lambda: 0), mind, log=logs.append).step()
    assert mind.given[-1] == ("look_at", LOOK)
    assert any("no picture for look_at" in line for line in logs)
