"""Budget: caps on the LLM calls he starts himself per in-game hour (urgent events, remarks), and on all calls per real day."""
import json

import pytest

from coa_sidecar.budget import Budget, FileBudgetStore, InMemoryBudgetStore, Limits

LIMITS = Limits(events_per_game_hour=3, remarks_per_game_hour=2, calls_per_day=10)


class Day:
    """A settable real-world day."""

    def __init__(self, day="2026-12-20"):
        self.day = day

    def __call__(self):
        return self.day


def budget(limits=LIMITS, store=None, day=None):
    return Budget(limits, store=store or InMemoryBudgetStore(), today=day or Day())


def spend_events(b, n, hours, kind="event"):
    for _ in range(n):
        assert b.allows(kind, hours)
        b.spend(kind, hours, 0.01)


def test_events_he_starts_himself_are_capped_per_in_game_hour():
    b = budget()
    spend_events(b, LIMITS.events_per_game_hour, hours=10.0)
    assert not b.allows("event", 10.5), "the cap, within the hour"
    assert b.allows("talk", 10.5), "talking to the player is not an event"
    assert b.allows("event", 11.01), "an hour after the first"


def test_remarks_have_a_cap_of_their_own_per_in_game_hour():
    b = budget()
    spend_events(b, LIMITS.remarks_per_game_hour, hours=10.0, kind="remark")
    assert not b.allows("remark", 10.5), "the cap, within the hour"
    assert b.allows("talk", 10.5)
    assert b.allows("remark", 11.0), "an hour after"


def test_remarks_never_use_up_the_urgent_events_nor_the_other_way_round():
    b = budget()
    spend_events(b, LIMITS.remarks_per_game_hour, hours=10.0, kind="remark")
    spend_events(b, LIMITS.events_per_game_hour, hours=10.0)
    assert not b.allows("event", 10.0)
    b = budget()
    spend_events(b, LIMITS.events_per_game_hour, hours=10.0)
    spend_events(b, LIMITS.remarks_per_game_hour, hours=10.0, kind="remark")
    assert not b.allows("remark", 10.0)


@pytest.mark.parametrize("cap, small", [(0, 0), (1, 1), (2, 1), (5, 4)])
def test_small_remarks_leave_the_hours_last_one_for_what_matters(cap, small):
    b = budget(Limits(events_per_game_hour=3, remarks_per_game_hour=cap, calls_per_day=99))
    for _ in range(small):
        assert b.allows("remark", 10.0, minor=True)
        b.spend("remark", 10.0, 0.0)
    assert not b.allows("remark", 10.0, minor=True)
    assert b.allows("remark", 10.0) == (small < cap)


def test_all_calls_are_capped_per_real_day():
    day = Day()
    b = budget(day=day)
    for i in range(LIMITS.calls_per_day):
        kind = "talk" if i % 2 else "upkeep"
        assert b.allows(kind, float(i))
        b.spend(kind, float(i), 0.01)
    assert not b.allows("talk", 100.0)
    assert not b.allows("event", 100.0)
    assert not b.allows("remark", 100.0)
    day.day = "2026-12-21"
    assert b.allows("talk", 100.0), "a new day"


def test_upkeep_of_his_memory_is_always_allowed_and_counted():
    b = budget()
    for i in range(LIMITS.calls_per_day):
        b.spend("talk", float(i), 0.0)
    assert b.allows("upkeep", 50.0)
    b.spend("upkeep", 50.0, 0.0)
    assert b.status(50.0)["calls_today"] == LIMITS.calls_per_day + 1


def test_an_older_save_forgets_the_events_after_it():
    b = budget()
    spend_events(b, LIMITS.events_per_game_hour, hours=10.0)
    assert not b.allows("event", 10.2)
    assert b.allows("event", 9.0), "those events never happened in this save"
    spend_events(b, LIMITS.remarks_per_game_hour, hours=10.0, kind="remark")
    assert b.allows("remark", 9.0), "nor those remarks"


def test_status_for_the_debug_panel():
    b = budget()
    spend_events(b, 2, hours=5.0)
    spend_events(b, 1, hours=5.0, kind="remark")
    b.spend("talk", 5.1, 0.25)
    assert b.status(5.2) == {"events_this_hour": 2, "events_per_game_hour": LIMITS.events_per_game_hour,
                             "remarks_this_hour": 1, "remarks_per_game_hour": LIMITS.remarks_per_game_hour,
                             "calls_today": 4, "calls_per_day": LIMITS.calls_per_day, "cost_today_usd": 0.28}


def test_without_a_days_cap_every_call_counts_but_none_is_refused():
    b = budget(Limits(calls_per_day=None))
    for i in range(1000):
        b.spend("talk", float(i), 0.0)
    assert b.allows("talk", 2000.0)
    status = b.status(2000.0)
    assert status["calls_today"] == 1000
    assert "calls_per_day" not in status, "left out: the game takes only a whole number there"


def test_the_day_is_kept_across_sidecar_restarts(tmp_path):
    store = FileBudgetStore(tmp_path, clock_ms=lambda: 0)
    b = budget(store=store)
    b.spend("talk", 1.0, 0.5)
    again = budget(store=FileBudgetStore(tmp_path, clock_ms=lambda: 0))
    assert again.status(1.0)["calls_today"] == 1
    assert again.status(1.0)["cost_today_usd"] == 0.5
    record = json.loads((tmp_path / "budget.json").read_text())
    assert record["kind"] == "LlmBudget" and record["spec"]["day"] == "2026-12-20"


def test_yesterdays_record_counts_for_nothing_today(tmp_path):
    budget(store=FileBudgetStore(tmp_path)).spend("talk", 1.0, 0.5)
    b = budget(store=FileBudgetStore(tmp_path), day=Day("2026-12-21"))
    assert b.status(1.0)["calls_today"] == 0


@pytest.mark.parametrize("spec", [
    None, [1], {}, {"calls": 1}, {"day": "2026-12-20", "calls": -1}, {"day": "2026-12-20", "calls": "many"}, {"day": "2026-12-20", "calls": None},
    {"day": "2026-12-20", "cost_usd": "a lot"}])
def test_a_damaged_record_does_not_stop_the_mind_and_is_left_alone(tmp_path, spec):
    damaged = {"apiVersion": "coa/v1", "kind": "LlmBudget", "metadata": {}, "spec": spec}
    (tmp_path / "budget.json").write_text(json.dumps(damaged))
    logs = []
    b = Budget(LIMITS, store=FileBudgetStore(tmp_path), today=Day(), log=logs.append)
    b.spend("talk", 1.0, 0.1)
    assert b.status(1.0)["calls_today"] == 1, "counting from zero"
    assert json.loads((tmp_path / "budget.json").read_text()) == damaged
    assert any("can't read the day's count" in line for line in logs)


def test_an_unreadable_record_is_left_alone(tmp_path):
    newer = {"apiVersion": "coa/v99", "kind": "LlmBudget", "metadata": {}, "spec": {}}
    (tmp_path / "budget.json").write_text(json.dumps(newer))
    logs = []
    b = Budget(LIMITS, store=FileBudgetStore(tmp_path), today=Day(), log=logs.append)
    b.spend("talk", 1.0, 0.1)
    assert json.loads((tmp_path / "budget.json").read_text()) == newer
    assert any("budget" in line for line in logs)
