"""Edges found by mutation testing (uv run mutmut run): exact boundaries, defaults
for missing fields, and what the error says."""
import json
from types import SimpleNamespace as NS

import pytest

from coa_sidecar.adapters.claude import MODEL, PRICES, ClaudeLLM, _usage
from coa_sidecar.budget import Budget, Day, FileBudgetStore, InMemoryBudgetStore, Limits
from coa_sidecar.game import GameLink
from coa_sidecar.llm import LlmError
from coa_sidecar.memory import Episode, Fact, FileMemoryStore, InMemoryStore, Line, Memory, default_data_dir
from coa_sidecar.minds import EchoMind
from coa_sidecar.records import RecordError, Records
from coa_sidecar.runner import Runner
from fakes import FakeHttp, event
from test_claude_adapter import FakeClient, request, response


# --- memory -------------------------------------------------------------------

def test_what_happened_exactly_at_the_save_is_kept():
    m = Memory(facts=[Fact("f", 20, "")], episodes=[Episode("e", 10, 20, "")],
               recent=[Line("Bob", "hi", 20, "")], long_ago=Episode("long", 1, 20, ""), died_at=20)
    assert m.forget_after(20) == 0
    assert m.facts and m.episodes and m.recent and m.long_ago is not None and m.died_at == 20


def test_forgetting_counts_everything_it_drops():
    m = Memory(facts=[Fact("f", 30, "")], recent=[Line("Bob", "hi", 30, ""), Line("Theo", "yo", 30, "")],
               long_ago=Episode("long", 1, 30, ""), folded=[Episode("old", 1, 2, "")])
    # long ago knew of hour 30: back to its episode (kept), the two lines and the fact go
    assert m.forget_after(20) == 1 + 2 + 1 - 1  # fact, two lines, long ago; its episode comes back


def test_an_old_record_with_no_lists_at_all_reads_empty():
    m = Memory.from_spec({})
    assert (m.facts, m.episodes, m.transcript, m.recent, m.folded) == ([], [], [], [], [])


def test_the_in_memory_store_archives_by_save():
    store = InMemoryStore()
    store.save("a", Memory(facts=[Fact("f", 1, "")]))
    store.save("b", Memory())
    store.archive("a")
    assert store.load("a") is None and store.load("b") is not None


def test_the_data_folder_follows_xdg_data_home(monkeypatch, tmp_path):
    monkeypatch.setenv("XDG_DATA_HOME", str(tmp_path))
    assert default_data_dir() == tmp_path / "coa-sidecar"
    monkeypatch.delenv("XDG_DATA_HOME")
    monkeypatch.setenv("HOME", str(tmp_path))
    assert default_data_dir() == tmp_path / ".local" / "share" / "coa-sidecar"


def test_a_bad_save_id_says_which(tmp_path):
    with pytest.raises(ValueError, match="not a save id: '../x'"):
        FileMemoryStore(tmp_path).load("../x")


def test_saving_twice_and_in_a_new_folder(tmp_path):
    store = FileMemoryStore(tmp_path / "deep" / "down")
    store.save("s1", Memory(facts=[Fact("Théo", 1, "")]))
    store.save("s1", Memory(facts=[Fact("again", 2, "")]))
    assert [f.text for f in store.load("s1").facts] == ["again"]


# --- budget -------------------------------------------------------------------

def test_an_event_exactly_an_hour_ago_no_longer_counts():
    b = Budget(Limits(events_per_game_hour=1, calls_per_day=9), store=InMemoryBudgetStore(), today=lambda: "d")
    b.spend("event", 10.0, 0)
    assert not b.allows("event", 10.5)
    assert b.allows("event", 11.0)


def test_the_in_memory_budget_store_keeps_a_copy():
    store = InMemoryBudgetStore()
    assert store.load() is None
    day = Day("d", 3, 0.5)
    store.save(day)
    day.calls = 99
    assert store.load() == Day("d", 3, 0.5)


def test_a_budget_record_without_counts_reads_as_zero(tmp_path):
    record = {"apiVersion": "coa/v1", "kind": "LlmBudget", "metadata": {}, "spec": {"day": "d"}}
    (tmp_path / "budget.json").write_text(json.dumps(record))
    assert FileBudgetStore(tmp_path).load() == Day("d", 0, 0.0)


def test_an_empty_budget_record_is_nothing(tmp_path):
    (tmp_path / "budget.json").write_text("null")
    assert FileBudgetStore(tmp_path).load() is None


def test_unreadable_budget_json_says_why(tmp_path):
    (tmp_path / "budget.json").write_text("{not json")
    with pytest.raises(RecordError, match="budget: "):
        FileBudgetStore(tmp_path).load()


def test_the_budget_file_in_a_new_folder_stamped_with_the_clock(tmp_path):
    FileBudgetStore(tmp_path / "a" / "b", clock_ms=lambda: 1234).save(Day("d", 1, 0.1))
    record = json.loads((tmp_path / "a" / "b" / "budget.json").read_text())
    assert record["metadata"]["savedAt"] == 1234


# --- the game link -----------------------------------------------------------------

def test_a_trailing_slash_in_the_url_is_dropped():
    http = FakeHttp()
    GameLink(http, base_url="http://game/", wait_s=25, clock_ms=lambda: 0).poll()
    assert http.gets[0] == "http://game/events?after=0&wait=25"


class TimedHttp(FakeHttp):
    def __init__(self, responses=None):
        super().__init__(responses)
        self.timeouts = []

    def get(self, url, timeout):
        self.timeouts.append(timeout)
        return super().get(url, timeout)

    def post(self, url, body, timeout):
        self.timeouts.append(timeout)
        return super().post(url, body, timeout)


def test_waits_a_little_longer_than_the_game_holds_a_poll_and_5_s_to_send():
    http = TimedHttp()
    game = GameLink(http, base_url="http://game", wait_s=25, clock_ms=lambda: 0)
    game.poll()
    game.send("say", text="hi")
    assert http.timeouts == [30, 5]


def test_only_the_first_poll_of_a_game_session_is_its_first_contact():
    http = FakeHttp([{"session": "g1", "events": []}, {"session": "g1", "events": []}])
    game = GameLink(http, base_url="http://game", clock_ms=lambda: 0)
    assert not game.just_connected, "nothing yet"
    game.poll()
    assert game.just_connected
    game.poll()
    assert not game.just_connected


def test_a_reply_without_events_is_no_events():
    assert GameLink(FakeHttp([{"session": "g1"}]), base_url="http://game", clock_ms=lambda: 0).poll() == []


def test_first_contact_keeps_events_exactly_history_ms_old():
    events = [{"id": 1, "t": 1000, "type": "a"}, {"id": 2, "t": 999, "type": "b"}, {"id": 3, "type": "no t"}]
    game = GameLink(FakeHttp([{"session": "g1", "events": events}]), base_url="http://game",
                    history_ms=10_000, clock_ms=lambda: 11_000)
    assert [e["type"] for e in game.poll()] == ["a"]
    game2 = GameLink(FakeHttp([{"session": "g1", "events": [{"id": 1, "type": "no t"}]}]), base_url="http://game",
                     history_ms=10_000, clock_ms=lambda: 10_000)
    assert [e["type"] for e in game2.poll()] == ["no t"], "no time: as old as the epoch, exactly history_ms here"


# --- records --------------------------------------------------------------------

def test_record_errors_say_what_is_wrong():
    r = Records()
    with pytest.raises(ValueError, match="bad current version for X: v1"):
        r.register("X", current="v1", migrations={})
    r.register("Mood", current="coa/v1", migrations={})
    with pytest.raises(RecordError, match="Mood is not an object"):
        r.read("Mood", [1])
    with pytest.raises(RecordError, match="expected Mood, found Other"):
        r.read("Mood", {"apiVersion": "coa/v1", "kind": "Other", "spec": {}})
    with pytest.raises(RecordError, match="bad version v1 for Mood"):
        r.read("Mood", {"apiVersion": "v1", "kind": "Mood", "spec": {}})
    with pytest.raises(RecordError, match="unknown kind Nope"):
        r.read("Nope", {})


# --- the Claude adapter ----------------------------------------------------------

def test_usage_fields_missing_or_none_count_as_zero():
    u = _usage(NS(input_tokens=None, output_tokens=7), MODEL)
    assert (u.input_tokens, u.cache_read_tokens, u.cache_write_tokens, u.output_tokens) == (0, 0, 0, 7)


def test_an_unknown_model_is_priced_as_the_default_one():
    u = NS(input_tokens=1_000_000, output_tokens=0, cache_read_input_tokens=0, cache_creation_input_tokens=0)
    assert _usage(u, "some-other-model").cost_usd == PRICES[MODEL]["input"]


def test_the_reply_is_priced_by_the_model_asked(monkeypatch):
    import coa_sidecar.adapters.claude as claude
    monkeypatch.setitem(claude.PRICES, "cheap", {"input": 0.0, "output": 0.0, "cache_read": 0.0, "cache_write": 0.0})
    llm = ClaudeLLM(client=FakeClient(response([NS(type="text", text="hi")], stop="end_turn")), model="cheap")
    assert llm.complete(request()).usage.cost_usd == 0.0


def test_text_blocks_join_without_separators():
    blocks = [NS(type="text", text="Hi, "), NS(type="text", text="Bob.")]
    llm = ClaudeLLM(client=FakeClient(response(blocks, stop="end_turn")))
    assert llm.complete(request()).text == "Hi, Bob."


def test_an_api_failure_says_what_kind():
    import anthropic
    error = anthropic.APIConnectionError(request=NS(method="POST", url="https://x"))
    with pytest.raises(LlmError, match="^APIConnectionError: "):
        ClaudeLLM(client=FakeClient(error=error)).complete(request())


# --- the runner -----------------------------------------------------------------

def test_says_the_game_is_away_on_the_first_failure_and_connected_once():
    http = FakeHttp()
    http.down = True
    logs = []
    r = Runner(GameLink(http, base_url="http://game", clock_ms=lambda: 0), EchoMind(), sleep=lambda s: None,
               log=logs.append)
    r.step()
    assert any("not reachable" in line for line in logs), "at the first failure"
    http.down = False
    r.step()
    r.step()
    assert sum("connected to the game" in line for line in logs) == 1


# --- more edges (second round) ----------------------------------------------------------------

def test_the_block_starts_with_its_tag_on_its_own_line():
    assert Memory(facts=[Fact("f", 1, "day 1")]).block().startswith("<memories>\nYour memories")


def test_archiving_a_save_with_no_memory_is_fine():
    InMemoryStore().archive("never-saved")


def test_a_memory_file_holding_null_is_no_memory(tmp_path):
    (tmp_path / "saves" / "s1").mkdir(parents=True)
    (tmp_path / "saves" / "s1" / "memory.json").write_text("null")
    assert FileMemoryStore(tmp_path).load("s1") is None


def test_after_the_day_changes_the_new_day_keeps_counting():
    day = ["d1"]
    b = Budget(Limits(events_per_game_hour=9, calls_per_day=9), store=InMemoryBudgetStore(), today=lambda: day[0])
    b.spend("talk", 1.0, 0.1)
    day[0] = "d2"
    b.spend("talk", 1.0, 0.1)
    b.spend("talk", 1.0, 0.1)
    assert b.status(1.0)["calls_today"] == 2


def test_only_slashes_are_trimmed_from_the_url():
    http = FakeHttp()
    GameLink(http, base_url="http://X/", wait_s=25, clock_ms=lambda: 0).poll()
    assert http.gets[0] == "http://X/events?after=0&wait=25"


def test_an_event_without_a_time_counts_as_from_the_epoch():
    game = GameLink(FakeHttp([{"session": "g1", "events": [{"id": 1, "type": "no t"}]}]), base_url="http://game",
                    history_ms=10_000, clock_ms=lambda: 10_001)
    assert game.poll() == []


def test_connected_on_the_very_first_poll_says_so():
    logs = []
    r = Runner(GameLink(FakeHttp(), base_url="http://game", clock_ms=lambda: 0), EchoMind(), sleep=lambda s: None,
               log=logs.append)
    r.step()
    assert any("connected to the game" in line for line in logs)
