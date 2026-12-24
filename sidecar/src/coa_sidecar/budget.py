"""The LLM budget: how many calls the mind may make.

Four kinds of call:
- "event": he starts it himself, on something urgent (someone hurt, many
  zombies, ...). Capped per in-game hour (a sliding hour of game time) and by
  the day's cap.
- "remark": he starts it himself, on something he noticed (the player's
  weapon or clothes, his own things). Capped the same way, by a number of its
  own: remarks never use up the urgent events' calls. A minor one (small talk:
  the weather, new clothes) leaves the hour's last for what matters.
- "talk": the player talked to him. Capped only by the day's cap.
- "upkeep": folding his memories. Always allowed (rare, and memory must not
  be lost), but counted.

The day's cap (none unless asked for) counts every call made on this real-world (local) day, whatever
the save; it is kept in <data dir>/budget.json, an LlmBudget record
(docs/records.md), so restarting the sidecar does not reset it. The in-game
hour's events and remarks are kept only while the sidecar runs.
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
from typing import Optional

KIND = "LlmBudget"


@dataclass(frozen=True)
class Limits:
    events_per_game_hour: int = 4   # calls he starts himself on urgent things, per in-game hour
    remarks_per_game_hour: int = 2  # ...and on what he notices
    calls_per_day: Optional[int] = None        # every call, per real-world day (None: no cap)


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
        self.per_hour = {"event": limits.events_per_game_hour, "remark": limits.remarks_per_game_hour}
        self.started: dict[str, list[float]] = {kind: [] for kind in self.per_hour}  # the game hours of each
        try:
            self.day = self.store.load() or Day(today())  # pragma: no mutate (rolled over to today before any use)
        except (RecordError, OSError) as e:
            self.log(f"budget: can't read the day's count ({e}); counting from zero, the file is left alone")
            self.day, self.writable = Day(today()), False  # pragma: no mutate (rolled over to today before any use)

    def _roll(self) -> Day:
        if self.day.day != self.today():
            self.day = Day(self.today())
        return self.day

    def _in_hour(self, kind: str, hours: float) -> int:
        self.started[kind] = [h for h in self.started[kind] if h <= hours]  # after it: an older save was loaded
        return sum(1 for h in self.started[kind] if h > hours - 1.0)

    def allows(self, kind: str, hours: float, minor: bool = False) -> bool:
        if kind == "upkeep":
            return True
        if self.limits.calls_per_day is not None and self._roll().calls >= self.limits.calls_per_day:
            return False
        if kind not in self.per_hour:
            return True
        cap = self.per_hour[kind]
        if minor:
            cap = min(cap, max(1, cap - 1))  # with one an hour, first come, first served
        return self._in_hour(kind, hours) < cap

    def spend(self, kind: str, hours: float, cost_usd: float) -> None:
        day = self._roll()
        day.calls += 1
        day.cost_usd += cost_usd
        if kind in self.started:
            self.started[kind].append(hours)
        if self.writable:
            try:
                self.store.save(day)
            except OSError as e:
                self.log(f"budget: saving failed: {e}")

    def status(self, hours: float) -> dict:
        """For the debug panel."""
        day = self._roll()
        cap = self.limits.calls_per_day
        return {"events_this_hour": self._in_hour("event", hours),
                "events_per_game_hour": self.limits.events_per_game_hour,
                "remarks_this_hour": self._in_hour("remark", hours),
                "remarks_per_game_hour": self.limits.remarks_per_game_hour,
                "calls_today": day.calls, **({} if cap is None else {"calls_per_day": cap}),  # no cap: left out
                "cost_today_usd": round(day.cost_usd, 6)}  # pragma: no mutate (rounding for show)
