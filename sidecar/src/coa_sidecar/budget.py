"""The LLM budget: how many calls the mind may make.

Three kinds of call:
- "event": he starts it himself (something happened in the game). Capped per
  in-game hour (a sliding hour of game time) and by the day's cap.
- "talk": the player talked to him. Capped only by the day's cap.
- "upkeep": folding his memories. Always allowed (rare, and memory must not
  be lost), but counted.

The day's cap counts every call made on this real-world (local) day, whatever
the save; it is kept in <data dir>/budget.json, an LlmBudget record
(docs/records.md), so restarting the sidecar does not reset it. The in-game
hour's events are kept only while the sidecar runs.
"""
from __future__ import annotations

import datetime
import json
import time
from dataclasses import dataclass
from pathlib import Path
from typing import Callable, Protocol

from .records import RecordError, Records
from .schema import Schema

KIND = "LlmBudget"


@dataclass(frozen=True)
class Limits:
    events_per_game_hour: int = 4  # calls he starts himself, per in-game hour
    calls_per_day: int = 300       # every call, per real-world day


@dataclass
class Day:
    day: str
    calls: int = 0
    cost_usd: float = 0.0


class BudgetStore(Protocol):
    def load(self) -> Day | None:
        """The last day kept, None if none. Raises RecordError if unreadable."""
        ...

    def save(self, day: Day) -> None: ...


class InMemoryBudgetStore:
    def __init__(self) -> None:
        self.day: Day | None = None  # pragma: no mutate ("" is as false)

    def load(self) -> Day | None:
        return Day(**vars(self.day)) if self.day else None

    def save(self, day: Day) -> None:
        self.day = Day(**vars(day))


_records = Records()
_records.register(KIND, current="coa/v1", migrations={}, schema=Schema.load(KIND, "coa/v1"))


class FileBudgetStore:
    """<root>/budget.json."""

    def __init__(self, root: Path, clock_ms: Callable[[], int] = lambda: int(time.time() * 1000)):
        self.path, self.clock_ms = Path(root) / "budget.json", clock_ms

    def load(self) -> Day | None:
        if not self.path.exists():
            return None
        try:
            spec = _records.read(KIND, json.loads(self.path.read_text(encoding="utf-8")))
        except ValueError as e:
            raise RecordError(f"budget: {e}") from e
        return Day(**spec) if spec is not None else None

    def save(self, day: Day) -> None:
        self.path.parent.mkdir(parents=True, exist_ok=True)
        record = _records.wrap(KIND, vars(day), saved_at=self.clock_ms())
        tmp = self.path.with_suffix(".json.tmp")  # pragma: no mutate (any temporary name will do)
        tmp.write_text(json.dumps(record, indent=1), encoding="utf-8")
        tmp.replace(self.path)  # atomic


def local_today() -> str:
    return datetime.date.today().isoformat()


class Budget:
    def __init__(self, limits: Limits = Limits(), store: BudgetStore | None = None,
                 today: Callable[[], str] = local_today, log: Callable[[str], None] = print):
        self.limits, self.today, self.log = limits, today, log
        self.store: BudgetStore = store if store is not None else InMemoryBudgetStore()
        self.writable = True
        self.events: list[float] = []  # the game hours of the events he started
        try:
            self.day = self.store.load() or Day(today())  # pragma: no mutate (rolled over to today before any use)
        except (RecordError, OSError) as e:
            self.log(f"budget: can't read the day's count ({e}); counting from zero, the file is left alone")
            self.day, self.writable = Day(today()), False  # pragma: no mutate (rolled over to today before any use)

    def _roll(self) -> Day:
        if self.day.day != self.today():
            self.day = Day(self.today())
        return self.day

    def _events_in_hour(self, hours: float) -> int:
        self.events = [h for h in self.events if h <= hours]  # after it: an older save was loaded
        return sum(1 for h in self.events if h > hours - 1.0)

    def allows(self, kind: str, hours: float) -> bool:
        if kind == "upkeep":
            return True
        if self._roll().calls >= self.limits.calls_per_day:
            return False
        return kind != "event" or self._events_in_hour(hours) < self.limits.events_per_game_hour

    def spend(self, kind: str, hours: float, cost_usd: float) -> None:
        day = self._roll()
        day.calls += 1
        day.cost_usd += cost_usd
        if kind == "event":
            self.events.append(hours)
        if self.writable:
            try:
                self.store.save(day)
            except OSError as e:
                self.log(f"budget: saving failed: {e}")

    def status(self, hours: float) -> dict:
        """For the debug panel."""
        day = self._roll()
        return {"events_this_hour": self._events_in_hour(hours),
                "events_per_game_hour": self.limits.events_per_game_hour,
                "calls_today": day.calls, "calls_per_day": self.limits.calls_per_day,
                "cost_today_usd": round(day.cost_usd, 6)}  # pragma: no mutate (rounding for show)
